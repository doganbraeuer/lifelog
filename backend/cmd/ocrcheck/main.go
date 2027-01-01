// ocrcheck checks entries against their originals with the second reader
// (PDF text layer or OCR with all its readings, docs/API.md, verification). It never calls a
// model. Start from backend/:
//
//	go run ./cmd/ocrcheck                  # show what it would fill in, and measure
//	go run ./cmd/ocrcheck -write           # fill in the verification of old entries
//	go run ./cmd/ocrcheck -recheck         # show what checking every entry again would change
//	go run ./cmd/ocrcheck -recheck -write  # check every entry again and store the result
//	go run ./cmd/ocrcheck -units           # as -recheck, and list the units that were not found
//	go run ./cmd/ocrcheck -values -out ../docs/ocr/2026-11-11-tesseract.md
//
// Privacy: checking prints only entry ID, type, counts and the kinds of
// reasons why values were not confirmed, never file names, dates or
// values, because on the server the entries belong to testers. -values
// only describes the synthetic demo documents of the measurement, which
// is skipped where there is no demo folder (the server). -units prints
// units and what was read in their place, a word only if it looks like a
// unit, and never a number or a name (core.MissedUnits).
//
//	go run ./cmd/ocrcheck -upscale 0       # measure without scaling small images up
//	go run ./cmd/ocrcheck -downscale 3000  # measure with large images scaled down to 3000 pixels
//	go run ./cmd/ocrcheck -extra ~/Desktop/01_lab_report_2026-01-20_paper.jpg
//	go run ./cmd/ocrcheck -username admin2 # measure against the entries of this account
//
// It does three things:
//
//  1. Fill in: entries stored before 2026-11-11 have no verification
//     (unchecked/not_run). ocrcheck reads their originals from the database
//     and checks them as the upload does. Without -write it only prints
//     the result it would store; with -write it stores the words
//     (collection ocr) and the verification. With -recheck it checks every
//     entry again (e.g. after a change to OCR or the rules), not only the
//     unchecked ones, and shows old → new; it stores only with -write.
//     For every entry and in the sum it says how many values were found in
//     the original, how many of the others both models read the same, and
//     how many are open.
//     Each entry is read again right before its check, so an entry
//     corrected since the run started is checked with its current values.
//     With -write the words and the verification are stored together, and
//     only if the entry did not change during its check (a correction,
//     another run); an entry changed or deleted during its check is skipped
//     and counted, and nothing is stored for it. Without -write a change
//     during a check is not noticed. If an original cannot be read this
//     time (e.g. the time limit), an earlier check of its entry stays and
//     is counted. An entry whose original is missing is looked at again at
//     the end of the run, after parts 2 and 3: deleted in the meantime, it
//     is not mentioned; otherwise it is reported, and ocrcheck ends with
//     an error. So -write may run while the server is in use.
//  2. Words without an entry: lists stored words whose entry no longer
//     exists (deleting should remove them). An entry uploaded during the
//     run is not one of them. Only reports, deletes nothing.
//  3. Measure: reads every file in demo/ (PDFs once via the text layer and
//     once with forced OCR, photos with OCR) and checks it against the entry
//     uploaded from the same document. Shows per document and per variant
//     how much is confirmed, so we can decide whether Tesseract is good
//     enough or PaddleOCR is needed. If several accounts have a document,
//     -username names the one whose entries count.
//
// Needs Poppler and Tesseract, and uses TESSERACT_LANG and TESSERACT_SECOND_LANG
// like the server (backend/README.md, verification).
package main

import (
	"cmp"
	"context"
	"errors"
	"flag"
	"fmt"
	"io"
	"maps"
	"os"
	"os/signal"
	"path/filepath"
	"slices"
	"strings"
	"time"

	"lifelog/backend/internal/config"
	"lifelog/backend/internal/core"
	"lifelog/backend/internal/ocr"
	"lifelog/backend/internal/ocr/local"
	"lifelog/backend/internal/service"
	"lifelog/backend/internal/store"
)

// runTime ends a run. A scan or photo is read three times, so checking all
// entries again takes a while.
const runTime = time.Hour

func main() {
	write := flag.Bool("write", false, "store the verification (default: only show it)")
	recheck := flag.Bool("recheck", false, "check every entry again, not only those that were never checked")
	units := flag.Bool("units", false, "check every entry again, store nothing, and list the units that were not found next to their value")
	demo := flag.String("demo", "../demo", "folder with the demo documents")
	out := flag.String("out", "", "also write the measurement as Markdown to this file, e.g. ../docs/ocr/2026-11-11-tesseract.md")
	values := flag.Bool("values", false, "list the fields that were not confirmed, with expected value and OCR row")
	upscale := flag.Int("upscale", ocr.DefaultMinLongSide, "scale images whose long side is shorter up to this many pixels before OCR; 0 = off")
	downscale := flag.Int("downscale", ocr.DefaultMaxLongSide, "scale images whose long side is longer down to this many pixels before OCR; 0 = off")
	extra := flag.String("extra", "", "comma-separated files outside demo/ to measure too, named like the document with _paper (photo of paper) or _phone (photo of a screen), e.g. 01_lab_report_2026-01-20_paper.jpg")
	username := flag.String("username", "", "account whose entries the measurement compares with; needed if several accounts have the same demo document")
	flag.Parse()

	if err := run(options{write: *write, recheck: *recheck, units: *units, demoDir: *demo, out: *out, values: *values, upscale: *upscale, downscale: *downscale, extra: *extra, username: *username}); err != nil {
		fmt.Fprintln(os.Stderr, "Error:", err)
		os.Exit(1)
	}
}

type options struct {
	write     bool
	recheck   bool
	units     bool
	demoDir   string
	out       string
	values    bool
	upscale   int
	downscale int
	extra     string
	username  string
}

func run(o options) error {
	if o.units && o.write {
		return errors.New("-units stores nothing: use it without -write")
	}
	if o.upscale < 0 || o.downscale < 0 {
		return errors.New("-upscale and -downscale must be 0 or more")
	}
	if o.upscale > 0 && o.downscale > 0 && o.upscale > o.downscale {
		return errors.New("-upscale must not be larger than -downscale")
	}
	extra, err := extraFiles(strings.Split(o.extra, ","))
	if err != nil {
		return fmt.Errorf("-extra: %w", err)
	}

	if err := config.LoadDotenv(); err != nil {
		return err
	}
	c, err := config.Load(os.Getenv)
	if err != nil {
		return err
	}

	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt)
	defer stop()
	ctx, cancel := context.WithTimeout(ctx, runTime)
	defer cancel()

	pipeline, missing := local.New(c.TesseractLang, c.TesseractSecondLang)
	if err := errors.Join(missing.PDF, missing.Engine); err != nil {
		return fmt.Errorf("%w (see backend/README.md, verification)", err)
	}
	if missing.Second != nil {
		fmt.Println("TESSERACT_SECOND_LANG not used:", missing.Second)
	}
	images := pipeline.Image
	images.MinLongSide, images.MaxLongSide = o.upscale, o.downscale
	pipeline.Image = images
	programs := strings.Join(local.Names(pipeline), ", ")

	db, err := store.ConnectConfig(ctx, c)
	if err != nil {
		return err
	}
	defer db.Disconnect(context.Background())

	entries, err := allEntries(ctx, db)
	if err != nil {
		return err
	}
	references := entries
	if o.username != "" {
		if references, err = entriesOf(ctx, db, entries, o.username); err != nil {
			return err
		}
	}
	fmt.Printf("Database %q: %d entries. Programs: %s. No model is called.\n\n", c.MongoDB, len(entries), programs)

	return parts(ctx, os.Stdout, db, service.NewVerifier(db, pipeline), entries, o.recheck, o.write, o.units, func() error {
		// The measurement needs the synthetic demo files; on the server there
		// are none, so it is skipped there instead of failing.
		if _, err := os.Stat(o.demoDir); err != nil {
			fmt.Printf("No demo folder %s: measurement skipped.\n", o.demoDir)
			return nil
		}
		rep, err := measure(ctx, pipeline, references, o.demoDir, extra)
		if err != nil {
			return err
		}
		rep.Programs, rep.Database, rep.AllValues, rep.Upscale = programs, c.MongoDB, o.values, imageNote(images)
		rep.Date = time.Now().Format("2006-01-02")
		md := rep.Markdown()
		fmt.Println(md)
		if o.out != "" {
			if err := os.WriteFile(o.out, []byte(md), 0o644); err != nil {
				return err
			}
			fmt.Println("Measurement written to", o.out)
		}
		return nil
	})
}

// partsStore is what the fill-in part and the orphan report read from the
// database (store.Store).
type partsStore interface {
	entryReader
	ListUsers(ctx context.Context) ([]core.User, error)
	OCRIDs(ctx context.Context, userID string) ([]string, error)
}

// parts runs the three parts one after the other: fill in, words without an
// entry, measure. A missing original does not stop the run: the other parts
// still run, and only then stillMissing reports it, together with an error
// of those parts. Any other error stops the run where it happens.
func parts(ctx context.Context, w io.Writer, db partsStore, v *service.Verifier, entries []core.Entry, recheck, write, units bool, measurement func() error) error {
	missing, err := fillIn(ctx, w, db, v, entries, recheck, write, units)
	if err != nil {
		return err
	}
	if err = orphans(ctx, w, db, entries); err == nil {
		err = measurement()
	}
	return errors.Join(stillMissing(ctx, w, db, missing), err)
}

// stillMissing looks again at the entries whose original was missing during
// their check. Deleting removes the original before the entry, so an entry
// that is gone by now was only being deleted; it is not mentioned. An entry
// that still exists has lost its original: it is named, and the run ends
// with an error.
func stillMissing(ctx context.Context, w io.Writer, db entryReader, missing []core.Entry) error {
	var ids []string
	for _, e := range missing {
		_, found, err := db.GetEntry(ctx, e.UserID, e.ID)
		if err != nil {
			return fmt.Errorf("entry %s: %w", e.ID, err)
		}
		if found {
			ids = append(ids, e.ID)
			fmt.Fprintf(w, "  %s  original missing, not checked\n", e.ID)
		}
	}
	if len(ids) == 0 {
		return nil
	}
	fmt.Fprintf(w, "Not checked: %d entries whose original is missing.\n", len(ids))
	return fmt.Errorf("entries %s: %w", strings.Join(ids, ", "), core.ErrOriginalMissing)
}

// imageNote describes the image settings for the report.
func imageNote(o ocr.ImageOptions) string {
	up, down := "never scaled up", "never scaled down"
	if o.MinLongSide > 0 {
		up = fmt.Sprintf("scaled up to a long side of %d pixels if smaller (at most twice)", o.MinLongSide)
	}
	if o.MaxLongSide > 0 {
		down = fmt.Sprintf("scaled down to %d pixels if larger", o.MaxLongSide)
	}
	return "turned upright, " + up + ", " + down + ", as RGB PNG; Tesseract with --dpi 300"
}

// allEntries reads every entry of every module of every account, in full.
// Since 2026-11-18 entries are read per owner; entries without an owner are
// skipped until cmd/users assign-orphans gives them one.
func allEntries(ctx context.Context, db *store.Store) ([]core.Entry, error) {
	users, err := db.ListUsers(ctx)
	if err != nil {
		return nil, err
	}
	var out []core.Entry
	for _, u := range users {
		for _, module := range core.Modules() {
			list, err := db.ListSummaries(ctx, u.ID, module, core.ListReady) // only read entries can be checked
			if err != nil {
				return nil, err
			}
			for _, s := range list {
				e, found, err := db.GetEntry(ctx, u.ID, s.ID)
				if err != nil {
					return nil, err
				}
				if found {
					out = append(out, e)
				}
			}
		}
	}
	slices.SortFunc(out, func(a, b core.Entry) int { return a.ImportedAt.Compare(b.ImportedAt) })
	return out, nil
}

// entryReader reads an entry again right before its check (store.Store).
type entryReader interface {
	GetEntry(ctx context.Context, userID, id string) (e core.Entry, found bool, err error)
}

// fillIn checks the entries that were never checked (with recheck: all
// entries) and, with write, stores the result. entries were read at the
// start; each one is read again right before its check, so an entry
// corrected since the start is checked with its current values. An entry
// deleted since the start or being read again is skipped, in fill-in mode
// also one checked since the start. With write, the words and the
// verification are stored together, and only if the entry did not change
// during its check (service.Verifier.Save); otherwise nothing is stored for
// it and the run goes on. Skipped entries are counted. An entry that still exists although
// its original is missing may be in the middle of being deleted: it is
// returned in missing, for a second look at the end of the run
// (stillMissing). units checks all entries, as recheck does, and lists at
// the end the units that were not found (printMissedUnits). Output goes to
// w: only IDs, types and counts, and units in that list.
func fillIn(ctx context.Context, w io.Writer, db entryReader, v *service.Verifier, entries []core.Entry, recheck, write, units bool) (missing []core.Entry, err error) {
	recheck = recheck || units
	var todo []core.Entry
	for _, e := range entries {
		if recheck || service.NeedsCheck(e) {
			todo = append(todo, e)
		}
	}
	if recheck {
		fmt.Fprintf(w, "Recheck: all %d entries.\n", len(todo))
	} else {
		fmt.Fprintf(w, "Fill in: %d of %d entries were never checked (not_run).\n", len(todo), len(entries))
	}
	var missed map[core.MissedUnit]int
	changed, stored, kept, skippedChanged, skippedDeleted := 0, 0, 0, 0, 0
	var all shown
	if units {
		missed = map[core.MissedUnit]int{}
		defer func() { printMissedUnits(w, missed) }() // also when an error or the time limit ends the run
	}
	for _, start := range todo {
		e, found, err := db.GetEntry(ctx, start.UserID, start.ID)
		if err != nil {
			return nil, fmt.Errorf("entry %s: %w", start.ID, err)
		}
		if !found {
			skippedDeleted++
			fmt.Fprintf(w, "  %s  deleted since the run started, skipped\n", start.ID)
			continue
		}
		if core.StatusOrReady(e.Status) != core.EntryReady {
			// Being read again (API.md 3.30): it has no values now, and its old
			// check has to stay in case the new reading fails.
			skippedChanged++
			fmt.Fprintf(w, "  %s  being read again, skipped\n", e.ID)
			continue
		}
		if !recheck && !service.NeedsCheck(e) {
			skippedChanged++
			fmt.Fprintf(w, "  %s  checked since the run started, skipped\n", e.ID)
			continue
		}
		ver, words, err := v.Check(ctx, e)
		if errors.Is(err, core.ErrOriginalMissing) {
			_, found, rerr := db.GetEntry(ctx, e.UserID, e.ID)
			switch {
			case rerr != nil:
				return nil, fmt.Errorf("entry %s: %w", e.ID, rerr)
			case !found:
				skippedDeleted++
				fmt.Fprintf(w, "  %s  deleted during its check, skipped\n", e.ID)
			default:
				missing = append(missing, e)
			}
			continue
		}
		if err != nil {
			return nil, fmt.Errorf("entry %s: %w", e.ID, err)
		}
		before, after := result(e.Verification), result(ver)
		line := after
		if recheck {
			line = before + " → " + after
			if before == after {
				line = "unchanged: " + after
			}
		}
		if words != nil {
			if units {
				for m, n := range core.MissedUnits(e, *words) {
					missed[m] += n
				}
			}
			line += fmt.Sprintf(", %d words", len(words.Words))
		}
		if recheck && ver.Status == core.VerificationChecked {
			one := shownBy(ver)
			all = shown{all.original + one.original, all.models + one.models, all.open + one.open}
			line += "; " + one.String()
		}
		// Only ID, type and counts: on the server the entries belong to
		// testers, and file names, dates and values can be health data.
		fmt.Fprintf(w, "  %s  %-13s %s\n", e.ID, e.Type, line)
		if words != nil && ver.Confirmed < ver.Total {
			for _, r := range sortedReasons(core.FactMissReasons(e, *words)) {
				fmt.Fprintf(w, "      not confirmed: %2d × %s\n", r.n, r.reason)
			}
		}
		if e.Verification.Status == core.VerificationChecked && ver.Status != core.VerificationChecked {
			// This says nothing about the values: the earlier check stays.
			kept++
			fmt.Fprintln(w, "      not stored: the original could not be read this time, the earlier check stays")
			continue
		}
		if !write {
			if before != after {
				changed++
			}
			continue
		}
		switch err := v.Save(ctx, e, ver, words); {
		case errors.Is(err, service.ErrEntryChanged):
			skippedChanged++
			fmt.Fprintln(w, "      not stored: the entry changed during its check")
		case errors.Is(err, core.ErrEntryNotFound):
			skippedDeleted++
			fmt.Fprintln(w, "      not stored: the entry was deleted during its check")
		case err != nil:
			return nil, fmt.Errorf("entry %s: %w", e.ID, err)
		default:
			stored++
			if before != after {
				changed++
			}
		}
	}
	switch {
	case len(todo) == 0:
	case write:
		fmt.Fprintf(w, "Stored for %d entries (%d changed).\n", stored, changed)
	default:
		fmt.Fprintf(w, "Dry run: nothing was written (%d would change). Run with -write to store these results.\n", changed)
	}
	if recheck && len(todo) > 0 {
		fmt.Fprintf(w, "All values: %s.\n", all)
	}
	if kept > 0 {
		fmt.Fprintf(w, "Kept: the earlier check of %d entries whose original could not be read this time.\n", kept)
	}
	if skippedChanged+skippedDeleted > 0 {
		fmt.Fprintf(w, "Skipped: %d changed and %d deleted since the run started; nothing stored for them.\n",
			skippedChanged, skippedDeleted)
	}
	if len(missing) > 0 {
		fmt.Fprintf(w, "Original missing for %d entries; those that still exist at the end of the run are named there.\n", len(missing))
	}
	fmt.Fprintln(w)
	return missing, nil
}

// printMissedUnits lists the units that were not found next to their value
// and what was read there, counted over all entries, most frequent first:
//
//	µg/l  read as  "wg/l"  12
func printMissedUnits(w io.Writer, missed map[core.MissedUnit]int) {
	fmt.Fprintln(w, "Units not found in the row of their value:")
	list := slices.SortedFunc(maps.Keys(missed), func(a, b core.MissedUnit) int {
		return cmp.Or(cmp.Compare(missed[b], missed[a]), cmp.Compare(a.Unit, b.Unit), cmp.Compare(a.Read, b.Read))
	})
	for _, m := range list {
		read := m.Read
		if !strings.HasPrefix(read, "(") {
			read = `"` + read + `"`
		}
		fmt.Fprintf(w, "  %s  read as  %s  %d\n", m.Unit, read, missed[m])
	}
	if len(list) == 0 {
		fmt.Fprintln(w, "  none")
	}
	fmt.Fprintln(w)
}

type reasonCount struct {
	reason string
	n      int
}

// sortedReasons: most frequent first.
func sortedReasons(m map[string]int) []reasonCount {
	out := make([]reasonCount, 0, len(m))
	for r, n := range m {
		out = append(out, reasonCount{r, n})
	}
	slices.SortFunc(out, func(a, b reasonCount) int {
		if a.n != b.n {
			return b.n - a.n
		}
		return strings.Compare(a.reason, b.reason)
	})
	return out
}

// result: "checked via ocr, 5 of 6 confirmed" or "unchecked/not_run".
func result(v core.Verification) string {
	if v.Status != core.VerificationChecked {
		return v.Status + "/" + v.Reason
	}
	return fmt.Sprintf("checked via %s, %d of %d confirmed", v.Source, v.Confirmed, v.Total)
}

// shown says where the values of an entry come from that count as confirmed.
type shown struct{ original, models, open int }

// shownBy: "original" is found in the original by the OCR or the text layer.
// Of the others, "models" were read the same by both models (core.SourceModel),
// and the rest is open.
func shownBy(v core.Verification) (s shown) {
	for _, f := range v.Fields {
		switch {
		case f.Status != core.FieldConfirmed && f.Status != core.FieldCorrectedConfirmed:
			s.open++
		case f.Source == core.SourceModel:
			s.models++
		default:
			s.original++
		}
	}
	return s
}

func (s shown) String() string {
	return fmt.Sprintf("found in the original %d, else read the same by both models %d, open %d", s.original, s.models, s.open)
}

// orphans reports stored words whose entry no longer exists. entries were
// read at the start, and only those that were ready; words of any other
// entry count only if the entry is not there now either.
func orphans(ctx context.Context, w io.Writer, db partsStore, entries []core.Entry) error {
	users, err := db.ListUsers(ctx)
	if err != nil {
		return err
	}
	known := map[string]bool{}
	for _, e := range entries {
		known[e.ID] = true
	}
	stored := 0
	var left []string
	for _, u := range users {
		ids, err := db.OCRIDs(ctx, u.ID)
		if err != nil {
			return err
		}
		stored += len(ids)
		for _, id := range ids {
			if known[id] {
				continue
			}
			_, found, err := db.GetEntry(ctx, u.ID, id)
			if err != nil {
				return fmt.Errorf("entry %s: %w", id, err)
			}
			if !found {
				left = append(left, id)
			}
		}
	}
	if len(left) == 0 {
		fmt.Fprintf(w, "Stored words: %d, none without an entry.\n\n", stored)
		return nil
	}
	fmt.Fprintf(w, "Stored words: %d, WITHOUT an entry: %s (not deleted)\n\n", stored, strings.Join(left, ", "))
	return nil
}

// accountReader finds an account by its name (store.Store).
type accountReader interface {
	UserByUsername(ctx context.Context, username string) (u core.User, found bool, err error)
}

// entriesOf returns the entries of the account username.
func entriesOf(ctx context.Context, db accountReader, entries []core.Entry, username string) ([]core.Entry, error) {
	user, found, err := db.UserByUsername(ctx, core.NormalizeUsername(username))
	if err != nil {
		return nil, err
	}
	if !found {
		return nil, fmt.Errorf("-username: no account %q", username)
	}
	var own []core.Entry
	for _, e := range entries {
		if e.UserID == user.ID {
			own = append(own, e)
		}
	}
	return own, nil
}

// measure reads every demo file and checks it against the entry uploaded
// from the same document.
func measure(ctx context.Context, p *ocr.Pipeline, entries []core.Entry, demoDir string, extra []demoFile) (report, error) {
	files, err := demoFiles(demoDir)
	if err != nil {
		return report{}, fmt.Errorf("demo folder: %w", err)
	}
	// Extra files go after the demo files of their document.
	for _, x := range extra {
		i := len(files)
		for j, f := range files {
			if f.Doc == x.Doc {
				i = j + 1
			}
		}
		files = slices.Insert(files, i, x)
	}
	forced := *p
	forced.ForceOCR = true

	refs := map[string]core.Entry{} // document → reference entry
	var rep report
	for _, f := range files {
		ref, ok := refs[f.Doc]
		if !ok {
			ref, ok, err = reference(f, files, entries, demoDir)
			if err != nil {
				return report{}, err
			}
			if !ok {
				if !slices.Contains(rep.Missing, f.Doc) {
					rep.Missing = append(rep.Missing, f.Doc)
				}
				continue
			}
			refs[f.Doc] = ref
		}

		path := filepath.Join(demoDir, f.Path)
		if f.Extra {
			path = f.Path
		}
		data, err := os.ReadFile(path)
		if err != nil {
			return report{}, err
		}
		switch f.variantName() {
		case "text":
			start := time.Now()
			v := core.VerifyText(ref, time.Now())
			vo := core.VerifyText(withoutUnits(ref), time.Now())
			rep.Rows = append(rep.Rows, measureRow(f.Doc, "text", kindText, ref, v, vo,
				core.OCRResult{Words: core.WordsFromText(ref.FullText)}, time.Since(start)))
		case "pdf":
			rep.Rows = append(rep.Rows, measureFile(ctx, p, f, data, core.MimePDF, "pdf", kindPDFText, ref))
			rep.Rows = append(rep.Rows, measureFile(ctx, &forced, f, data, core.MimePDF, "pdf, forced OCR", kindPDFOCR, ref))
		default:
			mime, err := core.DetectFileType(data)
			if err != nil {
				return report{}, fmt.Errorf("%s: %w", f.Path, err)
			}
			variant := f.variantName()
			if variant == "photo" && strings.HasPrefix(f.Path, "live") {
				variant = "photo (live)" // a second photo of the same document, see demo/README.md
			}
			ext := strings.ToUpper(strings.TrimPrefix(filepath.Ext(f.Name), ".")) // JPG, HEIC
			kind := kindPhoto
			switch variant {
			case "phone":
				variant, kind = "phone, screen "+ext, kindPhone
			case "paper":
				variant, kind = "phone, paper "+ext, kindPaper
			}
			rep.Rows = append(rep.Rows, measureFile(ctx, p, f, data, mime, variant, kind, ref))
		}
	}
	return rep, nil
}

func measureFile(ctx context.Context, p *ocr.Pipeline, f demoFile, data []byte, mime, variant, kind string, ref core.Entry) row {
	ctx, cancel := context.WithTimeout(ctx, service.BackgroundOCRTimeout)
	defer cancel()
	start := time.Now()
	r, err := p.Recognize(ctx, data, mime)
	d := time.Since(start)
	if err != nil {
		return row{Doc: f.Doc, Variant: variant, Kind: kind, Reason: ocr.Reason(err), Date: "–", Issuer: "–", Duration: d}
	}
	now := time.Now()
	return measureRow(f.Doc, variant, kind, ref, core.Verify(ref, r, now), core.Verify(withoutUnits(ref), r, now), r, d)
}

// reference finds the entry uploaded from the document of f: by file name
// for files, by content for text imports (they are all called text.txt).
// The entry comes without the cross-check of the second model: ocrcheck
// measures OCR alone, and with it core.Verify would count a value OCR did
// not find as confirmed by the model (source model).
func reference(f demoFile, files []demoFile, entries []core.Entry, demoDir string) (core.Entry, bool, error) {
	var names []string
	var texts []string
	for _, other := range files {
		if other.Doc != f.Doc {
			continue
		}
		if other.Extra {
			continue // only demo files name the document's entry
		}
		if other.variantName() == "text" {
			data, err := os.ReadFile(filepath.Join(demoDir, other.Path))
			if err != nil {
				return core.Entry{}, false, err
			}
			texts = append(texts, string(data))
		} else {
			names = append(names, other.Name)
		}
	}
	var hits []core.Entry
	for _, e := range entries {
		if e.File.MimeType == core.MimeText {
			if slices.ContainsFunc(texts, func(t string) bool { return strings.TrimSpace(t) == strings.TrimSpace(e.FullText) }) {
				hits = append(hits, e)
			}
		} else if slices.Contains(names, e.File.FileName) {
			hits = append(hits, e)
		}
	}
	switch len(hits) {
	case 0:
		return core.Entry{}, false, nil
	case 1:
		ref := hits[0] // a copy: the entry itself keeps its cross-check
		ref.Verification.CrossCheck = nil
		return ref, true, nil
	}
	ids := make([]string, len(hits))
	for i, h := range hits {
		ids[i] = h.ID
	}
	hint := ""
	if slices.ContainsFunc(hits, func(e core.Entry) bool { return e.UserID != hits[0].UserID }) {
		hint = " (in several accounts; choose one with -username)"
	}
	return core.Entry{}, false, fmt.Errorf("several entries for %s: %s%s", f.Doc, strings.Join(ids, ", "), hint)
}

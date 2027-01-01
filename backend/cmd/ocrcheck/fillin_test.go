package main

import (
	"bytes"
	"context"
	"errors"
	"io"
	"maps"
	"reflect"
	"slices"
	"strings"
	"testing"
	"time"

	"lifelog/backend/internal/core"
	ocrfake "lifelog/backend/internal/ocr/fake"
	"lifelog/backend/internal/service"
)

const owner = "6730aaaaaaaaaaaaaaaaaaaa"

// memStore is the database for fillIn: the entries as they are now (the
// run read its list at the start), their originals and stored words. Like
// store.Store, SaveCheck stores the verification and the words together,
// only on a ready entry at the revision read, and raises it; or it stores
// nothing. The hooks run in OpenFile, before or after the original is read:
// a tester changes or deletes the entry during its check.
type memStore struct {
	entries     map[string]core.Entry
	files       map[string][]byte // by file ID
	ocr         map[string]core.OCRResult
	wordsStored []string          // entry IDs whose words SaveCheck stored
	beforeOpen  map[string]func() // by file ID
	afterOpen   map[string]func() // by file ID
	readErr     error             // GetEntry fails with it
}

func newMemStore() *memStore {
	return &memStore{entries: map[string]core.Entry{}, files: map[string][]byte{}, ocr: map[string]core.OCRResult{},
		beforeOpen: map[string]func(){}, afterOpen: map[string]func(){}}
}

func (s *memStore) put(e core.Entry) {
	s.entries[e.ID] = e
	s.files[e.File.ID] = []byte("%PDF-1.4 synthetic")
}

// remove deletes the entry with its original and words, as deleting does.
func (s *memStore) remove(e core.Entry) {
	delete(s.ocr, e.ID)
	delete(s.files, e.File.ID)
	delete(s.entries, e.ID)
}

func (s *memStore) GetEntry(_ context.Context, userID, id string) (core.Entry, bool, error) {
	if s.readErr != nil {
		return core.Entry{}, false, s.readErr
	}
	e, ok := s.entries[id]
	if !ok || e.UserID != userID {
		return core.Entry{}, false, nil
	}
	if e.Rereading {
		e = e.ProcessingForm()
	}
	return e, true, nil
}

// reread puts the ready entry into the queue to read it again, and restore ends
// that without a new reading (store.RereadEntry, store.RestoreEntry).
func (s *memStore) reread(id string) {
	e := s.entries[id]
	e.Status, e.Rereading = core.EntryProcessing, true
	e.Revision++
	s.entries[id] = e
}

func (s *memStore) restore(id string) {
	e := s.entries[id]
	e.Status, e.Rereading, e.Error = core.EntryReady, false, &core.EntryErrorUnreadable
	s.entries[id] = e
}

func (s *memStore) OpenFile(_ context.Context, _, fileID string) (io.ReadCloser, int64, error) {
	if f := s.beforeOpen[fileID]; f != nil {
		f()
	}
	data, ok := s.files[fileID]
	if !ok {
		return nil, 0, core.ErrOriginalMissing
	}
	if f := s.afterOpen[fileID]; f != nil {
		f()
	}
	return io.NopCloser(bytes.NewReader(data)), int64(len(data)), nil
}

// ListUsers and OCRIDs: owner is the only account.
func (s *memStore) ListUsers(context.Context) ([]core.User, error) {
	return []core.User{{ID: owner}}, nil
}

// UserByUsername: the account "tester" is owner.
func (s *memStore) UserByUsername(_ context.Context, username string) (core.User, bool, error) {
	if username != "tester" {
		return core.User{}, false, nil
	}
	return core.User{ID: owner, Username: username}, true, nil
}

func (s *memStore) OCRIDs(context.Context, string) ([]string, error) {
	return slices.Sorted(maps.Keys(s.ocr)), nil
}

func (s *memStore) DeleteOCR(_ context.Context, _, id string) error {
	delete(s.ocr, id)
	return nil
}

func (s *memStore) SaveCheck(_ context.Context, userID, id string, revision int, v core.Verification, words *core.OCRResult) (bool, error) {
	e, ok := s.entries[id]
	if !ok || e.UserID != userID || core.StatusOrReady(e.Status) != core.EntryReady || e.Revision != revision {
		return false, nil
	}
	e.Verification = v
	e.Revision++
	s.entries[id] = e
	if words != nil {
		s.wordsStored = append(s.wordsStored, id)
		s.ocr[id] = *words
	}
	return true, nil
}

// pdfWords: the text layer of a synthetic lab report, one word per box.
func pdfWords(text string) core.OCRResult {
	r := core.OCRResult{Engine: "pdftotext test", Pages: []core.OCRPage{{Number: 1, Source: core.SourcePDFText, Width: 595, Height: 842}}}
	for l, line := range strings.Split(text, "\n") {
		for i, w := range strings.Fields(line) {
			r.Words = append(r.Words, core.OCRWord{Text: w, Source: core.SourcePDFText, Page: 1, Line: l,
				Box: core.Box{X: 0.1 * float64(i), Y: 0.03 * float64(l), W: 0.08, H: 0.02}})
		}
	}
	return r
}

// ldlEntry: a ready lab report of owner with the fact LDL 154 mg/dl as
// read, already checked once.
func ldlEntry(n int) core.Entry {
	unit := "mg/dl"
	id := strings.Repeat("0", 23) + string(rune('0'+n))
	return core.Entry{ID: id, UserID: owner, Module: "health", Type: "lab_report", Status: core.EntryReady,
		Facts:        []core.Fact{{ID: "f1", Name: "LDL", Value: "154", Unit: &unit}},
		File:         core.File{ID: strings.Repeat("f", 23) + string(rune('0'+n)), MimeType: core.MimePDF},
		Corrections:  []core.Correction{},
		Verification: core.Unchecked(core.ReasonOCRFailed)}
}

// corrected: e after a tester corrected LDL to 145 (one more revision).
func corrected(e core.Entry) core.Entry {
	c, _, err := core.Correct(e, core.Change{Facts: []core.FactChange{{ID: "f1", Value: ptrTo("145")}}},
		time.Date(2026, 12, 17, 10, 1, 0, 0, time.UTC))
	if err != nil {
		panic(err)
	}
	c.Verification = core.Verification{Status: core.VerificationChecked, Source: core.SourcePDFText, Engine: "of the correction",
		Total: 1, Corrected: 1, Fields: []core.FieldCheck{{Field: "facts.f1", Status: core.FieldCorrectedUnconfirmed}}}
	c.Revision = e.Revision + 1
	return c
}

func ptrTo(s string) *string { return &s }

func factStatus(v core.Verification) string {
	for _, f := range v.Fields {
		if f.Field == "facts.f1" {
			return f.Status
		}
	}
	return ""
}

func newVerifier(s *memStore) *service.Verifier {
	return service.NewVerifier(s, &ocrfake.Recognizer{Result: pdfWords("Labor Test\nLDL 154 mg/dl")})
}

// The run read its list at the start; testers change and delete entries
// before and during their check. A check is stored only for the entry as
// it is now, never over a correction, and no words stay without an entry.
func TestFillIn_EntriesChangedOrDeletedDuringTheRun(t *testing.T) {
	s := newMemStore()
	start := make([]core.Entry, 6)
	for i := range start {
		start[i] = ldlEntry(i + 1)
		s.put(start[i])
	}
	correctedBefore, deletedBefore, correctedDuring, deletedDuring, deletedBeforeOpen, unchanged :=
		start[0], start[1], start[2], start[3], start[4], start[5]

	// The entry corrected during its check has words stored by an earlier
	// check; they stay those words.
	earlier := pdfWords("LDL 154 mg/dl")
	earlier.Engine = "earlier check"
	s.ocr[correctedDuring.ID] = earlier

	// Before the run reaches them: one corrected to 145, one deleted.
	s.entries[correctedBefore.ID] = corrected(correctedBefore)
	s.remove(deletedBefore)
	// During their check: one corrected after its original was read, one
	// deleted after its original was read, one deleted before.
	s.afterOpen[correctedDuring.File.ID] = func() { s.entries[correctedDuring.ID] = corrected(correctedDuring) }
	s.afterOpen[deletedDuring.File.ID] = func() { s.remove(deletedDuring) }
	s.beforeOpen[deletedBeforeOpen.File.ID] = func() { s.remove(deletedBeforeOpen) }

	var out bytes.Buffer
	if _, err := fillIn(context.Background(), &out, s, newVerifier(s), start, true, true, false); err != nil {
		t.Fatalf("run stopped: %v\n%s", err, out.String())
	}

	// Corrected before its check: checked with 145, which is not in the
	// original; never "confirmed" from the value read at the start.
	if got := s.entries[correctedBefore.ID]; factStatus(got.Verification) != core.FieldCorrectedUnconfirmed ||
		got.Verification.Engine != "pdftotext test" || got.Revision != 2 {
		t.Errorf("corrected before: facts.f1 %q, engine %q, revision %d; want %s, checked now, 2",
			factStatus(got.Verification), got.Verification.Engine, got.Revision, core.FieldCorrectedUnconfirmed)
	}
	// Corrected during its check: the correction's verification stays.
	if got := s.entries[correctedDuring.ID]; got.Verification.Engine != "of the correction" || got.Revision != 1 {
		t.Errorf("corrected during: verification %+v, revision %d; want the correction's, 1", got.Verification, got.Revision)
	}
	// Its check was not stored, so neither are its words: the next
	// correction checks against the words the stored verification refers to.
	if w, ok := s.ocr[correctedDuring.ID]; !ok || w.Engine != "earlier check" {
		t.Errorf("corrected during: words %v from %q; want those of the earlier check", ok, w.Engine)
	}
	// Unchanged: checked and stored.
	if got := s.entries[unchanged.ID]; factStatus(got.Verification) != core.FieldConfirmed || got.Revision != 1 {
		t.Errorf("unchanged: facts.f1 %q, revision %d; want confirmed, 1", factStatus(got.Verification), got.Revision)
	}
	// Deleted: no words, and the one deleted before its check was not even
	// read.
	for _, e := range []core.Entry{deletedBefore, deletedDuring, deletedBeforeOpen} {
		if _, ok := s.ocr[e.ID]; ok {
			t.Errorf("%s: words stored for a deleted entry", e.ID)
		}
		if _, ok := s.entries[e.ID]; ok {
			t.Errorf("%s: deleted entry exists again", e.ID)
		}
	}
	for _, id := range s.wordsStored {
		if id == deletedBefore.ID || id == deletedBeforeOpen.ID {
			t.Errorf("%s: words stored for an entry that was gone before its check", id)
		}
	}

	text := out.String()
	for _, want := range []string{
		// The corrected entry's result reads the same before and after
		// (0 of 1 confirmed), the unchanged one goes from unchecked to
		// checked.
		"Stored for 2 entries (1 changed).",
		"Skipped: 1 changed and 3 deleted since the run started; nothing stored for them.",
		deletedBefore.ID + "  deleted since the run started, skipped",
		deletedBeforeOpen.ID + "  deleted during its check, skipped",
		"not stored: the entry changed during its check",
		"not stored: the entry was deleted during its check",
	} {
		if !strings.Contains(text, want) {
			t.Errorf("output without %q:\n%s", want, text)
		}
	}
	// Only IDs, types and counts: no names or values.
	for _, value := range []string{"LDL", "145", "154", "mg/dl"} {
		if strings.Contains(text, value) {
			t.Errorf("output contains %q:\n%s", value, text)
		}
	}
}

// The program that reads the originals fails or runs out of time during a
// recheck. That says nothing about the values: an entry checked earlier
// keeps its check and its words, and the output says so. An entry without
// a check gets the reason, as before.
func TestFillIn_OriginalNotReadThisTime(t *testing.T) {
	for _, write := range []bool{false, true} {
		s := newMemStore()
		checked, unchecked := ldlEntry(1), ldlEntry(2)
		checked.Verification = core.Verify(checked, pdfWords("LDL 154 mg/dl"), time.Date(2026, 12, 17, 10, 0, 0, 0, time.UTC))
		unchecked.Verification = core.Unchecked(core.ReasonNotRun)
		s.put(checked)
		s.put(unchecked)
		s.ocr[checked.ID] = pdfWords("LDL 154 mg/dl")

		var out bytes.Buffer
		v := service.NewVerifier(s, &ocrfake.Recognizer{Err: context.DeadlineExceeded})
		if _, err := fillIn(context.Background(), &out, s, v, []core.Entry{checked, unchecked}, true, write, false); err != nil {
			t.Fatal(err)
		}
		if got := s.entries[checked.ID]; factStatus(got.Verification) != core.FieldConfirmed || got.Revision != 0 || len(s.ocr) != 1 {
			t.Errorf("write %v: facts.f1 %q, revision %d, words of %d entries; want the earlier check", write, factStatus(got.Verification), got.Revision, len(s.ocr))
		}
		summary, reason := "Dry run: nothing was written (1 would change).", core.ReasonNotRun
		if write {
			summary, reason = "Stored for 1 entries (1 changed).", core.ReasonOCRFailed
		}
		if got := s.entries[unchecked.ID].Verification.Reason; got != reason {
			t.Errorf("write %v: entry without a check has reason %q, want %q", write, got, reason)
		}
		for _, want := range []string{summary, "Kept: the earlier check of 1 entries"} {
			if !strings.Contains(out.String(), want) {
				t.Errorf("write %v: output without %q:\n%s", write, want, out.String())
			}
		}
	}
}

// deletingStore lets the real service.Deleter delete in memStore. Its
// DeleteFile pauses the delete after the original is removed and before
// the entry is: it reports on fileGone and goes on only after resume, as
// when the run meets the entry between these two steps.
type deletingStore struct {
	*memStore
	fileGone chan struct{}
	resume   chan struct{}
}

func (s deletingStore) DeleteChunks(context.Context, string, string) error { return nil }

func (s deletingStore) DeleteFile(_ context.Context, _, id string) error {
	delete(s.files, id)
	s.fileGone <- struct{}{}
	<-s.resume
	return nil
}

func (s deletingStore) DeleteEntry(_ context.Context, userID, id string) (bool, error) {
	e, ok := s.entries[id]
	if !ok || e.UserID != userID {
		return false, nil
	}
	delete(s.entries, id)
	return true, nil
}

// A tester deletes an entry while the run checks it: the delete has
// removed the original but not yet the entry. Whether the delete finishes
// during the next check or only during the measurement, after the last
// check: the run stores nothing for the entry, does not report its original
// as missing and ends without an error.
func TestParts_DeleteBetweenOriginalAndEntry(t *testing.T) {
	for _, tc := range []struct {
		name string
		last bool // the deleted entry is the last one checked
	}{
		{"finishes during the next check", false},
		{"finishes during the measurement", true},
	} {
		t.Run(tc.name, func(t *testing.T) {
			ctx := context.Background()
			s := newMemStore()
			gone, other := ldlEntry(1), ldlEntry(2)
			s.put(gone)
			s.put(other)
			d := deletingStore{memStore: s, fileGone: make(chan struct{}), resume: make(chan struct{})}
			deleted := make(chan error)
			go func() { deleted <- service.NewDeleter(d).Delete(ctx, owner, gone.ID) }()
			<-d.fileGone // the original is gone, the entry not yet
			finish := func() {
				d.resume <- struct{}{}
				if err := <-deleted; err != nil {
					t.Errorf("delete: %v", err)
				}
			}
			entries := []core.Entry{gone, other}
			measurement := func() error { return nil }
			if tc.last {
				entries = []core.Entry{other, gone}
				measurement = func() error { finish(); return nil }
			} else {
				s.beforeOpen[other.File.ID] = finish
			}

			var out bytes.Buffer
			if err := parts(ctx, &out, s, newVerifier(s), entries, true, true, false, measurement); err != nil {
				t.Errorf("run failed: %v", err)
			}
			if got := s.entries[other.ID]; got.Revision != 1 || factStatus(got.Verification) != core.FieldConfirmed {
				t.Errorf("other entry: revision %d, facts.f1 %q; want checked and stored", got.Revision, factStatus(got.Verification))
			}
			if _, ok := s.ocr[gone.ID]; ok {
				t.Error("words stored for the deleted entry")
			}
			text := out.String()
			if !strings.Contains(text, "Stored for 1 entries (1 changed).") {
				t.Errorf("other entry not stored:\n%s", text)
			}
			for _, not := range []string{gone.ID, "not checked", "Not checked"} {
				if strings.Contains(text, not) {
					t.Errorf("a completed delete is reported (%q):\n%s", not, text)
				}
			}
		})
	}
}

// An entry whose original is missing while the entry stays: the run goes
// on, stores the other entries and prints its summary with the entry apart;
// then it ends with an error, because that original is really missing.
func TestParts_OriginalMissingIsReportedAtTheEnd(t *testing.T) {
	s := newMemStore()
	lost, next := ldlEntry(1), ldlEntry(2)
	s.put(lost)
	s.put(next)
	delete(s.files, lost.File.ID)

	var out bytes.Buffer
	err := parts(context.Background(), &out, s, newVerifier(s), []core.Entry{lost, next}, true, true, false, func() error {
		if strings.Contains(out.String(), lost.ID) {
			t.Errorf("reported before the end of the run:\n%s", out.String())
		}
		return nil
	})
	text := out.String()
	if !errors.Is(err, core.ErrOriginalMissing) || !strings.Contains(err.Error(), lost.ID) {
		t.Errorf("err = %v, want the missing original of %s", err, lost.ID)
	}
	if got := s.entries[next.ID]; got.Revision != 1 {
		t.Errorf("next entry: revision %d, want 1 (checked and stored)", got.Revision)
	}
	if got := s.entries[lost.ID]; got.Revision != 0 || got.Verification.Reason != core.ReasonOCRFailed {
		t.Errorf("entry without its original changed: revision %d, verification %+v", got.Revision, got.Verification)
	}
	for _, want := range []string{
		lost.ID + "  original missing, not checked",
		"Stored for 1 entries (1 changed).",
		"Original missing for 1 entries",
		"Not checked: 1 entries whose original is missing.",
	} {
		if !strings.Contains(text, want) {
			t.Errorf("output without %q:\n%s", want, text)
		}
	}
}

// A missing original ends the run with an error, but only after its other
// parts: the words without an entry and the measurement are still reported.
// An error of a later part does not hide the missing original.
func TestParts_OriginalMissing(t *testing.T) {
	errMeasure := errors.New("measurement failed")
	for _, tc := range []struct {
		name    string
		measure error
	}{
		{"other parts succeed", nil},
		{"measurement fails too", errMeasure},
	} {
		t.Run(tc.name, func(t *testing.T) {
			s := newMemStore()
			lost, next := ldlEntry(1), ldlEntry(2)
			s.put(lost)
			s.put(next)
			delete(s.files, lost.File.ID)
			const orphan = "00000000000000000000000a"
			s.ocr[orphan] = pdfWords("left behind")

			var out bytes.Buffer
			measured := 0
			err := parts(context.Background(), &out, s, newVerifier(s), []core.Entry{lost, next}, true, true, false,
				func() error { measured++; return tc.measure })
			if !errors.Is(err, core.ErrOriginalMissing) || !strings.Contains(err.Error(), lost.ID) {
				t.Errorf("err = %v, want the missing original of %s", err, lost.ID)
			}
			if tc.measure != nil && !errors.Is(err, tc.measure) {
				t.Errorf("err = %v, want also %v", err, tc.measure)
			}
			if measured != 1 {
				t.Errorf("measurement ran %d times, want once", measured)
			}
			text := out.String()
			for _, want := range []string{
				"Not checked: 1 entries whose original is missing.",
				"Stored words: 2, WITHOUT an entry: " + orphan + " (not deleted)",
			} {
				if !strings.Contains(text, want) {
					t.Errorf("output without %q:\n%s", want, text)
				}
			}
		})
	}
}

// The list of entries is read at the start. Words of an entry uploaded
// since then, read or still being read, are not words without an entry.
func TestOrphans_EntryUploadedDuringTheRun(t *testing.T) {
	s := newMemStore()
	known, uploaded, processing := ldlEntry(1), ldlEntry(2), ldlEntry(3)
	processing.Status = core.EntryProcessing
	const orphan = "00000000000000000000000a"
	for _, e := range []core.Entry{known, uploaded, processing} {
		s.put(e)
		s.ocr[e.ID] = pdfWords("LDL 154 mg/dl")
	}
	report := func() string {
		t.Helper()
		var out bytes.Buffer
		if err := orphans(context.Background(), &out, s, []core.Entry{known}); err != nil {
			t.Fatal(err)
		}
		return strings.TrimSpace(out.String())
	}
	if got, want := report(), "Stored words: 3, none without an entry."; got != want {
		t.Errorf("report %q, want %q", got, want)
	}
	s.ocr[orphan] = pdfWords("left behind")
	if got, want := report(), "Stored words: 4, WITHOUT an entry: "+orphan+" (not deleted)"; got != want {
		t.Errorf("report %q, want %q", got, want)
	}

	// Without an answer nothing is named.
	s.readErr = errors.New("connection lost")
	var out bytes.Buffer
	if err := orphans(context.Background(), &out, s, []core.Entry{known}); !errors.Is(err, s.readErr) || out.Len() != 0 {
		t.Errorf("err = %v, output %q; want %v and no report", err, out.String(), s.readErr)
	}
}

// Any other error of the fill-in part (here the interrupted run) still
// stops the run before the other parts.
func TestParts_OtherErrorStops(t *testing.T) {
	s := newMemStore()
	e := ldlEntry(1)
	s.put(e)
	s.readErr = context.Canceled

	var out bytes.Buffer
	err := parts(context.Background(), &out, s, newVerifier(s), []core.Entry{e}, true, true, false,
		func() error { t.Error("measurement ran"); return nil })
	if !errors.Is(err, context.Canceled) {
		t.Errorf("err = %v, want %v", err, context.Canceled)
	}
	if strings.Contains(out.String(), "Stored words") {
		t.Errorf("orphan report ran:\n%s", out.String())
	}
}

// Without -write nothing is stored; an entry deleted since the start is
// still skipped and counted.
func TestFillIn_DryRunSkipsDeletedEntries(t *testing.T) {
	s := newMemStore()
	kept, deleted := ldlEntry(1), ldlEntry(2)
	s.put(kept)
	s.put(deleted)
	s.remove(deleted)

	var out bytes.Buffer
	if _, err := fillIn(context.Background(), &out, s, newVerifier(s), []core.Entry{kept, deleted}, true, false, false); err != nil {
		t.Fatal(err)
	}
	if len(s.wordsStored) != 0 || s.entries[kept.ID].Revision != 0 {
		t.Errorf("dry run wrote: words for %v, revision %d", s.wordsStored, s.entries[kept.ID].Revision)
	}
	text := out.String()
	for _, want := range []string{"Dry run: nothing was written (1 would change).", "Skipped: 0 changed and 1 deleted since the run started"} {
		if !strings.Contains(text, want) {
			t.Errorf("output without %q:\n%s", want, text)
		}
	}
}

// An entry that is being read again when the run reaches it has no values to
// check, in every mode: its original is not opened, and nothing is stored. If the
// new reading fails, the entry has the check it had.
func TestFillIn_SkipsEntriesBeingReadAgain(t *testing.T) {
	for _, mode := range []struct {
		name                  string
		recheck, write, units bool
	}{
		{"fill in", false, false, false}, {"fill in, write", false, true, false},
		{"recheck", true, false, false}, {"recheck, write", true, true, false},
		{"units", false, false, true},
	} {
		t.Run(mode.name, func(t *testing.T) {
			s := newMemStore()
			e, other := ldlEntry(1), ldlEntry(2)
			if mode.recheck || mode.units {
				e.Verification = core.Verify(e, pdfWords("LDL 154 mg/dl"), time.Date(2026, 12, 17, 10, 0, 0, 0, time.UTC))
				e.Verification.CrossCheck = &core.CrossCheck{Model: "m", Agreed: []string{"facts.f1"}}
			} else {
				e.Verification, other.Verification = core.Unchecked(core.ReasonNotRun), core.Unchecked(core.ReasonNotRun)
			}
			s.put(e)
			s.put(other)
			s.reread(e.ID)
			s.beforeOpen[e.File.ID] = func() { t.Error("original opened") }

			var out bytes.Buffer
			if _, err := fillIn(context.Background(), &out, s, newVerifier(s), []core.Entry{e, other}, mode.recheck, mode.write, mode.units); err != nil {
				t.Fatal(err)
			}
			s.restore(e.ID)
			if got := s.entries[e.ID]; !reflect.DeepEqual(got.Verification, e.Verification) || got.Revision != 1 {
				t.Errorf("verification %+v, revision %d; want the one before, 1", got.Verification, got.Revision)
			}
			// The run goes on with the next entry.
			var stored []string
			if mode.write {
				stored = []string{other.ID}
			}
			if !slices.Equal(s.wordsStored, stored) {
				t.Errorf("words stored for %v, want %v", s.wordsStored, stored)
			}
			for _, want := range []string{
				"  " + e.ID + "  being read again, skipped\n",
				"Skipped: 1 changed and 0 deleted since the run started",
			} {
				if !strings.Contains(out.String(), want) {
					t.Errorf("output without %q:\n%s", want, out.String())
				}
			}
			if n := strings.Count(out.String(), e.ID); n != 1 {
				t.Errorf("%d lines with the ID, want 1:\n%s", n, out.String())
			}
		})
	}
}

// An entry that starts to be read again during its check keeps the check before,
// also if the new reading has failed by the time the check is stored.
func TestFillIn_ReadAgainDuringTheCheck(t *testing.T) {
	for _, restored := range []bool{false, true} {
		s := newMemStore()
		e := ldlEntry(1)
		e.Verification = core.Verify(e, pdfWords("LDL 145 mg/dl"), time.Date(2026, 12, 17, 10, 0, 0, 0, time.UTC))
		e.Verification.CrossCheck = &core.CrossCheck{Model: "m", Agreed: []string{}}
		s.put(e)
		s.afterOpen[e.File.ID] = func() {
			s.reread(e.ID)
			if restored {
				s.restore(e.ID)
			}
		}
		var out bytes.Buffer
		if _, err := fillIn(context.Background(), &out, s, newVerifier(s), []core.Entry{e}, true, true, false); err != nil {
			t.Fatal(err)
		}
		if got := s.entries[e.ID]; !reflect.DeepEqual(got.Verification, e.Verification) || len(s.wordsStored) != 0 {
			t.Errorf("restored %v: verification %+v, words for %v; want the check before", restored, got.Verification, s.wordsStored)
		}
		for _, want := range []string{"not stored: the entry changed during its check", "Skipped: 1 changed and 0 deleted"} {
			if !strings.Contains(out.String(), want) {
				t.Errorf("restored %v: output without %q:\n%s", restored, want, out.String())
			}
		}
	}
}

// Filling in (without -recheck): an entry another run checked since the
// start no longer needs a check and is skipped.
func TestFillIn_SkipsEntriesCheckedSinceTheStart(t *testing.T) {
	s := newMemStore()
	e := ldlEntry(1)
	e.Verification = core.Unchecked(core.ReasonNotRun)
	s.put(e)
	now := e
	now.Verification = core.Verification{Status: core.VerificationChecked, Source: core.SourcePDFText, Engine: "other run", Fields: []core.FieldCheck{}}
	now.Revision = 1
	s.entries[e.ID] = now

	var out bytes.Buffer
	if _, err := fillIn(context.Background(), &out, s, newVerifier(s), []core.Entry{e}, false, true, false); err != nil {
		t.Fatal(err)
	}
	if got := s.entries[e.ID]; got.Verification.Engine != "other run" || got.Revision != 1 || len(s.wordsStored) != 0 {
		t.Errorf("verification %+v, revision %d, words for %v; want the other run's, nothing written", got.Verification, got.Revision, s.wordsStored)
	}
	if !strings.Contains(out.String(), e.ID+"  checked since the run started, skipped") {
		t.Errorf("output:\n%s", out.String())
	}
}

// -units checks every entry again, stores nothing and lists what stands in
// place of the units, counted over all entries. Of the entries themselves
// the list has nothing.
func TestFillIn_Units(t *testing.T) {
	s := newMemStore()
	entries := []core.Entry{ldlEntry(1), ldlEntry(2), ldlEntry(3)}
	entries[2].Facts[0].Value = "155" // not in the row: not the unit's fault
	for _, e := range entries {
		s.put(e)
	}
	v := service.NewVerifier(s, &ocrfake.Recognizer{Result: pdfWords("Musterlabor\nLDL 154 Musterwort")})
	var out bytes.Buffer
	if _, err := fillIn(context.Background(), &out, s, v, entries, false, false, true); err != nil {
		t.Fatal(err)
	}
	_, list, _ := strings.Cut(out.String(), "Units not found in the row of their value:\n")
	if want := "  mg/dl  read as  (other word)  2\n\n"; list != want {
		t.Errorf("list %q, want %q in\n%s", list, want, out.String())
	}
	for _, private := range []string{"154", "155", "LDL", "Muster", entries[0].File.ID} {
		if strings.Contains(out.String(), private) {
			t.Errorf("the output has %q:\n%s", private, out.String())
		}
	}
	if len(s.ocr) != 0 || len(s.wordsStored) != 0 {
		t.Error("-units stored something")
	}
	// An error in the middle of the run: what was counted until then is listed.
	out.Reset()
	s.beforeOpen[entries[1].File.ID] = func() { s.readErr = errors.New("connection lost") }
	if _, err := fillIn(context.Background(), &out, s, v, entries, false, false, true); err == nil {
		t.Error("no error")
	}
	if !strings.Contains(out.String(), "\n  mg/dl  read as  (other word)  2\n") {
		t.Errorf("list after an error:\n%s", out.String())
	}
	if err := run(options{units: true, write: true}); err == nil || !strings.Contains(err.Error(), "-units") {
		t.Errorf("-units with -write: %v, want refused", err)
	}
}

func TestPrintMissedUnits(t *testing.T) {
	var out bytes.Buffer
	printMissedUnits(&out, map[core.MissedUnit]int{
		{Unit: "µg/l", Read: "wg/l"}: 12, {Unit: "µg/l", Read: "(no word)"}: 3, {Unit: "T/l", Read: "TA"}: 3,
	})
	want := "Units not found in the row of their value:\n" +
		"  µg/l  read as  \"wg/l\"  12\n  T/l  read as  \"TA\"  3\n  µg/l  read as  (no word)  3\n\n"
	if out.String() != want {
		t.Errorf("got:\n%s\nwant:\n%s", out.String(), want)
	}
}

// A recheck says for every entry and in the sum where the values come from: only
// counts. A value both models read the same is confirmed, but the original does
// not show it.
func TestFillIn_SaysWhatIsReallyOpen(t *testing.T) {
	s := newMemStore()
	three, one := ldlEntry(1), ldlEntry(2)
	unit := "mg/dl"
	three.Facts = append(three.Facts,
		core.Fact{ID: "f2", Name: "HDL", Value: "48", Unit: &unit},
		core.Fact{ID: "f3", Name: "Triglyceride", Value: "165", Unit: &unit})
	three.Verification.CrossCheck = &core.CrossCheck{Model: "m", Agreed: []string{"facts.f1", "facts.f2"}}
	s.put(three)
	s.put(one)

	var out bytes.Buffer
	if _, err := fillIn(context.Background(), &out, s, newVerifier(s), []core.Entry{three, one}, true, false, false); err != nil {
		t.Fatal(err)
	}
	for _, want := range []string{
		"2 of 3 confirmed, 5 words; found in the original 1, else read the same by both models 1, open 1\n",
		"1 of 1 confirmed, 5 words; found in the original 1, else read the same by both models 0, open 0\n",
		"All values: found in the original 2, else read the same by both models 1, open 1.\n",
	} {
		if !strings.Contains(out.String(), want) {
			t.Errorf("output without %q:\n%s", want, out.String())
		}
	}
	for _, not := range []string{"HDL", "48", "165"} {
		if strings.Contains(out.String(), not) {
			t.Errorf("output contains %q:\n%s", not, out.String())
		}
	}

	// Filling in old entries says it as before.
	out.Reset()
	if _, err := fillIn(context.Background(), &out, s, newVerifier(s), []core.Entry{one}, false, false, false); err != nil {
		t.Fatal(err)
	}
	if strings.Contains(out.String(), "open") {
		t.Errorf("fill in:\n%s", out.String())
	}
}

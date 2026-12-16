// readcheck compares reading models on synthetic documents with known
// values (plan of 30.11., point F, step 5). For every file in -dir (PDF,
// JPEG, PNG) there is a FILE.truth.json with the values that are really
// in it. Every model reads every file once, as the upload does
// (ReadDocument, module health), without a fallback model, so each
// result belongs to exactly that model. It costs one model call per
// model and file; nothing is stored.
//
//	go run ./cmd/readcheck
//	go run ./cmd/readcheck -models gemini-3.1-flash-lite,gemini-3.8-flash -out ../docs/ocr/2026-12-02-models.md
//
// Per model and file: values read correctly, wrong value, wrong unit,
// missing, invented (not in the document), wrong lab mark (H/L), and the
// time.
//
// Models starting with "claude-" are read by Claude (ANTHROPIC_API_KEY in
// .env), all others by Gemini; "claude-sonnet-5-5+values" reads without the
// full text, as the cross-check does. -pair names two models: for every true value
// it shows whether both read the same, and whether that shared value is
// right. That is the rule of the cross-check: a value counts as safe when
// both models agree, so "both the same but wrong" is the number that must
// stay at zero.
//
//	go run ./cmd/readcheck -models gemini-3.1-flash-lite,claude-haiku-5-5,claude-sonnet-5-5 -pair gemini-3.1-flash-lite,claude-sonnet-5-5
package main

import (
	"context"
	"encoding/json"
	"flag"
	"fmt"
	"os"
	"os/signal"
	"path/filepath"
	"slices"
	"strings"
	"time"
	"unicode"

	"lifelog/backend/internal/config"
	"lifelog/backend/internal/core"
	"lifelog/backend/internal/llm/claude"
	"lifelog/backend/internal/llm/gemini"
)

type truthFact struct {
	Name  string `json:"name"`
	Value string `json:"value"`
	Unit  string `json:"unit"`
	Flag  string `json:"flag"` // the lab's mark (H/L), "" if none
}

type truth struct {
	DocumentDate string      `json:"documentDate"`
	Issuer       string      `json:"issuer"`
	Facts        []truthFact `json:"facts"`
}

type result struct {
	model, file                           string
	total, correct, wrongValue, wrongUnit int
	missing, invented, wrongFlag          int
	dateOK                                bool
	took                                  time.Duration
	err                                   error
	examples                              []string
	// got: per true value (by its name) what the model read, normalized
	// as "value|unit|flag"; missing if the model did not read it.
	got        map[string]string
	facts      []truthFact
	extraction core.Extraction
}

func main() {
	models := flag.String("models", "gemini-3.1-flash-lite,claude-haiku-5-5,claude-sonnet-5-5", "comma-separated models to compare (claude-* via ANTHROPIC_API_KEY)")
	pair := flag.String("pair", "gemini-3.1-flash-lite,claude-sonnet-5-5", "two models to cross-check (both must be in -models); empty for none")
	dir := flag.String("dir", "testdata/readcheck", "folder with the documents and their .truth.json")
	out := flag.String("out", "", "also write the report as Markdown to this file")
	series := flag.Bool("series", false, "show extracted names and reviewed series per model (synthetic files only)")
	flag.Parse()
	if err := run(strings.Split(*models, ","), *pair, *dir, *out, *series); err != nil {
		fmt.Fprintln(os.Stderr, "Error:", err)
		os.Exit(1)
	}
}

func run(models []string, pair, dir, out string, series bool) error {
	if err := config.LoadDotenv(); err != nil {
		return err
	}
	c, err := config.Load(os.Getenv)
	if err != nil {
		return err
	}
	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt)
	defer stop()

	files, err := documents(dir)
	if err != nil {
		return err
	}
	newReader := func(m string) (reader, error) {
		if strings.HasPrefix(m, "claude-") {
			// "claude-…+values": without the full text, as the cross-check
			// reads (claude.ReadValues).
			name, valuesOnly := strings.CutSuffix(m, "+values")
			return claude.New(claude.Settings{APIKey: os.Getenv("ANTHROPIC_API_KEY"), Model: name, ValuesOnly: valuesOnly})
		}
		return gemini.New(ctx, gemini.Settings{APIKey: c.GeminiKey, Model: m, EmbeddingModel: c.GeminiEmbeddingModel})
	}
	results, err := checkModels(ctx, models, files, newReader)
	if err != nil {
		return err
	}
	warnings := truthWarnings(results)
	fmt.Print(warnings)
	cross := ""
	if pair = strings.TrimSpace(pair); pair != "" {
		a, b, ok := strings.Cut(pair, ",")
		if !ok {
			return fmt.Errorf("-pair needs two models, separated by a comma")
		}
		cross = crossCheck(results, strings.TrimSpace(a), strings.TrimSpace(b))
		fmt.Print("\n" + cross)
	}
	grouping := ""
	if series {
		grouping = seriesReport(results)
		fmt.Print(grouping)
	}
	if out != "" {
		return os.WriteFile(out, []byte(markdown(results)+"\n"+warnings+cross+grouping), 0o644)
	}
	return nil
}

func checkModels(ctx context.Context, models, files []string, newReader func(string) (reader, error)) ([]result, error) {
	// Complete setup before spending quota on any document.
	type modelReader struct {
		name   string
		client reader
	}
	readers := make([]modelReader, 0, len(models))
	for _, m := range models {
		m = strings.TrimSpace(m)
		g, err := newReader(m)
		if err != nil {
			return nil, fmt.Errorf("initialize reader for %q: %w", m, err)
		}
		readers = append(readers, modelReader{m, g})
	}

	fmt.Printf("%d documents × %d models = %d model calls\n\n", len(files), len(models), len(files)*len(models))
	var results []result
	for _, model := range readers {
		for _, f := range files {
			r := check(ctx, model.client, model.name, f)
			results = append(results, r)
			fmt.Println(line(r))
			for _, ex := range r.examples {
				fmt.Println("    " + ex)
			}
		}
	}
	return results, nil
}

// crossCheck compares two models value by value against the truth, per
// document: both read the same and it is right (safe, no "!"), both the
// same but wrong (dangerous: would pass unmarked), different (→ "!"), and
// at least one did not read the value (→ "!").
func crossCheck(rs []result, a, b string) string {
	byKey := map[[2]string]result{}
	for _, r := range rs {
		byKey[[2]string{r.model, r.file}] = r
	}
	var sb strings.Builder
	fmt.Fprintf(&sb, "Cross-check %s + %s\n\n| Dokument | gleich & richtig | gleich & FALSCH | verschieden (!) | fehlt bei einem (!) |\n|---|---|---|---|---|\n", a, b)
	for _, ra := range rs {
		if ra.model != a {
			continue
		}
		rb, ok := byKey[[2]string{b, ra.file}]
		if !ok {
			continue
		}
		if ra.err != nil || rb.err != nil {
			fmt.Fprintf(&sb, "| %s | Fehler bei einem Modell | | | |\n", ra.file)
			continue
		}
		var sameRight, sameWrong, differ, missing int
		for _, f := range ra.facts {
			ga, okA := ra.got[f.Name]
			gb, okB := rb.got[f.Name]
			switch {
			case !okA || !okB:
				missing++
			case ga != gb:
				differ++
			case ga == norm(f.Value)+"|"+norm(f.Unit)+"|"+norm(f.Flag):
				sameRight++
			default:
				sameWrong++
			}
		}
		fmt.Fprintf(&sb, "| %s | %d | %d | %d | %d |\n", ra.file, sameRight, sameWrong, differ, missing)
	}
	return sb.String()
}

// documents lists the files that have a truth file next to them.
func documents(dir string) ([]string, error) {
	entries, err := os.ReadDir(dir)
	if err != nil {
		return nil, err
	}
	var files []string
	for _, e := range entries {
		name := e.Name()
		if mimeOf(name) == "" {
			continue
		}
		if _, err := os.Stat(truthPath(filepath.Join(dir, name))); err == nil {
			files = append(files, filepath.Join(dir, name))
		}
	}
	if len(files) == 0 {
		return nil, fmt.Errorf("no documents with a .truth.json in %s", dir)
	}
	return files, nil
}

func truthPath(file string) string {
	return strings.TrimSuffix(file, filepath.Ext(file)) + ".truth.json"
}

func mimeOf(name string) string {
	switch strings.ToLower(filepath.Ext(name)) {
	case ".pdf":
		return "application/pdf"
	case ".jpg", ".jpeg":
		return "image/jpeg"
	case ".png":
		return "image/png"
	}
	return ""
}

type reader interface {
	ReadDocument(ctx context.Context, data []byte, mimeType string, allowedTypes []string) (core.Extraction, error)
}

func check(ctx context.Context, g reader, model, file string) result {
	r := result{model: model, file: filepath.Base(file)}
	var t truth
	raw, err := os.ReadFile(truthPath(file))
	if err == nil {
		err = json.Unmarshal(raw, &t)
	}
	if err != nil {
		r.err = fmt.Errorf("truth: %w", err)
		return r
	}
	r.facts = t.Facts
	data, err := os.ReadFile(file)
	if err != nil {
		r.err = err
		return r
	}
	start := time.Now()
	x, err := g.ReadDocument(ctx, data, mimeOf(file), core.AllowedTypes(core.DefaultModule))
	r.took = time.Since(start)
	if err != nil {
		r.err = err
		return r
	}
	r.total = len(t.Facts)
	r.extraction = x
	r.dateOK = x.DocumentDate != nil && *x.DocumentDate == t.DocumentDate
	compare(&r, t.Facts, x.Facts)
	return r
}

// compare matches every true value with the extracted value of the same
// name (normalized, so "Hämoglobin (Hb)" matches "Hämoglobin"). Each
// extracted value is used once.
func compare(r *result, want []truthFact, got []core.ExtractedFact) {
	used := make([]bool, len(got))
	for _, w := range want {
		i := slices.IndexFunc(got, func(g core.ExtractedFact) bool { return sameName(w.Name, g.Name) })
		for i >= 0 && used[i] {
			j := slices.IndexFunc(got[i+1:], func(g core.ExtractedFact) bool { return sameName(w.Name, g.Name) })
			if j < 0 {
				i = -1
				break
			}
			i += 1 + j
		}
		if i < 0 {
			r.missing++
			r.note("fehlt: %s %s %s", w.Name, w.Value, w.Unit)
			continue
		}
		used[i] = true
		g := got[i]
		unit := ""
		if g.Unit != nil {
			unit = *g.Unit
		}
		if r.got == nil {
			r.got = map[string]string{}
		}
		gotFlag := ""
		if g.Flag != nil {
			gotFlag = *g.Flag
		}
		r.got[w.Name] = norm(g.Value) + "|" + norm(unit) + "|" + norm(gotFlag)
		switch {
		case norm(g.Value) != norm(w.Value):
			r.wrongValue++
			r.note("falscher Wert: %s %q statt %q", w.Name, g.Value, w.Value)
		case norm(unit) != norm(w.Unit):
			r.wrongUnit++
			r.note("andere Einheit: %s %q statt %q", w.Name, unit, w.Unit)
		default:
			r.correct++
		}
		flag := ""
		if g.Flag != nil {
			flag = *g.Flag
		}
		if norm(flag) != norm(w.Flag) {
			r.wrongFlag++
			r.note("Kennzeichen: %s %q statt %q", w.Name, flag, w.Flag)
		}
	}
	for i, g := range got {
		if !used[i] {
			r.invented++
			r.note("zusätzlich: %s %s", g.Name, g.Value)
		}
	}
}

func (r *result) note(format string, args ...any) {
	if len(r.examples) < 6 {
		r.examples = append(r.examples, fmt.Sprintf(format, args...))
	}
}

// norm: lower case, without spaces, decimal comma as point, micro sign as µ.
func norm(s string) string {
	s = strings.ToLower(strings.ReplaceAll(s, "µ", "μ"))
	s = strings.Map(func(r rune) rune {
		if unicode.IsSpace(r) {
			return -1
		}
		if r == ',' {
			return '.'
		}
		return r
	}, s)
	return s
}

// sameName: the normalized names are equal, or one starts with the other
// followed by a space or bracket ("Hämoglobin (Hb)").
func sameName(want, got string) bool {
	w, g := strings.ToLower(strings.TrimSpace(want)), strings.ToLower(strings.TrimSpace(got))
	if w == g {
		return true
	}
	for _, p := range [][2]string{{w, g}, {g, w}} {
		if strings.HasPrefix(p[1], p[0]+" ") || strings.HasPrefix(p[1], p[0]+"(") {
			return true
		}
	}
	return false
}

func line(r result) string {
	if r.err != nil {
		return fmt.Sprintf("%-24s %-44s FEHLER nach %.0f s: %v", r.model, r.file, r.took.Seconds(), r.err)
	}
	return fmt.Sprintf("%-24s %-44s richtig %2d/%d · falscher Wert %d · andere Einheit %d · fehlt %d · zusätzlich %d · Kennzeichen falsch %d · Datum %s · %.0f s",
		r.model, r.file, r.correct, r.total, r.wrongValue, r.wrongUnit, r.missing, r.invented, r.wrongFlag, yes(r.dateOK), r.took.Seconds())
}

func yes(b bool) string {
	if b {
		return "ok"
	}
	return "falsch"
}

func markdown(rs []result) string {
	var b strings.Builder
	b.WriteString("| Modell | Dokument | richtig | falscher Wert | andere Einheit | fehlt | zusätzlich | Kennzeichen falsch | Datum | Dauer |\n|---|---|---|---|---|---|---|---|---|---|\n")
	for _, r := range rs {
		if r.err != nil {
			fmt.Fprintf(&b, "| %s | %s | Fehler: %v | | | | | | | %.0f s |\n", r.model, r.file, r.err, r.took.Seconds())
			continue
		}
		fmt.Fprintf(&b, "| %s | %s | %d/%d | %d | %d | %d | %d | %d | %s | %.0f s |\n",
			r.model, r.file, r.correct, r.total, r.wrongValue, r.wrongUnit, r.missing, r.invented, r.wrongFlag, yes(r.dateOK), r.took.Seconds())
	}
	return b.String()
}

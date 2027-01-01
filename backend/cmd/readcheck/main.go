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
// missing, additional (not in the truth file), wrong lab mark (H/L), wrong
// context (blood or urine), and the time. A reading is checked as the
// upload checks it (core.CheckExtraction): one the upload would refuse
// counts as an error.
//
// Models starting with "claude-" are read by Claude (ANTHROPIC_API_KEY in
// .env), all others by Gemini; "claude-sonnet-5-5+values" reads without the
// full text, as the cross-check does. -pair names two models: for every true value
// it shows whether both read the same, and whether that shared value is
// right. "The same" is what the upload's cross-check confirms
// (core.CompareReadings): a value counts as safe when both models agree, so
// "both the same but wrong" is the number that must stay at zero.
//
//	go run ./cmd/readcheck -models gemini-3.1-flash-lite,claude-haiku-5-5,claude-sonnet-5-5 -pair gemini-3.1-flash-lite,claude-sonnet-5-5
//
// testdata/readcheck-kinds holds documents and texts (.txt, read as a text
// import) of every kind, with details instead of values in their truth files
// (kinds.go): how many were read, and as what kind. -readings keeps what the
// models read, to work with it without paying for the calls again.
//
//	go run ./cmd/readcheck -models gemini-3.1-flash-lite -dir testdata/readcheck-kinds -readings readings.json
//
// Wrong flags end the run before the first call: a model named twice, a
// -pair that is not two different models from -models, an -out or a -readings
// that cannot be written.
package main

import (
	"context"
	"encoding/json"
	"errors"
	"flag"
	"fmt"
	"io/fs"
	"os"
	"os/signal"
	"path/filepath"
	"slices"
	"strings"
	"sync"
	"time"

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
	// Context: what the document says the value refers to, an ID from
	// core.ReadRules.Contexts; "" if it does not say.
	Context string `json:"context"`
}

type truth struct {
	DocumentDate string      `json:"documentDate"`
	Issuer       string      `json:"issuer"`
	Facts        []truthFact `json:"facts"`

	// Kind, e.g. "infusion": this document is measured by Details, not by
	// Facts.
	Kind    string   `json:"kind"`
	Details []detail `json:"details"`
	// Now, "YYYY-MM-DD": the day a text is entered.
	Now string `json:"now"`
}

type result struct {
	model, file                           string
	total, correct, wrongValue, wrongUnit int
	missing, invented                     int
	wrongFlag, wrongContext               int
	dateOK                                bool
	took                                  time.Duration
	err                                   error
	examples                              []string
	facts                                 []core.Fact // the true values
	// entry is the reading as the upload would store it, dropped the
	// fields it has no content for (core.CheckExtraction).
	entry   core.Entry
	dropped []string
	// read: per true value the index of its value in entry.Facts, -1 if
	// the model did not read it. By position, not by name: a report with a
	// blood and a urine section has the same names twice.
	read []int

	kind string // of the truth file; "" for a document measured by its values
	// found: per detail the index of its fact in entry.Facts, -1 if the model
	// did not read it.
	found []int
	// Details read into their field, into their row and with their own date, and all
	// that have one.
	fields, fieldsTotal int
	rows, rowsTotal     int
	dated, datedTotal   int
	noDate              bool // the document has no date of its own
}

const (
	defaultModels = "gemini-3.1-flash-lite,claude-haiku-5-5,claude-sonnet-5-5"
	defaultPair   = "gemini-3.1-flash-lite,claude-sonnet-5-5"
	// valuesOnly after a claude model: read without the full text.
	valuesOnly = "+values"
)

type options struct {
	models string // comma-separated
	pair   string // two of models, comma-separated; "" for no cross-check
	// usualPair: pair is the default, nobody asked for it. It is left out
	// if one of its models does not read.
	usualPair bool
	dir, out  string
	readings  string
	series    bool
}

func main() {
	models := flag.String("models", defaultModels, "comma-separated models to compare (claude-* via ANTHROPIC_API_KEY)")
	pair := flag.String("pair", defaultPair, "two different models from -models to cross-check; empty for none")
	dir := flag.String("dir", "testdata/readcheck", "folder with the documents and their .truth.json")
	out := flag.String("out", "", "also write the report as Markdown to this file")
	readings := flag.String("readings", "", "also write what the models read as JSON to this file (synthetic files only)")
	series := flag.Bool("series", false, "show extracted names and reviewed series per model (synthetic files only)")
	flag.Parse()
	o := options{models: *models, pair: *pair, usualPair: true, dir: *dir, out: *out, readings: *readings, series: *series}
	flag.Visit(func(f *flag.Flag) {
		if f.Name == "pair" {
			o.usualPair = false
		}
	})

	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt)
	defer stop()
	if err := run(ctx, o, modelReaders(ctx)); err != nil {
		fmt.Fprintln(os.Stderr, "Error:", err)
		os.Exit(1)
	}
}

// modelReaders returns the reader of a model by its name. The configuration
// is read with the first one.
func modelReaders(ctx context.Context) func(string) (reader, error) {
	load := sync.OnceValues(func() (config.Config, error) {
		if err := config.LoadDotenv(); err != nil {
			return config.Config{}, err
		}
		return config.Load(os.Getenv)
	})
	return func(m string) (reader, error) {
		c, err := load()
		if err != nil {
			return nil, err
		}
		if strings.HasPrefix(m, "claude-") {
			// "claude-…+values": without the full text, as the cross-check
			// reads (claude.ReadValues).
			name, noText := strings.CutSuffix(m, valuesOnly)
			return claude.New(claude.Settings{APIKey: os.Getenv("ANTHROPIC_API_KEY"), Model: name, ValuesOnly: noText})
		}
		return gemini.New(ctx, gemini.Settings{APIKey: c.GeminiKey, Model: m, EmbeddingModel: c.GeminiEmbeddingModel})
	}
}

func run(ctx context.Context, o options, newReader func(string) (reader, error)) error {
	models, pair, err := o.check()
	if err != nil {
		return err
	}
	files, err := documents(o.dir)
	if err != nil {
		return err
	}
	results, err := checkModels(ctx, models, files, newReader)
	if err != nil {
		return err
	}
	if o.readings != "" {
		if err := writeReadings(o.readings, results); err != nil {
			return err
		}
	}
	cross := ""
	if pair != nil {
		cross = crossCheck(results, pair[0], pair[1])
		fmt.Print("\n" + cross)
	} else if o.usualPair {
		fmt.Printf("\nNo cross-check: %s are not both in -models, and -pair names no other two.\n", o.pair)
	}
	grouping := ""
	if o.series {
		grouping = seriesReport(results)
		fmt.Print(grouping)
	}
	if o.out != "" {
		return os.WriteFile(o.out, []byte(markdown(results)+"\n"+cross+grouping), 0o644)
	}
	return nil
}

// check refuses flags that would only fail, or give a useless report, after
// the paid calls. It returns the models and the two to cross-check (nil for
// no cross-check).
func (o options) check() (models, pair []string, err error) {
	for _, m := range strings.Split(o.models, ",") {
		m = strings.TrimSpace(m)
		if m == "" {
			return nil, nil, errors.New("-models has an empty name")
		}
		if slices.Contains(models, m) {
			return nil, nil, fmt.Errorf("-models names %s twice", m)
		}
		models = append(models, m)
	}
	if pair, err = o.checkPair(models); err != nil {
		return nil, nil, fmt.Errorf("-pair: %w", err)
	}
	for _, f := range [][2]string{{"-out", o.out}, {"-readings", o.readings}} {
		if f[1] == "" {
			continue
		}
		if err := checkWritable(f[1]); err != nil {
			return nil, nil, fmt.Errorf("%s: %w", f[0], err)
		}
	}
	return models, pair, nil
}

func (o options) checkPair(models []string) ([]string, error) {
	if strings.TrimSpace(o.pair) == "" {
		return nil, nil
	}
	pair := strings.Split(o.pair, ",")
	if len(pair) != 2 {
		return nil, errors.New("needs two models, separated by a comma")
	}
	for i, m := range pair {
		m = strings.TrimSpace(m)
		if !slices.Contains(models, m) {
			if o.usualPair {
				return nil, nil
			}
			return nil, fmt.Errorf("%q is not in -models", m)
		}
		pair[i] = m
	}
	// Reading twice with one model, once without the full text, is no
	// second opinion either.
	if strings.TrimSuffix(pair[0], valuesOnly) == strings.TrimSuffix(pair[1], valuesOnly) {
		return nil, errors.New("needs two different models")
	}
	return pair, nil
}

// checkWritable opens path for writing. An existing file keeps its content,
// a missing one is not left behind.
func checkWritable(path string) error {
	_, err := os.Stat(path)
	missing := errors.Is(err, fs.ErrNotExist)
	f, err := os.OpenFile(path, os.O_WRONLY|os.O_CREATE, 0o644)
	if err != nil {
		return err
	}
	if err := f.Close(); err != nil {
		return err
	}
	if missing {
		return os.Remove(path)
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

// crossCheck compares the readings of two models per document, as the
// upload compares its two (core.CompareReadings, a is the first model), and
// holds them against the truth: both the same and right (safe, no "!"),
// both the same but wrong (dangerous: would pass unmarked), different
// (→ "!"), and at least one did not read the value (→ "!"). A value both
// read the same that the truth file does not have is wrong too. The values
// that are the same but wrong are listed below the table. Documents
// measured by their details are left out.
func crossCheck(rs []result, a, b string) string {
	byKey := map[[2]string]result{}
	for _, r := range rs {
		byKey[[2]string{r.model, r.file}] = r
	}
	var sb, wrong strings.Builder
	fmt.Fprintf(&sb, "Cross-check %s + %s\n\n| Document | same and right | same and WRONG | different (!) | missing in one (!) |\n|---|---|---|---|---|\n", a, b)
	for _, ra := range rs {
		if ra.model != a || ra.kind != "" {
			continue
		}
		rb, ok := byKey[[2]string{b, ra.file}]
		if !ok {
			continue
		}
		if ra.err != nil || rb.err != nil {
			fmt.Fprintf(&sb, "| %s | error in one model | | | |\n", ra.file)
			continue
		}
		// What the upload would count as confirmed by the second model.
		agreed := map[string]bool{}
		for _, field := range core.CompareReadings(ra.entry, rb.entry, b).Agreed {
			agreed[field] = true
		}
		confirmed := func(f core.Fact) bool { return agreed["facts."+f.ID] }

		var sameRight, sameWrong, differ, missing int
		for i, want := range ra.facts {
			switch {
			case ra.read[i] >= 0 && confirmed(ra.entry.Facts[ra.read[i]]):
				if got := ra.entry.Facts[ra.read[i]]; sameReading(want, got) {
					sameRight++
				} else {
					sameWrong++
					fmt.Fprintf(&wrong, "- %s: %s, printed %s\n", ra.file, label(got), reading(want))
				}
			case ra.read[i] < 0 || rb.read[i] < 0:
				missing++
			default:
				differ++
			}
		}
		for i, got := range ra.entry.Facts {
			if confirmed(got) && !slices.Contains(ra.read, i) {
				sameWrong++
				fmt.Fprintf(&wrong, "- %s: %s, not in the truth file\n", ra.file, label(got))
			}
		}
		fmt.Fprintf(&sb, "| %s | %d | %d | %d | %d |\n", ra.file, sameRight, sameWrong, differ, missing)
	}
	if wrong.Len() > 0 {
		sb.WriteString("\nSame and wrong:\n\n" + wrong.String())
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
	case ".txt":
		return core.MimeText
	}
	return ""
}

type reader interface {
	ReadDocument(ctx context.Context, data []byte, mimeType string, rules core.ReadRules) (core.Extraction, error)
}

// textReader: the text import reads with Gemini only.
type textReader interface {
	ReadText(ctx context.Context, text string, rules core.ReadRules, now time.Time) (core.Extraction, error)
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
	data, err := os.ReadFile(file)
	if err != nil {
		r.err = err
		return r
	}
	r.kind, r.noDate = t.Kind, t.DocumentDate == ""
	start := time.Now()
	x, err := read(ctx, g, data, mimeOf(file), t.Now)
	r.took = time.Since(start)
	if err != nil {
		r.err = err
		return r
	}
	if strings.HasSuffix(model, valuesOnly) && strings.TrimSpace(x.FullText) == "" {
		// CheckExtraction needs a full text; like the upload's cross-check,
		// put in a placeholder. It is not compared.
		x.FullText = "(not read)"
	}
	if r.entry, r.dropped, r.err = core.CheckExtraction(x, core.DefaultModule); r.err != nil {
		return r
	}
	r.dateOK = r.entry.DocumentDate != nil && *r.entry.DocumentDate == t.DocumentDate
	if t.Kind != "" {
		r.dateOK = text(r.entry.DocumentDate) == t.DocumentDate // none is right if there is none
		r.countDetails(t.Details)
		return r
	}
	for _, f := range t.Facts {
		r.facts = append(r.facts, core.Fact{Name: f.Name, Value: f.Value, Unit: &f.Unit, Flag: &f.Flag, Context: f.Context})
	}
	r.count()
	return r
}

// read reads a document as the upload does, a text as the text import does:
// entered at noon of the day now.
func read(ctx context.Context, g reader, data []byte, mimeType, now string) (core.Extraction, error) {
	rules := core.RulesFor(core.DefaultModule)
	if mimeType != core.MimeText {
		return g.ReadDocument(ctx, data, mimeType, rules)
	}
	texts, ok := g.(textReader)
	if !ok {
		return core.Extraction{}, errors.New("this model reads no texts")
	}
	day, err := time.Parse(time.DateOnly, now)
	if err != nil {
		return core.Extraction{}, fmt.Errorf("truth: %w", err)
	}
	note := strings.TrimSpace(string(data)) // without the line break at the end of the file
	x, err := texts.ReadText(ctx, note, rules, day.Add(12*time.Hour))
	x.Readable, x.FullText = true, note
	return x, err
}

// count holds the reading against the true values.
func (r *result) count() {
	r.total = len(r.facts)
	r.read = pairFacts(r.facts, r.entry.Facts)
	for i, w := range r.facts {
		if r.read[i] < 0 {
			r.missing++
			r.note("missing: %s", label(w))
			continue
		}
		g := r.entry.Facts[r.read[i]]
		switch {
		case !sameReading(core.Fact{Value: g.Value}, core.Fact{Value: w.Value}):
			r.wrongValue++
			r.note("wrong value: %s %q, printed %q", w.Name, g.Value, w.Value)
		case !sameReading(core.Fact{Unit: g.Unit}, core.Fact{Unit: w.Unit}):
			r.wrongUnit++
			r.note("other unit: %s %q, printed %q", w.Name, text(g.Unit), text(w.Unit))
		default:
			r.correct++
		}
		if !sameReading(core.Fact{Flag: g.Flag}, core.Fact{Flag: w.Flag}) {
			r.wrongFlag++
			r.note("wrong mark: %s %q, printed %q", w.Name, text(g.Flag), text(w.Flag))
		}
		if !rightContext(w.Context, g.Context) {
			r.wrongContext++
			r.note("wrong context: %s %s %q, the document says %q", w.Name, w.Value, g.Context, w.Context)
		}
	}
	for i, g := range r.entry.Facts {
		if !slices.Contains(r.read, i) {
			r.invented++
			r.note("additional: %s", label(g))
		}
	}
}

// rightContext: of a document that does not say what its values refer to,
// blood and none are both read right.
func rightContext(want, got string) bool {
	if want == "" {
		return got == "blood" || got == "none"
	}
	return got == want
}

// pairFacts finds for every true value the one the model read for it: the
// index in got, -1 if there is none. Each value of got is used once. The
// exact name comes first, then a similar one ("Hämoglobin (Hb)" for
// "Hämoglobin"). Of several values with the name an equal reading comes
// first, then the order in the document: names that are printed twice stay
// apart, also if the model reads only one of them.
func pairFacts(want, got []core.Fact) []int {
	read := slices.Repeat([]int{-1}, len(want))
	used := make([]bool, len(got))
	for _, pass := range []struct{ exactName, equal bool }{{true, true}, {true, false}, {false, true}, {false, false}} {
		for i, w := range want {
			if read[i] >= 0 {
				continue
			}
			for k, g := range got {
				if used[k] || pass.exactName && !strings.EqualFold(w.Name, g.Name) || !sameName(w.Name, g.Name) ||
					pass.equal && !sameReading(w, g) {
					continue
				}
				read[i], used[k] = k, true
				break
			}
		}
	}
	return read
}

// sameReading: would the upload count a and b as the same value, unit and
// lab mark? The rule is core.CompareReadings; names, rows and own dates do not count here.
func sameReading(a, b core.Fact) bool {
	only := func(f core.Fact) core.Fact { return core.Fact{Value: f.Value, Unit: f.Unit, Flag: f.Flag} }
	return agree(only(a), only(b))
}

func agree(a, b core.Fact) bool {
	return len(core.CompareReadings(core.Entry{Facts: []core.Fact{a}}, core.Entry{Facts: []core.Fact{b}}, "").Agreed) == 1
}

// sameName: the upload pairs the names (core.CompareReadings), or one
// starts with the other followed by a space or bracket ("Hämoglobin Hb").
func sameName(want, got string) bool {
	if agree(core.Fact{Name: want}, core.Fact{Name: got}) {
		return true
	}
	w, g := strings.ToLower(strings.TrimSpace(want)), strings.ToLower(strings.TrimSpace(got))
	for _, p := range [][2]string{{w, g}, {g, w}} {
		if strings.HasPrefix(p[1], p[0]+" ") || strings.HasPrefix(p[1], p[0]+"(") {
			return true
		}
	}
	return false
}

func (r *result) note(format string, args ...any) {
	if len(r.examples) < 6 {
		r.examples = append(r.examples, fmt.Sprintf(format, args...))
	}
}

// label: "Kreatinin 0,92 mg/dl H".
func label(f core.Fact) string { return f.Name + " " + reading(f) }

// reading: "0,92 mg/dl H", without the parts that are not there.
func reading(f core.Fact) string {
	return strings.Join(strings.Fields(f.Value+" "+text(f.Unit)+" "+text(f.Flag)), " ")
}

func text(s *string) string {
	if s == nil {
		return ""
	}
	return *s
}

func line(r result) string {
	if r.kind != "" && r.err == nil {
		return kindLine(r)
	}
	if r.err != nil {
		return fmt.Sprintf("%-24s %-44s ERROR after %.0f s: %v", r.model, r.file, r.took.Seconds(), r.err)
	}
	return fmt.Sprintf("%-24s %-44s correct %2d/%d · wrong value %d · other unit %d · missing %d · additional %d · wrong mark %d · wrong context %d · date %s · %.0f s",
		r.model, r.file, r.correct, r.total, r.wrongValue, r.wrongUnit, r.missing, r.invented, r.wrongFlag, r.wrongContext, yes(r.dateOK), r.took.Seconds())
}

func yes(b bool) string {
	if b {
		return "ok"
	}
	return "wrong"
}

func markdown(rs []result) string {
	var plain, kinds []result
	for _, r := range rs {
		if r.kind != "" {
			kinds = append(kinds, r)
		} else {
			plain = append(plain, r)
		}
	}
	switch {
	case len(kinds) == 0:
		return valueTable(plain)
	case len(plain) == 0:
		return kindTable(kinds)
	}
	return valueTable(plain) + "\n" + kindTable(kinds)
}

func valueTable(rs []result) string {
	var b strings.Builder
	b.WriteString("| Model | Document | correct | wrong value | other unit | missing | additional | wrong mark | wrong context | Date | Time |\n|---|---|---|---|---|---|---|---|---|---|---|\n")
	for _, r := range rs {
		if r.err != nil {
			fmt.Fprintf(&b, "| %s | %s | Error: %v | | | | | | | | %.0f s |\n", r.model, r.file, r.err, r.took.Seconds())
			continue
		}
		fmt.Fprintf(&b, "| %s | %s | %d/%d | %d | %d | %d | %d | %d | %d | %s | %.0f s |\n",
			r.model, r.file, r.correct, r.total, r.wrongValue, r.wrongUnit, r.missing, r.invented, r.wrongFlag, r.wrongContext, yes(r.dateOK), r.took.Seconds())
	}
	return b.String()
}

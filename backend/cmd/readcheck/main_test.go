package main

import (
	"cmp"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"testing"

	"lifelog/backend/internal/core"
)

type countingReader struct{ calls int }

func (r *countingReader) ReadDocument(context.Context, []byte, string, core.ReadRules) (core.Extraction, error) {
	r.calls++
	return core.Extraction{}, nil
}

func TestCheckModelsStartsAllReadersBeforeReading(t *testing.T) {
	files, err := documents("../../testdata/readcheck-material")
	if err != nil {
		t.Fatal(err)
	}
	first := &countingReader{}
	unavailable := errors.New("missing configuration")
	factory := func(model string) (reader, error) {
		if model == "second" {
			return nil, unavailable
		}
		return first, nil
	}
	_, err = checkModels(t.Context(), []string{"first", " second "}, files, factory)
	if !errors.Is(err, unavailable) || !strings.Contains(err.Error(), "second") {
		t.Errorf("want error naming second model and wrapping configuration failure, got %v", err)
	}
	if first.calls != 0 {
		t.Errorf("first reader made %d calls before setup failed, want zero", first.calls)
	}
}

// fixedReader returns the same reading for every document.
type fixedReader struct{ x core.Extraction }

func (r fixedReader) ReadDocument(context.Context, []byte, string, core.ReadRules) (core.Extraction, error) {
	return r.x, nil
}

// fact is a value as printed in the document and as a model reads it.
func fact(name, value, unit, flag string) truthFact {
	return truthFact{Name: name, Value: value, Unit: unit, Flag: flag}
}

// readingOf: a model's reading with these facts; without a context it
// answers "none".
func readingOf(facts ...truthFact) core.Extraction {
	date := "2026-11-03"
	x := core.Extraction{Readable: true, DocumentDate: &date, Type: "lab_report", FullText: "synthetic"}
	for _, f := range facts {
		x.Facts = append(x.Facts, core.ExtractedFact{Name: f.Name, Value: f.Value, Unit: &f.Unit, Flag: &f.Flag, Context: cmp.Or(f.Context, "none")})
	}
	return x
}

// document writes a synthetic document with its truth file into a new
// folder and returns the path of the document.
func document(t *testing.T, printed ...truthFact) string {
	t.Helper()
	file := filepath.Join(t.TempDir(), "report.pdf")
	raw, err := json.Marshal(truth{DocumentDate: "2026-11-03", Facts: printed})
	if err != nil {
		t.Fatal(err)
	}
	for path, data := range map[string][]byte{file: []byte("%PDF-1.4 synthetic"), truthPath(file): raw} {
		if err := os.WriteFile(path, data, 0o644); err != nil {
			t.Fatal(err)
		}
	}
	return file
}

// crossRow is the row of the cross-check table for report.pdf when the
// models "first" and "second" read first and second.
func crossRow(t *testing.T, file string, first, second core.Extraction) string {
	t.Helper()
	table := crossCheck([]result{
		check(t.Context(), fixedReader{first}, "first", file),
		check(t.Context(), fixedReader{second}, "second", file),
	}, "first", "second")
	for l := range strings.Lines(table) {
		if strings.HasPrefix(l, "| "+filepath.Base(file)+" |") {
			return strings.TrimSpace(l)
		}
	}
	t.Fatalf("no row for the document in\n%s", table)
	return ""
}

// The cross-check answers what the upload would do with the two readings,
// so it compares them by the upload's rule (core.CompareReadings).
func TestCrossCheck_ComparesLikeTheUpload(t *testing.T) {
	leukocytes := fact("Leukozyten", "11,2", "G/l", "H")
	for _, tc := range []struct {
		name                       string
		printed, first, second     truthFact
		right, wrong, differ, miss int
	}{
		{"both right", leukocytes, leukocytes, leukocytes, 1, 0, 0, 0},
		{"unit in another case", leukocytes, leukocytes, fact("Leukozyten", "11,2", "g/l", "H"), 0, 0, 1, 0},
		{"both the unit in another case", leukocytes, fact("Leukozyten", "11,2", "g/l", "H"), fact("Leukozyten", "11,2", "g/l", "H"), 0, 1, 0, 0},
		{"space inside a number", fact("Ferritin", "12", "", ""), fact("Ferritin", "12", "", ""), fact("Ferritin", "1 2", "", ""), 0, 0, 1, 0},
		{"both a space inside a number", fact("Ferritin", "12", "", ""), fact("Ferritin", "1 2", "", ""), fact("Ferritin", "1 2", "", ""), 0, 1, 0, 0},
		{"mark missing in one", leukocytes, leukocytes, fact("Leukozyten", "11,2", "G/l", ""), 0, 0, 1, 0},
		{"decimal comma and point", leukocytes, leukocytes, fact("Leukozyten", "11.2", "G/l", "H"), 1, 0, 0, 0},
		{"volume in another case", fact("LDL", "154", "mg/dl", ""), fact("LDL", "154", "mg/dl", ""), fact("LDL", "154", "mg/dL", ""), 1, 0, 0, 0},
		{"word in another case", fact("Nitrit", "negativ", "", ""), fact("Nitrit", "negativ", "", ""), fact("Nitrit", "Negativ", "", ""), 1, 0, 0, 0},
		{"abbreviation after the name", leukocytes, leukocytes, fact("Leukozyten (WBC)", "11,2", "G/l", "H"), 1, 0, 0, 0},
		{"different values", leukocytes, leukocytes, fact("Leukozyten", "11,7", "G/l", "H"), 0, 0, 1, 0},
		{"both the same wrong value", leukocytes, fact("Leukozyten", "17,2", "G/l", "H"), fact("Leukozyten", "17,2", "G/l", "H"), 0, 1, 0, 0},
		{"not read by one", leukocytes, leukocytes, fact("", "", "", ""), 0, 0, 0, 1},
	} {
		t.Run(tc.name, func(t *testing.T) {
			got := crossRow(t, document(t, tc.printed), readingOf(tc.first), readingOf(tc.second))
			want := fmt.Sprintf("| report.pdf | %d | %d | %d | %d |", tc.right, tc.wrong, tc.differ, tc.miss)
			if got != want {
				t.Errorf("row %s, want %s", got, want)
			}
		})
	}
}

// A value both models read that is not in the document would pass the
// upload unmarked like any other wrong value.
func TestCrossCheck_BothReadAValueThatIsNotThere(t *testing.T) {
	printed, invented := fact("LDL", "154", "mg/dl", ""), fact("Kalium", "4,1", "mmol/l", "")
	x := readingOf(printed, invented)
	if got, want := crossRow(t, document(t, printed), x, x), "| report.pdf | 1 | 1 | 0 | 0 |"; got != want {
		t.Errorf("row %s, want %s", got, want)
	}
	// Read by one model only, it is not confirmed by the other.
	if got, want := crossRow(t, document(t, printed), x, readingOf(printed)), "| report.pdf | 1 | 0 | 0 | 0 |"; got != want {
		t.Errorf("row %s, want %s", got, want)
	}
}

// A report with a blood and a urine section prints the same names twice;
// each value counts for itself.
func TestCrossCheck_RepeatedNames(t *testing.T) {
	blood, urine := fact("Kreatinin", "0,92", "mg/dl", "H"), fact("Kreatinin", "98", "mg/dl", "")
	misread := fact("Kreatinin", "0,29", "mg/dl", "H")
	file := document(t, blood, urine)
	for _, tc := range []struct {
		name          string
		first, second core.Extraction
		want          string
	}{
		{"both right", readingOf(blood, urine), readingOf(blood, urine), "| report.pdf | 2 | 0 | 0 | 0 |"},
		{"one misread by one model", readingOf(blood, urine), readingOf(misread, urine), "| report.pdf | 1 | 0 | 1 | 0 |"},
		{"one misread by both models", readingOf(misread, urine), readingOf(misread, urine), "| report.pdf | 1 | 1 | 0 | 0 |"},
		{"one not read by one model", readingOf(blood, urine), readingOf(blood), "| report.pdf | 1 | 0 | 0 | 1 |"},
		// The upload pairs the first with the first of a name, so it confirms
		// neither value here, although 98 is read by both.
		{"the first not read by one model", readingOf(blood, urine), readingOf(urine), "| report.pdf | 0 | 0 | 1 | 1 |"},
	} {
		t.Run(tc.name, func(t *testing.T) {
			if got := crossRow(t, file, tc.first, tc.second); got != tc.want {
				t.Errorf("row %s, want %s", got, tc.want)
			}
		})
	}

	// The synthetic report in testdata, read without a mistake.
	mixed := "../../testdata/readcheck-material/material_mixed_2026-11-03.pdf"
	raw, err := os.ReadFile(truthPath(mixed))
	if err != nil {
		t.Fatal(err)
	}
	var printed truth
	if err := json.Unmarshal(raw, &printed); err != nil {
		t.Fatal(err)
	}
	x := readingOf(printed.Facts...)
	if got, want := crossRow(t, mixed, x, x), "| material_mixed_2026-11-03.pdf | 11 | 0 | 0 | 0 |"; got != want {
		t.Errorf("row %s, want %s", got, want)
	}
}

// Every model on its own is held against the document by the same rule.
func TestCheck_CountsPerModel(t *testing.T) {
	blood, urine := fact("Kreatinin", "0,92", "mg/dl", "H"), fact("Kreatinin", "98", "mg/dl", "")
	for _, tc := range []struct {
		name                                                     string
		printed, read                                            []truthFact
		correct, wrongValue, wrongUnit, missing, extra, wrongFlg int
	}{
		{"unit in another case", []truthFact{fact("Leukozyten", "11,2", "G/l", "H")}, []truthFact{fact("Leukozyten", "11,2", "g/l", "H")}, 0, 0, 1, 0, 0, 0},
		{"space inside a number", []truthFact{fact("Ferritin", "12", "", "")}, []truthFact{fact("Ferritin", "1 2", "", "")}, 0, 1, 0, 0, 0, 0},
		{"space after a comparison sign", []truthFact{fact("CRP", "<0,5", "mg/dl", "")}, []truthFact{fact("CRP", "< 0,5", "mg/dl", "")}, 1, 0, 0, 0, 0, 0},
		{"sections in the other order", []truthFact{blood, urine}, []truthFact{urine, blood}, 2, 0, 0, 0, 0, 0},
		{"specimen kept in the name", []truthFact{blood, urine},
			[]truthFact{fact("Kreatinin (Harn)", "98", "mg/dl", ""), fact("Kreatinin (Serum)", "0,92", "mg/dl", "H")}, 2, 0, 0, 0, 0, 0},
		{"only the second of a name read", []truthFact{blood, urine}, []truthFact{urine}, 1, 0, 0, 1, 0, 0},
		{"values of two names swapped", []truthFact{fact("Kreatinin", "0,92", "mg/dl", ""), fact("Kreatinin (Harn)", "98", "mg/dl", "")},
			[]truthFact{fact("Kreatinin", "98", "mg/dl", ""), fact("Kreatinin (Harn)", "0,92", "mg/dl", "")}, 0, 2, 0, 0, 0, 0},
		{"another dash in the name", []truthFact{fact("LDL-Cholesterin", "154", "mg/dl", "")}, []truthFact{fact("LDL–Cholesterin", "154", "mg/dl", "")}, 1, 0, 0, 0, 0, 0},
		{"mark missing", []truthFact{blood}, []truthFact{fact("Kreatinin", "0,92", "mg/dl", "")}, 1, 0, 0, 0, 0, 1},
		{"value under another name", []truthFact{blood}, []truthFact{fact("Glukose", "94", "mg/dl", "")}, 0, 0, 0, 1, 1, 0},
	} {
		t.Run(tc.name, func(t *testing.T) {
			r := check(t.Context(), fixedReader{readingOf(tc.read...)}, "m", document(t, tc.printed...))
			if r.err != nil {
				t.Fatal(r.err)
			}
			got := []int{r.correct, r.wrongValue, r.wrongUnit, r.missing, r.invented, r.wrongFlag}
			want := []int{tc.correct, tc.wrongValue, tc.wrongUnit, tc.missing, tc.extra, tc.wrongFlg}
			if !slices.Equal(got, want) {
				t.Errorf("correct, wrong value, other unit, missing, additional, wrong mark = %v, want %v (%q)", got, want, r.examples)
			}
			if !r.dateOK || r.total != len(tc.printed) {
				t.Errorf("date %v, total %d", r.dateOK, r.total)
			}
		})
	}
}

// The context counts for every value of its own, also if a report has blood
// and urine values of one name.
func TestCheck_Context(t *testing.T) {
	kreatinin := func(value, context string) truthFact {
		f := fact("Kreatinin", value, "mg/dl", "")
		f.Context = context
		return f
	}
	for _, tc := range []struct {
		name          string
		printed, read []truthFact
		wrong         int
	}{
		{"both right", []truthFact{kreatinin("0,92", "blood"), kreatinin("98", "urine")}, []truthFact{kreatinin("0,92", "blood"), kreatinin("98", "urine")}, 0},
		{"urine read as blood", []truthFact{kreatinin("0,92", "blood"), kreatinin("98", "urine")}, []truthFact{kreatinin("0,92", "blood"), kreatinin("98", "blood")}, 1},
		{"swapped", []truthFact{kreatinin("0,92", "blood"), kreatinin("98", "urine")}, []truthFact{kreatinin("0,92", "urine"), kreatinin("98", "blood")}, 2},
		{"not said, but the document says it", []truthFact{kreatinin("0,92", "blood")}, []truthFact{kreatinin("0,92", "none")}, 1},
		{"document does not say, read as blood", []truthFact{kreatinin("0,92", "")}, []truthFact{kreatinin("0,92", "blood")}, 0},
		{"document does not say, read as none", []truthFact{kreatinin("0,92", "")}, []truthFact{kreatinin("0,92", "none")}, 0},
		{"document does not say, read as urine", []truthFact{kreatinin("0,92", "")}, []truthFact{kreatinin("0,92", "urine")}, 1},
		{"answer outside the list", []truthFact{kreatinin("0,92", "")}, []truthFact{kreatinin("0,92", "plasma")}, 1},
	} {
		r := check(t.Context(), fixedReader{readingOf(tc.read...)}, "m", document(t, tc.printed...))
		if r.err != nil || r.correct != len(tc.printed) || r.wrongContext != tc.wrong {
			t.Errorf("%s: correct %d, wrong context %d, error %v; want %d, %d (%q)", tc.name, r.correct, r.wrongContext, r.err, len(tc.printed), tc.wrong, r.examples)
		}
	}
}

// A reading the upload would refuse is an error, not a list of missing
// values. A model that reads the values only returns no full text, as in
// the upload's cross-check; that is no error.
func TestCheck_ReadingTheUploadRefuses(t *testing.T) {
	printed := fact("LDL", "154", "mg/dl", "")
	file := document(t, printed)
	noText := readingOf(printed)
	noText.FullText = ""
	unreadable := readingOf(printed)
	unreadable.Readable = false

	if r := check(t.Context(), fixedReader{noText}, "claude-x+values", file); r.err != nil || r.correct != 1 {
		t.Errorf("values only: error %v, %d correct; want none, 1", r.err, r.correct)
	}
	if r := check(t.Context(), fixedReader{noText}, "claude-x", file); !errors.Is(r.err, core.ErrInvalidExtraction) {
		t.Errorf("no full text: error %v, want %v", r.err, core.ErrInvalidExtraction)
	}
	if r := check(t.Context(), fixedReader{unreadable}, "claude-x", file); !errors.Is(r.err, core.ErrUnreadable) {
		t.Errorf("unreadable: error %v, want %v", r.err, core.ErrUnreadable)
	}
}

// A wrong flag is noticed before the first call: every call is paid.
func TestRun_RefusesBeforeTheFirstCall(t *testing.T) {
	dir := filepath.Dir(document(t, fact("LDL", "154", "mg/dl", "")))
	report := filepath.Join(t.TempDir(), "report.md")
	for _, tc := range []struct {
		name, models, pair, out string
		want                    []string // in the error
	}{
		{"pair of one model", "a,b", "a", "", []string{"-pair"}},
		{"pair of three models", "a,b,c", "a,b,c", "", []string{"-pair"}},
		{"pair with an empty name", "a,b", "a,", "", []string{"-pair"}},
		{"pair of the same model", "a,b", "a, a", "", []string{"-pair", "different"}},
		{"pair of the same model, once values only", "claude-x,claude-x+values", "claude-x,claude-x+values", "", []string{"-pair", "different"}},
		{"pair with a model that does not read", "a,b", "a,c", "", []string{"-pair", "c", "-models"}},
		{"model named twice", "a,b, a", "a,b", "", []string{"-models", "a"}},
		{"empty model name", "a,,b", "a,b", "", []string{"-models"}},
		{"out in a missing folder", "a,b", "a,b", filepath.Join(filepath.Dir(report), "missing", "report.md"), []string{"-out"}},
		{"out is a folder", "a,b", "a,b", filepath.Dir(report), []string{"-out"}},
	} {
		t.Run(tc.name, func(t *testing.T) {
			var calls countingReader
			err := run(t.Context(), options{models: tc.models, pair: tc.pair, dir: dir, out: tc.out},
				func(string) (reader, error) { return &calls, nil })
			if err == nil {
				t.Fatalf("no error, %d calls", calls.calls)
			}
			for _, w := range tc.want {
				if !strings.Contains(err.Error(), w) {
					t.Errorf("error %q does not name %q", err, w)
				}
			}
			if calls.calls != 0 {
				t.Errorf("%d calls before the error, want none", calls.calls)
			}
		})
	}
}

// Checking -out leaves the folder and an earlier report as they are.
func TestRun_OutIsOnlyWrittenAtTheEnd(t *testing.T) {
	dir := filepath.Dir(document(t, fact("LDL", "154", "mg/dl", "")))
	earlier, fresh := filepath.Join(t.TempDir(), "earlier.md"), filepath.Join(t.TempDir(), "fresh.md")
	if err := os.WriteFile(earlier, []byte("earlier report"), 0o644); err != nil {
		t.Fatal(err)
	}
	stopped := errors.New("no key")
	for _, out := range []string{earlier, fresh} {
		err := run(t.Context(), options{models: "a,b", pair: "a,b", dir: dir, out: out},
			func(string) (reader, error) { return nil, stopped })
		if !errors.Is(err, stopped) {
			t.Fatalf("error %v, want %v", err, stopped)
		}
	}
	if got, err := os.ReadFile(earlier); err != nil || string(got) != "earlier report" {
		t.Errorf("earlier report is now %q (%v)", got, err)
	}
	if _, err := os.Stat(fresh); !errors.Is(err, os.ErrNotExist) {
		t.Errorf("a file for a report that was never made: %v", err)
	}
}

// The report is in English and complete.
func TestRun_Report(t *testing.T) {
	printed := fact("LDL", "154", "mg/dl", "H")
	dir := filepath.Dir(document(t, printed))
	wrong := fact("LDL", "145", "mg/dl", "H")
	readers := func(model string) (reader, error) {
		if model == "fails" {
			return failingReader{}, nil
		}
		return fixedReader{readingOf(wrong)}, nil
	}
	report := func(o options) string {
		t.Helper()
		o.dir, o.out = dir, filepath.Join(t.TempDir(), "report.md")
		if err := run(t.Context(), o, readers); err != nil {
			t.Fatal(err)
		}
		raw, err := os.ReadFile(o.out)
		if err != nil {
			t.Fatal(err)
		}
		return string(raw)
	}

	got := report(options{models: "a,b,fails", pair: "a,b"})
	for _, want := range []string{
		"| Model | Document | correct | wrong value | other unit | missing | additional | wrong mark | wrong context | Date | Time |",
		"| a | report.pdf | 0/1 | 1 | 0 | 0 | 0 | 0 | 0 | ok |",
		"| fails | report.pdf | Error: synthetic failure |",
		"Cross-check a + b",
		"| Document | same and right | same and WRONG | different (!) | missing in one (!) |",
		"| report.pdf | 0 | 1 | 0 | 0 |",
		"- report.pdf: LDL 145 mg/dl H, printed 154 mg/dl H",
	} {
		if !strings.Contains(got, want) {
			t.Errorf("report without %q:\n%s", want, got)
		}
	}
	if got := report(options{models: "a,fails", pair: "a,fails"}); !strings.Contains(got, "| report.pdf | error in one model |") {
		t.Errorf("failed reading not in the cross-check:\n%s", got)
	}
}

type failingReader struct{}

func (failingReader) ReadDocument(context.Context, []byte, string, core.ReadRules) (core.Extraction, error) {
	return core.Extraction{}, errors.New("synthetic failure")
}

// Without -pair the usual two models are compared if both read; another
// choice of -models then has no cross-check, and is no error.
func TestOptions_DefaultPair(t *testing.T) {
	first, second, _ := strings.Cut(defaultPair, ",")
	for _, tc := range []struct {
		models, pair string
		usual        bool // -pair was not given
		want         []string
	}{
		{defaultModels, defaultPair, true, []string{first, second}},
		{"other," + second + "," + first, defaultPair, true, []string{first, second}},
		{first + ",other", defaultPair, true, nil},
		{first + ",other", first + ", other", false, []string{first, "other"}},
		{defaultModels, "", false, nil},
	} {
		_, pair, err := options{models: tc.models, pair: tc.pair, usualPair: tc.usual}.check()
		if err != nil || !slices.Equal(pair, tc.want) {
			t.Errorf("-models %s, -pair %q (given: %v): pair %v, error %v; want %v", tc.models, tc.pair, !tc.usual, pair, err, tc.want)
		}
	}
}

// A value is the same one if the model gives it a row or a date of its own.
func TestCrossCheck_RowAndOwnDateAreNotTheValue(t *testing.T) {
	printed, day := fact("Ferritin", "18", "µg/l", ""), "2026-11-03"
	for name, change := range map[string]func(*core.ExtractedFact){
		"row":  func(f *core.ExtractedFact) { f.Row = 2 },
		"date": func(f *core.ExtractedFact) { f.Date = &day },
	} {
		x := readingOf(printed)
		change(&x.Facts[0])
		if got, want := crossRow(t, document(t, printed), x, x), "| report.pdf | 1 | 0 | 0 | 0 |"; got != want {
			t.Errorf("%s: row %s, want %s", name, got, want)
		}
	}
}

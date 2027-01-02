package core

import (
	"io/fs"
	"math/rand/v2"
	"os"
	"regexp"
	"strings"
	"testing"
)

// Where a reading can end: behind every word. Looking at the word after the last
// one ends the whole program.

// asText and asScan are a page whose cells stand apart (tablePage), with its text
// layer and read by OCR.
func asText(rows string) OCRResult { return tablePage(rows) }

func asScan(rows string) OCRResult {
	r := tablePage(rows)
	r.Pages[0].Source = SourceOCR
	for i := range r.Words {
		r.Words[i].Source = SourceOCR
	}
	return r
}

// withReading adds a further reading to the first one.
func withReading(first, further OCRResult) OCRResult {
	first.More = [][]OCRWord{further.Words}
	return first
}

func TestVerify_ReadingEndsWithANumberAndAnX(t *testing.T) {
	sodium := []Fact{{ID: "f1", Name: "Natrium", Value: "139", Unit: ptr("mmol/l")}}
	strength := []Fact{{ID: "f1", Name: "Stärke", Value: "500", Unit: ptr("mg")}}
	for _, c := range []struct {
		rows  string
		facts []Fact
		// other is the same page without its end.
		other string
		want  string // of the first fact; "": only no panic
	}{
		{"Natrium  139  mmol/l|Seite 23 x", sodium, "Natrium  139  mmol/l", FieldConfirmed},
		{"Natrium  139  mmol/l 2 x", sodium, "Natrium  139  mmol/l", ""},
		{"Natrium  139 x", sodium, "Natrium  139", FieldUnconfirmed},
		{"Alpha  23 x", nil, "Alpha  23", ""},
		{"Musterol  500 mg|Alpha  23 x", strength, "Musterol  500 mg", "as other"},
		{"Natrium  139  mmol/l|Alpha  23 ×", sodium, "Natrium  139  mmol/l", FieldConfirmed},
	} {
		for name, page := range map[string]func(string) OCRResult{"text": asText, "scan": asScan} {
			status := func(r OCRResult) string {
				t.Helper()
				v, ok := verifyOrReport(t, c.facts, r)
				if !ok || len(c.facts) == 0 {
					return ""
				}
				return field(t, v, "facts.f1").Status
			}
			want := c.want
			if want == "as other" {
				want = status(page(c.other))
			}
			for where, r := range map[string]OCRResult{
				"first":   page(c.rows),
				"further": withReading(page(c.other), page(c.rows)),
			} {
				if got := status(r); want != "" && got != want {
					t.Errorf("%q, %s, %s reading: %s, want %s", c.rows, name, where, got, want)
				}
			}
		}
	}
}

var caseMark = regexp.MustCompile(`\[([a-z_]+):([^\]|=]*)(?:\|([^\]=]*))?(?:=[^\]]*)?\]`)

// examPage is a case of testdata/kinds as rows of tablePage, and its details.
func examPage(t *testing.T, text string) (rows string, facts []Fact) {
	t.Helper()
	_, body, ok := strings.Cut(strings.ReplaceAll(text, "\r\n", "\n"), "\n---\n")
	if !ok {
		t.Fatal("a case without a head")
	}
	var lines []string
	for _, line := range strings.Split(body, "\n") {
		name := ""
		for _, m := range caseMark.FindAllStringSubmatch(line, -1) {
			if m[1] == "name" {
				name = m[2]
				continue
			}
			f := Fact{ID: "f" + string(rune('a'+len(facts))), Name: name, Value: m[2]}
			if name == "" {
				f.Name = m[1]
			}
			if value, unit, ok := strings.Cut(m[2], " "); ok && m[3] == "" && numberStart(value) {
				m[2], m[3], f.Value = value, unit, value
			}
			if m[3] != "" {
				f.Unit = ptr(m[3])
			}
			facts = append(facts, f)
		}
		line = caseMark.ReplaceAllStringFunc(line, func(s string) string { return caseMark.FindStringSubmatch(s)[2] })
		lines = append(lines, strings.ReplaceAll(strings.Trim(line, "#| "), " | ", "  "))
	}
	return strings.Join(lines, "|"), facts
}

// Every document of the exam and the first rows of the layout survey, cut behind each of
// their words.
func TestVerify_DocumentCutBehindEachWord(t *testing.T) {
	type document struct {
		rows  string
		facts []Fact
	}
	var documents []document
	cases := os.DirFS("../../testdata/kinds/cases")
	if err := fs.WalkDir(cases, ".", func(name string, d fs.DirEntry, err error) error {
		if err != nil || d.IsDir() {
			return err
		}
		text, err := fs.ReadFile(cases, name)
		rows, facts := examPage(t, string(text))
		documents = append(documents, document{rows, facts})
		return err
	}); err != nil {
		t.Fatal(err)
	}
	for _, l := range surveyLayouts {
		d := document{rows: strings.Join(surveyLines(l)[:8], "|")}
		for i, r := range surveyRows[:8] {
			d.facts = append(d.facts, surveyFact(i, r, r.value))
		}
		documents = append(documents, d)
	}
	if len(documents) < 30 {
		t.Fatalf("only %d documents", len(documents))
	}
	for _, d := range documents {
		t.Run("", func(t *testing.T) {
			t.Parallel()
			page := asScan(d.rows)
			for end := range page.Words {
				cut := page
				cut.Words = page.Words[:end+1]
				mustNotPanic(t, d.facts, cut)
				verifyOrReport(t, d.facts, withReading(page, cut))
			}
		})
	}
}

// Random pages of the signs a row consists of, with a fixed seed.
func TestVerify_RandomPages(t *testing.T) {
	words := strings.Fields(`Natrium Alpha Seite Ref. bis mg mg/dl mmol/l g/dl /µl x × X * + ++ - -- – / : 1:160 ( ) ,
		< > <5 139 23 2 1/2 245 000 4,2 1,5 10^9/l 10 ^ 9 12.01.2026 12.01. 1-0-1 0 H L ! % negativ positiv`)
	facts := []Fact{
		{ID: "f1", Name: "Natrium", Value: "139", Unit: ptr("mmol/l")},
		{ID: "f2", Name: "Alpha", Value: "4,2"},
		{ID: "f3", Name: "Alpha", Value: "245 000", Unit: ptr("/µl")},
		{ID: "f4", Name: "Stärke", Value: "500", Unit: ptr("mg")},
		{ID: "f5", Name: "Natrium", Value: "negativ"},
	}
	const workers, pages = 4, 500
	for w := range workers {
		t.Run("", func(t *testing.T) {
			t.Parallel()
			r := rand.New(rand.NewPCG(1, uint64(w)))
			reading := func(page func(string) OCRResult) OCRResult {
				var b strings.Builder
				for range 1 + r.IntN(12) {
					b.WriteString(words[r.IntN(len(words))])
					b.WriteString([]string{" ", " ", "  ", "|"}[r.IntN(4)])
				}
				return page(b.String())
			}
			for range pages {
				one := reading([]func(string) OCRResult{asText, asScan}[r.IntN(2)])
				for range r.IntN(3) {
					one.More = append(one.More, reading(asScan).Words)
				}
				mustNotPanic(t, facts, one)
			}
		})
	}
}

// mustNotPanic checks the facts, and the same page without any.
func mustNotPanic(t *testing.T, facts []Fact, r OCRResult) {
	t.Helper()
	verifyOrReport(t, facts, r)
	verifyOrReport(t, nil, r)
}

// verifyOrReport checks the facts; if that panics, the test fails and names the end
// of the readings.
func verifyOrReport(t *testing.T, facts []Fact, r OCRResult) (v Verification, ok bool) {
	t.Helper()
	defer func() {
		if p := recover(); p != nil {
			var ends []string
			for _, words := range append([][]OCRWord{r.Words}, r.More...) {
				var end []string
				for _, w := range words[max(0, len(words)-4):] {
					end = append(end, w.Text)
				}
				ends = append(ends, strings.Join(end, " "))
			}
			t.Errorf("%v; the readings end with %q", p, ends)
		}
	}()
	return Verify(Entry{Module: "health", Type: "lab_report", Facts: facts}, r, checkTime), true
}

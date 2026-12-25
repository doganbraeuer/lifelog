package core

import (
	"strings"
	"testing"
	"unicode/utf8"
)

// tablePage reads rows as probePages does, but with the distances of a real
// page: words one character apart, and two spaces start the next table cell.
func tablePage(rows string) OCRResult {
	const char = 0.01
	r := OCRResult{Engine: "test", Pages: []OCRPage{{Number: 1, Source: SourcePDFText, Width: 1000, Height: 1400}}}
	for l, row := range strings.Split(rows, "|") {
		x := 0.05
		for _, cell := range strings.Split(row, "  ") {
			for _, w := range strings.Fields(cell) {
				width := char * float64(utf8.RuneCountInString(w))
				r.Words = append(r.Words, OCRWord{Text: w, Source: SourcePDFText, Page: 1, Line: l, Box: Box{X: x, Y: 0.03 * float64(l), W: width, H: 0.015}})
				x += width + char
			}
			x += 3 * char
		}
	}
	return r
}

// cellCase: does the row rule confirm the fact {name, value, unit} in rows
// (tablePage)?
type cellCase struct {
	rows, name, value, unit string
	want                    bool
}

func checkCells(t *testing.T, cases []cellCase) {
	t.Helper()
	for _, c := range cases {
		f := Fact{ID: "f1", Name: c.name, Value: c.value}
		if c.unit != "" {
			f.Unit = ptr(c.unit)
		}
		v := Verify(Entry{Facts: []Fact{f}}, tablePage(c.rows), checkTime)
		if got := field(t, v, "facts.f1").Status == FieldConfirmed; got != c.want {
			t.Errorf("{%s, %s %s} in %q: confirmed = %v, want %v", c.name, c.value, c.unit, c.rows, got, c.want)
		}
	}
}

// The name in a heading or a comment, with only words behind it, is no second
// result next to the table row of the number.
func TestNameRowRule_HeadingsAndComments(t *testing.T) {
	checkCells(t, []cellCase{
		{"Eisen und Vitamine|Eisen  52  µg/dl  60 - 160", "Eisen", "52", "µg/dl", true},
		{"Ferritin  12  ng/ml  15 - 150|Ferritin erniedrigt", "Ferritin", "12", "ng/ml", true},

		// Still only the result of the row, and of one row.
		{"Eisen und Vitamine|Eisen  52  µg/dl  60 - 160", "Eisen", "60", "µg/dl", false},
		{"Glukose  94  mg/dl|Glukose  110  mg/dl|Glukose auffällig", "Glukose", "94", "mg/dl", false},
		// A word in a cell of its own is a result, and so is one beside a
		// number in running text.
		{"HBs-Antigen  negativ|HBs-Antigen  2  IU/l", "HBs-Antigen", "2", "IU/l", false},
		{"HBs-Antigen negativ|HBs-Antigen 2 IU/l", "HBs-Antigen", "2", "IU/l", false},
		{"HBs-Antigen negativ|HBs-Antigen  2  IU/l", "HBs-Antigen", "negativ", "", false},
	})
}

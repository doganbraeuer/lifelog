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

// A number printed in several words counts as a whole, never one part of it.
// The number of the next cell is another one.
func TestNameRowRule_WholeNumbers(t *testing.T) {
	checkCells(t, []cellCase{
		// Groups of three digits.
		{"Thrombozyten  245 000 /µl", "Thrombozyten", "245 000", "/µl", true},
		{"Thrombozyten  245 000 /µl", "Thrombozyten", "245", "/µl", false},
		{"Thrombozyten  245 000/µl", "Thrombozyten", "245000", "/µl", true},
		{"Erythrozyten  4 500 000 /µl", "Erythrozyten", "4 500 000", "/µl", true},
		{"Erythrozyten  4 500 000 /µl", "Erythrozyten", "4 500", "/µl", false},
		{"Keimzahl  <10 000 KBE/ml", "Keimzahl", "<10 000", "KBE/ml", true},
		{"Keimzahl  < 10 000 KBE/ml", "Keimzahl", "<10", "KBE/ml", false},
		{"Thrombozyten 245 000, Leukozyten 6,8", "Thrombozyten", "245 000", "", true},
		{"Thrombozyten 245 000, Leukozyten 6,8", "Thrombozyten", "245", "", false},
		{"Thrombozyten  245 000 150 000 - 400 000 /µl", "Thrombozyten", "245 000", "/µl", true},
		{"Thrombozyten  150 000 - 400 000 /µl", "Thrombozyten", "150", "/µl", false},
		{"Thrombozyten  150 000 - 400 000 /µl", "Thrombozyten", "150 000", "/µl", false},

		// Fractions, factors and ratios.
		{"Marcumar  1 1/2 Tabletten", "Marcumar", "1 1/2", "Tabletten", true},
		{"Marcumar  1 1/2 Tabletten", "Marcumar", "1", "Tabletten", false},
		{"Marcumar  1 ½ Tabletten", "Marcumar", "1 1/2", "Tabletten", true},
		{"Marcumar  1 ½ Tabletten", "Marcumar", "1", "Tabletten", false},
		{"Einnahme  3 x 2 Tabletten", "Einnahme", "3 x 2", "Tabletten", true},
		{"Einnahme  3 × 2 Tabletten", "Einnahme", "3 x 2", "Tabletten", true},
		{"Einnahme  3 x 2 Tabletten", "Einnahme", "3", "Tabletten", false},
		{"Einnahme  3 x 2 Tabletten|Einnahme  3 x 1 Tabletten", "Einnahme", "3 x 2", "Tabletten", false},
		{"Schilddrüse  4,2 x 1,5 x 1,8 cm", "Schilddrüse", "4,2 x 1,5 x 1,8", "cm", true},
		{"Schilddrüse  4,2 x 1,5 x 1,8 cm", "Schilddrüse", "4,2", "cm", false},
		{"ANA  1 : 160", "ANA", "1 : 160", "", true},
		{"ANA  1 : 160", "ANA", "1", "", false},
		{"ANA  1 :160", "ANA", "1", "", false},

		// Another number stands next to it: the next cell, a reference range,
		// a strength, a decimal.
		{"Natrium  139  136 - 145  mmol/l", "Natrium", "139", "mmol/l", true},
		{"Natrium  139 136 - 145 mmol/l", "Natrium", "139", "mmol/l", true},
		{"Natrium  139 136 -145 mmol/l", "Natrium", "139", "mmol/l", true},
		{"Natrium  139 136 bis 145 mmol/l", "Natrium", "139", "mmol/l", true},
		{"Natrium  139 (136 - 145) mmol/l", "Natrium", "139", "mmol/l", true},
		{"MCV  88  100  fl", "MCV", "88", "fl", true},
		{"Kalium  4,1 350", "Kalium", "4,1", "", true},
		{"Ibuprofen 400 1/2 Tablette", "Ibuprofen", "400", "", true},

		// "x" and digits that belong to the unit.
		{"Leukozyten  6,8 x 10^9/l", "Leukozyten", "6,8", "G/l", true},
		{"Leukozyten  6,8 × 10 9/l", "Leukozyten", "6,8", "G/l", true},
		{"Erythrozyten  4,5 x 10 6/µl", "Erythrozyten", "4,5", "10⁶/µl", true},
		{"Einnahme  3 x täglich", "Einnahme", "3", "x täglich", true},
	})
}

// The unit beside the value is the value's unit; "l" and "h" are units if the
// fact says so and they are printed in lower case.
func TestNameRowRule_UnitBesideTheValue(t *testing.T) {
	checkCells(t, []cellCase{
		{"Albumin  12 mg/l  18 mg/24h", "Albumin", "12", "mg/24h", false},
		{"Albumin  12 mg/l  18 mg/24h", "Albumin", "12", "mg/l", true},
		{"Albumin  12  mg/l  18  mg/24h", "Albumin", "12", "mg/24h", false},
		{"Quick  95 % 12,1 sek", "Quick", "95", "sek", false},
		{"Atemfluss  0,5 l/min 24 h", "Atemfluss", "0,5", "h", false},
		{"Temperatur  37,2 °C  98,9 °F", "Temperatur", "37,2", "°F", false},

		// Nothing that looks like a unit stands beside the value.
		{"Kalium  4,1  3,5 - 5,1  mmol/l", "Kalium", "4,1", "mmol/l", true},
		{"Kalium  4,1 +/- 0,2 mmol/l", "Kalium", "4,1", "mmol/l", true},
		{"Kalium  4,1 (3,5 - 5,1) mmol/l", "Kalium", "4,1", "mmol/l", true},

		{"Urinvolumen  1,8 l", "Urinvolumen", "1,8", "l", true},
		{"Urinvolumen  1,8  l", "Urinvolumen", "1,8", "L", true},
		{"Sammelzeit  24 h", "Sammelzeit", "24", "h", true},
		{"FEV1  3,2 l  95 %", "FEV1", "3,2", "l", true},
		{"FEV1  3,2 l  95 %", "FEV1", "3,2", "%", false},
		// A capital L or H is the lab's mark, and it was not read.
		{"Kalium  5,4 L  mmol/l", "Kalium", "5,4", "mmol/l", false},
		{"Kalium  5,4 L", "Kalium", "5,4", "l", false},
		{"Kalium  5,4  mmol/l H", "Kalium", "5,4", "mmol/l", false},
	})
}

// A name behind a dash is part of another one, if it has a row of its own.
func TestNameRowRule_NameBehindADash(t *testing.T) {
	both := "Cholesterin  212  mg/dl|HDL - Cholesterin  61  mg/dl"
	checkCells(t, []cellCase{
		{both, "Cholesterin", "212", "mg/dl", true},
		{both, "Cholesterin", "61", "mg/dl", false},
		{both, "HDL - Cholesterin", "61", "mg/dl", true},
		{"HDL- Cholesterin  61  mg/dl|Cholesterin  212  mg/dl", "Cholesterin", "212", "mg/dl", true},
		{"Cholesterin  mg/dl|HDL - Cholesterin  61  mg/dl", "Cholesterin", "61", "mg/dl", false}, // its result is lost

		// Without a row of its own it is the name after a heading or a note.
		{"Blutabnahme - Kalium 4,1 mmol/l", "Kalium", "4,1", "mmol/l", true},
		// A list sign.
		{"- Cholesterin  212  mg/dl|HDL - Cholesterin  61  mg/dl", "Cholesterin", "212", "mg/dl", true},
		{"Triglyceride  90  mg/dl|- Cholesterin  212  mg/dl", "Cholesterin", "212", "mg/dl", true},
	})
	// One reading has lost the row of its own.
	lost := "HDL - Cholesterin 61 mg/dl"
	full := "Cholesterin 212 mg/dl|" + lost
	if scanConfirms("Cholesterin", "61", "mg/dl", lost, full, lost) {
		t.Error("Cholesterin 61 confirmed, but another reading shows its own row")
	}
	if !scanConfirms("Cholesterin", "212", "mg/dl", full, lost, full) {
		t.Error("Cholesterin 212 not confirmed")
	}
}

// A star right before the number is the lab's mark, like one behind it.
func TestNameRowRule_StarBeforeTheNumber(t *testing.T) {
	for _, c := range []struct {
		rows, name, value, unit, flag string
		want                          bool
	}{
		{"HbA1c  *6,2  %  4,0 - 6,0", "HbA1c", "6,2", "%", "*", true},
		{"HbA1c  *6,2  %  4,0 - 6,0", "HbA1c", "6,2", "%", "", false}, // the mark is missing
		{"Eosinophile  *6%  0 - 4", "Eosinophile", "6", "%", "*", true},
		{"CRP  *15mg/l  0 - 5", "CRP", "15", "mg/l", "*", true},

		{"Leukozyten  6,8 *10^9/l  4,0 - 10,0", "Leukozyten", "6,8", "*10^9/l", "", true},
		{"Kalium *1  4,1  mmol/l", "Kalium", "1", "mmol/l", "*", false},
		{"Kalium *1)  4,1  mmol/l", "Kalium", "4,1", "mmol/l", "", true},
	} {
		f := Fact{ID: "f1", Name: c.name, Value: c.value, Unit: &c.unit}
		if c.flag != "" {
			f.Flag = &c.flag
		}
		v := Verify(Entry{Facts: []Fact{f}}, tablePage(c.rows), checkTime)
		if got := field(t, v, "facts.f1").Status == FieldConfirmed; got != c.want {
			t.Errorf("{%s, %s %s, mark %q} in %q: confirmed = %v, want %v", c.name, c.value, c.unit, c.flag, c.rows, got, c.want)
		}
	}
}

// A single letter in a cell of its own is what the OCR made of a line or a spot: no
// second result beside a number.
func TestNameRowRule_SingleLetterOnAScan(t *testing.T) {
	const rows = "Kalium  e|Kalium  4,1  mmol/l"
	page := tablePage(rows)
	unit := "mmol/l"
	e := Entry{Facts: []Fact{{ID: "f1", Name: "Kalium", Value: "4,1", Unit: &unit}}}
	if got := field(t, Verify(e, page, checkTime), "facts.f1").Status; got == FieldConfirmed {
		t.Error("printed in a PDF, the letter is a result: 4,1 must stay open")
	}
	for i := range page.Words {
		page.Words[i].Source = SourceOCR
	}
	if got := field(t, Verify(e, page, checkTime), "facts.f1").Status; got != FieldConfirmed {
		t.Errorf("%s on a scan: 4,1 is %s", rows, got)
	}
	// A word is a result, and so is another number.
	for _, other := range []string{"Kalium  folgt|Kalium  4,1  mmol/l", "Kalium  5|Kalium  4,1  mmol/l"} {
		page := tablePage(other)
		for i := range page.Words {
			page.Words[i].Source = SourceOCR
		}
		if got := field(t, Verify(e, page, checkTime), "facts.f1").Status; got == FieldConfirmed {
			t.Errorf("%s: 4,1 confirmed", other)
		}
	}
}

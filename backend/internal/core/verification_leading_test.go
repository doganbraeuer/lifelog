package core

import (
	"slices"
	"strings"
	"testing"
	"unicode/utf8"
)

// columnsPage is a page with a table whose cells stand below each other: one row per
// line, two spaces between the cells, "_" for a cell without text.
func columnsPage(source string, readings ...string) OCRResult {
	const char = 0.01
	columns := []float64{0.05, 0.30, 0.45, 0.60, 0.75}
	r := OCRResult{Engine: "test", Pages: []OCRPage{{Number: 1, Source: source, Width: 1000, Height: 1400}}}
	for i, rows := range readings {
		var words []OCRWord
		for l, row := range strings.Split(strings.TrimSpace(rows), "\n") {
			for c, cell := range strings.Split(strings.TrimSpace(row), "  ") {
				x := columns[c]
				for _, w := range strings.Fields(strings.ReplaceAll(cell, "_", "")) {
					width := char * float64(utf8.RuneCountInString(w))
					words = append(words, OCRWord{Text: w, Source: source, Page: 1, Line: l, Box: Box{X: x, Y: 0.02 * float64(l), W: width, H: 0.014}})
					x += width + char
				}
			}
		}
		if i == 0 {
			r.Words = words
		} else {
			r.More = append(r.More, words)
		}
	}
	return r
}

type columnsCase struct {
	name, value, unit string
	want              bool
}

func checkColumns(t *testing.T, source string, readings []string, cases ...columnsCase) {
	t.Helper()
	for _, c := range cases {
		f := Fact{ID: "f1", Name: c.name, Value: c.value}
		if c.unit != "" {
			f.Unit = ptr(c.unit)
		}
		v := Verify(Entry{Module: "health", Facts: []Fact{f}}, columnsPage(source, readings...), checkTime)
		if got := field(t, v, "facts.f1").Status == FieldConfirmed; got != c.want {
			t.Errorf("{%s, %s %s}: confirmed = %v, want %v", c.name, c.value, c.unit, got, c.want)
		}
	}
}

const (
	leadingTable = `Untersuchung  Norm  Einheit  Wert
Hämoglobin  12,0-16,0  g/dl  13,8
Hämatokrit  36-46  %  41
MCV  80 - 96  fl  91
Eosinophile  <4  %  2,5
Kalium  3,5-5,1  mmol/l  5,6
CRP  <5  mg/l  <0,6`

	usualTable = `Untersuchung  Ergebnis  Norm  Einheit  Vorwert
Natrium  139  135-145  mmol/l  141
Kalium  4,1  3,5-5,1  mmol/l  4,4
Chlorid  101  98-107  mmol/l  99
Calcium  2,30  2,15-2,50  mmol/l  2,41`
)

// without a cell: as if the OCR had lost it, or the page had none.
func withoutResults(rows string) string {
	return strings.NewReplacer("  139  ", "  _  ", "  4,1  ", "  _  ", "  101  ", "  _  ", "  2,30  ", "  _  ").Replace(rows)
}

func withoutHeading(rows string) string { return rows[strings.Index(rows, "\n")+1:] }

// below puts lines between the heading of a table and its first row.
func below(rows, lines string) string {
	heading, rest, _ := strings.Cut(rows, "\n")
	return heading + "\n" + lines + "\n" + rest
}

const sections = `Klinikum Beispielstadt
Hämatologie
Abnahme  _  14.08.2026
Blutbild
Kleines Blutbild`

func TestLeadingReference(t *testing.T) {
	results := []columnsCase{
		{"Hämoglobin", "13,8", "g/dl", true}, {"MCV", "91", "fl", true}, {"Eosinophile", "2,5", "%", true}, {"CRP", "<0,6", "mg/l", true},
		{"Hämoglobin", "12,0", "g/dl", false}, {"Hämoglobin", "16,0", "g/dl", false}, {"MCV", "80", "fl", false},
		{"Eosinophile", "4", "%", false}, {"Eosinophile", "<4", "%", false}, {"CRP", "<5", "mg/l", false},
	}
	misread := strings.NewReplacer("12,0-16,0", "12,0 16,0", "<4", "4").Replace(leadingTable)
	for name, readings := range map[string][]string{
		"with its heading":                   {leadingTable},
		"without a heading":                  {withoutHeading(leadingTable)},
		"titles and a date below heading":    {below(leadingTable, sections)},
		"one reading without dash and sign":  {leadingTable, misread, leadingTable},
		"first reading without them":         {misread, leadingTable, leadingTable},
		"another table with results first":   {leadingTable + "\n\nBefund vom Vortag\n" + usualTable},
		"below a table with results first":   {usualTable + "\n\nBefund vom Vortag\n" + leadingTable},
		"a letterhead with several columns":  {"Klinikum  Labor  Telefon\n\n\n\n" + leadingTable},
		"a heading of two lines, both above": {"_  Norm-\n" + strings.Replace(leadingTable, "Norm", "bereich", 1)},
	} {
		t.Run(name, func(t *testing.T) {
			source := SourcePDFText
			if len(readings) > 1 {
				source = SourceOCR
			}
			cases := results
			if strings.Contains(name, "another table") || strings.Contains(name, "below a table") {
				cases = slices.DeleteFunc(slices.Clone(results), func(c columnsCase) bool { return c.name == "Kalium" })
				cases = append(cases, columnsCase{"Natrium", "139", "mmol/l", true}, columnsCase{"Natrium", "141", "mmol/l", false})
			}
			checkColumns(t, source, readings, cases...)
		})
	}
}

// The older value behind the reference must never take the place of a result.
func TestLeadingReference_UsualTables(t *testing.T) {
	older := []columnsCase{{"Natrium", "141", "mmol/l", false}, {"Kalium", "4,4", "mmol/l", false}, {"Calcium", "2,41", "mmol/l", false}}
	lost, far := withoutResults(usualTable), below(usualTable, sections)
	words := `Untersuchung  Ergebnis  Norm  Einheit  Vorwert
Leukozyten  negativ  0-10  /µl  25
Erythrozyten  negativ  0-5  /µl  10
Eiweiß  negativ  0-15  mg/dl  30`
	for name, c := range map[string]struct {
		readings []string
		cases    []columnsCase
	}{
		"complete":                      {[]string{usualTable}, append(older, columnsCase{"Natrium", "139", "mmol/l", true})},
		"results lost once":             {[]string{lost, usualTable, usualTable}, append(older, columnsCase{"Natrium", "139", "mmol/l", true})},
		"results lost twice":            {[]string{lost, usualTable, lost}, older},
		"the same without a heading":    {[]string{withoutHeading(lost), withoutHeading(lost), withoutHeading(usualTable)}, older},
		"results lost everywhere":       {[]string{lost, lost, lost}, older},
		"heading far above":             {[]string{withoutResults(far), withoutResults(far), withoutResults(far)}, older},
		"heading of the results only":   {[]string{withoutResults(strings.Replace(far, "Norm  Einheit  Vorwert", "_", 1))}, older},
		"heading of two lines":          {[]string{"_  Ergebnis\n" + strings.Replace(lost, "Ergebnis", "_", 1)}, older},
		"the names have no heading":     {[]string{strings.Replace(lost, "Untersuchung", "_", 1)}, older},
		"words as results":              {[]string{words}, []columnsCase{{"Leukozyten", "negativ", "", true}, {"Leukozyten", "25", "/µl", false}}},
		"words, no heading":             {[]string{withoutHeading(words)}, []columnsCase{{"Leukozyten", "negativ", "", true}, {"Eiweiß", "30", "mg/dl", false}}},
		"marks as results":              {[]string{strings.ReplaceAll(words, "negativ", "+")}, []columnsCase{{"Leukozyten", "+", "", true}, {"Leukozyten", "25", "/µl", false}}},
		"only two rows":                 {[]string{"Hämoglobin  12,0-16,0  g/dl  13,8\nHämatokrit  36-46  %  41"}, []columnsCase{{"Hämoglobin", "13,8", "g/dl", false}}},
		"two values behind the range":   {[]string{"Natrium  135-145  139  141\nKalium  3,5-5,1  4,1  4,4\nChlorid  98-107  101  99"}, []columnsCase{{"Natrium", "139", "", false}, {"Natrium", "141", "", false}}},
		"a word belongs to the number":  {[]string{"Musterol  7-10  Tage  20 Stück\nBeispielin  3-5  Tage  10 Stück\nTestamin  5-7  Tage  30 Stück"}, []columnsCase{{"Musterol", "20", "Tage", false}, {"Musterol", "7", "Tage", false}}},
		"one more value than the range": {[]string{strings.Replace(leadingTable, "80 - 96  fl  91", "80 - 96  fl  91  88", 1)}, []columnsCase{{"MCV", "91", "fl", false}, {"MCV", "88", "fl", false}}},
		"ranges as results":             {[]string{"Leukozyten  3-5  /µl  <10\nErythrozyten  0-2  /µl  <5\nEpithelien  0-1  /µl  <3"}, []columnsCase{{"Leukozyten", "<10", "/µl", false}}},
		"some ranges as results":        {[]string{"Leukozyten  3-5  /µl  8\nErythrozyten  0-2  /µl  4\nEpithelien  0-1  /µl  2\nGlukose  21  mg/dl  19\nEiweiß  12  mg/dl  14\nKeton  5  mg/dl  6\nBilirubin  1  mg/dl  2"}, []columnsCase{{"Leukozyten", "8", "/µl", false}, {"Glukose", "21", "mg/dl", true}}},
	} {
		t.Run(name, func(t *testing.T) {
			source := SourcePDFText
			if len(c.readings) > 1 {
				source = SourceOCR
			}
			checkColumns(t, source, c.readings, c.cases...)
		})
	}
}

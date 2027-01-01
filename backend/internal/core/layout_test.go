package core

import (
	"slices"
	"strings"
	"testing"
)

// cell is a word with its own program line and a box.
func cell(text string, line int, x, y, h float64) OCRWord {
	return OCRWord{Text: text, Source: SourcePDFText, Page: 1, Line: line, Box: Box{X: x, Y: y, W: 0.05, H: h}}
}

func texts(words []OCRWord) string {
	var out []string
	for _, w := range words {
		out = append(out, w.Text)
	}
	return strings.Join(out, " ")
}

// lineTexts returns the words per Line, in order.
func lineTexts(words []OCRWord) []string {
	var out []string
	for i, w := range words {
		if i == 0 || w.Line != words[i-1].Line {
			out = append(out, w.Text)
		} else {
			out[len(out)-1] += " " + w.Text
		}
	}
	return out
}

// TestArrangeRows_TableReadByColumn: pdftotext gives each column as a
// block, i.e. the table below comes as 6 lines, column by column.
func TestArrangeRows_TableReadByColumn(t *testing.T) {
	words := []OCRWord{
		cell("Hämoglobin", 0, 0.03, 0.188, 0.019),
		cell("Leukozyten", 1, 0.03, 0.203, 0.019),
		cell("14,2", 2, 0.27, 0.188, 0.019),
		cell("6,8", 3, 0.27, 0.203, 0.019),
		cell("g/dl", 4, 0.40, 0.188, 0.019),
		cell("G/l", 5, 0.40, 0.203, 0.019),
	}
	got := arrangeRows(words)
	want := []string{"Hämoglobin 14,2 g/dl", "Leukozyten 6,8 G/l"}
	if lines := lineTexts(got); !slices.Equal(lines, want) {
		t.Errorf("rows %q, want %q", lines, want)
	}
	if words[2].Line != 2 {
		t.Error("input was changed")
	}
}

func TestArrangeRows_TiltedRowChains(t *testing.T) {
	// A slightly tilted row: each cell 0.006 lower than the one before.
	// First and last cell no longer overlap enough, but each neighbour does.
	words := []OCRWord{
		cell("a", 0, 0.1, 0.300, 0.012),
		cell("b", 1, 0.3, 0.306, 0.012),
		cell("c", 2, 0.5, 0.312, 0.012),
		cell("next", 3, 0.1, 0.330, 0.012),
	}
	if sameRow(words[0].Box, words[2].Box) {
		t.Fatal("test setup: a and c should not overlap enough on their own")
	}
	if lines := lineTexts(arrangeRows(words)); !slices.Equal(lines, []string{"a b c", "next"}) {
		t.Errorf("rows %q", lines)
	}
}

func TestArrangeRows_KeepsSeparateRows(t *testing.T) {
	words := []OCRWord{
		cell("oben", 0, 0.1, 0.10, 0.02),
		cell("unten", 1, 0.1, 0.115, 0.02), // overlaps by 0.005 = 25 %
		// A tall box over both rows (e.g. a stamp read as one line) joins
		// neither.
		cell("Stempel", 2, 0.6, 0.095, 0.05),
	}
	got := lineTexts(arrangeRows(words))
	if len(got) != 3 {
		t.Errorf("rows %q, want 3 separate rows", got)
	}
}

func TestArrangeRows_PagesAndOrder(t *testing.T) {
	p2 := cell("zwei", 5, 0.1, 0.01, 0.02)
	p2.Page = 2
	words := []OCRWord{
		p2,
		cell("rechts", 1, 0.6, 0.5, 0.02),
		cell("links", 0, 0.1, 0.5, 0.02),
		cell("oben", 2, 0.1, 0.1, 0.02),
	}
	got := arrangeRows(words)
	if s := texts(got); s != "oben links rechts zwei" {
		t.Errorf("order %q", s)
	}
	if got[3].Page != 2 || got[3].Line == got[2].Line {
		t.Errorf("page 2 must be its own row: %+v", got[3])
	}
}

func TestArrangeRows_TextUnchanged(t *testing.T) {
	words := WordsFromText("b\na")
	if got := arrangeRows(words); texts(got) != "b a" || got[0].Line != 0 || got[1].Line != 1 {
		t.Errorf("text import changed: %+v", got)
	}
}

// TestVerify_TableReadByColumn: the whole effect on the check.
func TestVerify_TableReadByColumn(t *testing.T) {
	words := []OCRWord{
		cell("Hämoglobin", 0, 0.03, 0.188, 0.019),
		cell("14,2", 1, 0.27, 0.188, 0.019),
		cell("g/dl", 2, 0.40, 0.188, 0.019),
	}
	e := Entry{Facts: []Fact{{ID: "f1", Name: "Hämoglobin", Value: "14,2", Unit: ptr("g/dl")}}}
	v := Verify(e, OCRResult{Words: words}, checkTime)
	fc := field(t, v, "facts.f1")
	if fc.Status != FieldConfirmed || len(fc.Locations) != 1 {
		t.Fatalf("got %+v, want confirmed with one location", fc)
	}
	// One box from the value to the end of the unit.
	if b := fc.Locations[0].Box; b.X != 0.27 || b.X+b.W < 0.449 {
		t.Errorf("box %+v", b)
	}
}

func TestRowTexts(t *testing.T) {
	words := []OCRWord{
		cell("Hämoglobin", 0, 0.03, 0.188, 0.019),
		cell("g/dl", 2, 0.40, 0.188, 0.019),
		cell("14,2", 1, 0.27, 0.188, 0.019),
		cell("Befundart:", 3, 0.03, 0.25, 0.019),
	}
	if got := RowTexts(words); !slices.Equal(got, []string{"Hämoglobin 14,2 g/dl", "Befundart:"}) {
		t.Errorf("rows %q", got)
	}
	if got := RowTexts(nil); got == nil || len(got) != 0 {
		t.Errorf("no words: %#v", got)
	}
}

// ocrLine is one program line of four words from x = 0.05 to 0.55 or of two
// from x = 0.65 to 0.9, tilted by slope.
func ocrLine(page, line int, y, slope float64, words string) []OCRWord {
	xs := map[int][]float64{4: {0.05, 0.2, 0.35, 0.5}, 2: {0.65, 0.85}}
	var out []OCRWord
	texts := strings.Fields(words)
	for i, w := range texts {
		x := xs[len(texts)][i]
		out = append(out, OCRWord{Text: w, Source: SourceOCR, Page: page, Line: line, Box: Box{X: x, Y: y + slope*x, W: 0.05, H: 0.012}})
	}
	return out
}

// tiltedTable is a table of five rows, each read as two program lines.
func tiltedTable(page int, slope float64) (words []OCRWord, want []string) {
	for i, r := range []string{"alba", "brunt", "corvo", "delph", "elster"} {
		y := 0.1 + 0.02*float64(i)
		left, right := r+" ta ko ri", "1"+r+" um"
		words = append(words, ocrLine(page, 2*i, y, slope, left)...)
		words = append(words, ocrLine(page, 2*i+1, y, slope, right)...)
		want = append(want, left+" "+right)
	}
	return words, want
}

// On a tilted photo the box of a long line reaches into the rows above and
// below; the rows stay apart all the same.
func TestArrangeRows_TiltedPhoto(t *testing.T) {
	up, rows := tiltedTable(1, -0.06)
	down, _ := tiltedTable(1, 0.06)
	second, _ := tiltedTable(2, 0.06)
	twoPages := append(slices.Clone(up), second...)
	// One line of the page is crooked, the page is straight.
	crooked, _ := tiltedTable(1, 0)
	crooked = append(crooked, ocrLine(1, 20, 0.3, 0.1, "ein schiefer Stempel hier")...)
	for name, c := range map[string]struct {
		words []OCRWord
		want  []string
	}{
		"right end higher":                {up, rows},
		"right end lower":                 {down, rows},
		"two pages with a different tilt": {twoPages, append(slices.Clone(rows), rows...)},
		"one crooked line":                {crooked, append(slices.Clone(rows), "ein schiefer Stempel hier")},
	} {
		got := arrangeRows(c.words)
		if lines := lineTexts(got); !slices.Equal(lines, c.want) {
			t.Errorf("%s: rows %q, want %q", name, lines, c.want)
		}
		// Only the comparison is straightened: a location still marks the
		// place in the photo.
		for _, w := range got {
			if i := slices.IndexFunc(c.words, func(v OCRWord) bool { return v.Page == w.Page && v.Text == w.Text && v.Box == w.Box }); i < 0 {
				t.Errorf("%s: the box of %q moved to %+v", name, w.Text, w.Box)
			}
		}
	}
}

// Two crooked lines say nothing about the page, and a text layer has no tilt:
// the two ends of a straight row stay together, as before.
func TestArrangeRows_NoTiltAssumed(t *testing.T) {
	row := []OCRWord{cell("links", 0, 0.05, 0.5, 0.012), cell("rechts", 1, 0.9, 0.5, 0.012)}
	for source, lines := range map[string]int{SourceOCR: 2, SourcePDFText: 5} {
		words := slices.Clone(row)
		for i := range lines {
			words = append(words, ocrLine(1, 2+i, 0.1+0.05*float64(i), 0.06, "ta ko ri um")...)
		}
		for i := range words {
			words[i].Source = source
		}
		if got := lineTexts(arrangeRows(words)); !slices.Contains(got, "links rechts") {
			t.Errorf("%s, %d crooked lines: rows %q, want the straight row in one", source, lines, got)
		}
	}
}

// highWord is a page as the OCR reads it cell by cell, with a word in the row "MCV"
// that it read too high: into the row below or above.
func highWord(titles int, top, height float64) []OCRWord {
	var words []OCRWord
	for i := range titles {
		words = append(words, ocrLine(1, i, 0.05+0.03*float64(i), 0, "ein Satz über allem")...)
	}
	line := 10
	for r, row := range []string{"Zone 7,1 km 5-9", "MCV 91,2 fl 80-96", "MCH 29,1 pg 27-33", "Takt 60 min 50-70"} {
		for c, w := range strings.Fields(row) {
			y, h := 0.3+0.014*float64(r), 0.01
			if w == "fl" {
				y, h = y+top, height
			}
			words = append(words, OCRWord{Text: w, Source: SourceOCR, Page: 1, Line: line, Box: Box{X: 0.05 + 0.2*float64(c), Y: y, W: 0.05, H: h}})
			line++
		}
	}
	return words
}

// One word that the OCR read too high must not join two rows: "MCV MCH 91,2 29,1"
// would give no name its own value.
func TestArrangeRows_HighWord(t *testing.T) {
	title := "ein Satz über allem"
	apart := []string{"Zone 7,1 km 5-9", "MCV 91,2 fl 80-96", "MCH 29,1 pg 27-33", "Takt 60 min 50-70"}
	for name, c := range map[string]struct {
		words []OCRWord
		want  []string
	}{
		"into the row below": {highWord(3, 0, 0.0195), append([]string{title, title, title}, apart...)},
		"into the row above": {highWord(3, -0.0095, 0.0195), append([]string{title, title, title}, apart...)},
		// Without long lines nobody knows whether the page is tilted.
		"tilt not known": {highWord(2, 0, 0.0195), []string{title, title, apart[0], "MCV MCH 91,2 29,1 fl pg 80-96 27-33", apart[3]}},
	} {
		if got := lineTexts(arrangeRows(c.words)); !slices.Equal(got, c.want) {
			t.Errorf("%s: rows\n%q, want\n%q", name, got, c.want)
		}
	}
}

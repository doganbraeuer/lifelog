package core

import (
	"fmt"
	"math"
	"strings"
	"testing"
	"unicode/utf8"
)

// listPage is a page with a list as practices print it: a day and free text per line, two
// spaces between them. "+" begins a line in which the text of the line above goes on: it
// stands a little closer than the next row. "&" puts a line on the same height as the one
// above, as a reading does that takes two lines for one. "^" leaves an empty line, "%" begins
// a new page.
func listPage(source string, readings ...string) OCRResult {
	const char, row = 0.01, 0.03
	r := OCRResult{Engine: "test", Pages: []OCRPage{{Number: 1, Source: source, Width: 1000, Height: 1400}, {Number: 2, Source: source, Width: 1000, Height: 1400}}}
	for i, text := range readings {
		var words []OCRWord
		y, line, page := 0.1, 0, 1
		for _, l := range strings.Split(text, "\n") {
			switch l[0] {
			case '+':
				y, line = y+0.85*row, line+1
			case '&':
				y += row
			case '^':
				y, line = y+2*row, line+1
			case '%':
				y, line, page = 0.1+row, line+1, 2
			default:
				y, line = y+row, line+1
			}
			for c, cell := range strings.Split(strings.TrimLeft(l, "+&^%"), "  ") {
				x := []float64{0.05, 0.2}[c]
				for _, w := range strings.Fields(strings.ReplaceAll(cell, "_", "")) {
					width := char * float64(utf8.RuneCountInString(w))
					words = append(words, OCRWord{Text: w, Source: source, Page: page, Line: line, Box: Box{X: x, Y: y, W: width, H: 0.014}})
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

const day1, day2, day3 = "2026-01-12", "2026-01-26", "2026-02-09"

func preparation(name string, row int, date string) Fact {
	return fieldFact("preparation", name, "", row, date)
}

func volume(ml string, row int, date string) Fact { return fieldFact("amount", ml, "ml", row, date) }

// A list with a day and free text per line: mostly only the day tells the rows apart.
func TestVerify_RowsOfAList(t *testing.T) {
	const common = "12.01.2026  Ferromust in 500 ml\n26.01.2026  Magnemust in 500 ml"
	const oneDay = "12.01.2026  I Ferromust: 36 ml\n12.01.2026  Inf: Magnemust, xorem\n26.01.2026  Zinkomust"
	const merged = "12.01.2026  Ferromust\n&26.01.2026  Magnemust"
	const apart = "12.01.2026  Ferromust\n26.01.2026  Magnemust"
	const lost = "12.01.2026  Fenomust\n26.01.2026  Magnemust"
	const sameDay = "12.01.2026  Ferromust 36 ml\n&12.01.2026  Magnemust\n26.01.2026  Zinkomust"
	const twice = "12.01.2026  Magnemust\n26.01.2026  Magnemust"
	const misread = "12.01.2026  Maqnernust\n26.01.2026  Magnemust"
	commonRows := func(asked Fact, other Fact) []Fact { return list(asked, other, volume("500", 2, day2)) }
	for _, c := range []valueCase{
		// Only the day of the own row stands in the line.
		{"a common amount, row 1", "", commonRows(preparation("Ferromust", 1, day1), preparation("Magnemust", 2, day2)), true, []string{common}},
		{"a common amount, row 2", "", commonRows(preparation("Magnemust", 2, day2), preparation("Ferromust", 1, day1)), true, []string{common}},
		{"a common amount, exchanged into row 2", "", commonRows(preparation("Ferromust", 2, day2), preparation("Magnemust", 1, day1)), false, []string{common}},
		{"a common amount, exchanged into row 1", "", commonRows(preparation("Magnemust", 1, day1), preparation("Ferromust", 2, day2)), false, []string{common}},

		// Two rows share the day.
		{"two rows of one day, row 1", "", list(preparation("Ferromust", 1, day1), volume("36", 1, day1), preparation("Magnemust", 2, day1), preparation("Zinkomust", 3, day2)), true, []string{oneDay}},
		{"two rows of one day, its amount", "", list(volume("36", 1, day1), preparation("Ferromust", 1, day1), preparation("Magnemust", 2, day1), preparation("Zinkomust", 3, day2)), true, []string{oneDay}},
		{"two rows of one day, row 2", "", list(preparation("Magnemust", 2, day1), preparation("Ferromust", 1, day1), volume("36", 1, day1), preparation("Zinkomust", 3, day2)), true, []string{oneDay}},
		{"two rows of one day, in row 2 what stands in row 1", "", list(preparation("Ferromust", 2, day1), preparation("Ferromust", 1, day1), volume("36", 1, day1)), false, []string{oneDay}},
		{"two rows of one day, in row 1 what stands in row 2", "", list(preparation("Magnemust", 1, day1), volume("36", 1, day1), preparation("xorem", 2, day1)), false, []string{oneDay}},
		{"two rows of one day, both say the same", "", list(preparation("Ferromust", 2, day1), preparation("Ferromust", 1, day1)), false, []string{apart}},
		{"two rows of one day, the preparation moved down", "", list(preparation("Ferromust", 2, day1), preparation("Magnemust", 2, day1), preparation("xorem", 1, day1)), false,
			[]string{"12.01.2026  Ferromust, xorem\n12.01.2026  Magnemust"}},
		{"two rows of one day, the amounts exchanged", "", list(volume("600", 1, day1), preparation("Oxymust", 1, day1), preparation("Magnemust", 2, day1), volume("36", 2, day1)), false,
			[]string{"12.01.2026  Oxymust: 36 ml\n12.01.2026  Magnemust 600 ml"}},
		{"a row per preparation in one line", "", list(preparation("Magnemust", 2, day1), preparation("Ferromust", 1, day1), preparation("Zinkomust", 3, day2)), true,
			[]string{"12.01.2026  Ferromust, Magnemust\n26.01.2026  Zinkomust"}},

		// One reading takes two lines for one.
		{"one reading merges two lines, row 1", "", list(preparation("Ferromust", 1, day1), preparation("Magnemust", 2, day2)), true, []string{merged, apart, apart}},
		{"one reading merges two lines, row 2", "", list(preparation("Magnemust", 2, day2), preparation("Ferromust", 1, day1)), true, []string{merged, apart, apart}},
		{"one reading merges two lines, exchanged", "", list(preparation("Ferromust", 2, day2), preparation("Magnemust", 1, day1)), false, []string{merged, apart, apart}},
		{"one reading merges two lines, the day of the row below", "", list(preparation("Ferromust", 1, day2), preparation("Magnemust", 2, day2)), false, []string{merged, apart, apart}},
		{"another reading merges two lines, the day of the row below", "", list(preparation("Ferromust", 1, day2), preparation("Magnemust", 2, day2)), false, []string{apart, merged, apart}},
		{"the last reading merges two lines, the day of the row below", "", list(preparation("Ferromust", 1, day2), preparation("Magnemust", 2, day2)), false, []string{apart, apart, merged}},
		{"one reading merges two lines, the day of the row above", "", list(preparation("Magnemust", 2, day1), preparation("Ferromust", 1, day1)), false, []string{merged, apart, apart}},
		{"another reading merges two lines, the day of the row above", "", list(preparation("Magnemust", 2, day1), preparation("Ferromust", 1, day1)), false, []string{apart, merged, apart}},
		{"the others have lost the word", "", list(preparation("Ferromust", 1, day2), preparation("Magnemust", 2, day2)), false, []string{merged, lost, lost}},
		{"the others have lost the word, no row", "", list(preparation("Ferromust", 0, day2)), false, []string{merged, lost, lost}},
		{"every reading merges them", "", list(preparation("Ferromust", 2, day2), preparation("Magnemust", 1, day1)), false, []string{merged, merged}},
		{"every reading merges them, row 1", "", list(preparation("Ferromust", 1, day1), preparation("Magnemust", 2, day2)), true, []string{merged, merged}},
		{"every reading merges them, row 2", "", list(preparation("Magnemust", 2, day2), preparation("Ferromust", 1, day1)), true, []string{merged}},
		{"every reading merges them, the day of the row below", "", list(preparation("Ferromust", 1, day2), preparation("Magnemust", 2, day2)), false, []string{merged}},
		{"every reading merges them, the day of the row above", "", list(preparation("Magnemust", 2, day1), preparation("Ferromust", 1, day1)), false, []string{merged, merged}},
		{"every reading merges them, no row", "", list(preparation("Ferromust", 0, day2)), false, []string{merged, merged}},
		{"every reading merges two lines of one day, the amount of the other one", "", list(volume("36", 2, day1), preparation("Magnemust", 2, day1), preparation("Ferromust", 1, day1)), false, []string{sameDay}},
		{"every reading merges two lines of one day, its amount", "", list(volume("36", 1, day1), preparation("Ferromust", 1, day1), preparation("Magnemust", 2, day1)), true, []string{sameDay}},
		{"the day of the merged line is that of the row below", "", list(preparation("Magnemust", 0, day1)), false, []string{"12.01.2026  Ferromust\n_  Magnemust\n&26.01.2026  Zinkomust"}},
		{"the unit is that of the row below", "", list(volume("36", 0, day2)), false, []string{"12.01.2026  36\n&_  ml 26.01.2026"}},
		{"the lines above are merged and lost a day", "", list(preparation("Zinkomust", 3, day3), preparation("Ferromust", 1, day1), preparation("Ferramust", 2, day2)), true,
			[]string{"12.01.2026  Ferromust\n&_  Vitamust\n26.01.2026  Ferramust\n&_  Fluvamust\n09.02.2026  Zinkomust"}},

		// The same word in another row is that row's own.
		{"misread in two readings, in another row as well", "", list(preparation("Magnemust", 1, day1), preparation("Magnemust", 2, day2)), true, []string{misread, twice, misread}},
		{"only in the other row", "", list(preparation("Magnemust", 1, day1), preparation("Magnemust", 2, day2)), false, []string{misread, misread, misread}},
		{"the number of the other row, put there by one reading", "", list(volume("20", 1, day1), volume("20", 2, day2)), false,
			[]string{"12.01.2026  20 ml\n26.01.2026  400 ml", "12.01.2026  400 ml\n26.01.2026  20 ml", "12.01.2026  400 ml\n26.01.2026  20 ml"}},

		// Another row has the word as well, or the line shows nothing of the own row.
		{"the same in two rows, misread where the other page has it", "", list(preparation("Magnemust", 1, day1), preparation("Magnemust", 2, day2)), true,
			[]string{"12.01.2026  Magnemust\n%26.01.2026  Magnemust", "12.01.2026  Magnernust\n%26.01.2026  Magnemust"}},
		{"two lines of one day have it", "", list(preparation("Ferromust", 1, day1), preparation("Zinkomust", 2, day1)), true,
			[]string{"12.01.2026  Ferromust\n12.01.2026  Ferromust, Zinkomust"}},
		{"two rows of one day with one in common", "", list(preparation("Ferromust", 1, day1), preparation("Magnemust", 1, day1), preparation("Magnemust", 2, day1), preparation("Zinkomust", 2, day1)), true,
			[]string{"12.01.2026  Ferromust, Magnemust\n12.01.2026  Magnemust, Zinkomust"}},
		{"beside what belongs to a row without a day", "", list(preparation("Magnemust", 1, day1), volume("500", 2, "")), false,
			[]string{"12.01.2026  Magnemust in 500 ml"}},
		{"a short number beside its day", "prescription", list(fieldFact("pack", "30", "", 1, day1), fieldFact("medicine", "Musterol", "", 2, day2)), true,
			[]string{"12.01.2026  30\n26.01.2026  Musterol"}},
		{"in a line that shows nothing of its row", "prescription", list(fieldFact("strength", "400", "mg", 1, ""), fieldFact("medicine", "Musterol", "", 1, ""), fieldFact("medicine", "Beispielan", "", 2, "")), false,
			[]string{"Musterol\n400 mg\nBeispielan"}},
		{"one line is its own, others could be", "", list(preparation("Ferromust", 1, day1), preparation("Magnemust", 1, day1), preparation("Ferromust", 2, day2), preparation("Magnemust", 2, day2), preparation("Ferromust", 3, day3), preparation("Magnemust", 3, day3)), true,
			[]string{"12.01.2026  Ferromust Magnemust\n26.O1.2O26  Ferromust Magnemust\n09.02.2026  Ferromust"}},
		{"the day of the line below, in the line of another reading", "", list(preparation("Ferromust", 0, day2)), false,
			[]string{"12.O1.2O26  Ferromust\n26.01.2026  Magnemust", "12.01.2026  Fenomust\n&26.01.2026  Magnemust"}},
		{"one reading has it only where nothing tells the row", "", list(preparation("Ferromust", 1, day1), preparation("Magnemust", 2, day2)), true,
			[]string{apart, "12.01.2026  Fenomust\n26.01.2026  Magnemust\n^_  Ferromust"}},

		// A row with one detail has nothing it could stand beside.
		{"a list of medicines, row 1", "prescription", list(fieldFact("medicine", "Musterol", "", 1, ""), fieldFact("medicine", "Beispielan", "", 2, "")), true, []string{"Musterol\nBeispielan"}},
		{"a list of medicines, row 2", "prescription", list(fieldFact("medicine", "Beispielan", "", 2, ""), fieldFact("medicine", "Musterol", "", 1, "")), true, []string{"Musterol\nBeispielan"}},
		{"a list of medicines, one that is not in it", "prescription", list(fieldFact("medicine", "Zinkomust", "", 2, ""), fieldFact("medicine", "Musterol", "", 1, "")), false, []string{"Musterol\nBeispielan"}},
		{"a list of medicines, one twice", "prescription", list(fieldFact("medicine", "Musterol", "", 2, ""), fieldFact("medicine", "Musterol", "", 1, "")), false, []string{"Musterol\nBeispielan"}},
		{"a list of packs, a short number", "prescription", list(fieldFact("pack", "30", "", 2, ""), fieldFact("medicine", "Musterol", "", 1, "")), false, []string{"Musterol\n30"}},
		{"a row of one detail in the line of another row", "prescription", list(fieldFact("medicine", "Beispielan", "", 2, ""), fieldFact("medicine", "Musterol", "", 1, ""), fieldFact("strength", "400", "mg", 1, "")), false,
			[]string{"Musterol  400 mg Beispielan"}},
	} {
		if c.kind == "" {
			c.kind = "infusion"
		}
		c.checkOn(t, valueEntry(c.kind, c.facts...), listPage)
	}
}

// The cell of a day can go on in the next line, which then has no day of its own.
func TestVerify_RowOfSeveralLines(t *testing.T) {
	const long = "12.01.2026  Inf: A) 100 ml NaCl Ferromust, B) 100 ml NaCl"
	const cell = long + "\n+_  Magnemust, 100 ml\n26.01.2026  Inf: A) Zinkomust"
	rows := func(asked Fact) []Fact {
		return list(asked, preparation("Ferromust", 1, day1), preparation("Zinkomust", 2, day2))
	}
	for _, c := range []valueCase{
		{"the line that goes on", "infusion", rows(preparation("Magnemust", 1, day1)), true, []string{cell}},
		{"the line before it", "infusion", rows(preparation("NaCl", 1, day1)), true, []string{cell}},
		{"in the row below", "infusion", rows(preparation("Magnemust", 2, day2)), false, []string{cell}},
		{"with the day below", "infusion", rows(preparation("Magnemust", 1, day2)), false, []string{cell}},
		{"with the date of the document", "infusion", rows(preparation("Magnemust", 1, day3)), false, []string{cell}},
		{"two lines that go on", "infusion", rows(preparation("Oxymust", 1, day1)), true,
			[]string{long + "\n+_  Magnemust, C) 250 ml NaCl, langsam in einer Stunde, D)\n+_  Oxymust\n26.01.2026  Inf: A) Zinkomust"}},
		{"an amount that looks like the year of the day", "infusion", rows(preparation("Magnemust", 1, day1)), true, []string{strings.ReplaceAll(strings.ReplaceAll(cell, "12.01.2026  Inf: A) 100", "Mo. 12.01.2026  50"), "  Inf", "  A) Inf")}},
		{"below a heading that is wider", "infusion", rows(preparation("Magnemust", 1, day1)), true, []string{strings.Repeat("Ordination ", 8) + "\n" + cell}},
		// It can have a day of its own that no reading shows.
		{"as far as the next row", "infusion", rows(preparation("Magnemust", 1, day1)), false, []string{strings.ReplaceAll(cell, "+", "")}},
		{"the word would have fitted above", "infusion", rows(preparation("Magnemust", 1, day1)), false,
			[]string{"12.01.2026  Ferromust\n+_  Magnemust, 100 ml\n26.01.2026  Inf: A) 100 ml NaCl Zinkomust"}},
		{"something stands below the day", "infusion", rows(preparation("Magnemust", 1, day1)), false, []string{strings.ReplaceAll(cell, "_", "26.O1.2O26")}},
		{"in another column", "infusion", rows(preparation("Magnemust", 1, day1)), false, []string{strings.ReplaceAll(cell, "_  ", "_  _ ......... ")}},
		{"it has a day of its own", "infusion", rows(preparation("Magnemust", 1, day1)), false, []string{strings.ReplaceAll(cell, "100 ml\n", "01.02.2026\n")}},
		{"an empty line before the next row", "infusion", rows(preparation("Magnemust", 1, day1)), false,
			[]string{"09.02.2026  Oxymust\n" + strings.NewReplacer("+", "", "\n26", "\n^26").Replace(cell)}},
		{"the line above it is a merged one", "infusion", rows(preparation("Magnemust", 1, day1)), false, []string{"12.01.2026  Oxymust\n&" + strings.Replace(cell, "12.01.2026", "_", 1)}},
		{"on the next page", "infusion", rows(preparation("Magnemust", 1, day1)), false, []string{strings.ReplaceAll(cell, "+", "%")}},
		{"no reading has both the day and the word", "infusion", rows(preparation("Magnemust", 1, day1)), true,
			[]string{strings.ReplaceAll(cell, "12.01.2026", "12.O1.2O26"), strings.ReplaceAll(cell, "Magnemust", "Magnernust")}},
		{"no other row to compare with", "infusion", rows(preparation("Magnemust", 1, day1)), false, []string{long + "\n+_  Magnemust, 100 ml"}},
	} {
		e := valueEntry(c.kind, c.facts...)
		e.DocumentDate = ptr(day3)
		c.checkOn(t, e, listPage)
	}
}

// On a photo the lines are tilted, and a box can reach into the ruled line below its word.
func TestValueReading_Step(t *testing.T) {
	const slope, step = 0.02, 0.03
	var words []OCRWord
	for line, texts := range [][]string{{"Inf:", "Ferromust,", "langsam", "in", "mg"}, {"zu"}} {
		for i, text := range texts {
			x := 0.2 + 0.15*float64(i)
			words = append(words, OCRWord{Text: text, Source: SourceOCR, Page: 1, Line: line + 1,
				Box: Box{X: x, Y: 0.1 + step*float64(line) + slope*(x+0.05), W: 0.1, H: 0.014}})
		}
	}
	for _, i := range []int{1, 2, 4} { // the comma and the g
		words[i].Box.H += 0.004
	}
	r := newValueReading(newDocument(words, false, rulesFor(Entry{})))
	if got := r.step(1); math.Abs(got-step) > 0.0001 {
		t.Errorf("step %.4f, want %.4f", got, step)
	}
}

// On a photo the rows are narrow and tilted: the day of the next row can stand nearer to a
// word than its own one. Only the slope of the lines tells them apart.
func TestVerify_MergedRowsOfATiltedPage(t *testing.T) {
	const above = "05.01.2026  Oxymust in 100 ml Kochsalz\n06.01.2026  Oxymust in 100 ml Kochsalz\n07.01.2026  Oxymust in 100 ml Kochsalz\n"
	const merged = above + "12.01.2026  Ferromust\n&26.01.2026  Magnemust"
	const lost = above + "_  Ferromust\n&26.01.2026  Magnemust"
	page := func(slope, lower, high float64) func(string, ...string) OCRResult {
		return func(source string, readings ...string) OCRResult {
			tilt := slope
			if source != SourceOCR {
				tilt = 0 // a text layer has none
			}
			r := listPage(source, readings...)
			for _, words := range append([][]OCRWord{r.Words}, r.More...) {
				for i := range words {
					b := &words[i].Box
					b.Y = 0.1 + 0.6*(b.Y-0.1) + tilt*(b.X+b.W/2)
					b.H = high
					if words[i].Line > 3 && b.X >= 0.2 {
						b.Y += lower
					}
				}
			}
			return r
		}
	}
	for _, slope := range []float64{0, 0.08, -0.08} {
		for _, c := range []valueCase{
			{"the upper row", "infusion", list(preparation("Ferromust", 1, day1), preparation("Magnemust", 2, day2)), true, []string{merged}},
			{"the lower row", "infusion", list(preparation("Magnemust", 2, day2), preparation("Ferromust", 1, day1)), true, []string{merged}},
			{"the upper row with the day below", "infusion", list(preparation("Ferromust", 1, day2), preparation("Magnemust", 2, day2)), false, []string{merged}},
			{"the lower row with the day above", "infusion", list(preparation("Magnemust", 2, day1), preparation("Ferromust", 1, day1)), false, []string{merged}},
			{"the day of the upper row is lost", "infusion", list(preparation("Ferromust", 1, day2), preparation("Magnemust", 2, day2)), false, []string{lost}},
			{"the day of the upper row is lost, no row", "infusion", list(preparation("Ferromust", 0, day2)), false, []string{lost}},
		} {
			c.name = fmt.Sprint(c.name, ", slope ", slope)
			c.checkOn(t, valueEntry(c.kind, c.facts...), page(slope, 0, 0.014))
			c.name += ", the words reach into the next row"
			c.checkOn(t, valueEntry(c.kind, c.facts...), page(slope, 0, 0.02))
		}
	}
	// Beside a cell of two lines a word can stand half a line lower than its day.
	cell := valueCase{"half a line lower", "infusion", list(preparation("Ferromust", 1, day1), preparation("Magnemust", 2, day2)), true, []string{above + "12.01.2026  Ferromust\n26.01.2026  Magnemust"}}
	cell.checkOn(t, valueEntry(cell.kind, cell.facts...), page(0, 0.007, 0.014))
}

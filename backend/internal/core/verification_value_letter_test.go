package core

import (
	"strconv"
	"strings"
	"testing"
)

// letterPage: readings of a table with a date, a preparation and an amount per line. An
// amount can say how many digits wide it stands in the picture: "149|3.5".
func letterPage(readings ...[]string) OCRResult {
	const digit = 0.01
	r := OCRResult{Engine: "test", Pages: []OCRPage{{Number: 1, Source: SourceOCR, Width: 1000, Height: 1400}}}
	for i, amounts := range readings {
		var words []OCRWord
		for l, amount := range append([]string{"200 mg"}, amounts...) {
			add := func(text string, x, width float64) {
				words = append(words, OCRWord{Text: text, Source: SourceOCR, Confidence: 90, Page: 1, Line: l, Box: Box{X: x, Y: 0.03 * float64(l), W: width, H: 0.014}})
			}
			add("0"+strconv.Itoa(l+1)+".03.2026", 0.05, 9*digit)
			add("Ferromust", 0.25, 9*digit)
			x := 0.5
			text, wide, _ := strings.Cut(amount, "|")
			for _, w := range strings.Fields(text) {
				width := widthOf(normalizeWord(w)) * digit
				if n, err := strconv.ParseFloat(wide, 64); err == nil {
					width = n * digit
				}
				add(w, x, width)
				x += width + digit/2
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

// The OCR takes a lone "g" for a 9, or for "9g". It counts as the unit only where the
// width of the word says so.
func TestVerify_LetterReadAsDigit(t *testing.T) {
	const real, letter, both = "7,59 g", "7,59|4", "7,59g|4" // what stands there is 7,59 g, or 7,5 g
	for _, c := range []struct {
		name, value, unit string
		readings          []string // of the amount in the second line
		want              bool
	}{
		{"the letter as a digit", "7,5", "g", []string{letter, letter}, true},
		{"the letter as both", "7,5", "g", []string{both, letter}, true},
		{"only as both", "7,5", "g", []string{both, both}, true},
		{"read right once", "7,5", "g", []string{letter, "7,5 g", letter}, true},
		{"one reading alone", "7,5", "g", []string{letter, "abc", "abc"}, false},
		{"one reading of the page", "7,5", "g", []string{letter}, false},
		{"a real digit", "7,5", "g", []string{real, real}, false},
		{"a real digit in one reading", "7,5", "g", []string{letter, letter, real}, false},
		{"a real digit, the unit lost everywhere", "7,5", "g", []string{"7,59", "7,59"}, false},
		{"a real digit, lost in one reading", "7,5", "g", []string{"7,5 g", real, real}, false},
		{"the number as printed", "7,59", "g", []string{real, real}, true},
		{"a whole number", "14", "g", []string{"149|3.5", "149g|3.5", "14 g"}, true},
		{"a whole number with a real digit", "14", "g", []string{"14 g", "149 g", "149g|4.5"}, false},
		{"the letter as a digit of the value", "149", "g", []string{"149g|3.5", "149g|3.5"}, false},
		{"the letter as a digit of the value, once", "149", "g", []string{"149 g", "149 g", "149|3.5"}, false},
		{"a number that ends with this digit", "149", "g", []string{"149g|4.5", "149 g"}, true},
		{"a litre", "2", "l", []string{"21|1.9", "21|1.9"}, true},
		{"another unit", "7,5", "mg", []string{letter, letter}, false},
		{"something else behind the digit", "7,5", "g", []string{"7,59x|4", "7,59x|4"}, false},
	} {
		var readings [][]string
		for _, amount := range c.readings {
			readings = append(readings, []string{amount})
		}
		e := valueEntry("infusion", fieldFact("amount", c.value, c.unit, 2, "2026-03-02"), fieldFact("preparation", "Ferromust", "", 2, "2026-03-02"),
			fieldFact("preparation", "Ferromust", "", 1, "2026-03-01"), fieldFact("amount", "200", "mg", 1, "2026-03-01"))
		page := letterPage(readings...)
		if got := field(t, Verify(e, page, checkTime), "facts.f1").Status == FieldConfirmed; got != c.want {
			t.Errorf("%s: confirmed %t, want %t; %v", c.name, got, c.want, FactMissReasons(e, page))
		}
	}
	// It counts only for a value of a row, in a table that prints the unit behind its
	// other numbers.
	page := letterPage([]string{letter}, []string{letter})
	heading := letterPage([]string{letter}, []string{letter}) // "(mg)" stands above "200"
	for _, words := range append([][]OCRWord{heading.Words}, heading.More...) {
		unit := words[3]
		unit.Text, unit.Line, unit.Box.X, unit.Box.Y = "(mg)", -1, words[2].Box.X, -0.03
		copy(words[1:4], words[:3])
		words[0] = unit
	}
	for _, c := range []struct {
		name string
		row  int
		unit string
		page OCRResult
		want string
	}{
		{"behind the other number", 2, "mg", page, FieldConfirmed},
		{"in no row", 0, "mg", page, FieldUnconfirmed},
		{"no unit in the table", 2, "", page, FieldUnconfirmed},
		{"the unit in the heading", 2, "mg", heading, FieldUnconfirmed},
	} {
		e := valueEntry("infusion", fieldFact("amount", "7,5", "g", c.row, ""), fieldFact("preparation", "Ferromust", "", 2, "2026-03-02"),
			fieldFact("preparation", "Ferromust", "", 1, "2026-03-01"), fieldFact("amount", "200", c.unit, 1, ""))
		v := Verify(e, c.page, checkTime)
		if got := field(t, v, "facts.f1").Status; got != c.want {
			t.Errorf("%s: %s, want %s", c.name, got, c.want)
		}
		if got := field(t, v, "facts.f4").Status; c.unit != "" && got != FieldConfirmed {
			t.Errorf("%s: the other number %s", c.name, got)
		}
	}
}

// A digit is as wide as in the other numbers, not in those that can end with the letter.
func TestValueReading_DigitWidth(t *testing.T) {
	page := columnsPage(SourceOCR, "149  200  159  169  400")
	for i := range page.Words {
		if strings.HasSuffix(page.Words[i].Text, "9") {
			page.Words[i].Box.W = 0.035
		}
	}
	title := page.Words[1]
	title.Text, title.Line, title.Box.W, title.Box.H = "2026", 1, 0.2, 0.05
	page.Words = append(page.Words, title, title, title)
	other := title
	other.Page, other.Box.H = 2, 0.014
	page.Words = append(page.Words, other, other, other)
	r := readingsOf(valueEntry("infusion"), newReadings(valueEntry("infusion"), page)).readings[0]
	if got := r.digitWidth(0, "9"); got < 0.0099 || got > 0.0101 {
		t.Errorf("a digit is %f wide, want 0.01", got)
	}
}

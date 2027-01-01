package core

import (
	"math"
	"regexp"
	"slices"
	"strings"
)

// A unit of one letter that looks like a digit. The OCR reads it as the digit ("7,5 g" as
// 7,59) or as both ("7,59g"). What a real digit more is, the width of the word says.

// letterUnit: the digit a unit is taken for, and the width of its letter in digits.
type letterUnit struct {
	digit string
	width float64
}

var letterUnits = map[string]letterUnit{"g": {"9", 1}, "l": {"1", 0.4}}

func letterOf(f Fact) letterUnit { return letterUnits[normalizeUnit(strOrEmpty(f.Unit))] }

// unitAsDigit returns the places where the number of the value ends with a digit more
// that is its unit. Only in a table that prints the unit behind the numbers of the other
// rows. The other readings decide too (letterHolds).
func (c *valueCheck) unitAsDigit(r *valueReading, f Fact) []place {
	letter, value := letterOf(f), normalizeKey(f.Value)
	if letter.digit == "" || !c.inRows(f) || !numberStart(value) {
		return nil
	}
	if !slices.ContainsFunc(c.entry.Facts, func(o Fact) bool {
		return o.Field == f.Field && o.Row > 0 && o.Row != f.Row && o.Unit != nil &&
			slices.ContainsFunc(c.placesOf(r, o), func(p place) bool { return p.runs[0] != p.value })
	}) {
		return nil
	}
	var places []place
	for t, x := range r.tokens {
		if r.words[x.word].Source == SourceOCR && r.readsLetter(f, value, t) {
			places = append(places, place{runs: []match{{t, t}}, value: match{t, t}, letter: true})
		}
	}
	return places
}

// letterCounted: does the value have a digit more that is its unit? 159 g is not what
// stands there if a reading shows "159g" no wider than "15 g".
func (c *valueCheck) letterCounted(f Fact, by *valueReading, p place) bool {
	short, ok := strings.CutSuffix(normalizeKey(f.Value), letterOf(f).digit)
	return ok && hasDigit(short) && slices.ContainsFunc(c.readings, func(r *valueReading) bool {
		t, ok := r.numberAt(by.document, p.value)
		return ok && r.readsLetter(f, short, t)
	})
}

// readsLetter: is the number at token t the value and its unit, read as the last digit?
// So if nothing stands behind it or the unit itself ("149g"), and the width fits: "14 g"
// is wider than 149, by the gap before the unit, and narrower than "149 g".
func (r *valueReading) readsLetter(f Fact, value string, t int) bool {
	letter := letterOf(f)
	rest, ok := strings.CutPrefix(r.tokens[t].key, value+letter.digit)
	if letter.digit == "" || !ok {
		return false
	}
	m := match{t, t}
	if n := t + 1; n < len(r.tokens) && r.sameCell(t, n) {
		m.last, rest = n, rest+r.tokens[n].key
	}
	if rest != "" && !slices.Contains(r.factUnits(f), rest) {
		return false
	}
	want := widthOf(value) + 0.5 + letter.width // half a digit for the gap before the unit
	width := r.spanOf(m).W / r.digitWidth(t, letter.digit)
	return width > want-0.3 && width < want+0.3
}

// widthOf is the width of a number in digits. A sign is about half as wide as one.
func widthOf(number string) float64 {
	n := onlyDigits(number)
	return float64(len(n)) + float64(len(number)-len(n))/2
}

var digitsAndPoints = regexp.MustCompile(`^\d[\d.]*\d$`)

// digitWidth is the width of a digit in the numbers and dates of the page that are as
// high as the word at token t, their median; infinite if there are none. Not of those
// that end with the digit not: it can be a letter too.
func (r *valueReading) digitWidth(t int, not string) float64 {
	height := r.words[r.tokens[t].word].Box.H
	var widths []float64
	for n, x := range r.tokens {
		w := r.words[x.word].Box
		if r.page(n) == r.page(t) && digitsAndPoints.MatchString(x.key) && !strings.HasSuffix(x.key, not) &&
			w.H > 0.7*height && w.H < 1.3*height {
			widths = append(widths, w.W/widthOf(x.key))
		}
	}
	if len(widths) == 0 {
		return math.Inf(1)
	}
	slices.Sort(widths)
	return widths[len(widths)/2]
}

// letterHolds: do two readings show the value at place p, with its unit or with the digit
// for it, and none the digit for what it is? One alone can have lost a digit.
func (c *valueCheck) letterHolds(f Fact, by *valueReading, p place) bool {
	value, n := normalizeKey(f.Value), 0
	for _, r := range c.readings {
		shown := r.shownAt(by.document, p)
		t, ok := r.numberAt(by.document, p.value)
		switch {
		case ok && r.readsLetter(f, value, t) || withoutUnit(shown) == value && shown != value:
			n++
		case strings.HasPrefix(shown, value+letterOf(f).digit):
			return false
		}
	}
	return n >= 2
}

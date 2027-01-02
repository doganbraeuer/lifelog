package core

import (
	"regexp"
	"slices"
	"strings"
	"unicode"
)

// A value with a field and the other readings of the page: what they show at its place,
// and what they can lend to its line.

// twoSigns: a decimal sign read twice ("1,'0" for 1,0).
var twoSigns = regexp.MustCompile(`^(\d+)[.,'] ?[.,'](\d+\D*)$`)

// withOneSign returns the reading with such a sign as one. Only here: the rule of the
// names asks the other readings about it (leaderDots).
func (d *document) withOneSign() *document {
	v := *d
	v.tokens = slices.Clone(d.tokens)
	for i, t := range v.tokens {
		if v.words[t.word].Source == SourceOCR {
			v.tokens[i].key = twoSigns.ReplaceAllString(t.key, "$1.$2")
		}
	}
	return &v
}

// shownAt is what reading d shows at the place p of reading r, without spaces.
func (d *document) shownAt(r *document, p place) string {
	runs := slices.Clone(p.runs)
	if len(runs) == 1 {
		runs[0] = p.value
	}
	var b strings.Builder
	for _, m := range runs {
		box := r.spanOf(m)
		for t, x := range d.tokens {
			w := d.words[x.word].Box
			high := min(w.Y+w.H, box.Y+box.H) - max(w.Y, box.Y)
			if d.page(t) == r.page(m.first) && overlap(w, box) >= 0.5*min(w.W, box.W) && high >= 0.5*min(w.H, box.H) {
				b.WriteString(x.key)
			}
		}
	}
	return b.String()
}

var (
	digitRuns = regexp.MustCompile(`\d+`)
	// moreDigits: what a longer number has behind a whole one, 1 or ,7 behind 4.
	moreDigits = regexp.MustCompile(`^(\d|[.,]\d+)$`)
)

// disagree: do the readings together speak against the digits of the value at place p
// of reading by? So if another number is seen more often (tally.outvoted), or if only
// one of them shows a longer one there or the same digits with another decimal sign:
// the OCR loses a digit or a sign more often than it invents one.
func (c *valueCheck) disagree(f Fact, by *valueReading, p place) bool {
	value := normalizeKey(f.Value)
	if !hasDigit(value) {
		return false
	}
	if c.letterCounted(f, by, p) {
		return true
	}
	seen := tally{}
	for _, r := range c.readings {
		shown := value
		if r != by {
			shown = r.shownAt(by.document, p)
		}
		switch {
		case !hasDigit(shown):
			continue
		case !numberStart(value): // "Raum 3": only its numbers
			if holdsWord(shown, value) || slices.Equal(digitRuns.FindAllString(shown, -1), digitRuns.FindAllString(value, -1)) {
				shown = value
			}
		default:
			if !hasLetter(value) {
				shown = withoutUnit(shown)
			}
			t, ok := r.numberAt(by.document, p.value)
			if leaderDots(shown, value) || ok && r.readsLetter(f, value, t) {
				shown = value
			}
			if longerNumber(shown, value) {
				return true
			}
			if onlyDigits(shown) == onlyDigits(value) && len(shown) < len(value) {
				continue // it lost the sign
			}
		}
		seen[shown]++
	}
	return seen.outvoted(value, by == c.readings[0])
}

// withoutUnit: "7.5g" is 7.5.
func withoutUnit(shown string) string {
	if i := strings.IndexFunc(shown, unicode.IsLetter); i > 0 {
		shown = strings.TrimRightFunc(shown[:i], func(r rune) bool { return !unicode.IsDigit(r) })
	}
	return shown
}

// longerNumber: is shown the number value with a digit, decimals or a sign more?
func longerNumber(shown, value string) bool {
	if shown == value || strings.ContainsAny(value, "-/") {
		return false
	}
	if onlyDigits(shown) == onlyDigits(value) {
		return len(shown) >= len(value) && colonsAsPoints(shown) != colonsAsPoints(value)
	}
	if strings.Contains(value, ".") {
		return false // the digit more can be the border of the table
	}
	rest, ok := strings.CutPrefix(shown, value)
	return ok && moreDigits.MatchString(rest) || oneDigitMore(shown, value)
}

// sameLineIn returns the line of reading o that shows line l of reading r: most of the
// words that stand in both stand at the same places.
func (r *valueReading) sameLineIn(o *valueReading, l int) (line int, ok bool) {
	if line, ok := r.same[o][l]; ok {
		return line, line >= 0
	}
	hits, all := map[int]int{}, 0
	for t := r.lines[l][0]; t <= r.lines[l][1]; t++ {
		for n := range o.tokens {
			if o.page(n) == r.page(t) && samePlace(o.words[o.tokens[n].word].Box, r.words[r.tokens[t].word].Box) {
				hits[o.lineOf[n]]++
				all++
				break
			}
		}
	}
	line = -1
	for in, n := range hits {
		if n >= 2 && 2*n > all {
			line = in
		}
	}
	if r.same == nil {
		r.same = map[*valueReading]map[int]int{}
	}
	if r.same[o] == nil {
		r.same[o] = map[int]int{}
	}
	r.same[o][l] = line
	return line, line >= 0
}

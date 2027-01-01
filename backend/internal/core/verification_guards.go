package core

import (
	"regexp"
	"strings"
)

// Two guards for what the OCR loses of a number in every reading that shows it. Only
// for a whole number on a scan: what stands in a text layer is meant.

var (
	plainInteger = regexp.MustCompile(`^\d+$`)
	// boundsOf: the numbers of a range or of a single bound, in a row of keys.
	boundsOf = regexp.MustCompile(`(\d+(?:[.,]\d+)*)[^\s\d.,<>=-]* ?(?:-|=|bis) ?(\d+(?:[.,]\d+)*)|(?:[<>≤≥]=?|bis) ?(\d+(?:[.,]\d+)*)`)
)

// guarded: is the match m a whole number the OCR read?
func (d *document) guarded(value string, m match) bool {
	return plainInteger.MatchString(value) && d.words[d.tokens[m.first].word].Source == SourceOCR
}

// decimalLost: does a reading show, in the row of the number m of reading by, a
// reference with a decimal sign in every bound ("72 % 3,3 - 11,7")? Then the number
// may have lost its own. One whole bound says that the laboratory leaves the sign
// out ("60,2 - 184").
func (d *document) decimalLost(f Fact, by *document, m match) bool {
	if !by.guarded(normalizeKey(f.Value), m) {
		return false
	}
	for _, r := range d.readings() {
		if t, ok := r.numberAt(by, m); ok && r.decimalReference(t) {
			return true
		}
	}
	return false
}

// digitLost: does another reading show, at the place of the number m of reading by, a
// whole number with one digit more and the others the same ("37" for 3)? The OCR loses
// a digit more often than it invents one. In a number with a decimal sign the digit
// more can be the border of the table.
func (d *document) digitLost(f Fact, by *document, m match) bool {
	value := normalizeKey(f.Value)
	if !by.guarded(value, m) {
		return false
	}
	for _, r := range d.readings() {
		if t, ok := r.numberAt(by, m); ok && oneDigitMore(r.numberResult(t, t, d.factUnits(f)).key, value) {
			return true
		}
	}
	return false
}

// oneDigitMore: is number the whole number value with one digit more, anywhere in it?
func oneDigitMore(number, value string) bool {
	if !plainInteger.MatchString(number) || len(number) != len(value)+1 {
		return false
	}
	same := 0
	for same < len(value) && number[same] == value[same] {
		same++
	}
	return number[same+1:] == value[same:]
}

// numberAt returns the token in d that starts a number and covers the same spot as the
// number m of reading r, also if one of them has more digits or its unit with it.
func (d *document) numberAt(r *document, m match) (int, bool) {
	at := r.words[r.tokens[m.first].word]
	if d == r {
		return m.first, true
	}
	for t := range d.tokens {
		w := d.words[d.tokens[t].word]
		if w.Page != at.Page || !numberStart(d.tokens[t].key) {
			continue
		}
		wide := min(w.Box.X+w.Box.W, at.Box.X+at.Box.W) - max(w.Box.X, at.Box.X)
		high := min(w.Box.Y+w.Box.H, at.Box.Y+at.Box.H) - max(w.Box.Y, at.Box.Y)
		if wide >= 0.5*min(w.Box.W, at.Box.W) && high >= 0.5*max(w.Box.H, at.Box.H) {
			return t, true
		}
	}
	return 0, false
}

// decimalReference: do all bounds in the row of the number at token t have a decimal
// sign? They stand behind it, or before it in a column of references (leadingColumns).
func (d *document) decimalReference(t int) bool {
	var behind, before []string
	for k := t + 1; k < len(d.tokens) && d.tokensOnSameLine(t, k); k++ {
		behind = append(behind, d.tokens[k].key)
	}
	for k := t - 1; k >= 0 && d.tokensOnSameLine(t, k); k-- {
		if d.leadingColumnAt(d.words[d.tokens[k].word]) >= 0 {
			before = append([]string{d.tokens[k].key}, before...)
		}
	}
	found := false
	for _, bounds := range boundsOf.FindAllStringSubmatch(strings.Join(before, " ")+" | "+strings.Join(behind, " "), -1) {
		for _, b := range bounds[1:] {
			if b == "" {
				continue
			}
			if !hasDecimals(b) {
				return false
			}
			found = true
		}
	}
	return found
}

// hasDecimals: three digits behind the sign can be thousands ("4.000"), unless only a
// zero stands before it.
func hasDecimals(number string) bool {
	i := strings.LastIndexAny(number, ".,")
	return i > 0 && (len(number)-i-1 != 3 || strings.Trim(number[:i], "0") == "")
}

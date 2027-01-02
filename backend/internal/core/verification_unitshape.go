package core

import (
	"regexp"
	"slices"
	"strings"
	"unicode"
	"unicode/utf8"
)

// ocrUnit knows the misreadings of a unit sign by sign. In small print strokes
// side by side also melt into another sign or into one: "km/l" is read as "kmA"
// or "kmI". So a word the OCR read also counts as the unit if both have the same
// shape (unitShape), as long as only one known unit has it.

const (
	thinStrokes = `lI1|!iıj/\])}` // look like one stroke
	wideLetters = "VYWNAM"        // what the OCR makes of two or more strokes
	wideOfM     = "NM"            // those of them that an m can be too: behind a slash they are no strokes
	microSigns  = "µ\u03bcuyhHwWvV"

	thin, melted = '|', '#' // in a shape
)

// unitShape returns the shape of a word that may be a unit: its letters, and one
// sign for every run of strokes, however many the OCR read: thin, or melted if a
// wide letter stands for them. The first sign keeps its case: "G/l" is not "g/l",
// and "Mg" is no milligram. micro: it stands for the micro sign. "" if the word
// does not begin with a letter, or with one that is a stroke.
func unitShape(s string, micro bool) string {
	runes := []rune(strings.Trim(s, `.,:;?"'([{ `))
	if len(runes) < 2 || !unicode.IsLetter(runes[0]) || strings.ContainsRune(thinStrokes, runes[0]) ||
		micro && !strings.ContainsRune(microSigns, runes[0]) {
		return ""
	}
	first, rest := runes[0], runes[1:]
	switch {
	case micro:
		first = 'µ'
	case unicode.IsUpper(first) && unicode.ToLower(first) == rest[0]:
		rest = rest[1:] // one letter read twice: "Uu/l"
	}
	shape := []rune{first}
	for i, r := range rest {
		last := len(shape) - 1
		run := shape[last] == thin || shape[last] == melted
		switch {
		case strings.ContainsRune(wideLetters, r) && !(i > 0 && rest[i-1] == '/' && strings.ContainsRune(wideOfM, r)):
			if run {
				shape = shape[:last]
			}
			shape = append(shape, melted)
		case !strings.ContainsRune(thinStrokes, r):
			shape = append(shape, unicode.ToLower(r))
		case i == len(rest)-1 && strings.ContainsRune("])}", r) && !slices.Contains(shape, thin):
			return "" // "(Strecke 5 m)": this one closes the bracket
		case !run:
			shape = append(shape, thin)
		}
	}
	return string(shape)
}

// shapesOf returns the shapes in which a unit can be read (unitShape): with thin
// strokes, and with every run of at least two of them melted. None for a unit
// without strokes ("kg") or with a wide letter of its own ("kWh").
func shapesOf(unit string) []string {
	unit = strings.ReplaceAll(unit, "\u03bc", "µ") // what NFKC makes of the micro sign
	micro := strings.HasPrefix(unit, "µ")
	sh := unitShape(unit, micro)
	if !strings.ContainsRune(sh, thin) || strings.ContainsRune(sh, melted) {
		return nil
	}
	if melt := unitShape(manyStrokes.ReplaceAllString(unit, "M"), micro); melt != sh {
		return []string{sh, melt}
	}
	return []string{sh}
}

// manyStrokes: at least two strokes side by side in a unit.
var manyStrokes = regexp.MustCompile(`[/lIij1]{2,}`)

// addShapes fills r.shapes: the shape of every unit → its spelling; "" if two
// different units have the same shape, then neither counts by it.
func (r *checkRules) addShapes(units []string) {
	for _, u := range units {
		for _, sh := range shapesOf(u) {
			if old, ok := r.shapes[sh]; ok && (old == "" || !slices.Equal(r.unitKeys(old), r.unitKeys(u))) {
				r.shapes[sh] = ""
				continue
			}
			r.shapes[sh] = u
		}
	}
}

// looksLikeUnit: do the words from token i on have the shape of the unit with
// these keys (unitKeys)? Only right of a number in the row: a word of the name
// is no unit.
func (d *document) looksLikeUnit(i int, keys []string) (match, bool) {
	if d.words[d.tokens[i].word].Source != SourceOCR || !d.numberBefore(i) {
		return match{}, false
	}
	last := i
	if d.splitUnit(i) {
		last++
	}
	text := d.printed(i, last)
	for _, micro := range []bool{false, true} {
		u := d.rules.shapes[unitShape(text, micro)]
		// The keys have no case: "g/l" stands alone, "G/l" has other spellings.
		if u != "" && slices.Contains(keys, normalizeKey(u)) && (len(keys) == 1) == (len(d.rules.unitKeys(u)) == 1) {
			return match{i, last}, true
		}
	}
	return match{}, false
}

// splitUnit: is token i a single letter, and does the next word go on with a
// slash? Then it is only the beginning of a unit: "4,2 G /l" are no 4,2 g.
func (d *document) splitUnit(i int) bool {
	n := i + 1
	return utf8.RuneCountInString(d.tokens[i].key) == 1 && hasLetter(d.tokens[i].key) && n < len(d.tokens) && d.sameCell(i, n) &&
		d.words[d.tokens[i].word].Source == SourceOCR && len(d.tokens[n].key) > 1 && strings.HasPrefix(d.tokens[n].key, "/")
}

// numberBefore: does a number stand left of token i in its row?
func (d *document) numberBefore(i int) bool {
	for t := i - 1; t >= 0 && d.tokensOnSameLine(t, i); t-- {
		if numberStart(d.tokens[t].key) {
			return true
		}
	}
	return false
}

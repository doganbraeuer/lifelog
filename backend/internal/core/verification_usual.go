package core

import (
	"regexp"
	"slices"
	"strings"
	"unicode"
	"unicode/utf8"
)

// What the OCR leaves of a unit can be too little to tell which one it was: "un" of
// "U/l", "pg/l" of "µg/l". The name of the value helps: a module can list the units
// that are usual for it (usualValue). A word the OCR read right of a number then
// counts as the one usual unit that has such signs. So
//
//   - nothing is confirmed by the table alone: without a word at the place of the
//     unit there is no unit, and the number is never looked at;
//   - a known unit stays what it is, also if it is not usual for the name. Only one
//     that is also a common misreading of a usual one shows nothing at all: "ng/l"
//     or "g/l" where "µg/l" is usual, or a single letter, what is left of "G/l" or "%";
//   - "g/l" and "G/l", which a scan does not tell apart, are the one that is usual;
//   - if two usual units can have such signs, or the name is not in the table, the
//     word counts as it does without one.
//
// In the text layer of a PDF what stands there is meant. There the table only decides
// that a printed "G/l" is no "g/l" where "G/l" is usual: the keys have no case. An
// entered text has no rows, and no table.

// usualUnit is one unit of usualValue.Units.
type usualUnit struct {
	spellings []string // with the others of its group
	keys      []string // checkRules.unitKeys
	looks     []unitLook
}

// sameCase: the keys have no case. Of "g/l" and "G/l" the one stands alone, the other
// one has further spellings.
func (u *usualUnit) sameCase(keys []string) bool { return (len(keys) == 1) == (len(u.keys) == 1) }

// unitLook is how the OCR reads one spelling of a unit. Measured with Tesseract (deu,
// deu_best) on drawn pages with 14 fonts of 8 to 11 points, 1300 to 3508 pixels high.
type unitLook struct {
	key string
	// read matches what counts as the unit, rest what can be left of it but shows too
	// little: an n for the micro sign, or none, or a single letter in front of the slash.
	read, rest *regexp.Regexp
}

// What the OCR makes of the signs of a unit, as parts of a regexp.
//
// An m is also read as "rn", "nn", "in" or "n". So an n or r counts as strokes only alone and at
// the end: "un" is "U/l", but "U/rnl", "U/nl" and "Uinl" can be "U/ml", a factor of 1000. Of
// 6000 printed "/l" one had such a letter behind a slash that can be read, and that was an M.
const (
	readStroke = `[/lI1|!iıjJtL]`              // of a slash, l, I, i or 1
	readRun    = `[/lI1|!iıjJtLVYWA]`          // of several side by side, which also melt into a letter
	readThin   = `[lI1|!iıjJtL]`               // of one that is no slash
	readMelted = `[VYWA]?[NMnr]`               // of a slash and an l, in front of which no slash can be read
	readMicro  = `[uyhwvpYHWVPM\x{b5}\x{3bc}]` // of a micro sign, also as two letters
)

// lookOf returns how a spelling is read; ok is false for one with digits, which
// ocrUnit knows better. The first sign may have the other case, but an M is no m
// (misreadMicro).
func lookOf(spelling string) (l unitLook, ok bool) {
	if spelling == "" || strings.ContainsAny(spelling, "0123456789^²³⁶⁹¹ ") {
		return l, false
	}
	signs := []rune(strings.ReplaceAll(spelling, "\u03bc", "µ"))
	at := func(i int) rune {
		if i < 0 || i >= len(signs) {
			return 0
		}
		return signs[i]
	}
	var read, rest strings.Builder
	for i := 0; i < len(signs); i++ {
		strokes := 0
		for strings.ContainsRune("/lIij", at(i+strokes)) {
			strokes++
		}
		var sign string
		switch {
		case strokes > 1:
			melted := strings.Repeat(readThin, strokes-2) + readMelted
			if at(i-1) == 'U' {
				melted += `|n` + readThin // "unl" is a common "U/l", and never was a "U/ml"
			}
			sign = `(?:` + readRun + []string{2: `{1,4}`, 3: `{2,5}`, 4: `{3,6}`}[min(strokes, 4)] + `|` + melted + `)`
			i += strokes - 1
		case strokes == 1 && i == 0:
			sign = readStroke
		case at(i) == '/' && at(i+1) == 'µ':
			sign = `/`
		case at(i) == '/', strokes == 1 && at(i+1) == 0 && at(i-2) == '/' && strings.ContainsRune("µnp", at(i-1)):
			sign = readStroke + `{0,2}` // "U/ml" is also read "Uml", "/µl" also "/w"
		case strokes == 1:
			sign = readStroke + `{1,2}`
		case at(i) == 'µ':
			read.WriteString(readMicro + `{1,2}`)
			rest.WriteString(`n?` + readMicro + `{0,2}`)
			continue
		case at(i) == 'U':
			sign = `[UuVv]{1,2}`
		case at(i) == 'g' && i > 0:
			sign = `[g98q]`
		case at(i) == 'f' && i == 0:
			sign = `[fF£$]`
		case at(i) == '.':
			sign = `\.?`
		case i == 0 && at(i) != 'm':
			sign = `(?i:` + regexp.QuoteMeta(string(at(i))) + `)`
		default:
			sign = regexp.QuoteMeta(string(at(i)))
		}
		read.WriteString(sign)
		rest.WriteString(sign)
	}
	if at(1) == '/' {
		rest.WriteString(`|(?i:` + regexp.QuoteMeta(string(at(0))) + `)`)
	}
	whole := func(s string) *regexp.Regexp { return regexp.MustCompile(`^(?:` + s + `)$`) }
	return unitLook{key: normalizeKey(spelling), read: whole(read.String()), rest: whole(rest.String())}, true
}

// addUsual fills r.usual and r.values from the table.
func (r *checkRules) addUsual(values []usualValue, s checkSettings) {
	r.usual = map[string][]*usualUnit{}
	r.values = map[string]int{}
	units := map[string]*usualUnit{}
	for i, v := range values {
		for _, name := range v.Names {
			r.values[name] = i + 1
		}
		for _, unit := range v.Units {
			if units[unit] == nil {
				units[unit] = r.newUsualUnit(unit, s.UnitGroups)
			}
			for _, name := range v.Names {
				r.usual[name] = append(r.usual[name], units[unit])
			}
		}
	}
}

func (r *checkRules) newUsualUnit(unit string, groups [][]string) *usualUnit {
	u := &usualUnit{spellings: []string{unit}, keys: r.unitKeys(unit)}
	if i := slices.IndexFunc(groups, func(g []string) bool { return slices.Contains(g, unit) }); i >= 0 {
		u.spellings = groups[i]
	}
	for _, s := range u.spellings {
		if l, ok := lookOf(s); ok {
			u.looks = append(u.looks, l)
		}
	}
	return u
}

// usualRead is what a word counts as for a name of the table.
type usualRead struct {
	asked bool // whether the table decides was looked up already
	at    match
	unit  *usualUnit // nil: it shows no unit, and it speaks against none
	// letter: a single one that is not usual is no unit, but a mark of the lab or left
	// of another sign, as an "S" of a "%". So is the second half of a unit (secondHalf).
	letter bool
	// is: is it the unit with these keys (unitKeys)? nil: the table does not decide.
	is func(keys []string) bool
}

// openUnit stands for a word that shows too little to tell the unit (knownUnitsAt).
const openUnit = "?"

// name of the unit, as knownUnitsAt returns it.
func (r *usualRead) name() string {
	if r.unit == nil {
		return openUnit
	}
	return r.unit.keys[0]
}

// forName returns the readings of the file as they count for a fact with this name, d
// itself if the module has no table or the name is not in it.
func (d *document) forName(name string) *document {
	usual := d.rules.usualFor(name)
	if len(usual) == 0 || len(d.file) == 0 {
		return d
	}
	views := make([]*document, len(d.file))
	for i, r := range d.file {
		v := *r
		v.usual, v.reads, v.file = usual, make([]usualRead, len(r.tokens)), views
		views[i] = &v
	}
	views[0].more = views[1:]
	return views[0]
}

// usualFor returns the usual units of a name, also of one with additions
// (checkSettings.NameAdditions) before or behind it: "GPT (ALAT) 37 °C". nil: the name is
// not in the table.
func (r *checkRules) usualFor(name string) []*usualUnit {
	var without []string
	for rest := normalizeName(name); rest != ""; {
		if usual := r.usual[rest]; usual != nil {
			return slices.DeleteFunc(slices.Clone(usual), func(u *usualUnit) bool {
				return slices.ContainsFunc(u.spellings, func(s string) bool { return slices.Contains(without, s) })
			})
		}
		shorter, addition := r.withoutAddition(rest)
		if addition == nil {
			return nil
		}
		rest, without = shorter, append(without, addition.Without...)
	}
	return nil
}

// withoutAddition takes one addition off the name, the longest one; nil if it has none.
func (r *checkRules) withoutAddition(name string) (rest string, a *nameAddition) {
	rest = name
	for i := range r.additions {
		for _, w := range r.additions[i].Words {
			for _, w := range []string{w, "(" + w + ")"} {
				s, ok := strings.CutSuffix(name, " "+w)
				if !ok {
					s, ok = strings.CutPrefix(name, w+" ")
				}
				if s = strings.Trim(s, " ,"); ok && len(s) < len(rest) {
					rest, a = s, &r.additions[i]
				}
			}
		}
	}
	return rest, a
}

// usualAt returns what the word at token i counts as by the table, nil if the table
// does not decide.
func (d *document) usualAt(i int) *usualRead {
	if len(d.usual) == 0 {
		return nil
	}
	r := &d.reads[i]
	if !r.asked {
		if d.secondHalf(i) {
			*r = usualRead{letter: true, is: func([]string) bool { return false }}
		} else if d.words[d.tokens[i].word].Source == SourceOCR {
			last := i
			if d.splitUnit(i) {
				last++
			}
			*r = d.readUsual(d.printed(i, last), match{i, last}, d.numberBefore(i), func(keys []string) (match, bool) {
				if slices.Contains(d.rules.misreadings, d.tokens[i].key) {
					return match{}, false
				}
				return d.unitAt(i, keys)
			})
		} else {
			*r = d.printedUsual(i)
		}
		r.asked = true
	}
	if r.is == nil {
		return nil
	}
	return r
}

// secondHalf: does a usual unit of several words start left of token i and cover it, as
// "G /l" the "/l"? Alone it would be what is left of another one, "/µl".
func (d *document) secondHalf(i int) bool {
	for t := i - 1; t >= max(i-2, 0) && d.tokensOnSameLine(t, i); t-- {
		if r := d.usualAt(t); r != nil && r.unit != nil && r.at.last >= i {
			return true
		}
	}
	return false
}

// gluedUnit is a unit written together with its number: "24,3g/l".
var gluedUnit = regexp.MustCompile(`^[^\pL]*\d(\pL.*)$`)

// usualGlued is usualAt for the unit written together with the number at token t.
func (d *document) usualGlued(t int) *usualRead {
	w := d.words[d.tokens[t].word]
	glued := gluedUnit.FindStringSubmatch(w.Text)
	if len(d.usual) == 0 || w.Source != SourceOCR || glued == nil {
		return nil
	}
	r := d.readUsual(glued[1], match{t, t}, true, func(keys []string) (match, bool) {
		return match{t, t}, slices.Contains(keys, normalizeKey(glued[1]))
	})
	if r.is == nil {
		return nil
	}
	return &r
}

// readUsual decides for a text the OCR read at the place at. known is the rule without
// the table: is the text the unit with these keys, and where does it end? right: a
// number stands left of it in the row, so it is no word of the name.
func (d *document) readUsual(text string, at match, right bool, known func(keys []string) (match, bool)) usualRead {
	var seen *usualUnit
	for _, u := range d.usual {
		if m, ok := known(u.keys); ok {
			if seen != nil {
				return usualRead{}
			}
			seen, at = u, m
		}
	}
	if seen != nil {
		return usualRead{at: at, unit: seen, is: func(keys []string) bool {
			_, ok := known(keys)
			return ok && seen.sameCase(keys)
		}}
	}
	var other []string // another known unit
	for _, g := range d.rules.units {
		if m, ok := known(g); ok {
			other, at = g, m
			break
		}
	}
	text = strings.Trim(text, `.,:;?"'()[]{} `)
	if !strings.ContainsFunc(text, func(r rune) bool { return !unicode.IsDigit(r) }) {
		return usualRead{} // a bound of the reference, not what is left of a stroke
	}
	var read *usualUnit
	key, reads, rests := "", 0, 0 // how many usual units it is, and of how many it can be what is left
	for _, u := range d.usual {
		// Another known unit is this one only if their keys are the same.
		look := slices.IndexFunc(u.looks, func(l unitLook) bool {
			return l.read.MatchString(text) && (other == nil || slices.Contains(other, l.key))
		})
		switch {
		case look >= 0:
			read, key, reads = u, u.looks[look].key, reads+1
		case slices.ContainsFunc(u.looks, func(l unitLook) bool { return l.rest.MatchString(text) || l.read.MatchString(text) }):
			rests++
		}
	}
	switch {
	case reads == 1 && rests == 0 && (other != nil || right):
		return usualRead{at: at, unit: read, is: func(keys []string) bool { return slices.Contains(keys, key) && read.sameCase(keys) }}
	case reads == 0 && rests > 0:
		return usualRead{at: at, is: func([]string) bool { return false }}
	}
	if sign, size := utf8.DecodeRuneInString(text); size == len(text) && unicode.IsLetter(sign) {
		return usualRead{at: at, letter: true, is: func([]string) bool { return false }}
	}
	return usualRead{}
}

// printedUsual decides for a word of a text layer: is it a usual unit that differs from
// another known one only in its case?
func (d *document) printedUsual(i int) usualRead {
	key := d.tokens[i].key
	if !d.rules.byCase[key] {
		return usualRead{}
	}
	text := normalizeUnit(strings.Trim(d.printed(i, i), edgePunctuation))
	for _, u := range d.usual {
		if slices.ContainsFunc(u.spellings, func(s string) bool { return normalizeUnit(s) == text }) {
			return usualRead{at: match{i, i}, unit: u, is: func(keys []string) bool {
				_, ok := d.unitAt(i, keys)
				return ok && u.sameCase(keys)
			}}
		}
	}
	return usualRead{}
}

// knownUnitsAt returns the known units that start at token t and end before stop in
// its row, each by its first key.
func (d *document) knownUnitsAt(t, stop int) []string {
	if r := d.usualAt(t); r != nil {
		if !r.letter && r.at.last < stop && d.tokensOnSameLine(t, r.at.last) {
			return []string{r.name()}
		}
		return nil
	}
	var names []string
	for _, g := range d.rules.units {
		if u, ok := d.unitAt(t, g); ok && u.last < stop && d.tokensOnSameLine(t, u.last) {
			names = append(names, g[0])
		}
	}
	return names
}

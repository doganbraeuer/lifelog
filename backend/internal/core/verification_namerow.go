package core

import (
	"strings"
	"unicode"
)

// Strict rule for facts (NameRowRule, plan of 30.11., point F). The old
// rule (findFact) confirms a value with a unit anywhere in the document as
// long as the unit follows within unitWindow words. That loses values when
// a flag and a reference range stand between value and unit, and it can
// confirm a number that belongs to another line. The strict rule asks
// what a lab report actually looks like:
//
//  1. The value is in the line of its name, and it is the first value
//     after the name. Flags ("H", "*") and units are skipped; a reference
//     range always comes after the result, so a model that took a
//     reference bound instead of the result is not confirmed. This holds
//     for word values too: in "Nitrit positiv negativ" (result, reference)
//     only "positiv" counts.
//  2. The unit (or a common other spelling, unitSynonymGroups) is
//     somewhere in that line, before or after the value, or written
//     together with it ("14,2g/dl"). If the line holds two or more
//     different known units ("HbA1c 5,4 % 36 mmol/mol"), the unit must
//     stand right next to the value (flags may be in between); otherwise
//     "5,4 mmol/mol" would be confirmed by the other unit.
//  3. Name words of at most shortNameChars characters must match a whole
//     word: "Mg" must not match the unit "mg/dl", "MCH" not "MCHC".
//     Longer words match as a prefix ("Glukose" finds "Glukose-nüchtern").
//  4. The lab's mark (Fact.Flag, plan item H): a flag the model read must
//     be in the row of the name, or the value stays unconfirmed (no "vom
//     Labor markiert" that nobody printed). And if the model read no flag
//     but a letter mark ("H", "L", "*", "↑") stands right after the value
//     or its unit, the model missed it: unconfirmed too. "+" and "-" are
//     not checked here (on a urine strip they are the values).
//
// A name that is spelled differently in the document ("25-OH-Vitamin D3"
// for "Vitamin D") is not found: the value then stays unconfirmed, which
// is the safe side (orange, not green).

// shortNameChars: name words up to this length must match exactly.
const shortNameChars = 3

// unitSynonymGroups: spellings that mean the same unit on lab reports.
// Compared in normalized form (normalizeKey): case does not count, and
// NFKC turns the micro sign into µ (Greek mu) and "10⁹" into "109".
var unitSynonymGroups = [][]string{
	{"µg/dl", "ug/dl", "mcg/dl"},
	{"µg/l", "ug/l", "mcg/l", "ng/ml"},
	{"ng/l", "pg/ml"},
	{"G/l", "x10^9/l", "10^9/l", "x10⁹/l", "10⁹/l", "/nl", "Gpt/l"},
	{"T/l", "x10^12/l", "10^12/l", "x10¹²/l", "10¹²/l", "/pl", "Tpt/l"},
	{"mU/l", "mIU/l", "µIU/ml", "uIU/ml", "µU/ml", "uU/ml"},
	{"U/l", "IU/l", "IE/l"},
	{"fl", "µm³", "µm^3"},
}

// otherUnits: further units that are common on lab reports. Only used to
// notice that a line holds more than one unit (rule 2).
var otherUnits = []string{
	"%", "g/dl", "mg/dl", "mg/l", "g/l", "mmol/l", "µmol/l", "nmol/l", "pmol/l",
	"mmol/mol", "pg", "ng/dl", "ml/min", "ml/min/1,73m²", "mval/l", "mosm/kg",
}

// unitKeys returns the search keys for a unit: its own and those of its
// other spellings.
func unitKeys(unit string) []string {
	key := normalizeKey(unit)
	if key == "" {
		return nil
	}
	for _, group := range unitSynonymGroups {
		keys := make([]string, 0, len(group))
		hit := false
		for _, s := range group {
			k := normalizeKey(s)
			keys = append(keys, k)
			hit = hit || k == key
		}
		if hit {
			return keys
		}
	}
	return []string{key}
}

// knownUnitGroups: every known unit once, as the list of its keys
// (synonym groups, then the other units that are in no group).
func knownUnitGroups() [][]string {
	groups := make([][]string, 0, len(unitSynonymGroups)+len(otherUnits))
	seen := map[string]bool{}
	for _, g := range unitSynonymGroups {
		keys := unitKeys(g[0])
		for _, k := range keys {
			seen[k] = true
		}
		groups = append(groups, keys)
	}
	for _, u := range otherUnits {
		if k := normalizeKey(u); !seen[k] {
			seen[k] = true
			groups = append(groups, []string{k})
		}
	}
	return groups
}

// findFactNameRow returns the matches of the fact by the strict rule,
// in reading order; nil if it is not confirmed.
func (d *document) findFactNameRow(f Fact) []match {
	value := normalizeKey(f.Value)
	if value == "" {
		return nil
	}
	var units []string
	if f.Unit != nil {
		units = unitKeys(*f.Unit)
	}
	numeric := hasDigit(value)

	var out []match
	for _, end := range d.nameEnds(f.Name) {
		k := d.firstValueAfter(end, units, numeric)
		if k < 0 {
			continue
		}
		// A word value may wrap into the next line ("Blutbild" / "klein");
		// a number must stay in the row.
		if m, ok := d.matchAt(k, value); ok && (!numeric || d.tokensOnSameLine(k, m.last)) {
			if len(units) == 0 {
				if d.flagFits(end, m, m, f.Flag) {
					out = append(out, m)
				}
			} else if d.unitFits(m, units) {
				// The location covers the unit too if it follows the value
				// directly (also its OCR confidence counts then).
				full := m
				if u, ok := d.unitAfter(m, units); ok {
					full.last = u.last
				}
				if d.flagFits(end, m, full, f.Flag) {
					out = append(out, full)
				}
			}
			continue
		}
		// Written together: "14,2g/dl".
		for _, u := range units {
			if m, ok := d.matchAt(k, value+u); ok && d.tokensOnSameLine(k, m.last) {
				if d.flagFits(end, m, m, f.Flag) {
					out = append(out, m)
				}
				break
			}
		}
	}
	return sortedUnique(out)
}

// flagFits checks rule 4. end is the last token of the name, value the
// tokens of the value, full the value with a unit that follows it.
func (d *document) flagFits(end int, value, full match, flag *string) bool {
	if flag != nil {
		key := normalizeWord(*flag)
		if key == "" {
			return true
		}
		for t := end + 1; t < len(d.tokens) && d.tokensOnSameLine(end, t); t++ {
			if t >= value.first && t <= value.last {
				continue
			}
			if d.tokens[t].key == key {
				return true
			}
		}
		return false
	}
	// No flag read: is there a letter mark right after the value or its unit?
	for _, last := range []int{value.last, full.last} {
		t := last + 1
		if t < len(d.tokens) && d.tokensOnSameLine(t, last) && isLetterFlag(d.tokens[t].key) {
			return false
		}
	}
	return true
}

// isLetterFlag: a lab mark that is never a value itself (unlike "+" and
// "-" on a urine strip).
func isLetterFlag(key string) bool {
	switch key {
	case "h", "l", "hh", "ll", "*", "**", "!", "↑", "↓", "↑↑", "↓↓":
		return true
	}
	return false
}

// nameEnds returns, for every place where the name starts, the token
// index of its last word. Each further word of the name is taken as long
// as the next token in the line matches it (nameWordMatches).
func (d *document) nameEnds(name string) []int {
	var words []string
	for _, w := range strings.Fields(name) {
		if k := normalizeWord(w); k != "" {
			words = append(words, k)
		}
	}
	if len(words) == 0 {
		return nil
	}
	var ends []int
	for i, t := range d.tokens {
		if !nameWordMatches(t.key, words[0]) {
			continue
		}
		end := i
		for _, w := range words[1:] {
			j := end + 1
			if j >= len(d.tokens) || !d.tokensOnSameLine(i, j) || !nameWordMatches(d.tokens[j].key, w) {
				break
			}
			end = j
		}
		ends = append(ends, end)
	}
	return ends
}

// nameWordMatches: a short name word must be the whole token, a longer
// one its beginning.
func nameWordMatches(token, word string) bool {
	if len([]rune(word)) <= shortNameChars {
		return token == word
	}
	return strings.HasPrefix(token, word)
}

// firstValueAfter returns the first token after end in the same line that
// is a value: the fact's unit (also "x10^9/l", which has digits) and flags
// are skipped; for a numeric value the first token that looks like a
// number, for a word value simply the next token. -1 if there is none.
func (d *document) firstValueAfter(end int, units []string, numeric bool) int {
	for k := end + 1; k < len(d.tokens) && d.tokensOnSameLine(end, k); k++ {
		if u, ok := d.matchAnyAt(k, units); ok && d.tokensOnSameLine(k, u.last) {
			k = u.last
			continue
		}
		key := d.tokens[k].key
		if isFlag(key) {
			continue
		}
		if !numeric || looksLikeValue(key) {
			return k
		}
	}
	return -1
}

// unitFits: is the unit in the line of m in a place that confirms it?
// Anywhere in the line, unless the line holds several different known
// units: then right next to the value (rule 2).
func (d *document) unitFits(m match, units []string) bool {
	if d.unitsInLine(m) >= 2 {
		return d.unitNextTo(m, units)
	}
	for t := m.first - 1; t >= 0 && d.tokensOnSameLine(t, m.first); t-- {
		if u, ok := d.matchAnyAt(t, units); ok && u.last < m.first {
			return true
		}
	}
	for t := m.last + 1; t < len(d.tokens) && d.tokensOnSameLine(t, m.last); t++ {
		if u, ok := d.matchAnyAt(t, units); ok && d.tokensOnSameLine(t, u.last) {
			return true
		}
	}
	return false
}

// unitAfter: the unit directly after the value, flags in between allowed.
func (d *document) unitAfter(m match, units []string) (match, bool) {
	t := m.last + 1
	for t < len(d.tokens) && d.tokensOnSameLine(t, m.last) && isFlag(d.tokens[t].key) {
		t++
	}
	if t < len(d.tokens) && d.tokensOnSameLine(t, m.last) {
		if u, ok := d.matchAnyAt(t, units); ok && d.tokensOnSameLine(t, u.last) {
			return u, true
		}
	}
	return match{}, false
}

// unitNextTo: the unit directly after the value (flags in between are
// allowed) or directly before it.
func (d *document) unitNextTo(m match, units []string) bool {
	if _, ok := d.unitAfter(m, units); ok {
		return true
	}
	for start := m.first - 1; start >= 0 && d.tokensOnSameLine(start, m.first); start-- {
		if u, ok := d.matchAnyAt(start, units); ok && u.last == m.first-1 {
			return true
		}
	}
	return false
}

// unitsInLine counts the different known units in the line of m, outside
// of m.
func (d *document) unitsInLine(m match) int {
	first := m.first
	for first > 0 && d.tokensOnSameLine(first-1, m.first) {
		first--
	}
	seen := 0
	for _, g := range knownUnitGroups() {
		for t := first; t < len(d.tokens) && d.tokensOnSameLine(t, m.first); t++ {
			if t >= m.first && t <= m.last {
				continue
			}
			if u, ok := d.matchAnyAt(t, g); ok && d.tokensOnSameLine(t, u.last) {
				seen++
				break
			}
		}
	}
	return seen
}

// matchAnyAt: matchAt for the first key that matches at i.
func (d *document) matchAnyAt(i int, keys []string) (match, bool) {
	for _, k := range keys {
		if m, ok := d.matchAt(i, k); ok {
			return m, true
		}
	}
	return match{}, false
}

// isFlag: a lab's mark next to a result ("H", "L", "*", "+", "↑").
func isFlag(key string) bool {
	switch key {
	case "h", "l", "hh", "ll", "*", "**", "+", "++", "-", "--", "!", "↑", "↓", "↑↑", "↓↓", "pathologisch":
		return true
	}
	return false
}

// looksLikeValue: a normalized token that starts a measured value: it has
// a digit, or it is a lone comparison sign ("<" in "< 0,5").
func looksLikeValue(key string) bool {
	switch key {
	case "<", ">", "≤", "≥", "<=", ">=":
		return true
	}
	return hasDigit(key)
}

func hasDigit(s string) bool { return strings.IndexFunc(s, unicode.IsDigit) >= 0 }

// Reasons why the strict rule does not confirm a fact (FactMissReasons).
// Categories only, never names or values.
const (
	MissNameAndValue    = "neither name nor value in the document"
	MissName            = "name not in the document (the value is)"
	MissNextRow         = "value in the next row, not in the row of the name"
	MissOtherFirst      = "another value comes first after the name"
	MissNotInRow        = "value not in the row of the name"
	MissUnitInRow       = "unit not in the row"
	MissUnitNextToValue = "unit not next to the value (several units in the row)"
	MissFlag            = "lab mark does not match"
)

// FactMissReasons counts, per reason, the facts of e that the strict rule
// does not confirm in r. For measuring on the server (cmd/ocrcheck): the
// entries there belong to testers, so the result holds only categories
// and counts, never names, values or file names.
func FactMissReasons(e Entry, r OCRResult) map[string]int {
	d := newDocument(arrangeRows(r.Words), false)
	out := map[string]int{}
	if len(d.tokens) == 0 {
		return out
	}
	for _, f := range e.Facts {
		if normalizeKey(f.Value) == "" || len(d.findFactNameRow(f)) > 0 {
			continue
		}
		out[d.missReason(f)]++
	}
	return out
}

// missReason: the most specific reason over all places of the name.
func (d *document) missReason(f Fact) string {
	value := normalizeKey(f.Value)
	ends := d.nameEnds(f.Name)
	if len(ends) == 0 {
		if len(d.find(value)) > 0 {
			return MissName
		}
		return MissNameAndValue
	}
	var units []string
	if f.Unit != nil {
		units = unitKeys(*f.Unit)
	}
	numeric := hasDigit(value)
	rank := map[string]int{MissNotInRow: 0, MissNextRow: 1, MissOtherFirst: 2, MissUnitInRow: 3, MissUnitNextToValue: 3, MissFlag: 4}
	best := MissNotInRow
	consider := func(r string) {
		if rank[r] > rank[best] {
			best = r
		}
	}
	for _, end := range ends {
		k := d.firstValueAfter(end, units, numeric)
		if k >= 0 {
			if m, ok := d.matchAt(k, value); ok {
				switch {
				case len(units) > 0 && !d.unitFits(m, units) && d.unitsInLine(m) >= 2:
					consider(MissUnitNextToValue)
				case len(units) > 0 && !d.unitFits(m, units):
					consider(MissUnitInRow)
				default:
					consider(MissFlag)
				}
				continue
			}
		}
		if d.valueInRowAfter(end, value) {
			consider(MissOtherFirst)
		} else if d.valueInNextRow(end, value) {
			consider(MissNextRow)
		}
	}
	return best
}

// valueInRowAfter: does the value start somewhere after token end in its row?
func (d *document) valueInRowAfter(end int, value string) bool {
	for t := end + 1; t < len(d.tokens) && d.tokensOnSameLine(end, t); t++ {
		if _, ok := d.matchAt(t, value); ok {
			return true
		}
	}
	return false
}

// valueInNextRow: does the value start in the row after the row of end?
func (d *document) valueInNextRow(end int, value string) bool {
	t := end + 1
	for t < len(d.tokens) && d.tokensOnSameLine(end, t) {
		t++
	}
	for first := t; t < len(d.tokens) && d.tokensOnSameLine(first, t); t++ {
		if _, ok := d.matchAt(t, value); ok {
			return true
		}
	}
	return false
}

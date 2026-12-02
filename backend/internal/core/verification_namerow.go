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
//     after the name. Flags ("H", "*") are no values; a reference range
//     always comes after the result, so a model that took a reference
//     bound instead of the result is not confirmed.
//  2. The unit (or a common other spelling, unitSynonymGroups) is
//     somewhere in that line, before or after the value, or written
//     together with it ("14,2g/dl").
//  3. A value without digits ("negativ") only needs to be in the line of
//     its name, after the name.
//
// A name that is spelled differently in the document ("25-OH-Vitamin D3"
// for "Vitamin D") is not found: the value then stays unconfirmed, which
// is the safe side (orange, not green).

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

	var out []match
	for _, end := range d.nameEnds(f.Name) {
		if !hasDigit(value) {
			// Rule 3: a word value anywhere after the name in its line.
			for k := end + 1; k < len(d.tokens) && d.tokensOnSameLine(end, k); k++ {
				if m, ok := d.matchAt(k, value); ok && d.tokensOnSameLine(k, m.last) {
					out = append(out, m)
					break
				}
			}
			continue
		}
		k := d.firstValueAfter(end, units)
		if k < 0 {
			continue
		}
		if m, ok := d.matchAt(k, value); ok && d.tokensOnSameLine(k, m.last) {
			if len(units) == 0 || d.unitInLine(m, units) {
				out = append(out, m)
			}
			continue
		}
		// Written together: "14,2g/dl".
		for _, u := range units {
			if m, ok := d.matchAt(k, value+u); ok && d.tokensOnSameLine(k, m.last) {
				out = append(out, m)
				break
			}
		}
	}
	return sortedUnique(out)
}

// nameEnds returns, for every place where the name starts, the token
// index of its last word. The first word matches as a prefix ("Glukose"
// also finds "Glukose-nüchtern"), every further word of the name is taken
// as long as the next token in the line starts with it.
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
		if !strings.HasPrefix(t.key, words[0]) {
			continue
		}
		end := i
		for _, w := range words[1:] {
			j := end + 1
			if j >= len(d.tokens) || !d.tokensOnSameLine(i, j) || !strings.HasPrefix(d.tokens[j].key, w) {
				break
			}
			end = j
		}
		ends = append(ends, end)
	}
	return ends
}

// firstValueAfter returns the first token after end in the same line that
// looks like a value, skipping the fact's unit (also "x10^9/l", which has
// digits). -1 if there is none.
func (d *document) firstValueAfter(end int, units []string) int {
	for k := end + 1; k < len(d.tokens) && d.tokensOnSameLine(end, k); k++ {
		if u, ok := d.matchAnyAt(k, units); ok && d.tokensOnSameLine(k, u.last) {
			k = u.last
			continue
		}
		if looksLikeValue(d.tokens[k].key) {
			return k
		}
	}
	return -1
}

// unitInLine: is one of the unit keys in the line of m, before or after
// it (not inside it)?
func (d *document) unitInLine(m match, units []string) bool {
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

// matchAnyAt: matchAt for the first key that matches at i.
func (d *document) matchAnyAt(i int, keys []string) (match, bool) {
	for _, k := range keys {
		if m, ok := d.matchAt(i, k); ok {
			return m, true
		}
	}
	return match{}, false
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

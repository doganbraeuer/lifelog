package core

import (
	"regexp"
	"slices"
	"strings"
	"unicode"
	"unicode/utf8"
)

// MissedUnit: a unit the strict rule did not find in the row of its value, and
// the word that stands there instead. Both are safe to print (printableUnit).
type MissedUnit struct {
	Unit string // of the fact, or "(other unit)"
	Read string // the word directly after the value, "(other word)" or "(no word)"
}

const (
	missedOtherUnit = "(other unit)"
	missedOtherWord = "(other word)"
	missedNoWord    = "(no word)"
)

// MissedUnits counts them for the facts of e whose reason is MissUnitInRow
// (FactMissReasons). For measuring on the server which misreadings ocrUnit
// does not know yet (cmd/ocrcheck -units). The entries there belong to
// testers, so nothing else of the row gets out.
func MissedUnits(e Entry, r OCRResult) map[MissedUnit]int {
	d := newDocument(arrangeRows(r.Words), false, rulesFor(e))
	out := map[MissedUnit]int{}
	if len(d.tokens) == 0 {
		return out
	}
	for _, f := range e.Facts {
		if f.Unit == nil || normalizeKey(f.Value) == "" || len(d.findFactNameRow(f, corrected(e, "facts."+f.ID))) > 0 ||
			d.missReason(f) != MissUnitInRow {
			continue
		}
		unit, ok := d.rules.printableUnit(*f.Unit)
		if !ok {
			unit = missedOtherUnit
		}
		out[MissedUnit{unit, d.wordAfterValue(f)}]++
	}
	return out
}

// wordAfterValue: what stands directly after the value of f in the row of its
// name, lab marks skipped, as far as it may be printed.
func (d *document) wordAfterValue(f Fact) string {
	value, units := normalizeKey(f.Value), d.factUnits(f)
	places, _ := d.namePlaces(f.Name, hasDigit(value), units)
	for _, p := range places {
		m, _, ok := d.resultSpells(p.result, value, units)
		if !ok {
			continue
		}
		t, ok := d.afterFlags(m, units, p.result.stop)
		if !ok {
			return missedNoWord
		}
		if word, ok := d.rules.printableUnit(d.words[d.tokens[t].word].Text); ok {
			return word
		}
		return missedOtherWord
	}
	return missedNoWord
}

var (
	unitPower   = regexp.MustCompile(`^[xX]?10[^\pL\d.,:]{0,2}(3|6|9|12)/[\pL|!1]{1,3}$`)
	digits      = regexp.MustCompile(`\d+`)
	letters     = regexp.MustCompile(`\pL+`)
	unitNumbers = []string{"Tsd", "Mio", "Mrd"}
)

// printableUnit returns s in the form in which it may be printed, false if it
// may not. A unit of the module's list and a power ("10”9/l") are printed as they are. Every
// other word must look like a unit: with "/" or "%", or at most 3 characters
// long. Numbers in it become "#", and a word that can be a name ("Eva",
// "Eva/Max", "EVA") or has more than 5 letters in a row is not printed.
func (r *checkRules) printableUnit(s string) (string, bool) {
	s = strings.TrimSpace(s)
	key := normalizeKey(s)
	if unitPower.MatchString(s) || r.listed && slices.ContainsFunc(r.units, func(g []string) bool { return slices.Contains(g, key) }) {
		return s, true
	}
	s = digits.ReplaceAllString(s, "#")
	n := utf8.RuneCountInString(s)
	slash := strings.Index(s, "/")
	if n > 12 || n > 3 && !strings.ContainsAny(s, "/%") || !hasLetter(s) && !strings.Contains(s, "%") {
		return "", false
	}
	for _, at := range letters.FindAllStringIndex(s, -1) {
		if couldBeName(s[at[0]:at[1]], at[1] == slash) {
			return "", false
		}
	}
	return s, true
}

// couldBeName: a run of letters written like a name. In front of the slash two
// letters are none ("Hg/l").
func couldBeName(run string, beforeSlash bool) bool {
	n := utf8.RuneCountInString(run)
	first, size := utf8.DecodeRuneInString(run)
	switch rest := run[size:]; {
	case n > 5:
		return true
	case n < 2 || !unicode.IsUpper(first) || slices.Contains(unitNumbers, run):
		return false
	case rest == strings.ToLower(rest): // "Eva"
		return n > 2 || !beforeSlash
	default: // "EVA", but not "IU" or "TA"
		return n > 2 && run == strings.ToUpper(run)
	}
}

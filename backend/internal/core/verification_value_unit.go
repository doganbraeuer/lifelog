package core

import (
	"slices"
	"strings"
)

// The unit of a value in the other readings of the page: 20 mg in two readings is no 20 ml
// because the third one shows it.

// unitDisagrees: do the readings together speak against the unit of the value at place p of
// reading by? So if another unit is seen as often (tally.outvoted). A reading that shows
// no known unit there says nothing, and neither does a p where the unit has a µ: the OCR
// makes one of it, but never a µ of a p.
func (c *valueCheck) unitDisagrees(f Fact, by *valueReading, p place) bool {
	value, units := normalizeKey(f.Value), by.factUnits(f)
	if len(units) == 0 || !numberStart(value) {
		return false
	}
	seen := tally{}
	for _, r := range c.readings {
		t, ok := r.numberAt(by.document, p.value)
		if !ok {
			continue
		}
		shown, own := c.unitShown(r, f, t, value)
		switch {
		case own:
			seen[units[0]]++
		case len(shown) == 0 || readAsP(units, shown):
		case readAsP(shown, units):
			return true
		default:
			seen[shown[0]]++
		}
	}
	return seen.outvoted(units[0], false)
}

// readAsP: is the unit with the second keys what the OCR makes of the one with the first?
func readAsP(unit, seen []string) bool {
	return slices.ContainsFunc(unit, func(k string) bool {
		return strings.Contains(k, "\u03bc") && slices.Contains(seen, strings.Replace(k, "\u03bc", "p", 1))
	})
}

// unitShown returns the keys of the unit that reading r shows for the value at token t:
// written together with it, behind it, or in the heading. Another unit than the own one
// counts only as it is spelled, not by its look.
func (c *valueCheck) unitShown(r *valueReading, f Fact, t int, value string) (keys []string, own bool) {
	units, key := r.factUnits(f), ""
	if m, ok := r.matchAt(t, value); ok {
		n, behind := r.afterFlags(m, units, len(r.tokens))
		if _, ok := r.unitAfter(m, units, len(r.tokens)); ok {
			return units, true
		} else if !behind || !r.sameCell(m.last, n) {
			if n, own = c.headingUnit(r, f, m, units); own || n < 0 {
				return nil, own
			}
		}
		key = r.tokens[n].key
	} else if key, ok = strings.CutPrefix(r.tokens[t].key, value); !ok {
		return nil, false
	}
	if slices.Contains(units, key) {
		return units, true
	} else if seen := []string{key}; readAsP(seen, units) {
		return seen, false // whether the unit is known or not
	}
	if r.scan && slices.Contains(r.rules.misreadings, key) {
		return nil, false
	}
	for _, known := range r.rules.units {
		if slices.Contains(known, key) {
			return known, false
		}
	}
	for _, u := range c.units {
		if normalizeKey(u) == key {
			return r.rules.unitKeys(u), false
		}
	}
	return nil, false
}

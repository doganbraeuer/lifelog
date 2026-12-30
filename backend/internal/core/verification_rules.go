package core

import (
	"slices"
	"strings"
)

// checkRules are the settings of a module (checkSettings) as the rules look
// them up.
type checkRules struct {
	units             [][]string // every known unit once, as its keys (unitKeys)
	listed            bool       // units come from the settings, not from the entry
	groups            [][]string // UnitGroups as keys
	alone             map[string]bool
	doubtful          map[string][]string
	oftenNegativeKeys []string
	referenceLabels   map[string]bool
}

// moduleRules: the rules of every module with settings.
var moduleRules = func() map[string]*checkRules {
	all := map[string]*checkRules{}
	for module, s := range moduleChecks {
		all[module] = newCheckRules(s)
	}
	return all
}()

// rulesFor returns the rules for an entry. Without settings for its module the
// known units are those of its own values.
func rulesFor(e Entry) *checkRules {
	module := e.Module
	if module == "" {
		module = DefaultModule
	}
	if r, ok := moduleRules[module]; ok {
		return r
	}
	var own []string
	for _, f := range e.Facts {
		if f.Unit != nil && !slices.Contains(own, *f.Unit) {
			own = append(own, *f.Unit)
		}
	}
	r := newCheckRules(checkSettings{Units: own})
	r.listed = false
	return r
}

func newCheckRules(s checkSettings) *checkRules {
	r := &checkRules{listed: true, alone: map[string]bool{}, doubtful: map[string][]string{}, referenceLabels: map[string]bool{}}
	keysOf := func(units []string) []string {
		keys := make([]string, 0, len(units))
		for _, u := range units {
			keys = append(keys, normalizeKey(u))
		}
		return keys
	}
	for _, g := range s.UnitGroups {
		r.groups = append(r.groups, keysOf(g))
	}
	for _, u := range s.Units {
		r.alone[normalizeUnit(u)] = true
	}
	for ending, units := range s.Doubtful {
		r.doubtful[normalizeKey(ending)] = keysOf(units)
	}
	seen := map[string]bool{}
	for _, g := range s.UnitGroups {
		keys := r.unitKeys(g[0])
		for _, k := range keys {
			seen[k] = true
		}
		r.units = append(r.units, keys)
	}
	for _, k := range keysOf(s.Units) {
		if k != "" && !seen[k] {
			seen[k] = true
			r.units = append(r.units, []string{k})
		}
	}
	for _, name := range s.OftenNegative {
		r.oftenNegativeKeys = append(r.oftenNegativeKeys, strings.Join(nameParts(strings.Fields(name)), ""))
	}
	for _, label := range s.ReferenceLabels {
		r.referenceLabels[label] = true
	}
	return r
}

// unitKeys returns the search keys for a unit: its own and those of its other
// spellings (checkSettings.UnitGroups).
func (r *checkRules) unitKeys(unit string) []string {
	key := normalizeKey(unit)
	if key == "" {
		return nil
	}
	// The keys do not tell "g/l" from "G/l", only the case does.
	if r.alone[normalizeUnit(unit)] {
		return []string{key}
	}
	for _, keys := range r.groups {
		if !slices.Contains(keys, key) {
			continue
		}
		for ending, doubtful := range r.doubtful {
			if strings.HasSuffix(key, ending) {
				keys = slices.DeleteFunc(slices.Clone(keys), func(k string) bool { return slices.Contains(doubtful, k) })
			}
		}
		return keys
	}
	return []string{key}
}

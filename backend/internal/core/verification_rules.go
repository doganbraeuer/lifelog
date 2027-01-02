package core

import (
	"maps"
	"slices"
	"strings"
)

// checkRules are the settings of a module (checkSettings) as the rules look
// them up.
type checkRules struct {
	units             [][]string        // every known unit once, as its keys (unitKeys)
	listed            bool              // units come from the settings, not from the entry
	shapes            map[string]string // addShapes
	groups            [][]string        // UnitGroups as keys
	alone             map[string]bool
	byCase            map[string]bool // keys of a unit that stands alone and of one in a group: "g/l"
	doubtful          map[string][]string
	misreadings       []string // as keys
	oftenNegativeKeys []string
	referenceLabels   map[string]bool
	usual             map[string][]*usualUnit // by name (normalizeName)
	values            map[string]int          // the same names: which value of the table, from 1 on
	additions         []nameAddition
	contexts          []Context // of the module, for the titles of its parts (inPart)
}

// moduleRules: the rules of every module with settings.
var moduleRules = catalog.checkRules()

func (c catalogData) checkRules() map[string]*checkRules {
	all := map[string]*checkRules{}
	for module, a := range c {
		if a.Check != nil {
			all[module] = newCheckRules(*a.Check)
			all[module].addUsual(a.usual, *a.Check)
			all[module].contexts = a.Contexts
		}
	}
	return all
}

// rulesFor returns the rules for an entry. Without settings for its module the
// known units are those of its own values.
func rulesFor(e Entry) *checkRules {
	module := e.Module
	if module == "" {
		module = DefaultModule
	}
	r, ok := moduleRules[module]
	var own []string
	for _, f := range e.Facts {
		if f.Unit != nil && !slices.Contains(own, *f.Unit) {
			own = append(own, *f.Unit)
		}
	}
	if !ok {
		r = newCheckRules(checkSettings{Units: own})
		r.listed = false
		return r
	}
	// A unit that is not in the settings can be read by its shape too.
	if slices.ContainsFunc(own, func(u string) bool { return !r.known(u) }) {
		with := *r
		with.shapes = maps.Clone(r.shapes)
		with.addShapes(own)
		return &with
	}
	return r
}

func newCheckRules(s checkSettings) *checkRules {
	r := &checkRules{listed: true, additions: s.NameAdditions, alone: map[string]bool{}, byCase: map[string]bool{}, doubtful: map[string][]string{}, referenceLabels: map[string]bool{}, shapes: map[string]string{}}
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
		key := normalizeKey(u)
		r.byCase[key] = slices.ContainsFunc(r.groups, func(g []string) bool { return slices.Contains(g, key) })
	}
	for ending, units := range s.Doubtful {
		r.doubtful[normalizeKey(ending)] = keysOf(units)
	}
	r.misreadings = keysOf(s.Misreadings)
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
	r.addShapes(slices.Concat(slices.Concat(s.UnitGroups...), s.Units))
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

// known: is the unit one of the settings?
func (r *checkRules) known(unit string) bool {
	key := normalizeKey(unit)
	return slices.ContainsFunc(r.units, func(keys []string) bool { return slices.Contains(keys, key) })
}

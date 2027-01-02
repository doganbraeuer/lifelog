package core

import (
	"slices"
	"strings"
	"time"
)

// PrintedNames settles the names that the two models spell differently, and says
// how many there were. Where the paper has a misprint or an unusual abbreviation,
// one model writes the name it knows ("Zellvolumen" for a printed
// "Zellvolamen") and the other one what stands there. Then the check does not
// find the value, and the other reading counts as a value that the first one left
// out, although both read the same.
//
// The original decides: a name is changed only if the value was not found with it,
// and is found with the spelling of the second model. So nothing is confirmed that
// the original does not show. first is the entry with its verification, second the
// reading of the other model, r what the OCR read.
func PrintedNames(first, second Entry, r OCRResult, now time.Time) (facts []Fact, changed int) {
	unconfirmed := map[string]bool{}
	for _, f := range first.Verification.Fields {
		unconfirmed[f.Field] = f.Status == FieldUnconfirmed
	}
	named := slices.Clone(first.Facts)
	takenBy := make([]int, len(second.Facts)) // how many want this spelling
	wants := map[int]int{}                    // index in first -> index in second
	for fi, f := range first.Facts {
		if !unconfirmed["facts."+f.ID] || hasName(second.Facts, f.Name) {
			continue
		}
		found := -1
		for i, s := range second.Facts {
			if !otherSpelling(f, s) || hasName(first.Facts, s.Name) {
				continue
			}
			takenBy[i]++
			if found >= 0 {
				found = len(second.Facts) // several: nobody knows which one
				continue
			}
			found = i
		}
		if found >= 0 && found < len(second.Facts) {
			wants[fi] = found
		}
	}
	for fi, i := range wants {
		if takenBy[i] == 1 {
			named[fi].Name = second.Facts[i].Name
		}
	}
	// Without the cross-check: only what the original shows counts here.
	check := first
	check.Facts = named
	check.Verification.CrossCheck = nil
	shown := map[string]bool{}
	if len(wants) > 0 {
		for _, f := range Verify(check, r, now).Fields {
			shown[f.Field] = f.Status == FieldConfirmed
		}
	}
	for fi := range named {
		if named[fi].Name == first.Facts[fi].Name {
			continue
		}
		if shown["facts."+named[fi].ID] {
			changed++
		} else {
			named[fi].Name = first.Facts[fi].Name
		}
	}
	return named, changed
}

// otherSpelling: the same value, unit and mark, and a name that differs in at most
// a third of its letters. A value with a field has no printed name.
func otherSpelling(a, b Fact) bool {
	if a.Value == "" || a.Field != "" || b.Field != "" || a.Context != b.Context || !sameReading(a, b) {
		return false
	}
	if a.Reference != nil && b.Reference != nil && withoutSpaces(*a.Reference) != withoutSpaces(*b.Reference) {
		return false
	}
	x, y := []rune(normalizeKey(a.Name)), []rune(normalizeKey(b.Name))
	return editDistance(x, y)*3 <= max(len(x), len(y))
}

func withoutSpaces(s string) string { return strings.Join(strings.Fields(strictText(s)), "") }

// hasName: one of the facts has this name, also with or without a bracket.
func hasName(facts []Fact, name string) bool {
	return slices.ContainsFunc(facts, func(f Fact) bool { return sameFactName(f.Name, name, true) })
}

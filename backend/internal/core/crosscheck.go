package core

import (
	"slices"
	"strings"
	"unicode"

	"golang.org/x/text/unicode/norm"
)

// SourceModel: a field was not found in the original, but a second reading
// model read exactly the same value (CrossCheck). Only for fields, never
// for the entry.
const SourceModel = "model"

// CrossCheck is the comparison of the first reading model (Gemini) with a
// second, independent one (e.g. Claude) on the same file (plan of 10.12.,
// second AI). Two different models reading the same value, unit and lab
// mark is strong evidence: in the comparison on synthetic photos
// (docs/ocr/2026-12-12-claude.md) no value was the same and wrong in both.
//
// It is made once at upload, for files whose values OCR has to confirm
// (photos and scans), and kept in the verification, so a later check
// (PATCH, ocrcheck -recheck) still knows it.
type CrossCheck struct {
	Model string // the second model, e.g. "claude-sonnet-5-5"
	// Agreed: the fields ("documentDate", "issuer", "facts.<id>") the
	// second model read exactly the same.
	Agreed []string
	// Extra: values the second model read that the first one did not.
	// More than 0 means the first may have missed something.
	Extra int
}

// agreed: did the second model read this field the same?
func (c *CrossCheck) agreed(field string) bool {
	if c == nil {
		return false
	}
	for _, f := range c.Agreed {
		if f == field {
			return true
		}
	}
	return false
}

// CompareReadings compares the checked entry of the first model with the
// checked entry of the second (both from CheckExtraction, so both are
// cleaned the same way). Date and issuer count if both are equal and set
// (the issuer normalized as for the verification); a fact counts if the
// second model has a fact of the same name with the same value, unit and
// lab mark, compared strictly (sameReading). Names are paired as for the
// verification (normalizeKey). Every fact of the second model is used at
// most once, so two values of the same name stay apart. A fact that only the
// second model has and read without a value is none the first one missed.
//
// A fact with a place, a field or a date of its own, is paired by the place
// first (pairByPlace): a card has "Menge" six times. Another own date or another
// row is another reading, so a value both models read the same but put into
// different rows is not confirmed. A value without a date of its own is from the
// day of its document: one model writes this day to every value, the other one
// only to the document (sameDay).
func CompareReadings(first, second Entry, model string) CrossCheck {
	c := CrossCheck{Model: model, Agreed: []string{}}
	if first.DocumentDate != nil && second.DocumentDate != nil && *first.DocumentDate == *second.DocumentDate {
		c.Agreed = append(c.Agreed, "documentDate")
	}
	if first.Issuer != nil && second.Issuer != nil && normalizeKey(*first.Issuer) == normalizeKey(*second.Issuer) {
		c.Agreed = append(c.Agreed, "issuer")
	}
	used := make([]bool, len(second.Facts))
	done := make([]bool, len(first.Facts))
	same := make([]bool, len(first.Facts))
	a, b := readFacts(first), readFacts(second)
	if !severalRows(a) && !severalRows(b) {
		// One model numbers the only row, the other one sees nothing to number.
		withoutRows(a)
		withoutRows(b)
	}
	pairByPlace(a, b, func(fi, i int, equal bool) { used[i], done[fi], same[fi] = true, true, equal },
		func(fi, i int) bool { return !done[fi] && !used[i] })
	// Two passes: first the exact names, then "Hämoglobin" with
	// "Hämoglobin (Hb)". So "Bilirubin (gesamt)" is never paired with
	// "Bilirubin (direkt)" while its own partner exists.
	for _, loose := range []bool{false, true} {
		for fi, f := range a {
			if done[fi] {
				continue
			}
			for i, s := range b {
				if used[i] || !sameFactName(f.Name, s.Name, loose) {
					continue
				}
				// The first fact of the same name decides, also if it
				// differs: otherwise a differing value could be paired with
				// another value of the same name that happens to be equal.
				used[i], done[fi] = true, true
				same[fi] = sameReading(f.Fact, s.Fact) && sameDay(f, s) && f.Row == s.Row
				break
			}
		}
	}
	// In the order of the facts, like the fields of the verification.
	for fi, f := range first.Facts {
		if same[fi] {
			c.Agreed = append(c.Agreed, "facts."+f.ID)
		}
	}
	for i, u := range used {
		if !u && second.Facts[i].Value != "" {
			c.Extra++
		}
	}
	return c
}

// pairByPlace pairs the facts that have a place: a field, or a date of their
// own. free says whether both are still unpaired.
//
//  1. The same field (without one the same name), own date and row. Several in
//     one place, such as the symptoms of a day, are a set: equal ones first,
//     then in their order.
//  2. The same field and own date in another row, if each model has only one on
//     this day. So a row that one model left out does not shift all later ones.
//     With several on one day only the row tells them apart, and it differs.
func pairByPlace(first, second []readFact, pair func(fi, i int, equal bool), free func(fi, i int) bool) {
	placed := func(f readFact) bool { return f.Field != "" || f.Date != nil }
	sameKind := func(a, b readFact) bool {
		return placed(a) && placed(b) && a.Field == b.Field && sameDay(a, b) &&
			(a.Field != "" || sameFactName(a.Name, b.Name, false))
	}
	for _, onlyEqual := range []bool{true, false} {
		for fi, f := range first {
			for i, s := range second {
				if free(fi, i) && sameKind(f, s) && f.Row == s.Row && (sameReading(f.Fact, s.Fact) || !onlyEqual) {
					pair(fi, i, sameReading(f.Fact, s.Fact))
				}
			}
		}
	}
	only := func(f readFact, facts []readFact) bool {
		n := 0
		for _, o := range facts {
			if sameKind(f, o) {
				n++
			}
		}
		return n == 1
	}
	for fi, f := range first {
		for i, s := range second {
			if f.Date != nil && free(fi, i) && sameKind(f, s) && only(f, first) && only(f, second) {
				pair(fi, i, sameReading(f.Fact, s.Fact))
			}
		}
	}
}

// readFact is a fact with the day it is from: its own date, otherwise the one of
// its document, nil if there is none.
type readFact struct {
	Fact
	day *string
}

func readFacts(e Entry) []readFact {
	facts := make([]readFact, len(e.Facts))
	for i, f := range e.Facts {
		facts[i] = readFact{Fact: f, day: f.Date}
		if f.Date == nil {
			facts[i].day = e.DocumentDate
		}
	}
	return facts
}

// sameDay: both are from the same day. Without a date of their own they are also
// if the models read different dates of the document, or one of them none: that is
// a difference of documentDate, not of every value.
func sameDay(a, b readFact) bool {
	return equal(a.Date, b.Date) || a.day != nil && b.day != nil && *a.day == *b.day
}

func severalRows(facts []readFact) bool {
	return slices.ContainsFunc(facts, func(f readFact) bool { return f.Row > 1 })
}

// withoutRows takes the rows away. readFacts made copies, so the entry keeps them.
func withoutRows(facts []readFact) {
	for i := range facts {
		facts[i].Row = 0
	}
}

// sameReading: the same value, unit and lab mark, compared strictly. A
// value both models read the same counts as confirmed without being found
// in the original, so the comparison must not even out what changes a
// value: ".5" is not "5", "1 2" not "12", "<0,5" not "0,5", "-1" not "1",
// "G/l" (cells) not "g/l" (grams), "!" not "no mark".
func sameReading(a, b Fact) bool {
	return sameValue(a.Value, b.Value) &&
		sameUnit(strOrEmpty(a.Unit), strOrEmpty(b.Unit)) &&
		strictText(strOrEmpty(a.Flag)) == strictText(strOrEmpty(b.Flag))
}

// strictText is the form in which the cross-check compares a value, unit or
// mark: Unicode NFKC, whitespace at the edges removed and every run of
// whitespace inside turned into one space, and a decimal comma between two
// digits turned into a point ("14,2" = "14.2"). Nothing else: unlike
// normalizeKey no punctuation is cut off, no words are joined, and case
// stays. Signs, comparison signs (<, >, ≤, ≥), decimal places and marks
// stay as they are.
func strictText(s string) string {
	r := []rune(strings.Join(strings.Fields(norm.NFKC.String(s)), " "))
	for i := 1; i+1 < len(r); i++ {
		if r[i] == ',' && unicode.IsDigit(r[i-1]) && unicode.IsDigit(r[i+1]) {
			r[i] = '.'
		}
	}
	return string(r)
}

// noSpaceAfterSign takes strictText's single space away after a comparison
// sign.
var noSpaceAfterSign = strings.NewReplacer("< ", "<", "> ", ">", "≤ ", "≤", "≥ ", "≥")

// sameValue: strictly equal (strictText), except that a space after a
// comparison sign does not count ("< 0,5" = "<0,5"): it never changes the
// value. A qualitative value, one without any digit ("negativ", "Negativ"),
// is also equal regardless of case.
func sameValue(a, b string) bool {
	x, y := noSpaceAfterSign.Replace(strictText(a)), noSpaceAfterSign.Replace(strictText(b))
	if x == y {
		return true
	}
	return !hasDigit(x) && !hasDigit(y) && strings.EqualFold(x, y)
}

// sameUnit: equal as the series group units (normalizeUnit, series.go):
// the numerator keeps its case, the volume after "/" does not ("mg/dL" =
// "mg/dl", but "G/l" ≠ "g/l"). Like there, spaces do not count and "µ" and
// "u" before g, mol, U and IU are the same.
func sameUnit(a, b string) bool {
	return normalizeUnit(strictText(a)) == normalizeUnit(strictText(b))
}

// sameFactName: equal after normalizing. loose: also if exactly one of
// them has a bracket and the part before it is equal ("Hämoglobin" and
// "Hämoglobin (Hb)").
func sameFactName(a, b string, loose bool) bool {
	if normalizeKey(a) == normalizeKey(b) {
		return true
	}
	if !loose || strings.Contains(a, "(") == strings.Contains(b, "(") {
		return false
	}
	return normalizeKey(beforeBracket(a)) == normalizeKey(beforeBracket(b))
}

func beforeBracket(s string) string {
	if i := strings.Index(s, "("); i >= 0 {
		return s[:i]
	}
	return s
}

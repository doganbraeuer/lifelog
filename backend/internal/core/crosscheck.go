package core

import "strings"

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
// cleaned the same way). Date and issuer count if both are equal and set;
// a fact counts if the second model has a fact of the same name with the
// same value, unit and lab mark (normalized as for the verification:
// "14,2" = "14.2", case and spaces do not count). Every fact of the second
// model is used at most once, so two values of the same name stay apart.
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
	// Two passes: first the exact names, then "Hämoglobin" with
	// "Hämoglobin (Hb)". So "Bilirubin (gesamt)" is never paired with
	// "Bilirubin (direkt)" while its own partner exists.
	for _, loose := range []bool{false, true} {
		for fi, f := range first.Facts {
			if done[fi] {
				continue
			}
			for i, s := range second.Facts {
				if used[i] || !sameFactName(f.Name, s.Name, loose) {
					continue
				}
				// The first fact of the same name decides, also if it
				// differs: otherwise a differing value could be paired with
				// another value of the same name that happens to be equal.
				used[i], done[fi] = true, true
				same[fi] = sameReading(f, s)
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
	for _, u := range used {
		if !u {
			c.Extra++
		}
	}
	return c
}

func sameReading(a, b Fact) bool {
	return normalizeKey(a.Value) == normalizeKey(b.Value) &&
		normalizeKey(strOrEmpty(a.Unit)) == normalizeKey(strOrEmpty(b.Unit)) &&
		normalizeKey(strOrEmpty(a.Flag)) == normalizeKey(strOrEmpty(b.Flag))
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

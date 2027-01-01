package core

import (
	"regexp"
	"slices"
	"strings"
	"unicode"
	"unicode/utf8"
)

// On a scan the unit is what the OCR misreads most often: "µg/l" becomes
// "Hg/l", "U/l" becomes "U/I", "10⁹/l" becomes "10”9/l". The number next to it
// is nearly always right. So a word the OCR read (SourceOCR) counts as the unit
// if it is a common misreading of it (readsUnit). Not in the text layer of a
// PDF or in an entered text: what stands there is meant.

// ocrUnit is one form for a unit and its common misreadings. Measured with
// Tesseract (deu) on invented lab reports of 125 to 300 dpi:
//
//   - the micro sign becomes u, H or y ("Hg/l", "Tsd/yl");
//   - an l becomes I, |, !, 1 or i, or gets a second stroke ("mg/di", "mli/min");
//   - the slash in front of a unit becomes a letter ("Inl"), or gets a j
//     before it ("mUj/l");
//   - the g behind the first letter becomes a 9 ("p9", "m9/dl");
//   - the ^ of a power becomes any sign ("10*9/l"). A decimal sign, a range or
//     a comparison is none: "10,9/l" is the value 10,9.
//
// The first character stays as it was read (except for the micro sign and the
// slash): "1/min" is not "l/min", and "1U/l" is the value 1 with its unit, not
// "IU/l". Two different units never have the same form
// (TestOCRUnit_KeepsUnitsApart). Above all m, n, p and µ stay apart: between
// them lies a factor of 1000.
func ocrUnit(s string) string {
	// Not "!" at the edges as in normalizeWord: here it can be an l.
	s = strings.Trim(foldWord(s), `.,:;?()[]{}"'`)
	s = strings.ReplaceAll(s, ",", ".")
	s = strings.ReplaceAll(s, "\u03bc", "u") // what NFKC makes of the micro sign
	s = ocrGram.ReplaceAllString(s, "${1}g$2")
	s = ocrMicro.ReplaceAllString(s, "u$1")
	s = ocrMicroliter.ReplaceAllString(s, "/ul")
	s = ocrPower.ReplaceAllString(s, "$1$2/")
	s = ocrSlash.ReplaceAllString(s, "/$1")
	s = ocrStroke.ReplaceAllString(s, "$1/")
	_, first := utf8.DecodeRuneInString(s)
	s = s[:first] + ocrL.Replace(s[first:])
	return ocrDoubleL.ReplaceAllString(s, "$1")
}

var (
	ocrGram       = regexp.MustCompile(`^(\pL)9(/|$)`)
	ocrMicro      = regexp.MustCompile(`^[hy](g|mol|u)`)
	ocrMicroliter = regexp.MustCompile(`/[hy][il1|!]$`)
	ocrPower      = regexp.MustCompile(`^(x?10)(?:[^0-9a-z.:+<>=≤≥-]|r)+(3|6|9|12)/`)
	ocrSlash      = regexp.MustCompile(`^[il|!]([npu][il1|!])$`)
	ocrStroke     = regexp.MustCompile(`(g|l|u)j/`)
	ocrL          = strings.NewReplacer("i", "l", "|", "l", "!", "l", "1", "l")
	ocrDoubleL    = regexp.MustCompile(`([dmu]l)l+`)
)

// readUnit: the form (ocrUnit) of a word the OCR read, "" if the word cannot
// be a misread unit. A word without a letter can only be a power ("10”9/1").
// One without a slash needs two characters and a small first letter ("fi" for
// "fl"): "Mi" is a Wednesday, not ml, and a lone "I" is a lab's mark or a list
// sign. "Mg/dI" is no milligram: nobody prints it so, but the OCR makes it of
// "µg/dl". "G/I" keeps its capital, because it is not "g/l" (readsUnit).
func readUnit(w OCRWord) string {
	if w.Source != SourceOCR {
		return ""
	}
	form, text := ocrUnit(w.Text), strings.TrimLeft(w.Text, edgePunctuation)
	first, _ := utf8.DecodeRuneInString(text)
	switch {
	case !hasLetter(text) && !strings.HasPrefix(form, "10"),
		!strings.Contains(form, "/") && (len(form) < 2 || !unicode.IsLower(first)),
		misreadMicro(text):
		return ""
	case form == gramsPerLiter && first == 'G':
		return cellsPerLiter
	}
	return form
}

// misreadMicro: "Mg", "Mmol" on a scan are no "mg", "mmol": the M is what the OCR
// makes of the micro sign.
func misreadMicro(text string) bool {
	return strings.HasPrefix(text, "Mg") || strings.HasPrefix(text, "M9") || strings.HasPrefix(text, "Mmol")
}

const (
	gramsPerLiter = "g/l"
	cellsPerLiter = "G/l" // 10^9 per liter
)

// readsUnit: is token i a common misreading of the unit with these keys
// (unitKeys)? The keys have no case. So of "g/l" and "G/l" the one is meant
// whose key stands alone, the other one has further spellings.
func (d *document) readsUnit(i int, keys []string) bool {
	form := d.tokens[i].unit
	return form != "" && slices.ContainsFunc(keys, func(k string) bool {
		if k == gramsPerLiter && len(keys) > 1 {
			return form == cellsPerLiter
		}
		return form == ocrUnit(k)
	})
}

// readsWords is readsUnit for a unit of several words: "Hg/g Kreatinin". The first one
// can be misread, the others have to follow as they are.
func (d *document) readsWords(i int, keys []string) (match, bool) {
	form := d.tokens[i].unit
	if !strings.Contains(form, "/") {
		return match{}, false
	}
	for _, k := range keys {
		rest, ok := strings.CutPrefix(ocrUnit(k), form)
		for j := i + 1; ok && rest != "" && j < len(d.tokens) && d.tokensOnSameLine(i, j) && len(d.tokens[j].key) > 1; j++ {
			if rest, ok = strings.CutPrefix(rest, ocrL.Replace(d.tokens[j].key)); ok && rest == "" {
				return match{i, j}, true
			}
		}
	}
	return match{}, false
}

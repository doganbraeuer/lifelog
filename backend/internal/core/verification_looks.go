package core

import (
	"strings"
	"unicode"
	"unicode/utf8"
)

// Signs that look the same in print, outside of units (verification_unitshape.go).

// readsName: did the OCR read the name word w as key, with signs that look the
// same: "25-0h" for "25-oh", "typl" for "typ1"? Only for a word with a letter,
// and longer than one sign. "Typ II" and "Typ I" stay apart: no stroke is left
// out. "Typ I" and "Typ 1" do look the same, so namePlaces asks for it only if no
// row has the name as it is.
func readsName(key, w string) bool {
	return key != w && utf8.RuneCountInString(w) >= 2 && hasLetter(w) && hasLetter(key) && nameLooks(key) == nameLooks(w)
}

// nameLooks: every sign as the one it looks like. An o and a 0 side by side are
// one sign the OCR read twice, "_" and "'" are what is left of a line.
func nameLooks(s string) string {
	return strings.ReplaceAll(strings.ReplaceAll(nameSigns.Replace(s), "o0", "o"), "0", "o")
}

var nameSigns = strings.NewReplacer("0o", "o", "1", "l", "i", "l", "|", "l", "!", "l", "]", "l", "_", "", "'", "")

// wordAndNumber: the number of a value that is a word and a number ("positiv
// 1:40", also several words), normalized; "" for every other value.
func wordAndNumber(value string) string {
	fields := strings.Fields(value)
	if len(fields) < 2 {
		return ""
	}
	number := normalizeWord(fields[len(fields)-1])
	first, _ := utf8.DecodeRuneInString(number)
	if !unicode.IsDigit(first) || hasLetter(number) || hasDigit(strings.Join(fields[:len(fields)-1], "")) || !hasLetter(fields[0]) {
		return ""
	}
	return number
}

// wordWithNumber looks for such a value. By the row alone the word is part of the
// name ("Tempo Mittel 12,4"), so this is the one place that asks for the value
// proposed. It must stand right after the whole name, in every row of it, and be
// all that is printed there: no unit and no further part of the number behind it, and no letter mark of the lab that the fact does not have. nil if not.
func (d *document) wordWithNumber(f Fact, corrected bool) []match {
	if f.Unit != nil || wordAndNumber(f.Value) == "" {
		return nil
	}
	words := nameWords(f.Name)
	if len(words) == 0 {
		return nil
	}
	var out []match
	for i := range d.tokens {
		p, ok := d.nameAt(i, words, nil, false)
		if !ok || !p.every {
			continue
		}
		m, ok := d.matchAt(p.end+1, normalizeKey(f.Value))
		if !ok || !d.tokensOnSameLine(p.end, m.last) || !d.endsHere(m) || !corrected && !d.flagFits(p.end, m, m, f.Flag, nil) {
			return nil
		}
		out = append(out, m)
	}
	return out
}

// endsHere: is a word with a number, printed at m, complete with its number?
func (d *document) endsHere(m match) bool {
	if isLetterFlag(d.tokens[m.first].key) || d.isReferenceLabel(m.first, nil) ||
		d.wholeNumber(m.last, nil) != m.last || d.timeQualified(m.last, nil) {
		return false
	}
	t, ok := d.afterFlags(m, nil, len(d.tokens))
	return !ok || !d.knownUnitAt(t) && !d.otherUnitAfter(m, nil, len(d.tokens))
}

// colonsAsPoints: the OCR also reads a decimal sign as ":" or ";".
func colonsAsPoints(number string) string {
	return strings.NewReplacer(":", ".", ";", ".", ",", ".").Replace(number)
}

// leaderZeros: is token k one of several zeros in a row that the OCR read in a
// dotted line? "Zone . .0 0 00 000 30 kg" shows no 0. A zero before its reference
// ("0 0 - 3") is a result.
func (d *document) leaderZeros(k int) bool {
	n := k + 1
	return n < len(d.tokens) && d.tokensOnSameLine(k, n) && d.words[d.tokens[k].word].Source == SourceOCR &&
		onlyZeros(d.tokens[k].key) && onlyZeros(d.tokens[n].key) && !d.rangeStarts(n, nil)
}

// beforeLeaderZeros: does a whole row of zeros stand right after token k, so that
// the OCR read a dotted line there (leaderZeros)? "Zone 2 0000000000 30 kg": the 2
// may be the beginning of the line, so nobody can tell the result.
func (d *document) beforeLeaderZeros(k int) bool {
	n := k + 1
	return n < len(d.tokens) && d.tokensOnSameLine(k, n) && d.words[d.tokens[n].word].Source == SourceOCR &&
		onlyZeros(d.tokens[n].key) && strings.Count(d.tokens[n].key, "0") >= 5
}

func onlyZeros(key string) bool { return key != "" && strings.Trim(key, "0o.") == "" }

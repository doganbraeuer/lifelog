package core

import (
	"regexp"
	"strings"
	"unicode"
	"unicode/utf8"
)

// Words of a value with a field that the document prints with something else in one piece
// ("A)Ferromust", "2xFerromust", "Ferromust+Magnemust--47"), or that the OCR spells with
// a letter that looks the same.

// wordChars: a shorter text counts only as a word of its own, "A" not in "A)Ferromust".
const wordChars = 3

// isText: a value that is no number, also if it has one ("Raum 3").
func isText(key string) bool { return hasLetter(key) && !numberStart(key) }

// wordAt is matchAt for a text that has other signs before its first or behind its last
// word, without a space.
func (d *document) wordAt(t int, key string) (match, bool) {
	if !isText(key) || utf8.RuneCountInString(key) < wordChars {
		return match{}, false
	}
	first := d.tokens[t].key
	for from := range first {
		if from > 0 && !endsBefore(first[:from]) {
			continue
		}
		rest := key
		for j, k := t, first[from:]; ; k = d.tokens[j].key {
			if behind, ok := strings.CutPrefix(k, rest); ok && (behind == "" || endsAt(rest, behind)) {
				return match{t, j}, true
			}
			var ok bool
			if rest, ok = strings.CutPrefix(rest, k); !ok || j+1 == len(d.tokens) {
				break
			}
			j++
		}
	}
	return match{}, false
}

// countBefore: how many of it, as in "2xFerromust".
var countBefore = regexp.MustCompile(`(^|[^\pL\pN-])\d+x$`)

// endsBefore: can a word start behind the signs before? Not behind a letter, a digit or
// a single hyphen: there is no "Mangel" in "Eisenmangel" and "Vitamin-D-Mangel".
func endsBefore(before string) bool {
	r, n := utf8.DecodeLastRuneInString(before)
	if r == '-' {
		return strings.HasSuffix(before[:len(before)-n], "-")
	}
	return !isWordRune(r) || countBefore.MatchString(before)
}

// endsAt: does the word end before the signs behind it, by the same rule? "Hämoglobin 13"
// does not before ",9".
func endsAt(word, behind string) bool {
	r, n := utf8.DecodeRuneInString(behind)
	if numberStart(behind[n:]) && numberStart(word[len(word)-1:]) {
		return false
	}
	if r == '-' {
		return strings.HasPrefix(behind[n:], "-")
	}
	return !isWordRune(r)
}

func isWordRune(r rune) bool { return unicode.IsLetter(r) || unicode.IsDigit(r) }

// holdsWord: does the text shown, several words without spaces, hold the text key?
func holdsWord(shown, key string) bool {
	_, ok := (&document{tokens: []token{{key: shown}}}).wordAt(0, key)
	return ok
}

// noText is the key of a token that no value has.
const noText = "\x00"

// sameLooks returns the reading with every capital I between letters as a small l: in many
// prints they look the same, and the OCR takes one for the other. Only its words can have
// that, those of a text layer match nothing here.
func (r *valueReading) sameLooks() *valueReading {
	if r.looks == nil {
		d := *r.document
		d.tokens = make([]token, len(r.tokens))
		for i, t := range r.tokens {
			d.tokens[i] = token{key: noText, word: t.word}
			if w := d.words[t.word]; w.Source == SourceOCR {
				d.tokens[i].key = normalizeWord(capitalIAsL(w.Text))
			}
		}
		v := *r
		v.document = &d
		r.looks = &v
	}
	return r.looks
}

func capitalIAsL(s string) string {
	r := []rune(s)
	for i := 1; i+1 < len(r); i++ {
		if r[i] == 'I' && unicode.IsLetter(r[i-1]) && unicode.IsLetter(r[i+1]) {
			r[i] = 'l'
		}
	}
	return string(r)
}

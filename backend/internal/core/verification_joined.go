package core

import "strings"

// Narrow rows are sometimes read as one: "MCH MCV 88,4 31,2 pg". Then two names stand
// before two numbers, and the first number belongs to neither of them for sure.

// joinedRows: is the place p of a name, which starts at token i, in such a row? Two
// numbers have to stand side by side behind it, and another name before them: any word
// left of the name, or right of it one that the table of the module knows for another
// value. "Kalium im Serum 4,1 4,4" is one name with the result of the time before.
func (d *document) joinedRows(i int, p namePlace) bool {
	first := p.result.first
	if p.result.kind != resultNumber || d.words[d.tokens[first].word].Source != SourceOCR || !d.secondNumber(p.result.last) {
		return false
	}
	own, before := d.valueNamed(i, p.end), false
	for t := i - 1; t >= 0 && d.tokensOnSameLine(t, i) && !numberStart(d.tokens[t].key); t-- {
		if own != 0 && d.valueNamed(t, i-1) == own {
			return false // the same value under two names
		}
		before = before || len([]rune(d.tokens[t].key)) > 1 && d.isWord(t, nil)
	}
	if before {
		return true
	}
	if p.end+1 < first && d.valueNamed(i, first-1) != 0 {
		return false // one name of several words
	}
	for from := p.end + 1; from < first; from++ {
		for to := from; to < first; to++ {
			if value := d.valueNamed(from, to); value != 0 && value != own {
				return true
			}
		}
	}
	return false
}

// secondNumber: does another number stand right behind the one that ends at token k,
// marks of the lab left out? Not the reference.
func (d *document) secondNumber(k int) bool {
	n := d.skipMarks(k+1, k, nil)
	return n >= 0 && numberStart(d.tokens[n].key) && !isBound(d.tokens[n].key) && !d.rangeStarts(n, nil)
}

// valueNamed returns the value of the table of usual units that the words from token a
// to b name, 0 if none.
func (d *document) valueNamed(a, b int) int {
	words := make([]string, 0, b-a+1)
	for t := a; t <= b; t++ {
		words = append(words, d.tokens[t].key)
	}
	return d.rules.values[strings.Join(words, " ")]
}

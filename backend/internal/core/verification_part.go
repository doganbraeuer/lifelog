package core

import (
	"slices"
	"strings"
)

// One name can stand in two parts of a document that mean different things: the
// leukocytes of the blood and those of the urine strip. Its rows show different results,
// so the name alone does not say which one the value is (namePlaces). What the value
// refers to (Fact.Context) does, if the titles above the rows say it too.

const (
	titleWords  = 3   // more are a sentence
	partUnclear = "?" // below a line that has a word of a context and is no title of it
)

// inPart returns the places of a name whose part of the document says the context. If
// none does, a context without a label can mean the parts whose title says nothing: it is
// what a value refers to if nobody writes anything. Empty if the titles do not help.
func (d *document) inPart(places []namePlace, context string) []namePlace {
	i := slices.IndexFunc(d.rules.contexts, func(c Context) bool { return c.ID == context && c.ID != contextNone })
	if i < 0 {
		return nil
	}
	below := func(title string) []namePlace {
		return slices.DeleteFunc(slices.Clone(places), func(p namePlace) bool { return d.partAt(p.end) != title })
	}
	if own := below(context); len(own) > 0 || d.rules.contexts[i].Label != "" {
		return own
	}
	return below("")
}

// partAt returns the context that the nearest title above the row of token t says, "" if
// it says none or there is no title.
func (d *document) partAt(t int) string {
	for first := d.rowStart(t); first > 0; {
		last := first - 1
		first = d.rowStart(last)
		if context, ok := d.titleIn(first, last); ok {
			return context
		}
	}
	return ""
}

// inOtherPart: does the place that shows the fact stand below a title that does not say
// its context, while the name is ambiguous? One reading that shows the other row too is
// enough: the OCR can lose its value in the one that shows the fact.
func (d *document) inOtherPart(f Fact, at match) bool {
	part := d.partAt(at.first)
	if f.Context == "" || f.Context == contextNone || part == "" || part == f.Context {
		return false
	}
	f.Context = ""
	return slices.ContainsFunc(d.file, func(r *document) bool {
		_, ambiguous := r.namePlaces(f, hasDigit(f.Value), r.factUnits(f))
		return ambiguous
	})
}

func (d *document) rowStart(t int) int {
	for t > 0 && d.tokensOnSameLine(t-1, t) {
		t--
	}
	return t
}

// titleIn: are the tokens of a row a title, and which context does it say? A title is a
// few words in one cell, without a number. Titles of columns can stand beside it ("Harn ·
// Ergebnis · Einheit"), but then only its word tells it from the row of a value. The words
// of a context without a label count only alone: "Blut negativ" is a row of the urine.
func (d *document) titleIn(first, last int) (context string, ok bool) {
	end, title := last, true // end of the first cell
	for t := last; t >= first; t-- {
		title = title && hasLetter(d.tokens[t].key) && !hasDigit(d.tokens[t].key)
		if t > first && !d.sameCell(t-1, t) {
			end = t - 1
		}
	}
	title = title && end-first < titleWords && !strings.HasSuffix(d.printedAt(end), ".")
	clear := true
	for _, c := range d.rules.contexts {
		for t := first; t <= end; t++ {
			byTitle := d.hasWord(t, c.Titles)
			if !byTitle && !d.hasWord(t, c.Words) {
				continue
			}
			clear = clear && (context == "" || context == c.ID) && (byTitle || c.Label != "" || first == last)
			context = c.ID
		}
	}
	switch {
	case context == "":
		return "", title && end == last
	case title && clear:
		return context, true
	}
	return partUnclear, end == last
}

// hasWord: is token t, or a part of it between hyphens, one of the words? The OCR reads
// "Harn" as "Ham".
func (d *document) hasWord(t int, words []string) bool {
	look := func(s string) string { return s }
	if d.words[d.tokens[t].word].Source == SourceOCR {
		look = func(s string) string { return strings.ReplaceAll(nameLooks(s), "rn", "m") }
	}
	return slices.ContainsFunc(strings.Split(d.tokens[t].key, "-"), func(part string) bool {
		return slices.ContainsFunc(words, func(w string) bool { return look(part) == look(w) })
	})
}

package core

import (
	"regexp"
	"slices"
	"strings"
	"sync"
	"unicode"
	"unicode/utf8"

	"golang.org/x/text/unicode/norm"
)

// Strict rule for facts (NameRowRule, plan of 30.11., point F). The old
// rule (findFact) confirms a value with a unit anywhere in the document as
// long as the unit follows within unitWindow words. That loses values when
// a flag and a reference range stand between value and unit, and it can
// confirm a number that belongs to another line. The strict rule asks
// what a lab report actually looks like:
//
//  1. The value is the first result in the row of its name. In the
//     layouts the tests cover (layout_survey_test.go,
//     verification_namerow_cases_test.go) a reference stands after the
//     result or after a label, so a model that took a reference bound
//     instead of the result is not confirmed there; a layout that the
//     points below do not cover can still let one through. The result is
//     read from the row alone, the same way whatever value the fact
//     proposes (resultAfter; one exception: wordWithNumber). After the name:
//     - the fact's unit, letter marks ("H", "*", a lone "!", isLetterFlag)
//       and a colon are skipped;
//     - a lone dash is skipped if a number that is no bound and starts no
//       range, or further words follow it ("LDL-Cholesterin - 104",
//       "HBs-Antigen – Serum negativ"); before a single last word, a
//       bound, a range, a reference label or nothing it is the result
//       ("Eiweiß - negativ" on a urine strip, "Nitrit – Ref. negativ").
//       For a name whose values are often negative
//       (checkSettings.OftenNegative) nobody can tell whether the dash is a
//       minus: "Basenüberschuss - 2" confirms neither 2 nor -2 (signOpen);
//     - "+", "++" and other marks are the result: in "Eiweiß ++ negativ"
//       "++" counts, not the reference "negativ";
//     - a token that starts a number, also signed, with a comparison sign
//       or written together with its unit ("94", "-2mmol/l", "<115",
//       "< 0,5"), is the result. A bound counts only if nothing but the
//       unit, letter marks and a colon stand between the name and it; in
//       "LDL-Cholesterin nicht bestimmbar <115", "Eiweiß ++ <15" or
//       "LDL-Cholesterin ... <115" it is the reference. A number that
//       starts a range ("0,27 - 4,20", "0,27-4,20") is never the result:
//       it ends the scan like a reference label ("Glukose 70 - 100" has
//       none). A number followed by a time word ("Glukose 60 min 155")
//       belongs to the name, unless the time word is the fact's unit, a
//       unit stands between the name and the number ("HDL-Cholesterin
//       mg/dl 58 Min. 40": the result is 58), the time word is "Min."
//       printed with a period, the label of a minimum ("HDL-Cholesterin
//       58 Min. 40 mg/dl"), or the row has a "Max." label ("Kalium 4,1
//       Min. 3,5 Max. 5,1": then "Min." and "Max." are reference labels);
//     - a word is part of the name if a number that is no bound and starts
//       no range follows later in the row, before a bound or a reference
//       label ("nüchtern" in "Glukose nüchtern 110"); otherwise it is the
//       result: "positiv" in "Nitrit positiv negativ" (result, reference),
//       "negativ" in "Glukose negativ <50", "nicht bestimmbar" in
//       "TSH-basal nicht bestimmbar 0,27 - 4,20";
//     - a reference label (checkSettings.ReferenceLabels: "Ref.", "Norm"
//       ...) ends the scan: nothing after it is the result, and a unit
//       after it does not count for the row.
//     A number is the result as printed, after normalizing (normalizeWord:
//     "4,1" is "4.1"): "9 4 - 15" shows 9, so 94 is not confirmed there,
//     nor 9470 in "94 70 - 100". It counts whole, as far as its parts stand
//     in one table cell (wholeNumber): "245 000" shows no 245, "1 1/2" and
//     "1 : 160" no 1, "3 x 2" no 3.
//  2. The unit (or a common other spelling, checkSettings.UnitGroups, and
//     on a scan a common misreading, ocrUnit and looksLikeUnit, or what is left of the
//     one usual unit of the name, usualAt) is
//     somewhere in that line, before or after the value, or written
//     together with it ("14,2g/dl"). If the
//     line holds two or more different known units ("HbA1c 5,4 % 36
//     mmol/mol"), the unit must stand right next to the value (flags may be
//     in between); otherwise "5,4 mmol/mol" would be confirmed by the other
//     unit. A unit right after the value that is not the fact's, known or
//     not, is the unit of the value: "Albumin 12 mg/l 18 mg/24h" shows no
//     12 mg/24h.
//  3. The name words stand in the row, in order, on consecutive words,
//     from the first on; a lone dash between two of them is skipped
//     ("LDL-Cholesterin – direkt"), no other mark ("Eiweiß ++ Urin").
//     Two name words may also be the parts of one hyphenated word ("Gamma
//     GT" in "Gamma-GT"). Name words of at most shortNameChars characters
//     must match a whole word or part: "Mg" must not match the unit
//     "mg/dl", "MCH" not "MCHC", "Vitamin D" not "Vitamin-D3". A longer
//     last word may be the beginning of a word that goes on with a
//     non-letter ("Glukose" in "Glukose-nüchtern"), never with a letter
//     ("Eisen" is not "Eisenbindungskapazität"). A row is
//     - complete: every name word, then the result (rule 1);
//     - names more: every name word, then further words or a hyphen
//       continuation before the result ("Glukose nüchtern 110" for
//       "Glukose");
//     - names less: the first name words, then the result: the model
//       added words that are not printed ("Mittelwert Tag: 133/85" for
//       "Mittelwert Tag Blutdruck"). Only if the missing words have no
//       digit ("Glukose 60 min" is no row of "Glukose 120 min");
//     - no row of the name if further words of a name follow the matched
//       words ("Bilirubin direkt 1" for "Bilirubin gesamt", "Mittelwert
//       Nacht: 116/71" for "Mittelwert Tag Blutdruck").
//     A name whose words go on at the start of the next row has every
//     word, but no result in its row. The complete rows with a result
//     count ("Glukose 94" next to "Glukose nüchtern 110" gives "Glukose"
//     only 94); otherwise the rows with a result and the most matched name
//     words, but no row with fewer words if a row with every word has no
//     result ("LDL-Cholesterin berechnet" / "88 mg/dl" / "LDL-Cholesterin
//     104 mg/dl" confirms nothing for "LDL Cholesterin berechnet"). If
//     these selected rows show different results, in kind or in their key
//     (rowResult.key: normalized, a number without a unit written
//     together with it), the name is ambiguous and nothing is confirmed:
//     "Glukose 94" and "Glukose 110" for "Glukose", "Nitrit positiv" and
//     "Nitrit negativ" for "Nitrit Urin", "HBs-Antigen negativ" and
//     "HBs-Antigen 2 IU/l" for "HBs Antigen". The same result in several
//     rows is no conflict ("4,1mmol/l" and "4,1 mmol/l"). A heading or a
//     comment is no second result for a fact with a number: "Eisen und
//     Vitamine" above "Eisen  52 µg/dl" (namePlaces). Only then is the
//     result compared with the fact's value.
//  4. The lab's mark (Fact.Flag, plan item H): a flag the model read must
//     be in the row of the name, or the value stays unconfirmed (no "vom
//     Labor markiert" that nobody printed). And if the model read no flag
//     but a letter mark ("H", "L", "*", "↑") stands right after the value
//     or its unit, the model missed it: unconfirmed too. A small "l" or "h"
//     that is the fact's unit is no mark ("1,8 l", "24 h"). "+" and "-" are
//     not checked here (on a urine strip they are the values). Skipped for a
//     fact whose value or unit the user corrected: the user cannot correct
//     the mark, so a mark the model read wrong would keep the fact
//     unconfirmed for good. That includes a correction of only the unit,
//     although the value is then still the one the model read.
//
// Name words compare normalized (normalizeWord: case, Unicode forms), and
// a hyphenated word in the document matches them ("LDL-Cholesterin" for
// "LDL Cholesterin"). A name in other words ("25-OH-Vitamin D3" for
// "Vitamin D"), or split where the name is hyphenated ("Gamma GT" for
// "Gamma-GT"), is not found: the value then stays unconfirmed, which is
// the safe side (orange, not green).

// shortNameChars: name words up to this length must match exactly.
const shortNameChars = 3

// findFactNameRow returns the matches of the fact by the strict rule,
// in reading order; nil if it is not confirmed. corrected: the user
// corrected its value or unit (rule 4 is skipped).
func (d *document) findFactNameRow(f Fact, corrected bool) []match {
	value := normalizeKey(f.Value)
	if value == "" {
		return nil
	}
	units := d.factUnits(f)

	if all := d.wordWithNumber(f, corrected); all != nil {
		return all
	}
	places, ambiguous := d.namePlaces(f, hasDigit(value), units)
	if ambiguous {
		return nil
	}
	var out []match
	for _, p := range places {
		r := p.result
		m, together, ok := d.resultSpells(r, value, units)
		switch {
		case !ok, d.markIsUnit(p.end, f.Flag, units):
		case together || len(units) == 0:
			// Written together ("14,2g/dl"), or no unit to look for.
			if corrected || d.flagFits(p.end, m, m, f.Flag, units) {
				out = append(out, m)
			}
		case d.unitFits(m, units, r.stop):
			// The location covers the unit too if it follows the value
			// directly (also its OCR confidence counts then).
			full := m
			if u, ok := d.unitAfter(m, units, r.stop); ok {
				full.last = u.last
			}
			if corrected || d.flagFits(p.end, m, full, f.Flag, units) {
				out = append(out, full)
			}
		}
	}
	return sortedUnique(out)
}

// resultSpells: is r the fact's value? A number or a mark must be the
// result as printed, alone or written together with the fact's unit
// (together: "4,1mmol/l"), so 94 is not the result 9 of "9 4 - 15". A
// word value starts at the result and may wrap into the next line
// ("Blutbild" / "klein"); a value with a digit must stay in the row.
func (d *document) resultSpells(r rowResult, value string, units []string) (m match, together, ok bool) {
	switch r.kind {
	case resultNone, resultSign:
		return match{}, false, false
	case resultWord:
		m, ok := d.matchAt(r.first, value)
		return m, false, ok && (!hasDigit(value) || d.tokensOnSameLine(r.first, m.last))
	}
	if m, ok := d.matchAt(r.first, value); ok && m.last == r.last {
		return m, false, true
	}
	if u := d.usualGlued(r.last); u != nil {
		return match{r.first, r.last}, true, r.key == value && u.is(units)
	}
	for _, u := range units {
		if m, ok := d.matchAt(r.first, value+u); ok && m.last == r.last {
			return m, true, true
		}
	}
	return match{}, false, false
}

// flagFits checks rule 4. end is the last token of the name, value the
// tokens of the value, full the value with a unit that follows it.
func (d *document) flagFits(end int, value, full match, flag *string, units []string) bool {
	if flag != nil {
		key := normalizeWord(*flag)
		if key == "" {
			return true
		}
		for t := end + 1; t < len(d.tokens) && d.tokensOnSameLine(end, t); t++ {
			if t >= value.first && t <= value.last {
				continue
			}
			if d.tokens[t].key == key {
				return true
			}
		}
		return false
	}
	// No flag read: is there a letter mark right after the value or its unit?
	for _, last := range []int{value.last, full.last} {
		t := last + 1
		if t < len(d.tokens) && d.tokensOnSameLine(t, last) && isLetterFlag(d.tokens[t].key) && !d.printedUnit(t, units) {
			return false
		}
	}
	return true
}

// markIsUnit: does the row hold the lab's mark L or H, but not the fact's unit
// "l" or "h" as well? The one sign cannot be both.
func (d *document) markIsUnit(end int, flag *string, units []string) bool {
	if flag == nil || len(units) != 1 || normalizeWord(*flag) != units[0] || !isLetterFlag(units[0]) {
		return false
	}
	seen := 0
	for t := end + 1; t < len(d.tokens) && d.tokensOnSameLine(end, t); t++ {
		if d.printedUnit(t, units) {
			return false
		}
		if d.tokens[t].key == units[0] {
			seen++
		}
	}
	return seen == 1
}

// isLetterFlag: a lab mark that is never a value itself (unlike "+" and
// "-" on a urine strip).
func isLetterFlag(key string) bool {
	switch key {
	case "h", "l", "hh", "ll", "*", "**", "!", "↑", "↓", "↑↑", "↓↓":
		return true
	}
	return false
}

// printedUnit: is token t the fact's unit "l" or "h", not the mark L or H? A
// mark is printed as a capital.
func (d *document) printedUnit(t int, units []string) bool {
	key := d.tokens[t].key
	return (key == "l" || key == "h") && slices.Contains(units, key) && strings.Contains(d.printed(t, t), key)
}

// factUnits: the search keys of the fact's unit (unitKeys), nil without one. On a
// scan without the spellings that are rather a misreading (checkSettings.Misreadings).
func (d *document) factUnits(f Fact) []string {
	if f.Unit == nil {
		return nil
	}
	keys := d.rules.unitKeys(*f.Unit)
	if own := normalizeKey(*f.Unit); d.scan && !slices.Contains(d.rules.misreadings, own) {
		keys = slices.DeleteFunc(slices.Clone(keys), func(k string) bool { return slices.Contains(d.rules.misreadings, k) })
	}
	return keys
}

// namePlace is a place where a fact's name starts (nameAt).
type namePlace struct {
	end      int  // token of the last matched name word
	matched  int  // how many name words matched, from the first on
	every    bool // every name word, also over a line break
	complete bool // every name word, and nothing more before the result
	result   rowResult
}

// Kinds of a row's first result (rowResult).
const (
	resultNone   = iota
	resultNumber // "94", "<115", "< 0,5", "-2mmol/l", "133/85"
	resultWord   // "negativ", "Blutbild klein"
	resultMark   // "+", "++" or "-" of a urine strip
	resultSign   // a number whose sign is open: "2" in "Basenüberschuss - 2" (signOpen)
)

// rowResult is the first result in the row after a name (resultAfter).
type rowResult struct {
	kind        int
	first, last int    // its tokens; for a word the words up to the next number, mark or label
	key         string // as printed, for comparing rows: a number without a unit written together with it
	stop        int    // the first token that no longer counts for the row: a reference label after the result, or the next row
}

// namePlaces returns the places of the name that count for the fact
// (rule 3). Places and their results are read from the rows alone; of the
// fact only its units count. The complete places with a result count;
// otherwise the places with a result and the most matched name words,
// unless a place with every name word has no result: then only those
// places are returned, and none of them has a result. Without any place
// with a result, every place is returned (for missReason). ambiguous: the
// places that count show different results, so nothing is confirmed.
//
// A place whose number has an open sign (signOpen) counts like any other, so
// a second row cannot settle it, but it confirms nothing (resultSpells).
//
// number: the fact proposes a number. Then the name in running text with only
// words behind it, a heading ("Eisen und Vitamine") or a comment ("Ferritin
// erniedrigt"), is no second result next to a table row whose number has a
// cell of its own.
//
// A place in two rows that were read as one (joinedRows) does not count.
//
// Only if no row has the name does one count whose signs look the same.
//
// If the results differ, those count that stand in the part of the document the fact
// refers to (inPart).
func (d *document) namePlaces(f Fact, number bool, units []string) (places []namePlace, ambiguous bool) {
	words := nameWords(f.Name)
	if len(words) == 0 {
		return nil, false
	}
	if places, ambiguous = d.placesOf(words, number, units, false); len(places) == 0 {
		places, ambiguous = d.placesOf(words, number, units, true)
	}
	if ambiguous {
		if own := d.inPart(places, f.Context); len(own) > 0 {
			return own, resultsDiffer(own)
		}
	}
	return places, ambiguous
}

// nameWords: the words of a name, normalized.
func nameWords(name string) []string {
	var words []string
	for _, w := range strings.Fields(name) {
		if k := normalizeWord(w); k != "" {
			words = append(words, k)
		}
	}
	return words
}

// placesOf is namePlaces for the words of the name, with look a name printed with
// signs that look the same (readsName).
func (d *document) placesOf(words []string, number bool, units []string, look bool) (places []namePlace, ambiguous bool) {
	var all, complete, best, blank []namePlace
	checked, own := false, false
	for i := range d.tokens {
		p, ok := d.nameAt(i, words, units, look)
		if !ok {
			continue
		}
		if d.joinedRows(i, p) {
			continue
		}
		if d.behindDash(i) {
			if !checked {
				checked, own = true, d.hasOwnRow(words, units, look)
			}
			if own {
				continue
			}
		}
		if p.result.kind == resultNumber && d.signOpen(i, p, words, units) {
			p.result.kind = resultSign
		}
		all = append(all, p)
		switch {
		case p.result.kind == resultNone:
			if p.every {
				blank = append(blank, p)
			}
		case p.complete:
			complete = append(complete, p)
		case len(best) == 0 || p.matched > best[0].matched:
			best = []namePlace{p}
		case p.matched == best[0].matched:
			best = append(best, p)
		}
	}
	if number {
		// Running text, or a single letter the OCR made of a line or a spot.
		text := func(p namePlace) bool {
			return d.sameCell(p.end, p.result.first) ||
				utf8.RuneCountInString(p.result.key) == 1 && d.words[d.tokens[p.result.first].word].Source == SourceOCR
		}
		if slices.ContainsFunc(complete, func(p namePlace) bool { return p.result.kind != resultWord && !text(p) }) {
			complete = slices.DeleteFunc(complete, func(p namePlace) bool { return p.result.kind == resultWord && text(p) })
		}
	}
	switch {
	case len(complete) > 0:
		places = complete
	case len(best) > 0 && (best[0].matched == len(words) || len(blank) == 0):
		places = best
	case len(blank) > 0:
		return blank, false
	default:
		return all, false
	}
	return places, resultsDiffer(places)
}

// resultsDiffer: do the places show different results, in kind or as printed?
func resultsDiffer(places []namePlace) bool {
	return slices.ContainsFunc(places, func(p namePlace) bool {
		return p.result.kind != places[0].result.kind || p.result.key != places[0].result.key
	})
}

// behindDash: does the word at token i go on with a name that a dash connects, as
// "Cholesterin" in "HDL - Cholesterin"? A dash at the start of a row is a list sign.
func (d *document) behindDash(i int) bool {
	if i == 0 || !d.sameCell(i-1, i) {
		return false
	}
	if before := d.tokens[i-1].key; before != "-" {
		return strings.HasSuffix(before, "-") && d.isWord(i-1, nil)
	}
	return i > 1 && d.sameCell(i-2, i-1) && d.isWord(i-2, nil)
}

// hasOwnRow: does the name have a row of its own in any reading of the file? Then a
// place behind a dash is the row of another name. A comment ("Kalium erhöht") is no
// such row.
func (d *document) hasOwnRow(words, units []string, look bool) bool {
	readings := d.file
	if readings == nil {
		readings = []*document{d}
	}
	for _, r := range readings {
		for i := range r.tokens {
			p, ok := r.nameAt(i, words, units, look)
			if !ok || !p.every || r.behindDash(i) {
				continue
			}
			if p.result.kind == resultNumber || p.result.kind == resultMark ||
				p.end+1 < len(r.tokens) && r.tokensOnSameLine(p.end, p.end+1) && !r.sameCell(p.end, p.end+1) {
				return true
			}
		}
	}
	return false
}

// nameAt: does the name start at token i? The words must stand in order on
// consecutive tokens of the row; a lone dash between two words is skipped
// if the name goes on after it ("ldl-cholesterin", "-", "direkt"). A word
// is the whole token, or what is left of it: a word that is not the last
// may also be the part of a token before a hyphen, and the next word goes
// on in the same token ("gamma", "gt" in "gamma-gt"). The last word may
// also be the beginning of its token (nameStartsWord): the place names
// more. If the row ends after some of the words and the next row starts
// with the others, the place has every word but no result. If a leading
// run of words matched and the row then goes on without a further name
// word, the place names less: the other words are not printed. That needs
// missing words without a digit, and the result right after the matched
// words (resultAfter): further words of a name ("direkt" for "Bilirubin
// gesamt"), also the rest of a hyphenated token ("d3" for "Vitamin D"),
// make it no place. look: a word the OCR read may also be w with signs that look
// the same (readsName).
func (d *document) nameAt(i int, words, units []string, look bool) (namePlace, bool) {
	t, rest := i, d.tokens[i].key
	inside := false // rest is what is left of a hyphenated token
	for n, w := range words {
		last := n == len(words)-1
		if look && !inside && d.words[d.tokens[t].word].Source == SourceOCR && readsName(rest, w) {
			rest = w
		}
		if n > 0 && !inside && rest == "-" && t+1 < len(d.tokens) &&
			d.tokensOnSameLine(t, t+1) && nameWordAt(d.tokens[t+1].key, w, last) {
			t++
			rest = d.tokens[t].key
		}
		switch {
		case rest == w && last:
			p := namePlace{end: t, matched: n + 1, every: true}
			var further bool
			p.result, further = d.resultAfter(t, units)
			p.complete = !further
			return p, true
		case rest == w:
			t++
			if t >= len(d.tokens) || !d.tokensOnSameLine(i, t) {
				// The row ends after the matched words. If the next row
				// starts with the other words, the name is complete, but its
				// row has no result.
				if t < len(d.tokens) {
					if p, ok := d.nameAt(t, words[n+1:], units, look); ok && p.every {
						return namePlace{end: t - 1, matched: len(words), every: true}, true
					}
				}
				// A place without a result (missReason looks at the next row).
				if hasDigit(strings.Join(words[n+1:], " ")) {
					return namePlace{}, false
				}
				return namePlace{end: t - 1, matched: n + 1}, true
			}
			rest, inside = d.tokens[t].key, false
		case !last && strings.HasPrefix(rest, w+"-"):
			rest, inside = rest[len(w)+1:], true
		case last && nameStartsWord(rest, w):
			p := namePlace{end: t, matched: n + 1, every: true}
			p.result, _ = d.resultAfter(t, units)
			return p, true
		case n > 0 && !inside && !hasDigit(strings.Join(words[n:], " ")):
			p := namePlace{end: t - 1, matched: n}
			var further bool
			if p.result, further = d.resultAfter(t-1, units); further {
				return namePlace{}, false
			}
			return p, true
		default:
			return namePlace{}, false
		}
	}
	return namePlace{}, false
}

// nameWordAt: does the name word w match token key at the start of a word
// (nameAt)?
func nameWordAt(key, w string, last bool) bool {
	return key == w || !last && strings.HasPrefix(key, w+"-") || last && nameStartsWord(key, w)
}

// nameStartsWord: a name word longer than shortNameChars at the beginning
// of a token that goes on with a non-letter: "glukose" in
// "glukose-nüchtern", not "eisen" in "eisenbindungskapazität".
func nameStartsWord(token, word string) bool {
	if utf8.RuneCountInString(word) <= shortNameChars || len(token) <= len(word) || !strings.HasPrefix(token, word) {
		return false
	}
	r, _ := utf8.DecodeRuneInString(token[len(word):])
	return !unicode.IsLetter(r)
}

// resultAfter reads the first result in the row after token end (rule 1),
// whatever value the fact proposes: the fact's unit, letter marks and a
// colon are skipped, a lone dash before a number or further words too
// (dashSeparates); a number (numberStart, or a comparison sign before
// one), a mark ("+", "++", "-") or a word that no number follows
// (numberAhead) is the result. A reference label or a range (rangeStarts)
// ends the scan without a result, so does a bound after anything but the
// unit, letter marks and a colon: then it is the reference ("Eiweiß ++
// <15", "LDL-Cholesterin ... <115"). further: words or a number with a
// time word (timeQualified) were part of the name before the result
// ("nüchtern" in "Glukose nüchtern 110", "60 min" in "Glukose 60 min
// 155"), so the row names more than the name. After a unit, the fact's or
// another known one, a number is the result, not a time ("HDL-Cholesterin
// mg/dl 58 Min. 40"). Right behind the name in a column of references that
// stands before the results, the result is the number behind it
// (leadingResult).
func (d *document) resultAfter(end int, units []string) (r rowResult, further bool) {
	clean := true // only the unit, letter marks and colons so far: a bound may follow
	unit := false // a unit stands between the name and k: a number is then the result
	if k := end + 1; k < len(d.tokens) && d.tokensOnSameLine(end, k) {
		if r, ok := d.leadingResult(k, units); ok {
			return r, false
		}
	}
	for k := end + 1; k < len(d.tokens) && d.tokensOnSameLine(end, k); k++ {
		if d.placeholderBefore(k) {
			clean = false
		}
		if d.isReferenceLabel(k, units) {
			return rowResult{}, further
		}
		if u, ok := d.matchAnyAt(k, units); ok && d.tokensOnSameLine(k, u.last) {
			k = u.last
			unit = true
			continue
		}
		if d.knownUnitAt(k) {
			unit = true
		}
		key := d.tokens[k].key
		switch {
		case isLetterFlag(key):
		case key == "-" && d.dashSeparates(k, units):
			clean = false
		case isComparison(key) && k+1 < len(d.tokens) && d.tokensOnSameLine(k, k+1) && numberStart(d.tokens[k+1].key):
			// A bound written apart: "< 0,5".
			if !clean {
				return rowResult{}, further
			}
			return d.numberResult(k, k+1, units), further
		case d.leaderZeros(k):
			clean = false
		case numberStart(key):
			if d.rangeStarts(k, units) || isBound(key) && !clean || d.beforeLeaderZeros(k) {
				return rowResult{}, further
			}
			if !unit && d.timeQualified(k, units) {
				further, clean = true, false
				k++ // the time word
				continue
			}
			return d.numberResult(k, k, units), further
		case isMark(key):
			return rowResult{kind: resultMark, first: k, last: k, key: key, stop: d.stopAfter(k, units)}, further
		case hasLetter(key):
			if d.numberAhead(k, units) {
				further, clean = true, false
				continue
			}
			return d.wordResult(k, units), further
		default:
			// Other punctuation ("/", a comparison sign without a number).
			clean = false
		}
	}
	return rowResult{}, further
}

// umlauts: other spellings of the same letters ("Basenüberschuß",
// "Basenueberschuss").
var umlauts = strings.NewReplacer("ä", "ae", "ö", "oe", "ü", "ue", "ß", "ss")

// nameParts: the parts of words, normalized and split at everything that is
// no letter and no digit: "BE(ecf)" gives "be" and "ecf".
func nameParts(words []string) []string {
	var parts []string
	for _, w := range words {
		parts = append(parts, strings.FieldsFunc(umlauts.Replace(normalizeWord(w)), func(r rune) bool {
			return !unicode.IsLetter(r) && !unicode.IsDigit(r)
		})...)
	}
	return parts
}

// oftenNegative: do the words hold one of the often negative names of the module?
// Spaces and hyphens do not count ("Basen-Überschuss", "T Score"). As in the name
// of a fact, a name of at most shortNameChars characters must match a whole part:
// "be" is in "BE(ecf)", not in "HBe-Antigen" nor in "Hepatitis B e".
func (r *checkRules) oftenNegative(words []string) bool {
	parts := nameParts(words)
	for i := range parts {
		for _, name := range r.oftenNegativeKeys {
			if len(name) <= shortNameChars {
				if parts[i] == name {
					return true
				}
				continue
			}
			rest, ok := name, true
			for j := i; ok && rest != "" && j < len(parts); j++ {
				rest, ok = strings.CutPrefix(rest, parts[j])
			}
			if ok && rest == "" {
				return true
			}
		}
	}
	return false
}

// signOpen: can nobody tell from the row whether the number of place p is
// negative? So if it is printed without a sign, belongs to a name whose values
// are often negative (checkSettings.OftenNegative), and the row holds
//   - a dash that is no sign of a number (openDash) or the word "minus"
//     anywhere between that name and the number ("- 2", "- ca. 2", "minus 2",
//     also "Basenüberschuss- 2"), or
//   - a lone dash between the number and its unit ("2 - mmol/l"). A dash of a
//     range after the number is not meant ("2 -2 - 3 mmol/l").
//
// The name is one in the row before the number: from start on, where the
// fact's name starts, and in the words before it up to another number
// ("T-Score" for "LWS" in "T-Score LWS - 2,5", not "BE" for "Kalium" in "BE
// -2,0 Kalium - 4,1"). If only the fact names it (words), its place counts.
func (d *document) signOpen(start int, p namePlace, words, units []string) bool {
	number := p.result.first
	if r, _ := utf8.DecodeRuneInString(d.tokens[number].key); !unicode.IsDigit(r) {
		return false
	}
	for start > 0 && d.tokensOnSameLine(start-1, number) && !numberStart(d.tokens[start-1].key) {
		start--
	}
	// The last dash decides: if none stands after the name, there is none.
	dash := -1
	row := make([]string, 0, number-start)
	for t := start; t < number; t++ {
		key := d.tokens[t].key
		if openDash(key) || key == "minus" {
			dash = t
		}
		row = append(row, key)
	}
	after := d.dashBeforeUnit(p.result.last, units)
	switch {
	case dash < 0 && !after:
		return false
	case d.rules.oftenNegative(row):
		if after {
			return true
		}
		// The name must end before the dash, or with it ("Basenüberschuss-").
		end := dash - start
		if strings.HasSuffix(row[end], "-") {
			end++
		}
		return d.rules.oftenNegative(row[:end])
	}
	return d.rules.oftenNegative(words) && (after || dash >= p.end)
}

// openDash: a dash alone, with other marks ("-*", "+/-"), or at the edge of a
// word ("-ca", "arteriell-").
func openDash(key string) bool {
	key = strings.TrimFunc(key, func(r rune) bool { return r != '-' && !unicode.IsLetter(r) && !unicode.IsDigit(r) })
	return strings.HasPrefix(key, "-") || strings.HasSuffix(key, "-")
}

// dashBeforeUnit: does a lone dash stand between the number that ends at token
// last and its unit, the fact's or a known one? Letter marks are skipped.
func (d *document) dashBeforeUnit(last int, units []string) bool {
	dash := false
	for t := last + 1; t < len(d.tokens) && d.tokensOnSameLine(last, t); t++ {
		switch key := d.tokens[t].key; {
		case key == "-":
			dash = true
		case isLetterFlag(key):
		default:
			_, unit := d.matchAnyAt(t, units)
			return dash && (unit || d.knownUnitAt(t))
		}
	}
	return false
}

// dashSeparates: does the lone dash at token k only separate the name from
// what follows? Yes before a number that is no bound and starts no range
// ("LDL-Cholesterin - 104"), before further words of the name
// ("Bilirubin - direkt 0,2") and
// before a word that another word follows ("HBs-Antigen – Serum
// negativ"). Before a single last word ("Eiweiß - negativ", result and
// reference), a bound, a range, a mark, a reference label or the end of
// the row it is the result. The fact's unit and letter marks after it are
// skipped.
func (d *document) dashSeparates(k int, units []string) bool {
	j := d.skipMarks(k+1, k, units)
	if j < 0 {
		return false
	}
	key := d.tokens[j].key
	switch {
	case numberStart(key):
		return !isBound(key) && !d.rangeStarts(j, units)
	case d.isWord(j, units):
		return d.numberAhead(j, units) || d.isWordAt(d.skipMarks(j+1, j, units), units)
	}
	return false
}

// skipMarks returns the first token from t on in the row of token row
// that is neither the fact's unit nor a letter mark, -1 if there is none.
func (d *document) skipMarks(t, row int, units []string) int {
	for ; t < len(d.tokens) && d.tokensOnSameLine(row, t); t++ {
		if u, ok := d.matchAnyAt(t, units); ok && d.tokensOnSameLine(t, u.last) {
			t = u.last
			continue
		}
		if !isLetterFlag(d.tokens[t].key) {
			return t
		}
	}
	return -1
}

// numberAhead: does a number that is no bound and starts no range follow
// token k in its row, before a bound, a range or a reference label? Then
// a word at k is part of the name ("nüchtern" in "Glukose nüchtern 110");
// otherwise it is the result ("negativ" in "Glukose negativ <50",
// "positiv" in "Nitrit positiv negativ", "nicht bestimmbar" in "TSH-basal
// nicht bestimmbar 0,27 - 4,20").
func (d *document) numberAhead(k int, units []string) bool {
	for j := k + 1; j < len(d.tokens) && d.tokensOnSameLine(k, j); j++ {
		if d.isReferenceLabel(j, units) {
			return false
		}
		if u, ok := d.matchAnyAt(j, units); ok && d.tokensOnSameLine(j, u.last) {
			j = u.last
			continue
		}
		key := d.tokens[j].key
		if isComparison(key) || isBound(key) {
			return false
		}
		if numberStart(key) {
			return !d.rangeStarts(j, units)
		}
	}
	return false
}

// rangeStarts: does a range start at token k, a number followed by a lone
// dash and a number ("0,27 - 4,20"), or one token ("0,27-4,20")? A range
// is the reference, never a result: it ends the scan like a reference
// label (resultAfter, numberAhead, dashSeparates), so "nicht bestimmbar"
// is the result of "TSH-basal nicht bestimmbar 0,27 - 4,20". Its bounds count
// whole ("150 000 - 400 000").
func (d *document) rangeStarts(k int, units []string) bool {
	if isRangeToken(d.tokens[k].key) {
		return true
	}
	k = d.wholeNumber(k, units)
	return k+2 < len(d.tokens) && d.tokens[k+1].key == "-" && d.tokensOnSameLine(k, k+2) && numberStart(d.tokens[k+2].key)
}

// isRangeToken: two numbers joined by a dash in one token ("0.27-4.20",
// normalized); not a signed number ("-2") and not a date ("2026-12-17").
func isRangeToken(key string) bool {
	key = strings.TrimLeft(key, "<>=≤≥")
	if strings.HasPrefix(key, "-") || strings.HasPrefix(key, "+") {
		key = key[1:]
	}
	i := numberEnd(key)
	if i <= 0 || key[i] != '-' || !numberStart(key[i+1:]) {
		return false
	}
	rest := strings.TrimLeft(key[i+1:], "<>=≤≥+-")
	j := numberEnd(rest)
	return j < 0 || rest[j] != '-'
}

// numberEnd: the index of the first rune in s that is no digit, point or
// comma; -1 if there is none.
func numberEnd(s string) int {
	return strings.IndexFunc(s, func(r rune) bool { return !unicode.IsDigit(r) && r != '.' && r != ',' })
}

// knownUnitAt: does a known unit (checkRules.units) start at token k and
// end in its row? A number after it is the result, not a time ("mg/dl" in
// "HDL-Cholesterin mg/dl 58 Min. 40": 58, then the label "Min.").
func (d *document) knownUnitAt(k int) bool { return len(d.knownUnitsAt(k, len(d.tokens))) > 0 }

// isWord: a token with a letter that does not start a number and is no
// reference label, letter mark or the fact's unit.
func (d *document) isWord(k int, units []string) bool {
	key := d.tokens[k].key
	if !hasLetter(key) || numberStart(key) || isLetterFlag(key) || d.isReferenceLabel(k, units) {
		return false
	}
	_, unit := d.matchAnyAt(k, units)
	return !unit
}

// isWordAt: isWord for k ≥ 0.
func (d *document) isWordAt(k int, units []string) bool { return k >= 0 && d.isWord(k, units) }

// wordResult: the word result at token k with the words after it in its
// row (isWord), so "nicht nachweisbar" and "nicht reaktiv" differ.
func (d *document) wordResult(k int, units []string) rowResult {
	last := k
	for last+1 < len(d.tokens) && d.tokensOnSameLine(k, last+1) && d.isWord(last+1, units) {
		last++
	}
	keys := make([]string, 0, last-k+1)
	for t := k; t <= last; t++ {
		keys = append(keys, d.tokens[t].key)
	}
	return rowResult{kind: resultWord, first: k, last: last, key: strings.Join(keys, " "), stop: d.stopAfter(k, units)}
}

// numberResult: the number result that starts with the tokens first to last
// ("<", "0,5"): the whole number (wholeNumber), also "133 / 85" written apart.
// Its key is the number without a unit written together with it, so
// "4,1mmol/l" and "4,1" are the same.
func (d *document) numberResult(first, last int, units []string) rowResult {
	last = d.wholeNumber(last, units)
	if n := last + 1; n < len(d.tokens) && d.tokensOnSameLine(last, n) {
		switch key := d.tokens[n].key; {
		case key == "/" && n+1 < len(d.tokens) && d.tokensOnSameLine(n, n+1) && numberStart(d.tokens[n+1].key):
			last = n + 1
		case strings.HasPrefix(key, "/") && numberStart(key[1:]):
			last = n
		}
	}
	var b strings.Builder
	for t := first; t < last; t++ {
		b.WriteString(d.tokens[t].key)
	}
	end := d.tokens[last].key
	if i := strings.IndexFunc(end, unicode.IsLetter); i >= 0 {
		end = end[:i]
	}
	key := strings.TrimRightFunc(b.String()+end, func(r rune) bool { return !unicode.IsDigit(r) })
	return rowResult{kind: resultNumber, first: first, last: last, key: key, stop: d.stopAfter(last, units)}
}

// Parts of a number that is printed in several words (numberGoesOn).
var (
	shortNumber = regexp.MustCompile(`^[<>=≤≥+-]*\d{1,3}$`)         // "245" of "245 000", "1" of "1 1/2" and "1 : 160"
	digitGroup  = regexp.MustCompile(`^\d{3}(/?\pL.*|[.,;:)*!]*)$`) // as printed: "000", "000,", "000/µl", not "(136"
	fraction    = regexp.MustCompile(`^\d/\d$`)                     // "1/2"
	factor      = regexp.MustCompile(`^(\d+(\.\d+)?|\d/\d)$`)
	ratio       = regexp.MustCompile(`^\D*\d+:\d+\D*$`) // as printed without the spaces: "1:160"
	numberEnds  = regexp.MustCompile(`[.,;)]$`)         // as printed: "94;" of "94; 110"
)

// wholeNumber returns the last token of the number at token t. A number counts
// as a whole, never one part of it: with its groups of three digits ("245
// 000"), a fraction ("1 1/2"), factors ("4,2 x 1,5 x 1,8") and the second part
// of a ratio ("1 : 160"), as long as they stand in the same table cell. The
// number of the next cell is another one.
func (d *document) wholeNumber(t int, units []string) int {
	for next := d.numberGoesOn(t, units); next > t; next = d.numberGoesOn(t, units) {
		t = next
	}
	return t
}

// numberGoesOn returns the last token of the next part of the number that ends
// at token t so far; t if there is none.
func (d *document) numberGoesOn(t int, units []string) int {
	n := t + 1
	if n >= len(d.tokens) || !d.sameCell(t, n) || numberEnds.MatchString(d.printed(t, t)) {
		return t
	}
	isUnit := func(k int) bool {
		_, own := d.matchAnyAt(k, units)
		return own || d.knownUnitAt(k)
	}
	key, next := d.tokens[t].key, d.tokens[n].key
	switch {
	case isUnit(n) || next == "x" && n+1 < len(d.tokens) && isUnit(n+1): // "6,8 x 10^9/l"
		return t
	case next == "x" && n+1 < len(d.tokens) && d.sameCell(n, n+1) && factor.MatchString(d.tokens[n+1].key):
		return n + 1
	case !shortNumber.MatchString(key):
		return t
	case digitGroup.MatchString(d.printed(n, n)) && !d.lowerBound(n, units),
		fraction.MatchString(next) && len(key) <= 2, // not in "Ibuprofen 400 1/2 Tablette"
		ratio.MatchString(d.printed(t, n)):
		return n
	}
	return t
}

// lowerBound: does the number at token n, right after the result, start the
// reference range ("139 136 - 145", "139 136 -145", "139 136 bis 145")? "000"
// starts none.
func (d *document) lowerBound(n int, units []string) bool {
	k := d.wholeNumber(n, units) + 1
	if strings.HasPrefix(d.tokens[n].key, "0") || k >= len(d.tokens) || !d.tokensOnSameLine(n, k) {
		return false
	}
	return strings.HasPrefix(d.tokens[k].key, "-") ||
		k+1 < len(d.tokens) && d.tokensOnSameLine(n, k+1) && d.isWord(k, units) && numberStart(d.tokens[k+1].key)
}

// printed: the words from token a to token b as they stand in the document,
// without spaces, also those that are no token (":").
func (d *document) printed(a, b int) string {
	var s strings.Builder
	for _, w := range d.words[d.tokens[a].word : d.tokens[b].word+1] {
		s.WriteString(w.Text)
	}
	return s.String()
}

// cellGap: the widest gap between two words of one table cell, in characters.
// Measured on the documents in testdata: up to 1.5 within a cell, at least 3
// between two columns.
const cellGap = 1.8

// sameCell: do tokens a and b (a before b) stand in one table cell of a row?
// The width of a character is the mean of the row: single words like "1" or ":"
// are much narrower.
func (d *document) sameCell(a, b int) bool {
	if !d.tokensOnSameLine(a, b) {
		return false
	}
	first, last := d.tokens[a].word, d.tokens[b].word
	width, chars := 0.0, 0
	for _, w := range d.words {
		if sameLine(w, d.words[first]) {
			width += w.Box.W
			chars += utf8.RuneCountInString(w.Text)
		}
	}
	for i := first; i < last; i++ {
		if v, w := d.words[i].Box, d.words[i+1].Box; w.X-v.X-v.W > cellGap*width/float64(chars) {
			return false
		}
	}
	return true
}

// stopAfter: the first reference label after token k in its row, or the
// first token of the next row. A unit from there on does not count for
// the result at k ("LDL-Cholesterin 3,5 g/100ml Ref. 70 mg/dl").
func (d *document) stopAfter(k int, units []string) int {
	t := k + 1
	for ; t < len(d.tokens) && d.tokensOnSameLine(k, t); t++ {
		if d.isReferenceLabel(t, units) {
			return t
		}
	}
	return t
}

// placeholderBefore: does a word without a token stand right before token
// k in its row, other than a colon or a lone "!"? Dots, an ellipsis, empty
// brackets or a question mark normalize to nothing (newDocument), but they
// hold the place of a result: a bound after them is the reference
// ("LDL-Cholesterin ... <115"). A lone "!" normalizes to nothing too, but
// it is a letter mark (isLetterFlag): "CRP ! <0,5" prints the result.
func (d *document) placeholderBefore(k int) bool {
	if k == 0 {
		return false
	}
	w := d.tokens[k].word
	for i := d.tokens[k-1].word + 1; i < w; i++ {
		if !sameLine(d.words[i], d.words[w]) {
			continue
		}
		if s := strings.Trim(norm.NFKC.String(strings.TrimSpace(d.words[i].Text)), ":"); s != "" && !isLetterFlag(s) {
			return true
		}
	}
	return false
}

// unitFits: is the unit in the line of m in a place that confirms it?
// Anywhere in the line before stop (a reference label after the result,
// rowResult.stop), unless that part of the line holds several different
// known units: then right next to the value (rule 2). Never if another unit
// stands beside the value (otherUnitAfter).
func (d *document) unitFits(m match, units []string, stop int) bool {
	if d.otherUnitAfter(m, units, stop) {
		return false
	}
	if d.unitsInLine(m, stop) >= 2 {
		return d.unitNextTo(m, units, stop)
	}
	for t := m.first - 1; t >= 0 && d.tokensOnSameLine(t, m.first); t-- {
		if u, ok := d.matchAnyAt(t, units); ok && u.last < m.first {
			return true
		}
	}
	for t := m.last + 1; t < stop && d.tokensOnSameLine(t, m.last); t++ {
		if u, ok := d.matchAnyAt(t, units); ok && u.last < stop && d.tokensOnSameLine(t, u.last) {
			return true
		}
	}
	return false
}

// unitAfter: the unit directly after the value and before stop, flags in
// between allowed.
func (d *document) unitAfter(m match, units []string, stop int) (match, bool) {
	if t, ok := d.afterFlags(m, units, stop); ok {
		if u, ok := d.matchAnyAt(t, units); ok && u.last < stop && d.tokensOnSameLine(t, u.last) {
			return u, true
		}
	}
	return match{}, false
}

// otherUnitAfter: does a unit that is not the fact's stand directly after the
// value, flags in between allowed? Then the value has that unit: "Albumin 12
// mg/l 18 mg/24h" shows no 12 mg/24h. Decided by the look of the word ("%", or
// letters with "/" or "°"), so a unit that is in no list counts too.
func (d *document) otherUnitAfter(m match, units []string, stop int) bool {
	t, ok := d.afterFlags(m, units, stop)
	if !ok {
		return false
	}
	if _, own := d.matchAnyAt(t, units); own {
		return false
	}
	key := d.tokens[t].key
	return key == "%" || !numberStart(key) && hasLetter(key) && strings.ContainsAny(key, "/°")
}

// afterFlags: the first token after the value that is no flag, before stop
// and in its row.
func (d *document) afterFlags(m match, units []string, stop int) (t int, ok bool) {
	t = m.last + 1
	for t < stop && d.tokensOnSameLine(t, m.last) && isFlag(d.tokens[t].key) && !d.printedUnit(t, units) {
		t++
	}
	return t, t < stop && d.tokensOnSameLine(t, m.last)
}

// unitNextTo: the unit directly after the value (flags in between are
// allowed) or directly before it.
func (d *document) unitNextTo(m match, units []string, stop int) bool {
	if _, ok := d.unitAfter(m, units, stop); ok {
		return true
	}
	for start := m.first - 1; start >= 0 && d.tokensOnSameLine(start, m.first); start-- {
		if u, ok := d.matchAnyAt(start, units); ok && u.last == m.first-1 {
			return true
		}
	}
	return false
}

// unitsInLine counts the different known units in the line of m before
// stop, outside of m.
func (d *document) unitsInLine(m match, stop int) int {
	first := m.first
	for first > 0 && d.tokensOnSameLine(first-1, m.first) {
		first--
	}
	seen := map[string]bool{}
	for t := first; t < stop && d.tokensOnSameLine(t, m.first); t++ {
		if t >= m.first && t <= m.last {
			continue
		}
		for _, u := range d.knownUnitsAt(t, stop) {
			seen[u] = true
		}
	}
	return len(seen)
}

// matchAnyAt: does the unit with these keys (unitKeys) start at token i? The usual
// units of the name decide first (usualAt).
func (d *document) matchAnyAt(i int, keys []string) (match, bool) {
	if r := d.usualAt(i); r != nil {
		return r.at, r.is(keys)
	}
	return d.unitAt(i, keys)
}

// unitAt: matchAt for the first of the unit's keys that matches at i. If none does, a
// word the OCR read may be a common misreading of the unit (readsUnit, readsWords) or look
// like it (looksLikeUnit). A single letter in front of a slash is only the beginning of a unit
// (splitUnit).
func (d *document) unitAt(i int, keys []string) (match, bool) {
	if len(keys) == 0 {
		return match{}, false
	}
	split := d.splitUnit(i)
	w := d.words[d.tokens[i].word]
	micro := w.Source == SourceOCR && misreadMicro(strings.TrimLeft(w.Text, edgePunctuation))
	for _, k := range keys {
		if m, ok := d.matchAt(i, k); ok && !micro && !(split && m.last == i) {
			return m, true
		}
	}
	if d.readsUnit(i, keys) && !split {
		return match{i, i}, true
	}
	if m, ok := d.readsWords(i, keys); ok {
		return m, true
	}
	return d.looksLikeUnit(i, keys)
}

// isFlag: a lab's mark next to a result ("H", "L", "*", "+", "↑"), skipped
// between a value and its unit (unitAfter). Before a result only
// isLetterFlag is skipped: "+" and "-" are then the result (resultAfter).
func isFlag(key string) bool {
	switch key {
	case "h", "l", "hh", "ll", "*", "**", "+", "++", "-", "--", "!", "↑", "↓", "↑↑", "↓↓", "pathologisch":
		return true
	}
	return false
}

// isMark: the result of a urine strip ("+", "++", "-").
func isMark(key string) bool {
	switch key {
	case "+", "++", "+++", "++++", "-", "--":
		return true
	}
	return false
}

// isComparison: a lone comparison sign ("<" in "< 0,5").
func isComparison(key string) bool {
	switch key {
	case "<", ">", "≤", "≥", "<=", ">=":
		return true
	}
	return false
}

// isBound: a value with a comparison sign ("<115", or "<" in "< 115").
func isBound(key string) bool {
	return strings.HasPrefix(key, "<") || strings.HasPrefix(key, ">") ||
		strings.HasPrefix(key, "≤") || strings.HasPrefix(key, "≥")
}

// numberStart: a token that starts a number: a digit, also after a
// comparison sign or a sign ("<115", "-2", "+2mmol/l"), with or without a
// unit written together with it ("4.1mmol/l").
func numberStart(key string) bool {
	key = strings.TrimLeft(key, "<>=≤≥")
	if strings.HasPrefix(key, "-") || strings.HasPrefix(key, "+") {
		key = key[1:]
	}
	r, _ := utf8.DecodeRuneInString(key)
	return unicode.IsDigit(r)
}

// timeWords follow a number that belongs to a name ("Glukose 60 min").
// Not "h": after a number it is mostly the lab's mark (high). In "Glukose
// 2 h 155" rule 4 keeps a 2 that was read without a mark unconfirmed, but not
// a fact whose value or unit the user corrected: then 2 is confirmed.
var timeWords = map[string]bool{"min": true, "std": true, "stunden": true}

// timeQualified: token k is a number without a letter in it (no unit
// written together with it), followed by a time word that is not the
// fact's unit ("60 min" in "Glukose 60 min 155 mg/dl"). Not "Min." printed
// with a period, the label of a minimum ("HDL-Cholesterin 58 Min. 40
// mg/dl"), and not in a row with a "Max." label: there "Min." and "min"
// are reference labels ("Kalium 4,1 Min. 3,5 Max. 5,1"). resultAfter does
// not ask after a unit: then the number is the result.
func (d *document) timeQualified(k int, units []string) bool {
	key, n := d.tokens[k].key, k+1
	if hasLetter(key) || n >= len(d.tokens) || !d.tokensOnSameLine(k, n) || !timeWords[d.tokens[n].key] || d.minLabel(n) || d.rowHasMax(k) {
		return false
	}
	_, unit := d.matchAnyAt(n, units)
	return !unit
}

// minLabel: token k is "Min." printed with a period, the label of a
// minimum, not the time unit "min".
func (d *document) minLabel(k int) bool {
	return d.tokens[k].key == "min" && strings.HasSuffix(strings.TrimSpace(d.words[d.tokens[k].word].Text), ".")
}

// isReferenceLabel: token k is a reference label, or "min" or "max" in a
// row with a "Max." label, unless it is the fact's unit ("Dauer 5 min
// Max. 8 min").
func (d *document) isReferenceLabel(k int, units []string) bool {
	switch key := d.tokens[k].key; {
	case d.rules.referenceLabels[key]:
		return true
	case key == "min" || key == "max":
		_, unit := d.matchAnyAt(k, units)
		return !unit && d.rowHasMax(k)
	}
	return false
}

// rowHasMax: does the row of token k hold a "Max." label?
func (d *document) rowHasMax(k int) bool {
	first := k
	for first > 0 && d.tokensOnSameLine(first-1, k) {
		first--
	}
	for t := first; t < len(d.tokens) && d.tokensOnSameLine(t, k); t++ {
		if d.tokens[t].key == "max" {
			return true
		}
	}
	return false
}

func hasDigit(s string) bool { return strings.IndexFunc(s, unicode.IsDigit) >= 0 }

func hasLetter(s string) bool { return strings.IndexFunc(s, unicode.IsLetter) >= 0 }

// Reasons why the strict rule does not confirm a fact (FactMissReasons).
// Categories only, never names or values.
const (
	MissNameAndValue    = "neither name nor value in the document"
	MissName            = "name not in the document (the value is)"
	MissNextRow         = "value in the next row, not in the row of the name"
	MissOtherFirst      = "another value comes first after the name"
	MissNotInRow        = "value not in the row of the name"
	MissUnitInRow       = "unit not in the row"
	MissUnitNextToValue = "unit not next to the value (several units in the row)"
	MissFlag            = "lab mark does not match"
	MissSign            = "sign open: a lone dash or \"minus\" next to the value"
	MissAmbiguousName   = "several rows of the name with different values"
	MissReadings        = "the readings of the page show different values"
	MissDecimal         = "a whole number beside a reference with decimals"
)

// FactMissReasons counts, per reason, the facts of e that Verify does not
// find in r. For measuring on the server (cmd/ocrcheck): the
// entries there belong to testers, so the result holds only categories
// and counts, never names, values or file names.
func FactMissReasons(e Entry, r OCRResult) map[string]int {
	d := newReadings(e, r)
	out := map[string]int{}
	if d == nil {
		return out
	}
	values := newValueCheck(e, d)
	days := sync.OnceValue(func() *valueCheck { return readingsOf(e, d) })
	for _, f := range e.Facts {
		if normalizeKey(f.Value) == "" {
			continue
		}
		var reason string
		if values.checks(f) {
			_, _, reason = values.find(f)
		} else {
			_, _, reason = d.findByName(e, f, days)
		}
		if reason != "" {
			out[reason]++
		}
	}
	return out
}

// missReason: the most specific reason over all places of the name.
func (d *document) missReason(f Fact) string {
	value := normalizeKey(f.Value)
	units := d.factUnits(f)
	places, ambiguous := d.namePlaces(f, hasDigit(value), units)
	if ambiguous {
		return MissAmbiguousName
	}
	if len(places) == 0 {
		if len(d.find(value)) > 0 {
			return MissName
		}
		return MissNameAndValue
	}
	rank := map[string]int{MissNotInRow: 0, MissNextRow: 1, MissOtherFirst: 2, MissUnitInRow: 3, MissUnitNextToValue: 3, MissFlag: 4, MissSign: 5}
	best := MissNotInRow
	consider := func(r string) {
		if rank[r] > rank[best] {
			best = r
		}
	}
	for _, p := range places {
		r := p.result
		if r.kind == resultSign {
			r.kind = resultNumber // the number, whatever sign the fact gives it
			if _, _, ok := d.resultSpells(r, strings.TrimLeft(value, "+-"), units); ok {
				consider(MissSign)
				continue
			}
		}
		if m, together, ok := d.resultSpells(r, value, units); ok {
			switch {
			case together || len(units) == 0:
				consider(MissFlag)
			case !d.unitFits(m, units, r.stop) && d.unitsInLine(m, r.stop) >= 2:
				consider(MissUnitNextToValue)
			case !d.unitFits(m, units, r.stop):
				consider(MissUnitInRow)
			default:
				consider(MissFlag)
			}
			continue
		}
		if d.valueInRowAfter(p.end, value) {
			consider(MissOtherFirst)
		} else if d.valueInNextRow(p.end, value) {
			consider(MissNextRow)
		}
	}
	return best
}

// valueInRowAfter: does the value start somewhere after token end in its row?
func (d *document) valueInRowAfter(end int, value string) bool {
	for t := end + 1; t < len(d.tokens) && d.tokensOnSameLine(end, t); t++ {
		if _, ok := d.matchAt(t, value); ok {
			return true
		}
	}
	return false
}

// valueInNextRow: does the value start in the row after the row of end?
func (d *document) valueInNextRow(end int, value string) bool {
	t := end + 1
	for t < len(d.tokens) && d.tokensOnSameLine(end, t) {
		t++
	}
	for first := t; t < len(d.tokens) && d.tokensOnSameLine(first, t); t++ {
		if _, ok := d.matchAt(t, value); ok {
			return true
		}
	}
	return false
}

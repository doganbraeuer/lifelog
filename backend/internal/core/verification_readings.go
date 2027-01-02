package core

import (
	"regexp"
	"slices"
	"strings"
	"unicode"
)

// Several readings of one file (OCRResult.More). Each misreads something else,
// so a field counts as found if one reading shows it by the same rules as
// before. What they show together must not contradict it (readingsDisagree).

// readings returns the readings of the file, the first one first.
func (d *document) readings() []*document { return append([]*document{d}, d.more...) }

// inAnyReading searches the readings one after the other and returns the first
// one that shows the field, with its matches.
func (d *document) inAnyReading(find func(r *document) (best, all []match)) (by *document, best, all []match) {
	for _, r := range d.readings() {
		if best, all = find(r); len(best) > 0 {
			return r, best, all
		}
	}
	return d, nil, nil
}

// findInReadings looks for a fact by the strict rule in all readings. If none
// shows value and unit, one may show the value and another one the unit
// (unitElsewhere). reason says why the fact is not confirmed, "" if it is.
func (d *document) findInReadings(f Fact, corrected bool) (by *document, all []match, reason string) {
	d = d.forName(f.Name)
	by, _, all = d.inAnyReading(func(r *document) (best, all []match) {
		all = r.findFactNameRow(f, corrected)
		return all, all
	})
	unitBy := by
	if len(all) == 0 && len(d.more) > 0 {
		by, unitBy, all = d.unitElsewhere(f, corrected)
	}
	if len(all) > 0 {
		if by.inOtherPart(f, all[0]) {
			return d, nil, MissAmbiguousName
		}
		if d.readingsDisagree(f, corrected, by, unitBy, all[0]) || d.digitLost(f, by, all[0]) {
			return d, nil, MissReadings
		}
		if d.decimalLost(f, by, all[0]) {
			return d, nil, MissDecimal
		}
		return by, all, ""
	}
	for _, r := range d.readings() {
		if reason = r.missReason(f); reason == MissSign {
			return d, nil, reason // nobody can tell, whatever the others show
		}
	}
	return d, nil, d.missReason(f)
}

// unitElsewhere: reading by shows name and value but misread the unit, and
// reading unitBy shows the unit right behind the same place.
func (d *document) unitElsewhere(f Fact, corrected bool) (by, unitBy *document, all []match) {
	units := d.factUnits(f)
	if len(units) == 0 {
		return d, d, nil
	}
	bare := f
	bare.Unit = nil
	for _, r := range d.readings() {
		for _, m := range r.findFactNameRow(bare, corrected) {
			for _, o := range d.readings() {
				if o == r {
					continue
				}
				if s, ok := o.atSamePlace(r, m); ok && onlyDigits(o.tokens[s.last].key) == onlyDigits(r.tokens[m.last].key) {
					if _, ok := o.unitAfter(s, units, len(o.tokens)); ok {
						return r, o, []match{m}
					}
				}
			}
		}
	}
	return d, d, nil
}

// atSamePlace returns the number that stands in d where the first word of m
// stands in reading r.
func (d *document) atSamePlace(r *document, m match) (match, bool) {
	at := r.words[r.tokens[m.first].word]
	for t := range d.tokens {
		w := d.words[d.tokens[t].word]
		if w.Page == at.Page && numberStart(d.tokens[t].key) && samePlace(w.Box, at.Box) {
			return match{t, d.wholeNumber(t, nil)}, true
		}
	}
	return match{}, false
}

// samePlace: do two words of different readings cover the same spot?
func samePlace(a, b Box) bool {
	w := min(a.X+a.W, b.X+b.W) - max(a.X, b.X)
	h := min(a.Y+a.H, b.Y+b.H) - max(a.Y, b.Y)
	return w > 0 && h > 0 && w >= 0.5*max(a.W, b.W) && h >= 0.5*max(a.H, b.H)
}

// tally counts in how many readings something is seen.
type tally map[string]int

// outvoted: do more readings show one other thing than show the own one? As
// many are enough if the first reading, the one of the page as it is, does not
// show the own one. Several different other things are only noise.
func (t tally) outvoted(own string, byFirst bool) bool {
	for seen, n := range t {
		if seen != own && (n > t[own] || n == t[own] && !byFirst) {
			return true
		}
	}
	return false
}

// readingsDisagree: a reading confirms the fact, but do the readings together
// leave open what is printed there? m is the value in reading by, unitBy the
// reading that shows the unit. So if
//
//   - another number or unit is seen more often than the fact's
//     (tally.outvoted);
//   - at least half of them show a letter mark of the lab that the fact does not
//     have;
//   - a reading shows the same digits with a sign that the fact does not have,
//     or has elsewhere: "4,6" for 46, "<5" for 5. The OCR loses a weak point
//     more often than it invents one. A sign that only another reading has lost
//     says nothing, nor do the dots of a leader (leaderDots). Nor does "4:6" for
//     "4,6": it counts as another number;
//   - a reading shows two rows of the name with different numbers.
//
// Only for a value that is a number or a mark ("++"), or ends with a number
// (wordAndNumber).
func (d *document) readingsDisagree(f Fact, corrected bool, by, unitBy *document, m match) bool {
	value, units := normalizeKey(f.Value), d.factUnits(f)
	if number := wordAndNumber(f.Value); number != "" {
		value, m = number, match{m.last, m.last}
	}
	if len(d.more) == 0 || !numberStart(value) && !isMark(value) {
		return false
	}
	numbers, unitsSeen, marks := tally{}, tally{}, tally{}
	for _, r := range d.readings() {
		var seen match
		key := ""
		places, ambiguous := r.namePlaces(f, true, units)
		for _, p := range places {
			switch p.result.kind {
			case resultSign:
				if strings.TrimLeft(p.result.key, "+-") == value {
					return true
				}
			case resultNumber, resultMark:
				if ambiguous {
					if p.result.key == value {
						return true
					}
					continue
				}
				seen, key = match{p.result.first, p.result.last}, p.result.key
			}
		}
		if key == "" {
			// The name is misread: the number at the same place counts.
			s, ok := r.atSamePlace(by, m)
			if r == by || !ok {
				continue
			}
			seen, key = s, r.numberResult(s.first, s.last, units).key
		}
		if misreadNumber.MatchString(r.tokens[seen.last].key) {
			continue
		}
		if leaderDots(key, value) {
			continue
		}
		if key != value && onlyDigits(key) == onlyDigits(value) && colonsAsPoints(key) != colonsAsPoints(value) {
			if len(key) >= len(value) {
				return true
			}
			continue
		}
		numbers[key]++
		if key != value {
			continue
		}
		if u := r.unitSeen(seen, units); u != "" {
			unitsSeen[u]++
		}
		marks[r.markSeen(seen, units)]++
	}
	first := d
	if numbers.outvoted(value, by == first) || len(units) > 0 && unitsSeen.outvoted(units[0], unitBy == first) {
		return true
	}
	return f.Flag == nil && !corrected && marks[marked] > 0 && marks[marked] >= marks[unmarked]
}

// misreadNumber: a word that starts like a number and has a letter between its
// digits ("1a,5"). It shows no other number, only that this reading failed.
var misreadNumber = regexp.MustCompile(`^\D*\d[\d.,]*\pL[.,]?\d`)

// leaderDots: does key show value with signs too many, as the dots before a number
// are read into it ("31..4" or "3.,1.4" for 31.4)? Only if value has a sign, key has
// one there too, and everywhere else none or several: "3.14" is another number, and
// "4.,6" speaks against 46.
func leaderDots(key, value string) bool {
	whole, _, decimal := strings.Cut(value, ".")
	if key == value || !decimal || strings.Trim(key+value, "0123456789.,") != "" || onlyDigits(key) != onlyDigits(value) {
		return false
	}
	digits, signs := 0, 0
	for _, r := range key + "0" {
		if !unicode.IsDigit(r) {
			signs++
			continue
		}
		if digits == len(whole) && signs == 0 || digits != len(whole) && signs == 1 {
			return false
		}
		digits, signs = digits+1, 0
	}
	return true
}

func onlyDigits(s string) string {
	return strings.Map(func(r rune) rune {
		if unicode.IsDigit(r) {
			return r
		}
		return -1
	}, s)
}

// unitSeen: the unit written together with the number ("5mg/l", "5%") or right after
// it (its first key), the fact's or another known one; "" if none stands there, or one
// that is rather a misreading (checkSettings.Misreadings).
func (d *document) unitSeen(m match, units []string) string {
	key := d.tokens[m.last].key
	if r := d.usualGlued(m.last); r != nil {
		switch {
		case r.unit == nil:
			return ""
		case r.is(units):
			return units[0]
		}
		return r.name()
	}
	// A single letter can be a mark of the lab: "5h".
	if glued := key[strings.LastIndexAny(key, "0123456789")+1:]; len(glued) > 1 || glued == "%" {
		if slices.Contains(units, glued) {
			return units[0]
		}
		for _, g := range d.rules.units {
			if slices.Contains(g, glued) {
				return g[0]
			}
		}
	}
	end := len(d.tokens)
	if _, ok := d.unitAfter(m, units, end); ok && len(units) > 0 {
		return units[0]
	}
	if t, ok := d.afterFlags(m, units, end); ok && (d.usualAt(t) != nil || !d.scan || !slices.Contains(d.rules.misreadings, d.tokens[t].key)) {
		if known := d.knownUnitsAt(t, end); len(known) > 0 && known[0] != openUnit {
			return known[0]
		}
		// A single letter is easily what is left of a longer unit: against it any
		// word with a slash counts, also one that is no known unit.
		if len(units) == 1 && len(units[0]) == 1 && d.otherUnitAfter(m, units, end) {
			return d.tokens[t].key
		}
	}
	return ""
}

const marked, unmarked = "marked", "unmarked"

// markSeen: does a letter mark of the lab stand right after the number or its
// unit (flagFits)?
func (d *document) markSeen(m match, units []string) string {
	full := m
	if u, ok := d.unitAfter(m, units, len(d.tokens)); ok {
		full.last = u.last
	}
	if d.flagFits(m.last, m, full, nil, units) {
		return unmarked
	}
	return marked
}

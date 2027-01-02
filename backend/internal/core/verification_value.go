package core

import (
	"slices"
	"strings"
	"unicode"
	"unicode/utf8"
)

// Values with a field (docs/API.md, section 2, "Values with a field"). Nobody prints
// "Grund" beside a reason, so they are not looked for in the row of their name, but
// everywhere: the value with its unit, and if the entry has several rows, beside the
// other details of its own row. Only in files, and only for kinds with CheckValue.

// Reasons why the rule does not confirm a value (FactMissReasons).
const (
	MissValue      = "value not in the document"
	MissValueUnit  = "value without its unit"
	MissValueRow   = "value not beside the other details of its row"
	MissValueShort = "a short number without a unit and without a row"
)

// valueCheck checks the values with a field of one entry.
type valueCheck struct {
	entry    Entry
	units    []string // of the fields of the kind
	rows     bool     // the entry has several
	byRow    map[int]*entryRow
	readings []*valueReading
}

// valueReading is a reading of the file with what was found in it once.
type valueReading struct {
	*document
	lines   [][2]int           // first and last token of every line
	lineOf  []int              // by token
	places  map[string][]place // by value and unit
	days    map[string][]match // by date
	units   map[int]bool       // by token: does a unit start here (unitAnywhere)?
	details *rowDetails
	owned   map[string]valuePlaces        // by fact (ownPlaces)
	beside  map[askedAt]map[int]beside    // rowsBeside
	same    map[*valueReading]map[int]int // by line: the line of another reading that shows it, -1 for none
	looks   *valueReading                 // sameLooks
	rowOf   []int                         // by line: the first line of its printed row (rowLines)
	cellsOf map[int][]match               // by line
	slopes  []float64                     // by line (slopeAt)
	datesOf map[int][]int                 // by line (dates)
	above   map[askedAt]columnDay         // dayAbove, by field
	signs   map[int]titleSigns            // by line of days (signsBelow)
}

// place is where a value stands.
type place struct {
	runs   []match // with its unit; several if its cell goes on in the next line
	value  match   // the first of them without the unit
	letter bool    // the unit was read as a digit (unitAsDigit)
}

// parts returns the value in every line of its cell, without its unit: in a line of two
// printed rows that can stand in the other one.
func (p place) parts() []match { return append([]match{p.value}, p.runs[1:]...) }

// newValueCheck returns nil if the kind of the entry does not check its values so.
func newValueCheck(e Entry, d *document) *valueCheck {
	module := e.Module
	if module == "" {
		module = DefaultModule
	}
	k := kindOf(module, e.Type)
	if k == nil || k.Check != CheckValue {
		return nil
	}
	c := readingsOf(e, d)
	for _, f := range k.Fields {
		c.units = append(c.units, f.Units...)
	}
	c.rows = len(c.byRow) > 1
	return c
}

func readingsOf(e Entry, d *document) *valueCheck {
	c := &valueCheck{entry: e, byRow: rowsOf(e)}
	for _, r := range d.readings() {
		c.readings = append(c.readings, newValueReading(r.withOneSign()))
	}
	return c
}

func newValueReading(d *document) *valueReading {
	r := &valueReading{document: d, lineOf: make([]int, len(d.tokens)), places: map[string][]place{}, days: map[string][]match{}, units: map[int]bool{}, owned: map[string]valuePlaces{}, beside: map[askedAt]map[int]beside{}}
	for t := range d.tokens {
		if t == 0 || !d.tokensOnSameLine(t-1, t) {
			r.lines = append(r.lines, [2]int{t, t})
		}
		r.lineOf[t] = len(r.lines) - 1
		r.lines[r.lineOf[t]][1] = t
	}
	return r
}

// checks: is this a value of the rule? Every other fact keeps the rule of its name.
func (c *valueCheck) checks(f Fact) bool { return c != nil && f.Field != "" }

// inRows: does the value have to stand beside its row?
func (c *valueCheck) inRows(f Fact) bool { return c.rows && f.Row > 0 }

// find looks for the value in all readings. reason says why it is not confirmed, ""
// if it is.
func (c *valueCheck) find(f Fact) (by *document, runs []match, reason string) {
	first, value := c.readings[0].document, normalizeKey(f.Value)
	if value == "" {
		return first, nil, MissValue
	}
	if (!c.inRows(f) || c.alone(f)) && f.Unit == nil && !hasLetter(value) && utf8.RuneCountInString(value) <= shortValueChars {
		return first, nil, MissValueShort // "30" stands on many pages
	}
	var from *valueReading
	var at place
	shown, yes, no := false, 0, 0
	for _, r := range c.readings {
		places := c.ownPlaces(r, f)
		shown = shown || places.any
		switch {
		case len(places.own) > 0:
			yes++
			if from == nil {
				from, at = r, places.own[0]
			}
		case places.others:
			no++
		}
	}
	switch {
	case !shown && len(first.find(value)) > 0:
		return first, nil, MissValueUnit
	case !shown:
		return first, nil, MissValue
	case yes <= no: // a reading can put a cell into the line above or below
		return first, nil, MissValueRow
	case c.disagree(f, from, at) || c.unitDisagrees(f, from, at) || at.letter && !c.letterHolds(f, from, at):
		return first, nil, MissReadings
	case !c.ownDayHolds(f):
		return first, nil, MissOwnDate
	}
	return from.document, at.runs, ""
}

// valuePlaces is where a reading shows a value.
type valuePlaces struct {
	any    bool    // anywhere
	own    []place // in its row, the ones with its own date first
	others bool    // in another row that does not have the same value
}

// ownPlaces looks for the value in reading r and in its row. Of several rows that claim the
// same value, and that the lines do not tell apart, each needs a line.
func (c *valueCheck) ownPlaces(r *valueReading, f Fact) valuePlaces {
	if v, ok := r.owned[f.ID]; ok {
		return v
	}
	all := c.placesOf(r, f)
	if len(all) == 0 {
		all = c.unitAsDigit(r, f)
	}
	v := valuePlaces{any: len(all) > 0}
	lines, claims, free := map[int]bool{}, map[int]bool{}, false
	for _, p := range all {
		switch row := c.rowAt(r, f, p); {
		case row.own:
			v.own = append(v.own, p)
			lines[r.rowLines(r.lineOf[p.value.first])[0]] = true
			for _, id := range row.shared {
				claims[id] = true
			}
			free = free || len(row.shared) == 0
		case row.others:
			v.others = true
		}
	}
	if !free && len(lines) <= len(claims) {
		v.own = nil
	}
	if len(v.own) > 1 && !keepsDay(c.entry, f) {
		dated := map[match]bool{}
		for _, p := range v.own {
			dated[p.value], _ = c.dayOf(r, f, p)
		}
		slices.SortStableFunc(v.own, func(a, b place) int { return boolRank(dated[b.value]) - boolRank(dated[a.value]) })
	}
	r.owned[f.ID] = v
	return v
}

// placesOf returns every place of the value with its unit in reading r, whatever row
// it belongs to.
func (c *valueCheck) placesOf(r *valueReading, f Fact) []place {
	key := normalizeKey(f.Value) + "|" + strOrEmpty(f.Unit)
	places, ok := r.places[key]
	if !ok {
		places = c.searchPlaces(r, f)
		r.places[key] = places
	}
	return places
}

func (c *valueCheck) searchPlaces(r *valueReading, f Fact) []place {
	value, units := normalizeKey(f.Value), r.factUnits(f)
	if value == "" {
		return nil
	}
	number := numberStart(value)
	var places []place
	for _, u := range units { // "500mg"
		for _, m := range r.find(value + u) {
			if r.tokensOnSameLine(m.first, m.last) && !(number && r.partOfNumber(m, units)) {
				p := place{runs: []match{m}, value: m}
				if v, ok := r.matchAt(m.first, value); ok {
					p.value = v
				}
				places = append(places, p)
			}
		}
	}
	cells := r.findCells(value)
	if isText(value) {
		for _, runs := range r.sameLooks().findCells(normalizeKey(capitalIAsL(f.Value))) {
			if !slices.ContainsFunc(cells, func(c []match) bool { return c[0].first == runs[0].first }) {
				cells = append(cells, runs)
			}
		}
	}
	for _, runs := range cells {
		if !number && c.unitOfNumber(r, runs[0]) {
			continue // "mg" in "600 mg" is no preparation "Mg"
		}
		last := len(runs) - 1
		if number && (r.partOfNumber(runs[0], units) || !hasLetter(value) && (last > 0 || !r.tokensOnSameLine(runs[0].first, runs[0].last))) {
			continue
		}
		p := place{runs: runs, value: runs[0]}
		switch unit, behind := r.unitAfter(runs[last], units, len(r.tokens)); {
		case len(units) == 0 && number && c.unitBehind(r, runs[last]):
			continue // "100" is not what "100 mg" says
		case behind:
			p.runs = slices.Clone(runs)
			p.runs[last].last = unit.last
		case len(units) > 0 && !c.unitInHeading(r, f, runs[0], units):
			continue
		}
		places = append(places, p)
	}
	slices.SortStableFunc(places, func(a, b place) int { return a.value.first - b.value.first })
	return places
}

// unitOfNumber: is the text m the unit of the number before it? Not behind a date or
// the number of an item: "3. Mg".
func (c *valueCheck) unitOfNumber(r *valueReading, m match) bool {
	p := m.first - 1
	return m.first == m.last && p >= 0 && numberStart(r.tokens[p].key) && !hasLetter(r.tokens[p].key) && !r.isDate(p) &&
		!strings.HasSuffix(r.printedAt(p), ".") && r.sameCell(p, m.first) && c.unitAnywhere(r, m.first)
}

// partOfNumber: does more of a number stand before or behind m: 000 of "10 000", 5 of
// "< 5", "5 - 10" and "5 mg - 10 mg"? Behind a unit a "/" is none: "36ml / 3ml/min".
func (d *document) partOfNumber(m match, units []string) bool {
	joins := func(t int) bool { return d.tokens[t].key == "-" || d.tokens[t].key == "/" }
	withUnit := hasLetter(d.tokens[m.last].key)
	if !withUnit && d.wholeNumber(m.last, units) != m.last {
		return true
	}
	if n := m.last + 1; n+1 < len(d.tokens) && joins(n) && numberStart(d.tokens[n+1].key) && d.sameCell(m.last, n+1) &&
		!(withUnit && d.tokens[n].key == "/") {
		return true
	}
	if d.rangeWithUnits(m, units) {
		return true
	}
	p := m.first - 1
	if p < 0 || !d.sameCell(p, m.first) {
		return false
	}
	return isComparison(d.tokens[p].key) ||
		p > 0 && joins(p) && numberStart(d.tokens[p-1].key) && d.sameCell(p-1, p) ||
		numberStart(d.tokens[p].key) && d.wholeNumber(p, units) >= m.first
}

// rangeWithUnits: is the number m one end of "5 mg - 10 mg"?
func (d *document) rangeWithUnits(m match, units []string) bool {
	if u, ok := d.unitAfter(m, units, len(d.tokens)); ok {
		if n := u.last + 2; n < len(d.tokens) && d.tokens[n-1].key == "-" && numberStart(d.tokens[n].key) && d.sameCell(m.last, n) {
			if _, ok := d.unitAfter(match{n, n}, units, len(d.tokens)); ok {
				return true
			}
		}
	}
	for t := m.first - 2; t > 0 && d.tokens[m.first-1].key == "-" && d.sameCell(t-1, m.first); t-- {
		if u, ok := d.unitAt(t, units); ok && u.last == m.first-2 {
			return numberStart(d.tokens[t-1].key)
		}
	}
	return false
}

// cellLines: a text may take so many lines of its cell.
const cellLines = 3

// findCells is find for a text that may go on in the next line of its cell.
func (r *valueReading) findCells(key string) [][]match {
	var found [][]match
	for t := range r.tokens {
		m, ok := r.matchAt(t, key)
		if !ok {
			m, ok = r.wordAt(t, key)
		}
		if ok {
			found = append(found, []match{m})
		} else if runs := r.cellFrom(t, key, cellLines); len(runs) > 1 {
			found = append(found, runs)
		}
	}
	return found
}

// cellFrom spells key from token t on, in this line and in the ones below it that lie
// under it; nil if it does not.
func (r *valueReading) cellFrom(t int, key string, lines int) []match {
	rest, ok := strings.CutPrefix(key, r.tokens[t].key)
	if !ok || lines == 0 {
		return nil
	}
	own := match{t, t}
	for rest != "" && own.last < r.lines[r.lineOf[t]][1] && r.sameCell(own.last, own.last+1) {
		if rest, ok = strings.CutPrefix(rest, r.tokens[own.last+1].key); !ok {
			return nil
		}
		own.last++
	}
	if rest == "" {
		return []match{own}
	}
	box, below := r.spanOf(own), r.lineOf[t]+1
	if below == len(r.lines) || r.page(r.lines[below][0]) != r.page(t) {
		return nil
	}
	for n := r.lines[below][0]; n <= r.lines[below][1]; n++ {
		w := r.words[r.tokens[n].word].Box
		if w.Y-box.Y > 2.5*box.H { // not the next line of a cell
			return nil
		}
		if overlap(w, box) <= 0 || n > r.lines[below][0] && r.sameCell(n-1, n) {
			continue
		}
		if runs := r.cellFrom(n, rest, lines-1); runs != nil {
			return append([]match{own}, runs...)
		}
	}
	return nil
}

func (d *document) page(t int) int { return d.words[d.tokens[t].word].Page }

// spanOf is the box around the tokens of m.
func (d *document) spanOf(m match) Box {
	b := d.words[d.tokens[m.first].word].Box
	for t := m.first + 1; t <= m.last; t++ {
		b = b.union(d.words[d.tokens[t].word].Box)
	}
	return b
}

// overlap: how far do two boxes lie above each other?
func overlap(a, b Box) float64 { return min(a.X+a.W, b.X+b.W) - max(a.X, b.X) }

// unitAnywhere: does a unit start at token t, one the module knows or one of a field?
func (c *valueCheck) unitAnywhere(r *valueReading, t int) bool {
	unit, known := r.units[t]
	if !known {
		unit = r.knownUnitAt(t) || slices.ContainsFunc(c.units, func(u string) bool {
			_, ok := r.unitAt(t, r.rules.unitKeys(u))
			return ok
		})
		r.units[t] = unit
	}
	return unit
}

// unitBehind: does a unit stand behind the number m?
func (c *valueCheck) unitBehind(r *valueReading, m match) bool {
	t, ok := r.afterFlags(m, nil, len(r.tokens))
	return ok && c.unitAnywhere(r, t)
}

// unitInHeading: does the unit stand in the heading of the number (headingUnit)?
func (c *valueCheck) unitInHeading(r *valueReading, f Fact, m match, units []string) bool {
	_, own := c.headingUnit(r, f, m, units)
	return own
}

// headingUnit returns the token of the unit that stands before the number in its line ("Puls
// (/min): 68") or above it in its column, -1 if there is none. The nearest unit there
// decides. One behind a number belongs to that number, and a number with anything behind it
// has no unit in the heading. In a table with a column per day other numbers stand between
// the unit and the number.
func (c *valueCheck) headingUnit(r *valueReading, f Fact, m match, units []string) (t int, own bool) {
	if n := m.last + 1; n < len(r.tokens) && r.sameCell(m.last, n) && !isFlag(r.tokens[n].key) {
		return -1, false
	}
	line := r.lineOf[m.first]
	// free: does a unit that belongs to no number start at token t, and is it the one?
	free := func(t int) (any, own bool) {
		if unicode.IsDigit([]rune(r.tokens[t].key)[0]) || t > r.lines[r.lineOf[t]][0] && hasDigit(r.tokens[t-1].key) {
			return false, false
		}
		_, own = r.unitAt(t, units)
		return own || c.unitAnywhere(r, t), own
	}
	inColumn := c.dayAbove(r, f, m).by != nil
	for t := m.first - 1; t >= r.lines[line][0] && (inColumn || !numberStart(r.tokens[t].key)); t-- {
		if any, own := free(t); any {
			return t, own
		}
	}
	box := r.spanOf(m)
	for l := line - 1; l >= 0 && r.page(r.lines[l][0]) == r.page(m.first); l-- {
		at, own := -1, false
		for t := r.lines[l][0]; t <= r.lines[l][1]; t++ {
			if a, o := free(t); a && overlap(r.cellAround(t), box) > 0 {
				if at < 0 || o && !own {
					at = t
				}
				own = own || o
			}
		}
		if at >= 0 {
			return at, own
		}
	}
	return -1, false
}

// cellAround is the box around the cell of token t.
func (r *valueReading) cellAround(t int) Box {
	a, b := t, t
	for a > r.lines[r.lineOf[t]][0] && r.sameCell(a-1, a) {
		a--
	}
	for b < r.lines[r.lineOf[t]][1] && r.sameCell(b, b+1) {
		b++
	}
	return r.spanOf(match{a, b})
}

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
	details map[int][]rowDetail
	same    map[*valueReading]map[int]int // by line: the line of another reading that shows it, -1 for none
	looks   *valueReading                 // sameLooks
}

// place is where a value stands.
type place struct {
	runs   []match // with its unit; several if its cell goes on in the next line
	value  match   // the first of them without the unit
	letter bool    // the unit was read as a digit (unitAsDigit)
}

// rowDetail is a word in a line that says to which row of the entry the line belongs.
type rowDetail struct {
	row  int
	fact string // ID; "" for the own date of the row
	at   match
}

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
	row := 0
	for _, f := range e.Facts {
		c.rows = c.rows || f.Row > 0 && row > 0 && f.Row != row
		row = max(row, f.Row)
	}
	return c
}

func readingsOf(e Entry, d *document) *valueCheck {
	c := &valueCheck{entry: e}
	for _, r := range d.readings() {
		c.readings = append(c.readings, newValueReading(r.withOneSign()))
	}
	return c
}

func newValueReading(d *document) *valueReading {
	r := &valueReading{document: d, lineOf: make([]int, len(d.tokens)), places: map[string][]place{}, days: map[string][]match{}, units: map[int]bool{}}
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
	if !c.inRows(f) && f.Unit == nil && !hasLetter(value) && utf8.RuneCountInString(value) <= shortValueChars {
		return first, nil, MissValueShort // "30" stands on many pages
	}
	var from *valueReading
	var at place
	shown, yes, no := false, 0, 0
	for _, r := range c.readings {
		places, own := c.ownPlaces(r, f)
		shown = shown || len(places) > 0
		switch {
		case len(own) > 0:
			yes++
			if from == nil {
				from, at = r, own[0]
			}
		case slices.ContainsFunc(places, func(p place) bool { return len(c.rowsBeside(r, f, p)) > 0 }):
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
	case c.disagree(f, from, at) || at.letter && !c.letterHolds(f, from, at):
		return first, nil, MissReadings
	case !c.ownDayHolds(f):
		return first, nil, MissOwnDate
	}
	return from.document, at.runs, ""
}

// ownPlaces returns the places of the value in reading r, and those of them that are
// beside its row, the ones with its own date first.
func (c *valueCheck) ownPlaces(r *valueReading, f Fact) (places, own []place) {
	places = c.placesOf(r, f)
	if len(places) == 0 {
		places = c.unitAsDigit(r, f)
	}
	for _, p := range places {
		if c.besideItsRow(r, f, p) {
			own = append(own, p)
		}
	}
	if len(own) > 1 && !keepsDay(c.entry, f) {
		slices.SortStableFunc(own, func(a, b place) int {
			withA, _ := c.dayOf(r, f, a)
			withB, _ := c.dayOf(r, f, b)
			return boolRank(withB) - boolRank(withA)
		})
	}
	return places, own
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
				places = append(places, place{runs: []match{m}, value: m})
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
		case len(units) > 0 && !c.unitInHeading(r, runs[0], units):
			continue
		}
		places = append(places, p)
	}
	slices.SortStableFunc(places, func(a, b place) int { return a.value.first - b.value.first })
	return places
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

// unitInHeading: does the unit stand before the number in its line ("Puls (/min): 68")
// or above it in its column? The nearest unit there decides. One behind a number
// belongs to that number, and a number with anything behind it has no unit in the heading.
func (c *valueCheck) unitInHeading(r *valueReading, m match, units []string) bool {
	if n := m.last + 1; n < len(r.tokens) && r.sameCell(m.last, n) && !isFlag(r.tokens[n].key) {
		return false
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
	for t := m.first - 1; t >= r.lines[line][0] && !numberStart(r.tokens[t].key); t-- {
		if any, own := free(t); any {
			return own
		}
	}
	box := r.spanOf(m)
	for l := line - 1; l >= 0 && r.page(r.lines[l][0]) == r.page(m.first); l-- {
		any, own := false, false
		for t := r.lines[l][0]; t <= r.lines[l][1]; t++ {
			if a, o := free(t); a && overlap(r.cellAround(t), box) > 0 {
				any, own = true, own || o
			}
		}
		if any {
			return own
		}
	}
	return false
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

// besideItsRow: does the line of p show more of the value's own row than of any other?
// Rows with the same details, such as a medicine twice a day, count as one.
func (c *valueCheck) besideItsRow(r *valueReading, f Fact, p place) bool {
	if !c.inRows(f) {
		return true
	}
	beside := c.rowsBeside(r, f, p)
	for row, n := range beside {
		if row != f.Row && n >= beside[f.Row] && !c.sameDetails(row, f) {
			return false
		}
	}
	return beside[f.Row] > 0
}

// rowsBeside counts what the line of p shows of every row: its date and the values of
// its other fields.
func (c *valueCheck) rowsBeside(r *valueReading, f Fact, p place) map[int]int {
	if !c.inRows(f) {
		return nil
	}
	beside, counted := map[int]int{}, map[rowDetail]bool{}
	fields := map[string]string{}
	for _, o := range c.entry.Facts {
		fields[o.ID] = o.Field
	}
	count := func(r *valueReading, line int, not []match) {
		for _, x := range c.detailsOf(r)[line] {
			key := rowDetail{row: x.row, fact: x.fact}
			if counted[key] || x.fact != "" && (x.fact == f.ID || fields[x.fact] == f.Field) ||
				slices.ContainsFunc(not, func(m match) bool { return x.at.first <= m.last && x.at.last >= m.first }) {
				continue
			}
			counted[key] = true
			beside[x.row]++
		}
	}
	for _, m := range p.runs {
		count(r, r.lineOf[m.first], p.runs)
	}
	for _, o := range c.readings { // one can have read a word of this line that is lost in r
		if o == r {
			continue
		}
		if line, ok := r.sameLineIn(o, r.lineOf[p.value.first]); ok {
			count(o, line, nil)
		}
	}
	return beside
}

// detailsOf returns by line what reading r shows of the rows.
func (c *valueCheck) detailsOf(r *valueReading) map[int][]rowDetail {
	if r.details != nil {
		return r.details
	}
	r.details = map[int][]rowDetail{}
	add := func(x rowDetail) { r.details[r.lineOf[x.at.first]] = append(r.details[r.lineOf[x.at.first]], x) }
	for _, f := range c.entry.Facts {
		if f.Row == 0 {
			continue
		}
		if f.Date != nil {
			for _, m := range c.daysOf(r, *f.Date) {
				add(rowDetail{f.Row, "", m})
			}
		}
		for _, p := range c.placesOf(r, f) {
			for _, m := range p.runs {
				add(rowDetail{f.Row, f.ID, m})
			}
		}
	}
	return r.details
}

// sameDetails: do row and the row of f say the same in all other fields, and on the
// same day?
func (c *valueCheck) sameDetails(row int, f Fact) bool {
	list := func(row int) []string {
		var all []string
		for _, o := range c.entry.Facts {
			if o.Row == row && o.Field != f.Field {
				all = append(all, strings.Join([]string{o.Field, normalizeKey(o.Value), strOrEmpty(o.Unit)}, "|"))
			}
			if o.Row == row && o.Date != nil {
				all = append(all, *o.Date)
			}
		}
		slices.Sort(all)
		return slices.Compact(all)
	}
	return slices.Equal(list(row), list(f.Row))
}

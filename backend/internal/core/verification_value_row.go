package core

import (
	"slices"
	"strings"
)

// The row of a value with a field: which row of the entry does the printed line belong to?
// Its date says it, and the details beside the value.

// rowDetail is a word in a line that says to which row of the entry the line belongs.
type rowDetail struct {
	row  int
	fact string // ID; "" for the own date of the row
	at   match
}

// entryRow is a row of the entry.
type entryRow struct {
	days  []string          // its dates
	facts map[string]string // what its facts say (factKey), by ID
}

// beside is what the line of a value shows of one row of the entry.
type beside struct {
	day   bool            // one of its dates
	other map[string]bool // values of other fields than that of the asked value (factKey)
	same  map[string]bool // further values of this field
}

func (b beside) count() int { return boolRank(b.day) + len(b.other) }

// nothing: does the line show nothing of the row?
func (b beside) nothing() bool { return b.count()+len(b.same) == 0 }

// factKey: what two facts that say the same have in common.
func factKey(f Fact) string {
	return strings.Join([]string{f.Field, normalizeKey(f.Value), strOrEmpty(f.Unit)}, "|")
}

// rowsOf returns the rows of the entry.
func rowsOf(e Entry) map[int]*entryRow {
	rows := map[int]*entryRow{}
	for _, f := range e.Facts {
		if f.Row == 0 {
			continue
		}
		if rows[f.Row] == nil {
			rows[f.Row] = &entryRow{facts: map[string]string{}}
		}
		rows[f.Row].facts[f.ID] = factKey(f)
		if f.Date != nil && !slices.Contains(rows[f.Row].days, *f.Date) {
			rows[f.Row].days = append(rows[f.Row].days, *f.Date)
			slices.Sort(rows[f.Row].days)
		}
	}
	return rows
}

// claims: does the row have a value that says this (factKey)?
func (w *entryRow) claims(key string) bool {
	for _, o := range w.facts {
		if o == key {
			return true
		}
	}
	return false
}

// alone: does the row of f have nothing that the value could stand beside?
func (c *valueCheck) alone(f Fact) bool {
	return len(c.byRow[f.Row].facts) == 1 && (f.Date == nil || repeatsDocument(c.entry, f))
}

// rowVerdict is what a place of a value says about the row of the value.
type rowVerdict struct {
	own    bool  // it stands in its row
	shared []int // rows that it could belong to as well and that claim the same value
	others bool  // it stands in another row that does not claim it, or nobody can tell
}

// rowAt compares what the line of p shows of the row of f with every other row. A day that
// only the own row has decides. If not, the line has to show more of the own row; or as much,
// if it shows nothing that only the other row has, and nothing of the own row stands in
// another line of this day.
func (c *valueCheck) rowAt(r *valueReading, f Fact, p place) rowVerdict {
	if !c.inRows(f) {
		return rowVerdict{own: true}
	}
	seen := c.rowsBeside(r, f, p)
	own, row, key := seen[f.Row], c.byRow[f.Row], factKey(f)
	elsewhere := c.goesOnElsewhere(r, f, p, own)
	v := rowVerdict{own: !own.nothing() || c.alone(f)}
	any, theirs := own.count() > 0, false
	for id, o := range c.byRow {
		if id == f.Row {
			continue
		}
		other := seen[id]
		any = any || other.count() > 0
		switch {
		case own.day && !other.day && c.hasDay(o), own.count() > other.count():
		case !onlyOther(own, other, row, o) && !elsewhere:
			if o.claims(key) {
				v.shared = append(v.shared, id)
			}
		default:
			v.own = false
			theirs = theirs || o.claims(key)
		}
	}
	v.others = !v.own && !theirs && any
	return v
}

// hasDay: does the row have a date of its own, not only that of the document?
func (c *valueCheck) hasDay(w *entryRow) bool {
	return slices.ContainsFunc(w.days, func(day string) bool { return c.entry.DocumentDate == nil || day != *c.entry.DocumentDate })
}

// onlyOther: does the line show something of the other row that the own one does not say?
func onlyOther(own, other beside, row, o *entryRow) bool {
	if other.day && !(own.day && slices.Equal(row.days, o.days)) {
		return true
	}
	for key := range other.other {
		if !own.other[key] {
			return true
		}
	}
	return false
}

// goesOnElsewhere: does another line of the same day show a detail of the row of f that
// the line of p does not have? Then the value can have been put into the wrong row.
func (c *valueCheck) goesOnElsewhere(r *valueReading, f Fact, p place, own beside) bool {
	here, asked := r.rowLines(r.lineOf[p.value.first]), c.byRow[f.Row].facts[f.ID]
	for _, day := range c.detailsOf(r).days[f.Row] {
		if slices.Contains(here, day) {
			continue
		}
		for _, x := range c.detailsOf(r).lines[day] {
			if key := c.byRow[x.row].facts[x.fact]; x.row == f.Row && x.fact != "" && key != asked && !own.other[key] && !own.same[key] {
				return true
			}
		}
	}
	return false
}

// askedAt is a value (factKey) at a place.
type askedAt struct {
	key string
	at  match
}

// rowsBeside returns what the printed row of p shows of the rows of the entry.
func (c *valueCheck) rowsBeside(r *valueReading, f Fact, p place) map[int]beside {
	asked := c.byRow[f.Row].facts[f.ID]
	at := askedAt{asked, p.value}
	if seen, ok := r.beside[at]; ok {
		return seen // of another row that claims the same
	}
	seen := map[int]beside{}
	r.beside[at] = seen
	look := func(r *valueReading, line int, counts func(m match) bool) {
		for _, x := range c.detailsOf(r).lines[line] {
			if !counts(x.at) {
				continue
			}
			b, ok := seen[x.row]
			if !ok {
				b = beside{other: map[string]bool{}, same: map[string]bool{}}
			}
			switch key := c.byRow[x.row].facts[x.fact]; {
			case x.fact == "":
				b.day = true
			case !strings.HasPrefix(key, f.Field+"|"):
				b.other[key] = true
			case key != asked:
				b.same[key] = true
			}
			seen[x.row] = b
		}
	}
	for _, m := range p.runs {
		for _, line := range r.rowLines(r.lineOf[m.first]) {
			look(r, line, func(at match) bool {
				return !slices.ContainsFunc(p.runs, func(m match) bool { return at.first <= m.last && at.last >= m.first })
			})
			for _, o := range c.readings { // one can have read a word of this line that is lost in r
				if o == r {
					continue
				}
				in, ok := r.sameLineIn(o, line)
				if !ok {
					continue
				}
				// It can also have taken two lines for one: only what is as high counts.
				look(o, in, func(at match) bool { return r.asHigh(line, o.spanOf(at)) })
				for _, next := range o.rowLines(in) {
					if next != in {
						look(o, next, func(match) bool { return true })
					}
				}
			}
		}
	}
	return seen
}

// asHigh: does a word with this box stand in line l, by the word of the line that is nearest
// to it?
func (r *valueReading) asHigh(l int, box Box) bool {
	near := r.nearest(l, box)
	return min(near.Y+near.H, box.Y+box.H)-max(near.Y, box.Y) >= 0.5*min(near.H, box.H)
}

// nearest returns the box of the word of line l that is nearest to box in its column.
func (r *valueReading) nearest(l int, box Box) Box {
	var near Box
	far := 2.0 // wider than the page
	for t := r.lines[l][0]; t <= r.lines[l][1]; t++ {
		w := r.words[r.tokens[t].word].Box
		if d := max(w.X-box.X-box.W, box.X-w.X-w.W); d < far {
			near, far = w, d
		}
	}
	return near
}

// rowDetails is what a reading shows of the rows.
type rowDetails struct {
	lines map[int][]rowDetail // by line
	days  map[int][]int       // by row: the lines with a date of it
}

func (c *valueCheck) detailsOf(r *valueReading) *rowDetails {
	if r.details != nil {
		return r.details
	}
	r.details = &rowDetails{lines: map[int][]rowDetail{}, days: map[int][]int{}}
	add := func(x rowDetail) {
		line := r.lineOf[x.at.first]
		r.details.lines[line] = append(r.details.lines[line], x)
		if x.fact == "" && !slices.Contains(r.details.days[x.row], line) {
			r.details.days[x.row] = append(r.details.days[x.row], line)
		}
	}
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

package core

import "slices"

// A table can have a column per day: the days stand side by side above the values, as titles.
// Then the day of a value is the one above its own cell, and only that one.

// columnDay is the day above a value.
type columnDay struct {
	titleSigns
	titled bool          // days stand above it, one per column
	by     *valueReading // nil if nobody can tell which one is above its cell
	at     match
}

// is: is it this date?
func (x columnDay) is(c *valueCheck, date string) bool {
	return x.by != nil && slices.ContainsFunc(c.daysOf(x.by, date), func(m match) bool {
		return x.at.first <= m.first && m.last <= x.at.last
	})
}

// dayAbove returns the day above the value of f at m. Another reading can show one that is
// lost in r.
func (c *valueCheck) dayAbove(r *valueReading, f Fact, m match) columnDay {
	key := askedAt{f.Field, m}
	day, ok := r.above[key]
	if ok {
		return day
	}
	signs := titleSigns{far: true} // one reading can have misread a year
	for i, o := range append([]*valueReading{r}, c.readings...) {
		at, ok := m, true
		if o != r {
			at, ok = o.wordAtPlace(r.document, m)
		}
		if !ok || i > 0 && o == r {
			continue
		}
		above := c.columnDay(o, f, at)
		day.titled = day.titled || above.titled
		signs.columns, signs.head = signs.columns+above.columns, signs.head+above.head
		signs.far = signs.far && (!above.titled || above.far)
		if day.by == nil {
			day.by, day.at = above.by, above.at
		}
	}
	if signs.isHead() {
		day = columnDay{}
	}
	if r.above == nil {
		r.above = map[askedAt]columnDay{}
	}
	r.above[key] = day
	return day
}

// ownColumn: does one of the places of a value that is found by its name stand below the own
// date of the fact? titled: all of them stand below a line of days. Document by has them.
func (c *valueCheck) ownColumn(f Fact, by *document, all []match) (own, titled bool) {
	for _, m := range all {
		yes, no := 0, 0
		for _, r := range c.readings {
			if at, ok := r.wordAtPlace(by, m); ok {
				if day := c.dayAbove(r, f, at); day.is(c, *f.Date) {
					yes++
				} else if day.titled {
					no++
				}
			}
		}
		if yes > no || yes+no == 0 {
			return yes > no, yes > no
		}
	}
	return false, true
}

// wordAtPlace returns the word of reading r that stands where document o has m.
func (r *valueReading) wordAtPlace(o *document, m match) (match, bool) {
	box := o.words[o.tokens[m.first].word].Box
	for t := range r.tokens {
		if r.page(t) == o.page(m.first) && samePlace(r.words[r.tokens[t].word].Box, box) {
			return match{t, t}, true
		}
	}
	return match{}, false
}

// columnDay looks for the day in the nearest line above that has one.
func (c *valueCheck) columnDay(r *valueReading, f Fact, m match) columnDay {
	line := r.lineOf[m.first]
	if len(r.dates(line)) > 0 {
		return columnDay{}
	}
	l := line - 1
	for l >= 0 && len(r.dates(l)) == 0 {
		l--
	}
	if l < 0 {
		return columnDay{}
	}
	days, sideBySide := r.daysIn(l)
	if !sideBySide && !c.cellsBelow(r, f, m, days) || c.textIn(r, l) {
		return columnDay{}
	}
	signs := c.signsBelow(r, l, days)
	signs.head += boolRank(r.textBelow(l, line, days))
	for _, box := range []Box{r.cellAround(m.first), r.spanOf(m)} { // narrow columns can look like one cell
		var above []match
		for _, day := range days {
			if r.isAbove(day, box, line) {
				above = append(above, day)
			}
		}
		if len(above) == 1 {
			return columnDay{signs, true, r, above[0]}
		}
	}
	return columnDay{titleSigns: signs, titled: true}
}

// isAbove: does the title at m stand above this box of line l? On a tilted page a column
// runs as far to the side as its lines do downwards.
func (r *valueReading) isAbove(m match, box Box, l int) bool {
	const sides = 2 // of a page, height by width, squared: the boxes are shares of both
	title := r.spanOf(m)
	title.X -= sides * r.slopeAt(l) * (box.Y - title.Y)
	return overlap(title, box) > 0
}

// daysIn returns the dates of line l, with weekday and year. sideBySide: two of them have
// nothing between them. Not so "Abnahme: 12.01.2026 Befund:
// 14.01.2026" and "12.01.2026 bis 14.01.2026".
func (r *valueReading) daysIn(l int) (days []match, sideBySide bool) {
	first, last := r.lines[l][0], r.lines[l][1]
	for _, t := range r.dates(l) {
		day := match{t, t}
		for day.first > first && (isWeekday(r.tokens[day.first-1].key) || dayNumber.MatchString(r.tokens[day.first-1].key)) {
			day.first--
		}
		if day.last < last && r.yearBehind(day) {
			day.last++
		}
		sideBySide = sideBySide || len(days) > 0 && days[len(days)-1].last+1 >= day.first
		days = append(days, day)
	}
	return days, sideBySide
}

// textIn: does line l show a text of the entry? Then it is a row with two dates, such as
// from and until, and no title.
func (c *valueCheck) textIn(r *valueReading, l int) bool {
	return slices.ContainsFunc(c.entry.Facts, func(f Fact) bool {
		value := normalizeKey(f.Value)
		for t := r.lines[l][0]; t <= r.lines[l][1] && isText(value); t++ {
			if _, ok := r.matchAt(t, value); ok {
				return true
			}
		}
		return false
	})
}

// cellsBelow: do several cells like that of the value at m stand in its line, and one of
// them below each of the days, which fill their cells? Then these are titles too, and one of
// them was not read.
func (c *valueCheck) cellsBelow(r *valueReading, f Fact, m match, days []match) bool {
	line := r.lineOf[m.first]
	var like []match
	for _, cell := range r.cells(line) {
		if cell.first <= m.first && m.first <= cell.last || c.cellLike(r, f, m, cell) {
			like = append(like, cell)
		}
	}
	return len(like) > 1 && !slices.ContainsFunc(days, func(day match) bool {
		return day.first > 0 && r.sameCell(day.first-1, day.first) || day.last+1 < len(r.tokens) && r.sameCell(day.last, day.last+1) ||
			!slices.ContainsFunc(like, func(cell match) bool { return r.isAbove(day, r.spanOf(cell), line) })
	})
}

// cellLike: does the cell have a number of the same form as the value of f at m, or another
// text of the same field?
func (c *valueCheck) cellLike(r *valueReading, f Fact, m, cell match) bool {
	if value := r.tokens[m.first].key; numberStart(value) {
		return form(r.tokens[cell.first].key) == form(value)
	}
	return slices.ContainsFunc(c.entry.Facts, func(o Fact) bool {
		return o.Field == f.Field && slices.ContainsFunc(r.find(normalizeKey(o.Value)), func(m match) bool {
			return cell.first <= m.first && m.last <= cell.last
		})
	})
}

// form: 140/90 and 98/60 have the same one.
func form(number string) string { return digitRuns.ReplaceAllString(number, "0") }

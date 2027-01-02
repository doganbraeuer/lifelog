package core

import (
	"regexp"
	"slices"
	"strconv"
	"strings"
	"unicode"
)

// Many reports print their dates side by side at the top, as a small table: date of birth, of
// the collection, of the report. That looks like the titles of columns. What stands below
// tells them apart: in a table with a column per day it is values of one form or one field, in
// several of the columns. Below a head it is a value beside its unit or its reference, the
// details of one row side by side, or a running text.

// titleSigns is what the lines below a line of days say about it.
type titleSigns struct {
	columns int  // so many have like values below two of the days
	head    int  // so many have below the days what belongs to a value of another column, or a text
	far     bool // the days lie too many years apart for columns
}

// isHead: are the days no titles of columns? A single misread reference can look like a second
// value, so the lines are counted. If they do not say it clearly, the days are titles.
func (s titleSigns) isHead() bool { return s.head > 2*s.columns || s.far && s.head >= s.columns }

// titlePiece is a cell of a line below the days.
type titlePiece struct {
	match
	day    int    // the number of the day above it, -1 if there is none
	titled bool   // something else than a day stands above it
	form   string // of its number, "" if it does not begin with one
	unit   string // behind that number
	facts  []Fact // that it says
}

// signsBelow looks at the lines between line l, which has the days, and the next one with a date.
func (c *valueCheck) signsBelow(r *valueReading, l int, days []match) titleSigns {
	signs, ok := r.signs[l]
	if ok {
		return signs
	}
	signs.far = r.farApart(days)
	for k := l + 1; k < len(r.lines) && len(r.dates(k)) == 0; k++ {
		pieces := c.piecesBelow(r, l, k, days)
		like, head := false, c.acrossColumns(r, l, k)
		for i, a := range pieces {
			for _, b := range pieces[i+1:] {
				like = like || a.day >= 0 && b.day >= 0 && a.day != b.day && a.like(b)
				head = head || i > 0 && !a.titled && !b.titled && a.day != b.day && a.otherDetail(b)
			}
			among := r.isAbove(match{days[0].first, days[len(days)-1].last}, r.spanOf(a.match), k)
			head = head || among && !a.titled && c.belongsOutside(r, a, pieces)
		}
		if like {
			signs.columns++
		} else if head {
			signs.head++
		}
	}
	if r.signs == nil {
		r.signs = map[int]titleSigns{}
	}
	r.signs[l] = signs
	return signs
}

func (c *valueCheck) piecesBelow(r *valueReading, l, k int, days []match) []titlePiece {
	var pieces []titlePiece
	for _, cell := range r.cells(k) {
		p := titlePiece{match: cell, day: -1}
		for _, title := range r.cells(l) {
			if !r.isAbove(title, r.spanOf(cell), k) {
				continue
			}
			if day := slices.IndexFunc(days, func(d match) bool { return d.first <= title.last && title.first <= d.last }); day < 0 {
				p.titled = true
			} else {
				p.day = day
			}
		}
		p.form, p.unit = c.formOf(r, cell)
		p.facts = c.factsIn(r, cell, p.form)
		pieces = append(pieces, p)
	}
	return pieces
}

var oneNumber = regexp.MustCompile(`\d+(\.\d+)?`)

// formOf returns the form of the number at the beginning of m, and the unit behind it: 0/0 for
// 140/90, 0 for 81.2, 0-0 for a range.
func (c *valueCheck) formOf(r *valueReading, m match) (form, unit string) {
	var text strings.Builder
	t := m.first
	for ; t <= m.last && !hasLetter(r.tokens[t].key); t++ {
		text.WriteString(r.tokens[t].key)
	}
	if t <= m.last {
		i := strings.IndexFunc(r.tokens[t].key, unicode.IsLetter)
		text.WriteString(r.tokens[t].key[:i])
		unit = r.tokens[t].key[i:]
	}
	number := strings.TrimRightFunc(text.String(), func(r rune) bool { return !unicode.IsDigit(r) })
	if !numberStart(number) {
		return "", ""
	}
	return oneNumber.ReplaceAllString(number, "0"), unit
}

// factsIn returns the facts that m says. Its number has this form (formOf).
func (c *valueCheck) factsIn(r *valueReading, m match, form string) []Fact {
	var facts []Fact
	for _, f := range c.entry.Facts {
		value := normalizeKey(f.Value)
		if value == "" {
			continue
		}
		if !isText(value) && oneNumber.ReplaceAllString(value, "0") != form {
			continue // 17 in "17 - 43"
		}
		for t := m.first; t <= m.last; t++ {
			_, ok := r.matchAt(t, value)
			if !ok && f.Unit != nil {
				_, ok = r.matchAt(t, value+normalizeKey(*f.Unit)) // "500mg"
			}
			if ok {
				facts = append(facts, f)
				break
			}
		}
	}
	return facts
}

// acrossColumns: does a single text of the entry in line k run below two cells of line l?
func (c *valueCheck) acrossColumns(r *valueReading, l, k int) bool {
	return slices.ContainsFunc(c.entry.Facts, func(f Fact) bool {
		value := normalizeKey(f.Value)
		for t := r.lines[k][0]; t <= r.lines[k][1] && isText(value); t++ {
			if m, ok := r.matchAt(t, value); ok && r.cellsAbove(m, l, k) > 1 {
				return true
			}
		}
		return false
	})
}

// cellsAbove counts the cells of line l that stand above m, which is in line k.
func (r *valueReading) cellsAbove(m match, l, k int) int {
	n := 0
	for _, cell := range r.cells(l) {
		n += boolRank(r.isAbove(cell, r.spanOf(m), k))
	}
	return n
}

// like: do both have a value of one field, or numbers of one form and with the same unit?
func (p titlePiece) like(o titlePiece) bool {
	for _, a := range p.facts {
		if slices.ContainsFunc(o.facts, func(b Fact) bool { return a.Field != "" && a.Field == b.Field }) {
			return true
		}
	}
	if p.form == "" || p.form != o.form {
		return false
	}
	if len(p.facts) > 0 && len(o.facts) > 0 {
		return p.unit == o.unit
	}
	return (p.unit == "") == (o.unit == "") // a unit can be misread
}

// otherDetail: do they say values of different fields? Where every day has a column, these
// stand below each other.
func (p titlePiece) otherDetail(o titlePiece) bool {
	return slices.ContainsFunc(p.facts, func(a Fact) bool {
		return slices.ContainsFunc(o.facts, func(b Fact) bool { return a.Field != b.Field })
	})
}

// belongsOutside: is p the unit, the reference or the name of a value that stands in the same
// line, but not below the day of p?
func (c *valueCheck) belongsOutside(r *valueReading, p titlePiece, line []titlePiece) bool {
	for _, v := range line {
		if v.form == "" || v.match == p.match || v.day == p.day && v.day >= 0 {
			continue
		}
		if p.first == p.last && c.unitAnywhere(r, p.first) {
			return true // "139 | mmol/l"
		}
		for _, f := range v.facts {
			if f.Field != "" {
				continue
			}
			if _, name := r.matchAt(p.first, normalizeKey(f.Name)); name || p.form == "0-0" || isBound(r.tokens[p.first].key) {
				return true
			}
		}
	}
	return false
}

// labelled: does a title of its own stand above every day? A weekday is none.
func (r *valueReading) labelled(l int, days []match) bool {
	title := func(m match) bool {
		return slices.ContainsFunc(r.tokens[m.first:m.last+1], func(t token) bool { return hasLetter(t.key) }) &&
			!slices.ContainsFunc(r.tokens[m.first:m.last+1], func(t token) bool { return hasDigit(t.key) || isWeekday(t.key) })
	}
	for i, day := range days {
		if l == 0 || !slices.ContainsFunc(r.cells(l-1), func(cell match) bool {
			return title(cell) && r.isAbove(cell, r.spanOf(day), l) && !slices.ContainsFunc(days, func(d match) bool {
				return d != days[i] && r.isAbove(cell, r.spanOf(d), l)
			})
		}) {
			return false
		}
	}
	return true
}

// textBelow: does a running text stand below labelled days in line l, down to the line of a
// value? Then the table of these days, if it is one, has ended.
func (r *valueReading) textBelow(l, line int, days []match) bool {
	if !r.labelled(l, days) {
		return false
	}
	for k := l + 1; k <= line; k++ {
		first, words := r.cells(k)[0], 0
		for _, t := range r.tokens[first.first : first.last+1] {
			words += boolRank(isText(t.key))
		}
		if words >= 3 && r.cellsAbove(first, l, k) > 1 {
			return true
		}
	}
	return false
}

// farYears: the columns of a table are never so far apart. A date of birth is.
const farYears = 20

var fullYear = regexp.MustCompile(`(?:19|20)\d\d`)

// farApart: does one of the days lie so many years from all others? Not if only one digit of
// the year tells them apart: 2006 is a misread 2026.
func (r *valueReading) farApart(days []match) bool {
	var years []string
	for _, day := range days {
		for t := day.first; t <= day.last; t++ {
			if year := fullYear.FindString(r.printedAt(t)); year != "" {
				years = append(years, year)
			}
		}
	}
	far := func(a, b string) bool {
		digits := 0
		for i := range a {
			digits += boolRank(a[i] != b[i])
		}
		x, _ := strconv.Atoi(a)
		y, _ := strconv.Atoi(b)
		return digits > 1 && max(x-y, y-x) >= farYears
	}
	for i, year := range years {
		others := slices.Delete(slices.Clone(years), i, i+1)
		if len(others) > 0 && !slices.ContainsFunc(others, func(o string) bool { return !far(year, o) }) {
			return true
		}
	}
	return false
}

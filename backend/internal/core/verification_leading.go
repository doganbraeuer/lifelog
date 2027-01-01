package core

import (
	"slices"
	"unicode"
)

// Some documents print the reference before the result: "12,0-16,0  g/dl  13,8".
// One row does not tell this from a usual one whose result the OCR lost, with an
// older value behind the range. The rows of the table and its heading together do.

// minLeadingRows: with fewer such rows nobody can tell.
const minLeadingRows = 3

// leadingColumn is a column of references that stands before the results: the box
// of all of them on a page.
type leadingColumn struct {
	page int
	box  Box
	// names: the names of its rows. What stands between them and box speaks against
	// the column.
	names Box
}

// tableRow is what a row says about the order of the columns.
type tableRow struct {
	page      int
	cells     []tableCell
	reference int  // the cell that begins with a range or a bound, -1: none
	bound     bool // it is a bound ("<4")
	box       Box  // of the reference, or of the row if it has none
	leads     bool // name, reference, at most units or marks, one number
	counts    bool // it leads with a range, and the number is no bound: that could be a reference too
}

type tableCell struct {
	box     Box
	digits  bool
	content bool // more than a single letter or a sign
	number  bool // one number that is no range and no bound
}

// leadingColumns returns the columns of references that stand before the results,
// for all readings of a file together. At least minLeadingRows rows of one reading
// have the range right behind the name and one number behind it, and in no reading
// does anything stand between the names and the column, from the heading of the
// table to its last row. A result that only one reading shows there is enough.
func leadingColumns(readings []*document) []leadingColumn {
	var rows []tableRow
	tables := make([][]tableRow, len(readings))
	for i, r := range readings {
		tables[i] = r.tableRows()
		rows = append(rows, tables[i]...)
	}
	var columns, leading []leadingColumn
	for _, row := range rows {
		if row.reference > 0 && !row.bound {
			columns = joinColumn(columns, leadingColumn{page: row.page, box: row.box})
		}
	}
	for _, c := range columns {
		if !slices.ContainsFunc(tables, c.leads) {
			continue
		}
		c.complete(rows)
		if !slices.ContainsFunc(tables, c.contradictedBy) {
			leading = append(leading, c)
		}
	}
	return leading
}

// joinColumn: ranges below each other are one column.
func joinColumn(columns []leadingColumn, c leadingColumn) []leadingColumn {
	return append(slices.DeleteFunc(columns, func(o leadingColumn) bool {
		if o.page != c.page || !overlapX(o.box, c.box) {
			return false
		}
		c.box = c.box.union(o.box)
		return true
	}), c)
}

func overlapX(a, b Box) bool { return a.X < b.X+b.W && b.X < a.X+a.W }

// complete adds the bounds right above and below the ranges, and finds the names.
func (c *leadingColumn) complete(rows []tableRow) {
	for grown := true; grown; {
		grown = false
		for _, row := range rows {
			if row.bound && c.has(row) {
				box := c.box.union(row.box)
				grown, c.box = grown || box != c.box, box
			}
		}
	}
	found := false
	for _, row := range rows {
		if row.leads && c.has(row) {
			if !found {
				c.names, found = row.cells[0].box, true
			}
			c.names = c.names.union(row.cells[0].box)
		}
	}
}

// has: does the row have its reference in this column, or right above or below it?
func (c leadingColumn) has(row tableRow) bool {
	if row.page != c.page || row.reference < 1 || !overlapX(row.box, c.box) {
		return false
	}
	near := 2 * row.box.H
	return row.box.Y <= c.box.Y+c.box.H+near && row.box.Y+row.box.H >= c.box.Y-near
}

func (c leadingColumn) leads(table []tableRow) bool {
	n := 0
	for _, row := range table {
		if c.has(row) && row.counts {
			n++
		}
	}
	return n >= minLeadingRows
}

// contradictedBy: something stands between the names and the column, or the column
// is one of results in which some are ranges ("3-5").
func (c leadingColumn) contradictedBy(table []tableRow) bool {
	first, last := -1, -1
	references := 0
	for i, row := range table {
		if c.has(row) {
			if references++; first < 0 {
				first = i
			}
			last = i
		}
	}
	if first < 0 {
		return false
	}
	if slices.ContainsFunc(table[first:last+1], func(row tableRow) bool { return row.page == c.page && c.between(row) }) {
		return true
	}
	next := func(a, b tableRow) bool { return a.page == b.page && b.box.Y <= a.box.Y+a.box.H+2*b.box.H }
	from, to := first, last
	for from > 0 && next(table[from-1], table[from]) {
		from--
	}
	for to+1 < len(table) && next(table[to], table[to+1]) {
		to++
	}
	numbers := 0
	for _, row := range table[from : to+1] {
		if slices.ContainsFunc(row.cells, func(cell tableCell) bool { return cell.number && overlapX(cell.box, c.box) }) {
			numbers++
		}
	}
	return numbers > references || c.headingContradicts(table[:first])
}

// between: does something stand between the names and the column?
func (c leadingColumn) between(row tableRow) bool {
	for i, cell := range row.cells {
		switch {
		case row.reference >= 0 && c.has(row):
			if i > 0 && i < row.reference && cell.content {
				return true
			}
		case cell.content && cell.box.X >= c.names.X+c.names.W && cell.box.X+cell.box.W <= c.box.X:
			return true
		}
	}
	return false
}

// headingContradicts looks upwards from the first reference for the heading of the
// table: the first row with words above the column or between it and the names.
// Titles of sections and rows with a date can stand in between; another table ends
// the search. A heading can have several lines.
func (c leadingColumn) headingContradicts(above []tableRow) bool {
	heading := Box{}
	for _, row := range slices.Backward(above) {
		if row.page != c.page || row.reference >= 0 ||
			heading.H > 0 && row.box.Y+row.box.H < heading.Y-heading.H {
			return false
		}
		isHeading := slices.ContainsFunc(row.cells, func(cell tableCell) bool {
			return cell.content && !cell.digits && cell.box.X >= c.names.X+c.names.W && cell.box.X < c.box.X+c.box.W
		})
		if !isHeading && heading.H == 0 {
			continue
		}
		if c.between(row) {
			return true
		}
		if isHeading {
			heading = row.box
		}
	}
	return false
}

// tableRows reads the rows of the document one by one.
func (d *document) tableRows() []tableRow {
	var rows []tableRow
	for first := 0; first < len(d.tokens); {
		last := first
		for last+1 < len(d.tokens) && d.tokensOnSameLine(first, last+1) {
			last++
		}
		rows = append(rows, d.tableRow(first, last))
		first = last + 1
	}
	return rows
}

func (d *document) tableRow(first, last int) tableRow {
	row := tableRow{page: d.words[d.tokens[first].word].Page, reference: -1, box: d.boxOf(first, last)}
	at, end := d.referenceIn(first+1, last)
	for from := first; from <= last; {
		to := from
		for to < last && to+1 != at && d.sameCell(to, to+1) {
			to++
		}
		if from == at {
			row.reference = len(row.cells)
		}
		cell := tableCell{box: d.boxOf(from, to)}
		numbers := 0
		for t := from; t <= to; t++ {
			key := d.tokens[t].key
			cell.digits = cell.digits || hasDigit(key)
			cell.content = cell.content || hasDigit(key) || isMark(key) || len([]rune(key)) > 1 && hasLetter(key)
			if numberStart(key) {
				numbers++
			}
		}
		cell.number = numbers == 1 && from != at && !isBound(d.tokens[from].key)
		row.cells = append(row.cells, cell)
		from = to + 1
	}
	if at < 0 {
		return row
	}
	name := false
	for t := first; t < at && t <= last; t++ {
		name = name || hasLetter(d.tokens[t].key)
	}
	result, one := d.onlyNumber(end+1, last, nil, true)
	row.bound = isBound(d.tokens[at].key)
	row.leads = name && one && row.reference == 1
	row.counts = row.leads && !row.bound && !isBound(d.tokens[result.first].key)
	if row.bound && !row.leads {
		row.reference = -1 // "CRP <5 mg/l" is a result
		return row
	}
	row.box = d.boxOf(at, end)
	return row
}

// referenceIn returns the first range of the row, or its first bound if it has no
// range; -1 if it has neither.
func (d *document) referenceIn(first, last int) (at, end int) {
	at, end = -1, -1
	for t := first; t <= last; t++ {
		key := d.tokens[t].key
		if isBound(key) {
			if at < 0 {
				if at, end = t, t; isComparison(key) && t < last {
					end++
				}
			}
			continue
		}
		if d.rangeStarts(t, nil) {
			return t, d.rangeEnd(t)
		}
	}
	return at, end
}

// rangeEnd: the last token of the range at token k (rangeStarts).
func (d *document) rangeEnd(k int) int {
	if isRangeToken(d.tokens[k].key) {
		return k
	}
	return d.wholeNumber(d.wholeNumber(k, nil)+2, nil)
}

func (d *document) boxOf(first, last int) Box {
	b := d.words[d.tokens[first].word].Box
	for t := first + 1; t <= last; t++ {
		b = b.union(d.words[d.tokens[t].word].Box)
	}
	return b
}

// onlyNumber returns the number in the tokens from first to last if there is
// exactly one. Before it only the units of the fact, known ones and marks of the lab
// can stand, with anyWord also other words.
func (d *document) onlyNumber(first, last int, units []string, anyWord bool) (r rowResult, ok bool) {
	for t := first; t <= last; t++ {
		if u, own := d.matchAnyAt(t, units); own && d.tokensOnSameLine(t, u.last) {
			t = u.last
			continue
		}
		if d.knownUnitAt(t) || isLetterFlag(d.tokens[t].key) {
			continue
		}
		at := t
		if isComparison(d.tokens[t].key) && t < last {
			at++
		}
		switch number := numberStart(d.tokens[at].key); {
		case number && (ok || d.rangeStarts(at, units)):
			return rowResult{}, false
		case number:
			r, ok = d.numberResult(t, at, units), true
			if t = r.last; t < last && d.sameCell(t, t+1) && d.isWord(t+1, units) && !d.knownUnitAt(t+1) {
				return rowResult{}, false // "20 Stück": the word belongs to the number
			}
		case !ok && !anyWord:
			return rowResult{}, false
		}
	}
	return r, ok
}

// leadingColumnAt: the column of references before the results in which the word stands,
// -1 if in none.
func (d *document) leadingColumnAt(at OCRWord) int {
	return slices.IndexFunc(d.leading, func(c leadingColumn) bool {
		return at.Page == c.page && overlapX(at.Box, c.box) && at.Box.Y <= c.box.Y+c.box.H && at.Box.Y+at.Box.H >= c.box.Y
	})
}

// leadingResult: does token k right behind a name stand in a column of references
// that stands before the results? Then the result is the one number behind it, or
// none.
func (d *document) leadingResult(k int, units []string) (r rowResult, leading bool) {
	at := d.words[d.tokens[k].word]
	if key := d.tokens[k].key; !isBound(key) && !unicode.IsDigit([]rune(key)[0]) {
		return rowResult{}, false
	}
	i := d.leadingColumnAt(at)
	if i < 0 {
		return rowResult{}, false
	}
	last := k
	for last+1 < len(d.tokens) && d.tokensOnSameLine(k, last+1) {
		last++
	}
	column := d.leading[i].box
	for ; k <= last; k++ { // also a range that was read without its dash
		b := d.words[d.tokens[k].word].Box
		if middle := b.X + b.W/2; middle < column.X || middle > column.X+column.W {
			break
		}
	}
	r, _ = d.onlyNumber(k, last, units, false)
	return r, true
}

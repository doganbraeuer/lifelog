package core

import (
	"math"
	"regexp"
	"slices"
	"strings"
)

// A list with a day per row and free text beside it prints the day only in the first line of
// a long text. Where the print shows that a line goes on with the text above, both are one row.

// rowLines returns the lines of the printed row of line l, l among them.
func (r *valueReading) rowLines(l int) []int {
	if r.rowOf == nil {
		r.rowOf = make([]int, len(r.lines))
		for k := range r.lines {
			r.rowOf[k] = k
			if k > 0 && r.goesOn(k, r.rowOf[k-1]) {
				r.rowOf[k] = r.rowOf[k-1]
			}
		}
	}
	first := r.rowOf[l]
	last := first
	for last+1 < len(r.lines) && r.rowOf[last+1] == first {
		last++
	}
	lines := make([]int, 0, last-first+1)
	for k := first; k <= last; k++ {
		lines = append(lines, k)
	}
	return lines
}

// twoRows: did the reading put two printed rows into line l? Then words stand above each
// other in it.
func (r *valueReading) twoRows(l int) bool {
	for t := r.lines[l][0]; t <= r.lines[l][1]; t++ {
		a := r.words[r.tokens[t].word].Box
		for n := t + 1; n <= r.lines[l][1]; n++ {
			if b := r.words[r.tokens[n].word].Box; r.tokens[t].word != r.tokens[n].word && overlap(a, b) > min(a.W, b.W)/2 {
				return true
			}
		}
	}
	return false
}

// closeLines: the lines of one text are at most this far apart, as a share of the next rows.
const closeLines = 0.93

// goesOn: does line l go on with the row that begins with line first and its day? It can
// also be a row whose day no reading shows. So three things have to hold: below the day
// stands nothing, the first word would not have fitted into the line above, and the line is
// closer to the one above than the rows are to each other.
func (r *valueReading) goesOn(l, first int) bool {
	if r.page(r.lines[l][0]) != r.page(r.lines[first][0]) || r.dayEnd(l) >= 0 {
		return false
	}
	end := r.dayEnd(first)
	if end < 0 {
		return false
	}
	rows := r.rowStep(l, first)
	return r.step(l) < closeLines*rows && r.wrapped(l, first) && !(l-1 == first && r.twoRows(first))
}

// yearInside: a date with its year, behind which no other one can stand.
var yearInside = regexp.MustCompile(`\d\d[./-]\d{1,2}[./-]\d\d`)

// dayEnd returns the last token of the first date in line l, -1 if it has none.
func (r *valueReading) dayEnd(l int) int {
	if dates := r.dates(l); len(dates) > 0 {
		t := dates[0]
		if t < r.lines[l][1] && !yearInside.MatchString(r.printedAt(t)) && r.yearBehind(match{t, t}) {
			t++
		}
		return t
	}
	return -1
}

// step is how far line l stands below the line above it, along the slope of the lines: the
// middle distance of all their words, because a box can reach too far down, into a ruled line.
func (r *valueReading) step(l int) float64 {
	on, above := r.footing(l), r.footing(l-1)
	slope := slopeOf(above)
	if len(on) > 0 && (len(above) < 2 || on[len(on)-1].X-on[0].X > above[len(above)-1].X-above[0].X) {
		slope = slopeOf(on)
	}
	var steps []float64
	for _, w := range on {
		for _, a := range above {
			steps = append(steps, w.Y-a.Y-slope*(w.X-a.X))
		}
	}
	slices.Sort(steps)
	return steps[len(steps)/2]
}

// footing returns where the words of line l stand on it: their middle and lower edge. Only
// of those without a part below the line, if there are any.
func (r *valueReading) footing(l int) []Box {
	const below = "gjpqyµ,;()[]{}|/Qß"
	var on, all []Box
	for t := r.lines[l][0]; t <= r.lines[l][1]; t++ {
		w := r.words[r.tokens[t].word]
		foot := Box{X: w.Box.X + w.Box.W/2, Y: w.Box.Y + w.Box.H}
		all = append(all, foot)
		if !strings.ContainsAny(w.Text, below) && strings.ContainsFunc(w.Text, isWordRune) {
			on = append(on, foot)
		}
	}
	if len(on) == 0 {
		return all
	}
	return on
}

// slopeOf is the middle slope between the words of one line, 0 for a single one.
func slopeOf(line []Box) float64 {
	var slopes []float64
	for i, a := range line {
		for _, b := range line[i+1:] {
			if b.X-a.X > longLine {
				slopes = append(slopes, (b.Y-a.Y)/(b.X-a.X))
			}
		}
	}
	if len(slopes) == 0 {
		return 0
	}
	slices.Sort(slopes)
	return slopes[len(slopes)/2]
}

// rowStep is the distance between two rows next to line l: the smaller one of the nearest
// above and below it, 0 if the page has no other row. A row begins with a day.
func (r *valueReading) rowStep(l, first int) float64 {
	nearest := math.Inf(1)
	isRow := func(k int) bool {
		return k > 0 && r.page(r.lines[k-1][0]) == r.page(r.lines[l][0]) && r.page(r.lines[k][0]) == r.page(r.lines[l][0]) && r.dayEnd(k) >= 0
	}
	for k := l + 1; k < len(r.lines) && r.page(r.lines[k][0]) == r.page(r.lines[l][0]); k++ {
		if isRow(k) {
			nearest = r.step(k)
			break
		}
	}
	for k := first; k > 0; k-- {
		if isRow(k) && r.dayEnd(k-1) >= 0 {
			nearest = min(nearest, r.step(k))
			break
		}
	}
	if math.IsInf(nearest, 1) {
		return 0
	}
	return nearest
}

// wrapped: does every cell of line l stand below one of the line above, behind the day of
// line first, and would its first word not have fitted there?
func (r *valueReading) wrapped(l, first int) bool {
	above := r.cells(l - 1)
	for _, cell := range r.cells(l) {
		box := r.words[r.tokens[cell.first].word].Box
		char := r.charWidth(cell)
		i := slices.IndexFunc(above, func(m match) bool {
			return m.first > r.dayEnd(first) && math.Abs(r.spanOf(m).X-box.X) < 1.5*char
		})
		if i < 0 {
			return false
		}
		over := r.spanOf(above[i])
		if over.X+over.W+char+box.W <= r.columnEnd(r.page(cell.first), over.X, char) {
			return false
		}
	}
	return true
}

// columnEnd: how far to the right does a text go that begins at x on this page?
func (r *valueReading) columnEnd(page int, x, char float64) float64 {
	end := 0.0
	for l := range r.lines {
		if r.page(r.lines[l][0]) != page {
			continue
		}
		for _, cell := range r.cells(l) {
			if b := r.spanOf(cell); math.Abs(b.X-x) < 1.5*char {
				end = max(end, b.X+b.W)
			}
		}
	}
	return end
}

// cells returns the cells of line l. Behind a day begins a new one, however near it is.
func (r *valueReading) cells(l int) []match {
	if r.cellsOf == nil {
		r.cellsOf = map[int][]match{}
	}
	cells, ok := r.cellsOf[l]
	if ok {
		return cells
	}
	day := r.dayEnd(l)
	for t := r.lines[l][0]; t <= r.lines[l][1]; t++ {
		if len(cells) == 0 || t == day+1 || !r.sameCell(t-1, t) {
			cells = append(cells, match{t, t})
		}
		cells[len(cells)-1].last = t
	}
	r.cellsOf[l] = cells
	return cells
}

// charWidth is the mean width of a character in the words of m.
func (r *valueReading) charWidth(m match) float64 {
	width, chars := 0.0, 0
	for t := m.first; t <= m.last; t++ {
		w := r.words[r.tokens[t].word]
		width += w.Box.W
		chars += len([]rune(w.Text))
	}
	return width / float64(chars)
}

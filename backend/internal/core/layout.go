package core

import (
	"cmp"
	"math"
	"slices"
)

// Rows: when two lines are one visual row.
const (
	// rowMinOverlap: the lines overlap vertically by at least this share of
	// the lower one's height.
	rowMinOverlap = 0.5
	// rowMinHeightRatio: the lower line is at least this share of the
	// higher one's height. Keeps a tall box (e.g. two rows read as one)
	// from joining two real rows.
	rowMinHeightRatio = 0.5
	// longLine: a line shows the tilt of its page if its first and its last
	// word are at least this share of the page width apart.
	longLine = 0.1
	// minLongLines: with fewer long lines the tilt of a page is not known.
	minLongLines = 3
)

// arrangeRows puts the words of a file into visual rows: reading order is
// row by row from top to bottom, within a row from left to right, and Line
// is the row number.
//
// Why: pdftotext and Tesseract often read a table column by column. Then
// "Hämoglobin", "14,2" and "g/dl" are three lines of their own, and the rule
// "the unit follows the value in the same line" never holds. What a reader
// sees as one line is decided here from the positions instead.
//
// The lines of the program are kept as units (they follow the baseline,
// also in a slightly tilted photo). Two lines on the same page join one row
// if they overlap vertically (rowMinOverlap) and have a similar height
// (rowMinHeightRatio). Joining is transitive, so the cells of a slightly
// tilted table row join through their neighbours.
//
// On a tilted photo the box of a long line reaches into the rows above and
// below. So on a page read by OCR the lines are compared as if the page stood
// straight: moved by the median slope of its long lines (pageTilt). Only for
// the comparison: the boxes of the words stay as they are.
//
// Words of a text import (Page 0) are returned unchanged. The input is not
// changed.
func arrangeRows(words []OCRWord) []OCRWord {
	type lineKey struct{ page, line int }
	type line struct {
		key   lineKey
		box   Box
		words []OCRWord
	}

	var lines []*line
	byKey := map[lineKey]*line{}
	for _, w := range words {
		if w.Page == 0 {
			return words
		}
		k := lineKey{w.Page, w.Line}
		l, ok := byKey[k]
		if !ok {
			l = &line{key: k}
			byKey[k] = l
			lines = append(lines, l)
		}
		l.words = append(l.words, w)
	}
	slopes := map[int][]float64{} // per page, of its long lines
	for _, l := range lines {
		a, b := l.words[0].Box, l.words[len(l.words)-1].Box
		if dx := b.X + b.W/2 - a.X - a.W/2; l.words[0].Source == SourceOCR && dx >= longLine {
			slopes[l.key.page] = append(slopes[l.key.page], (b.Y+b.H/2-a.Y-a.H/2)/dx)
		}
	}
	for _, l := range lines {
		tilt, _ := pageTilt(slopes[l.key.page])
		for i, w := range l.words {
			b := w.Box
			b.Y -= tilt * (b.X + b.W/2)
			if i == 0 {
				l.box = b
			}
			l.box = l.box.union(b)
		}
	}

	// Union-find over the lines.
	parent := make([]int, len(lines))
	for i := range parent {
		parent[i] = i
	}
	var find func(int) int
	find = func(i int) int {
		if parent[i] != i {
			parent[i] = find(parent[i])
		}
		return parent[i]
	}
	for i := range lines {
		for j := i + 1; j < len(lines); j++ {
			if lines[i].key.page == lines[j].key.page && sameRow(lines[i].box, lines[j].box) {
				parent[find(j)] = find(i)
			}
		}
	}

	rows := map[int][]int{} // lines
	boxes := make([]Box, len(lines))
	for i, l := range lines {
		rows[find(i)] = append(rows[find(i)], i)
		boxes[i] = l.box
	}
	for _, r := range rows {
		if _, known := pageTilt(slopes[lines[r[0]].key.page]); !known {
			continue // nobody can tell a word read too high from a tilted page
		}
		for _, part := range splitRow(boxes, r) {
			for _, i := range part {
				parent[i] = part[0]
			}
		}
	}

	type row struct {
		page    int
		centerY float64 // mean of the line centers
		words   []OCRWord
	}
	rowOf := map[int]*row{}
	var sorted []*row
	counts := map[int]int{}
	for i, l := range lines {
		root := find(i)
		r, ok := rowOf[root]
		if !ok {
			r = &row{page: l.key.page}
			rowOf[root] = r
			sorted = append(sorted, r)
		}
		r.centerY += l.box.Y + l.box.H/2
		counts[root]++
		r.words = append(r.words, l.words...)
	}
	for root, r := range rowOf {
		r.centerY /= float64(counts[root])
	}

	slices.SortStableFunc(sorted, func(a, b *row) int {
		if c := cmp.Compare(a.page, b.page); c != 0 {
			return c
		}
		return cmp.Compare(a.centerY, b.centerY)
	})
	out := make([]OCRWord, 0, len(words))
	for n, r := range sorted {
		slices.SortStableFunc(r.words, func(a, b OCRWord) int { return cmp.Compare(a.Box.X, b.Box.X) })
		for _, w := range r.words {
			w.Line = n
			out = append(out, w)
		}
	}
	return out
}

// pageTilt: the median of the slopes of a page's long lines, so a few crooked
// ones do not count; 0 (straight) and not known for fewer than minLongLines.
func pageTilt(slopes []float64) (tilt float64, known bool) {
	if len(slopes) < minLongLines {
		return 0, false
	}
	slices.Sort(slopes)
	return slopes[len(slopes)/2], true
}

// highLine: a line this much higher than the middle one of its row can hold two
// rows together.
const highLine = 1.3

// splitRow takes a row apart that only a few high lines hold together: a word the
// OCR read too high reaches into the row above or below ("MCV MCH 91.2 29.1"). So if
// lines of the row stand above each other, and without its highest ones, at most a
// quarter, it falls apart into rows without such lines, those are the rows. A row
// that does not stays as it is.
func splitRow(boxes []Box, row []int) [][]int {
	if !stacked(boxes, row) {
		return [][]int{row}
	}
	low := slices.Clone(row)
	slices.SortStableFunc(low, func(a, b int) int { return cmp.Compare(boxes[a].H, boxes[b].H) })
	var high []int
	for len(high) < len(row)/4 {
		h := low[len(low)-1]
		if boxes[h].H < highLine*boxes[low[len(low)/2]].H {
			break
		}
		high, low = append(high, h), low[:len(low)-1]
		rows := connected(boxes, low)
		if len(rows) < 2 || slices.ContainsFunc(rows, func(r []int) bool { return stacked(boxes, r) }) {
			continue
		}
		for _, h := range high {
			if k := rowOfHigh(boxes, rows, h); k >= 0 {
				rows[k] = append(rows[k], h)
			} else {
				rows = append(rows, []int{h})
			}
		}
		return rows
	}
	return [][]int{row}
}

// rowOfHigh returns the row a high line belongs to: of those it reaches into and
// that have nothing else at its place, the only one or the clearly nearer one; -1
// if nobody can tell.
func rowOfHigh(boxes []Box, rows [][]int, h int) int {
	own, near, next := -1, math.Inf(1), math.Inf(1)
	for k, r := range rows {
		center := 0.0
		reaches, taken := false, false
		for _, i := range r {
			center += (boxes[i].Y + boxes[i].H/2) / float64(len(r))
			reaches = reaches || sameRow(boxes[i], boxes[h])
			taken = taken || overlapX(boxes[i], boxes[h])
		}
		if !reaches || taken {
			continue
		}
		switch far := math.Abs(center - boxes[h].Y - boxes[h].H/2); {
		case far < near:
			own, near, next = k, far, near
		case far < next:
			next = far
		}
	}
	if 2*near > next {
		return -1
	}
	return own
}

// stacked: does a line stand above another one, so that both cannot be in one row?
func stacked(boxes []Box, row []int) bool {
	for n, i := range row {
		for _, j := range row[:n] {
			a, b := boxes[i], boxes[j]
			if !sameRow(a, b) && min(a.X+a.W, b.X+b.W)-max(a.X, b.X) > 0.3*min(a.W, b.W) {
				return true
			}
		}
	}
	return false
}

// connected: the lines in groups that sameRow joins, directly or through others.
func connected(boxes []Box, lines []int) [][]int {
	var groups [][]int
	for _, i := range lines {
		group := []int{i}
		groups = slices.DeleteFunc(groups, func(g []int) bool {
			if !slices.ContainsFunc(g, func(j int) bool { return sameRow(boxes[i], boxes[j]) }) {
				return false
			}
			group = append(group, g...)
			return true
		})
		groups = append(groups, group)
	}
	return groups
}

// sameRow: do two line boxes lie in one visual row?
func sameRow(a, b Box) bool {
	low, high := min(a.H, b.H), max(a.H, b.H)
	if low <= 0 || low < rowMinHeightRatio*high {
		return false
	}
	overlap := min(a.Y+a.H, b.Y+b.H) - max(a.Y, b.Y)
	return overlap >= rowMinOverlap*low
}

// RowTexts returns the text of every visual row (see arrangeRows), for
// diagnostics such as cmd/ocrcheck -values. Words of a text import are
// grouped by their lines.
func RowTexts(words []OCRWord) []string {
	rows := []string{}
	arranged := arrangeRows(words)
	for i, w := range arranged {
		if i > 0 && sameLine(arranged[i-1], w) {
			rows[len(rows)-1] += " " + w.Text
			continue
		}
		rows = append(rows, w.Text)
	}
	return rows
}

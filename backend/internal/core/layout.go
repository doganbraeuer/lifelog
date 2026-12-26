package core

import (
	"cmp"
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
		tilt := pageTilt(slopes[l.key.page])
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

	type row struct {
		page    int
		centerY float64 // mean of the line centers
		words   []OCRWord
	}
	rowOf := map[int]*row{}
	var rows []*row
	counts := map[int]int{}
	for i, l := range lines {
		root := find(i)
		r, ok := rowOf[root]
		if !ok {
			r = &row{page: l.key.page}
			rowOf[root] = r
			rows = append(rows, r)
		}
		r.centerY += l.box.Y + l.box.H/2
		counts[root]++
		r.words = append(r.words, l.words...)
	}
	for root, r := range rowOf {
		r.centerY /= float64(counts[root])
	}

	slices.SortStableFunc(rows, func(a, b *row) int {
		if c := cmp.Compare(a.page, b.page); c != 0 {
			return c
		}
		return cmp.Compare(a.centerY, b.centerY)
	})
	out := make([]OCRWord, 0, len(words))
	for n, r := range rows {
		slices.SortStableFunc(r.words, func(a, b OCRWord) int { return cmp.Compare(a.Box.X, b.Box.X) })
		for _, w := range r.words {
			w.Line = n
			out = append(out, w)
		}
	}
	return out
}

// pageTilt: the median of the slopes of a page's long lines, so a few crooked
// ones do not count; 0 (straight) for fewer than minLongLines.
func pageTilt(slopes []float64) float64 {
	if len(slopes) < minLongLines {
		return 0
	}
	slices.Sort(slopes)
	return slopes[len(slopes)/2]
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

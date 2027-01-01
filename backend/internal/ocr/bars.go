package ocr

import (
	"image"
	"slices"
)

// Some laboratories print a bar behind every unit: filled grey or in colour, with a
// marker where the value lies. The engine reads such a bar as letters or reads the
// unit beside it wrongly. It is thicker than a ruled line and thinner than a row.

const (
	barPart   = 20  // a bar is at least this part of the long side long (15 mm on A4)
	barThick  = 100 // and at most this part of it thick (3 mm)
	minBar    = 5   // pixels; thinner ones in a small picture cannot be told from print
	barTone   = 92  // percent of the paper beside it: lighter ones do not disturb
	otherPart = 4   // at most this part of a bar is covered by the marker
)

// column is the part of a bar in one column of the picture: the pixels from y0 to y1,
// with paper above and below.
type column struct {
	x, y0, y1 int
	before    int // the column of the same bar left of it, -1 for its first
	columns   int // how many it has up to here
}

// eraseBars removes filled bars with their marker. It looks at the page before
// contrast, where a wide grey field still is one, and before it is leveled: the
// columns of a bar are as high as each other, each one next to the one before.
// Columns of letters never are, over such a length.
func eraseBars(g *image.Gray) {
	long := max(g.Rect.Dx(), g.Rect.Dy())
	most := long / barThick
	for _, bar := range bars(g, max(long/ruleThick+1, minBar), most, long/barPart) {
		if !letterIn(g, bar) {
			eraseBar(g, bar, most)
		}
	}
}

// bars returns the columns of every bar, from left to right.
func bars(g *image.Gray, least, most, length int) [][]column {
	w, h := g.Rect.Dx(), g.Rect.Dy()
	if w == 0 || h <= 2*most {
		return nil
	}
	reach := most + most/4 // further than a bar is thick: the paper beside it
	var found []column
	dark := make([]int, w) // pixels up to this row
	for y := 0; y <= h; y++ {
		for x := range dark {
			if y < h && darker(g, x, y, reach) {
				dark[x]++
				continue
			}
			if n := dark[x]; n >= least && n <= most && onPaper(g, x, y-n, y-1, reach) {
				found = append(found, column{x: x, y0: y - n, y1: y - 1, before: -1, columns: 1})
			}
			dark[x] = 0
		}
	}
	slices.SortStableFunc(found, func(a, b column) int { return a.x - b.x })

	wide := most           // the marker
	var open []int         // the last columns of what may be a bar
	ends := map[int]bool{} // of those long enough
	for i := range found {
		c := &found[i]
		open = slices.DeleteFunc(open, func(k int) bool {
			far := c.x - found[k].x
			return far > wide || far > 1 && found[k].columns < least
		})
		for at, k := range slices.Backward(open) { // the nearest first
			b := found[k]
			far := c.x - b.x
			if off := 1 + far/8; far > 0 && abs(c.y0-b.y0) <= off && abs(c.y1-b.y1) <= off {
				c.before, c.columns = k, b.columns+1
				open = slices.Delete(open, at, at+1)
				if delete(ends, k); c.columns >= length/2 {
					ends[i] = true
				}
				break
			}
		}
		open = append(open, i)
	}
	var all [][]column
	for i := range found {
		if !ends[i] {
			continue
		}
		var bar []column
		for k := i; k >= 0; k = found[k].before {
			bar = append(bar, found[k])
		}
		slices.Reverse(bar)
		if size := bar[len(bar)-1].x - bar[0].x + 1; size >= length && (size-len(bar))*otherPart <= size {
			all = append(all, bar)
		}
	}
	return all
}

// darker: is the pixel darker than the paper above or below it, with the ones beside it?
func darker(g *image.Gray, x, y, reach int) bool {
	at := y*g.Stride + x
	v := 3 * int(g.Pix[at])
	if x > 0 && x < g.Rect.Dx()-1 {
		v = int(g.Pix[at-1]) + int(g.Pix[at]) + int(g.Pix[at+1])
	}
	return 100*v < 3*barTone*int(paperBeside(g, x, y-reach, y+reach))
}

func paperBeside(g *image.Gray, x, above, below int) uint8 {
	return max(g.Pix[max(above, 0)*g.Stride+x], g.Pix[min(below, g.Rect.Dy()-1)*g.Stride+x])
}

// onPaper: does the paper begin right above and below these pixels? The rows of a striped
// table seem to end where the next stripe is as far away as the paper beside a bar.
func onPaper(g *image.Gray, x, y0, y1, reach int) bool {
	middle := (y0 + y1) / 2
	paper := barTone * int(paperBeside(g, x, middle-reach, middle+reach))
	above, below := max(y0-3, 0), min(y1+3, g.Rect.Dy()-1)
	return 100*int(g.Pix[above*g.Stride+x]) >= paper && 100*int(g.Pix[below*g.Stride+x]) >= paper
}

// letterIn: does something stand in the bar that does not reach its edges? Then it is
// a narrow grey field with text on it. A marker goes across.
func letterIn(g *image.Gray, bar []column) bool {
	tones := make([]uint8, 0, len(bar))
	for _, c := range bar {
		tones = append(tones, g.Pix[(c.y0+c.y1)/2*g.Stride+c.x])
	}
	slices.Sort(tones)
	tone := int(tones[len(tones)/2])
	inside := 0
	for _, c := range bar {
		edge := 1 + (c.y1-c.y0+1)/6
		middle, rim := 255, 255
		for y := c.y0 + edge; y <= c.y1-edge; y++ {
			middle = min(middle, int(g.Pix[y*g.Stride+c.x]))
		}
		for _, y := range []int{c.y0 + edge - 1, c.y1 - edge + 1} {
			rim = min(rim, int(g.Pix[y*g.Stride+c.x]))
		}
		if middle*10 < tone*7 && middle < rim-20 {
			inside++
		}
	}
	return inside > 1
}

// eraseBar covers the bar with the paper around it, and what stands on it: the marker,
// also where it reaches beyond the bar or stands at its end.
func eraseBar(g *image.Gray, bar []column, most int) {
	dark := func(x, y, paper int) bool {
		return y >= 0 && y < g.Rect.Dy() && 100*int(g.Pix[y*g.Stride+x]) < barTone*paper
	}
	// next covers what stands in column x beside the column c of the bar. What goes far
	// beyond it is no marker but a letter that touches the bar, and stays outside it.
	next := func(x int, c column, paper int) (column, bool) {
		beyond := max(c.y1-c.y0+1, most/2)
		y0, y1 := (c.y0+c.y1)/2, (c.y0+c.y1)/2
		if !dark(x, y0, paper) {
			return c, false
		}
		for y0 >= c.y0-beyond && dark(x, y0-1, paper) {
			y0--
		}
		for y1 <= c.y1+beyond && dark(x, y1+1, paper) {
			y1++
		}
		if y0 < c.y0-beyond || y1 > c.y1+beyond {
			y0, y1 = c.y0, c.y1
		}
		coverColumn(g, x, y0, y1, paper)
		return column{x: x, y0: y0, y1: y1}, true
	}
	// follow goes along the bar where text stands above and below it, and covers a marker
	// at its end.
	follow := func(c column, step int) {
		paper := int(paperBeside(g, c.x, c.y0-3, c.y1+3))
		for x := c.x + step; x >= 0 && x < g.Rect.Dx() && (x-c.x)*step <= 2*most; x += step {
			n, ok := next(x, c, paper)
			if !ok {
				return
			}
			if abs(n.y0-c.y0) <= 1 && abs(n.y1-c.y1) <= 1 {
				c = n
			}
		}
	}
	follow(bar[0], -1)
	follow(bar[len(bar)-1], 1)
	for i, c := range bar {
		paper := int(paperBeside(g, c.x, c.y0-3, c.y1+3))
		for x := c.x - 1; i > 0 && x > bar[i-1].x; x-- {
			next(x, c, paper)
		}
		coverColumn(g, c.x, c.y0, c.y1, paper)
	}
}

// coverColumn covers the pixels from y0 to y1, and the soft edges above and below them.
func coverColumn(g *image.Gray, x, y0, y1, paper int) {
	for y := max(y0-2, 0); y <= min(y1+2, g.Rect.Dy()-1); y++ {
		g.Pix[y*g.Stride+x] = uint8(paper)
	}
}

func abs(n int) int {
	if n < 0 {
		return -n
	}
	return n
}

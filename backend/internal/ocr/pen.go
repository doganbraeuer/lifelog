package ocr

import (
	"image"
	"slices"
)

const (
	penCell   = 32   // the paper's colour is taken in squares of this many pixels
	penStrong = 0.18 // ink is at least this much cooler than the paper
	penWeak   = 0.07 // the pale edge of a stroke
	penPart   = 90   // a stroke is at least this part of the long side long (3.3 mm on A4): longer than a printed letter
	penThick  = 250  // and at most this part of it thick (1.2 mm): a filled field is no stroke
	penNear   = 100  // what is small goes too if it is this close to a stroke (3 mm on A4): a dot, an end of it
)

// erasePen takes away what somebody wrote or drew on a printed page with a blue or
// green pen: a circle around a value, a line under a name, a note beside the
// table. The engine reads the strokes as letters, or loses the row below them.
// g is the page in grey, src the same page in colour.
//
// Only cool colours go. Red stays: laboratories print values outside the range in
// red. Print in blue stays too: its letters are small and not beside a stroke, and a
// page on which most of the colour is small is one printed in colour (penStrokes).
// Where a stroke crosses print, the print is dark and not coloured, so it stays.
//
// The first reading is always of the page as it is (Pipeline), so what is erased
// here by mistake is not lost.
func erasePen(g *image.Gray, src image.Image) {
	if _, grey := src.(*image.Gray); grey {
		return
	}
	page, ok := src.(*image.RGBA)
	if !ok || page.Rect.Min != (image.Point{}) {
		page = onWhite(src)
	}
	w, h := page.Rect.Dx(), page.Rect.Dy()
	paper := paperColours(page)
	cw := (w + penCell - 1) / penCell
	const weak, strong = 1, 2
	marks := make([]uint8, w*h)
	found := false
	for y := 0; y < h; y++ {
		row := page.Pix[y*page.Stride : y*page.Stride+4*w]
		for x := 0; x < w; x++ {
			p := paper[y/penCell*cw+x/penCell]
			red := float32(row[4*x]) / p[0]
			switch cool := max(float32(row[4*x+1])/p[1], float32(row[4*x+2])/p[2]) - red; {
			case cool > penStrong:
				marks[y*w+x], found = strong, true
			case cool > penWeak:
				marks[y*w+x] = weak
			}
		}
	}
	if !found {
		return
	}
	for _, s := range penStrokes(marks, w, h, strong) {
		for _, i := range s {
			x, y := int(i)%w, int(i)/w
			p := paper[y/penCell*cw+x/penCell]
			g.Pix[y*g.Stride+x] = uint8(min(0.299*p[0]+0.587*p[1]+0.114*p[2], 255))
		}
	}
}

// penStrokes returns the pixels of each stroke of a pen in marks, and of the small
// pieces beside one. nil if more of the colour is in pieces as small as letters than
// in strokes: coloured print.
func penStrokes(marks []uint8, w, h int, strong uint8) [][]int32 {
	long := max(w, h)
	length, half := long/penPart, max(long/penThick/2, 2)
	var strokes, letters [][]int32
	inStrokes, inLetters := 0, 0
	seen := make([]bool, len(marks))
	for start := range marks {
		if seen[start] || marks[start] != strong {
			continue
		}
		seen[start] = true
		piece := []int32{int32(start)}
		x0, x1, y0, y1 := w, 0, h, 0
		sure, deep := 0, 0
		for k := 0; k < len(piece); k++ {
			x, y := int(piece[k])%w, int(piece[k])/w
			x0, x1, y0, y1 = min(x0, x), max(x1, x), min(y0, y), max(y1, y)
			if marks[piece[k]] == strong {
				sure++
			}
			if x >= half && x+half < w && y >= half && y+half < h &&
				marks[y*w+x-half] > 0 && marks[y*w+x+half] > 0 && marks[(y-half)*w+x] > 0 && marks[(y+half)*w+x] > 0 {
				deep++
			}
			for ny := max(y-1, 0); ny <= min(y+1, h-1); ny++ {
				for nx := max(x-1, 0); nx <= min(x+1, w-1); nx++ {
					if n := ny*w + nx; !seen[n] && marks[n] > 0 {
						seen[n] = true
						piece = append(piece, int32(n))
					}
				}
			}
		}
		switch {
		case deep*10 > len(piece):
			// A filled field, such as the head of a table, or a big letter.
		case max(x1-x0, y1-y0) < length:
			inLetters += sure
			letters = append(letters, piece)
		default:
			inStrokes += sure
			strokes = append(strokes, piece)
		}
	}
	if inLetters > inStrokes {
		return nil
	}
	// Squares with a stroke in or beside them.
	side := max(long/penNear, 1)
	nw, nh := w/side+1, h/side+1
	near := make([]bool, nw*nh)
	for _, s := range strokes {
		for _, i := range s {
			cx, cy := int(i)%w/side, int(i)/w/side
			for y := max(cy-1, 0); y <= min(cy+1, nh-1); y++ {
				for x := max(cx-1, 0); x <= min(cx+1, nw-1); x++ {
					near[y*nw+x] = true
				}
			}
		}
	}
	for _, l := range letters {
		if near[int(l[0])/w/side*nw+int(l[0])%w/side] {
			strokes = append(strokes, l)
		}
	}
	return strokes
}

// paperColours: the colour of the paper in each square of penCell pixels, so that
// warm light or a shadow does not count as colour. The brightest of each channel,
// then the middle one of the squares around, for squares without paper.
func paperColours(page *image.RGBA) [][3]float32 {
	w, h := page.Rect.Dx(), page.Rect.Dy()
	cw, ch := (w+penCell-1)/penCell, (h+penCell-1)/penCell
	brightest := make([][3]uint8, cw*ch)
	for y := 0; y < h; y++ {
		row := page.Pix[y*page.Stride : y*page.Stride+4*w]
		for x := 0; x < w; x++ {
			c := &brightest[y/penCell*cw+x/penCell]
			for i := range c {
				c[i] = max(c[i], row[4*x+i])
			}
		}
	}
	paper := make([][3]float32, cw*ch)
	var around []uint8
	for cy := 0; cy < ch; cy++ {
		for cx := 0; cx < cw; cx++ {
			for i := range paper[0] {
				around = around[:0]
				for y := max(cy-1, 0); y <= min(cy+1, ch-1); y++ {
					for x := max(cx-1, 0); x <= min(cx+1, cw-1); x++ {
						around = append(around, brightest[y*cw+x][i])
					}
				}
				slices.Sort(around)
				paper[cy*cw+cx][i] = max(float32(around[len(around)/2]), 1)
			}
		}
	}
	return paper
}

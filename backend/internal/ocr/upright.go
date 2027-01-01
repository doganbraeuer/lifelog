package ocr

import (
	"image"
	"math"
	"slices"
)

// Some documents print their values in italics, and the engine takes a leaning 1
// without a foot for a 7. upright sets such words upright. A word leans if each of
// its letters does: an upright 7 or a slash leans by itself, so one of them says
// nothing about its word.

const (
	letterPart  = 350 // a letter is at least this part of the long side high (0.85 mm on A4)
	titlePart   = 50  // and less than this one (6 mm)
	minLean     = 7   // degrees; italics lean by 8 to 17
	maxLean     = 20
	leanAngles  = 27  // tried, from 0 on: the stem of an upright 7 leans by 22 to 24
	leanGain    = 1.2 // so much sharper are the edges of a leaning word set upright
	standsUp    = 0.8 // and so much less sharp those of a letter that stood upright before
	leanSpread  = 3   // the words of a page in italics lean alike, up to this
	minLeaning  = 3   // words; with fewer nobody can tell italics from chance
	minShapes   = 4   // different letters in them: upright only a 7, a slash and in some fonts a 2 lean
	unitGapPart = 6   // the gap before a unit is at least this part of a letter wide
	signPart    = 8   // a point is at least this part of a letter high; a speck of the paper is flatter
)

// letter: a digit, a letter or a slash. sharp says for every angle how sharp its
// edges are if it is set upright by it, standing as it is: 1.
type letter struct {
	spot
	sharp [leanAngles]float64
}

// printedWord is a row of letters close to each other. Its commas and points belong
// to spot, but are no letters; specks of the paper are neither.
type printedWord struct {
	spot
	base    int  // the bottom of its letters
	sign    bool // a comma or a point came last: what follows belongs to the number
	letters []letter
	cuts    []int // before each letter: the right end of the rest, 0 if it cannot end there
}

// upright sets the words in italics upright and returns how many. A page without
// them is not changed.
func upright(g *image.Gray) int {
	type leaning struct {
		spot
		letters []letter
		angle   int
	}
	var words []leaning
	var angles []int
	for _, w := range printedWords(g) {
		n, angle := w.lean()
		if n == 0 {
			continue
		}
		part := w.spot
		if n < len(w.letters) {
			part.x1 = w.cuts[n]
		}
		words = append(words, leaning{part, w.letters[:n], angle})
		angles = append(angles, angle)
	}
	if len(words) < minLeaning {
		return 0
	}
	slices.Sort(angles)
	usual := angles[len(angles)/2]
	words = slices.DeleteFunc(words, func(w leaning) bool { return max(w.angle-usual, usual-w.angle) > leanSpread })
	var shapes []shape
	for _, w := range words {
		for _, l := range w.letters {
			if s := shapeOf(g, l.spot); !slices.ContainsFunc(shapes, s.like) {
				shapes = append(shapes, s)
			}
		}
	}
	if len(words) < minLeaning || len(shapes) < minShapes {
		return 0
	}
	for _, w := range words {
		straighten(g, w.spot, usual)
	}
	return len(words)
}

// lean returns how many letters of the word lean and by how much: all of them, or
// those before a gap, because the unit behind a value often stands upright.
func (w *printedWord) lean() (n, angle int) {
	high := w.base - w.y0 + 1
	for n = len(w.letters); n > 0; n-- {
		if n < len(w.letters) && (w.cuts[n] == 0 || unitGapPart*(w.letters[n].x0-w.cuts[n]) < high) {
			continue
		}
		if angle = leanOf(w.letters[:n]); angle > 0 {
			return n, angle
		}
	}
	return 0, 0
}

// leanOf: the angle at which the letters are sharpest together, if there are two or
// more and each of them leans by it; otherwise 0.
func leanOf(letters []letter) int {
	number := 0
	var sharp [leanAngles]float64
	for _, l := range letters {
		number++
		if l.x1-l.x0 > l.y1-l.y0 {
			number++ // two that touch each other
		}
		for a := range sharp {
			sharp[a] += l.sharp[a] / float64(len(letters))
		}
	}
	angle := 0
	for a := range sharp {
		if sharp[a] > sharp[angle] {
			angle = a
		}
	}
	if number < 2 || angle < minLean || angle > maxLean || sharp[angle] < leanGain ||
		slices.ContainsFunc(letters, func(l letter) bool { return l.sharp[angle] < standsUp }) {
		return 0
	}
	return angle
}

// shape: how dark a letter is in each part of its box, 0 to 1. The same letter has
// about the same one in every size.
type shape [shapeRows * shapeColumns]float64

const (
	shapeRows, shapeColumns = 6, 4
	otherShape              = 0.2 // two letters differ by more than this per part
)

func shapeOf(g *image.Gray, s spot) (out shape) {
	w, h := s.x1-s.x0+1, s.y1-s.y0+1
	var parts shape
	for y := range h {
		for x := range w {
			k := y*shapeRows/h*shapeColumns + x*shapeColumns/w
			out[k] += float64(255-g.Pix[(s.y0+y)*g.Stride+s.x0+x]) / 255
			parts[k]++
		}
	}
	for k := range out {
		out[k] /= max(parts[k], 1)
	}
	return out
}

func (a shape) like(b shape) bool {
	sum := 0.0
	for k := range a {
		sum += math.Abs(a[k] - b[k])
	}
	return sum <= otherShape*float64(len(a))
}

// printedWords finds the words of a page: letters of about the same height, side by
// side, with gaps up to half of it.
func printedWords(g *image.Gray) []printedWord {
	long := max(g.Rect.Dx(), g.Rect.Dy())
	all := smallSpots(g, long/titlePart)
	slices.SortFunc(all, func(a, b spot) int { return a.x0 - b.x0 })
	var words []printedWord
	var open []int // the words that can still go on
	for _, s := range all {
		high := s.y1 - s.y0 + 1
		open = slices.DeleteFunc(open, func(k int) bool { return s.x0-words[k].x1 > long/titlePart })
		if k := slices.IndexFunc(open, func(k int) bool { return words[k].hasSign(s) }); k >= 0 {
			w := &words[open[k]]
			w.spot, w.sign = w.with(s), true
			continue
		}
		if high < long/letterPart {
			continue
		}
		at := slices.IndexFunc(open, func(k int) bool {
			w := &words[k]
			own := w.base - w.y0 + 1
			return 2*(s.x0-w.x1) <= max(own, high) && 2*(min(w.base, s.y1)-max(w.y0, s.y0)) >= min(own, high)
		})
		l := letter{s, sharpness(g, s)}
		if at < 0 {
			open = append(open, len(words))
			words = append(words, printedWord{spot: s, base: s.y1, letters: []letter{l}, cuts: []int{0}})
			continue
		}
		w := &words[open[at]]
		cut := w.x1
		if w.sign {
			cut = 0
		}
		w.letters, w.cuts = append(w.letters, l), append(w.cuts, cut)
		w.spot, w.base, w.sign = w.with(s), max(w.base, s.y1), false
	}
	return words
}

// hasSign: is s a comma, a point or a hyphen of the word? Its top is below the middle
// of the letters. A speck is small beside the letter before it, and a hyphen as flat as
// one is wider.
func (w *printedWord) hasSign(s spot) bool {
	half := (w.base - w.y0 + 1) / 2
	last := w.letters[len(w.letters)-1]
	letter := last.y1 - last.y0 + 1
	speck := signPart*(s.y1-s.y0+1) < letter && signPart*(s.x1-s.x0+1) < 2*letter
	return !speck && s.x0-w.x1 <= half && s.y0 > w.y0+half && s.y1 <= w.base+half
}

func (a spot) with(b spot) spot {
	return spot{min(a.x0, b.x0), min(a.y0, b.y0), max(a.x1, b.x1), max(a.y1, b.y1)}
}

// sharpness: a stem that stands upright fills few columns, and its edges are steep.
func sharpness(g *image.Gray, s spot) (sharp [leanAngles]float64) {
	pad := (s.y1-s.y0+1)/2 + 2 // more than the largest angle moves
	columns := make([]float64, s.x1-s.x0+1+2*pad)
	for a := range sharp {
		clear(columns)
		t := math.Tan(float64(a) * math.Pi / 180)
		for y := s.y0; y <= s.y1; y++ {
			whole, part := math.Modf(float64(pad) - t*float64(s.y1-y))
			for x := s.x0; x <= s.x1; x++ {
				if v := g.Pix[y*g.Stride+x]; v < 200 {
					i := x - s.x0 + int(whole)
					columns[i] += float64(255-v) * (1 - part)
					columns[i+1] += float64(255-v) * part
				}
			}
		}
		for i := 1; i < len(columns); i++ {
			d := columns[i] - columns[i-1]
			sharp[a] += d * d
		}
	}
	still := max(sharp[0], 1)
	for a := range sharp {
		sharp[a] /= still
	}
	return sharp
}

// straighten moves the rows of a word aside, so that it stands upright. What stands
// beside it keeps its pixels.
func straighten(g *image.Gray, s spot, degrees int) {
	t := math.Tan(float64(degrees) * math.Pi / 180)
	row := make([]uint8, s.x1-s.x0+3) // with paper on both sides
	for y := s.y0; y <= s.y1; y++ {
		line := g.Pix[y*g.Stride : (y+1)*g.Stride]
		row[0], row[len(row)-1] = 255, 255
		copy(row[1:], line[s.x0:s.x1+1])
		for x := s.x0; x <= s.x1; x++ {
			line[x] = 255
		}
		move := t * (float64(y) - float64(s.y0+s.y1)/2) // to the left above the middle
		whole := math.Floor(move)
		part := move - whole
		for i := range len(row) - 1 {
			x := s.x0 + i + int(whole)
			if x < 0 || x >= g.Rect.Dx() {
				continue
			}
			v := float64(row[i+1])*(1-part) + float64(row[i])*part
			line[x] = min(line[x], uint8(v+0.5))
		}
	}
}

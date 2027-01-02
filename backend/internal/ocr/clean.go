package ocr

import (
	"bytes"
	"context"
	"image"
	"image/draw"
	"image/png"
	"math"
	"slices"

	xdraw "golang.org/x/image/draw"
	"golang.org/x/image/math/f64"
)

// cleanPage prepares a scanned page or a photo for the engine: grey, the paper
// white and the print dark, the lines of text level, and without the strokes of a
// blue or green pen, the ruled and dotted lines of tables and the bars beside their
// units. The engine reads those as letters ("|g/l" as "Ig/l") or loses the whole
// row to them ("Hämoglobin ........ 14,5"). It returns the page and the angle it
// was turned by (tiltBack). It stops between its steps when ctx ends.
//
// Memory: about 7 bytes per pixel, 60 MB for a page rendered at 3508 pixels.
func cleanPage(ctx context.Context, data []byte) (*image.Gray, float64, error) {
	src, _, err := image.Decode(bytes.NewReader(data))
	if err != nil {
		return nil, 0, err
	}
	b := src.Bounds()
	g := image.NewGray(image.Rect(0, 0, b.Dx(), b.Dy()))
	draw.Draw(g, g.Bounds(), src, b.Min, draw.Src)
	erasePen(g, src)
	src = nil
	eraseBars(g)
	contrast(g)
	if ctx.Err() != nil {
		return nil, 0, ctx.Err()
	}
	angle := skew(g)
	if math.Abs(angle) < minSkew {
		angle = 0
	} else {
		g = level(g, angle)
	}
	if ctx.Err() != nil {
		return nil, 0, ctx.Err()
	}
	long := max(b.Dx(), b.Dy())
	eraseRules(g, long/rulePart, long/ruleThick, true)
	eraseRules(g, long/rulePart*3/2, long/ruleThick, false)
	eraseDots(g)
	return g, angle, nil
}

const (
	minSkew   = 0.2 // degrees; less does not matter to the engine
	maxSkew   = 8.0
	rulePart  = 35     // a ruled line is at least this part of the long side long (8 mm on A4)
	ruleThick = 350    // and at most this part of it thick (0.8 mm)
	stemPart  = 4      // in this part of a run the ink goes on beyond it: letters. Lines had a fifth at most, letters a quarter at least
	minDots   = 8      // dots of a leader
	minFree   = 4      // dots of a leader with only paper between them
	dotPart   = 280    // a dot is smaller than this part of the long side (12 pixels at 300 dpi)
	maxDots   = 50_000 // more small spots are the noise of a photo, not leaders
)

func encodeGray(g *image.Gray) ([]byte, error) {
	var out bytes.Buffer
	enc := png.Encoder{CompressionLevel: png.BestSpeed}
	err := enc.Encode(&out, g)
	return out.Bytes(), err
}

// scale returns the picture in another size, with the filter of PrepareImage
// (Catmull-Rom), but in grey: draw.CatmullRom needs 32 bytes per pixel, 200 MB
// for a page, this one 4.
func scale(g *image.Gray, by float64) *image.Gray {
	sw, sh := g.Rect.Dx(), g.Rect.Dy()
	w, h := max(int(float64(sw)*by), 1), max(int(float64(sh)*by), 1)
	across, down := weights(sw, w), weights(sh, h)
	rows := make([]float32, w*sh)
	for y := 0; y < sh; y++ {
		line := g.Pix[y*g.Stride : y*g.Stride+sw]
		for x, c := range across {
			sum := float32(0)
			for i, f := range c.factors {
				sum += f * float32(line[c.first+i])
			}
			rows[y*w+x] = sum
		}
	}
	dst := image.NewGray(image.Rect(0, 0, w, h))
	for y, c := range down {
		for x := 0; x < w; x++ {
			sum := float32(0.5)
			for i, f := range c.factors {
				sum += f * rows[(c.first+i)*w+x]
			}
			dst.Pix[y*dst.Stride+x] = uint8(min(max(sum, 0), 255))
		}
	}
	return dst
}

// weight: the pixels a pixel of the scaled picture is made of, from first on.
type weight struct {
	first   int
	factors []float32
}

func weights(from, to int) []weight {
	step := float64(from) / float64(to)
	wide := max(step, 1) // scaling down, the filter covers the pixels left out
	all := make([]weight, to)
	for i := range all {
		center := (float64(i)+0.5)*step - 0.5
		first := max(int(math.Ceil(center-2*wide)), 0)
		last := min(int(math.Floor(center+2*wide)), from-1)
		factors, sum := make([]float32, last-first+1), float32(0)
		for k := range factors {
			t, f := math.Abs(float64(first+k)-center)/wide, 0.0
			if t < 1 {
				f = (1.5*t-2.5)*t*t + 1
			} else if t < 2 {
				f = ((-0.5*t+2.5)*t-4)*t + 2
			}
			factors[k] = float32(f)
			sum += factors[k]
		}
		for k := range factors {
			factors[k] /= sum
		}
		all[i] = weight{first, factors}
	}
	return all
}

// contrast makes the paper white and stretches the print: the paper is the
// brightest tone around a place, so a shadow or a grey field does not count as
// ink. Tones darker than inkTone of it become black.
func contrast(g *image.Gray) {
	const cell, inkTone, paperTone = 16, 0.35, 0.95
	w, h := g.Rect.Dx(), g.Rect.Dy()
	cw, ch := (w+cell-1)/cell, (h+cell-1)/cell
	paper := make([]uint8, cw*ch)
	for y := 0; y < h; y++ {
		for x := 0; x < w; x++ {
			if v, c := g.Pix[y*g.Stride+x], y/cell*cw+x/cell; v > paper[c] {
				paper[c] = v
			}
		}
	}
	smooth := make([]float64, cw*ch)
	var around []uint8
	for cy := 0; cy < ch; cy++ {
		for cx := 0; cx < cw; cx++ {
			around = around[:0]
			for y := max(cy-1, 0); y <= min(cy+1, ch-1); y++ {
				around = append(around, paper[y*cw+max(cx-1, 0):y*cw+min(cx+1, cw-1)+1]...)
			}
			slices.Sort(around)
			smooth[cy*cw+cx] = max(float64(around[len(around)/2]), 1)
		}
	}
	for y := 0; y < h; y++ {
		fy := max((float64(y)+0.5)/cell-0.5, 0)
		y0 := min(int(fy), ch-1)
		y1, ty := min(y0+1, ch-1), fy-float64(y0)
		for x := 0; x < w; x++ {
			fx := max((float64(x)+0.5)/cell-0.5, 0)
			x0 := min(int(fx), cw-1)
			x1, tx := min(x0+1, cw-1), fx-float64(x0)
			p := (smooth[y0*cw+x0]*(1-tx)+smooth[y0*cw+x1]*tx)*(1-ty) + (smooth[y1*cw+x0]*(1-tx)+smooth[y1*cw+x1]*tx)*ty
			i := y*g.Stride + x
			v := (float64(g.Pix[i])/p - inkTone) / (paperTone - inkTone)
			g.Pix[i] = uint8(min(max(v, 0), 1) * 255)
		}
	}
}

const ink = 128 // darker than this is print, after contrast

// skew measures how many degrees the lines of text are tilted (positive: they
// fall to the right): along their own direction the rows are sharpest.
func skew(g *image.Gray) float64 {
	w, h := g.Rect.Dx(), g.Rect.Dy()
	step := max(1, max(w, h)/1200)
	type point struct{ x, y float64 }
	var pts []point
	for y := h / 50; y < h-h/50; y += step {
		for x := w / 50; x < w-w/50; x += step {
			if g.Pix[y*g.Stride+x] < ink {
				pts = append(pts, point{float64(x-w/2) / float64(step), float64(y) / float64(step)})
			}
		}
	}
	if len(pts) < 500 {
		return 0
	}
	bins := make([]float64, h/step*2)
	sharp := func(degrees float64) float64 {
		clear(bins)
		t := math.Tan(degrees * math.Pi / 180)
		for _, p := range pts {
			if k := int(p.y - p.x*t + float64(len(bins))/4); k >= 0 && k < len(bins) {
				bins[k]++
			}
		}
		s := 0.0
		for i := 1; i < len(bins); i++ {
			d := bins[i] - bins[i-1]
			s += d * d
		}
		return s
	}
	best, at := sharp(0)*1.02, 0.0
	try := func(from, to, by float64) {
		for a := from; a <= to; a += by {
			if s := sharp(a); s > best {
				best, at = s, a
			}
		}
	}
	try(-maxSkew, maxSkew, 0.25)
	try(at-0.2, at+0.2, 0.05)
	return at
}

// level turns the page by degrees around its center, so that its lines lie
// level. The size stays.
func level(g *image.Gray, degrees float64) *image.Gray {
	w, h := float64(g.Rect.Dx()), float64(g.Rect.Dy())
	dst := image.NewGray(g.Rect)
	for i := range dst.Pix {
		dst.Pix[i] = 255
	}
	s, c := math.Sincos(-degrees * math.Pi / 180)
	xdraw.BiLinear.Transform(dst, f64.Aff3{c, -s, w/2 - c*w/2 + s*h/2, s, c, h/2 - s*w/2 - c*h/2}, g, g.Rect, draw.Src, nil)
	return dst
}

// tiltBack moves the words of a leveled page back to where they stand on the
// page as it is.
func tiltBack(p *Page, degrees float64) {
	s, c := math.Sincos(degrees * math.Pi / 180)
	for i := range p.Words {
		b := &p.Words[i].Box
		x, y := (b.X+b.W/2-0.5)*p.Width, (b.Y+b.H/2-0.5)*p.Height
		b.X = (c*x-s*y)/p.Width + 0.5 - b.W/2
		b.Y = (s*x+c*y)/p.Height + 0.5 - b.H/2
	}
}

// eraseRules removes the ruled lines of tables: dark runs of at least minRun
// pixels that are at most thick pixels wide. The tops of small letters stay.
func eraseRules(g *image.Gray, minRun, thick int, vertical bool) {
	w, h := g.Rect.Dx(), g.Rect.Dy()
	n, m := w, h // n lines next to each other, m pixels along each
	at := func(a, l int) int { return l*g.Stride + a }
	if !vertical {
		n, m = h, w
		at = func(a, l int) int { return a*g.Stride + l }
	}
	mark := make([]bool, len(g.Pix))
	found := false
	reach := thick + 2
	dark := func(a, l int) bool {
		// darker than the paper on both sides of the line
		v := int(g.Pix[at(a, l)])
		side := max(g.Pix[at(max(a-reach, 0), l)], g.Pix[at(min(a+reach, n-1), l)])
		return int(side)-v >= 50
	}
	// A row of small letters close to each other is a dark run as well, at their
	// tops. Below a line is paper, below the top of a letter its stem.
	letters := func(a, from, to int) bool {
		stems := 0
		for l := from; l < to; l++ {
			high := 0
			for k := a; k < n && high <= thick && g.Pix[at(k, l)] < 200; k++ {
				high++
			}
			for k := a - 1; k >= 0 && high <= thick && g.Pix[at(k, l)] < 200; k-- {
				high++
			}
			if high > thick {
				stems++
			}
		}
		return stems*stemPart >= to-from
	}
	for a := 0; a < n; a++ {
		start, gap := -1, 0
		end := func(l int) {
			if start >= 0 && l-start >= minRun && (vertical || !letters(a, start, l)) {
				for k := start; k < l; k++ {
					mark[at(a, k)] = true
				}
				found = true
			}
			start, gap = -1, 0
		}
		for l := 0; l < m; l++ {
			if dark(a, l) {
				if start < 0 {
					start = l
				}
				gap = 0
			} else if start >= 0 {
				if gap++; gap > 3 {
					end(l - gap + 1)
				}
			}
		}
		end(m)
	}
	if !found {
		return
	}
	for l := 0; l < m; l++ {
		for a := 0; a < n; a++ {
			if !mark[at(a, l)] {
				continue
			}
			e := a
			for e < n && mark[at(e, l)] {
				e++
			}
			if e-a <= thick {
				x, y := max(a-3, 0), min(e+2, n-1)
				fill := max(g.Pix[at(x, l)], g.Pix[at(y, l)])
				for k := x; k <= y; k++ {
					g.Pix[at(k, l)] = fill
				}
			}
			a = e
		}
	}
}

// spot is a small dark spot of a page.
type spot struct{ x0, y0, x1, y1 int }

func (d spot) size() int   { return max(d.x1-d.x0, d.y1-d.y0) + 1 }
func (d spot) cx() float64 { return float64(d.x0+d.x1) / 2 }
func (d spot) cy() float64 { return float64(d.y0+d.y1) / 2 }

// eraseDots removes dotted leaders ("Hämoglobin ........ 14,5"): rows of at
// least minDots small dots of the same size and distance, and of minFree if only
// paper is between them (". . . ."). The point of a number is no such dot,
// however well it fits in (decimalPoint).
func eraseDots(g *image.Gray) {
	long := max(g.Rect.Dx(), g.Rect.Dy())
	dots := smallSpots(g, long/dotPart)
	inSpot := make([]bool, len(g.Pix))
	for _, d := range dots {
		for y := d.y0; y <= d.y1; y++ {
			for x := d.x0; x <= d.x1; x++ {
				inSpot[y*g.Stride+x] = true
			}
		}
	}
	dots = slices.DeleteFunc(dots, func(d spot) bool { return decimalPoint(g, inSpot, d) })
	if len(dots) > maxDots {
		return
	}
	slices.SortFunc(dots, func(a, b spot) int { return a.x0 - b.x0 })
	closePitch, maxPitch := float64(long)/100, float64(long)/50

	used := make([]bool, len(dots))
	for i := range dots {
		if used[i] {
			continue
		}
		row, pitch := []int{i}, 0.0
		for next := i; next >= 0; {
			last := dots[row[len(row)-1]]
			next = -1
			for j := row[len(row)-1] + 1; j < len(dots) && dots[j].cx()-last.cx() <= maxPitch; j++ {
				dx := dots[j].cx() - last.cx()
				if used[j] || dx < float64(last.size())*1.4 || math.Abs(dots[j].cy()-last.cy()) > 2 ||
					max(dots[j].size(), last.size())-min(dots[j].size(), last.size()) > 2 ||
					pitch > 0 && math.Abs(dx-pitch) > max(2, pitch*0.15) {
					continue
				}
				if next = j; pitch == 0 {
					pitch = dx
				}
				row = append(row, j)
				break
			}
		}
		if (len(row) < minDots || pitch > closePitch) && (len(row) < minFree || !free(g, inSpot, dots, row)) {
			continue
		}
		a, b := line(dots, row)
		size := 0
		for _, k := range row {
			used[k] = true
			size += dots[k].size()
			wipe(g, dots[k])
		}
		size = size/len(row) + 1
		// Dots of the same leader between the words.
		from, to, reach := dots[row[0]].cx(), dots[row[len(row)-1]].cx(), float64(long)/5
		for k, d := range dots {
			if x := d.cx(); !used[k] && x >= from-reach && x <= to+reach && d.size() <= size && math.Abs(d.cy()-(a+b*x)) <= 2 {
				used[k] = true
				wipe(g, d)
			}
		}
	}
}

// free: are these dots print, with only paper from one to the next, also above and
// below them? Under the dots of letters stand their stems, and before a point at
// the end of a word its letters. The specks of a grey field are no print.
func free(g *image.Gray, inSpot []bool, dots []spot, row []int) bool {
	for k, i := range row {
		d := dots[i]
		if !anyIn(g, nil, ink, d.x0, d.x1, d.y0, d.y1) {
			return false
		}
		if k > 0 && anyIn(g, inSpot, 200, dots[row[k-1]].x0, d.x1, d.y0-3*d.size(), d.y1+3*d.size()) {
			return false
		}
	}
	return true
}

// decimalPoint: do digits stand close to the spot on both sides, as in "14.5"?
// They stand on the same line as it and are taller. The dots of a leader have
// other dots there, or a word on one side, and those of a dotted line below the
// text have the text above them only. inSpot: the pixels of all small spots,
// which are no digits.
func decimalPoint(g *image.Gray, inSpot []bool, d spot) bool {
	size := d.size()
	reach := 5 * size // from the point to the stem of a 1 or a 7 in most fonts
	digit := func(x0, x1 int) bool {
		return anyIn(g, inSpot, ink, x0, x1, d.y0, d.y1) && anyIn(g, inSpot, ink, x0, x1, d.y0-2*size, d.y0-size/2-1)
	}
	return digit(d.x0-reach, d.x0-1) && digit(d.x1+1, d.x1+reach)
}

// anyIn: is anything in this part of the page darker than tone, besides small spots?
func anyIn(g *image.Gray, inSpot []bool, tone uint8, x0, x1, y0, y1 int) bool {
	for y := max(y0, 0); y <= min(y1, g.Rect.Dy()-1); y++ {
		for x := max(x0, 0); x <= min(x1, g.Rect.Dx()-1); x++ {
			if i := y*g.Stride + x; g.Pix[i] < tone && (inSpot == nil || !inSpot[i]) {
				return true
			}
		}
	}
	return false
}

// line: the straight line y = a + b·x through the dots of a row.
func line(dots []spot, row []int) (a, b float64) {
	var n, sx, sy, sxx, sxy float64
	for _, k := range row {
		x, y := dots[k].cx(), dots[k].cy()
		n, sx, sy, sxx, sxy = n+1, sx+x, sy+y, sxx+x*x, sxy+x*y
	}
	b = (n*sxy - sx*sy) / (n*sxx - sx*sx)
	return (sy - b*sx) / n, b
}

// wipe covers a spot with paper.
func wipe(g *image.Gray, d spot) {
	for y := max(d.y0-1, 0); y <= min(d.y1+1, g.Rect.Dy()-1); y++ {
		for x := max(d.x0-1, 0); x <= min(d.x1+1, g.Rect.Dx()-1); x++ {
			g.Pix[y*g.Stride+x] = 255
		}
	}
}

// smallSpots: the connected dark spots of less than limit pixels in each
// direction.
func smallSpots(g *image.Gray, limit int) []spot {
	w, h := g.Rect.Dx(), g.Rect.Dy()
	seen := make([]bool, len(g.Pix))
	dark := func(p int) bool { return g.Pix[p] < 200 && !seen[p] }
	var spots []spot
	var stack []int
	for y0 := 0; y0 < h; y0++ {
		for x0 := 0; x0 < w; x0++ {
			if !dark(y0*g.Stride + x0) {
				continue
			}
			d := spot{x0, y0, x0, y0}
			seen[y0*g.Stride+x0] = true
			stack = append(stack[:0], y0*g.Stride+x0)
			for len(stack) > 0 {
				p := stack[len(stack)-1]
				stack = stack[:len(stack)-1]
				x, y := p%g.Stride, p/g.Stride
				d = spot{min(d.x0, x), min(d.y0, y), max(d.x1, x), max(d.y1, y)}
				for ny := max(y-1, 0); ny <= min(y+1, h-1); ny++ {
					for nx := max(x-1, 0); nx <= min(x+1, w-1); nx++ {
						if q := ny*g.Stride + nx; dark(q) {
							seen[q] = true
							stack = append(stack, q)
						}
					}
				}
			}
			if d.x1-d.x0 < limit && d.y1-d.y0 < limit {
				spots = append(spots, d)
			}
		}
	}
	return spots
}

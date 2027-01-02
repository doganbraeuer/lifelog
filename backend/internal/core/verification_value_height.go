package core

import "slices"

// A reading can put two printed rows into one line, above all where the page is tilted and
// the rows are narrow. Then the day of one row stands beside the values of the other one.
// What belongs together stands at one height, along the slope of the lines.

// slopeAt is the middle slope of the lines next to line l, so one that is two rows does not
// count; 0 if the page has too few that are long enough to show one.
func (r *valueReading) slopeAt(l int) float64 {
	if r.slopes == nil {
		r.slopes = r.slopesOfLines()
	}
	return r.slopes[l]
}

func (r *valueReading) slopesOfLines() []float64 {
	const next = 2 // so many lines above and below
	slopes := make([]float64, len(r.lines))
	for from, to := 0, 0; from < len(r.lines); from = to {
		var long []int // lines of this page
		own := map[int]float64{}
		for to = from; to < len(r.lines) && r.page(r.lines[to][0]) == r.page(r.lines[from][0]); to++ {
			if on := r.footing(to); on[len(on)-1].X-on[0].X > longLine && !r.twoRows(to) {
				long, own[to] = append(long, to), slopeOf(on)
			}
		}
		if len(long) < minLongLines {
			continue
		}
		for l := from; l < to; l++ {
			at, _ := slices.BinarySearch(long, l)
			var near []float64
			for _, k := range long[max(0, at-next):min(len(long), at+next+1)] {
				near = append(near, own[k])
			}
			slices.Sort(near)
			slopes[l] = near[len(near)/2]
		}
	}
	return slopes
}

// sameHeight: as much of two words has to stand at one height if they are to belong
// together. Beside a cell of two lines the next one is often printed half a line lower.
const sameHeight = 0.2

// asHigh: does a word with this box stand at the height of the tokens of m, along the slope
// of the lines?
func (r *valueReading) asHigh(m match, b Box) bool {
	a := r.spanOf(m)
	a.Y += r.slopeAt(r.lineOf[m.first]) * (b.X + b.W/2 - a.X - a.W/2)
	return min(a.Y+a.H, b.Y+b.H)-max(a.Y, b.Y) >= sameHeight*min(a.H, b.H)
}

// standIn is what shows the height of line l, a line of the printed row of the value at m:
// the value itself, or in another line than its own the word nearest to box in its column.
func (r *valueReading) standIn(m match, l int, box Box) match {
	if l == r.lineOf[m.first] {
		return m
	}
	near, far := match{r.lines[l][0], r.lines[l][0]}, 2.0 // wider than the page
	for t := r.lines[l][0]; t <= r.lines[l][1]; t++ {
		w := r.words[r.tokens[t].word].Box
		if d := max(w.X-box.X-box.W, box.X-w.X-w.W); d < far {
			near, far = match{t, t}, d
		}
	}
	return near
}

// sameRow: does a word of reading o, in the line that l is there, stand at the height of the
// value at m? Line l is one of the printed row of the value.
func (r *valueReading) sameRow(m match, l int, o *valueReading, word match) bool {
	box := o.spanOf(word)
	return r.asHigh(r.standIn(m, l, box), box)
}

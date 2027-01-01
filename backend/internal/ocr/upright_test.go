package ocr

import (
	"bytes"
	"fmt"
	"image"
	"image/draw"
	"math"
	"slices"
	"testing"

	"golang.org/x/image/font"
	"golang.org/x/image/font/gofont/gobold"
	"golang.org/x/image/font/gofont/goregular"
	"golang.org/x/image/font/opentype"
	"golang.org/x/image/math/fixed"
)

// value is a printed number in bold and the unit close behind it, which is never in
// italics.
type value struct {
	number, unit string
	lean         float64 // degrees
}

func faceOf(t *testing.T, ttf []byte, size float64) font.Face {
	t.Helper()
	f, err := opentype.Parse(ttf)
	if err != nil {
		t.Fatal(err)
	}
	face, err := opentype.NewFace(f, &opentype.FaceOptions{Size: size, DPI: 300})
	if err != nil {
		t.Fatal(err)
	}
	return face
}

// valuesPage prints the values below each other in this size (points) and returns
// where their numbers stand.
func valuesPage(t *testing.T, size float64, values []value) (*image.Gray, []image.Rectangle) {
	t.Helper()
	bold, regular := faceOf(t, gobold.TTF, size), faceOf(t, goregular.TTF, size)
	gap := int(size * 1.5) // before the unit
	g := image.NewGray(image.Rect(0, 0, 2480, 3508))
	draw.Draw(g, g.Rect, image.White, image.Point{}, draw.Src)
	var places []image.Rectangle
	for i, v := range values {
		const x = 900
		y := 300 + i*100
		wide := font.MeasureString(bold, v.number).Ceil()
		one := image.NewGray(image.Rect(x-10, y-50, x+wide+40, y+20))
		draw.Draw(one, one.Rect, image.White, image.Point{}, draw.Src)
		d := font.Drawer{Dst: one, Src: image.Black, Face: bold, Dot: fixed.P(x, y)}
		d.DrawString(v.number)
		tan := math.Tan(v.lean * math.Pi / 180)
		for py := one.Rect.Min.Y; py < one.Rect.Max.Y; py++ {
			for px := one.Rect.Min.X; px < one.Rect.Max.X; px++ {
				from := float64(px) - tan*float64(y-py)
				left := math.Floor(from)
				at := func(x int) float64 {
					if x < one.Rect.Min.X || x >= one.Rect.Max.X {
						return 255
					}
					return float64(one.GrayAt(x, py).Y)
				}
				g.Pix[py*g.Stride+px] = uint8(at(int(left))*(1-from+left) + at(int(left)+1)*(from-left) + 0.5)
			}
		}
		places = append(places, image.Rect(x-10, y-50, x+wide+gap-3, y+20))
		d = font.Drawer{Dst: g, Src: image.Black, Face: regular, Dot: fixed.P(x+wide+gap, y)}
		d.DrawString(v.unit)
	}
	return g, places
}

// addSpecks strews the grain of the paper over the page, also between the digits and
// before the unit: spots of 1 to 3 by 1 to 2 pixels that touch no print.
func addSpecks(g *image.Gray) {
	for i, y := 0, 200; y < 1200; y += 6 {
		for x := 850 + y%7; x < 1200; x += 7 {
			i++
			speck := image.Rect(x, y, x+1+i%3, y+1+i/3%2)
			free := true
			for py := speck.Min.Y - 2; py < speck.Max.Y+2; py++ {
				for px := speck.Min.X - 2; px < speck.Max.X+2; px++ {
					free = free && g.GrayAt(px, py).Y == 255
				}
			}
			if free {
				draw.Draw(g, speck, image.Black, image.Point{}, draw.Src)
			}
		}
	}
}

func TestUpright_ValuesInItalics(t *testing.T) {
	const normal, small = 10, 7 // points; the digits are 30 and 21 pixels high
	tests := []struct {
		lean, size float64
		specks     bool
	}{
		{9, normal, false}, {12, normal, false}, {17, normal, false}, {12, small, false},
		{9, normal, true}, {12, normal, true}, {17, normal, true}, {12, small, true},
	}
	for _, tt := range tests {
		lean := tt.lean
		t.Run(fmt.Sprintf("%v degrees, %v points, specks %v", lean, tt.size, tt.specks), func(t *testing.T) {
			values := []value{{"12,1", "G/l", lean}, {"21", "mg/dl", lean}, {"1,17", "mg/dl", lean}, {"141", "mmol/l", lean}, {"3,58", "g/dl", lean}, {"25,4", "fl", lean},
				{"71", "µg/dl", 0}, {"17", "/nl", 0}} // two that stand upright
			g, places := valuesPage(t, tt.size, values)
			if tt.specks {
				addSpecks(g)
			}
			before := slices.Clone(g.Pix)
			for i := range values {
				values[i].lean = 0
			}
			straight, _ := valuesPage(t, tt.size, values)
			if n := upright(g); n != 6 {
				t.Errorf("%d values set upright, want the 6 in italics", n)
			}
			for i, p := range places {
				var ink, off int
				for y := p.Min.Y; y < p.Max.Y; y++ {
					for x := p.Min.X; x < p.Max.X; x++ {
						if straight.GrayAt(x, y).Y < 100 {
							ink++
							shift := 0 // a word turns around its middle, 15 pixels above the line at 10 points
							if i < 6 {
								shift = int(math.Round(math.Tan(lean*math.Pi/180) * 1.5 * tt.size))
							}
							if !darkNear(g, x+shift, y, 1) {
								off++
							}
						}
					}
				}
				if 10*off > ink {
					t.Errorf("%s: %d of %d dark points missing in the upright one", values[i].number, off, ink)
				}
			}
			for y := range g.Rect.Dy() {
				for x := range g.Rect.Dx() {
					inValue := slices.ContainsFunc(places, func(p image.Rectangle) bool { return image.Pt(x, y).In(p) })
					if k := y*g.Stride + x; !inValue && g.Pix[k] != before[k] {
						t.Fatalf("the point %d,%d outside of the values has changed", x, y)
					}
				}
			}
		})
	}
}

func darkNear(g *image.Gray, x, y, reach int) bool {
	for d := -reach; d <= reach; d++ {
		if g.GrayAt(x+d, y).Y < 160 {
			return true
		}
	}
	return false
}

// The stem of a 7 and a slash lean on every page.
func TestUpright_LeavesOtherPagesAsTheyAre(t *testing.T) {
	tests := map[string][]value{
		"many sevens": {{"77", "U/l", 0}, {"7,7", "mg/dl", 0}, {"777", "/nl", 0}, {"71", "%", 0}, {"17", "U/l", 0}, {"7/7", "g/l", 0}, {"47", "G/l", 0}, {"1/2", "", 0}, {"72", "g/l", 0}},
		"two leaning": {{"12,1", "G/l", 12}, {"3,58", "mg/dl", 12}, {"141", "mmol/l", 0}, {"77", "U/l", 0}},
	}
	for name, values := range tests {
		for _, specks := range []bool{false, true} {
			g, _ := valuesPage(t, 10, values)
			if specks {
				addSpecks(g)
			}
			before := slices.Clone(g.Pix)
			if n := upright(g); n != 0 || !bytes.Equal(g.Pix, before) {
				t.Errorf("%s, specks %v: %d words set upright, the page must stay as it is", name, specks, n)
			}
		}
	}
}

// What follows a point or a comma belongs to the number, however small the print is;
// what follows a speck does not.
func TestPrintedWords_SignsAndSpecks(t *testing.T) {
	for _, size := range []float64{3.6, 4, 5, 6, 8, 10, 14} { // 3.6: letterPart
		for _, photo := range []bool{false, true} {
			for _, specks := range []bool{false, true} {
				if specks && size < 6 {
					continue // there a speck is as large as a point
				}
				g, _ := valuesPage(t, size, []value{{"", "12.71 mg/dl", 0}, {"", "12,71 mg/dl", 0}, {"", "12-71 mg/dl", 0}})
				if photo {
					g = blurred(g)
				}
				if specks {
					addSpecks(g)
				}
				words := printedWords(g)
				for i, sign := range []string{"point", "comma", "hyphen"} {
					if photo && sign == "hyphen" {
						continue // blurred, it reaches above the middle of the digits
					}
					k := slices.IndexFunc(words, func(w printedWord) bool { return w.x0 < 940 && w.y0 < 300+i*100 && w.base > 290+i*100 })
					if k < 0 || len(words[k].letters) < 4 {
						t.Errorf("%v points, photo %v, specks %v, %s: the number is no word", size, photo, specks, sign)
						continue
					}
					cuts := words[k].cuts
					if cuts[1] == 0 || cuts[2] != 0 || cuts[3] == 0 || len(cuts) > 4 && cuts[4] == 0 {
						t.Errorf("%v points, photo %v, specks %v, %s: it may end before %v, want everywhere but behind the sign", size, photo, specks, sign, cuts)
					}
				}
			}
		}
	}
}

// A bold comma is half as high as its digits and more.
func TestPrintedWords_TallComma(t *testing.T) {
	g, _ := valuesPage(t, 8, []value{{"12,71", "", 0}})
	if words := printedWords(g); len(words) != 1 || len(words[0].letters) != 4 || words[0].cuts[2] != 0 {
		t.Errorf("%d words, want one of four digits that does not end at its comma", len(words))
	}
}

// blurred: every point is the mean of the nine around it, as in a photo.
func blurred(g *image.Gray) *image.Gray {
	out := image.NewGray(g.Rect)
	draw.Draw(out, out.Rect, image.White, image.Point{}, draw.Src)
	for y := 1; y < g.Rect.Dy()-1; y++ {
		for x := 1; x < g.Rect.Dx()-1; x++ {
			sum := 0
			for d := range 9 {
				sum += int(g.Pix[(y+d/3-1)*g.Stride+x+d%3-1])
			}
			out.Pix[y*out.Stride+x] = uint8(sum / 9)
		}
	}
	return out
}

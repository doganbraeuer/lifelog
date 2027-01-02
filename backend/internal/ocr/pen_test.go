package ocr

import (
	"image"
	"image/color"
	"image/draw"
	"math"
	"testing"
)

// The page of these tests has the size of A4 at 200 dpi: a stroke of a pen is at
// least 26 pixels long and at most 9 thick.
var (
	penBlue  = color.RGBA{45, 60, 150, 255}
	penGreen = color.RGBA{30, 120, 70, 255}
	penRed   = color.RGBA{190, 30, 40, 255}
	printed  = color.RGBA{25, 25, 25, 255}
)

func penPage(paper color.Color) *image.RGBA {
	img := image.NewRGBA(image.Rect(0, 0, 1654, 2339))
	draw.Draw(img, img.Rect, image.NewUniform(paper), image.Point{}, draw.Src)
	return img
}

func fill(img *image.RGBA, c color.Color, x0, y0, x1, y1 int) {
	draw.Draw(img, image.Rect(x0, y0, x1, y1), image.NewUniform(c), image.Point{}, draw.Src)
}

// word draws letters as a printer does: small, apart from each other.
func word(img *image.RGBA, c color.Color, x, y, letters int) {
	for i := range letters {
		fill(img, c, x+i*16, y, x+i*16+4, y+20)
		fill(img, c, x+i*16, y+8, x+i*16+11, y+12)
	}
}

// circle draws around a value with a pen, where there is no print.
func circle(img *image.RGBA, c color.RGBA, cx, cy, rx, ry float64) {
	for a := 0.0; a < 2*math.Pi; a += 0.002 {
		x, y := int(cx+rx*math.Cos(a)), int(cy+ry*math.Sin(a))
		for dy := range 5 {
			for dx := range 5 {
				if img.RGBAAt(x+dx, y+dy) != printed {
					img.SetRGBA(x+dx, y+dy, c)
				}
			}
		}
	}
}

func erased(img *image.RGBA) *image.Gray {
	g := image.NewGray(img.Rect)
	draw.Draw(g, g.Rect, img, image.Point{}, draw.Src)
	erasePen(g, img)
	return g
}

// dark counts the pixels darker than the middle between print and paper.
func dark(g *image.Gray, x0, y0, x1, y1 int) int {
	n := 0
	for y := y0; y < y1; y++ {
		for x := x0; x < x1; x++ {
			if g.GrayAt(x, y).Y < 150 {
				n++
			}
		}
	}
	return n
}

// What was drawn with a pen goes, the print under and beside it stays. Red stays:
// laboratories print values outside the range in red.
func TestErasePen_StrokesGoPrintStays(t *testing.T) {
	papers := map[string]color.RGBA{"white": {255, 255, 255, 255}, "warm light": {225, 200, 165, 255}, "shadow": {140, 138, 150, 255}, "cool light": {150, 172, 205, 255}}
	for name, paper := range papers {
		for _, pen := range []color.RGBA{penBlue, penGreen} {
			img := penPage(paper)
			if name == "shadow" {
				pen = color.RGBA{pen.R / 2, pen.G / 2, pen.B * 2 / 3, 255}
			}
			word(img, printed, 200, 400, 6)
			want := dark(erased(img), 0, 0, 1654, 2339)
			circle(img, pen, 245, 408, 70, 12) // through the word
			fill(img, pen, 190, 440, 320, 445) // a line under it
			fill(img, pen, 330, 441, 334, 445) // its end, apart
			if got := dark(erased(img), 0, 0, 1654, 2339); got != want {
				t.Errorf("%s, pen %v: %d dark pixels, want the %d of the print", name, pen, got, want)
			}
			img = penPage(paper)
			circle(img, penRed, 245, 410, 70, 40)
			if dark(erased(img), 0, 0, 1654, 2339) == 0 && name != "shadow" {
				t.Errorf("%s: red is gone", name)
			}
		}
	}
}

// Print in blue is no pen: small letters, big ones, the filled head of a table.
func TestErasePen_ColouredPrintStays(t *testing.T) {
	pages := map[string]func(img *image.RGBA){
		"every word in blue": func(img *image.RGBA) {
			for row := range 20 {
				word(img, penBlue, 200, 400+row*40, 8)
			}
		},
		"every word in blue, and a line": func(img *image.RGBA) {
			fill(img, penBlue, 200, 385, 900, 389)
			for row := range 20 {
				word(img, penBlue, 200, 400+row*40, 8)
			}
		},
		"a big name and the units in blue": func(img *image.RGBA) {
			for i := range 8 {
				fill(img, penBlue, 200+i*70, 100, 216+i*70, 160)
				fill(img, penBlue, 200+i*70, 120, 250+i*70, 136)
			}
			word(img, penBlue, 900, 400, 3)
		},
		"the head of a table": func(img *image.RGBA) {
			fill(img, penBlue, 200, 300, 1400, 350)
			word(img, color.White, 220, 315, 8)
			word(img, penBlue, 900, 400, 3)
		},
		"one value in blue": func(img *image.RGBA) { word(img, penBlue, 200, 400, 4) },
	}
	for name, drawn := range pages {
		img := penPage(color.White)
		drawn(img)
		before := image.NewGray(img.Rect)
		draw.Draw(before, before.Rect, img, image.Point{}, draw.Src)
		after := erased(img)
		for i := range before.Pix {
			if before.Pix[i] != after.Pix[i] {
				t.Errorf("%s: something is gone", name)
				break
			}
		}
	}
}

// A stroke has pale edges; left alone they are thin double lines.
func TestErasePen_PaleEdgesGo(t *testing.T) {
	img := penPage(color.White)
	fill(img, color.RGBA{192, 197, 224, 255}, 200, 439, 600, 446)
	fill(img, penBlue, 200, 440, 600, 445)
	g := erased(img)
	for i, v := range g.Pix {
		if v < 250 {
			t.Fatalf("tone %d is left at %d, %d", v, i%g.Stride, i/g.Stride)
		}
	}
}

// A blue letter far from the strokes of a pen stays.
func TestErasePen_ColouredPrintAwayFromThePen(t *testing.T) {
	img := penPage(color.White)
	word(img, penBlue, 900, 400, 3)
	want := dark(erased(img), 880, 380, 1000, 440)
	circle(img, penBlue, 245, 1000, 150, 80)
	g := erased(img)
	if got := dark(g, 880, 380, 1000, 440); got != want {
		t.Errorf("%d dark pixels of the word, want %d", got, want)
	}
	if n := dark(g, 50, 900, 500, 1100); n != 0 {
		t.Errorf("%d dark pixels of the circle are left", n)
	}
}

func TestErasePen_Grey(t *testing.T) {
	g := image.NewGray(image.Rect(0, 0, 400, 400))
	for i := range g.Pix {
		g.Pix[i] = uint8(i)
	}
	want := string(g.Pix)
	erasePen(g, g)
	if string(g.Pix) != want {
		t.Error("a grey page has no colour to take away")
	}
}

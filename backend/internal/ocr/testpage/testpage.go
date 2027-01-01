// Package testpage draws invented pages for the tests of the OCR: an A4 page at
// 300 dpi with a table, as a shop or a club could print it.
package testpage

import (
	"bytes"
	"image"
	"image/color"
	"image/draw"
	"image/png"
	"math"

	xdraw "golang.org/x/image/draw"
	"golang.org/x/image/font"
	"golang.org/x/image/font/gofont/goregular"
	"golang.org/x/image/font/opentype"
	"golang.org/x/image/math/f64"
	"golang.org/x/image/math/fixed"
)

// Width and Height of a page in pixels.
const Width, Height = 2480, 3508

// Page says how a table is printed.
type Page struct {
	Rows    [][]string // cells, one column every ColumnWidth pixels from Left on
	Leaders bool       // dots between the first and the second cell
	Rules   bool       // ruled lines around every cell
	Tilt    float64    // degrees, positive: the lines fall to the right
	Dim     bool       // grey print on grey paper, darker to one side
}

const (
	Left, Top   = 250, 400
	ColumnWidth = 520
	RowHeight   = 90
	fontSize    = 11 // points
)

var regular = func() *opentype.Font {
	f, err := opentype.Parse(goregular.TTF)
	if err != nil {
		panic(err)
	}
	return f
}()

// face returns the font; one per use, it cannot be used by several goroutines.
func face() font.Face {
	fc, err := opentype.NewFace(regular, &opentype.FaceOptions{Size: fontSize, DPI: 300, Hinting: font.HintingNone})
	if err != nil {
		panic(err)
	}
	return fc
}

// Baseline of a row.
func Baseline(row int) int { return Top + row*RowHeight }

// TextWidth in pixels.
func TextWidth(s string) int { return font.MeasureString(face(), s).Ceil() }

// Draw prints the page.
func (p Page) Draw() *image.Gray {
	g := image.NewGray(image.Rect(0, 0, Width, Height))
	draw.Draw(g, g.Rect, image.White, image.Point{}, draw.Src)
	d := font.Drawer{Dst: g, Src: image.Black, Face: face()}
	for r, cells := range p.Rows {
		y := Baseline(r)
		for c, text := range cells {
			x := Left + c*ColumnWidth
			d.Dot = fixed.P(x, y)
			d.DrawString(text)
			if c == 0 && p.Leaders && len(cells) > 1 {
				for x += TextWidth(text) + 20; x+TextWidth(".") < Left+ColumnWidth-15; x += TextWidth(".") {
					d.Dot = fixed.P(x, y)
					d.DrawString(".")
				}
			}
		}
	}
	if p.Rules {
		right, bottom := Left+4*ColumnWidth-10, Baseline(len(p.Rows)-1)+30
		for r := 0; r <= len(p.Rows); r++ {
			fill(g, image.Rect(Left-10, Baseline(r)-60, right, Baseline(r)-57))
		}
		for c := 0; c <= 4; c++ {
			fill(g, image.Rect(Left+c*ColumnWidth-13, Baseline(0)-60, Left+c*ColumnWidth-10, bottom))
		}
	}
	if p.Tilt != 0 {
		g = tilt(g, p.Tilt)
	}
	if p.Dim {
		for y := 0; y < Height; y++ {
			for x := 0; x < Width; x++ {
				paper := 190 - 60*float64(x)/Width
				i := y*g.Stride + x
				g.Pix[i] = uint8(paper * (0.45 + 0.55*float64(g.Pix[i])/255))
			}
		}
	}
	return g
}

func fill(g *image.Gray, r image.Rectangle) {
	draw.Draw(g, r, image.NewUniform(color.Gray{Y: 40}), image.Point{}, draw.Src)
}

// tilt turns the page around its center.
func tilt(g *image.Gray, degrees float64) *image.Gray {
	dst := image.NewGray(g.Rect)
	draw.Draw(dst, dst.Rect, image.White, image.Point{}, draw.Src)
	s, c := math.Sincos(degrees * math.Pi / 180)
	w, h := float64(Width), float64(Height)
	xdraw.BiLinear.Transform(dst, f64.Aff3{c, -s, w/2 - c*w/2 + s*h/2, s, c, h/2 - s*w/2 - c*h/2}, g, g.Rect, draw.Src, nil)
	return dst
}

// Tilted returns where a point of the page stands after tilt.
func Tilted(x, y, degrees float64) (float64, float64) {
	s, c := math.Sincos(degrees * math.Pi / 180)
	dx, dy := x-Width/2, y-Height/2
	return Width/2 + c*dx - s*dy, Height/2 + s*dx + c*dy
}

// PNG encodes a page.
func PNG(img image.Image) []byte {
	var out bytes.Buffer
	if err := (&png.Encoder{CompressionLevel: png.BestSpeed}).Encode(&out, img); err != nil {
		panic(err)
	}
	return out.Bytes()
}

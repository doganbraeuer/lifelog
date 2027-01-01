package kinddoc

import (
	"bytes"
	"fmt"
	"hash/fnv"
	"image"
	"image/draw"
	"image/jpeg"
	"math"
	"math/rand/v2"
	"strings"

	"golang.org/x/image/font"
	"golang.org/x/image/math/fixed"
	"golang.org/x/image/vector"
	"golang.org/x/text/encoding/charmap"

	"lifelog/backend/internal/core"
)

// How a case can look ("looks" in its head).
const (
	LookClean = "clean" // a PDF with its text
	LookScan  = "scan"  // a PDF with a grey, slightly tilted picture of the page
	LookPhoto = "photo" // a JPEG: the page on a table, from the side, darker towards one corner
	LookNote  = "note"  // typed or dictated text, no page
)

// Looks are all of them.
var Looks = []string{LookClean, LookScan, LookPhoto, LookNote}

// Document is a file made from a case.
type Document struct {
	Name     string // of the file, e.g. "health_infusion_card_photo.jpg"
	MimeType string
	Data     []byte
}

// Make returns the case in one of its looks. The same case gives the same bytes on
// one machine. Another processor may round single pixels in another way, so no
// test compares a document with a stored one.
func (c Case) Make(look string) (Document, error) {
	name := strings.Join([]string{c.Module, c.Kind, c.Name}, "_")
	if c.Variant > 0 {
		name += fmt.Sprint("_", c.Variant)
	}
	name += "_" + look
	if look == LookNote {
		return Document{name + ".txt", core.MimeText, []byte(c.note())}, nil
	}
	r := c.random(look)
	size := normalSize
	if c.Variant > 0 && look != LookClean {
		size = maxSize - 1.5*r.Float64()
	}
	p, err := c.layout(size)
	if err != nil {
		return Document{}, err // Parse has tried the largest size
	}
	dpi := func(normal float64, other ...float64) float64 {
		if c.Variant == 0 {
			return normal
		}
		return other[r.IntN(len(other))]
	}
	var data []byte
	switch look {
	case LookClean:
		return Document{name + ".pdf", core.MimePDF, p.pdf()}, nil
	case LookScan:
		data, err = scan(p.picture(dpi(200, 150, 200, 300)), r)
		return Document{name + ".pdf", core.MimePDF, data}, err
	case LookPhoto:
		data, err = photo(p.picture(dpi(170, 150, 170, 200)), r)
		return Document{name + ".jpg", core.MimeJPEG, data}, err
	}
	return Document{}, fmt.Errorf("no look %q", look)
}

// random returns the random numbers of a case for one purpose: always the same,
// and independent of which other documents are made.
func (c Case) random(purpose string) *rand.Rand {
	h := fnv.New64a()
	fmt.Fprint(h, c.Module, "/", c.Kind, "/", c.Name, "/", c.Variant, "/", purpose)
	return rand.New(rand.NewPCG(h.Sum64(), 0))
}

// note is the case as plain text.
func (c Case) note() string {
	var b strings.Builder
	for _, l := range c.lines {
		b.WriteString(strings.TrimPrefix(l.text, "# ") + "\n")
	}
	return b.String()
}

// picture prints the page.
func (p sheet) picture(dpi float64) *image.Gray {
	s := dpi / 72
	g := image.NewGray(image.Rect(0, 0, int(pageWidth*s), int(pageHeight*s)))
	draw.Draw(g, g.Rect, image.White, image.Point{}, draw.Src)
	fill := func(x0, y0, x1, y1 float64, thick int) {
		x, y := int(x0*s), int(y0*s)
		draw.Draw(g, image.Rect(x, y, max(int(x1*s), x+thick), max(int(y1*s), y+thick)), image.Black, image.Point{}, draw.Src)
	}
	for _, r := range p.rules {
		if !r.dotted {
			fill(r.x0, r.y0, r.x1, r.y1, max(int(dpi/100), 1))
			continue
		}
		for x := r.x0; x < r.x1; x += dotStep {
			fill(x, r.y0, x, r.y0, max(int(math.Round(dotSize*s)), 1))
		}
	}
	for _, t := range p.texts {
		if t.italics {
			drawItalics(g, t, s, dpi)
			continue
		}
		d := font.Drawer{Dst: g, Src: image.Black, Face: newFace(t.font, t.size, dpi),
			Dot: fixed.Point26_6{X: fixed.Int26_6(t.x * s * 64), Y: fixed.Int26_6(t.y * s * 64)}}
		d.DrawString(t.s)
	}
	return g
}

// slant of italics: to the right by this part of the height, 17 degrees.
const slant = 0.3057

// drawItalics prints a text upright on a sheet of its own, slants that and lays it
// onto the page.
func drawItalics(g *image.Gray, t text, s, dpi float64) {
	face, em := newFace(t.font, t.size, dpi), t.size*s
	left, base := int(em), int(em*1.2)
	w, h := font.MeasureString(face, t.s).Ceil()+2*left, base+left/2
	one := image.NewGray(image.Rect(0, 0, w, h))
	draw.Draw(one, one.Rect, image.White, image.Point{}, draw.Src)
	d := font.Drawer{Dst: one, Src: image.Black, Face: face, Dot: fixed.P(left, base)}
	for _, r := range t.s {
		if r == '1' {
			drawOne(one, float64(d.Dot.X)/64, float64(base), em)
			d.Dot.X += font.MeasureString(face, "1")
			continue
		}
		d.DrawString(string(r))
	}
	one = warp(one, w, h, 255, func(x, y float64) (float64, float64) { return x - (float64(base)-y)*slant, y })
	x0, y0 := int(t.x*s)-left, int(t.y*s)-base
	for y := range h {
		for x := range w {
			if image.Pt(x0+x, y0+y).In(g.Rect) {
				i := (y0+y)*g.Stride + x0 + x
				g.Pix[i] = min(g.Pix[i], one.Pix[y*one.Stride+x])
			}
		}
	}
}

// drawOne prints a 1 without a foot, as many italics have it. The text recognition
// takes it for a 7 when it leans. The 1 of the font has a foot and shows nothing.
func drawOne(g *image.Gray, x, base, em float64) {
	z := vector.NewRasterizer(g.Rect.Dx(), g.Rect.Dy())
	for i, p := range [][2]float64{{0.39, 0}, {0.39, 0.72}, {0.28, 0.72}, {0.20, 0.61}, {0.08, 0.54}, {0.08, 0.41}, {0.18, 0.45}, {0.25, 0.52}, {0.25, 0}} {
		px, py := float32(x+p[0]*em), float32(base-p[1]*em)
		if i == 0 {
			z.MoveTo(px, py)
		} else {
			z.LineTo(px, py)
		}
	}
	z.ClosePath()
	z.Draw(g, g.Rect, image.Black, image.Point{})
}

// warp draws every pixel of a new picture from the place in g that from says.
// Outside of g it is paper.
func warp(g *image.Gray, w, h int, paper uint8, from func(x, y float64) (float64, float64)) *image.Gray {
	out := image.NewGray(image.Rect(0, 0, w, h))
	at := func(x, y int) float64 {
		if x < 0 || y < 0 || x >= g.Rect.Dx() || y >= g.Rect.Dy() {
			return float64(paper)
		}
		return float64(g.Pix[y*g.Stride+x])
	}
	for y := range h {
		for x := range w {
			sx, sy := from(float64(x), float64(y))
			x0, y0 := math.Floor(sx), math.Floor(sy)
			fx, fy, ix, iy := sx-x0, sy-y0, int(x0), int(y0)
			v := (at(ix, iy)*(1-fx)+at(ix+1, iy)*fx)*(1-fy) + (at(ix, iy+1)*(1-fx)+at(ix+1, iy+1)*fx)*fy
			out.Pix[y*out.Stride+x] = uint8(v + 0.5)
		}
	}
	return out
}

// develop changes the light of every pixel and adds noise.
func develop(g *image.Gray, r *rand.Rand, noise float64, light func(x, y int, v float64) float64) {
	for y := range g.Rect.Dy() {
		for x := range g.Rect.Dx() {
			i := y*g.Stride + x
			g.Pix[i] = uint8(min(max(light(x, y, float64(g.Pix[i]))+noise*r.NormFloat64(), 0), 255))
		}
	}
}

func scan(g *image.Gray, r *rand.Rand) ([]byte, error) {
	s, c := math.Sincos((r.Float64()*1.6 - 0.8) * math.Pi / 180)
	cx, cy := float64(g.Rect.Dx())/2, float64(g.Rect.Dy())/2
	g = warp(g, g.Rect.Dx(), g.Rect.Dy(), 255, func(x, y float64) (float64, float64) {
		x, y = x-cx, y-cy
		return cx + c*x + s*y, cy - s*x + c*y
	})
	develop(g, r, 6, func(_, _ int, v float64) float64 { return v*0.86 + 12 })
	var jpg bytes.Buffer
	if err := jpeg.Encode(&jpg, g, &jpeg.Options{Quality: 60}); err != nil {
		return nil, err
	}
	return pdfFile(fmt.Sprintf("q %g 0 0 %g 0 0 cm /Im0 Do Q", pageWidth, pageHeight), jpg.Bytes(), g.Rect.Dx(), g.Rect.Dy()), nil
}

func photo(g *image.Gray, r *rand.Rand) ([]byte, error) {
	w, h := float64(g.Rect.Dx()), float64(g.Rect.Dy())
	border, off := 0.07*h, 0.018*w // of the table around the page, of its corners
	outW, outH := int(w+2*border), int(h+2*border)
	cx, cy := float64(outW)/2, float64(outH)/2
	s, c := math.Sincos((r.Float64()*3.2 - 1.6) * math.Pi / 180)
	var to [4][2]float64
	for i, p := range [4][2]float64{{off, 0}, {w - off*0.4, off * 0.7}, {w, h}, {0, h - off*0.5}} {
		x, y := p[0]+border-cx, p[1]+border-cy
		to[i] = [2]float64{cx + c*x - s*y, cy + s*x + c*y}
	}
	g = warp(g, outW, outH, 120, perspective(to, w, h))
	dark := 0.2 + 0.2*r.Float64()
	develop(g, r, 3.5, func(x, y int, v float64) float64 {
		corner := (float64(x)/float64(outW) + float64(y)/float64(outH) - 0.7) / 1.3
		return v * 0.97 * (1 - dark*min(max(corner, 0), 1))
	})
	var jpg bytes.Buffer
	err := jpeg.Encode(&jpg, g, &jpeg.Options{Quality: 80})
	return jpg.Bytes(), err
}

// perspective returns the way back from a picture, in which the corners of a
// w × h page stand at to, to the page (Heckbert, unit square to quadrilateral,
// inverted).
func perspective(to [4][2]float64, w, h float64) func(x, y float64) (float64, float64) {
	x0, y0, x1, y1, x2, y2, x3, y3 := to[0][0], to[0][1], to[1][0], to[1][1], to[2][0], to[2][1], to[3][0], to[3][1]
	dx1, dx2, sx := x1-x2, x3-x2, x0-x1+x2-x3
	dy1, dy2, sy := y1-y2, y3-y2, y0-y1+y2-y3
	den := dx1*dy2 - dx2*dy1
	g, k := (sx*dy2-dx2*sy)/den, (dx1*sy-sx*dy1)/den
	a, b, c := x1-x0+g*x1, x3-x0+k*x3, x0
	d, e, f := y1-y0+g*y1, y3-y0+k*y3, y0
	return func(x, y float64) (float64, float64) {
		u := (e-f*k)*x + (c*k-b)*y + (b*f - c*e)
		v := (f*g-d)*x + (a-c*g)*y + (c*d - a*f)
		q := (d*k-e*g)*x + (b*g-a*k)*y + (a*e - b*d)
		return u / q * w, v / q * h
	}
}

// pdf writes the page with its text.
func (p sheet) pdf() []byte {
	var b strings.Builder
	for _, r := range p.rules {
		dash, thick := "[]", 1.0
		if r.dotted {
			dash, thick = fmt.Sprintf("[%g %g]", dotSize, dotStep-dotSize), dotSize
		}
		fmt.Fprintf(&b, "%s 0 d %g w %.2f %.2f m %.2f %.2f l S\n", dash, thick, r.x0, pageHeight-r.y0, r.x1, pageHeight-r.y1)
	}
	for _, t := range p.texts {
		name := "F1"
		if t.font == bold {
			name = "F2"
		}
		lean := 0.0
		if t.italics {
			lean = slant
		}
		fmt.Fprintf(&b, "BT /%s %.2f Tf 1 0 %g 1 %.2f %.2f Tm (%s) Tj ET\n", name, t.size, lean, t.x, pageHeight-t.y, winAnsi(t.s))
	}
	return pdfFile(b.String(), nil, 0, 0)
}

// winAnsi encodes a text for the fonts of pdfFile. Case.printable has refused
// what they do not have.
func winAnsi(s string) string {
	var b strings.Builder
	for _, r := range s {
		c, _ := charmap.Windows1252.EncodeRune(r)
		if strings.IndexByte(`()\`, c) >= 0 {
			b.WriteByte('\\')
		}
		b.WriteByte(c)
	}
	return b.String()
}

// pdfFile is a PDF with one page. jpg: a picture that content can draw as Im0.
func pdfFile(content string, jpg []byte, w, h int) []byte {
	var out bytes.Buffer
	var offsets []int
	obj := func(format string, args ...any) {
		offsets = append(offsets, out.Len())
		fmt.Fprintf(&out, "%d 0 obj\n", len(offsets))
		fmt.Fprintf(&out, format, args...)
		out.WriteString("\nendobj\n")
	}
	out.WriteString("%PDF-1.4\n")
	obj("<< /Type /Catalog /Pages 2 0 R >>")
	obj("<< /Type /Pages /Kids [3 0 R] /Count 1 >>")
	picture := ""
	if jpg != nil {
		picture = "/XObject << /Im0 7 0 R >> "
	}
	obj("<< /Type /Page /Parent 2 0 R /MediaBox [0 0 %g %g] /Resources << %s/Font << /F1 5 0 R /F2 6 0 R >> >> /Contents 4 0 R >>", pageWidth, pageHeight, picture)
	obj("<< /Length %d >>\nstream\n%s\nendstream", len(content), content)
	obj("<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica /Encoding /WinAnsiEncoding >>")
	obj("<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica-Bold /Encoding /WinAnsiEncoding >>")
	if jpg != nil {
		obj("<< /Type /XObject /Subtype /Image /Width %d /Height %d /ColorSpace /DeviceGray /BitsPerComponent 8 /Filter /DCTDecode /Length %d >>\nstream\n%s\nendstream", w, h, len(jpg), jpg)
	}
	xref := out.Len()
	fmt.Fprintf(&out, "xref\n0 %d\n0000000000 65535 f \n", len(offsets)+1)
	for _, o := range offsets {
		fmt.Fprintf(&out, "%010d 00000 n \n", o)
	}
	fmt.Fprintf(&out, "trailer\n<< /Size %d /Root 1 0 R >>\nstartxref\n%d\n%%%%EOF\n", len(offsets)+1, xref)
	return out.Bytes()
}

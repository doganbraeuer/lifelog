package poppler

import (
	"bytes"
	"context"
	"image"
	"image/color"
	"image/png"
	"math"
	"os"
	"slices"
	"strconv"
	"testing"

	"lifelog/backend/internal/core"
)

// bboxSample is shortened output of pdftotext -bbox-layout: page 1 with two
// lines (one in a second block), page 2 without text.
const bboxSample = `<!DOCTYPE html PUBLIC "-//W3C//DTD XHTML 1.0 Transitional//EN" "http://www.w3.org/TR/xhtml1/DTD/xhtml1-transitional.dtd"><html xmlns="http://www.w3.org/1999/xhtml">
<head>
<title>untitled</title>
<meta name="Producer" content="ReportLab PDF Library - (opensource)"/>
</head>
<body>
<doc>
  <page width="600.000000" height="800.000000">
    <flow>
      <block xMin="60" yMin="40" xMax="300" yMax="56">
        <line xMin="60" yMin="40" xMax="300" yMax="56">
          <word xMin="60.000000" yMin="40.000000" xMax="120.000000" yMax="56.000000">Labor</word>
          <word xMin="126.000000" yMin="40.000000" xMax="186.000000" yMax="56.000000">Muster&amp;Co</word>
        </line>
      </block>
      <block xMin="60" yMin="80" xMax="300" yMax="90">
        <line xMin="60" yMin="80" xMax="300" yMax="90">
          <word xMin="60.000000" yMin="80.000000" xMax="90.000000" yMax="90.000000">14,2</word>
          <word xMin="96.000000" yMin="80.000000" xMax="120.000000" yMax="90.000000">g/dl</word>
        </line>
      </block>
    </flow>
  </page>
  <page width="600.000000" height="800.000000">
  </page>
</doc>
</body>
</html>
`

func TestParseBBoxLayout(t *testing.T) {
	pages, err := parseBBoxLayout([]byte(bboxSample))
	if err != nil {
		t.Fatal(err)
	}
	if len(pages) != 2 || pages[0].Width != 600 || pages[0].Height != 800 {
		t.Fatalf("pages %+v", pages)
	}
	if pages[1].Words == nil || len(pages[1].Words) != 0 {
		t.Errorf("page 2: %#v, want empty list", pages[1].Words)
	}
	w := pages[0].Words
	var texts []string
	for _, x := range w {
		texts = append(texts, x.Text)
		if x.Source != core.SourcePDFText || x.Confidence != 0 {
			t.Errorf("%q: source %q, confidence %v", x.Text, x.Source, x.Confidence)
		}
	}
	if !slices.Equal(texts, []string{"Labor", "Muster&Co", "14,2", "g/dl"}) {
		t.Errorf("texts %q", texts)
	}
	if w[0].Line != 0 || w[1].Line != 0 || w[2].Line != 1 || w[3].Line != 1 {
		t.Errorf("lines %d %d %d %d", w[0].Line, w[1].Line, w[2].Line, w[3].Line)
	}
	want := core.Box{X: 0.1, Y: 0.05, W: 0.1, H: 0.02}
	if b := w[0].Box; !near(b, want) {
		t.Errorf("box %+v, want %+v", b, want)
	}
}

func near(a, b core.Box) bool {
	const eps = 1e-9
	return math.Abs(a.X-b.X) < eps && math.Abs(a.Y-b.Y) < eps && math.Abs(a.W-b.W) < eps && math.Abs(a.H-b.H) < eps
}

func TestParseBBoxLayout_Invalid(t *testing.T) {
	if _, err := parseBBoxLayout([]byte("<html><body><doc><page>")); err == nil {
		t.Error("no error for cut-off output")
	}
}

func TestParseVersion(t *testing.T) {
	out := "pdftotext version 26.11.0\nCopyright 2005-2026 The Poppler Developers\n"
	if got := parseVersion(out); got != "26.11.0" {
		t.Errorf("got %q", got)
	}
	if got := parseVersion("something else"); got != "unknown" {
		t.Errorf("got %q", got)
	}
}

func TestPictureAreas(t *testing.T) {
	list := `page   num  type   width height color comp bpc  enc interp  object ID x-ppi y-ppi size ratio
--------------------------------------------------------------------------------------------
   1     0 image    2480  1754  rgb     3   8  jpeg   no         4  0   300   300 1234K 1.0%
   1     1 image    2480  1754  rgb     3   8  jpeg   no         5  0   300   300 1234K 1.0%
   1     2 smask    2480  3508  gray    1   8  jpeg   no         6  0   300   300 1234K 1.0%
   3     3 image     100   100  gray    1   8  image  no         7  0     0     0  10K 1.0%
   4     4 image     100    50  gray    1   8  image  no   [inline]    100   100  10K 1.0%
`
	got := pictureAreas(list)
	// A scan cut in two strips covers an A4 page; masks do not count, nor does a
	// picture without a size.
	if a := got[1]; a < 595*841 || a > 596*843 || len(got) != 2 {
		t.Errorf("areas %v", got)
	}
}

func TestDrawsWords(t *testing.T) {
	word := func(x float64) core.OCRWord { return core.OCRWord{Box: core.Box{X: x, Y: 0.4, W: 0.2, H: 0.1}} }
	words := []core.OCRWord{word(0), word(0.3), word(0.6)}
	blank := image.NewGray(image.Rect(0, 0, 100, 100))
	page := func(places ...int) *image.Gray {
		g := image.NewGray(blank.Rect)
		for _, x := range places {
			g.SetGray(x, 45, color.Gray{Y: 200})
		}
		return g
	}
	for name, tt := range map[string]struct {
		with *image.Gray
		want bool
	}{
		"all words": {page(5, 35, 65), true},
		"most":      {page(5, 35), true},
		"one":       {page(5), false}, // a stamp or a page number on a scan
		"elsewhere": {page(95), false},
		"none":      {page(), false},
	} {
		if got := drawsWords(tt.with, blank, words); got != tt.want {
			t.Errorf("%s: %v, want %v", name, got, tt.want)
		}
	}
}

// Integration with the installed Poppler, on the synthetic lab report.
func newOrSkip(t *testing.T) *Poppler {
	t.Helper()
	p, err := New()
	if err != nil {
		t.Skipf("Poppler not installed: %v", err)
	}
	return p
}

func TestTextLayer_LabReport(t *testing.T) {
	p := newOrSkip(t)
	pdf, err := os.ReadFile("../../../testdata/lab_report.pdf")
	if err != nil {
		t.Fatal(err)
	}
	pages, err := p.TextLayer(context.Background(), pdf, 11)
	if err != nil {
		t.Fatal(err)
	}
	if len(pages) != 1 {
		t.Fatalf("%d pages, want 1", len(pages))
	}
	i := slices.IndexFunc(pages[0].Words, func(w core.OCRWord) bool { return w.Text == "Hämoglobin" })
	if i < 0 {
		t.Fatalf("Hämoglobin not in the text layer")
	}
	// pdftotext reports xMin 16.6, yMin 148.716, xMax 88.6108, yMax 163.716
	// on a 612 × 792 pt page.
	want := core.Box{X: 16.6 / 612, Y: 148.716 / 792, W: (88.6108 - 16.6) / 612, H: 15.0 / 792}
	if b := pages[0].Words[i].Box; !near(b, want) {
		t.Errorf("box %+v, want %+v", b, want)
	}
}

func TestTextLayer_NotAPDF(t *testing.T) {
	p := newOrSkip(t)
	if _, err := p.TextLayer(context.Background(), []byte("garbage"), 11); err == nil {
		t.Error("no error for garbage")
	}
}

func TestRenderPage(t *testing.T) {
	p := newOrSkip(t)
	pdf, err := os.ReadFile("../../../testdata/lab_report.pdf")
	if err != nil {
		t.Fatal(err)
	}
	img, err := p.RenderPage(context.Background(), pdf, 1)
	if err != nil {
		t.Fatal(err)
	}
	cfg, err := png.DecodeConfig(bytes.NewReader(img))
	if err != nil {
		t.Fatalf("not a PNG: %v", err)
	}
	if max(cfg.Width, cfg.Height) != RenderLongSide {
		t.Errorf("size %d×%d, want long side %d", cfg.Width, cfg.Height, RenderLongSide)
	}
}

// The page of RenderPage is, pixel for pixel, the PNG pdftoppm would write.
func TestRenderPage_SamePixels(t *testing.T) {
	p := newOrSkip(t)
	pdf, err := os.ReadFile("../../../testdata/lab_report.pdf")
	if err != nil {
		t.Fatal(err)
	}
	n := strconv.Itoa(RenderLongSide)
	theirs, err := run(context.Background(), pdf, p.pdftoppm, "-q", "-png", "-scale-to", n, "-f", "1", "-l", "1", "-singlefile", "-")
	if err != nil {
		t.Fatal(err)
	}
	ours, err := p.RenderPage(context.Background(), pdf, 1)
	if err != nil {
		t.Fatal(err)
	}
	a, err := png.Decode(bytes.NewReader(theirs))
	if err != nil {
		t.Fatal(err)
	}
	b, err := png.Decode(bytes.NewReader(ours))
	if err != nil {
		t.Fatal(err)
	}
	if a.Bounds() != b.Bounds() || a.ColorModel() != b.ColorModel() {
		t.Fatalf("%v %T, want %v %T", b.Bounds(), b, a.Bounds(), a)
	}
	for y := range a.Bounds().Dy() {
		for x := range a.Bounds().Dx() {
			if a.At(x, y) != b.At(x, y) {
				t.Fatalf("pixel %d,%d: %v, want %v", x, y, b.At(x, y), a.At(x, y))
			}
		}
	}
}

func TestDecodePNM_Refuses(t *testing.T) {
	for _, data := range []string{"", "P6\n2 1\n255\n12345", "P6\n2 1\n255\n1234567", "P4\n2 1\n255\n12", "P5\n-2 -1\n255\n12", "P5\n2 1\n65535\n12"} {
		if _, err := decodePNM([]byte(data)); err == nil {
			t.Errorf("%q: no error", data)
		}
	}
	if img, err := decodePNM([]byte("P5\n2 1\n255\n\n ")); err != nil || img.Bounds().Dx() != 2 || img.At(0, 0) != (color.Gray{Y: 10}) {
		t.Errorf("pixels that look like white space: %v %v", img, err)
	}
}

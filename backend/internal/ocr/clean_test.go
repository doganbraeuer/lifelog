package ocr

import (
	"context"
	"errors"
	"fmt"
	"image"
	"image/color"
	"image/draw"
	"math"
	"slices"
	"testing"

	"lifelog/backend/internal/core"
	"lifelog/backend/internal/ocr/testpage"
)

func clean(t *testing.T, img image.Image) (*image.Gray, float64) {
	t.Helper()
	g, angle, err := cleanPage(context.Background(), testpage.PNG(img))
	if err != nil {
		t.Fatal(err)
	}
	return g, angle
}

// darkIn counts the pixels of print in a part of the page.
func darkIn(g *image.Gray, r image.Rectangle) int { return darkerIn(g, r, ink) }

func darkerIn(g *image.Gray, r image.Rectangle, tone uint8) int {
	n := 0
	for y := r.Min.Y; y < r.Max.Y; y++ {
		for x := r.Min.X; x < r.Max.X; x++ {
			if g.Pix[y*g.Stride+x] < tone {
				n++
			}
		}
	}
	return n
}

// cell is the area of a cell, from the top of its letters to below its line.
func cell(row, column, x0, x1 int) image.Rectangle {
	x := testpage.Left + column*testpage.ColumnWidth
	return image.Rect(x+x0, testpage.Baseline(row)-45, x+x1, testpage.Baseline(row)+20)
}

// The dots of a leader go, every point and comma of a number stays, also right
// behind the leader, where it has the size and the line of the dots.
func TestCleanPage_LeadersGoPointsStay(t *testing.T) {
	t.Parallel()
	rows := [][]string{{"Strecke", "14.5", "km"}, {"Tempo", "1,25", "km/h"}, {"Dauer ..", "3.75", "h"}}
	plain := testpage.Page{Rows: rows}.Draw()
	page := testpage.Page{Rows: rows, Leaders: true}.Draw()
	// Without a gap between leader and number.
	tight := testpage.Page{Rows: [][]string{{"Puls ...................1.5"}, {"Puls ...............0.9 ......"}, {"Puls ...............7.1"}}}.Draw()

	g, _ := clean(t, page)
	want, _ := clean(t, plain)
	for r := range rows {
		if n := darkIn(g, cell(r, 0, 200, testpage.ColumnWidth-5)); n > 0 {
			t.Errorf("row %d: %d dark pixels of the leader left", r, n)
		}
		for c := 1; c <= 2; c++ {
			if a, b := darkIn(g, cell(r, c, 0, 300)), darkIn(want, cell(r, c, 0, 300)); a != b {
				t.Errorf("row %d, cell %d: %d dark pixels, %d without leaders", r, c, a, b)
			}
		}
	}
	g, _ = clean(t, tight)
	for r, text := range [][2]string{{"Puls ...................", "1.5"}, {"Puls ...............", "0.9"}, {"Puls ...............", "7.1"}} {
		from := testpage.TextWidth(text[0])
		number := cell(r, 0, from+2, from+testpage.TextWidth(text[1]))
		first := from + testpage.TextWidth(text[1][:1])
		point := cell(r, 0, first, first+testpage.TextWidth("."))
		for what, area := range map[string]image.Rectangle{"number": number, "point": point} {
			if a, b := darkIn(g, area), darkIn(tight, area); a < b*9/10 || b == 0 {
				t.Errorf("row %d: %d of %d dark pixels of the %s left", r, a, b, what)
			}
		}
		if n := darkIn(g, cell(r, 0, testpage.TextWidth("Puls ")+2, from-6)); n > 0 {
			t.Errorf("row %d: %d dark pixels of the leader left", r, n)
		}
	}
}

// The dots of a leader can stand far apart (". . . . ." in a typewriter font).
// Between them is only paper: points and dots of letters at the same distance
// from each other stay.
func TestCleanPage_WideLeadersGo(t *testing.T) {
	t.Parallel()
	rows := [][]string{{"Strecke", "14.5", "km"}, {"Tempo", "1,25", "km/h"}, {"Dauer gesamt", "3.75", "h"}}
	words := [][]string{{"na. na. na. na. na. na. na. na. na. na."}, {"ni ni ni ni ni ni ni ni ni ni ni ni"}, {"1. 2. 3. 4. 5. 6. 7. 8. 9. 1. 2. 3."}}
	all := append(slices.Clone(rows), words...)
	for _, c := range []struct {
		pitch int
		by    float64
	}{{40, 1}, {60, 1}, {50, 0.6}} {
		page := testpage.Page{Rows: all}.Draw()
		plain := scale(page, c.by)
		for r, cells := range rows {
			for x := testpage.Left + testpage.TextWidth(cells[0]) + 30; x < testpage.Left+testpage.ColumnWidth-15; x += c.pitch {
				draw.Draw(page, image.Rect(x, testpage.Baseline(r)-7, x+7, testpage.Baseline(r)), image.Black, image.Point{}, draw.Src)
			}
		}
		g, _ := clean(t, scale(page, c.by))
		contrast(plain)
		for r := range all {
			a := cell(r, 0, 0, 3*testpage.ColumnWidth)
			a = image.Rect(int(float64(a.Min.X)*c.by), int(float64(a.Min.Y)*c.by), int(float64(a.Max.X)*c.by), int(float64(a.Max.Y)*c.by))
			if left, printed := darkIn(g, a), darkIn(plain, a); left != printed || printed == 0 {
				t.Errorf("dots every %d pixels, size %.1f, %q: %d dark pixels, %d without leaders", c.pitch, c.by, all[r][0], left, printed)
			}
		}
	}
}

// A dotted line below every row, as forms have it: the numbers right above its
// dots do not make decimal points of them.
func TestCleanPage_DottedLinesBelowTheTextGo(t *testing.T) {
	t.Parallel()
	rows := [][]string{{"Strecke", "14.5", "km"}, {"Takt", "7.4", "km/h"}, {"Dauer", "3.75", "h"}}
	page := testpage.Page{Rows: rows}.Draw()
	want, _ := clean(t, page)
	for r := range rows {
		for x := testpage.Left; x < testpage.Left+3*testpage.ColumnWidth; x += 16 {
			draw.Draw(page, image.Rect(x, testpage.Baseline(r)+6, x+4, testpage.Baseline(r)+10), image.Black, image.Point{}, draw.Src)
		}
	}
	g, _ := clean(t, page)
	for r := range rows {
		for c := range rows[r] {
			area := cell(r, c, 0, testpage.ColumnWidth)
			if a, b := darkIn(g, area), darkIn(want, area); a != b {
				t.Errorf("row %d, cell %d: %d dark pixels, %d without the dotted line", r, c, a, b)
			}
		}
	}
}

func TestCleanPage_RulesGoLettersStay(t *testing.T) {
	t.Parallel()
	rows := [][]string{{"Illinois", "11,1", "l/l"}, {"Tilt", "717", "|"}}
	g, _ := clean(t, testpage.Page{Rows: rows, Rules: true}.Draw())
	want, _ := clean(t, testpage.Page{Rows: rows}.Draw())
	if a, b := darkIn(g, g.Rect), darkIn(want, want.Rect); a < b*98/100 || a > b*102/100 {
		t.Errorf("%d dark pixels, %d without ruled lines", a, b)
	}
}

// Small letters close to each other are a dark run at their tops, as long as a
// short ruled line. They stay whole in every size of the picture, and the lines
// around them still go.
func TestCleanPage_TopsOfSmallLettersAreNoRule(t *testing.T) {
	t.Parallel()
	rows := [][]string{{"Sommerwanderung", "nummeriert", "zusammen"}, {"Vereinsraum", "unverändert", "erneuern"}, {"Anmeldenummer", "immer warm", "nur innen"}}
	for _, long := range []int{1400, 1754, 2339, 2900, 3508, 4000} {
		by := float64(long) / testpage.Height
		want := scale(testpage.Page{Rows: rows}.Draw(), by)
		plain, _ := clean(t, want)
		ruled, _ := clean(t, scale(testpage.Page{Rows: rows, Rules: true}.Draw(), by))
		contrast(want)
		for r := range rows {
			for c := range rows[r] {
				at := cell(r, c, 0, testpage.ColumnWidth-30)
				at = image.Rect(int(float64(at.Min.X)*by), int(float64(at.Min.Y)*by), int(float64(at.Max.X)*by), int(float64(at.Max.Y)*by))
				printed := darkIn(want, at)
				if a := darkIn(plain, at); a < printed*97/100 {
					t.Errorf("%d pixels, %q: %d of %d dark pixels left", long, rows[r][c], a, printed)
				}
				if a := darkIn(ruled, at); a < printed*97/100 || a > printed*103/100 {
					t.Errorf("%d pixels, %q between lines: %d dark pixels, %d printed", long, rows[r][c], a, printed)
				}
			}
		}
		if a, b := darkIn(ruled, ruled.Rect), darkIn(plain, plain.Rect); a > b*103/100 {
			t.Errorf("%d pixels: %d dark pixels, %d without ruled lines", long, a, b)
		}
	}
}

// Some laboratories print a filled bar behind every unit, with a marker where the value
// lies. It goes, in every grey and size, and the unit beside it stays.
func TestCleanPage_FilledBarsGo(t *testing.T) {
	t.Parallel()
	rows := [][]string{{"Strecke", "14,5", "ml/l"}, {"Tempo", "1,25", "fl"}, {"Dauer", "375", "mm"}, {"Anstieg", "71", "%"}, {"Kurven", "11", "g/l"}, {"Pausen", "2", "l"}}
	greys := []uint8{60, 110, 150, 180, 205, 220}
	for _, c := range []struct {
		long, gap, thick int // in pixels of the picture
		edge             bool
		tilt             float64
	}{{3508, 20, 14, false, 0}, {3508, 40, 22, true, 0}, {3508, 60, 30, true, 0}, {3508, 30, 18, true, 1.5},
		{1700, 20, 7, false, 0}, {1700, 40, 10, true, 0}, {1700, 60, 14, true, 0}, {1700, 30, 9, true, -1}} {
		t.Run(fmt.Sprintf("%+v", c), func(t *testing.T) {
			t.Parallel()
			by := float64(c.long) / testpage.Height
			size := func(pixels int) int { return int(float64(pixels)/by + 0.5) }
			page := testpage.Page{Rows: rows}.Draw()
			want, _ := clean(t, scale(level(page, -c.tilt), by))
			for r, cells := range rows {
				thick := size(c.thick)
				x := testpage.Left + 2*testpage.ColumnWidth + testpage.TextWidth(cells[2]) + size(c.gap)
				y := testpage.Baseline(r) - 16 - thick/2
				box(page, greys[r], x, y, x+420, y+thick)
				if edge := thick / 7; c.edge {
					box(page, greys[r]/2, x, y, x+420, y+edge)
					box(page, greys[r]/2, x, y+thick-edge, x+420, y+thick)
				}
				at := x + 30 + 70*r
				box(page, 0, at, y-8, at+12, y+thick+8)
			}
			g, _ := clean(t, scale(level(page, -c.tilt), by))
			for r := range rows {
				at := part(image.Rect(testpage.Left, testpage.Baseline(r)-55, testpage.Width, testpage.Baseline(r)+30), by)
				if a, b := darkerIn(g, at, 200), darkerIn(want, at, 200); a < b*96/100 || a > b*104/100 || b == 0 {
					t.Errorf("bar in tone %d: %d dark pixels, %d without bars", greys[r], a, b)
				}
			}
		})
	}
}

// Text in small print on a grey field as narrow as a bar stays.
func TestCleanPage_TextOnANarrowFieldStays(t *testing.T) {
	t.Parallel()
	rows := [][]string{{"SUMME DER STRECKEN", "", "gelaufen"}, {"Tempo am Anfang", "", "Tempo"}, {"ILLI 111 HHH", "", "1"}}
	small := scale(testpage.Page{Rows: rows}.Draw(), 0.65)
	page := testpage.Page{}.Draw()
	draw.Draw(page, small.Rect, small, image.Point{}, draw.Src)
	for _, grey := range []uint8{170, 200, 225} {
		for _, high := range []int{26, 30, 34, 45, 70} {
			for i, v := range small.Pix {
				page.Pix[i/small.Stride*page.Stride+i%small.Stride] = v
			}
			for r := range rows {
				middle := int(float64(testpage.Baseline(r))*0.65) - 10
				for y := middle - high/2; y < middle+high/2; y++ {
					for x := 150; x < 1100; x++ {
						page.Pix[y*page.Stride+x] = min(page.Pix[y*page.Stride+x], grey)
					}
				}
			}
			g := image.NewGray(page.Rect)
			copy(g.Pix, page.Pix)
			eraseBars(g)
			for r := range rows {
				at := image.Rect(150, int(float64(testpage.Baseline(r))*0.65)-50, 1100, int(float64(testpage.Baseline(r))*0.65)+40)
				if a, b := darkIn(g, at), darkIn(page, at); a != b || b == 0 {
					t.Errorf("field of %d pixels in tone %d, %q: %d of %d dark pixels left", high, grey, rows[r], a, b)
				}
			}
		}
	}
}

// Letters that touch a thick line stay, the line goes.
func TestCleanPage_LettersOnAThickLineStay(t *testing.T) {
	t.Parallel()
	page := testpage.Page{Rows: [][]string{{"Ergebnis gg"}}}.Draw()
	letters := image.Rect(testpage.Left, testpage.Baseline(0)-45, testpage.Left+testpage.ColumnWidth, testpage.Baseline(0)+5)
	below := image.Rect(testpage.Left-20, letters.Max.Y+2, testpage.Left+900, letters.Max.Y+30)
	printed := darkIn(page, letters)
	box(page, 0, testpage.Left-20, letters.Max.Y+3, testpage.Left+900, letters.Max.Y+18)
	eraseBars(page)
	if a, left := darkIn(page, letters), darkIn(page, below); a < printed*99/100 || a == 0 || left > 0 {
		t.Errorf("%d of %d dark pixels of the letters, %d of the line left", a, printed, left)
	}
}

func box(g *image.Gray, tone uint8, x0, y0, x1, y1 int) {
	draw.Draw(g, image.Rect(x0, y0, x1, y1), image.NewUniform(color.Gray{Y: tone}), image.Point{}, draw.Src)
}

// part is the same area in a picture scaled by the factor.
func part(r image.Rectangle, by float64) image.Rectangle {
	size := func(v int) int { return int(float64(v) * by) }
	return image.Rect(size(r.Min.X), size(r.Min.Y), size(r.Max.X), size(r.Max.Y))
}

func TestCleanPage_LevelsAndBrightens(t *testing.T) {
	t.Parallel()
	rows := make([][]string, 20)
	for i := range rows {
		rows[i] = []string{"Strecke", "14,5", "km", "gelaufen"}
	}
	for _, degrees := range []float64{-3, 0, 1.2, 3} {
		t.Run(fmt.Sprint(degrees), func(t *testing.T) {
			t.Parallel()
			g, angle := clean(t, testpage.Page{Rows: rows, Tilt: degrees, Dim: true}.Draw())
			if math.Abs(angle-degrees) > 0.15 {
				t.Errorf("tilted by %v: measured %v", degrees, angle)
			}
			// Between two rows nothing is left.
			if n := darkIn(g, image.Rect(300, testpage.Baseline(9)+18, 2200, testpage.Baseline(10)-45)); n > 200 {
				t.Errorf("tilted by %v: %d dark pixels between two rows", degrees, n)
			}
			if n := darkIn(g, cell(9, 0, 0, 200)); n < 1000 {
				t.Errorf("tilted by %v: %d dark pixels in a word", degrees, n)
			}
		})
	}
}

// Nothing to clean: a page without print, and one with nothing but noise.
func TestCleanPage_WithoutText(t *testing.T) {
	t.Parallel()
	g, angle := clean(t, testpage.Page{}.Draw())
	if n := darkIn(g, g.Rect); n != 0 || angle != 0 {
		t.Errorf("empty page: %d dark pixels, turned by %v", n, angle)
	}
	noise := image.NewGray(g.Rect)
	seed := uint32(1)
	for i := range noise.Pix {
		seed = seed*1664525 + 1013904223
		noise.Pix[i] = uint8(seed >> 24)
	}
	clean(t, noise) // must only end
}

func TestCleanPage_Ends(t *testing.T) {
	t.Parallel()
	ctx, cancel := context.WithCancel(context.Background())
	cancel()
	if _, _, err := cleanPage(ctx, testpage.PNG(testpage.Page{}.Draw())); !errors.Is(err, context.Canceled) {
		t.Errorf("error %v", err)
	}
	if _, _, err := cleanPage(context.Background(), []byte("no picture")); err == nil {
		t.Error("no error for something that is no picture")
	}
}

// findEngine returns the box of all print on the picture as one word.
type findEngine struct{ sizes []image.Point }

func (e *findEngine) RecognizeImage(_ context.Context, data []byte) (Page, error) {
	img := decodePicture(data)
	e.sizes = append(e.sizes, img.Rect.Size())
	box := image.Rectangle{}
	for y := 0; y < img.Rect.Dy(); y++ {
		for x := 0; x < img.Rect.Dx(); x++ {
			if img.Pix[y*img.Stride+x] < ink {
				box = box.Union(image.Rect(x, y, x+1, y+1))
			}
		}
	}
	w, h := float64(img.Rect.Dx()), float64(img.Rect.Dy())
	return Page{Width: w, Height: h, Words: []core.OCRWord{{Text: "Wort", Box: core.Box{
		X: float64(box.Min.X) / w, Y: float64(box.Min.Y) / h, W: float64(box.Dx()) / w, H: float64(box.Dy()) / h}}}}, nil
}
func (e *findEngine) Name() string { return "find 1.0" }

// The words of a leveled page are given where they stand on the tilted one, in
// every size of the picture.
func TestPipeline_PlacesOfATiltedPage(t *testing.T) {
	t.Parallel()
	const row, column = 20, 3
	rows := make([][]string, row+1)
	rows[0], rows[row] = []string{""}, []string{"", "", "", "Wort"}
	drawn := testpage.Page{Rows: rows, Tilt: 3}.Draw()

	c := &cleanedPage{angle: 3}
	for _, size := range []float64{1, 0.75} {
		c.pictures = append(c.pictures, testpage.PNG(scale(level(drawn, 3), size)))
	}
	x0 := float64(testpage.Left + column*testpage.ColumnWidth)
	x, y := testpage.Tilted(x0+float64(testpage.TextWidth("Wort"))/2, float64(testpage.Baseline(row))-17, 3)
	for i := range c.pictures {
		page, err := c.read(context.Background(), &findEngine{}, i)
		if err != nil {
			t.Fatal(err)
		}
		b := page.Words[0].Box
		if gotX, gotY := (b.X+b.W/2)*testpage.Width, (b.Y+b.H/2)*testpage.Height; math.Abs(gotX-x) > 8 || math.Abs(gotY-y) > 8 {
			t.Errorf("reading %d: word at %.0f, %.0f, printed at %.0f, %.0f", i, gotX, gotY, x, y)
		}
	}
}

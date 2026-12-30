package ocr_test

import (
	"context"
	"fmt"
	"image"
	"strings"
	"testing"
	"time"

	"lifelog/backend/internal/core"
	"lifelog/backend/internal/ocr"
	"lifelog/backend/internal/ocr/testpage"
)

// table is an invented page of a running club: name, value, unit, target. The
// zero of its font has a stroke, and some versions of Tesseract read it as an 8:
// a value with more than one zero says more about the font than about the page.
var table = [][]string{
	{"Strecke", "14,5", "km", "10 - 20"},
	{"Tempo", "12.4", "km/h", "9 - 13"},
	{"Schritte", "18450", "", ""},
	{"Puls", "148", "bpm", "90 - 160"},
	{"Energie", "1145", "kcal", "500 - 1200"},
	{"Anstieg", "0,75", "%", "0 - 3"},
	{"Schrittweite", "1,11", "m", "0,9 - 1,3"},
	{"Pause", "7", "min", "0 - 15"},
}

// clubEntry holds the values of table, or with wrong other ones: of the next
// row, or without the decimal sign.
func clubEntry(wrong bool) core.Entry {
	e := core.Entry{Module: "club"}
	for i, row := range table {
		value, unit := row[1], &row[2]
		if wrong {
			value = strings.NewReplacer(",", "", ".", "").Replace(value)
			if value == row[1] {
				value = table[(i+1)%len(table)][1]
			}
		}
		if *unit == "" {
			unit = nil
		}
		e.Facts = append(e.Facts, core.Fact{ID: row[0], Name: row[0], Value: value, Unit: unit})
	}
	return e
}

// Pages the OCR trips over: read several times, every value is found, and no
// wrong one.
func TestPipeline_HardPages(t *testing.T) {
	p := readingsOrSkip(t)
	for name, page := range map[string]testpage.Page{
		"dotted leaders":      {Rows: table, Leaders: true},
		"ruled lines":         {Rows: table, Rules: true},
		"tilted by 3 degrees": {Rows: table, Tilt: 3},
		"dim":                 {Rows: table, Dim: true},
	} {
		t.Run(name, func(t *testing.T) {
			t.Parallel()
			r, err := p.Recognize(context.Background(), testpage.PNG(page.Draw()), core.MimePNG)
			if err != nil {
				t.Fatal(err)
			}
			checkClub(t, r)
		})
	}
}

func checkClub(t *testing.T, r core.OCRResult) {
	t.Helper()
	first := r
	first.More = nil
	t.Logf("%s: found in the first reading: %d of %d", t.Name(), core.Verify(clubEntry(false), first, time.Now()).Confirmed, len(table))
	for _, f := range core.Verify(clubEntry(false), r, time.Now()).Fields {
		if f.Status != core.FieldConfirmed {
			t.Errorf("%s not found", f.Field)
		}
	}
	for _, f := range core.Verify(clubEntry(true), r, time.Now()).Fields {
		if f.Status == core.FieldConfirmed {
			t.Errorf("wrong %s found", f.Field)
		}
	}
}

// The places of a tilted page fit the page as it is, whichever reading shows
// the value.
func TestPipeline_PlacesOnATiltedPage(t *testing.T) {
	p := readingsOrSkip(t)
	t.Parallel()
	const tilt = 3
	r, err := p.Recognize(context.Background(), testpage.PNG(testpage.Page{Rows: table, Tilt: tilt}.Draw()), core.MimePNG)
	if err != nil {
		t.Fatal(err)
	}
	for reading, words := range append([][]core.OCRWord{r.Words}, r.More...) {
		for row, cells := range table {
			x0 := float64(testpage.Left + testpage.ColumnWidth + testpage.TextWidth(cells[1])/2)
			x, y := testpage.Tilted(x0, float64(testpage.Baseline(row)-17), tilt)
			for _, w := range words {
				if w.Text != cells[1] {
					continue
				}
				gotX, gotY := (w.Box.X+w.Box.W/2)*testpage.Width, (w.Box.Y+w.Box.H/2)*testpage.Height
				if dx, dy := gotX-x, gotY-y; dx*dx+dy*dy > 20*20 {
					t.Errorf("reading %d, %s: at %.0f, %.0f, printed at %.0f, %.0f", reading, cells[0], gotX, gotY, x, y)
				}
			}
		}
	}
}

// layer writes the table as text of a PDF, in render mode 0 (drawn) or 3
// (invisible, as scanners do), every cell where testpage prints it.
func layer(rows [][]string, mode int) string {
	var b strings.Builder
	fmt.Fprintf(&b, "BT /F1 40 Tf %d Tr\n", mode)
	for r, cells := range rows {
		for c, text := range cells {
			fmt.Fprintf(&b, "1 0 0 1 %d %d Tm (%s) Tj\n", testpage.Left+c*testpage.ColumnWidth, testpage.Height-testpage.Baseline(r), text)
		}
	}
	return b.String() + "ET"
}

// The poor text layer of a scanner does not count more than the page itself.
func TestPipeline_ScanWithATextLayer(t *testing.T) {
	p := readingsOrSkip(t)
	t.Parallel()
	bad := make([][]string, len(table))
	for i, row := range table {
		bad[i] = append([]string{row[0], strings.NewReplacer(",", "", ".", "", "1", "l", "8", "B").Replace(row[1])}, row[2:]...)
	}
	r, err := p.Recognize(context.Background(), textPDF(t, testpage.PNG(testpage.Page{Rows: table}.Draw()), layer(bad, 3)), core.MimePDF)
	if err != nil {
		t.Fatal(err)
	}
	if r.Pages[0].Source != core.SourceOCR || len(r.More) != 3 {
		t.Errorf("source %q, %d further readings, want ocr and 3", r.Pages[0].Source, len(r.More))
	}
	checkClub(t, r)
}

// A digital page keeps its exact text layer, whatever picture is behind it:
// paper with a pattern, or a page full of other print.
func TestPipeline_DigitalPDFOnAPicture(t *testing.T) {
	p := readingsOrSkip(t)
	pattern := image.NewGray(image.Rect(0, 0, testpage.Width, testpage.Height))
	for i := range pattern.Pix {
		pattern.Pix[i] = uint8(150 + i%testpage.Width/12%2*70)
	}
	var other [][]string
	for range 30 {
		other = append(other, []string{"Muster", "Verein", "Muster", "Verein"})
	}
	for name, picture := range map[string]image.Image{
		"pattern": pattern, "print": testpage.Page{Rows: other}.Draw(),
	} {
		t.Run(name, func(t *testing.T) {
			t.Parallel()
			r, err := p.Recognize(context.Background(), textPDF(t, testpage.PNG(picture), layer(table, 0)), core.MimePDF)
			if err != nil {
				t.Fatal(err)
			}
			if r.Pages[0].Source != core.SourcePDFText || r.More != nil {
				t.Errorf("source %q, %d further readings, want pdf_text and none", r.Pages[0].Source, len(r.More))
			}
			checkClub(t, r)
		})
	}
}

var _ ocr.Rereader = (*ocr.Pipeline)(nil)

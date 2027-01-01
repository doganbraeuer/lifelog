package ocr

import (
	"bytes"
	"context"
	"errors"
	"fmt"
	"image"
	"image/png"
	"slices"
	"strings"
	"testing"

	"lifelog/backend/internal/core"
)

// words builds the words of one page: one line per string, Line from 0.
func words(lines ...string) []core.OCRWord {
	var out []core.OCRWord
	for l, line := range lines {
		for i, w := range strings.Fields(line) {
			out = append(out, core.OCRWord{Text: w, Confidence: 80, Line: l,
				Box: core.Box{X: 0.1 * float64(i), Y: 0.05 * float64(l), W: 0.08, H: 0.02}})
		}
	}
	return out
}

type fakeEngine struct {
	page   Page
	err    error
	images [][]byte
}

func (e *fakeEngine) RecognizeImage(_ context.Context, image []byte) (Page, error) {
	e.images = append(e.images, image)
	return e.page, e.err
}
func (e *fakeEngine) Name() string { return "engine 1.0 deu" }

type fakePDF struct {
	pages    []Page
	err      error
	rendered []int
	maxPages int
	png      []byte // of every rendered page; empty: "png"
	scanned  map[int]bool
}

func (p *fakePDF) TextLayer(_ context.Context, _ []byte, maxPages int) ([]Page, error) {
	p.maxPages = maxPages
	if p.err != nil {
		return nil, p.err
	}
	return p.pages[:min(len(p.pages), maxPages)], nil
}
func (p *fakePDF) ScannedPages(context.Context, []byte, []Page) (map[int]bool, error) {
	return p.scanned, nil
}
func (p *fakePDF) RenderPage(_ context.Context, _ []byte, n int) ([]byte, error) {
	p.rendered = append(p.rendered, n)
	if p.png != nil {
		return p.png, nil
	}
	return []byte("png"), nil
}
func (p *fakePDF) Name() string { return "pdftotext 1.0" }

var digital = Page{Width: 595, Height: 842, Words: words("Labor Muster GmbH", "Befunddatum 14.10.2026")}

// tinyPNG is a valid 10 × 14 colour PNG.
func tinyPNG(t *testing.T) []byte {
	t.Helper()
	return encode(t, halves(10, 14), false)
}

func TestPipeline_Image(t *testing.T) {
	e := &fakeEngine{page: Page{Width: 1000, Height: 1400, Words: words("Hb 14,2 g/dl")}}
	p := &Pipeline{Engine: e, Image: ImageOptions{MinLongSide: 20}}
	r, err := p.Recognize(context.Background(), tinyPNG(t), core.MimePNG)
	if err != nil {
		t.Fatal(err)
	}
	// The engine gets the prepared image: an RGB PNG, scaled.
	if len(e.images) != 1 {
		t.Fatalf("%d engine calls", len(e.images))
	}
	if g := decodePNG(t, e.images[0]); g.Bounds().Dx() != 14 || g.Bounds().Dy() != 20 {
		t.Errorf("engine got %v, want 14×20", g.Bounds())
	}
	if r.Engine != "engine 1.0 deu" || len(r.Pages) != 1 || r.Pages[0].Source != core.SourceOCR {
		t.Errorf("engine %q, pages %+v", r.Engine, r.Pages)
	}
	for _, w := range r.Words {
		if w.Page != 1 || w.Source != core.SourceOCR || w.Confidence != 80 {
			t.Errorf("word %+v", w)
		}
	}
}

func TestPipeline_DigitalPDF(t *testing.T) {
	e := &fakeEngine{}
	pdf := &fakePDF{pages: []Page{digital}}
	r, err := (&Pipeline{Engine: e, PDF: pdf}).Recognize(context.Background(), []byte("%PDF"), core.MimePDF)
	if err != nil {
		t.Fatal(err)
	}
	if r.Engine != "pdftotext 1.0" || len(pdf.rendered) != 0 || len(e.images) != 0 {
		t.Errorf("engine %q, rendered %v, OCR calls %d; want text layer only", r.Engine, pdf.rendered, len(e.images))
	}
	if pdf.maxPages != DefaultMaxPages+1 {
		t.Errorf("asked for %d pages, want %d", pdf.maxPages, DefaultMaxPages+1)
	}
	for _, w := range r.Words {
		if w.Source != core.SourcePDFText || w.Confidence != 0 {
			t.Errorf("word %+v", w)
		}
	}
}

// TestPipeline_MixedPDF: page 1 digital, page 2 scanned (no text layer),
// page 3 with only a short stamp.
func TestPipeline_MixedPDF(t *testing.T) {
	e := &fakeEngine{page: Page{Width: 3508, Height: 2480, Words: words("Hb 14,2 g/dl", "CRP <0,5 mg/dl")}}
	stamp := Page{Width: 595, Height: 842, Words: words("Seite 3")}
	pdf := &fakePDF{pages: []Page{digital, {Width: 595, Height: 842}, stamp}}
	r, err := (&Pipeline{Engine: e, PDF: pdf}).Recognize(context.Background(), []byte("%PDF"), core.MimePDF)
	if err != nil {
		t.Fatal(err)
	}
	if got := pdf.rendered; len(got) != 2 || got[0] != 2 || got[1] != 3 {
		t.Errorf("rendered pages %v, want [2 3]", got)
	}
	if r.Engine != "pdftotext 1.0, engine 1.0 deu" {
		t.Errorf("engine %q", r.Engine)
	}
	wantSources := []string{core.SourcePDFText, core.SourceOCR, core.SourceOCR}
	for i, p := range r.Pages {
		if p.Number != i+1 || p.Source != wantSources[i] {
			t.Errorf("page %d: %+v", i+1, p)
		}
	}
	// Lines continue over pages: page 1 has lines 0–1, page 2 lines 2–3,
	// page 3 lines 4–5.
	last := map[int]int{}
	for _, w := range r.Words {
		last[w.Page] = max(last[w.Page], w.Line)
	}
	if last[1] != 1 || last[2] != 3 || last[3] != 5 {
		t.Errorf("last line per page = %v", last)
	}
}

func TestPipeline_ForceOCR(t *testing.T) {
	e := &fakeEngine{page: Page{Width: 1, Height: 1, Words: words("Labor")}}
	pdf := &fakePDF{pages: []Page{digital}}
	r, err := (&Pipeline{Engine: e, PDF: pdf, ForceOCR: true}).Recognize(context.Background(), nil, core.MimePDF)
	if err != nil {
		t.Fatal(err)
	}
	if len(pdf.rendered) != 1 || r.Engine != "engine 1.0 deu" || r.Pages[0].Source != core.SourceOCR {
		t.Errorf("rendered %v, engine %q, pages %+v", pdf.rendered, r.Engine, r.Pages)
	}
}

func TestPipeline_Errors(t *testing.T) {
	many := make([]Page, 12)
	for i := range many {
		many[i] = digital
	}
	scanned := []Page{{Width: 595, Height: 842}}
	broken := errors.New("syntax error")
	tests := []struct {
		name   string
		p      *Pipeline
		mime   string
		reason string
	}{
		{"text", &Pipeline{Engine: &fakeEngine{}, PDF: &fakePDF{}}, core.MimeText, core.ReasonUnsupportedFileType},
		{"image too large", &Pipeline{Engine: &fakeEngine{}, Image: ImageOptions{MaxPixels: 100}}, core.MimePNG, core.ReasonImageTooLarge},
		{"not a readable image", &Pipeline{Engine: &fakeEngine{}}, core.MimeHEIC, core.ReasonOCRFailed},
		{"image without engine", &Pipeline{PDF: &fakePDF{}}, core.MimeJPEG, core.ReasonOCRUnavailable},
		{"PDF without poppler", &Pipeline{Engine: &fakeEngine{}}, core.MimePDF, core.ReasonOCRUnavailable},
		{"scan without engine", &Pipeline{PDF: &fakePDF{pages: scanned}}, core.MimePDF, core.ReasonOCRUnavailable},
		{"too many pages", &Pipeline{Engine: &fakeEngine{}, PDF: &fakePDF{pages: many}}, core.MimePDF, core.ReasonTooManyPages},
		{"own limit", &Pipeline{Engine: &fakeEngine{}, PDF: &fakePDF{pages: many[:3]}, MaxPages: 2}, core.MimePDF, core.ReasonTooManyPages},
		{"damaged PDF", &Pipeline{Engine: &fakeEngine{}, PDF: &fakePDF{err: broken}}, core.MimePDF, core.ReasonOCRFailed},
		{"engine fails", &Pipeline{Engine: &fakeEngine{err: broken}}, core.MimePNG, core.ReasonOCRFailed},
		{"time limit", &Pipeline{Engine: &fakeEngine{err: context.DeadlineExceeded}}, core.MimePNG, core.ReasonOCRFailed},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			data := tinyPNG(t)
			if tt.mime == core.MimeHEIC {
				data = []byte("not an image")
			}
			_, err := tt.p.Recognize(context.Background(), data, tt.mime)
			if err == nil {
				t.Fatal("no error")
			}
			if got := Reason(err); got != tt.reason {
				t.Errorf("reason %q, want %q (error: %v)", got, tt.reason, err)
			}
		})
	}
	// Exactly at the limit is allowed.
	if _, err := (&Pipeline{PDF: &fakePDF{pages: many[:10]}}).Recognize(context.Background(), nil, core.MimePDF); err != nil {
		t.Errorf("10 pages: %v", err)
	}
}

// CanRead says whether a program for the file type is set up: Tesseract
// for photos, Poppler for PDFs (a scanned page needs Tesseract too, which
// only reading shows).
func TestPipeline_CanRead(t *testing.T) {
	tests := []struct {
		name string
		p    *Pipeline
		want map[string]bool
	}{
		{"both", &Pipeline{Engine: &fakeEngine{}, PDF: &fakePDF{}},
			map[string]bool{core.MimeJPEG: true, core.MimePNG: true, core.MimeWebP: true, core.MimeHEIC: true, core.MimePDF: true, core.MimeText: false}},
		{"Tesseract missing", &Pipeline{PDF: &fakePDF{}},
			map[string]bool{core.MimeJPEG: false, core.MimePNG: false, core.MimeWebP: false, core.MimeHEIC: false, core.MimePDF: true}},
		{"Poppler missing", &Pipeline{Engine: &fakeEngine{}},
			map[string]bool{core.MimeJPEG: true, core.MimePDF: false}},
		{"nothing", &Pipeline{}, map[string]bool{core.MimeJPEG: false, core.MimePDF: false}},
	}
	for _, tt := range tests {
		for mime, want := range tt.want {
			if got := tt.p.CanRead(mime); got != want {
				t.Errorf("%s: CanRead(%s) = %v, want %v", tt.name, mime, got, want)
			}
		}
	}
}

func TestHasTextLayer(t *testing.T) {
	tests := map[string]bool{
		"":                           false,
		"Seite 1 von 2":              false, // 10 characters
		"12345678901234567 89":       false, // 19
		"12345678901234567 890":      true,  // 20
		"Labor Muster GmbH Salzburg": true,
	}
	for text, want := range tests {
		if got := HasTextLayer(Page{Words: words(text)}); got != want {
			t.Errorf("%q: %v, want %v", text, got, want)
		}
	}
}

func decodePicture(data []byte) *image.Gray {
	img, err := png.Decode(bytes.NewReader(data))
	if err != nil {
		panic(err)
	}
	return img.(*image.Gray)
}

// oneByOne is an engine whose n-th call returns the n-th answer.
type oneByOne struct {
	answers []any // Page or error
	stop    func()
	stopAt  int
	calls   int
}

func (e *oneByOne) RecognizeImage(ctx context.Context, _ []byte) (Page, error) {
	e.calls++
	if e.calls == e.stopAt {
		e.stop()
		return Page{}, ctx.Err()
	}
	if err, ok := e.answers[e.calls-1].(error); ok {
		return Page{}, err
	}
	return e.answers[e.calls-1].(Page), nil
}
func (e *oneByOne) Name() string { return "more 1.0" }

func textOf(words []core.OCRWord) string {
	var s []string
	for _, w := range words {
		s = append(s, fmt.Sprintf("%d:%s", w.Page, w.Text))
	}
	return strings.Join(s, " ")
}

// Page 1 has a text layer, pages 2 and 3 are read by the engine: the further
// readings hold only those two, with their numbers.
func TestPipeline_FurtherReadings(t *testing.T) {
	page := func(s string) Page { return Page{Width: 10, Height: 14, Words: words(s)} }
	broken := errors.New("tesseract: crashed")
	for _, tt := range []struct {
		name    string
		answers []any
		stopAt  int
		want    []string
	}{
		{"all", []any{page("a2"), page("a3"), page("b2"), page("b3")}, 0, []string{"2:a2 3:a3", "2:b2 3:b3"}},
		{"one page fails", []any{page("a2"), broken, page("b2"), page("b3")}, 0, []string{"2:a2", "2:b2 3:b3"}},
		{"all fail", []any{broken, broken, broken, broken}, 0, nil},
		{"the time ends", []any{page("a2"), page("a3"), page("b2")}, 4, []string{"2:a2 3:a3", "2:b2"}},
		{"the time ends at once", nil, 1, nil},
	} {
		t.Run(tt.name, func(t *testing.T) {
			ctx, cancel := context.WithCancel(context.Background())
			defer cancel()
			more := &oneByOne{answers: tt.answers, stopAt: tt.stopAt, stop: cancel}
			pdf := &fakePDF{pages: []Page{digital, {}, {}}, png: tinyPNG(t)}
			p := &Pipeline{Engine: &fakeEngine{page: page("first")}, PDF: pdf, Again: []Reading{{Engine: more, Scale: 1}, {Engine: more, Scale: 0.75}}}
			r, err := p.Recognize(ctx, []byte("%PDF"), core.MimePDF)
			if err != nil {
				t.Fatal(err)
			}
			if got := textOf(r.Words); !strings.HasSuffix(got, "2:first 3:first") || len(r.Pages) != 3 || r.Engine != "pdftotext 1.0, engine 1.0 deu" {
				t.Errorf("first reading %q, %d pages, engine %q", got, len(r.Pages), r.Engine)
			}
			var got []string
			for _, w := range r.More {
				got = append(got, textOf(w))
			}
			if !slices.Equal(got, tt.want) {
				t.Errorf("further readings %q, want %q", got, tt.want)
			}
		})
	}
}

// A PDF with a text layer on every page is not read again.
func TestPipeline_DigitalPDFIsReadOnce(t *testing.T) {
	more := &oneByOne{}
	p := &Pipeline{Engine: &fakeEngine{}, PDF: &fakePDF{pages: []Page{digital}}, Again: []Reading{{Engine: more, Scale: 1}}}
	r, err := p.Recognize(context.Background(), []byte("%PDF"), core.MimePDF)
	if err != nil || r.More != nil || more.calls != 0 {
		t.Errorf("%v, %v further readings, %d calls", err, r.More, more.calls)
	}
}

// The text layer of a scanned page is its last further reading. If the page
// cannot be read, the text layer is all there is.
func TestPipeline_ScanWithATextLayerKeepsIt(t *testing.T) {
	scan := digital
	scan.Words = words("Verein Muster Tempo 12,4")
	pages := []Page{digital, scan}
	read := Page{Width: 10, Height: 14, Words: words("Tempo 12.4")}
	pdf := func() *fakePDF {
		return &fakePDF{pages: pages, scanned: map[int]bool{2: true}, png: tinyPNG(t)}
	}
	again := []Reading{{Engine: &fakeEngine{page: read}, Scale: 1}}

	r, err := (&Pipeline{Engine: &fakeEngine{page: read}, PDF: pdf(), Again: again}).Recognize(context.Background(), []byte("%PDF"), core.MimePDF)
	if err != nil {
		t.Fatal(err)
	}
	if r.Pages[0].Source != core.SourcePDFText || r.Pages[1].Source != core.SourceOCR || len(r.More) != 2 {
		t.Fatalf("pages %+v, %d further readings, want pdf_text, ocr and 2", r.Pages, len(r.More))
	}
	for _, w := range r.More[1] {
		if w.Page != 2 || w.Source != core.SourcePDFText {
			t.Errorf("text layer: page %d, source %q", w.Page, w.Source)
		}
	}
	if got := textOf(r.More[1]); got != "2:Verein 2:Muster 2:Tempo 2:12,4" {
		t.Errorf("text layer %q", got)
	}

	r, err = (&Pipeline{Engine: &fakeEngine{err: errors.New("failed")}, PDF: pdf(), Again: again}).Recognize(context.Background(), []byte("%PDF"), core.MimePDF)
	if err != nil || r.Pages[1].Source != core.SourcePDFText || !strings.HasSuffix(textOf(r.Words), " 2:Verein 2:Muster 2:Tempo 2:12,4") || r.More != nil {
		t.Errorf("not readable: %v, pages %+v, words %s", err, r.Pages, textOf(r.Words))
	}
}

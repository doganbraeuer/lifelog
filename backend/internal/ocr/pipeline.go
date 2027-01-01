package ocr

import (
	"context"
	"fmt"
	"image"
	"log/slog"
	"slices"
	"strings"
	"unicode"

	"lifelog/backend/internal/core"
)

const (
	// DefaultMaxPages: a PDF with more pages is not checked
	// (core.ReasonTooManyPages). Reading 10 scanned pages takes about 10 s.
	DefaultMaxPages = 10

	// MinTextLayerChars: a PDF page counts as having a text layer if its
	// text layer holds at least this many characters (without whitespace).
	// A scanned page has none, or only a short stamp.
	MinTextLayerChars = 20
)

// Pipeline reads a file with the text layer where possible and OCR where
// needed. It implements Recognizer.
type Pipeline struct {
	Engine   Engine // nil: no OCR; photos and scanned pages give ErrUnavailable
	PDF      PDF    // nil: PDFs give ErrUnavailable
	MaxPages int    // 0: DefaultMaxPages

	// Image: how photos are prepared before OCR (PrepareImage). The zero
	// value only turns them upright and converts them; the server uses
	// DefaultImageOptions.
	Image ImageOptions

	// Again are further readings of every page the engine read, each of the
	// cleaned picture of it (cleanPage). They only add to the first reading: if
	// one fails or the time is over, the result has the readings so far.
	Again []Reading

	// ForceOCR ignores the text layer and reads every PDF page with OCR.
	// Only for measuring the engine (cmd/ocrcheck), never in the server.
	ForceOCR bool
}

// Reading is one further reading (Pipeline.Again).
type Reading struct {
	Engine Engine
	Scale  float64 // size of the picture, 1 as it is
	// Upright: words in italics are set upright (upright).
	Upright bool
}

// CanRead: is a program for this file type set up? Photos need the OCR
// engine (Tesseract), PDFs Poppler; a scanned PDF page also needs the
// engine, which only reading shows. The upload asks it before it lets the
// second model cross-check a photo (service.Uploader): without OCR the
// photo stays unchecked, and the cross-check would be paid for nothing.
func (p *Pipeline) CanRead(mimeType string) bool {
	switch mimeType {
	case core.MimeJPEG, core.MimePNG, core.MimeHEIC, core.MimeWebP:
		return p.Engine != nil
	case core.MimePDF:
		return p.PDF != nil
	}
	return false
}

// Recognize reads the file with all readings (First, then Again).
func (p *Pipeline) Recognize(ctx context.Context, data []byte, mimeType string) (core.OCRResult, error) {
	_, again, err := p.First(ctx, data, mimeType)
	if err != nil {
		return core.OCRResult{}, err
	}
	return again(ctx), nil
}

// First does the first reading of the file. again does the further ones of the
// pages the engine read and returns the result with all of them; when its
// context ends, with those so far (Rereader).
func (p *Pipeline) First(ctx context.Context, data []byte, mimeType string) (r core.OCRResult, again func(context.Context) core.OCRResult, err error) {
	first, pictures, err := p.first(ctx, data, mimeType)
	if err != nil {
		return core.OCRResult{}, nil, err
	}
	return first, func(ctx context.Context) core.OCRResult {
		all := first
		all.More = append(p.again(ctx, len(first.Pages), pictures), first.More...)
		return all
	}, nil
}

// first also returns the pictures the engine read (page number → PNG). Pages
// are numbered from 1, lines increase over all pages, so that a line on page 2
// never equals one on page 1.
func (p *Pipeline) first(ctx context.Context, data []byte, mimeType string) (core.OCRResult, map[int][]byte, error) {
	switch mimeType {
	case core.MimeJPEG, core.MimePNG, core.MimeHEIC, core.MimeWebP:
		if p.Engine == nil {
			return core.OCRResult{}, nil, ErrUnavailable
		}
		image, err := PrepareImage(data, mimeType, p.Image)
		if err != nil {
			return core.OCRResult{}, nil, err
		}
		page, err := p.Engine.RecognizeImage(ctx, image)
		if err != nil {
			return core.OCRResult{}, nil, err
		}
		var r core.OCRResult
		addPage(&r, page, core.SourceOCR)
		r.Engine = p.Engine.Name()
		return r, map[int][]byte{1: image}, nil
	case core.MimePDF:
		return p.recognizePDF(ctx, data)
	}
	return core.OCRResult{}, nil, fmt.Errorf("%s: %w", mimeType, ErrUnsupported)
}

// recognizePDF is first for a PDF. The text layer of a scanned page is the
// scanner's own OCR, often a poor one: the page is read like any other scan, and
// its text layer is one more reading of it (More of the first result).
func (p *Pipeline) recognizePDF(ctx context.Context, data []byte) (core.OCRResult, map[int][]byte, error) {
	if p.PDF == nil {
		return core.OCRResult{}, nil, ErrUnavailable
	}
	maxPages := p.MaxPages
	if maxPages <= 0 {
		maxPages = DefaultMaxPages
	}
	// One page more than allowed, so we know whether there are too many.
	pages, err := p.PDF.TextLayer(ctx, data, maxPages+1)
	if err != nil {
		return core.OCRResult{}, nil, err
	}
	if len(pages) > maxPages {
		return core.OCRResult{}, nil, fmt.Errorf("more than %d pages: %w", maxPages, ErrTooManyPages)
	}

	var scanned map[int]bool
	if p.Engine != nil && !p.ForceOCR {
		if scanned, err = p.PDF.ScannedPages(ctx, data, pages); err != nil {
			slog.Warn("scanned pages not recognized, the text layer counts", "error", err)
		}
	}

	var r, layer core.OCRResult
	usedText := false
	pictures := map[int][]byte{}
	for i, page := range pages {
		hasText := !p.ForceOCR && HasTextLayer(page)
		if hasText && !scanned[i+1] {
			addPage(&layer, Page{}, core.SourcePDFText)
			addPage(&r, page, core.SourcePDFText)
			usedText = true
			continue
		}
		if p.Engine == nil {
			return core.OCRResult{}, nil, fmt.Errorf("page %d has no text layer: %w", i+1, ErrUnavailable)
		}
		image, ocrPage, err := p.readPage(ctx, data, i+1)
		if err != nil && hasText {
			// Better the scanner's own reading than none, also when the time is over.
			slog.Warn("scanned page not read, its text layer counts", "page", i+1, "error", err)
			addPage(&r, page, core.SourcePDFText)
			addPage(&layer, Page{}, core.SourcePDFText)
			usedText = true
			continue
		}
		if err != nil {
			return core.OCRResult{}, nil, err
		}
		addPage(&r, ocrPage, core.SourceOCR)
		if !hasText {
			page = Page{} // too little text (a stamp), or ForceOCR
		}
		addPage(&layer, page, core.SourcePDFText)
		pictures[i+1] = image
	}

	var engines []string
	if usedText {
		engines = append(engines, p.PDF.Name())
	}
	if len(pictures) > 0 {
		engines = append(engines, p.Engine.Name())
	}
	r.Engine = strings.Join(engines, ", ")
	if len(layer.Words) > 0 {
		r.More = [][]core.OCRWord{layer.Words}
	}
	return r, pictures, nil
}

// readPage renders a page and reads it by OCR. Rendered pages are already upright
// PNGs of a fixed size (poppler.RenderLongSide) and need no preparing.
func (p *Pipeline) readPage(ctx context.Context, data []byte, number int) ([]byte, Page, error) {
	image, err := p.PDF.RenderPage(ctx, data, number)
	if err != nil {
		return nil, Page{}, fmt.Errorf("render page %d: %w", number, err)
	}
	page, err := p.Engine.RecognizeImage(ctx, image)
	if err != nil {
		return nil, Page{}, fmt.Errorf("page %d: %w", number, err)
	}
	return image, page, nil
}

// again does the further readings (Pipeline.Again) of the pictures and returns
// their words. Reading by reading, not page by page: if the time is over, every
// page has the same chance. A page that cannot be read is left out.
func (p *Pipeline) again(ctx context.Context, pages int, pictures map[int][]byte) [][]core.OCRWord {
	cleaned := map[int]*cleanedPage{}
	var more [][]core.OCRWord
	for i, way := range p.Again {
		var one core.OCRResult
		for n := 1; n <= pages && ctx.Err() == nil; n++ {
			page := Page{} // keeps the page numbers
			if data, ok := pictures[n]; ok {
				if cleaned[n] == nil {
					cleaned[n] = p.clean(ctx, data)
				}
				read, err := cleaned[n].read(ctx, way.Engine, i)
				if err != nil && ctx.Err() == nil {
					// The errors name the program or the format, never content.
					slog.Warn("further reading of a page failed", "reading", i+2, "page", n, "error", err)
				}
				page = read
			}
			addPage(&one, page, core.SourceOCR)
		}
		if len(one.Words) > 0 {
			more = append(more, one.Words)
		}
	}
	return more
}

// cleanedPage is a cleaned page as the further readings get it.
type cleanedPage struct {
	pictures [][]byte // PNG, one per reading (Pipeline.Again)
	angle    float64
	err      error
}

// clean prepares the page for all further readings at once: as PNG they need
// much less memory until their turn than the picture itself.
func (p *Pipeline) clean(ctx context.Context, data []byte) *cleanedPage {
	g, angle, err := cleanPage(ctx, data)
	c := &cleanedPage{angle: angle, err: err}
	for _, way := range p.Again {
		if c.err != nil {
			break
		}
		picture := g
		if way.Upright {
			picture = &image.Gray{Pix: slices.Clone(g.Pix), Stride: g.Stride, Rect: g.Rect}
			upright(picture)
		}
		if way.Scale != 1 {
			picture = scale(picture, way.Scale)
		}
		var encoded []byte
		encoded, c.err = encodeGray(picture)
		c.pictures = append(c.pictures, encoded)
	}
	return c
}

func (c *cleanedPage) read(ctx context.Context, e Engine, reading int) (Page, error) {
	if c.err != nil {
		return Page{}, c.err
	}
	page, err := e.RecognizeImage(ctx, c.pictures[reading])
	if err != nil {
		return Page{}, err
	}
	tiltBack(&page, c.angle)
	return page, nil
}

// HasTextLayer: does the page hold at least MinTextLayerChars characters
// (without whitespace)?
func HasTextLayer(page Page) bool {
	n := 0
	for _, w := range page.Words {
		for _, c := range w.Text {
			if !unicode.IsSpace(c) {
				n++
			}
		}
	}
	return n >= MinTextLayerChars
}

// addPage appends a page to the result: page number, source, and line
// numbers continued after the previous page.
func addPage(r *core.OCRResult, page Page, source string) {
	number := len(r.Pages) + 1
	r.Pages = append(r.Pages, core.OCRPage{Number: number, Source: source, Width: page.Width, Height: page.Height})

	offset := 0
	for _, w := range r.Words {
		offset = max(offset, w.Line+1)
	}
	for _, w := range page.Words {
		w.Page = number
		w.Source = source
		w.Line += offset
		if source != core.SourceOCR {
			w.Confidence = 0
		}
		r.Words = append(r.Words, w)
	}
}

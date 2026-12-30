// Package poppler reads PDFs with the Poppler command line tools:
// pdftotext for the text layer, pdftoppm for rendering a page as an image,
// pdfimages to recognize scans. They run as external programs without a shell;
// the PDF goes in via stdin and the result comes out via stdout, so no
// temporary file with health data is written.
//
// Install: macOS `brew install poppler`, Debian/Ubuntu
// `apt install poppler-utils`.
package poppler

import (
	"bytes"
	"context"
	"encoding/xml"
	"fmt"
	"image"
	"image/png"
	"os/exec"
	"slices"
	"strconv"
	"strings"

	"lifelog/backend/internal/core"
	"lifelog/backend/internal/ocr"
)

// RenderLongSide: a rendered page is this many pixels on its long side.
// 3508 is A4 at 300 dpi, a good resolution for Tesseract. A fixed size
// instead of a fixed dpi keeps large pages from taking too long.
const RenderLongSide = 3508

// Poppler implements ocr.PDF.
type Poppler struct {
	pdftotext, pdftoppm string
	pdfimages           string // "": not installed, see ScannedPages
	version             string
}

// New finds pdftotext and pdftoppm in PATH. If one is missing, the error
// is ocr.ErrUnavailable.
func New() (*Poppler, error) {
	text, err := exec.LookPath("pdftotext")
	if err != nil {
		return nil, fmt.Errorf("pdftotext not found: %w", ocr.ErrUnavailable)
	}
	ppm, err := exec.LookPath("pdftoppm")
	if err != nil {
		return nil, fmt.Errorf("pdftoppm not found: %w", ocr.ErrUnavailable)
	}
	images, _ := exec.LookPath("pdfimages") // in the same package as the other two
	// "pdftotext version 26.11.0" goes to stderr.
	out, err := exec.Command(text, "-v").CombinedOutput()
	if err != nil {
		return nil, fmt.Errorf("pdftotext -v: %v: %w", err, ocr.ErrUnavailable)
	}
	return &Poppler{pdftotext: text, pdftoppm: ppm, pdfimages: images, version: parseVersion(string(out))}, nil
}

// parseVersion takes "26.11.0" from "pdftotext version 26.11.0\n…".
func parseVersion(out string) string {
	first, _, _ := strings.Cut(out, "\n")
	if _, v, ok := strings.Cut(first, "version "); ok {
		return strings.TrimSpace(v)
	}
	return "unknown"
}

// Name is e.g. "pdftotext 26.11.0".
func (p *Poppler) Name() string { return "pdftotext " + p.version }

// TextLayer runs `pdftotext -bbox-layout` on the first maxPages pages.
func (p *Poppler) TextLayer(ctx context.Context, pdf []byte, maxPages int) ([]ocr.Page, error) {
	out, err := run(ctx, pdf, p.pdftotext,
		"-q", "-bbox-layout", "-f", "1", "-l", strconv.Itoa(maxPages), "-", "-")
	if err != nil {
		return nil, fmt.Errorf("pdftotext: %w", err)
	}
	return parseBBoxLayout(out)
}

// checkLongSide: the size at which ScannedPages looks at a page. A line of text
// is then about 12 pixels high.
const checkLongSide = 1000

// ScannedPages looks at every page with a text layer that pictures cover for the
// larger part, as `pdfimages -list` says. It is a scan if its text is not
// drawn: drawing the page with and without fonts gives the same. Scanners lay
// their text invisibly over the picture or hide it behind it. A digital page
// with a picture behind its text draws the text.
func (p *Poppler) ScannedPages(ctx context.Context, pdf []byte, pages []ocr.Page) (map[int]bool, error) {
	if !slices.ContainsFunc(pages, func(page ocr.Page) bool { return len(page.Words) > 0 }) {
		return nil, nil
	}
	if p.pdfimages == "" {
		return nil, fmt.Errorf("pdfimages not found: %w", ocr.ErrUnavailable)
	}
	list, err := run(ctx, pdf, p.pdfimages, "-list", "-f", "1", "-l", strconv.Itoa(len(pages)), "-")
	if err != nil {
		return nil, fmt.Errorf("pdfimages: %w", err)
	}
	scanned := map[int]bool{}
	for number, area := range pictureAreas(string(list)) {
		if number < 1 || number > len(pages) {
			continue
		}
		page := pages[number-1]
		if len(page.Words) == 0 || area < 0.5*page.Width*page.Height {
			continue
		}
		with, err := p.gray(ctx, pdf, number, "yes")
		if err != nil {
			return nil, err
		}
		without, err := p.gray(ctx, pdf, number, "no")
		if err != nil {
			return nil, err
		}
		scanned[number] = !drawsWords(with, without, page.Words)
	}
	return scanned, nil
}

// pictureAreas adds up the pictures of every page, in square points.
func pictureAreas(list string) map[int]float64 {
	areas := map[int]float64{}
	for _, line := range strings.Split(list, "\n") {
		// page num type width height color comp bpc enc interp object ID x-ppi y-ppi size ratio
		// counted from the end behind the object: a picture without one is "[inline]"
		f := strings.Fields(line)
		if len(f) < 15 || f[2] != "image" {
			continue
		}
		page, err := strconv.Atoi(f[0])
		var n [4]float64
		for i, column := range []int{3, 4, len(f) - 4, len(f) - 3} {
			if err == nil {
				n[i], err = strconv.ParseFloat(f[column], 64)
			}
		}
		if err == nil && n[2] > 0 && n[3] > 0 {
			areas[page] += n[0] / n[2] * 72 * n[1] / n[3] * 72
		}
	}
	return areas
}

// gray draws a small grey picture of a page, with or without its fonts.
func (p *Poppler) gray(ctx context.Context, pdf []byte, number int, fonts string) (*image.Gray, error) {
	n := strconv.Itoa(number)
	out, err := run(ctx, pdf, p.pdftoppm, "-q", "-gray", "-freetype", fonts,
		"-scale-to", strconv.Itoa(checkLongSide), "-f", n, "-l", n, "-singlefile", "-")
	if err != nil {
		return nil, fmt.Errorf("pdftoppm: small page %d: %w", number, err)
	}
	img, err := decodePNM(out)
	if err != nil {
		return nil, fmt.Errorf("pdftoppm: small page %d: %w", number, err)
	}
	g, ok := img.(*image.Gray)
	if !ok {
		return nil, fmt.Errorf("pdftoppm: small page %d: not grey", number)
	}
	return g, nil
}

// drawsWords: do the two pictures of a page differ where most of its words are?
func drawsWords(with, without *image.Gray, words []core.OCRWord) bool {
	const visible = 24 // grey levels
	if with.Rect != without.Rect {
		return true // cannot tell: the text layer counts
	}
	w, h := float64(with.Rect.Dx()), float64(with.Rect.Dy())
	drawn := 0
	for _, word := range words {
		b := word.Box
		place := image.Rect(int(b.X*w), int(b.Y*h), int((b.X+b.W)*w)+1, int((b.Y+b.H)*h)+1).Intersect(with.Rect)
		if differ(with, without, place, visible) {
			drawn++
		}
	}
	return 2*drawn >= len(words)
}

func differ(a, b *image.Gray, place image.Rectangle, by int) bool {
	for y := place.Min.Y; y < place.Max.Y; y++ {
		for x := place.Min.X; x < place.Max.X; x++ {
			if d := int(a.GrayAt(x, y).Y) - int(b.GrayAt(x, y).Y); d >= by || -d >= by {
				return true
			}
		}
	}
	return false
}

// RenderPage runs pdftoppm for one page and returns it as PNG. The PNG is made
// here: pdftoppm takes 11 s to compress the page of a scan with some noise.
func (p *Poppler) RenderPage(ctx context.Context, pdf []byte, number int) ([]byte, error) {
	n := strconv.Itoa(number)
	out, err := run(ctx, pdf, p.pdftoppm,
		"-q", "-scale-to", strconv.Itoa(RenderLongSide), "-f", n, "-l", n, "-singlefile", "-")
	if err != nil {
		return nil, fmt.Errorf("pdftoppm: %w", err)
	}
	if len(out) == 0 {
		return nil, fmt.Errorf("pdftoppm: page %d: no image", number)
	}
	img, err := decodePNM(out)
	if err != nil {
		return nil, fmt.Errorf("pdftoppm: page %d: %w", number, err)
	}
	var page bytes.Buffer
	enc := png.Encoder{CompressionLevel: png.BestSpeed}
	if err := enc.Encode(&page, img); err != nil {
		return nil, fmt.Errorf("page %d: %w", number, err)
	}
	return page.Bytes(), nil
}

// decodePNM reads what pdftoppm writes without -png: "P6" (colour) or "P5"
// (grey), width, height, 255, then the pixels.
func decodePNM(data []byte) (image.Image, error) {
	var kind string
	var w, h, depth int
	r := bytes.NewReader(data)
	if _, err := fmt.Fscanf(r, "%2s\n%d %d\n%d\n", &kind, &w, &h, &depth); err != nil {
		return nil, fmt.Errorf("image header: %w", err)
	}
	colours := map[string]int{"P5": 1, "P6": 3}[kind]
	pix := data[len(data)-r.Len():]
	if colours == 0 || depth != 255 || w <= 0 || h <= 0 || len(pix) != w*h*colours {
		return nil, fmt.Errorf("image: kind %q, %d×%d, %d bytes", kind, w, h, len(pix))
	}
	if colours == 1 {
		return &image.Gray{Pix: pix, Stride: w, Rect: image.Rect(0, 0, w, h)}, nil
	}
	img := image.NewRGBA(image.Rect(0, 0, w, h))
	for i := range w * h {
		copy(img.Pix[4*i:], pix[3*i:3*i+3])
		img.Pix[4*i+3] = 255
	}
	return img, nil
}

// run starts the program with stdin and returns stdout. On an error, the
// beginning of stderr goes into the error (Poppler only writes messages
// like "Syntax Error" there, never document content).
func run(ctx context.Context, stdin []byte, program string, args ...string) ([]byte, error) {
	cmd := exec.CommandContext(ctx, program, args...)
	cmd.Stdin = bytes.NewReader(stdin)
	var stdout, stderr bytes.Buffer
	cmd.Stdout, cmd.Stderr = &stdout, &stderr
	if err := cmd.Run(); err != nil {
		if ctx.Err() != nil {
			return nil, ctx.Err()
		}
		msg := strings.TrimSpace(stderr.String())
		if len(msg) > 200 {
			msg = msg[:200]
		}
		return nil, fmt.Errorf("%v: %s", err, msg)
	}
	return stdout.Bytes(), nil
}

// The XHTML from pdftotext -bbox-layout:
//
//	<html><body><doc>
//	  <page width="595.27" height="841.88">
//	    <flow><block><line>
//	      <word xMin="56.69" yMin="56.63" xMax="104.81" yMax="71.63">Labor</word>
//
// Coordinates are PDF points with the origin top left.
type bboxHTML struct {
	Pages []bboxPage `xml:"body>doc>page"`
}

type bboxPage struct {
	Width  float64    `xml:"width,attr"`
	Height float64    `xml:"height,attr"`
	Flows  []bboxFlow `xml:"flow"`
}

type bboxFlow struct {
	Blocks []struct {
		Lines []struct {
			Words []bboxWord `xml:"word"`
		} `xml:"line"`
	} `xml:"block"`
}

type bboxWord struct {
	XMin float64 `xml:"xMin,attr"`
	YMin float64 `xml:"yMin,attr"`
	XMax float64 `xml:"xMax,attr"`
	YMax float64 `xml:"yMax,attr"`
	Text string  `xml:",chardata"`
}

// parseBBoxLayout turns the XHTML into pages with words. Positions become
// fractions of the page; every <line> gets its own Line number.
func parseBBoxLayout(out []byte) ([]ocr.Page, error) {
	var doc bboxHTML
	d := xml.NewDecoder(bytes.NewReader(out))
	d.Entity = xml.HTMLEntity
	if err := d.Decode(&doc); err != nil {
		return nil, fmt.Errorf("pdftotext output: %w", err)
	}

	pages := make([]ocr.Page, 0, len(doc.Pages))
	for _, bp := range doc.Pages {
		page := ocr.Page{Width: bp.Width, Height: bp.Height, Words: []core.OCRWord{}}
		if bp.Width <= 0 || bp.Height <= 0 {
			pages = append(pages, page) // no usable size: treat as page without text
			continue
		}
		line := 0
		for _, f := range bp.Flows {
			for _, b := range f.Blocks {
				for _, l := range b.Lines {
					for _, w := range l.Words {
						text := strings.TrimSpace(w.Text)
						if text == "" {
							continue
						}
						page.Words = append(page.Words, core.OCRWord{
							Text:   text,
							Source: core.SourcePDFText,
							Line:   line,
							Box: core.Box{
								X: w.XMin / bp.Width,
								Y: w.YMin / bp.Height,
								W: (w.XMax - w.XMin) / bp.Width,
								H: (w.YMax - w.YMin) / bp.Height,
							},
						})
					}
					line++
				}
			}
		}
		pages = append(pages, page)
	}
	return pages, nil
}

package kinddoc

import (
	_ "embed"
	"slices"
	"strings"
	"unicode/utf8"

	"golang.org/x/image/font"
	"golang.org/x/image/font/opentype"
	"golang.org/x/text/encoding/charmap"
)

// Liberation Sans has the widths of Arial and Helvetica, so a page looks as many
// laboratories and practices print it, and the same positions fit the Helvetica
// of a PDF. The Go font is no choice: its zero has a stroke, and some versions of
// Tesseract read it as an 8. License: fonts/LICENSE.txt.
var (
	//go:embed fonts/LiberationSans-Regular.ttf
	regularTTF []byte
	//go:embed fonts/LiberationSans-Bold.ttf
	boldTTF []byte

	regular, bold = parseFont(regularTTF), parseFont(boldTTF)
)

func parseFont(ttf []byte) *opentype.Font {
	f, err := opentype.Parse(ttf)
	if err != nil {
		panic(err)
	}
	return f
}

// How a page is printed ("print" in the head of a case).
const (
	printRuled   = "ruled"   // tables with ruled lines, the usual one
	printDotted  = "dotted"  // a dotted line right below every row, as forms have it
	printLeaders = "leaders" // dots from a cell to the number in the next one, ending right at it
	printItalics = "italics" // as ruled, the marked values in bold italics, their units upright
)

var prints = []string{printRuled, printDotted, printLeaders, printItalics}

const footer = "TESTDOKUMENT – alle Angaben sind erfunden (synthetische Daten)."

// A4 in points, and the largest print of a varied page (Case.size).
const (
	pageWidth, pageHeight = 595.0, 842.0
	margin                = 50.0
	normalSize, maxSize   = 10.0, 11.0
	cellPadding           = 4.0
)

// sheet is a page in points, y downwards.
type sheet struct {
	texts []text
	rules []rule
}

// text at its baseline.
type text struct {
	x, y, size float64
	font       *opentype.Font
	s          string
	italics    bool
}

type rule struct {
	x0, y0, x1, y1 float64
	dotted         bool
}

// A dotted line: dots of this size, one every dotStep.
const dotSize, dotStep = 0.7, 2.0

func newFace(f *opentype.Font, size, dpi float64) font.Face {
	face, err := opentype.NewFace(f, &opentype.FaceOptions{Size: size, DPI: dpi, Hinting: font.HintingNone})
	if err != nil {
		panic(err) // only for an impossible size
	}
	return face
}

// width of a text in points.
func width(s string, f *opentype.Font, size float64) float64 {
	return float64(font.MeasureString(newFace(f, 100, 72), s)) / 64 * size / 100
}

// printable reports the first line that a document cannot show.
func (c *Case) printable() error {
	if slices.Contains(c.Looks, LookNote) {
		if i := slices.IndexFunc(c.lines, func(l line) bool { return l.cells != nil }); i >= 0 {
			return inLine(c.lines[i].number, "a note has no table")
		}
		if len(c.Looks) == 1 {
			return nil // plain text shows everything
		}
	}
	for _, l := range c.lines {
		for _, r := range l.text {
			if b, ok := charmap.Windows1252.EncodeRune(r); !ok || b < ' ' {
				return inLine(l.number, "a PDF cannot show %q", r)
			}
		}
	}
	_, err := c.layout(maxSize)
	return err
}

// layout places the lines on the page.
func (c *Case) layout(size float64) (sheet, error) {
	var p sheet
	y := margin
	for i := 0; i < len(c.lines); {
		l := c.lines[i]
		if l.cells != nil {
			end := i
			for end < len(c.lines) && c.lines[end].cells != nil {
				end++
			}
			next, err := p.table(c.lines[i:end], c.Print, y, size)
			if err != nil {
				return p, err
			}
			y, i = next+size, end
		} else {
			t := text{x: margin, y: y, size: size, font: regular, s: l.text}
			title, isTitle := strings.CutPrefix(l.text, "# ")
			if isTitle {
				t.s, t.size, t.font = title, size*1.5, bold
			}
			if w := width(t.s, t.font, t.size); w > pageWidth-2*margin {
				return p, inLine(l.number, "too long for the page, %d of %d characters fit",
					int(float64(utf8.RuneCountInString(t.s))*(pageWidth-2*margin)/w), utf8.RuneCountInString(t.s))
			}
			p.texts = append(p.texts, t)
			if c.Print == printDotted && !isTitle && t.s != "" {
				p.dots(y, size)
			}
			y += t.size * 1.6
			i++
		}
		if y > pageHeight-margin {
			return p, inLine(c.lines[i-1].number, "the page is full")
		}
	}
	p.texts = append(p.texts, text{x: margin, y: pageHeight - 28, size: 7, font: regular, s: footer})
	return p, nil
}

// dots draws a dotted line right below the text at y.
func (p *sheet) dots(y, size float64) {
	y += size * 0.25
	p.rules = append(p.rules, rule{margin, y, pageWidth - margin, y, true})
}

// table draws a table and returns where it ends.
func (p *sheet) table(rows []line, print string, y, size float64) (float64, error) {
	fontOf := func(row line) *opentype.Font {
		if row.heading {
			return bold
		}
		return regular
	}
	wide := make([]float64, len(rows[0].cells))
	free := pageWidth - 2*margin
	widest := 0
	for k := range wide {
		for _, row := range rows {
			wide[k] = max(wide[k], width(row.cells[k], fontOf(row), size))
		}
		free -= wide[k]
		if wide[k] > wide[widest] {
			widest = k
		}
	}
	// A table that is too wide is printed as practices print their lists: the long texts go
	// on in the next line, and the rows are hardly further apart than these lines.
	gap, above := size*1.9, size*1.2
	padding := 2 * cellPadding * float64(len(wide))
	long := free < padding
	if long {
		free, wide[widest] = padding, wide[widest]+free-padding
		gap, above = size*1.5, size*1.1
		if wide[widest] < 10*size || print == printItalics {
			return 0, inLine(rows[0].number, "the table is too wide for the page")
		}
	}
	free /= float64(len(wide))
	xs := []float64{margin}
	for _, w := range wide {
		xs = append(xs, xs[len(xs)-1]+w+free)
	}
	ruled := print == printRuled || print == printItalics
	border := y - above // above the first row
	top := border
	for _, row := range rows {
		if ruled {
			p.rules = append(p.rules, rule{margin, border, pageWidth - margin, border, false})
		}
		more := 0.0 // the further lines of the row
		for k, s := range row.cells {
			x := xs[k] + cellPadding
			if long && k == widest {
				lines := wrap(s, fontOf(row), size, wide[k])
				for n, l := range lines[:len(lines)-1] {
					p.texts = append(p.texts, text{x: x, y: y + float64(n)*size*lineStep, size: size, font: fontOf(row), s: l})
				}
				more = float64(len(lines)-1) * size * lineStep
				p.texts = append(p.texts, text{x: x, y: y + more, size: size, font: fontOf(row), s: lines[len(lines)-1]})
				continue
			}
			if v := row.values[k]; print == printItalics && v.to > v.from {
				p.italics(s, v, x, y, size)
			} else {
				p.texts = append(p.texts, text{x: x, y: y, size: size, font: fontOf(row), s: s})
			}
			if print == printLeaders && k > 0 && !row.heading && startsWithNumber(s) {
				p.leader(xs[k-1]+cellPadding+width(row.cells[k-1], fontOf(row), size)+size*0.3, x, y, size)
			}
		}
		if print == printDotted {
			p.dots(y+more, size)
		}
		y += gap + more
		border += gap + more
	}
	if ruled {
		p.rules = append(p.rules, rule{margin, border, pageWidth - margin, border, false})
		for _, x := range xs {
			p.rules = append(p.rules, rule{x, top, x, border, false})
		}
	}
	return y, nil
}

// lineStep is the distance between the lines of one cell, in sizes of the print.
const lineStep = 1.25

// wrap breaks a text into lines that are not wider than wide. A number stays with its
// unit, the word behind it.
func wrap(s string, f *opentype.Font, size, wide float64) []string {
	var lines []string
	line, words := "", strings.Fields(s)
	for i := 0; i < len(words); i++ {
		word := words[i]
		if !isUnit(word) && i+1 < len(words) {
			i++
			word += " " + words[i]
		}
		if next := strings.TrimSpace(line + " " + word); line == "" || width(next, f, size) <= wide {
			line = next
			continue
		}
		lines = append(lines, line)
		line = word
	}
	return append(lines, line)
}

// italics prints a cell with the value in bold italics.
func (p *sheet) italics(s string, value span, x, y, size float64) {
	for _, t := range []text{
		{font: regular, s: s[:value.from]},
		{font: bold, s: s[value.from:value.to], italics: true},
		{font: regular, s: s[value.to:]},
	} {
		if t.s != "" {
			t.x, t.y, t.size = x, y, size
			p.texts = append(p.texts, t)
			x += width(t.s, t.font, size)
		}
	}
}

// leader prints dots between two places, the last one right at the second.
func (p *sheet) leader(from, to, y, size float64) {
	one := width(".", regular, size)
	if n := int((to - from) / one); n > 0 {
		p.texts = append(p.texts, text{x: to - float64(n)*one, y: y, size: size, font: regular, s: strings.Repeat(".", n)})
	}
}

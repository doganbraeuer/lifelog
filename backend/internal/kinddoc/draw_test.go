package kinddoc

import (
	"bytes"
	"image/jpeg"
	"math"
	"os/exec"
	"slices"
	"strings"
	"testing"

	"golang.org/x/image/font/sfnt"
	"golang.org/x/text/encoding/charmap"

	"lifelog/backend/internal/core"
)

const weekText = `date: 2026-11-30
issuer: Verein
looks: clean, scan, photo, note
---
# Übung (1\2)
Distanz [distance:7,5 km], Weg [route:„Süd“ – 5 €]
`

const tableText = `date: 2026-11-30
looks: clean
print: %
---
| Distanz | [distance:7,5 km] |
| Weg | [route:Park] |
`

// The same text gives the same document, and every look and variant another one.
func TestMake_SameBytes(t *testing.T) {
	seen := map[string]string{}
	for _, look := range Looks {
		for variant := range 2 {
			c := mustParse(t, weekText, variant)
			d, err := c.Make(look)
			if err != nil {
				t.Fatal(err)
			}
			again, _ := mustParse(t, weekText, variant).Make(look)
			if !bytes.Equal(d.Data, again.Data) {
				t.Errorf("%s: other bytes the second time", d.Name)
			}
			if other := seen[string(d.Data)]; other != "" {
				t.Errorf("%s is the same as %s", d.Name, other)
			}
			seen[string(d.Data)] = d.Name
		}
	}
	c := mustParse(t, weekText, 0)
	note, _ := c.Make(LookNote)
	if want := "Übung (1\\2)\nDistanz 7,5 km, Weg „Süd“ – 5 €\n"; string(note.Data) != want || note.MimeType != core.MimeText || note.Name != "club_training_week_note.txt" {
		t.Errorf("note %s %s %q", note.Name, note.MimeType, note.Data)
	}
	photo, _ := mustParse(t, weekText, 1).Make(LookPhoto)
	if _, err := jpeg.Decode(bytes.NewReader(photo.Data)); err != nil || photo.Name != "club_training_week_1_photo.jpg" {
		t.Errorf("photo %s: %v", photo.Name, err)
	}
	if _, err := c.Make("fax"); err == nil {
		t.Error("an unknown look must be an error")
	}
}

// A PDF shows its text; a scan has none, it is a picture.
func TestMake_TextLayer(t *testing.T) {
	if _, err := exec.LookPath("pdftotext"); err != nil {
		t.Skip("pdftotext not installed (part of poppler)")
	}
	c := mustParse(t, weekText, 0)
	for look, want := range map[string][]string{LookClean: {`Übung (1\2)`, "Distanz 7,5 km, Weg „Süd“ – 5 €", footer}, LookScan: nil} {
		d, err := c.Make(look)
		if err != nil {
			t.Fatal(err)
		}
		cmd := exec.CommandContext(t.Context(), "pdftotext", "-enc", "UTF-8", "-layout", "-", "-")
		cmd.Stdin = bytes.NewReader(d.Data)
		out, err := cmd.Output()
		if err != nil {
			t.Fatal(err)
		}
		for _, line := range want {
			if !strings.Contains(string(out), line) {
				t.Errorf("%s: %q is not in\n%s", look, line, out)
			}
		}
		if want == nil && strings.TrimSpace(string(out)) != "" {
			t.Errorf("%s has the text %q", look, out)
		}
	}
}

// A dotted leader ends right at the number, and only at a number.
func TestLayout_Leaders(t *testing.T) {
	p, err := mustPrint(t, printLeaders).layout(normalSize)
	if err != nil {
		t.Fatal(err)
	}
	var leaders []text
	at := map[string]float64{}
	for _, tx := range p.texts {
		at[tx.s] = tx.x
		if strings.Trim(tx.s, ".") == "" {
			leaders = append(leaders, tx)
		}
	}
	if len(leaders) != 1 || len(p.rules) != 0 {
		t.Fatalf("%d leaders, %d lines, want 1 and 0", len(leaders), len(p.rules))
	}
	l := leaders[0]
	if end := l.x + width(l.s, l.font, l.size); math.Abs(end-at["7,5 km"]) > 0.1 || len(l.s) < 20 {
		t.Errorf("%d dots end at %.2f, the number begins at %.2f", len(l.s), end, at["7,5 km"])
	}
}

// A dotted line runs right below every row.
func TestLayout_Dotted(t *testing.T) {
	p, err := mustPrint(t, printDotted).layout(normalSize)
	if err != nil {
		t.Fatal(err)
	}
	if len(p.rules) != 2 {
		t.Fatalf("%d lines for 2 rows", len(p.rules))
	}
	for i, r := range p.rules {
		if below := r.y0 - p.texts[2*i].y; !r.dotted || below <= 0 || below > normalSize/2 {
			t.Errorf("row %d: %+v, %.1f below its text", i, r, below)
		}
	}
}

// The marked detail of a cell is in bold italics, what stands beside it is not.
func TestLayout_Italics(t *testing.T) {
	c := mustParse(t, "looks: clean, scan\nprint: italics\n---\n| Weg | Distanz |\n| [route:Park] | ca. [distance:17,1|km] km |\n", 0)
	p, err := c.layout(normalSize)
	if err != nil {
		t.Fatal(err)
	}
	var got []string
	at := 0.0
	for _, tx := range p.texts[:len(p.texts)-1] { // without the footer
		s := tx.s
		if tx.italics {
			s = "/" + s + "/"
			if tx.font != bold {
				t.Errorf("%q is not bold", tx.s)
			}
		}
		if tx.s == " km" && math.Abs(tx.x-at) > 0.1 {
			t.Errorf("the unit begins at %.2f, the number ends at %.2f", tx.x, at)
		}
		at = tx.x + width(tx.s, tx.font, tx.size)
		got = append(got, s)
	}
	if want := []string{"Weg", "Distanz", "/Park/", "ca. ", "/17,1/", " km"}; !slices.Equal(got, want) {
		t.Errorf("printed %q, want %q", got, want)
	}
}

func mustPrint(t *testing.T, print string) *Case {
	t.Helper()
	c := mustParse(t, strings.Replace(tableText, "%", print, 1), 0)
	return &c
}

// Every sign that a PDF can show is in the fonts of a picture too.
func TestFonts_HaveTheSignsOfAPDF(t *testing.T) {
	var b sfnt.Buffer
	for c := 0x20; c <= 0xff; c++ {
		r := charmap.Windows1252.DecodeByte(byte(c))
		if r == '\ufffd' || r == 0x7f || r == 0xad { // unused, delete, soft hyphen
			continue
		}
		for _, f := range []*sfnt.Font{regular, bold} {
			if i, err := f.GlyphIndex(&b, r); err != nil || i == 0 {
				t.Errorf("%q is not in the font (%v)", r, err)
			}
		}
	}
}

// A text that is too long for its table goes on in the next line, which is closer than the
// next row. A number stays with its unit.
func TestLayout_LongCell(t *testing.T) {
	c, err := parse("looks: clean\n---\n| [distance:5 km] | "+strings.Repeat("Donauweg ", 14)+"|\n| [distance:7 km] | Park |\n", 0)
	if err != nil {
		t.Fatal(err)
	}
	p, err := c.layout(normalSize)
	if err != nil || len(p.texts) != 6 { // two days, two lines, one text, the footer
		t.Fatalf("%+v, %v", p.texts, err)
	}
	first, next, below := p.texts[1], p.texts[2], p.texts[3]
	if line, row := next.y-first.y, below.y-next.y; next.x != first.x || line != normalSize*lineStep || row <= line || row > 1.3*line {
		t.Errorf("first line %+v, second %+v, next row %+v", first, next, below)
	}
	wide := width("Park 12 k", regular, normalSize)
	if got := wrap("Park 12 km weit", regular, normalSize, wide); !slices.Equal(got, []string{"Park", "12 km", "weit"}) {
		t.Errorf("%q", got)
	}
}

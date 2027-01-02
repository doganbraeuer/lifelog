// Package kinddoc makes the test documents of the kinds of entries from texts
// with marks. Everything in them is invented. A document is made when it is
// needed, so the repo holds no picture, and a document cannot differ from its
// right answers. Only cmd/kindcheck and tests use it, never the server
// (TestOnlyForTheExam in cmd/kindcheck). How to write a case: testdata/kinds/README.md.
//
// A case is a file <module>/<kind>/<name>.txt: a head, a line "---", then the
// document as it is printed. What has to be found is marked where it stands:
//
//	[amount:200 mg]                 a field of the kind; the last word of a number is its unit
//	[pulse:68|/min]                 the unit is known, but not printed here
//	[result:kein Riss=ohne Riss]    another right way to write it
//	[date:12.01.2026]               the own date of the details in this row or line
//	[name:Ferritin] [value:14 µg/l] a value without a field, with its printed name
//
// A line that begins with "# " is a title, one between "|" a row of a table,
// everything else a line of text.
//
// The details in one row of a table belong together (Detail.Row) if the table is a
// list: two marks or more in at least one row, and details in at least two. The
// first row of a list is its heading, if it has no mark. Everywhere else details
// have no row: several of them in one line of text or in several lines do not say
// what belongs together, and neither does a form, a table with one mark per row.
//
// A table whose first row has several [date:…] and no detail has a column per day: that is
// the own date of the details below it, and they belong together.
package kinddoc

import (
	"errors"
	"fmt"
	"io/fs"
	"math/rand/v2"
	"path"
	"regexp"
	"slices"
	"strconv"
	"strings"
	"time"

	"lifelog/backend/internal/core"
)

// Case is a document and its right answers.
type Case struct {
	Module, Kind, Name string
	Variant            int    // 0: as written; others have other digits (Parse)
	Date               string // of the document, "YYYY-MM-DD", "" if it has none
	Now                string // the day a note is entered
	Issuer             string
	Looks              []string // of Looks
	Print              string   // of prints
	Details            []Detail

	lines []line
}

// Detail is one right answer.
type Detail struct {
	Field string // "" for a value without a field, which has Name
	Name  string // as printed beside the value
	// Context is what the title above says the value refers to (core.Fact.Context), "" if none
	// does. Only for a value without a field.
	Context string
	Way
	Other []Way // further right ways to write it
	Row   int   // details with the same row belong together; 0: none
	// Date is the detail's own date, "YYYY-MM-DD", PrintedDate the same as it
	// stands in the document ("16.11."); "" if it has none.
	Date, PrintedDate string
}

// Way is a way to write a detail.
type Way struct{ Value, Unit string }

// line of a document as it is printed, without marks.
type line struct {
	number  int // in the case file
	text    string
	cells   []string // of a row of a table; nil: no row
	heading bool     // the first row of a list, if it has no mark
	values  []span   // where the marked detail of each cell stands, for printItalics
}

// span: a part of a cell, in bytes; empty if both are the same.
type span struct{ from, to int }

var (
	mark     = regexp.MustCompile(`\[([a-z][a-z0-9_]*):([^\[\]]+)\]`)
	shortDay = regexp.MustCompile(`^\d\d?\.\d\d?\.$`)
	anyDigit = regexp.MustCompile(`[1-9]`)
)

// Marks that are no field. If a kind has a field of that name, it is the field.
const (
	markDate    = "date"
	markName    = "name"
	markContext = "context"
	markValue   = "value"
)

// Files returns the paths of all cases of a folder.
func Files(cases fs.FS) ([]string, error) {
	var files []string
	err := fs.WalkDir(cases, ".", func(name string, d fs.DirEntry, err error) error {
		if err != nil || d.IsDir() || strings.HasPrefix(d.Name(), ".") {
			return err
		}
		if strings.Count(name, "/") != 2 || path.Ext(name) != ".txt" {
			return fmt.Errorf("%s: a case is a file <module>/<kind>/<name>.txt", name)
		}
		files = append(files, name)
		return nil
	})
	if err == nil && len(files) == 0 {
		err = errors.New("no cases")
	}
	return files, err
}

// Parse reads the case file with this path. kindOf finds its kind, normally
// core.KindOf. Variant 0 is the case as written; every other one has other digits
// in its numbers, and varied looks (Make). Every error names the file and, if
// there is one, the line.
func Parse(cases fs.FS, file string, variant int, kindOf func(module, kind string) (core.Kind, bool)) (Case, error) {
	data, err := fs.ReadFile(cases, file)
	if err != nil {
		return Case{}, err // names the file
	}
	kindDir, name := path.Split(file)
	moduleDir, kind := path.Split(path.Clean(kindDir))
	c := Case{Module: path.Clean(moduleDir), Kind: kind, Name: strings.TrimSuffix(name, ".txt"), Variant: variant, Print: printRuled}
	k, ok := kindOf(c.Module, c.Kind)
	if !ok {
		return c, fmt.Errorf("%s: no kind %s/%s", file, c.Module, c.Kind)
	}
	if err := c.parse(string(data), k); err != nil {
		return c, fmt.Errorf("%s%w", file, err)
	}
	return c, nil
}

// inLine is an error at a line of a case file, inFile one of the whole file.
func inLine(number int, format string, args ...any) error {
	return fmt.Errorf(", line %d: "+format, append([]any{number}, args...)...)
}

func inFile(format string, args ...any) error { return fmt.Errorf(": "+format, args...) }

func (c *Case) parse(text string, k core.Kind) error {
	text = strings.TrimPrefix(strings.ReplaceAll(text, "\r\n", "\n"), "\ufeff") // as Windows may save it
	head, body, ok := strings.Cut(text, "\n---\n")
	if !ok {
		return inFile(`no line "---" after the head`)
	}
	headLines := strings.Split(head, "\n")
	if err := c.parseHead(headLines); err != nil {
		return err
	}
	var digits *rand.Rand
	if c.Variant > 0 {
		digits = c.random("digits")
	}
	p := parser{c: c, kind: k, digits: digits}
	for i, l := range strings.Split(strings.TrimRight(body, "\n"), "\n") {
		if err := p.line(len(headLines)+2+i, l); err != nil {
			return err
		}
	}
	p.endTable()
	return c.printable()
}

func (c *Case) parseHead(lines []string) error {
	seen := map[string]bool{}
	for i, l := range lines {
		key, value, ok := strings.Cut(l, ":")
		value = strings.TrimSpace(value)
		if !ok || seen[key] {
			return inLine(i+1, "%q in the head, want each key once, as in \"looks: clean, scan\"", l)
		}
		seen[key] = true
		switch key {
		case "date", "now":
			if _, err := time.Parse(time.DateOnly, value); value != "" && err != nil {
				return inLine(i+1, "%s %q, want YYYY-MM-DD", key, value)
			}
			if key == "date" {
				c.Date = value
			} else {
				c.Now = value
			}
		case "issuer":
			c.Issuer = value
		case "looks":
			for _, look := range strings.Split(value, ",") {
				look = strings.TrimSpace(look)
				if !slices.Contains(Looks, look) || slices.Contains(c.Looks, look) {
					return inLine(i+1, "look %q, want each once of %s", look, strings.Join(Looks, ", "))
				}
				c.Looks = append(c.Looks, look)
			}
		case "print":
			if !slices.Contains(prints, value) {
				return inLine(i+1, "print %q, want one of %s", value, strings.Join(prints, ", "))
			}
			c.Print = value
		default:
			return inLine(i+1, "unknown key %q in the head", key)
		}
	}
	if len(c.Looks) == 0 {
		return inFile("no looks in the head")
	}
	if c.Now == "" {
		c.Now = c.Date
	}
	if c.Now == "" && slices.Contains(c.Looks, LookNote) {
		return inFile("a note needs a date or now in the head: the day it is entered")
	}
	return nil
}

// parser reads the lines of a document into c.
type parser struct {
	c      *Case
	kind   core.Kind
	digits *rand.Rand // nil: as written

	table   []tableRow // the rows of the open one
	lastRow int        // of all lists so far
	context string     // that the last title says
	days    []day      // above the columns of the open table, by cell; nil: none
}

// day is an own date; place: where it is printed in its line.
type day struct {
	date, printed string
	place         span
	row           int // above a column: that of the details below it
}

// tableRow: where a row stands in Case.lines, its marks, its details.
type tableRow struct{ line, marks, firstDetail, details int }

func (p *parser) line(number int, text string) error {
	table := strings.HasPrefix(text, "|")
	if !table {
		p.endTable()
	} else if len(text) < 2 || !strings.HasSuffix(text, "|") {
		return inLine(number, "a row of a table ends with |")
	}
	printed, details, spans, days, err := p.marks(number, text)
	if err != nil {
		return err
	}
	if len(days) > 1 && (!table || len(p.table) > 0 || len(details) > 0) {
		return inLine(number, "two dates")
	}
	l := line{number: number, text: printed}
	if table {
		at := 1
		for i, cell := range strings.Split(printed[1:len(printed)-1], "|") {
			end := at + len(cell)
			if len(days) > 1 {
				above := day{}
				for _, d := range days {
					if d.place.from >= at && d.place.to <= end {
						p.lastRow++
						above, above.row = d, p.lastRow
					}
				}
				p.days = append(p.days, above)
			}
			at += len(cell) - len(strings.TrimLeft(cell, " "))
			value := span{}
			for k, s := range spans {
				if s.from >= at && s.to <= end {
					value = span{s.from - at, s.to - at}
					if i < len(p.days) {
						if p.days[i].date == "" || len(days) > 0 {
							return inLine(number, "a detail needs one date, above its column or in its row")
						}
						details[k].Date, details[k].PrintedDate, details[k].Row = p.days[i].date, p.days[i].printed, p.days[i].row
					}
				}
			}
			l.cells, l.values = append(l.cells, strings.TrimSpace(cell)), append(l.values, value)
			at = end + 1
		}
		if len(p.table) > 0 {
			if want := len(p.c.lines[p.table[0].line].cells); len(l.cells) != want {
				return inLine(number, "%d cells, but %d in the first row of the table", len(l.cells), want)
			}
		}
		p.table = append(p.table, tableRow{len(p.c.lines), len(mark.FindAllString(text, -1)), len(p.c.Details), len(details)})
	}
	p.c.lines = append(p.c.lines, l)
	p.c.Details = append(p.c.Details, details...)
	return nil
}

// endTable: a list gets its heading and the numbers of its rows, a form neither.
func (p *parser) endTable() {
	if p.days != nil {
		p.c.lines[p.table[0].line].heading = true
		p.table, p.days = nil, nil
		return
	}
	isList, rows := false, 0
	for _, r := range p.table {
		isList = isList || r.marks > 1
		if r.details > 0 {
			rows++
		}
	}
	if isList {
		p.c.lines[p.table[0].line].heading = p.table[0].marks == 0
	}
	if isList && rows > 1 {
		for _, r := range p.table {
			if r.details == 0 {
				continue
			}
			p.lastRow++
			for i := range r.details {
				p.c.Details[r.firstDetail+i].Row = p.lastRow
			}
		}
	}
	p.table = nil
}

// marks returns a line as it is printed, and the details and the dates marked in it with
// their places.
func (p *parser) marks(number int, text string) (printed string, details []Detail, places []span, days []day, err error) {
	var name string
	var b strings.Builder
	end := 0
	for _, m := range mark.FindAllStringSubmatchIndex(text, -1) {
		b.WriteString(text[end:m[0]])
		end = m[1]
		id, content := text[m[2]:m[3]], text[m[4]:m[5]]
		field, isField := p.kind.FieldOf(id)
		switch {
		case !isField && id == markDate:
			date, err := isoDate(content, p.c.Date)
			if err != nil {
				return "", nil, nil, nil, inLine(number, "%w", err)
			}
			days = append(days, day{date: date, printed: content, place: span{b.Len(), b.Len() + len(content)}})
			b.WriteString(content)
		case !isField && id == markContext:
			printed, context, _ := strings.Cut(content, "=")
			if printed == "" || strings.HasPrefix(text, "|") ||
				!slices.ContainsFunc(core.Contexts(p.c.Module), func(c core.Context) bool { return c.ID == context }) {
				return "", nil, nil, nil, inLine(number, "[%s:%s]: want a title as in [context:Harn=urine], above the table", id, content)
			}
			p.context = context
			b.WriteString(printed)
		case !isField && id == markName:
			if name != "" {
				return "", nil, nil, nil, inLine(number, "name %q without a value", name)
			}
			name = content
			b.WriteString(content)
		case !isField && id != markValue:
			return "", nil, nil, nil, inLine(number, "%q is no field of %s", id, p.kind.ID)
		default:
			d := Detail{Name: name, Context: p.context}
			if isField {
				d = Detail{Field: id}
			} else if name == "" {
				return "", nil, nil, nil, inLine(number, "a value needs its [name:…] before it")
			} else {
				name = ""
			}
			shown, err := d.read(content, field, p.digits)
			if err != nil {
				return "", nil, nil, nil, inLine(number, "[%s:%s]: %w", id, content, err)
			}
			details = append(details, d)
			places = append(places, span{b.Len(), b.Len() + len(shown)})
			b.WriteString(shown)
		}
	}
	b.WriteString(text[end:])
	printed = b.String()
	switch {
	case strings.ContainsAny(printed, "[]"):
		return "", nil, nil, nil, inLine(number, "a bracket that is no mark like [field:value]")
	case name != "":
		return "", nil, nil, nil, inLine(number, "name %q without a value", name)
	case len(days) == 1 && len(details) == 0:
		return "", nil, nil, nil, inLine(number, "the date %q belongs to no detail of this line", days[0].printed)
	}
	if len(days) == 1 {
		for i := range details {
			details[i].Date, details[i].PrintedDate = days[0].date, days[0].printed
		}
	}
	return printed, details, places, days, nil
}

// read reads the content of a mark into d and returns what is printed. digits
// changes the digits of a number, but a zero stays one.
func (d *Detail) read(content string, f core.Field, digits *rand.Rand) (printed string, err error) {
	for i, way := range strings.Split(content, "=") {
		shown, unit, hidden := strings.Cut(way, "|")
		w := Way{Value: shown, Unit: unit}
		isNumber := f.Type == "number" || f.ID == "" && startsWithNumber(shown)
		if j := strings.LastIndex(shown, " "); isNumber && !hidden && j > 0 && isUnit(shown[j+1:]) {
			w = Way{Value: shown[:j], Unit: shown[j+1:]}
		}
		if strings.TrimSpace(w.Value) == "" || w.Value != strings.TrimSpace(w.Value) || hidden && w.Unit == "" {
			return "", errors.New("value or unit missing, or a space too much")
		}
		if i > 0 {
			d.Other = append(d.Other, w)
			continue
		}
		if isNumber && digits != nil {
			w.Value = anyDigit.ReplaceAllStringFunc(w.Value, func(string) string { return strconv.Itoa(1 + digits.IntN(9)) })
		}
		d.Way, printed = w, w.Value
		if !hidden && w.Unit != "" {
			printed += " " + w.Unit
		}
		if strings.TrimSpace(shown) != printed {
			break // other digits: the other ways do not say the same any more
		}
	}
	return printed, nil
}

func startsWithNumber(s string) bool {
	s = strings.TrimLeft(s, "<>≤≥+-−~ ")
	return s != "" && s[0] >= '0' && s[0] <= '9'
}

// isUnit: "mg", "%" or "10^9/l", but not the last digits of "10 000".
func isUnit(s string) bool { return strings.Trim(s, "0123456789.,") != "" }

// isoDate reads a printed date. One without a year has that of the document.
func isoDate(printed, document string) (string, error) {
	full := printed
	if shortDay.MatchString(printed) {
		if document == "" {
			return "", fmt.Errorf("date %q has no year, and the head has no date", printed)
		}
		full += document[:4]
	}
	t, err := time.Parse("2.1.2006", full)
	if err != nil {
		return "", fmt.Errorf("date %q, want a day like 12.01.2026 or 12.01.", printed)
	}
	return t.Format(time.DateOnly), nil
}

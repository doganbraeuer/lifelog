package main

import (
	"context"
	"encoding/json"
	"os"
	"os/exec"
	"path/filepath"
	"reflect"
	"regexp"
	"slices"
	"strings"
	"testing"
	"time"

	"lifelog/backend/internal/core"
	"lifelog/backend/internal/kinddoc"
)

const kindsDir = "../../testdata/readcheck-kinds"

func kindsFiles(t *testing.T) []string {
	t.Helper()
	files, err := documents(kindsDir)
	if err != nil {
		t.Fatal(err)
	}
	return files
}

func readTruth(t *testing.T, file string) truth {
	t.Helper()
	raw, err := os.ReadFile(truthPath(file))
	if err != nil {
		t.Fatal(err)
	}
	var tr truth
	if err := json.Unmarshal(raw, &tr); err != nil {
		t.Fatalf("%s: %v", file, err)
	}
	return tr
}

// printedText returns the text of a note or a PDF.
func printedText(t *testing.T, file string) string {
	t.Helper()
	if mimeOf(file) == core.MimeText {
		printed, err := os.ReadFile(file)
		if err != nil {
			t.Fatal(err)
		}
		return string(printed)
	}
	if _, err := exec.LookPath("pdftotext"); err != nil {
		t.Skip("pdftotext not installed (part of poppler)")
	}
	printed, err := exec.CommandContext(t.Context(), "pdftotext", "-layout", file, "-").Output()
	if err != nil {
		t.Fatal(err)
	}
	return string(printed)
}

// A wrong truth file would make a right reading look wrong. So every detail
// must stand in a line of its text or PDF, with its unit and its own date, and
// the date and the issuer of a PDF too. No test reads the photos; a photo of
// one of the PDFs must have the same truth.
func TestKinds_TruthStandsInTheDocument(t *testing.T) {
	kinds := map[string]bool{}
	for _, file := range kindsFiles(t) {
		tr := readTruth(t, file)
		kinds[tr.Kind] = true
		t.Run(filepath.Base(file), func(t *testing.T) {
			if mime := mimeOf(file); mime != core.MimeText && mime != core.MimePDF {
				pdf := strings.TrimSuffix(file, "_photo.jpg") + ".pdf"
				if _, err := os.Stat(pdf); err == nil && !reflect.DeepEqual(tr, readTruth(t, pdf)) {
					t.Error("not the same truth as the PDF")
				}
				return
			}
			printed := printedText(t, file)
			details := tr.Details
			if mimeOf(file) == "application/pdf" {
				details = append(details, detail{Value: tr.DocumentDate}, detail{Value: tr.Issuer})
			}
			for _, d := range details {
				if !slices.ContainsFunc(strings.Split(printed, "\n"), func(line string) bool {
					return d.printed().in(words(line)) && (d.Date == "" || hasDate(words(line), d.Date))
				}) {
					t.Errorf("%q is in no line of the document", d)
				}
			}
		})
	}
	for _, kind := range []string{"lab_report", "doctor_letter", "doctor_visit", "prescription", "infusion", "vaccination", "measurement", "wellbeing", "examination", "other"} {
		if !kinds[kind] {
			t.Errorf("no document of the kind %s", kind)
		}
		delete(kinds, kind)
	}
	if len(kinds) > 0 {
		t.Errorf("unknown kinds %v", kinds)
	}
}

// A reader that reads everything gets full marks for every document.
func TestKinds_PerfectReading(t *testing.T) {
	for _, file := range kindsFiles(t) {
		tr := readTruth(t, file)
		x := core.Extraction{Readable: true, FullText: "text", Type: "other"}
		date := "–"
		if tr.DocumentDate != "" {
			x.DocumentDate, date = &tr.DocumentDate, "ok"
		}
		for _, d := range tr.Details {
			d = d.printed()
			x.Facts = append(x.Facts, core.ExtractedFact{Name: strings.TrimSpace("detail " + d.Date), Value: d.Value, Unit: &d.Unit})
		}
		r := check(t.Context(), bothReader{fixedReader{x}, nil}, "m", file)
		if r.err != nil || r.correct != len(tr.Details) || r.dated != r.datedTotal || r.invented != 0 || dateOf(r) != date {
			t.Errorf("%s: %s %v", r.file, line(r), r.examples)
		}
	}
}

func TestCountDetails(t *testing.T) {
	facts := func(nameValueUnit ...string) (fs []core.Fact) {
		for i := 0; i < len(nameValueUnit); i += 3 {
			fs = append(fs, core.Fact{Name: nameValueUnit[i], Value: nameValueUnit[i+1], Unit: &nameValueUnit[i+2]})
		}
		return fs
	}
	amount := func(value, date string) detail { return detail{Field: "amount", Value: value, Unit: "mg", Date: date} }
	for _, tc := range []struct {
		name                     string
		details                  []detail
		facts                    []core.Fact
		found, dated, additional int
	}{
		{"value and unit apart", []detail{amount("500", "")}, facts("Dosis", "500", "mg"), 1, 0, 0},
		{"value and unit in one", []detail{amount("500", "")}, facts("Dosis", "500 mg", ""), 1, 0, 0},
		{"two details in one fact", []detail{{Field: "preparation", Value: "Ferromust"}, amount("500", "")}, facts("Ferromust", "500", "mg"), 2, 0, 0},
		{"part of another number", []detail{amount("500", "")}, facts("Dosis", "1500", "mg"), 0, 0, 1},
		{"part of a decimal number", []detail{amount("7", "")}, facts("Dosis", "7,5", "mg"), 0, 0, 1},
		{"another unit", []detail{amount("500", "")}, facts("Dosis", "500", "ml"), 0, 0, 1},
		{"unit before the value", []detail{{Value: "155,00", Unit: "EUR"}}, facts("Gesamtbetrag", "EUR 155,00", ""), 1, 0, 0},
		{"unit in the name", []detail{{Field: "pulse", Value: "68", Unit: "/min"}}, facts("Puls (/min)", "68", ""), 1, 0, 0},
		{"first word in the value", []detail{{Field: "symptoms", Value: "keine Schmerzen Knie"}}, facts("Schmerzen im Knie", "keine", ""), 1, 0, 0},
		{"another intake", []detail{{Field: "intake", Value: "1 0 1"}}, facts("Musterol", "1-0-0", ""), 0, 0, 1},
		{"other words between", []detail{{Field: "reason", Value: "Schmerzen Knie"}}, facts("Grund", "Schmerzen im rechten Knie", ""), 1, 0, 0},
		{"another way to write it", []detail{{Field: "sleep", Value: "fünf | 5", Unit: "Stunden | h"}}, facts("Schlaf", "5", "h"), 1, 0, 0},
		{"spoken blood pressure", []detail{{Field: "blood_pressure", Value: "138 88"}}, facts("Blutdruck", "138/88", "mmHg"), 1, 0, 0},
		{"Greek mu", []detail{{Field: "strength", Value: "75", Unit: "µg"}}, facts("Tyromust", "75", "μg"), 1, 0, 0},
		{"the same amount on two days, read once", []detail{amount("200", "12.01.2026"), amount("200", "26.01.2026")}, facts("Ferromust 26.01.2026", "200", "mg"), 1, 1, 0},
		{"two days, dates lost", []detail{amount("200", "12.01.2026"), amount("200", "26.01.2026")}, facts("Ferromust", "200", "mg", "Ferromust", "200", "mg"), 2, 0, 0},
		{"day and month printed, year added", []detail{{Field: "pulse", Value: "71", Date: "16.11."}}, facts("Puls 16.11.2026", "71", "/min"), 1, 1, 0},
		{"the date written another way", []detail{amount("200", "12.01.2026")}, facts("Ferromust 2026-01-12", "200", "mg"), 1, 1, 0},
		{"nothing to read", nil, facts("Karte", "bestellt", ""), 0, 0, 1},
	} {
		r := result{entry: core.Entry{Facts: tc.facts}}
		r.countDetails(tc.details)
		if r.correct != tc.found || r.missing != len(tc.details)-tc.found || r.dated != tc.dated || r.invented != tc.additional {
			t.Errorf("%s: found %d, missing %d, with date %d, additional %d; want %d, %d, %d, %d (%q)", tc.name,
				r.correct, r.missing, r.dated, r.invented, tc.found, len(tc.details)-tc.found, tc.dated, tc.additional, r.examples)
		}
	}
}

// Field, row and own date are counted beside the words of a detail.
func TestCountDetails_Places(t *testing.T) {
	fact := func(field, value string, row int, date string) core.Fact {
		f := core.Fact{Name: field, Field: field, Value: value, Row: row}
		if date != "" {
			f.Date = &date
		}
		return f
	}
	card := []detail{
		{Field: "preparation", Value: "Ferromust", Date: "12.01.", Row: 1}, {Field: "amount", Value: "200", Date: "12.01.", Row: 1},
		{Field: "preparation", Value: "Ferromust", Date: "26.01.", Row: 2}, {Field: "amount", Value: "200", Date: "26.01.", Row: 2},
	}
	const first, second = "2026-01-12", "2026-01-26"
	for _, tc := range []struct {
		name                string
		details             []detail
		facts               []core.Fact
		fields, rows, dated string
	}{
		{"all right, other numbers for the rows", card, []core.Fact{fact("preparation", "Ferromust", 7, first), fact("amount", "200", 7, first), fact("preparation", "Ferromust", 9, second), fact("amount", "200", 9, second)}, "4/4", "4/4", "4/4"},
		{"two fields exchanged", card, []core.Fact{fact("amount", "Ferromust", 1, first), fact("preparation", "200", 1, first), fact("preparation", "Ferromust", 2, second), fact("amount", "200", 2, second)}, "2/4", "4/4", "4/4"},
		{"one value in the other row", card, []core.Fact{fact("preparation", "Ferromust", 1, first), fact("amount", "200", 1, first), fact("preparation", "Ferromust", 2, second), fact("amount", "200", 1, second)}, "4/4", "3/4", "4/4"},
		{"no rows read", card, []core.Fact{fact("preparation", "Ferromust", 0, first), fact("amount", "200", 0, first), fact("preparation", "Ferromust", 0, second), fact("amount", "200", 0, second)}, "4/4", "0/4", "4/4"},
		{"all in one row", card, []core.Fact{fact("preparation", "Ferromust", 1, first), fact("amount", "200", 1, first), fact("preparation", "Ferromust", 1, second), fact("amount", "200", 1, second)}, "4/4", "2/4", "4/4"},
		{"a day misread", card, []core.Fact{fact("preparation", "Ferromust", 1, first), fact("amount", "200", 1, first), fact("preparation", "Ferromust", 2, "2026-01-28"), fact("amount", "200", 2, "2026-01-28")}, "4/4", "4/4", "2/4"},
		{"one not read", card, []core.Fact{fact("preparation", "Ferromust", 1, first), fact("amount", "200", 1, first), fact("preparation", "Ferromust", 2, second)}, "3/4", "3/4", "3/4"},
		{"a value without a field", []detail{{Field: "value", Value: "Ferritin 18"}}, []core.Fact{{Name: "Ferritin", Value: "18"}}, "1/1", "–", "–"},
		{"a value without a field, read into one", []detail{{Field: "value", Value: "18"}}, []core.Fact{fact("amount", "18", 0, "")}, "0/1", "–", "–"},
		{"no field of the kind", []detail{{Field: "doctor", Value: "Dr. Beispiel"}}, []core.Fact{fact("", "Dr. Beispiel", 0, "")}, "–", "–", "–"},
	} {
		r := result{kind: "infusion", entry: core.Entry{Facts: tc.facts}}
		r.countDetails(tc.details)
		if fields, rows, dated := share(r.fields, r.fieldsTotal), share(r.rows, r.rowsTotal), share(r.dated, r.datedTotal); fields != tc.fields || rows != tc.rows || dated != tc.dated {
			t.Errorf("%s: fields %s, rows %s, dates %s; want %s, %s, %s", tc.name, fields, rows, dated, tc.fields, tc.rows, tc.dated)
		}
	}
}

// bothReader reads documents and texts; now gets the day of the last text.
type bothReader struct {
	fixedReader
	now *time.Time
}

func (b bothReader) ReadText(_ context.Context, _ string, _ core.ReadRules, now time.Time) (core.Extraction, error) {
	if b.now != nil {
		*b.now = now
	}
	x := b.x
	x.Readable, x.FullText = false, "" // the text import sets both itself
	return x, nil
}

func TestCheck_Text(t *testing.T) {
	file := filepath.Join(t.TempDir(), "note.txt")
	for path, content := range map[string]string{
		file:            "Heute Infusion, 500 mg.\n",
		truthPath(file): `{"kind":"infusion","documentDate":"2026-11-05","now":"2026-11-05","details":[{"field":"amount","value":"500","unit":"mg"}]}`,
	} {
		if err := os.WriteFile(path, []byte(content), 0o644); err != nil {
			t.Fatal(err)
		}
	}
	var now time.Time
	x := readingOf(fact("Menge", "500", "mg", ""))
	r := check(t.Context(), bothReader{fixedReader{x}, &now}, "m", file)
	if r.err != nil || r.correct != 1 || r.kind != "infusion" || r.entry.FullText != "Heute Infusion, 500 mg." {
		t.Errorf("found %d, kind %q, text %q, error %v", r.correct, r.kind, r.entry.FullText, r.err)
	}
	if got := core.LocalTime(now).Format(time.DateOnly); got != "2026-11-05" {
		t.Errorf("read as entered on %s", got)
	}
	if r := check(t.Context(), fixedReader{x}, "m", file); r.err == nil {
		t.Error("a model that reads no texts must be an error")
	}
}

func TestRun_KindsReportAndReadings(t *testing.T) {
	dir := t.TempDir()
	reader := func(string) (reader, error) {
		return bothReader{fixedReader{readingOf(fact("Ferromust 12.01.2026", "200", "mg", ""))}, nil}, nil
	}
	o := options{models: "a", dir: kindsDir, out: filepath.Join(dir, "report.md"), readings: filepath.Join(dir, "readings.json")}
	if err := run(t.Context(), o, reader); err != nil {
		t.Fatal(err)
	}
	report, err := os.ReadFile(o.out)
	if err != nil {
		t.Fatal(err)
	}
	for _, want := range []string{
		"| Model | Document | Kind | read as | found | in its field | in its row | with its own date | additional | Date | Time |",
		"| a | infusion_card_2026_photo.jpg | infusion | lab_report | 2/12 | 0/12 | – | 2/12 | 0 | wrong |",
		"| a | text_other.txt | other | lab_report | 0/0 | – | – | – | 1 | wrong |",
	} {
		if !strings.Contains(string(report), want) {
			t.Errorf("report without %q:\n%s", want, report)
		}
	}
	raw, err := os.ReadFile(o.readings)
	if err != nil {
		t.Fatal(err)
	}
	var readings []struct {
		Model, File string
		Entry       core.Entry
	}
	if err := json.Unmarshal(raw, &readings); err != nil {
		t.Fatal(err)
	}
	files := kindsFiles(t)
	if len(readings) != len(files) || len(readings[0].Entry.Facts) != 1 || readings[0].Entry.Facts[0].Value != "200" {
		t.Errorf("%d readings of %d files, the first %+v", len(readings), len(files), readings[0])
	}
	o.readings = dir // a folder
	if _, _, err := o.check(); err == nil || !strings.Contains(err.Error(), "-readings") {
		t.Errorf("a file that cannot be written: error %v", err)
	}
}

// cmd/kindcheck -out makes documents for this program from the cases of the free
// exam. Every detail stands in its document, and a reader that reads everything
// gets full marks.
func TestKinds_MadeDocuments(t *testing.T) {
	cases := os.DirFS("../../testdata/kinds/cases")
	files, err := kinddoc.Files(cases)
	if err != nil {
		t.Fatal(err)
	}
	dir := t.TempDir()
	for _, f := range files {
		c, err := kinddoc.Parse(cases, f, 0, core.KindOf)
		if err != nil {
			t.Fatal(err)
		}
		for _, look := range []string{kinddoc.LookClean, kinddoc.LookNote} {
			if slices.Contains(c.Looks, look) {
				if err := c.Write(dir, look); err != nil {
					t.Fatal(err)
				}
			}
		}
	}
	made, err := documents(dir)
	if err != nil || len(made) != len(files) { // every case is a page or a note
		t.Fatalf("%d documents of %d cases, %v", len(made), len(files), err)
	}
	for _, file := range made {
		tr := readTruth(t, file)
		x := core.Extraction{Readable: true, FullText: "text", Type: tr.Kind, DocumentDate: &tr.DocumentDate}
		if !core.TypeAllowed(core.DefaultModule, x.Type) { // a kind that is still off
			x.Type = "other"
		}
		if tr.DocumentDate == "" {
			x.DocumentDate = nil
		}
		text := countedWord.ReplaceAllString(printedText(t, file), "$1 $2")
		rows := printedRows(text)
		for _, d := range tr.Details {
			d = d.printed()
			f := core.ExtractedFact{Name: strings.TrimSpace("detail " + d.Date), Value: d.Value, Unit: &d.Unit, Row: d.Row}
			if d.Field != valueWithoutField {
				f.Field = d.Field
			}
			x.Facts = append(x.Facts, f)
			// The unit of a table can stand in its heading.
			if !d.in(words(text)) || !slices.ContainsFunc(rows, func(line string) bool {
				return detail{Value: d.Value}.in(words(line)) && (d.Date == "" || hasDate(words(line), d.Date))
			}) {
				t.Errorf("%s: %q is in no row of the document", filepath.Base(file), d)
			}
		}
		if mimeOf(file) == core.MimePDF && !(detail{Value: tr.DocumentDate}.in(words(text)) && detail{Value: tr.Issuer}.in(words(text))) {
			t.Errorf("%s: the date %q or the issuer %q is not in the document", filepath.Base(file), tr.DocumentDate, tr.Issuer)
		}
		r := check(t.Context(), bothReader{fixedReader{x}, nil}, "m", file)
		if r.err != nil || r.correct != len(tr.Details) || r.fieldsTotal != len(tr.Details) || x.Type != "other" && r.fields != r.fieldsTotal || r.rows != r.rowsTotal || r.dated != r.datedTotal || r.invented != 0 || !r.dateOK {
			t.Errorf("%s: %s %v", r.file, line(r), r.examples)
		}
	}
}

// countedWord is a word with its count: "2xFerromust".
var countedWord = regexp.MustCompile(`\b(\d+x)(\pL)`)

// printedRows returns the lines of a text. One without a date also goes with the line above
// that has one: the cell of a list can go on there.
func printedRows(text string) []string {
	rows := strings.Split(text, "\n")
	dated := ""
	for _, line := range strings.Split(text, "\n") {
		if datePattern.MatchString(line) {
			dated = line
		} else if dated != "" {
			dated += " " + line
			rows = append(rows, dated)
		}
	}
	return rows
}

var datePattern = regexp.MustCompile(`\d\d?\.\d\d?\.`)

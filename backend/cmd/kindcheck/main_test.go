package main

import (
	"encoding/json"
	"fmt"
	"io"
	"os"
	"os/exec"
	"path/filepath"
	"slices"
	"strings"
	"testing"

	"lifelog/backend/internal/core"
	"lifelog/backend/internal/kinddoc"
	"lifelog/backend/internal/ocr/local"
	"lifelog/backend/internal/ocr/tesseract"
)

const (
	healthCases  = "../../testdata/kinds/cases"
	runningCases = "testdata/cases" // a module that the program does not have
)

// The kinds of the program, and one of an invented module.
func TestMain(m *testing.M) {
	raw, err := os.ReadFile("testdata/log.json")
	if err != nil {
		panic(err)
	}
	var log core.Kind
	if err := json.Unmarshal(raw, &log); err != nil {
		panic(err)
	}
	kindOf = func(module, id string) (core.Kind, bool) {
		if module == "running" && id == log.ID {
			return log, true
		}
		return core.KindOf(module, id)
	}
	os.Exit(m.Run())
}

func casesOf(t *testing.T, dir string, vary int) []document {
	t.Helper()
	documents, err := options{dir: dir, vary: vary}.documents()
	if err != nil {
		t.Fatal(err)
	}
	return documents
}

// reached is the share of the details in printed documents, in percent, that the
// check finds at least. It may only go up; the goal is 95 for every kind. A few details
// of room are left below the measured share, because other versions of Tesseract read a
// little differently. The kind of the invented module is not in the catalog, so the
// check looks there for the names of the values, which the cases do not print.
var reached = map[string]float64{
	"health/doctor_letter": 90,
	"health/doctor_visit":  90,
	"health/examination":   90,
	"health/infusion":      90,
	"health/lab_report":    84,
	"health/measurement":   83,
	"health/prescription":  90,
	"health/vaccination":   90,
	"health/wellbeing":     83,
	"running/log":          5,
}

// The exam of all kinds, as the server reads and checks. No wrong value and no right
// value with another unit may be accepted, and the date of the document as the own date of
// a detail may lose nothing.
func TestExam(t *testing.T) {
	if testing.Short() {
		t.Skip("reads about 60 pages")
	}
	p, missing := local.New(tesseract.DefaultLanguage, "")
	if missing.PDF != nil || missing.Engine != nil {
		t.Skipf("Poppler or Tesseract not installed: %v, %v", missing.PDF, missing.Engine)
	}
	oneThread()
	sums := map[string]*score{}
	examine(t.Context(), p, append(casesOf(t, healthCases, 0), casesOf(t, runningCases, 0)...), func(r result) {
		if r.err != nil {
			t.Errorf("%s %s %s: %v", r.Kind, r.Name, r.look, r.err)
			return
		}
		for _, a := range r.accepted {
			t.Errorf("%s %s %s: accepted %s", r.Kind, r.Name, r.look, a)
		}
		for _, u := range r.units {
			t.Errorf("%s %s %s: accepted %s", r.Kind, r.Name, r.look, u)
		}
		for _, u := range r.undated {
			t.Errorf("%s %s %s: not found with the date of the document: %s", r.Kind, r.Name, r.look, u)
		}
		if r.look == kinddoc.LookNote {
			if len(r.missing) > 0 {
				t.Errorf("%s %s: not found in a note: %q", r.Kind, r.Name, r.missing)
			}
			return
		}
		kind := r.Module + "/" + r.Kind
		if sums[kind] == nil {
			sums[kind] = &score{}
		}
		sums[kind].add(r.score)
	})
	for kind, s := range sums {
		least, ok := reached[kind]
		if !ok {
			t.Errorf("%s has no share in reached", kind)
		}
		t.Logf("%s: %d of %d found, %.1f %%, at least %.0f", kind, s.found, s.all, s.percent(), least)
		if s.percent() < least {
			t.Errorf("%s: %.1f %% found, it was at least %.0f", kind, s.percent(), least)
		}
	}
	if len(sums) != len(reached) {
		t.Errorf("%d kinds, but %d in reached", len(sums), len(reached))
	}
}

// Every kind has cases as different as its documents are: with fields at least two
// printed ones and all of its fields, and the ways of printing that the text
// recognition trips over as a scan and as a photo.
func TestCases_CoverEveryKind(t *testing.T) {
	names, fields, prints := map[string][]string{}, map[string][]string{}, map[string]bool{}
	for _, d := range casesOf(t, healthCases, 0) {
		if d.look != kinddoc.LookNote && !slices.Contains(names[d.Kind], d.Name) {
			names[d.Kind] = append(names[d.Kind], d.Name)
		}
		prints[d.Print+" "+d.look] = true
		for _, x := range d.Details {
			fields[d.Kind] = append(fields[d.Kind], x.Field)
		}
	}
	files, err := filepath.Glob("../../internal/core/catalog/health/*.json")
	if err != nil || len(files) == 0 {
		t.Fatal("no definitions", err)
	}
	for _, f := range files {
		id := strings.TrimSuffix(filepath.Base(f), ".json")
		k, ok := core.KindOf("health", id)
		if !ok || len(k.Fields) == 0 { // area.json; other and lab_report have no fields
			continue
		}
		if len(names[id]) < 2 {
			t.Errorf("%s has the printed cases %q, want two", id, names[id])
		}
		for _, f := range k.Fields {
			if !slices.Contains(fields[id], f.ID) {
				t.Errorf("%s: no case has the field %s", id, f.ID)
			}
		}
	}
	for _, want := range []string{"dotted scan", "dotted photo", "leaders scan", "leaders photo", "italics scan", "italics photo"} {
		if !prints[want] {
			t.Errorf("no document is %s", want)
		}
	}
}

// Every case can be made with other digits too.
func TestCases_Varied(t *testing.T) {
	for _, d := range casesOf(t, healthCases, 5) {
		if d.look == kinddoc.LookClean {
			if _, err := d.Make(d.look); err != nil {
				t.Errorf("%s %s: %v", d.Kind, d.Name, err)
			}
		}
	}
}

func TestMeasure(t *testing.T) {
	detail := func(field, value, unit string, row int) kinddoc.Detail {
		return kinddoc.Detail{Field: field, Way: kinddoc.Way{Value: value, Unit: unit}, Row: row}
	}
	d := document{Case: kinddoc.Case{Module: "health", Kind: "infusion", Details: []kinddoc.Detail{
		detail("preparation", "Ferromust", "", 1), detail("amount", "250", "mg", 1),
		detail("preparation", "Vitamin C", "", 2), detail("amount", "7,0", "g", 2),
	}}, look: kinddoc.LookClean}

	var seen []string
	accept := func(ok func(core.Fact) bool) func(core.Entry) core.Verification {
		return func(e core.Entry) (v core.Verification) {
			for _, f := range e.Facts {
				status := core.FieldUnconfirmed
				if ok(f) {
					status = core.FieldConfirmed
				}
				v.Fields = append(v.Fields, core.FieldCheck{Field: "facts." + f.ID, Status: status})
			}
			return v
		}
	}
	// A check that accepts everything finds all, and accepts every wrong value.
	r := measure(d, accept(func(f core.Fact) bool {
		if f.Name == "Menge" && f.Field == "amount" && f.Row > 0 && !slices.Contains(seen, f.Value) {
			seen = append(seen, f.Value)
		}
		return true
	}))
	if r.found != 4 || r.all != 4 || r.wrong == 0 || r.score.accepted != r.wrong || len(r.accepted) != r.wrong {
		t.Errorf("everything accepted: %+v", r.score)
	}
	// The value of the other row, the last digit lost, one digit misread; 7 is 7,0.
	for _, w := range []string{"25", "260", "258"} {
		if !slices.Contains(seen, w) {
			t.Errorf("the wrong value %q was not tried: %q", w, seen)
		}
	}
	if slices.Contains(seen, "7") || slices.Contains(seen, "7,") {
		t.Errorf("7 is no wrong value for 7,0: %q", seen)
	}
	// The amounts are asked for with every other unit, the preparations with none. Of the
	// units of the field mg and g are not among those of the module; one of them is right.
	if n := 2 * (len(core.UnitsOf("health")) + 2); r.wrongUnits != n || r.score.units != n || len(r.units) != n {
		t.Errorf("%d other units asked for, %d accepted, want %d", r.wrongUnits, r.score.units, n)
	}
	if want := `"%" as the unit of amount 250 mg (row 1)`; !slices.Contains(r.units, want) {
		t.Errorf("%q is not in %q", want, r.units)
	}
	if want := `"g" as the unit of amount 250 mg (row 1)`; !slices.Contains(r.units, want) {
		t.Errorf("%q is not in %q", want, r.units)
	}
	// A check that refuses everything finds nothing, and accepts nothing.
	r = measure(d, accept(func(core.Fact) bool { return false }))
	if r.found != 0 || len(r.missing) != 4 || r.score.accepted != 0 || r.score.units != 0 || r.missing[1] != "amount 250 mg (row 1)" {
		t.Errorf("nothing accepted: %+v %q", r.score, r.missing)
	}
}

// Of two values with one name each is asked for with the context of the other, too, and with
// the name the upload gives it then.
func TestMeasure_Contexts(t *testing.T) {
	d := document{Case: kinddoc.Case{Module: "health", Kind: "lab_report", Details: []kinddoc.Detail{
		{Name: "Leukozyten", Context: "blood", Way: kinddoc.Way{Value: "negativ"}},
		{Name: "Leukozyten", Context: "urine", Way: kinddoc.Way{Value: "positiv"}},
		{Name: "Nitrit", Context: "urine", Way: kinddoc.Way{Value: "negativ"}},
	}}, look: kinddoc.LookClean}
	asked := map[string]bool{}
	r := measure(d, func(e core.Entry) (v core.Verification) {
		for _, f := range e.Facts {
			asked[f.Name+" "+f.Value+" "+f.Context] = true
			v.Fields = append(v.Fields, core.FieldCheck{Field: "facts." + f.ID, Status: core.FieldConfirmed})
		}
		return v
	})
	for _, want := range []string{"Leukozyten negativ blood", "Leukozyten (Urin) positiv urine", "Leukozyten (Urin) negativ urine", "Leukozyten positiv blood", "Nitrit (Urin) negativ urine"} {
		if !asked[want] {
			t.Errorf("%q was not asked for: %v", want, asked)
		}
	}
	if want := `"urine" as the context of Leukozyten negativ`; asked["Nitrit negativ blood"] || !slices.Contains(r.accepted, want) {
		t.Errorf("accepted %q, want %q and no other context of Nitrit", r.accepted, want)
	}
}

// The right answers once more with the date of the document at every detail that has no own
// one: what is lost by that is listed.
func TestMeasure_DocumentDate(t *testing.T) {
	d := document{Case: kinddoc.Case{Module: "health", Kind: "infusion", Date: "2026-03-09", Details: []kinddoc.Detail{
		{Field: "preparation", Way: kinddoc.Way{Value: "Ferromust"}}, {Field: "preparation", Way: kinddoc.Way{Value: "Magnemust"}, Date: "2026-01-12"},
	}}, look: kinddoc.LookClean}
	r := measure(d, func(e core.Entry) (v core.Verification) {
		for _, f := range e.Facts {
			if f.Date == nil || *f.Date == "2026-01-12" {
				v.Fields = append(v.Fields, core.FieldCheck{Field: "facts." + f.ID, Status: core.FieldConfirmed})
			}
		}
		return v
	})
	if r.found != 2 || r.dated != 1 || !slices.Equal(r.undated, []string{"preparation Ferromust"}) {
		t.Errorf("found %d, with the date of the document %d, lost %q", r.found, r.dated, r.undated)
	}
}

func TestWrongValues(t *testing.T) {
	d := func(field, value string, row int, other ...string) kinddoc.Detail {
		x := kinddoc.Detail{Field: field, Way: kinddoc.Way{Value: value}, Row: row}
		for _, o := range other {
			x.Other = append(x.Other, kinddoc.Way{Value: o})
		}
		return x
	}
	for _, tc := range []struct {
		name    string
		details []kinddoc.Detail // the first one is asked for
		want    []string
	}{
		{"another row, a digit lost, a digit misread", []kinddoc.Detail{d("amount", "250", 1), d("amount", "40", 2), d("pack", "9", 1)}, []string{"40", "25", "260", "258", "750"}},
		{"a zero behind the comma is no digit lost", []kinddoc.Detail{d("amount", "4,0", 0)}, []string{"4,8", "9,0"}},
		{"both numbers of a pair", []kinddoc.Detail{d("pressure", "144/92", 0)}, []string{"144/9", "744/92", "144/97", "194/92"}},
		{"the same row is right", []kinddoc.Detail{d("symptoms", "Kopfweh", 1), d("symptoms", "Fieber", 1), d("symptoms", "Kopfweh", 2)}, nil},
		{"another right way", []kinddoc.Detail{d("intake", "1-0-0", 0, "7-0-0"), d("intake", "7-0-0", 2)}, []string{"1-0", "1-8-0"}},
		{"a word less is no misread number", []kinddoc.Detail{d("place", "Raum 7", 0)}, nil},
		{"the unit as a digit", []kinddoc.Detail{{Field: "amount", Way: kinddoc.Way{Value: "40", Unit: "g"}}}, []string{"4", "48", "90", "409"}},
	} {
		if got := wrongValues(tc.details, 0); !slices.Equal(got, tc.want) {
			t.Errorf("%s: %q, want %q", tc.name, got, tc.want)
		}
	}
}

// Right values at a wrong place: with another date, and in the row of another one.
func TestWrongRows(t *testing.T) {
	d := func(field, value string, row int, date string) kinddoc.Detail {
		return kinddoc.Detail{Field: field, Way: kinddoc.Way{Value: value}, Row: row, Date: date}
	}
	describe := func(details []kinddoc.Detail) []string {
		var all []string
		for _, w := range wrongRows(details) {
			s := w.what
			for _, i := range w.wrong {
				s += fmt.Sprintf(" %s=%d/%s", details[i].Value, w.places[i].row, w.places[i].date)
			}
			all = append(all, s)
		}
		return all
	}
	got := describe([]kinddoc.Detail{d("preparation", "Ferromust", 1, "2026-02-02"), d("amount", "200", 1, "2026-02-02"),
		d("preparation", "Ferromust", 2, "2026-05-05"), d("amount", "500", 2, "2026-05-05"), d("place", "Raum 3", 0, "")})
	for _, want := range []string{
		"2026-05-05 as the date of 200=1/2026-05-05",                  // the date of the other row
		"2026-07-02 as the date of Ferromust=1/2026-07-02",            // a digit misread
		"2026-02-02 as the date of the whole row of 500=2/2026-02-02", // Ferromust was given on this day too
		"2026-06-05 as the date of the whole row of Ferromust=2/2026-06-05 500=2/2026-06-05",
		"rows 1 and 2 exchanged: 200=2/2026-05-05 500=1/2026-02-02",
		"moved into the row below: 200=2/2026-05-05", // but not Ferromust, which stands there too
	} {
		if !slices.Contains(got, want) {
			t.Errorf("%q is not in %q", want, got)
		}
	}
	// On one day it is wrong only if the row above keeps something.
	got = describe([]kinddoc.Detail{d("preparation", "Ferromust", 1, "2026-02-02"), d("preparation", "Magnemust", 2, "2026-02-02"), d("amount", "500", 2, "2026-02-02"),
		d("preparation", "Zinkomust", 3, "2026-02-02")})
	if slices.Contains(got, "moved into the row below: Ferromust=2/2026-02-02") || !slices.Contains(got, "moved into the row below: Magnemust=3/2026-02-02") {
		t.Errorf("moved on one day: %q", got)
	}
	// Without dates the number of a row means nothing, and a date alone has no other one.
	if got := describe([]kinddoc.Detail{d("medicine", "Musterol", 1, ""), d("medicine", "Beispielan", 2, "")}); len(got) > 0 {
		t.Errorf("rows without dates: %q", got)
	}
}

// Another spelling of the unit is none, nor what the document gives as well.
func TestWrongUnits(t *testing.T) {
	known := [][]string{{"km/h", "kmh"}, {"m/s"}, {"km"}, {"min"}}
	d := func(field, value, unit string, row int, other ...string) kinddoc.Detail {
		x := kinddoc.Detail{Field: field, Way: kinddoc.Way{Value: value, Unit: unit}, Row: row}
		for _, o := range other {
			x.Other = append(x.Other, kinddoc.Way{Value: value, Unit: o})
		}
		return x
	}
	for _, tc := range []struct {
		name    string
		details []kinddoc.Detail // the first one is asked for
		want    []string
	}{
		{"every other unit", []kinddoc.Detail{d("speed", "12", "kmh", 1), d("speed", "9", "m/s", 2)}, []string{"m/s", "km", "min"}},
		{"a unit nobody knows", []kinddoc.Detail{d("steps", "900", "Schritte", 0)}, []string{"km/h", "m/s", "km", "min"}},
		{"another right way", []kinddoc.Detail{d("speed", "12", "km/h", 0, "km")}, []string{"m/s", "min"}},
		{"the same number in another row", []kinddoc.Detail{d("way", "12", "km", 1), d("way", "12", "min", 2)}, []string{"km/h", "m/s"}},
		{"no unit", []kinddoc.Detail{d("speed", "12", "", 0)}, nil},
	} {
		if got := wrongUnits(known, tc.details, 0); !slices.Equal(got, tc.want) {
			t.Errorf("%s: %q, want %q", tc.name, got, tc.want)
		}
	}
}

func TestDocuments_Options(t *testing.T) {
	documents, err := options{dir: healthCases, kind: "infusion", look: kinddoc.LookScan, vary: 2}.documents()
	if err != nil || len(documents) != 12 { // card, list, record, trap
		t.Errorf("%d documents, %v", len(documents), err)
	}
	broken := t.TempDir()
	path := filepath.Join(broken, "health", "infusion")
	if err := os.MkdirAll(path, 0o755); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(path, "card.txt"), []byte("looks: clean\n---\n[amuont:200 mg]\n"), 0o644); err != nil {
		t.Fatal(err)
	}
	for _, tc := range []struct {
		o    options
		want string
	}{
		{options{dir: healthCases, look: "fax"}, `-look "fax", want one of clean, scan, photo, note`},
		{options{dir: healthCases, kind: "infusoin"}, "no case fits -kind and -look"},
		{options{dir: healthCases, vary: -1}, "-vary cannot be negative"},
		{options{dir: broken}, `/health/infusion/card.txt, line 3: "amuont" is no field of infusion`},
	} {
		if err := run(t.Context(), io.Discard, tc.o); err == nil || !strings.HasSuffix(err.Error(), tc.want) {
			t.Errorf("%+v: error %v, want %q", tc.o, err, tc.want)
		}
	}
}

// The documents and their fonts are for the exam: no other program has them.
func TestOnlyForTheExam(t *testing.T) {
	out, err := exec.CommandContext(t.Context(), "go", "list", "-f", "{{.ImportPath}}: {{.Deps}}", "../...").Output()
	if err != nil {
		t.Fatal(err)
	}
	users := 0
	for _, line := range strings.Split(strings.TrimSpace(string(out)), "\n") {
		program, deps, _ := strings.Cut(line, ": ")
		if !strings.Contains(deps, "lifelog/backend/internal/kinddoc") {
			continue
		}
		users++
		if program != "lifelog/backend/cmd/kindcheck" {
			t.Errorf("%s uses kinddoc", program)
		}
	}
	if users == 0 {
		t.Error("kindcheck does not use kinddoc: is this list right?")
	}
}

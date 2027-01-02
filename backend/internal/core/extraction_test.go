package core

import (
	"errors"
	"slices"
	"strings"
	"testing"
)

func ptr(s string) *string { return &s }

// valid is a synthetic extraction as Gemini could return it.
func valid() Extraction {
	return Extraction{
		Readable:     true,
		DocumentDate: ptr("2026-10-14"),
		Issuer:       ptr("Labor Muster GmbH, Salzburg"),
		Type:         "lab_report",
		FullText:     labReport,
		Facts: []ExtractedFact{
			{Name: "Hämoglobin", Value: "14,2", Unit: ptr("g/dl")},
			{Name: "CRP", Value: "<0,5", Unit: ptr("mg/dl")},
			{Name: "Befundart", Value: "Blutbild klein"},
		},
	}
}

func TestCheckExtraction_Valid(t *testing.T) {
	e, dropped, err := CheckExtraction(valid(), "health")
	if err != nil {
		t.Fatalf("unexpected error: %v", err)
	}
	if dropped == nil || len(dropped) != 0 {
		t.Errorf("dropped = %#v, want empty list", dropped)
	}
	if e.Module != "health" || e.Type != "lab_report" {
		t.Errorf("module/type = %q/%q", e.Module, e.Type)
	}
	if *e.DocumentDate != "2026-10-14" || *e.Issuer != "Labor Muster GmbH, Salzburg" {
		t.Errorf("date/issuer = %v/%v", *e.DocumentDate, *e.Issuer)
	}
	if e.FullText != labReport {
		t.Error("full text was changed")
	}
	if e.Corrections == nil || len(e.Corrections) != 0 {
		t.Errorf("corrections = %#v, want empty list", e.Corrections)
	}

	if len(e.Facts) != 3 {
		t.Fatalf("facts = %d", len(e.Facts))
	}
	for i, id := range []string{"f1", "f2", "f3"} {
		if e.Facts[i].ID != id {
			t.Errorf("Facts[%d].ID = %q, want %q", i, e.Facts[i].ID, id)
		}
	}
	if e.Facts[1].Value != "<0,5" {
		t.Errorf("value changed: %q", e.Facts[1].Value)
	}
	if e.Facts[2].Unit != nil {
		t.Error("fact without unit must have nil")
	}
}

func TestCheckExtraction_EmptyValuesBecomeNil(t *testing.T) {
	x := valid()
	x.DocumentDate = ptr("  ")
	x.Issuer = ptr("")
	x.Facts = []ExtractedFact{{Name: " Hämoglobin ", Value: " 14,2 ", Unit: ptr(" ")}}

	e, _, err := CheckExtraction(x, "health")
	if err != nil {
		t.Fatal(err)
	}
	if e.DocumentDate != nil || e.Issuer != nil {
		t.Errorf("empty date/issuer must be nil: %v %v", e.DocumentDate, e.Issuer)
	}
	f := e.Facts[0]
	if f.Name != "Hämoglobin" || f.Value != "14,2" || f.Unit != nil {
		t.Errorf("fact = %+v", f)
	}
}

func TestCheckExtraction_NoFactsGivesEmptyList(t *testing.T) {
	x := valid()
	x.Facts = nil
	e, _, err := CheckExtraction(x, "health")
	if err != nil {
		t.Fatal(err)
	}
	if e.Facts == nil {
		t.Error("facts must be an empty list, not nil")
	}
}

func TestCheckExtraction_Unreadable(t *testing.T) {
	x := valid()
	x.Readable = false
	if _, _, err := CheckExtraction(x, "health"); !errors.Is(err, ErrUnreadable) {
		t.Errorf("want ErrUnreadable, got %v", err)
	}
}

func TestCheckExtraction_Errors(t *testing.T) {
	cases := []struct {
		name   string
		change func(*Extraction)
		module string
		field  string
	}{
		{"unknown type", func(x *Extraction) { x.Type = "kochrezept" }, "health", "type"},
		{"empty type", func(x *Extraction) { x.Type = "" }, "health", "type"},
		{"type in another module", func(x *Extraction) {}, "sport", "type"},
		{"empty full text", func(x *Extraction) { x.FullText = " \n " }, "health", "fullText"},
	}
	for _, c := range cases {
		t.Run(c.name, func(t *testing.T) {
			x := valid()
			c.change(&x)
			_, _, err := CheckExtraction(x, c.module)

			if !errors.Is(err, ErrInvalidExtraction) {
				t.Fatalf("want ErrInvalidExtraction, got %v", err)
			}
			var xe *ExtractionError
			if !errors.As(err, &xe) || xe.Field != c.field {
				t.Errorf("field = %v, want %q", err, c.field)
			}
		})
	}
}

// A date that is no valid day never costs the document: it is left out. A date
// in another form is not read either.
func TestCheckExtraction_UnusableDate(t *testing.T) {
	for _, date := range []string{"2026-12", "2026-02-31", "14.10.2026", "2026-10-14T08:15:00Z"} {
		x := valid()
		x.DocumentDate = ptr(date)
		e, missing, err := CheckExtraction(x, "health")
		if err != nil {
			t.Errorf("%s: the document is lost: %v", date, err)
			continue
		}
		if e.DocumentDate != nil || !slices.Equal(missing, []string{"documentDate"}) {
			t.Errorf("%s: date %v, missing %q; want no date and documentDate", date, e.DocumentDate, missing)
		}
	}
}

func TestCheckExtraction_ErrorContainsNoValues(t *testing.T) {
	x := valid()
	x.Type = "Hämoglobin 14,2 geheim"
	_, _, err := CheckExtraction(x, "health")
	if err == nil || strings.Contains(err.Error(), "geheim") {
		t.Errorf("error message must not contain the value: %v", err)
	}
}

func TestCheckExtraction_IncompleteFacts(t *testing.T) {
	x := valid()
	x.Facts = []ExtractedFact{
		{Name: "Hämoglobin", Value: "14,2", Unit: ptr("g/dl")}, // 0: kept → f1
		{Name: " ", Value: "geheim-ohne-name"},                 // 1: without name, dropped
		{Name: "Leukozyten", Value: " ", Unit: ptr("G/l")},     // 2: without value, kept → f2
		{Name: "", Value: "  "},                                // 3: without both, dropped
		{Name: "CRP", Value: "<0,5", Unit: ptr("mg/dl")},       // 4: kept → f3
	}

	e, dropped, err := CheckExtraction(x, "health")
	if err != nil {
		t.Fatalf("an incomplete fact must not reject the upload: %v", err)
	}

	// Every fact with a name remains, numbered without gaps.
	if len(e.Facts) != 3 {
		t.Fatalf("facts = %+v, want 3", e.Facts)
	}
	if e.Facts[0].ID != "f1" || e.Facts[0].Name != "Hämoglobin" ||
		e.Facts[1].ID != "f2" || e.Facts[1].Name != "Leukozyten" || e.Facts[1].Value != "" ||
		e.Facts[2].ID != "f3" || e.Facts[2].Name != "CRP" {
		t.Errorf("facts = %+v", e.Facts)
	}

	// Only field paths with the index from the model's list are reported.
	want := []string{"facts[1].name", "facts[2].value", "facts[3].name", "facts[3].value"}
	if !slices.Equal(dropped, want) {
		t.Errorf("dropped = %q, want %q", dropped, want)
	}
	for _, d := range dropped {
		if strings.Contains(d, "geheim") || strings.Contains(d, "Leukozyten") {
			t.Errorf("dropped contains a value or name: %q", d)
		}
	}
}

func TestCheckExtraction_AllFactsIncomplete(t *testing.T) {
	x := valid()
	x.Facts = []ExtractedFact{{Name: "", Value: "x"}}

	e, dropped, err := CheckExtraction(x, "health")
	if err != nil {
		t.Fatal(err)
	}
	if e.Facts == nil || len(e.Facts) != 0 {
		t.Errorf("facts = %#v, want empty list", e.Facts)
	}
	if !slices.Equal(dropped, []string{"facts[0].name"}) {
		t.Errorf("dropped = %q", dropped)
	}
}

func TestCheckExtraction_DroppedNeverNilEvenOnError(t *testing.T) {
	x := valid()
	x.Readable = false
	if _, dropped, _ := CheckExtraction(x, "health"); dropped == nil {
		t.Error("dropped must not be nil, even on errors")
	}
}

func TestCheckDate(t *testing.T) {
	for _, ok := range []string{"2026-10-14", "2024-02-29", "1999-12-31", "2026-01-01"} {
		if err := CheckDate(ok); err != nil {
			t.Errorf("CheckDate(%q) = %v", ok, err)
		}
	}
	for _, invalid := range []string{
		"", "2026-1-5", "2026-01-5", "14.10.2026", "2026/10/14",
		"2025-02-29", // not a leap year
		"2026-02-30", "2026-04-31", "2026-13-01", "2026-00-10", "2026-10-00",
		"2026-10-14 ", " 2026-10-14", "2026-10-14T10:00:00Z", "２０２６-10-14",
	} {
		if err := CheckDate(invalid); !errors.Is(err, ErrInvalidDate) {
			t.Errorf("CheckDate(%q) = %v, want ErrInvalidDate", invalid, err)
		}
	}

	// Wrong format and impossible day can be told apart (API.md 3.5).
	for _, format := range []string{"", "14.10.2026", "2026-1-05", "2026/10/14", "2026-10-1a", " 2026-10-14", "２０２６-10-14"} {
		if err := CheckDate(format); errors.Is(err, ErrNoSuchDay) {
			t.Errorf("CheckDate(%q): format error reported as ErrNoSuchDay", format)
		}
	}
	for _, day := range []string{"2025-02-29", "2026-02-30", "2026-04-31", "2026-13-01", "2026-00-10", "2026-10-00"} {
		if err := CheckDate(day); !errors.Is(err, ErrNoSuchDay) {
			t.Errorf("CheckDate(%q) = %v, want ErrNoSuchDay", day, err)
		}
	}
}

// Flag and reference as the lab printed them (plan of 30.11., point H).
// Whitespace is trimmed, empty becomes nil, and a "flag" longer than a
// mark is no flag.
func TestCheckExtraction_FlagAndReference(t *testing.T) {
	x := valid()
	x.Facts = []ExtractedFact{
		{Name: "Hämoglobin", Value: "17,2", Unit: ptr("g/dl"), Flag: ptr(" H "), Reference: ptr(" 12,0 - 16,0 ")},
		{Name: "Leukozyten", Value: "6,8", Unit: ptr("G/l"), Flag: ptr(""), Reference: ptr("")},
		{Name: "Zink", Value: "62", Unit: ptr("µg/dl"), Flag: ptr("zu niedrig"), Reference: ptr("70 - 120")},
	}
	e, _, err := CheckExtraction(x, "health")
	if err != nil {
		t.Fatal(err)
	}
	want := []struct{ flag, reference *string }{
		{ptr("H"), ptr("12,0 - 16,0")},
		{nil, nil},
		{nil, ptr("70 - 120")},
	}
	for i, w := range want {
		f := e.Facts[i]
		if !equalPtr(f.Flag, w.flag) || !equalPtr(f.Reference, w.reference) {
			t.Errorf("%s: flag %v reference %v, want %v %v", f.Name, showPtr(f.Flag), showPtr(f.Reference), showPtr(w.flag), showPtr(w.reference))
		}
	}
}

func showPtr(s *string) string {
	if s == nil {
		return "<nil>"
	}
	return *s
}

// Field, row and own date: what does not fit is left out, and the value always
// stays. The letter has the fields reason, result, treatment and next.
func TestCheckExtraction_FieldRowDate(t *testing.T) {
	type got struct {
		name, field string
		row         int
		date        string // "" for none
	}
	for _, c := range []struct {
		name    string
		fact    ExtractedFact
		want    got
		missing []string
	}{
		{"everything given", ExtractedFact{Name: "Kontrolle", Value: "in 3 Monaten", Field: "next", Row: 2, Date: ptr("2026-03-09")},
			got{"Kontrolle", "next", 2, "2026-03-09"}, nil},
		{"nothing given", ExtractedFact{Name: "Puls", Value: "68"}, got{"Puls", "", 0, ""}, nil},
		{"spaces at the edges", ExtractedFact{Name: "Kontrolle", Value: "x", Field: " next ", Date: ptr(" 2026-03-09 ")},
			got{"Kontrolle", "next", 0, "2026-03-09"}, nil},

		{"field of another kind", ExtractedFact{Name: "Menge", Value: "500", Field: "amount"}, got{"Menge", "", 0, ""}, nil},
		{"field in another case", ExtractedFact{Name: "Kontrolle", Value: "x", Field: "Next"}, got{"Kontrolle", "", 0, ""}, nil},
		{"field that is the name", ExtractedFact{Name: "Kontrolle", Value: "x", Field: "Nächster Termin"}, got{"Kontrolle", "", 0, ""}, nil},

		{"no name, known field", ExtractedFact{Name: " ", Value: "in 3 Monaten", Field: "next"}, got{"Nächster Termin", "next", 0, ""}, nil},
		{"no name and no value, known field", ExtractedFact{Field: "next"}, got{"Nächster Termin", "next", 0, ""}, []string{"facts[0].value"}},

		{"row 0", ExtractedFact{Name: "Puls", Value: "68", Row: 0}, got{"Puls", "", 0, ""}, nil},
		{"row below 0", ExtractedFact{Name: "Puls", Value: "68", Row: -1}, got{"Puls", "", 0, ""}, nil},
		{"first row", ExtractedFact{Name: "Kontrolle", Value: "Mai", Field: "next", Row: 1}, got{"Kontrolle", "next", 1, ""}, nil},
		{"row without a field", ExtractedFact{Name: "Puls", Value: "68", Row: 3, Date: ptr("2026-03-09")}, got{"Puls", "", 0, "2026-03-09"}, nil},

		{"empty date", ExtractedFact{Name: "Puls", Value: "68", Date: ptr(" ")}, got{"Puls", "", 0, ""}, nil},
		{"no such day", ExtractedFact{Name: "Puls", Value: "68", Date: ptr("2026-02-30")}, got{"Puls", "", 0, ""}, []string{"facts[0].date"}},
		{"date as printed", ExtractedFact{Name: "Puls", Value: "68", Date: ptr("09.03.2026")}, got{"Puls", "", 0, ""}, []string{"facts[0].date"}},
		{"only a month", ExtractedFact{Name: "Puls", Value: "68", Date: ptr("2026-03")}, got{"Puls", "", 0, ""}, []string{"facts[0].date"}},
	} {
		t.Run(c.name, func(t *testing.T) {
			x := valid()
			x.Type, x.Facts = "doctor_letter", []ExtractedFact{c.fact}
			e, missing, err := CheckExtraction(x, "health")
			if err != nil {
				t.Fatal(err)
			}
			if !slices.Equal(missing, c.missing) {
				t.Errorf("missing %q, want %q", missing, c.missing)
			}
			if len(e.Facts) != 1 {
				t.Fatalf("facts %+v, want the value kept", e.Facts)
			}
			f := e.Facts[0]
			date := ""
			if f.Date != nil {
				date = *f.Date
			}
			if g := (got{f.Name, f.Field, f.Row, date}); g != c.want || f.Value != strings.TrimSpace(c.fact.Value) {
				t.Errorf("got %+v with value %q, want %+v", g, f.Value, c.want)
			}
		})
	}
}

// Without a name a field that the kind does not have helps nobody: the value is
// dropped as before, and its date is not reported on top.
func TestCheckExtraction_NoNameAndNoField(t *testing.T) {
	x := valid()
	x.Facts = []ExtractedFact{
		{Value: "500", Field: "amount", Date: ptr("gestern")}, // a lab report has no fields
		{Name: "CRP", Value: "<0,5"},
	}
	e, missing, err := CheckExtraction(x, "health")
	if err != nil {
		t.Fatal(err)
	}
	if len(e.Facts) != 1 || e.Facts[0].ID != "f1" || e.Facts[0].Name != "CRP" {
		t.Errorf("facts %+v, want only CRP as f1", e.Facts)
	}
	if want := []string{"facts[0].name"}; !slices.Equal(missing, want) {
		t.Errorf("missing %q, want %q", missing, want)
	}
}

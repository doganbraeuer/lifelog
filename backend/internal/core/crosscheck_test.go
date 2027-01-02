package core

import (
	"fmt"
	"slices"
	"strings"
	"testing"
	"time"
)

func crossFact(id, name, value, unit, flag string) Fact {
	f := Fact{ID: id, Name: name, Value: value}
	if unit != "" {
		f.Unit = ptr(unit)
	}
	if flag != "" {
		f.Flag = ptr(flag)
	}
	return f
}

func TestCompareReadings(t *testing.T) {
	first := Entry{
		DocumentDate: ptr("2026-10-14"),
		Issuer:       ptr("Labor Muster GmbH"),
		Facts: []Fact{
			crossFact("f1", "Hämoglobin", "17,2", "g/dl", "H"),
			crossFact("f2", "Cystatin C", "0,84", "mg/dl", ""), // wrong unit
			crossFact("f3", "Leukozyten", "11,2", "G/l", ""),   // flag missing
			crossFact("f4", "Bilirubin (gesamt)", "0,8", "mg/dl", ""),
			crossFact("f5", "Glukose", "98", "mg/dl", ""),
			crossFact("f6", "Glukose", "105", "mg/dl", ""), // same name twice
		},
	}
	second := Entry{
		DocumentDate: ptr("2026-10-14"),
		Issuer:       ptr("labor muster gmbh"),
		Facts: []Fact{
			crossFact("f1", "Hämoglobin (Hb)", "17.2", "g/dL", "H"), // bracket, point, case
			crossFact("f2", "Cystatin C", "0,84", "mg/l", ""),
			crossFact("f3", "Leukozyten", "11,2", "G/l", "H"),
			crossFact("f4", "Bilirubin (direkt)", "0,2", "mg/dl", ""),
			crossFact("f5", "Bilirubin (gesamt)", "0,8", "mg/dl", ""),
			crossFact("f6", "Glukose", "98", "mg/dl", ""),
			crossFact("f7", "Glukose", "105", "mg/dl", ""),
		},
	}
	c := CompareReadings(first, second, "claude-test")
	want := []string{"documentDate", "issuer", "facts.f1", "facts.f4", "facts.f5", "facts.f6"}
	if !slices.Equal(c.Agreed, want) {
		t.Errorf("agreed = %v, want %v", c.Agreed, want)
	}
	if c.Extra != 1 { // Bilirubin (direkt)
		t.Errorf("extra = %d, want 1", c.Extra)
	}
	if c.Model != "claude-test" {
		t.Errorf("model = %q", c.Model)
	}
}

// Value, unit and lab mark are compared strictly: only edge whitespace,
// runs of inner whitespace, NFKC and a decimal comma are evened out, and
// the case of a unit's volume and of a value without digits, and in a value
// a space after a comparison sign. A point, a sign, a comparison sign, a
// space between digits or a mark more or less is a different reading, so
// the value needs a review.
func TestCompareReadings_Strict(t *testing.T) {
	type reading struct{ value, unit, flag string }
	tests := []struct {
		name          string
		first, second reading
		same          bool
	}{
		{"decimal comma", reading{"14,2", "g/dl", ""}, reading{"14.2", "g/dl", ""}, true},
		{"volume case", reading{"5", "mg/dL", ""}, reading{"5", "mg/dl", ""}, true},
		{"qualitative case", reading{"negativ", "", ""}, reading{"Negativ", "", ""}, true},
		{"whitespace", reading{" 14,2 ", "g/dl ", "H"}, reading{"14.2", " g/dl", " H "}, true},
		{"inner whitespace", reading{"1  +", "", ""}, reading{"1 +", "", ""}, true},
		{"NFKC", reading{"5", "µg/l", ""}, reading{"5", "μg/l", ""}, true},
		{"leading point", reading{".5", "mg/l", ""}, reading{"5", "mg/l", ""}, false},
		{"space between digits", reading{"1 2", "", ""}, reading{"12", "", ""}, false},
		{"numerator case", reading{"6,3", "G/l", ""}, reading{"6,3", "g/l", ""}, false},
		{"mark missing", reading{"9,1", "mmol/l", "!"}, reading{"9,1", "mmol/l", ""}, false},
		{"comparison sign", reading{"<0,5", "mg/l", ""}, reading{"0,5", "mg/l", ""}, false},
		{"sign", reading{"-1", "", ""}, reading{"1", "", ""}, false},
		{"decimal places", reading{"5,0", "", ""}, reading{"5", "", ""}, false},
		{"mark case", reading{"6,3", "", "H"}, reading{"6,3", "", "h"}, false},
		{"number case is not qualitative", reading{"1E3", "", ""}, reading{"1e3", "", ""}, false},
		{"space after <", reading{"< 0,5", "mg/l", ""}, reading{"<0.5", "mg/l", ""}, true},
		{"space after >", reading{">90", "", ""}, reading{">  90", "", ""}, true},
		{"space after ≤", reading{"≤ 5", "", ""}, reading{"≤5", "", ""}, true},
		{"space after ≥", reading{"≥5", "", ""}, reading{"≥\u00a05", "", ""}, true},
		{"space, no comparison sign", reading{"< 0,5", "mg/l", ""}, reading{"0,5", "mg/l", ""}, false},
		{"space, other comparison sign", reading{"< 0,5", "mg/l", ""}, reading{"> 0,5", "mg/l", ""}, false},
		{"space, other number", reading{"< 0,5", "mg/l", ""}, reading{"<0,6", "mg/l", ""}, false},
		{"space after < and between digits", reading{"< 1 2", "", ""}, reading{"<12", "", ""}, false},
		{"space before <", reading{"5 <10", "", ""}, reading{"5<10", "", ""}, false},
		{"space in a ratio", reading{"1 : 160", "", ""}, reading{"1:160", "", ""}, false},
		{"space after < in a mark", reading{"5", "", "< H"}, reading{"5", "", "<H"}, false},
		{"space after <, other unit", reading{"< 0,5", "mg/l", ""}, reading{"<0,5", "mg/dl", ""}, false},
	}
	for _, tt := range tests {
		first := Entry{Facts: []Fact{crossFact("f1", "Wert", tt.first.value, tt.first.unit, tt.first.flag)}}
		second := Entry{Facts: []Fact{crossFact("f1", "Wert", tt.second.value, tt.second.unit, tt.second.flag)}}
		// crossFact leaves out an empty unit or mark; " g/dl" stays.
		c := CompareReadings(first, second, "m")
		if got := slices.Contains(c.Agreed, "facts.f1"); got != tt.same {
			t.Errorf("%s: %+v vs %+v: agreed %v, want %v", tt.name, tt.first, tt.second, got, tt.same)
		}
	}
}

func TestCompareReadings_NullsDoNotAgree(t *testing.T) {
	c := CompareReadings(Entry{}, Entry{}, "m")
	if len(c.Agreed) != 0 || c.Agreed == nil || c.Extra != 0 {
		t.Errorf("%+v", c)
	}
}

// A fact read without a value asks for a review, also if both models read none;
// the user can enter the value then.
func TestFactWithoutValue_AsksForAReview(t *testing.T) {
	first := Entry{Status: EntryReady, Facts: []Fact{crossFact("f1", "Kalium", "4,1", "mmol/l", ""), crossFact("f2", "Natrium", "", "mmol/l", "")}}
	second := Entry{Facts: append(slices.Clone(first.Facts), crossFact("f3", "Chlorid", "", "mmol/l", ""))}
	c := CompareReadings(first, second, "m")
	if c.Extra != 0 {
		t.Errorf("extra %d, want 0: the second model read no value for Chlorid", c.Extra)
	}

	page := ocrPage("Kalium 4,1 mmol/l", "Natrium 139 mmol/l")
	first.Verification.CrossCheck = &c
	first.Verification = Verify(first, page, checkTime)
	want := []ReviewReason{{Reason: ReviewNotFound, Field: "facts.f2"}}
	if got := ReviewReasons(first); !slices.Equal(got, want) {
		t.Errorf("reasons %+v, want %+v", got, want)
	}

	corrected, _, err := Correct(first, Change{Facts: []FactChange{{ID: "f2", Value: ptr("139")}}}, checkTime)
	if err != nil {
		t.Fatal(err)
	}
	if got := field(t, Verify(corrected, page, checkTime), "facts.f2").Status; got != FieldCorrectedConfirmed {
		t.Errorf("after the correction: %s, want %s", got, FieldCorrectedConfirmed)
	}
}

// photoEntry: a ready photo, checked by OCR, with the given field
// statuses.
func photoEntry(c *CrossCheck, fields ...FieldCheck) Entry {
	return Entry{
		Status: EntryReady,
		File:   File{MimeType: MimeJPEG},
		Verification: Verification{
			Status: VerificationChecked, Source: SourceOCR, Total: len(fields),
			Fields: fields, CrossCheck: c,
		},
	}
}

func TestNeedsReview_CrossCheck(t *testing.T) {
	agreedBoth := &CrossCheck{Model: "m", Agreed: []string{"documentDate", "facts.f1"}}
	tests := []struct {
		name string
		e    Entry
		want bool
	}{
		{"photo without cross-check", photoEntry(nil,
			FieldCheck{Field: "documentDate", Status: FieldConfirmed}), true},
		{"every field agreed", photoEntry(agreedBoth,
			FieldCheck{Field: "documentDate", Status: FieldConfirmed},
			FieldCheck{Field: "facts.f1", Status: FieldConfirmed, Source: SourceModel}), false},
		{"one field found by OCR but not agreed", photoEntry(&CrossCheck{Agreed: []string{"documentDate"}},
			FieldCheck{Field: "documentDate", Status: FieldConfirmed},
			FieldCheck{Field: "facts.f1", Status: FieldConfirmed}), true},
		{"second model read more", photoEntry(&CrossCheck{Agreed: []string{"documentDate", "facts.f1"}, Extra: 1},
			FieldCheck{Field: "documentDate", Status: FieldConfirmed},
			FieldCheck{Field: "facts.f1", Status: FieldConfirmed}), true},
		{"corrected and found", photoEntry(&CrossCheck{Agreed: []string{"documentDate"}},
			FieldCheck{Field: "documentDate", Status: FieldConfirmed},
			FieldCheck{Field: "facts.f1", Status: FieldCorrectedConfirmed}), false},
		{"corrected and not found", photoEntry(agreedBoth,
			FieldCheck{Field: "documentDate", Status: FieldConfirmed},
			FieldCheck{Field: "facts.f1", Status: FieldCorrectedUnconfirmed}), true},
		{"unconfirmed", photoEntry(agreedBoth,
			FieldCheck{Field: "documentDate", Status: FieldConfirmed},
			FieldCheck{Field: "facts.f1", Status: FieldUnconfirmed}), true},
		{"nothing recognized", photoEntry(&CrossCheck{Agreed: []string{}}), true},
	}
	for _, tt := range tests {
		if got := NeedsReview(tt.e); got != tt.want {
			t.Errorf("%s: NeedsReview = %v, want %v", tt.name, got, tt.want)
		}
	}
}

// Verify: a value OCR does not find but both models read is confirmed by
// the model; after a correction it is not; the cross-check stays in the
// verification.
func TestVerify_CrossCheck(t *testing.T) {
	words := OCRResult{Engine: "tesseract", Words: []OCRWord{
		{Text: "Hämoglobin", Source: SourceOCR, Confidence: 90, Page: 1, Line: 1},
		{Text: "17,2", Source: SourceOCR, Confidence: 90, Page: 1, Line: 1},
		{Text: "g/dl", Source: SourceOCR, Confidence: 90, Page: 1, Line: 1},
	}}
	e := Entry{
		File:  File{MimeType: MimeJPEG},
		Facts: []Fact{crossFact("f1", "Hämoglobin", "17,2", "g/dl", ""), crossFact("f2", "Kalium", "5,4", "mmol/l", "")},
	}
	e.Verification.CrossCheck = &CrossCheck{Model: "m", Agreed: []string{"facts.f1", "facts.f2"}}
	now := time.Date(2026, 12, 12, 20, 0, 0, 0, time.UTC)

	v := Verify(e, words, now)
	if v.CrossCheck == nil {
		t.Fatal("cross-check lost")
	}
	if v.Fields[0].Source != SourceOCR || v.Fields[1].Status != FieldConfirmed || v.Fields[1].Source != SourceModel {
		t.Errorf("fields = %+v", v.Fields)
	}
	if v.Confirmed != 2 {
		t.Errorf("confirmed = %d, want 2", v.Confirmed)
	}

	// The user corrects Kalium: the models agreed on the old value.
	e.Facts[1].Value = "5,1"
	e.Corrections = []Correction{{Field: "facts.f2.value"}}
	v = Verify(e, words, now)
	if v.Fields[1].Status != FieldCorrectedUnconfirmed {
		t.Errorf("corrected field = %s, want corrected_unconfirmed", v.Fields[1].Status)
	}
}

// A check that finds no text leaves the entry unchecked, but keeps the
// cross-check: it was made once at upload, and a later check that finds
// text needs it again.
func TestVerify_NoTextKeepsCrossCheck(t *testing.T) {
	cross := &CrossCheck{Model: "m", Agreed: []string{"facts.f1"}}
	e := Entry{File: File{MimeType: MimeJPEG}, Facts: []Fact{crossFact("f1", "Hämoglobin", "17,2", "g/dl", "")}}
	e.Verification = Verification{Status: VerificationChecked, Source: SourceOCR, Fields: []FieldCheck{}, CrossCheck: cross}

	v := Verify(e, OCRResult{Engine: "tesseract"}, time.Now())
	if v.Status != VerificationUnchecked || v.Reason != ReasonNoText {
		t.Fatalf("verification %s/%s, want unchecked/no_text", v.Status, v.Reason)
	}
	if v.CrossCheck != cross {
		t.Errorf("crossCheck %+v, want the one from before", v.CrossCheck)
	}

	u := UncheckedAfter(e.Verification, ReasonOCRFailed)
	if u.Status != VerificationUnchecked || u.Reason != ReasonOCRFailed || u.CrossCheck != cross || u.Fields == nil {
		t.Errorf("UncheckedAfter = %+v", u)
	}
}

// One model writes the date of the document to every value, the other one only to
// the document. Both say the same: a value without a date of its own is from the
// day of its document.
func TestCompareReadings_DateOfTheDocument(t *testing.T) {
	const day, other = "2026-03-09", "2026-01-12"
	// lab is a lab report with four values; own: the own date of each, "" for none.
	lab := func(document string, own ...string) Entry {
		e := Entry{}
		if document != "" {
			e.DocumentDate = &document
		}
		for i, v := range []string{"Hämoglobin 14,2 g/dl", "Kalium 4,1 mmol/l", "Natrium 139 mmol/l", "Kreatinin 0,9 mg/dl"} {
			p := strings.Fields(v)
			e.Facts = append(e.Facts, placed(fmt.Sprintf("f%d", i+1), p[0], p[1], p[2], "", 0, own[i%len(own)]))
		}
		return e
	}
	// card has two rows of its own days; the second one is the day of the document.
	card := func(document, second string) Entry {
		e := Entry{DocumentDate: &document}
		e.Facts = []Fact{placed("f1", "Menge", "200", "mg", "amount", 1, other), placed("f2", "Menge", "500", "mg", "amount", 2, second)}
		return e
	}
	// history is the same value on two days, newest first.
	history := func(newest string) Entry {
		e := Entry{DocumentDate: ptr(day)}
		e.Facts = []Fact{placed("f1", "Kreatinin", "1,3", "mg/dl", "", 0, newest), placed("f2", "Kreatinin", "1,1", "mg/dl", "", 0, other)}
		return e
	}
	// visit is a field, printed under a name of its own.
	visit := func(name, own string) Entry {
		return Entry{DocumentDate: ptr(day), Facts: []Fact{placed("f1", name, "Mai", "", "next", 0, own)}}
	}
	for _, c := range []struct {
		name          string
		first, second Entry
		agreed        int // values
	}{
		{"only the first one writes it to the values", lab(day, day), lab(day, ""), 4},
		{"only the second one", lab(day, ""), lab(day, day), 4},
		{"to some values", lab(day, day, ""), lab(day, "", day), 4},
		{"both, and one reads no date of the document", lab(day, day), lab("", day), 4},
		{"no own dates, different dates of the document", lab(day, ""), lab(other, ""), 4},
		{"no own dates, one reads no date of the document", lab(day, ""), lab("", ""), 4},
		{"another own day", lab(day, other), lab(day, ""), 0},
		{"the own date is the one of the other document only", lab(other, day), lab(other, ""), 0},
		{"an own date, and the other one knows no day at all", lab("", day), lab("", ""), 0},
		{"a row of a card", card(day, day), card(day, ""), 2},
		{"a row of a card from another day", card(day, "2026-03-08"), card(day, ""), 1},
		{"a field under two names", visit("Kontrolle", day), visit("Nächster Termin", ""), 1},
		{"two days of one value", history(day), history(""), 2},
		{"two days of one value, the other way round", history(""), history(day), 2},
	} {
		t.Run(c.name, func(t *testing.T) {
			got := CompareReadings(c.first, c.second, "m")
			n := 0
			for _, field := range got.Agreed {
				if strings.HasPrefix(field, "facts.") {
					n++
				}
			}
			if n != c.agreed || got.Extra != 0 {
				t.Errorf("agreed %v, extra %d; want %d values, 0", got.Agreed, got.Extra, c.agreed)
			}
		})
	}
}

// One model numbers the lines of a lab report, the other one does not.
func TestCompareReadings_NumberedLabReport(t *testing.T) {
	read := func(numbered bool) Entry {
		x := Extraction{Readable: true, Type: "lab_report", FullText: "x"}
		for i, name := range []string{"Hämoglobin", "Kalium", "Natrium", "Kreatinin"} {
			f := ExtractedFact{Name: name, Value: "1"}
			if numbered {
				f.Row = i + 1
			}
			x.Facts = append(x.Facts, f)
		}
		e, _, err := CheckExtraction(x, "health")
		if err != nil {
			t.Fatal(err)
		}
		return e
	}
	for _, numbered := range []bool{true, false} {
		if c := CompareReadings(read(numbered), read(!numbered), "m"); len(c.Agreed) != 4 || c.Extra != 0 {
			t.Errorf("first one numbered %v: agreed %v, extra %d; want all four", numbered, c.Agreed, c.Extra)
		}
	}
}

// A card has the same names in every row. Field, own date and row pair its
// values, and a value in another row or of another day is another reading.
func TestCompareReadings_Places(t *testing.T) {
	// A row of the card: f<n>0 is the preparation, f<n>1 the amount.
	row := func(n, number int, preparation, amount, date string) []Fact {
		return []Fact{
			placed(fmt.Sprintf("f%d0", n), "Präparat", preparation, "", "preparation", number, date),
			placed(fmt.Sprintf("f%d1", n), "Menge", amount, "mg", "amount", number, date),
		}
	}
	card := slices.Concat(row(1, 1, "Ferromust", "200", "2026-01-12"), row(2, 2, "Ferromust", "500", "2026-03-09"), row(3, 3, "Magnemust", "300", "2026-06-15"))
	every := []string{"facts.f10", "facts.f11", "facts.f20", "facts.f21", "facts.f30", "facts.f31"}
	for _, c := range []struct {
		name          string
		first, second []Fact
		agreed        []string
		extra         int
	}{
		{"the same", card, card, every, 0},
		{"in another order", card, slices.Concat(card[4:], card[:4]), every, 0},
		{"the second one missed a row", card, slices.Concat(row(1, 1, "Ferromust", "200", "2026-01-12"), row(3, 2, "Magnemust", "300", "2026-06-15")),
			[]string{"facts.f10", "facts.f11", "facts.f30", "facts.f31"}, 0},
		{"the first one missed a row", card[2:], card, []string{"facts.f20", "facts.f21", "facts.f30", "facts.f31"}, 2},
		{"another amount in a row", card, slices.Concat(card[:2], row(2, 2, "Ferromust", "50", "2026-03-09"), card[4:]),
			[]string{"facts.f10", "facts.f11", "facts.f20", "facts.f30", "facts.f31"}, 0},
		{"another day", card, slices.Concat(card[:2], row(2, 2, "Ferromust", "500", "2026-03-08"), card[4:]),
			[]string{"facts.f10", "facts.f11", "facts.f30", "facts.f31"}, 0},
		{"two amounts exchanged", card, slices.Concat(row(1, 1, "Ferromust", "500", "2026-01-12"), row(2, 2, "Ferromust", "200", "2026-03-09"), card[4:]),
			[]string{"facts.f10", "facts.f20", "facts.f30", "facts.f31"}, 0},
		{"two on one day, the second one missed the first",
			slices.Concat(row(1, 1, "Ferromust", "500", "2026-01-12"), row(2, 2, "Magnemust", "500", "2026-01-12")), row(1, 1, "Magnemust", "500", "2026-01-12"),
			[]string{"facts.f11"}, 0}, // the same amount in the same row; the preparation differs
		{"two on one day and a row missed: the row says nothing any more",
			slices.Concat(row(1, 1, "Ferromust", "100", "2026-01-12"), row(2, 2, "Ferromust", "300", "2026-03-09"), row(3, 3, "Magnemust", "200", "2026-03-09")),
			slices.Concat(row(2, 1, "Ferromust", "200", "2026-03-09"), row(3, 2, "Magnemust", "250", "2026-03-09")), nil, 0},
		{"without a date the row has to be the same",
			[]Fact{placed("f1", "Medikament", "Musterol", "", "medicine", 1, ""), placed("f2", "Stärke", "400", "mg", "strength", 1, ""), placed("f3", "Medikament", "Beispielan", "", "medicine", 2, "")},
			[]Fact{placed("f1", "Medikament", "Musterol", "", "medicine", 1, ""), placed("f2", "Medikament", "Beispielan", "", "medicine", 2, ""), placed("f3", "Stärke", "400", "mg", "strength", 2, "")},
			[]string{"facts.f1", "facts.f3"}, 0},
		{"a plan without dates, its rows exchanged",
			slices.Concat(row(1, 1, "Musterol", "400", ""), row(2, 2, "Beispielan", "20", "")), slices.Concat(row(1, 1, "Beispielan", "20", ""), row(2, 2, "Musterol", "400", "")), nil, 0},
		{"only one row, numbered by one of them", row(1, 1, "Ferromust", "200", ""), row(1, 0, "Ferromust", "200", ""), []string{"facts.f10", "facts.f11"}, 0},
		{"several of one field in any order",
			[]Fact{placed("f1", "", "Kopfweh", "", "symptoms", 0, ""), placed("f2", "", "Schwindel", "", "symptoms", 0, "")},
			[]Fact{placed("f1", "", "Schwindel", "", "symptoms", 0, ""), placed("f2", "", "Kopfweh", "", "symptoms", 0, ""), placed("f3", "", "Übelkeit", "", "symptoms", 0, "")},
			[]string{"facts.f1", "facts.f2"}, 1},
		{"printed under another name", []Fact{placed("f1", "Kontrolle", "Mai", "", "next", 0, "")}, []Fact{placed("f1", "Nächster Termin", "Mai", "", "next", 0, "")}, []string{"facts.f1"}, 0},
		{"the second one names no field", []Fact{placed("f1", "Kontrolle", "Mai", "", "next", 0, "")}, []Fact{placed("f1", "Kontrolle", "Mai", "", "", 0, "")}, []string{"facts.f1"}, 0},
		{"a lab value of two days",
			[]Fact{placed("f1", "Kreatinin", "1,1", "mg/dl", "", 0, "2026-01-12"), placed("f2", "Kreatinin", "1,3", "mg/dl", "", 0, "2026-03-09")},
			[]Fact{placed("f1", "Kreatinin", "1,3", "mg/dl", "", 0, "2026-03-09")}, []string{"facts.f2"}, 0},
		{"only the first one gives the day", []Fact{placed("f1", "Kreatinin", "1,1", "mg/dl", "", 0, "2026-01-12")},
			[]Fact{placed("f1", "Kreatinin", "1,1", "mg/dl", "", 0, "")}, nil, 0},
	} {
		t.Run(c.name, func(t *testing.T) {
			got := CompareReadings(Entry{Facts: c.first}, Entry{Facts: c.second}, "claude-test")
			if !slices.Equal(got.Agreed, c.agreed) || got.Extra != c.extra {
				t.Errorf("agreed %v, extra %d; want %v, %d", got.Agreed, got.Extra, c.agreed, c.extra)
			}
		})
	}
}

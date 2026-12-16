package core

import (
	"slices"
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

func TestCompareReadings_NullsDoNotAgree(t *testing.T) {
	c := CompareReadings(Entry{}, Entry{}, "m")
	if len(c.Agreed) != 0 || c.Agreed == nil || c.Extra != 0 {
		t.Errorf("%+v", c)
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

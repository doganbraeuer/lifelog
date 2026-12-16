package core

import (
	"reflect"
	"testing"
	"time"
)

// noWordsEntry is a checked photo: the date found by OCR, the issuer not
// found, Kalium confirmed by the second model, Natrium corrected before
// and found then.
func noWordsEntry() Entry {
	at := time.Date(2026, 12, 12, 20, 0, 0, 0, time.UTC)
	ninety := 90
	return Entry{
		File:         File{MimeType: MimeJPEG},
		DocumentDate: ptr("2026-10-14"),
		Issuer:       ptr("Labor Muster GmbH"),
		Facts: []Fact{
			crossFact("f1", "Kalium", "5", "mmol/l", ""),
			crossFact("f2", "Natrium", "141", "mmol/l", ""),
		},
		Corrections: []Correction{{Field: "facts.f2.value", Recognized: ptr("147"), Corrected: ptr("141"), CorrectedAt: at}},
		Verification: Verification{
			Status: VerificationChecked, Source: SourceOCR, Engine: "tesseract 5.5.4 deu", CheckedAt: &at,
			NameRowRule: true,
			CrossCheck:  &CrossCheck{Model: "m", Agreed: []string{"facts.f1"}},
			Confirmed:   3, Corrected: 1, Total: 4,
			Fields: []FieldCheck{
				{Field: "documentDate", Status: FieldConfirmed, Source: SourceOCR, Confidence: &ninety,
					Locations: []Location{{Page: 1, Box: Box{X: 0.1, Y: 0.2, W: 0.3, H: 0.02}}}},
				{Field: "issuer", Status: FieldUnconfirmed, Locations: []Location{}},
				{Field: "facts.f1", Status: FieldConfirmed, Source: SourceModel, Locations: []Location{}},
				{Field: "facts.f2", Status: FieldCorrectedConfirmed, Source: SourceOCR, Confidence: &ninety,
					Locations: []Location{{Page: 1, Box: Box{X: 0.1, Y: 0.5, W: 0.2, H: 0.02}}}},
			},
		},
	}
}

func fieldOf(t *testing.T, v Verification, field string) FieldCheck {
	t.Helper()
	for _, f := range v.Fields {
		if f.Field == field {
			return f
		}
	}
	t.Fatalf("field %s missing", field)
	return FieldCheck{}
}

// A correction without the words of the original: the corrected field
// cannot be searched, so it is corrected_unconfirmed, without source,
// confidence and locations. Its check from before is kept; setting the
// field back restores it. Every other field and the rest of the
// verification stay; the counts are computed again.
func TestVerifyWithoutWords_CorrectAndReset(t *testing.T) {
	e := noWordsEntry()
	before := e.Verification
	e.Facts[0].Value = "99"
	e.Corrections = append(e.Corrections, Correction{Field: "facts.f1.value", Recognized: ptr("5"), Corrected: ptr("99")})

	v := VerifyWithoutWords(e, []string{"facts.f1.value"})
	f1 := fieldOf(t, v, "facts.f1")
	if f1.Status != FieldCorrectedUnconfirmed || f1.Source != "" || f1.Confidence != nil || f1.Locations == nil || len(f1.Locations) != 0 {
		t.Errorf("corrected field = %+v, want corrected_unconfirmed without source and locations", f1)
	}
	if f1.Recognized == nil || !reflect.DeepEqual(*f1.Recognized, before.Fields[2]) {
		t.Errorf("kept check = %+v, want %+v", f1.Recognized, before.Fields[2])
	}
	for _, i := range []int{0, 1, 3} {
		if got := fieldOf(t, v, before.Fields[i].Field); !reflect.DeepEqual(got, before.Fields[i]) {
			t.Errorf("unchanged field %s = %+v, want %+v", before.Fields[i].Field, got, before.Fields[i])
		}
	}
	if v.Confirmed != 2 || v.Corrected != 2 || v.Total != 4 {
		t.Errorf("counts %d/%d/%d, want confirmed 2, corrected 2, total 4", v.Confirmed, v.Corrected, v.Total)
	}
	if v.Status != before.Status || v.Source != before.Source || v.Engine != before.Engine ||
		v.CheckedAt != before.CheckedAt || !v.NameRowRule || v.CrossCheck != before.CrossCheck {
		t.Errorf("verification changed beyond the fields: %+v", v)
	}
	if !NeedsReview(Entry{File: e.File, Verification: v}) {
		t.Error("an unconfirmed correction needs a review")
	}

	// Corrected once more: the check of the recognized value stays.
	e.Verification = v
	e.Facts[0].Value = "98"
	v = VerifyWithoutWords(e, []string{"facts.f1.value"})
	if f1 := fieldOf(t, v, "facts.f1"); f1.Recognized == nil || !reflect.DeepEqual(*f1.Recognized, before.Fields[2]) {
		t.Errorf("second correction: kept check = %+v", f1.Recognized)
	}

	// Back to the recognized value: the old confirmation applies again.
	e.Verification = v
	e.Facts[0].Value = "5"
	e.Corrections = e.Corrections[:1]
	v = VerifyWithoutWords(e, []string{"facts.f1.value"})
	if !reflect.DeepEqual(v.Fields, before.Fields) || v.Confirmed != 3 || v.Corrected != 1 {
		t.Errorf("after reset: %+v, want the fields from before", v)
	}
}

// The date found by OCR keeps its locations through a correction and back.
func TestVerifyWithoutWords_LocationsComeBack(t *testing.T) {
	e := noWordsEntry()
	before := e.Verification.Fields[0]
	e.DocumentDate = ptr("2026-10-15")
	e.Corrections = append(e.Corrections, Correction{Field: "documentDate", Recognized: ptr("2026-10-14"), Corrected: ptr("2026-10-15")})
	v := VerifyWithoutWords(e, []string{"documentDate"})
	if d := fieldOf(t, v, "documentDate"); d.Status != FieldCorrectedUnconfirmed || len(d.Locations) != 0 {
		t.Errorf("corrected date = %+v", d)
	}
	e.Verification = v
	e.DocumentDate = ptr("2026-10-14")
	e.Corrections = e.Corrections[:1]
	v = VerifyWithoutWords(e, []string{"documentDate"})
	if d := fieldOf(t, v, "documentDate"); !reflect.DeepEqual(d, before) {
		t.Errorf("date after reset = %+v, want %+v", d, before)
	}
}

// Without a kept check (Natrium was corrected and checked against the words
// before they went missing) a reset cannot know the old status: unconfirmed,
// or confirmed by the model if the cross-check agreed (as in Verify).
func TestVerifyWithoutWords_ResetWithoutKeptCheck(t *testing.T) {
	for _, agreed := range []bool{false, true} {
		e := noWordsEntry()
		if agreed {
			e.Verification.CrossCheck = &CrossCheck{Model: "m", Agreed: []string{"facts.f1", "facts.f2"}}
		}
		e.Facts[1].Value = "147"
		e.Corrections = []Correction{}
		v := VerifyWithoutWords(e, []string{"facts.f2.value"})
		f2 := fieldOf(t, v, "facts.f2")
		want := FieldCheck{Field: "facts.f2", Status: FieldUnconfirmed, Locations: []Location{}}
		if agreed {
			want.Status, want.Source = FieldConfirmed, SourceModel
		}
		if !reflect.DeepEqual(f2, want) {
			t.Errorf("agreed %v: %+v, want %+v", agreed, f2, want)
		}
	}
}

// A field set to null is no longer checked; a date set where the backend
// had used the import day becomes a corrected field of its own.
func TestVerifyWithoutWords_NullAndNewField(t *testing.T) {
	e := noWordsEntry()
	e.Issuer = nil
	e.Corrections = append(e.Corrections, Correction{Field: "issuer", Recognized: ptr("Labor Muster GmbH")})
	v := VerifyWithoutWords(e, []string{"issuer"})
	for _, f := range v.Fields {
		if f.Field == "issuer" {
			t.Error("issuer set to null is still checked")
		}
	}
	if v.Total != 3 || v.Confirmed != 3 {
		t.Errorf("counts %d of %d, want 3 of 3", v.Confirmed, v.Total)
	}

	e = noWordsEntry()
	e.Verification.Fields = e.Verification.Fields[1:] // the import day was not checked
	e.DocumentDate = ptr("2026-10-13")
	e.Corrections = append(e.Corrections, Correction{Field: "documentDate", Corrected: ptr("2026-10-13")})
	v = VerifyWithoutWords(e, []string{"documentDate"})
	if d := v.Fields[0]; d.Field != "documentDate" || d.Status != FieldCorrectedUnconfirmed || d.Recognized != nil {
		t.Errorf("new date = %+v", d)
	}
}

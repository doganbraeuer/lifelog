package store

import (
	"reflect"
	"strings"
	"testing"
	"time"

	"lifelog/backend/internal/core"
)

// Only runs with LIFELOG_MONGO_TEST=1 (see integration_test.go).
func TestIntegration_OCRWords(t *testing.T) {
	s, ctx := testStore(t)
	id := NewID()

	if _, found, err := s.GetOCR(ctx, testOwner, id); err != nil || found {
		t.Fatalf("before saving: found %v, %v", found, err)
	}

	r := core.OCRResult{
		Engine: "pdftotext 26.11.0",
		Pages:  []core.OCRPage{{Number: 1, Source: core.SourcePDFText, Width: 595.2756, Height: 841.8898}},
		Words: []core.OCRWord{
			{Text: "Hämoglobin", Source: core.SourcePDFText, Page: 1, Line: 4, Box: core.Box{X: 0.027, Y: 0.188, W: 0.118, H: 0.019}},
			{Text: "14,2", Source: core.SourcePDFText, Page: 1, Line: 5, Box: core.Box{X: 0.274, Y: 0.188, W: 0.03, H: 0.019}},
		},
	}
	if err := s.SaveOCR(ctx, testOwner, id, r); err != nil {
		t.Fatal(err)
	}
	if ids, err := s.OCRIDs(ctx, testOwner); err != nil || len(ids) != 1 || ids[0] != id {
		t.Errorf("OCRIDs = %v, %v", ids, err)
	}
	got, found, err := s.GetOCR(ctx, testOwner, id)
	if err != nil || !found || !reflect.DeepEqual(got, r) {
		t.Fatalf("read back: found %v, %v\n%+v\nwant\n%+v", found, err, got, r)
	}

	// Saving again replaces (a repeated upload step must not fail).
	r.Engine = "tesseract 5.5.4 deu"
	r.Words[0].Source, r.Words[0].Confidence = core.SourceOCR, 91.5
	r.More = [][]core.OCRWord{{r.Words[1]}, {r.Words[0], r.Words[1]}}
	if err := s.SaveOCR(ctx, testOwner, id, r); err != nil {
		t.Fatalf("second save: %v", err)
	}
	if got, _, _ := s.GetOCR(ctx, testOwner, id); !reflect.DeepEqual(got, r) {
		t.Errorf("not replaced: %+v", got)
	}

	if err := s.DeleteOCR(ctx, testOwner, id); err != nil {
		t.Fatal(err)
	}
	if _, found, _ := s.GetOCR(ctx, testOwner, id); found {
		t.Error("still there after DeleteOCR")
	}
	if err := s.DeleteOCR(ctx, testOwner, id); err != nil {
		t.Errorf("deleting again: %v", err)
	}
	if _, _, err := s.GetOCR(ctx, testOwner, "nope"); err == nil {
		t.Error("no error for an invalid ID")
	}
}

// The verification is saved with a correction and read back unchanged.
func TestIntegration_SaveCorrectionWithVerification(t *testing.T) {
	s, ctx := testStore(t)
	e := testEntry(NewID(), NewID(), strings.Repeat("ef", 32))
	if err := s.SaveEntry(ctx, testOwner, e); err != nil {
		t.Fatal(err)
	}

	at := time.Date(2026, 11, 11, 10, 0, 0, 123_000_000, time.UTC)
	e.Facts[0].Value = "14,0"
	e.Corrections = []core.Correction{{Field: "facts.f1.value", Recognized: ptr("14,2"), Corrected: ptr("14,0"), CorrectedAt: at}}
	e.Verification = core.Verification{
		Status: core.VerificationChecked, Source: core.SourcePDFText, Engine: "pdftotext 26.11.0",
		CheckedAt: &at, Confirmed: 0, Corrected: 1, Total: 1,
		Fields: []core.FieldCheck{{Field: "facts.f1", Status: core.FieldCorrectedUnconfirmed, Locations: []core.Location{}}},
	}
	if _, found, err := s.SaveCorrection(ctx, testOwner, e); err != nil || !found {
		t.Fatalf("SaveCorrection: %v, %v", found, err)
	}
	read, _, err := s.GetEntry(ctx, testOwner, e.ID)
	if err != nil {
		t.Fatal(err)
	}
	if !reflect.DeepEqual(read.Verification, e.Verification) {
		t.Errorf("verification\n%+v\nwant\n%+v", read.Verification, e.Verification)
	}
}

// A check stores its words and its verification together, or neither of
// them: words of a check that is not stored never replace the words the
// entry's verification came from.
func TestIntegration_SaveCheck(t *testing.T) {
	s, ctx := testStore(t)
	e := testEntry(NewID(), NewID(), strings.Repeat("12", 32))
	e.Verification = core.Verification{} // as an entry from before 2026-11-11
	if err := s.SaveEntry(ctx, testOwner, e); err != nil {
		t.Fatal(err)
	}
	e.UserID = testOwner // GetEntry returns the owner
	words := func(id string) string {
		t.Helper()
		w, found, err := s.GetOCR(ctx, testOwner, id)
		if err != nil {
			t.Fatal(err)
		}
		if !found {
			return "none"
		}
		return w.Engine
	}
	first := reading("first check", "14,2")
	first.More = [][]core.OCRWord{first.Words[1:]} // a scan, read twice
	v := sampleVerification()
	if found, err := s.SaveCheck(ctx, testOwner, e.ID, 0, v, &first); err != nil || !found {
		t.Fatalf("SaveCheck: %v, %v", found, err)
	}
	read, _, err := s.GetEntry(ctx, testOwner, e.ID)
	if err != nil {
		t.Fatal(err)
	}
	if !reflect.DeepEqual(read.Verification, v) {
		t.Errorf("verification\n%+v\nwant\n%+v", read.Verification, v)
	}
	e.Verification = v
	e.Revision = 1 // raised by the write
	if !reflect.DeepEqual(read, e) {
		t.Error("other fields changed")
	}
	if got, _, _ := s.GetOCR(ctx, testOwner, e.ID); !reflect.DeepEqual(got, first) {
		t.Errorf("words\n%+v\nwant\n%+v", got, first)
	}

	// Stale revision, another user: neither words nor verification.
	other := reading("other check", "11,2")
	unchecked := core.Unchecked(core.ReasonOCRFailed)
	if found, err := s.SaveCheck(ctx, testOwner, e.ID, 0, unchecked, &other); err != nil || found {
		t.Errorf("stale revision: found %v, %v", found, err)
	}
	if found, err := s.SaveCheck(ctx, userB, e.ID, 1, unchecked, &other); err != nil || found {
		t.Errorf("another user: found %v, %v", found, err)
	}
	read, _, _ = s.GetEntry(ctx, testOwner, e.ID)
	if read.Revision != 1 || !reflect.DeepEqual(read.Verification, v) || words(e.ID) != "first check" {
		t.Errorf("after rejected checks: revision %d, words %q; want 1, the first check's", read.Revision, words(e.ID))
	}

	// Without words (no second reader): only the verification; the words
	// stay.
	if found, err := s.SaveCheck(ctx, testOwner, e.ID, 1, unchecked, nil); err != nil || !found {
		t.Fatalf("SaveCheck without words: %v, %v", found, err)
	}
	read, _, _ = s.GetEntry(ctx, testOwner, e.ID)
	if read.Revision != 2 || !reflect.DeepEqual(read.Verification, unchecked) || words(e.ID) != "first check" {
		t.Errorf("without words: revision %d, verification %+v, words %q", read.Revision, read.Verification, words(e.ID))
	}

	// An unknown or deleted entry: no words without an entry.
	unknown := NewID()
	if found, err := s.SaveCheck(ctx, testOwner, unknown, 0, v, &other); err != nil || found {
		t.Errorf("unknown entry: found %v, %v", found, err)
	}
	if got := words(unknown); got != "none" {
		t.Errorf("unknown entry: words %q stored", got)
	}
}

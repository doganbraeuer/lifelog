package service

import (
	"bytes"
	"context"
	"errors"
	"io"
	"slices"
	"testing"
	"time"

	"lifelog/backend/internal/core"
	ocrfake "lifelog/backend/internal/ocr/fake"
)

// fakeVerifyStore holds one entry of testUser at a revision. Like
// store.Store, SaveCheck stores the verification and the words together,
// only on that revision, and raises it; or it stores nothing.
type fakeVerifyStore struct {
	files    map[string][]byte
	ocr      map[string]core.OCRResult
	saved    map[string]core.Verification
	missing  bool // the entry does not exist (anymore)
	revision int  // the stored entry's revision
	saveErr  error
	log      []string
	users    []string // user ID of every call
}

func newFakeVerifyStore() *fakeVerifyStore {
	return &fakeVerifyStore{files: map[string][]byte{}, ocr: map[string]core.OCRResult{}, saved: map[string]core.Verification{}}
}

func (s *fakeVerifyStore) OpenFile(_ context.Context, userID, id string) (io.ReadCloser, int64, error) {
	s.log = append(s.log, "OpenFile")
	s.users = append(s.users, userID)
	data, ok := s.files[id]
	if !ok {
		return nil, 0, core.ErrOriginalMissing
	}
	return io.NopCloser(bytes.NewReader(data)), int64(len(data)), nil
}

func (s *fakeVerifyStore) SaveCheck(_ context.Context, userID, id string, revision int, v core.Verification, words *core.OCRResult) (bool, error) {
	s.log = append(s.log, "SaveCheck")
	s.users = append(s.users, userID)
	if s.saveErr != nil {
		return false, s.saveErr
	}
	if s.missing || revision != s.revision {
		return false, nil
	}
	s.saved[id] = v
	if words != nil {
		s.ocr[id] = *words
	}
	s.revision++
	return true, nil
}

func (s *fakeVerifyStore) GetEntry(_ context.Context, userID, id string) (core.Entry, bool, error) {
	s.log = append(s.log, "GetEntry")
	s.users = append(s.users, userID)
	if s.missing {
		return core.Entry{}, false, nil
	}
	e := oldEntry(core.MimePDF)
	e.Revision = s.revision
	return e, true, nil
}

// oldEntry is an entry from before 2026-11-11: never checked. It belongs to
// testUser, and the Verifier must use exactly that owner.
func oldEntry(mime string) core.Entry {
	return core.Entry{
		ID: idLab, UserID: testUser, Module: "health", Type: "lab_report", DocumentDate: ptr("2026-10-14"),
		Issuer: ptr("Labor Muster GmbH"), FullText: "Labor Muster GmbH\nBefund vom 14.10.2026\nHämoglobin 14,2 g/dl",
		Facts:        []core.Fact{{ID: "f1", Name: "Hämoglobin", Value: "14,2", Unit: ptr("g/dl")}},
		File:         core.File{ID: throwawayFile, MimeType: mime},
		Corrections:  []core.Correction{},
		Verification: core.Unchecked(core.ReasonNotRun),
	}
}

func newTestVerifier(s *fakeVerifyStore, rec *ocrfake.Recognizer) *Verifier {
	// A nil *ocrfake.Recognizer must become a nil interface, otherwise the
	// Verifier would think OCR is there.
	v := NewVerifier(s, nil)
	if rec != nil {
		v = NewVerifier(s, rec)
	}
	v.now = func() time.Time { return time.Date(2026, 11, 11, 17, 0, 0, 123_456_789, time.UTC) }
	return v
}

func TestVerifier_File(t *testing.T) {
	s := newFakeVerifyStore()
	s.files[throwawayFile] = []byte(pdf)
	rec := &ocrfake.Recognizer{Result: ocrResult("Labor Muster GmbH\nBefund vom 14.10.2026\nHämoglobin 14,2 g/dl")}
	v := newTestVerifier(s, rec)

	e := oldEntry(core.MimePDF)
	ver, words, err := v.Check(context.Background(), e)
	if err != nil {
		t.Fatal(err)
	}
	if ver.Status != core.VerificationChecked || ver.Confirmed != 3 || words == nil {
		t.Fatalf("verification %+v, words %v", ver, words != nil)
	}
	if !ver.CheckedAt.Equal(time.Date(2026, 11, 11, 17, 0, 0, 123_000_000, time.UTC)) {
		t.Errorf("checkedAt %v, want truncated to milliseconds", ver.CheckedAt)
	}
	if slices.Contains(s.log, "SaveCheck") {
		t.Errorf("Check wrote something: %v", s.log)
	}

	if err := v.Save(context.Background(), e, ver, words); err != nil {
		t.Fatal(err)
	}
	if want := []string{"OpenFile", "SaveCheck"}; !slices.Equal(s.log, want) {
		t.Errorf("calls %v, want %v", s.log, want)
	}
	if s.saved[e.ID].Confirmed != 3 || len(s.ocr[e.ID].Words) == 0 {
		t.Error("not saved")
	}
}

func TestVerifier_TextImport(t *testing.T) {
	s := newFakeVerifyStore()
	e := oldEntry(core.MimeText)
	s.files[throwawayFile] = []byte(e.FullText)
	rec := &ocrfake.Recognizer{}
	ver, words, err := newTestVerifier(s, rec).Check(context.Background(), e)
	if err != nil {
		t.Fatal(err)
	}
	if ver.Source != core.SourceText || ver.Confirmed != 3 || words != nil || rec.Calls() != 0 {
		t.Errorf("verification %+v, words %v, OCR calls %d", ver, words != nil, rec.Calls())
	}
}

func TestVerifier_OCRFails(t *testing.T) {
	s := newFakeVerifyStore()
	s.files[throwawayFile] = []byte(pdf)
	ver, words, err := newTestVerifier(s, &ocrfake.Recognizer{Err: errors.New("pdftotext: exit status 1")}).
		Check(context.Background(), oldEntry(core.MimePDF))
	if err != nil {
		t.Fatal(err)
	}
	if ver.Reason != core.ReasonOCRFailed || words != nil {
		t.Errorf("verification %+v", ver)
	}

	ver, _, _ = newTestVerifier(s, nil).Check(context.Background(), oldEntry(core.MimePDF))
	if ver.Reason != core.ReasonOCRUnavailable {
		t.Errorf("without OCR: %+v", ver)
	}
}

// A recheck (ocrcheck -recheck) that leaves a photo unchecked keeps its
// cross-check: it was made once at upload and cannot be made again, and the
// next check that finds text uses it again (core.CrossCheck).
func TestVerifier_UncheckedKeepsCrossCheck(t *testing.T) {
	cross := &core.CrossCheck{Model: "claude-test", Agreed: []string{"documentDate", "facts.f1"}}
	tests := map[string]*ocrfake.Recognizer{
		"OCR fails":  {Err: errors.New("tesseract: exit status 1")},
		"no text":    {Result: core.OCRResult{Engine: "tesseract 5.5.4 deu"}},
		"OCR is off": nil,
	}
	for name, rec := range tests {
		s := newFakeVerifyStore()
		s.files[throwawayFile] = []byte(jpeg)
		e := oldEntry(core.MimeJPEG)
		e.Verification = core.Verification{Status: core.VerificationChecked, Source: core.SourceOCR,
			Fields: []core.FieldCheck{}, CrossCheck: cross}
		ver, _, err := newTestVerifier(s, rec).Check(context.Background(), e)
		if err != nil {
			t.Fatalf("%s: %v", name, err)
		}
		if ver.Status != core.VerificationUnchecked {
			t.Errorf("%s: status %s, want unchecked", name, ver.Status)
		}
		if ver.CrossCheck != cross {
			t.Errorf("%s: crossCheck %+v, want the one from before", name, ver.CrossCheck)
		}
	}
}

func TestVerifier_Errors(t *testing.T) {
	s := newFakeVerifyStore() // no file
	if _, _, err := newTestVerifier(s, &ocrfake.Recognizer{}).Check(context.Background(), oldEntry(core.MimePDF)); !errors.Is(err, core.ErrOriginalMissing) {
		t.Errorf("missing original: %v", err)
	}

	s = newFakeVerifyStore()
	s.missing = true
	v := newTestVerifier(s, &ocrfake.Recognizer{})
	if err := v.Save(context.Background(), oldEntry(core.MimePDF), core.Unchecked(core.ReasonOCRFailed), nil); !errors.Is(err, core.ErrEntryNotFound) {
		t.Errorf("entry gone: %v", err)
	}

	s = newFakeVerifyStore()
	s.saveErr = errDB
	v = newTestVerifier(s, &ocrfake.Recognizer{})
	words := ocrResult("x")
	if err := v.Save(context.Background(), oldEntry(core.MimePDF), core.Verification{Status: core.VerificationChecked}, &words); !errors.Is(err, errDB) {
		t.Errorf("store fails: %v", err)
	}
	if len(s.saved) != 0 || len(s.ocr) != 0 || s.revision != 0 {
		t.Error("something stored although the store failed")
	}
}

// The entry was corrected between reading it and storing its check (API.md
// 4, concurrent corrections): neither the check of the old values nor its
// words are stored. The words stored before stay, those the entry's
// verification and its next correction refer to.
func TestVerifier_SaveAfterAChange(t *testing.T) {
	s := newFakeVerifyStore()
	s.revision = 1 // a correction was stored after the check read revision 0
	earlier := ocrResult("Hämoglobin 14,2 g/dl")
	earlier.Engine = "earlier check"
	s.ocr[idLab] = earlier
	words := ocrResult("Hämoglobin 11,2 g/dl")
	err := newTestVerifier(s, nil).Save(context.Background(), oldEntry(core.MimePDF), core.Verification{Status: core.VerificationChecked}, &words)
	if !errors.Is(err, ErrEntryChanged) {
		t.Fatalf("err = %v, want ErrEntryChanged", err)
	}
	if _, stored := s.saved[idLab]; stored || s.revision != 1 {
		t.Errorf("verification stored %v, revision %d; want not stored, 1", stored, s.revision)
	}
	if w, kept := s.ocr[idLab]; !kept || w.Engine != "earlier check" {
		t.Errorf("words %v from %q; want those stored before", kept, w.Engine)
	}
	if want := []string{"SaveCheck", "GetEntry"}; !slices.Equal(s.log, want) {
		t.Errorf("calls %v, want %v", s.log, want)
	}
}

// The entry was deleted between reading it and storing its check: nothing
// is stored, so no words stay without an entry and none are removed.
func TestVerifier_SaveAfterADelete(t *testing.T) {
	s := newFakeVerifyStore()
	s.missing = true
	words := ocrResult("Hämoglobin 14,2 g/dl")
	err := newTestVerifier(s, nil).Save(context.Background(), oldEntry(core.MimePDF), core.Verification{Status: core.VerificationChecked}, &words)
	if !errors.Is(err, core.ErrEntryNotFound) {
		t.Fatalf("err = %v, want ErrEntryNotFound", err)
	}
	if _, left := s.ocr[idLab]; left {
		t.Error("words stored for a deleted entry")
	}
	if want := []string{"SaveCheck", "GetEntry"}; !slices.Equal(s.log, want) {
		t.Errorf("calls %v, want %v", s.log, want)
	}
	onlyUser(t, "store", s.users, testUser)
}

func TestNeedsCheck(t *testing.T) {
	tests := []struct {
		v    core.Verification
		want bool
	}{
		{core.Unchecked(core.ReasonNotRun), true},
		{core.Unchecked(core.ReasonOCRFailed), false},
		{core.Verification{Status: core.VerificationChecked}, false},
	}
	for _, tt := range tests {
		if got := NeedsCheck(core.Entry{Verification: tt.v}); got != tt.want {
			t.Errorf("%+v: %v, want %v", tt.v, got, tt.want)
		}
	}
}

// The Verifier reads and writes with the entry's owner.
func TestVerifier_UsesTheOwner(t *testing.T) {
	s := newFakeVerifyStore()
	s.files[throwawayFile] = []byte(pdf)
	v := newTestVerifier(s, &ocrfake.Recognizer{Result: ocrResult("Hämoglobin 14,2 g/dl")})
	e := oldEntry(core.MimePDF)
	ver, words, err := v.Check(context.Background(), e)
	if err != nil {
		t.Fatal(err)
	}
	if err := v.Save(context.Background(), e, ver, words); err != nil {
		t.Fatal(err)
	}
	onlyUser(t, "store", s.users, testUser)
}

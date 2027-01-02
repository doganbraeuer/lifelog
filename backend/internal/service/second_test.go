package service

import (
	"context"
	"errors"
	"slices"
	"strings"
	"testing"

	"lifelog/backend/internal/core"
	"lifelog/backend/internal/llm"
	"lifelog/backend/internal/llm/fake"
	"lifelog/backend/internal/ocr"
	ocrfake "lifelog/backend/internal/ocr/fake"
)

// A synthetic JPEG: http.DetectContentType only looks at the first bytes.
const jpeg = "\xff\xd8\xff\xe0synthetisches Foto"

// correctExtraction reads the CRP unit right (mg/l, as in the original).
func correctExtraction() core.Extraction {
	x := extraction()
	x.Facts[1].Unit = ptr("mg/l")
	return x
}

// withSecond adds a second model to the setup.
func withSecond(s setup, second *fake.Reader) setup {
	s.uploader.WithSecondReader(second, "claude-test")
	return s
}

func fieldSource(t *testing.T, v core.Verification, field string) string {
	t.Helper()
	for _, f := range v.Fields {
		if f.Field == field {
			return f.Source
		}
	}
	t.Fatalf("field %s missing", field)
	return ""
}

// Both models read every value the same: a photo needs no review. The date
// is not in the OCR words, but both models read it: confirmed by the model.
func TestSecond_PhotoBothAgreeNoReview(t *testing.T) {
	s := newSetup()
	s.reader.Extraction = correctExtraction()
	s.ocr.Result = ocrResult("Labor Muster GmbH\nHämoglobin 14,2 g/dl\nCRP <0,5 mg/l") // no date
	second := &fake.Reader{Extraction: correctExtraction()}
	s = withSecond(s, second)

	e, err := s.uploader.Upload(context.Background(), testUser, Upload{Data: []byte(jpeg), FileName: "foto.jpg"})
	if err != nil {
		t.Fatal(err)
	}
	v := e.Verification
	if v.CrossCheck == nil || v.CrossCheck.Model != "claude-test" || len(v.CrossCheck.Agreed) != 4 || v.CrossCheck.Extra != 0 {
		t.Fatalf("crossCheck = %+v", v.CrossCheck)
	}
	if fieldStatus(t, v, "documentDate") != core.FieldConfirmed || fieldSource(t, v, "documentDate") != core.SourceModel {
		t.Errorf("date: %s/%s, want confirmed by the model", fieldStatus(t, v, "documentDate"), fieldSource(t, v, "documentDate"))
	}
	if fieldSource(t, v, "facts.f1") != core.SourceOCR {
		t.Error("a value OCR found keeps its OCR source")
	}
	if core.NeedsReview(e) {
		t.Error("photo with every value agreed needs no review")
	}
	if second.Calls() != 1 {
		t.Errorf("second model calls %d, want 1", second.Calls())
	}
	if got := s.store.entries[0].Verification.CrossCheck; got == nil {
		t.Error("stored entry lost the cross-check")
	}
}

// The paper has a misprint. The first model writes the word it knows, the second
// one what stands there: the name becomes the printed one, and nothing is left to
// review. What the original does not show changes nothing.
func TestSecond_NameAsTheOriginalPrintsIt(t *testing.T) {
	first, other := correctExtraction(), correctExtraction()
	first.Facts[0].Name, other.Facts[0].Name = "Zellvolumen", "Zellvolamen"
	shown := "14.10.2026\nLabor Muster GmbH\nZellvolamen 14,2 g/dl\nCRP <0,5 mg/l"
	for name, text := range map[string]string{"printed so": shown, "not readable": strings.Replace(shown, "Zellvolamen", "Zxxxxxxamen", 1)} {
		s := newSetup()
		s.reader.Extraction = first
		s.ocr.Result = ocrResult(text)
		s = withSecond(s, &fake.Reader{Extraction: other})
		e, err := s.uploader.Upload(context.Background(), testUser, Upload{Data: []byte(jpeg), FileName: "foto.jpg"})
		if err != nil {
			t.Fatal(err)
		}
		c := e.Verification.CrossCheck
		if name == "printed so" {
			if e.Facts[0].Name != "Zellvolamen" || fieldSource(t, e.Verification, "facts.f1") != core.SourceOCR || c.Extra != 0 || core.NeedsReview(e) {
				t.Errorf("%s: name %q, extra %d, reasons %v", name, e.Facts[0].Name, c.Extra, core.ReviewReasons(e))
			}
		} else if e.Facts[0].Name != "Zellvolumen" || c.Extra != 1 || !core.NeedsReview(e) {
			t.Errorf("%s: name %q, extra %d", name, e.Facts[0].Name, c.Extra)
		}
		if got := s.store.entries[0].Facts[0].Name; got != e.Facts[0].Name {
			t.Errorf("%s: stored name %q", name, got)
		}
	}
}

// Many lab reports print a CRP below the limit as "< 0,5". One model returns
// it with the space, the other without: the same value, whichever model it is,
// so the photo needs no review.
func TestSecond_PhotoSpaceAfterComparisonSignNoReview(t *testing.T) {
	spaced := correctExtraction()
	spaced.Facts[1].Value = "< 0,5"
	for _, tc := range []struct {
		name          string
		first, second core.Extraction
	}{
		{"first model with the space", spaced, correctExtraction()},
		{"second model with the space", correctExtraction(), spaced},
	} {
		s := newSetup()
		s.reader.Extraction = tc.first
		s.ocr.Result = ocrResult("Labor Muster GmbH\nBefund vom 14.10.2026\nHämoglobin 14,2 g/dl\nCRP < 0,5 mg/l")
		s = withSecond(s, &fake.Reader{Extraction: tc.second})
		e, err := s.uploader.Upload(context.Background(), testUser, Upload{Data: []byte(jpeg), FileName: "foto.jpg"})
		if err != nil {
			t.Fatal(err)
		}
		if e.Facts[1].Value != tc.first.Facts[1].Value {
			t.Errorf("%s: value %q, want it as the first model read it", tc.name, e.Facts[1].Value)
		}
		if got := core.ReviewReasons(e); core.NeedsReview(e) || len(got) != 0 {
			t.Errorf("%s: review reasons %+v, want none", tc.name, got)
		}
	}
}

// Both models read the same number after a lone dash of a value that is often
// negative. Nobody can tell whether the dash is a minus, so the photo needs a
// review for this field, whichever sign they read.
func TestSecond_PhotoUnclearSignNeedsReview(t *testing.T) {
	for _, value := range []string{"2", "-2"} {
		x := correctExtraction()
		x.Facts = append(x.Facts, core.ExtractedFact{Name: "Basenüberschuss", Value: value, Unit: ptr("mmol/l")})
		s := newSetup()
		s.reader.Extraction = x
		s.ocr.Result = ocrResult("Labor Muster GmbH\nBefund vom 14.10.2026\nHämoglobin 14,2 g/dl\nCRP <0,5 mg/l\nBasenüberschuss - 2 mmol/l")
		s = withSecond(s, &fake.Reader{Extraction: x})
		e, err := s.uploader.Upload(context.Background(), testUser, Upload{Data: []byte(jpeg), FileName: "foto.jpg"})
		if err != nil {
			t.Fatal(err)
		}
		v := e.Verification
		if v.CrossCheck == nil || len(v.CrossCheck.Agreed) != 5 {
			t.Fatalf("%s: crossCheck = %+v, want all 5 fields agreed", value, v.CrossCheck)
		}
		if got := fieldStatus(t, v, "facts.f3"); got != core.FieldUnconfirmed || fieldSource(t, v, "facts.f3") != "" {
			t.Errorf("%s: %s from %q, want unconfirmed", value, got, fieldSource(t, v, "facts.f3"))
		}
		want := []core.ReviewReason{{Reason: core.ReviewNotFound, Field: "facts.f3"}}
		if got := core.ReviewReasons(e); !slices.Equal(got, want) {
			t.Errorf("%s: review reasons %v, want %v", value, got, want)
		}
	}
}

// The models differ on one value (Gemini mg/dl, Claude mg/l): that value
// stays unconfirmed and the photo needs a review.
func TestSecond_PhotoDifferNeedsReview(t *testing.T) {
	s := withSecond(newSetup(), &fake.Reader{Extraction: correctExtraction()})
	e, err := s.uploader.Upload(context.Background(), testUser, Upload{Data: []byte(jpeg), FileName: "foto.jpg"})
	if err != nil {
		t.Fatal(err)
	}
	if fieldStatus(t, e.Verification, "facts.f2") != core.FieldUnconfirmed {
		t.Error("differing value must stay unconfirmed")
	}
	if !core.NeedsReview(e) {
		t.Error("differing value: needs review")
	}
}

// The second model read a value the first one missed: review.
func TestSecond_ExtraValueNeedsReview(t *testing.T) {
	s := newSetup()
	s.reader.Extraction = correctExtraction()
	more := correctExtraction()
	more.Facts = append(more.Facts, core.ExtractedFact{Name: "Kalium", Value: "5,4", Unit: ptr("mmol/l")})
	s = withSecond(s, &fake.Reader{Extraction: more})
	e, err := s.uploader.Upload(context.Background(), testUser, Upload{Data: []byte(jpeg), FileName: "foto.jpg"})
	if err != nil {
		t.Fatal(err)
	}
	if e.Verification.CrossCheck == nil || e.Verification.CrossCheck.Extra != 1 || !core.NeedsReview(e) {
		t.Errorf("crossCheck %+v, needsReview %v", e.Verification.CrossCheck, core.NeedsReview(e))
	}
}

// Gemini overloaded: the second model reads, the upload does not fail and
// is not given back. Without a cross-check the photo keeps its "!".
func TestSecond_StandsInWhenFirstUnavailable(t *testing.T) {
	for _, file := range []struct{ name, data string }{{"foto.jpg", jpeg}, {"befund.pdf", pdf}} {
		s := newSetup()
		s.reader.Err = llm.ErrUnavailable
		second := &fake.Reader{Extraction: correctExtraction()}
		s = withSecond(s, second)
		e, err := s.uploader.Upload(context.Background(), testUser, Upload{Data: []byte(file.data), FileName: file.name})
		if err != nil {
			t.Fatalf("%s: %v", file.name, err)
		}
		if e.Status != core.EntryReady || len(e.Facts) != 2 {
			t.Errorf("%s: entry %+v", file.name, e)
		}
		if e.Verification.CrossCheck != nil {
			t.Errorf("%s: one model read it, there is nothing to cross-check", file.name)
		}
		if !core.NeedsReview(e) {
			t.Errorf("%s: read by one model only, needs review", file.name)
		}
		if second.Calls() != 1 {
			t.Errorf("%s: second model calls %d, want 1", file.name, second.Calls())
		}
	}
}

// Both unavailable: the first model's error stays, so the worker waits.
func TestSecond_BothUnavailable(t *testing.T) {
	s := newSetup()
	s.reader.Err = llm.ErrUnavailable
	s = withSecond(s, &fake.Reader{Err: llm.ErrUnavailable})
	_, err := s.uploader.Upload(context.Background(), testUser, Upload{Data: []byte(jpeg), FileName: "foto.jpg"})
	if !errors.Is(err, llm.ErrUnavailable) {
		t.Errorf("err = %v, want ErrUnavailable", err)
	}
}

// The second model fails on a photo the first one read: the entry is
// stored as before, without a cross-check, and needs a review.
func TestSecond_FailsNoCrossCheck(t *testing.T) {
	s := newSetup()
	s.reader.Extraction = correctExtraction()
	s = withSecond(s, &fake.Reader{Err: llm.ErrInvalidResponse})
	e, err := s.uploader.Upload(context.Background(), testUser, Upload{Data: []byte(jpeg), FileName: "foto.jpg"})
	if err != nil {
		t.Fatal(err)
	}
	if e.Verification.CrossCheck != nil || !core.NeedsReview(e) {
		t.Errorf("crossCheck %+v, needsReview %v", e.Verification.CrossCheck, core.NeedsReview(e))
	}
}

// A PDF with a text layer is exact on its own: the second model is not
// asked (no cost).
func TestSecond_PDFTextLayerNotCrossChecked(t *testing.T) {
	s := newSetup()
	r := ocrResult("Labor Muster GmbH\nBefund vom 14.10.2026\nHämoglobin 14,2 g/dl\nCRP <0,5 mg/l")
	for i := range r.Words {
		r.Words[i].Source = core.SourcePDFText
	}
	r.Pages[0].Source = core.SourcePDFText
	s.ocr.Result = r
	second := &fake.Reader{Extraction: correctExtraction()}
	s = withSecond(s, second)
	e, err := s.uploader.Upload(context.Background(), testUser, Upload{Data: []byte(pdf), FileName: "befund.pdf"})
	if err != nil {
		t.Fatal(err)
	}
	if second.Calls() != 0 || e.Verification.CrossCheck != nil {
		t.Errorf("second model calls %d, crossCheck %+v", second.Calls(), e.Verification.CrossCheck)
	}
}

// A scanned PDF (OCR) is cross-checked after its check.
func TestSecond_ScannedPDFCrossChecked(t *testing.T) {
	s := newSetup()
	second := &fake.Reader{Extraction: extraction()}
	s = withSecond(s, second)
	e, err := s.uploader.Upload(context.Background(), testUser, Upload{Data: []byte(pdf), FileName: "scan.pdf"})
	if err != nil {
		t.Fatal(err)
	}
	if second.Calls() != 1 || e.Verification.CrossCheck == nil {
		t.Errorf("second model calls %d, crossCheck %+v", second.Calls(), e.Verification.CrossCheck)
	}
}

// photoOCR is a recognizer that says which file types its programs can
// read (like ocr.Pipeline.CanRead): here PDFs, but not photos (Tesseract
// missing). A photo then gives ocr.ErrUnavailable, as in the pipeline.
type photoOCR struct {
	*ocrfake.Recognizer
}

func (photoOCR) CanRead(mimeType string) bool { return mimeType == core.MimePDF }

// Without OCR for photos a photo stays unchecked, and the cross-check would
// be paid for nothing: the second model does not start. Standing in for an
// overloaded Gemini still works.
func TestSecond_NoCrossCheckWithoutOCR(t *testing.T) {
	for name, rec := range map[string]ocr.Recognizer{
		"OCR_ENGINE=none":   nil,
		"Tesseract missing": photoOCR{&ocrfake.Recognizer{Err: ocr.ErrUnavailable}},
	} {
		s := newSetup()
		s.reader.Extraction = correctExtraction()
		s.uploader.recognizer = rec
		second := &fake.Reader{Extraction: correctExtraction()}
		s = withSecond(s, second)
		e, err := s.uploader.Upload(context.Background(), testUser, Upload{Data: []byte(jpeg), FileName: "foto.jpg"})
		if err != nil {
			t.Fatalf("%s: %v", name, err)
		}
		if second.Calls() != 0 || e.Verification.CrossCheck != nil {
			t.Errorf("%s: second model calls %d, crossCheck %+v; want 0, nil", name, second.Calls(), e.Verification.CrossCheck)
		}
		if e.Verification.Status != core.VerificationUnchecked || e.Verification.Reason != core.ReasonOCRUnavailable {
			t.Errorf("%s: verification %s/%s, want unchecked/ocr_unavailable", name, e.Verification.Status, e.Verification.Reason)
		}

		// Gemini overloaded: the second model still stands in.
		s = newSetup()
		s.reader.Err = llm.ErrUnavailable
		s.uploader.recognizer = rec
		second = &fake.Reader{Extraction: correctExtraction()}
		s = withSecond(s, second)
		e, err = s.uploader.Upload(context.Background(), testUser, Upload{Data: []byte(jpeg), FileName: "foto.jpg"})
		if err != nil || e.Status != core.EntryReady || second.Calls() != 1 {
			t.Errorf("%s, stand-in: err %v, status %s, second model calls %d; want nil, ready, 1", name, err, e.Status, second.Calls())
		}
	}
}

// smallFiles is a second model that refuses every file (like an image over
// the Messages API's limit, claude.Claude.Accepts).
type smallFiles struct {
	*fake.Reader
}

func (smallFiles) Accepts(data []byte, mimeType string) bool { return false }

// A file the second model does not accept is never sent to it: no
// cross-check, and no stand-in (the first model's error stays, so the
// worker waits).
func TestSecond_FileItDoesNotAccept(t *testing.T) {
	s := newSetup()
	s.reader.Extraction = correctExtraction()
	s.ocr.Result = ocrResult("Labor Muster GmbH\nHämoglobin 14,2 g/dl\nCRP <0,5 mg/l")
	second := smallFiles{&fake.Reader{Extraction: correctExtraction()}}
	s.uploader.WithSecondReader(second, "claude-test")
	e, err := s.uploader.Upload(context.Background(), testUser, Upload{Data: []byte(jpeg), FileName: "foto.jpg"})
	if err != nil {
		t.Fatal(err)
	}
	if second.Calls() != 0 || e.Verification.CrossCheck != nil || !core.NeedsReview(e) {
		t.Errorf("second model calls %d, crossCheck %+v, needsReview %v; want 0, nil, true",
			second.Calls(), e.Verification.CrossCheck, core.NeedsReview(e))
	}

	s = newSetup()
	s.reader.Err = llm.ErrUnavailable
	second = smallFiles{&fake.Reader{Extraction: correctExtraction()}}
	s.uploader.WithSecondReader(second, "claude-test")
	if _, err := s.uploader.Upload(context.Background(), testUser, Upload{Data: []byte(jpeg), FileName: "foto.jpg"}); !errors.Is(err, llm.ErrUnavailable) {
		t.Errorf("stand-in: err = %v, want ErrUnavailable", err)
	}
	if second.Calls() != 0 {
		t.Errorf("stand-in: second model calls %d, want 0", second.Calls())
	}
}

// Text imports never go to the second model.
func TestSecond_TextImportNotRead(t *testing.T) {
	second := &fake.Reader{Extraction: extraction()}
	s := withSecond(newSetup(), second)
	if _, err := s.uploader.UploadText(context.Background(), testUser, TextUpload{Text: "Hämoglobin 14,2 g/dl"}); err != nil {
		t.Fatal(err)
	}
	if n, _ := second.TextCalls(); n != 0 || second.Calls() != 0 {
		t.Error("text import must not reach the second model")
	}
}

// valuesReader is a second model with ReadValues (like Claude): it counts
// both kinds of reading.
type valuesReader struct {
	*fake.Reader
	values int
}

func (r *valuesReader) ReadValues(ctx context.Context, data []byte, mime string, rules core.ReadRules) (core.Extraction, error) {
	r.values++
	x := r.Extraction
	x.FullText = ""
	return x, r.Err
}

// The cross-check reads only the values (cheaper); standing in reads
// everything, because the entry needs its full text.
func TestSecond_CrossCheckReadsValuesOnly(t *testing.T) {
	s := newSetup()
	s.reader.Extraction = correctExtraction()
	s.ocr.Result = ocrResult("Labor Muster GmbH\nHämoglobin 14,2 g/dl\nCRP <0,5 mg/l")
	second := &valuesReader{Reader: &fake.Reader{Extraction: correctExtraction()}}
	s.uploader.WithSecondReader(second, "claude-test")
	e, err := s.uploader.Upload(context.Background(), testUser, Upload{Data: []byte(jpeg), FileName: "foto.jpg"})
	if err != nil {
		t.Fatal(err)
	}
	if second.values != 1 || second.Calls() != 0 {
		t.Errorf("values %d, full %d; want 1, 0", second.values, second.Calls())
	}
	if core.NeedsReview(e) {
		t.Error("every value agreed: no review")
	}

	s = newSetup()
	s.reader.Err = llm.ErrUnavailable
	second = &valuesReader{Reader: &fake.Reader{Extraction: correctExtraction()}}
	s.uploader.WithSecondReader(second, "claude-test")
	e, err = s.uploader.Upload(context.Background(), testUser, Upload{Data: []byte(pdf), FileName: "befund.pdf"})
	if err != nil {
		t.Fatal(err)
	}
	if second.Calls() != 1 || e.FullText == "" {
		t.Errorf("stand-in: full reads %d, full text %q", second.Calls(), e.FullText)
	}
}

// Only users who agreed to the consent naming the second provider: the
// others keep Gemini alone, also when it is overloaded. Only a version that
// is a real date counts: PUT /me/consent takes any text, and "v3" or
// "2026-12-32" sort after "2026-12-12" as text.
func TestSecond_OnlyWithConsent(t *testing.T) {
	for _, tt := range []struct {
		version string
		calls   int
	}{
		{"", 0}, {"2026-12-09", 0}, {"2026-12-12", 1}, {"2027-01-05", 1},
		{"v3", 0}, {"2026-12-32", 0}, {"2027-02-30", 0}, {"20261212", 0}, {"2026-12-12a", 0},
	} {
		s := newSetup()
		s.reader.Extraction = correctExtraction()
		second := &fake.Reader{Extraction: correctExtraction()}
		s = withSecond(s, second)
		s.uploader.RequireConsent(func(_ context.Context, userID string) (string, error) {
			if userID != testUser {
				t.Errorf("consent asked for %s", userID)
			}
			return tt.version, nil
		}, "2026-12-12")
		e, err := s.uploader.Upload(context.Background(), testUser, Upload{Data: []byte(jpeg), FileName: "foto.jpg"})
		if err != nil {
			t.Fatalf("%q: %v", tt.version, err)
		}
		if second.Calls() != tt.calls {
			t.Errorf("consent %q: second model calls %d, want %d", tt.version, second.Calls(), tt.calls)
		}
		if tt.calls == 0 && e.Verification.CrossCheck != nil {
			t.Errorf("consent %q: cross-check without consent", tt.version)
		}
	}

	// Gemini overloaded and no consent: the error stays, nothing goes to
	// the second model.
	s := newSetup()
	s.reader.Err = llm.ErrUnavailable
	second := &fake.Reader{Extraction: correctExtraction()}
	s = withSecond(s, second)
	s.uploader.RequireConsent(func(context.Context, string) (string, error) { return "2026-12-09", nil }, "2026-12-12")
	if _, err := s.uploader.Upload(context.Background(), testUser, Upload{Data: []byte(pdf), FileName: "befund.pdf"}); !errors.Is(err, llm.ErrUnavailable) {
		t.Errorf("err = %v, want ErrUnavailable", err)
	}
	if second.Calls() != 0 {
		t.Error("no consent: the second model must not read")
	}

	// The lookup fails: no second model, the upload goes on.
	s = newSetup()
	second = &fake.Reader{Extraction: correctExtraction()}
	s = withSecond(s, second)
	s.uploader.RequireConsent(func(context.Context, string) (string, error) { return "", errors.New("db down") }, "2026-12-12")
	if _, err := s.uploader.Upload(context.Background(), testUser, Upload{Data: []byte(jpeg), FileName: "foto.jpg"}); err != nil {
		t.Fatal(err)
	}
	if second.Calls() != 0 {
		t.Error("lookup failed: the second model must not read")
	}
}

// The second model takes the letter for something else, a kind without these
// fields. Its values still count as those of the entry's kind: a value without a
// printed name would be dropped otherwise.
func TestSecond_AnotherKind(t *testing.T) {
	x := correctExtraction()
	x.Type = "doctor_letter"
	x.Facts = append(x.Facts, core.ExtractedFact{Value: "in 3 Monaten", Field: "next"})
	other := x
	other.Type = "other"
	s := newSetup()
	s.reader.Extraction = x
	s = withSecond(s, &fake.Reader{Extraction: other})
	e, err := s.uploader.Upload(context.Background(), testUser, Upload{Data: []byte(jpeg), FileName: "foto.jpg"})
	if err != nil {
		t.Fatal(err)
	}
	if c := e.Verification.CrossCheck; c == nil || !slices.Contains(c.Agreed, "facts.f3") || c.Extra != 0 {
		t.Errorf("crossCheck %+v, want f3 agreed", c)
	}
	if e.Type != "doctor_letter" {
		t.Errorf("type %q, want the one of the first model", e.Type)
	}

	// An answer outside the module is still no reading.
	other.Type = "kochrezept"
	s = newSetup()
	s.reader.Extraction = x
	s = withSecond(s, &fake.Reader{Extraction: other})
	if e, err = s.uploader.Upload(context.Background(), testUser, Upload{Data: []byte(jpeg), FileName: "foto.jpg"}); err != nil || e.Verification.CrossCheck != nil {
		t.Errorf("%v, crossCheck %+v, want none", err, e.Verification.CrossCheck)
	}
}

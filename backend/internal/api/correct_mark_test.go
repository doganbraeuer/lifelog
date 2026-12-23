package api

import (
	"context"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"lifelog/backend/internal/core"
	"lifelog/backend/internal/service"
)

// oneEntry is a store with one entry and the words read from its file.
type oneEntry struct {
	entry core.Entry
	words core.OCRResult
}

func (s *oneEntry) GetEntry(context.Context, string, string) (core.Entry, bool, error) {
	return s.entry, true, nil
}

func (s *oneEntry) GetOCR(context.Context, string, string) (core.OCRResult, bool, error) {
	return s.words, true, nil
}

func (s *oneEntry) SaveCorrection(_ context.Context, _ string, e core.Entry) (core.Entry, bool, error) {
	s.entry = e
	return e, true, nil
}

func (s *oneEntry) MarkReviewed(context.Context, string, string, time.Time) (core.Entry, bool, error) {
	return s.entry, true, nil
}

// PATCH with the real service: the lab's mark cannot be corrected, so it
// does not keep a corrected value unconfirmed, and a PDF whose only problem
// it was needs no review any more.
func TestCorrect_LabMark(t *testing.T) {
	tests := []struct {
		name        string
		row         string
		flag        *string // the mark the model read
		value       string
		status      string
		needsReview bool
	}{
		{"printed mark the model missed", "Kalium 5,4 H mmol/l 3,5 - 5,1", nil, "5,4", core.FieldCorrectedConfirmed, false},
		{"printed mark the model read", "Kalium 5,4 H mmol/l 3,5 - 5,1", ptr("H"), "5,4", core.FieldCorrectedConfirmed, false},
		{"mark that is not printed", "Kalium 5,4 mmol/l 3,5 - 5,1", ptr("H"), "5,4", core.FieldCorrectedConfirmed, false},
		{"value that is not in the row", "Kalium 5,4 H mmol/l 3,5 - 5,1", nil, "5,5", core.FieldCorrectedUnconfirmed, true},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			s := &oneEntry{entry: core.Entry{
				ID: correctionID, Module: "health", Type: "lab_report",
				Facts:       []core.Fact{{ID: "f1", Name: "Kalium", Value: "5,9", Unit: ptr("mmol/l"), Flag: tt.flag}},
				File:        core.File{MimeType: core.MimePDF},
				Corrections: []core.Correction{},
			}}
			s.words = core.OCRResult{Engine: "pdftotext 26.11.0", Pages: []core.OCRPage{{Number: 1, Source: core.SourcePDFText, Width: 595, Height: 842}}}
			for i, w := range strings.Fields(tt.row) {
				s.words.Words = append(s.words.Words, core.OCRWord{Text: w, Source: core.SourcePDFText, Page: 1,
					Box: core.Box{X: 0.1 * float64(i), W: 0.08, H: 0.02}})
			}
			s.entry.Verification = core.Verify(s.entry, s.words, time.Date(2026, 12, 23, 12, 0, 0, 0, time.UTC))

			router := NewRouter(withTestUser(Dependencies{DB: fakePinger{}, Corrector: service.NewCorrector(s)}))
			r := httptest.NewRequest(http.MethodPatch, "/api/v1/entries/"+correctionID,
				strings.NewReader(`{"facts": [{"id": "f1", "value": "`+tt.value+`"}]}`))
			r.Header.Set("Content-Type", "application/json")
			rec := httptest.NewRecorder()
			router.ServeHTTP(rec, authorized(r))
			if rec.Code != http.StatusOK {
				t.Fatalf("status %d: %s", rec.Code, rec.Body)
			}
			var got struct {
				Verification struct {
					Fields []struct{ Field, Status string }
				}
				NeedsReview bool
			}
			if err := json.Unmarshal(rec.Body.Bytes(), &got); err != nil {
				t.Fatal(err)
			}
			if f := got.Verification.Fields; len(f) != 1 || f[0].Field != "facts.f1" || f[0].Status != tt.status {
				t.Errorf("fields = %+v, want facts.f1 %s", f, tt.status)
			}
			if got.NeedsReview != tt.needsReview {
				t.Errorf("needsReview = %v, want %v", got.NeedsReview, tt.needsReview)
			}
		})
	}
}

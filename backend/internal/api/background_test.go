package api

import (
	"context"
	"errors"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"lifelog/backend/internal/core"
)

// Uploads in the background, retry and review over HTTP (docs/API.md 3.1,
// 3.5, 3.30, 3.31).

// processingEntry is fullEntry in its processing form.
func processingEntry() core.Entry {
	e := fullEntry()
	e.Type, e.DocumentDate, e.Issuer, e.FullText, e.Facts = "", nil, nil, "", []core.Fact{}
	e.Verification = core.Unchecked(core.ReasonNotRun)
	e.Status = core.EntryProcessing
	return e
}

// The form field mode: wait (or none) is synchronous, background goes to
// the service as Background, for files and texts.
func TestUpload_Mode(t *testing.T) {
	for _, c := range []struct {
		mode       string
		background bool
	}{{"", false}, {"wait", false}, {"background", true}} {
		t.Run("file "+c.mode, func(t *testing.T) {
			u := &fakeUploader{entry: fullEntry()}
			fields := map[string]string{}
			if c.mode != "" {
				fields["mode"] = c.mode
			}
			rec := upload(t, u, form(t, map[string][]byte{"befund.pdf": []byte("%PDF-1.7")}, fields))
			if rec.Code != http.StatusCreated || u.upload == nil || u.upload.Background != c.background {
				t.Errorf("status %d, upload %+v; want 201 with Background %v", rec.Code, u.upload, c.background)
			}
		})
		t.Run("text "+c.mode, func(t *testing.T) {
			u := &fakeUploader{entry: fullEntry()}
			pairs := [][2]string{{"text", "Blutdruck 130 zu 85"}}
			if c.mode != "" {
				pairs = append(pairs, [2]string{"mode", c.mode})
			}
			rec := upload(t, u, textForm(t, pairs...))
			if rec.Code != http.StatusCreated || u.textUpload == nil || u.textUpload.Background != c.background {
				t.Errorf("status %d, upload %+v; want 201 with Background %v", rec.Code, u.textUpload, c.background)
			}
		})
	}
}

// An unknown mode is 400 INVALID_REQUEST with details.field mode, before
// anything else.
func TestUpload_UnknownMode(t *testing.T) {
	for _, mode := range []string{"later", "BACKGROUND", "async"} {
		u := &fakeUploader{entry: fullEntry()}
		rec := upload(t, u, form(t, map[string][]byte{"befund.pdf": []byte("%PDF-1.7")}, map[string]string{"mode": mode}))
		a := checkError(t, rec, http.StatusBadRequest, CodeInvalidRequest)
		if a.Error.Details["field"] != "mode" || a.Error.Message == "" {
			t.Errorf("mode %q: %+v", mode, a.Error)
		}
		if u.upload != nil || u.textUpload != nil {
			t.Errorf("mode %q: the service was called", mode)
		}
	}
}

// Accepted: 202 Accepted with Location and the full entry in its processing
// form, exactly the fields of the example in API.md 3.1.
func TestUpload_Accepted(t *testing.T) {
	u := &fakeUploader{entry: processingEntry()}
	rec := upload(t, u, form(t, map[string][]byte{"befund.pdf": []byte("%PDF-1.7")}, map[string]string{"mode": "background"}))
	if rec.Code != http.StatusAccepted {
		t.Fatalf("status %d, want 202: %s", rec.Code, rec.Body)
	}
	if loc := rec.Header().Get("Location"); loc != "/api/v1/entries/"+testID {
		t.Errorf("Location = %q", loc)
	}
	want := `{"id":"6727a1f3c2b4e5d6f7a8b9c0","module":"health","type":null,"documentDate":null,"documentDateSource":"document",` +
		`"importedAt":"2026-11-03T18:42:07Z","issuer":null,"fullText":"","facts":[],` +
		`"file":{"id":"6727a1f3c2b4e5d6f7a8b9c1","fileName":"befund.pdf","mimeType":"application/pdf","size":184320,"sha256":"` + strings.Repeat("ab", 32) + `"},` +
		`"corrections":[],"verification":{"status":"unchecked","reason":"not_run","source":null,"engine":null,"checkedAt":null,` +
		`"confirmed":0,"corrected":0,"total":0,"matchPercent":null,"fields":[]},` +
		`"status":"processing","error":null,"needsReview":false,"reviewReasons":[],"reviewedAt":null}`
	if got := strings.TrimSpace(rec.Body.String()); got != want {
		t.Errorf("body =\n%s\nwant\n%s", got, want)
	}
}

type fakeRetrier struct {
	entry  core.Entry
	err    error
	called bool
	// discard is discardCorrections of the last call.
	discard bool
}

func (f *fakeRetrier) Retry(_ context.Context, _, _ string, discardCorrections bool) (core.Entry, error) {
	f.called, f.discard = true, discardCorrections
	return f.entry, f.err
}

type fakeReviewer struct {
	entry  core.Entry
	err    error
	called bool
}

func (f *fakeReviewer) Review(_ context.Context, _, _ string) (core.Entry, error) {
	f.called = true
	return f.entry, f.err
}

func serveEntry(t *testing.T, deps Dependencies, r *http.Request) *httptest.ResponseRecorder {
	t.Helper()
	deps.DB = fakePinger{}
	rec := httptest.NewRecorder()
	NewRouter(withTestUser(deps)).ServeHTTP(rec, authorized(r))
	return rec
}

func TestRetry_Responses(t *testing.T) {
	path := "/api/v1/entries/" + testID + "/retry"
	ok := &fakeRetrier{entry: processingEntry()}
	rec := serveEntry(t, Dependencies{Retrier: ok}, httptest.NewRequest(http.MethodPost, path, nil))
	if rec.Code != http.StatusAccepted || !strings.Contains(rec.Body.String(), `"status":"processing","error":null`) {
		t.Errorf("success: %d %s", rec.Code, rec.Body)
	}

	for _, c := range []struct {
		name   string
		err    error
		status int
		code   string
		detail string
	}{
		{"not found", core.ErrEntryNotFound, 404, CodeEntryNotFound, ""},
		{"processing", &core.EntryNotFailedError{Status: core.EntryProcessing}, 409, CodeEntryNotFailed, "processing"},
		{"limit", &core.LimitReachedError{Limit: core.LimitUploads}, 429, "LIMIT_REACHED", ""},
		{"database", errors.New("connection lost"), 500, CodeInternalError, ""},
	} {
		t.Run(c.name, func(t *testing.T) {
			rec := serveEntry(t, Dependencies{Retrier: &fakeRetrier{err: c.err}}, httptest.NewRequest(http.MethodPost, path, nil))
			a := checkError(t, rec, c.status, c.code)
			if c.detail != "" && a.Error.Details["status"] != c.detail {
				t.Errorf("details = %v, want status %s", a.Error.Details, c.detail)
			}
			if c.code == CodeEntryNotFailed && a.Error.Message != "Dieser Eintrag muss nicht erneut verarbeitet werden." {
				t.Errorf("message = %q", a.Error.Message)
			}
		})
	}

	f := &fakeRetrier{}
	checkError(t, serveEntry(t, Dependencies{Retrier: f}, httptest.NewRequest(http.MethodPost, "/api/v1/entries/abc/retry", nil)),
		http.StatusBadRequest, CodeInvalidID)
	if f.called {
		t.Error("the service was called for an invalid ID")
	}
}

// The body of a retry (API.md 3.30): none, {} or discardCorrections.
func TestRetry_Body(t *testing.T) {
	path := "/api/v1/entries/" + testID + "/retry"
	for body, discard := range map[string]bool{
		"": false, "  \n": false, "{}": false, `{"discardCorrections": false}`: false,
		`{"discardCorrections": true}`: true, ` { "discardCorrections" : true } `: true,
	} {
		f := &fakeRetrier{entry: processingEntry()}
		rec := serveEntry(t, Dependencies{Retrier: f}, httptest.NewRequest(http.MethodPost, path, strings.NewReader(body)))
		if rec.Code != http.StatusAccepted || !f.called || f.discard != discard {
			t.Errorf("body %q: status %d, called %v, discard %v; want 202 and %v", body, rec.Code, f.called, f.discard, discard)
		}
	}
	for _, c := range []struct {
		body, field string
		reason      core.FieldReason
	}{
		{"[]", "", ""},
		{"null", "", ""},
		{"true", "", ""},
		{"{", "", ""},
		{`{"discardCorrections": true} {}`, "", ""},
		{`{"discardCorrection": true}`, "discardCorrection", core.FieldReasonUnknownField},
		{`{"discardCorrections": true, "force": true}`, "force", core.FieldReasonUnknownField},
		{`{"discardCorrections": "true"}`, "discardCorrections", core.FieldReasonWrongType},
		{`{"discardCorrections": 1}`, "discardCorrections", core.FieldReasonWrongType},
		{`{"discardCorrections": null}`, "discardCorrections", core.FieldReasonWrongType},
		{strings.Repeat(" ", maxReviewBody+1), "", ""},
	} {
		f := &fakeRetrier{}
		a := checkError(t, serveEntry(t, Dependencies{Retrier: f}, httptest.NewRequest(http.MethodPost, path, strings.NewReader(c.body))),
			http.StatusBadRequest, CodeInvalidRequest)
		field, _ := a.Error.Details["field"].(string)
		reason, _ := a.Error.Details["reason"].(string)
		if f.called || field != c.field || reason != string(c.reason) || a.Error.Message == "" {
			t.Errorf("body %.40q: called %v, error %+v; want field %q, reason %q", c.body, f.called, a.Error, c.field, c.reason)
		}
	}
}

// Corrections would be lost: 409 with their number, and the German question for
// an app that does not know the code.
func TestRetry_HasCorrections(t *testing.T) {
	f := &fakeRetrier{err: &core.EntryHasCorrectionsError{Count: 3}}
	a := checkError(t, serveEntry(t, Dependencies{Retrier: f}, httptest.NewRequest(http.MethodPost, "/api/v1/entries/"+testID+"/retry", nil)),
		http.StatusConflict, CodeEntryHasCorrections)
	if a.Error.Details["count"] != 3.0 || a.Error.Message != "Beim erneuten Lesen gehen deine Korrekturen verloren." {
		t.Errorf("error = %+v", a.Error)
	}
}

// A ready entry whose new reading failed shows its values and why.
func TestGetEntry_ReadyWithError(t *testing.T) {
	e := fullEntry()
	e.Error = &core.EntryErrorModelUnavailable
	got := entryToJSON(e)
	if got.Status != "ready" || got.Error == nil || got.Error.Code != "MODEL_UNAVAILABLE" || len(got.Facts) != len(e.Facts) || got.Type == nil {
		t.Errorf("entry = %+v", got)
	}
}

func TestReview_Body(t *testing.T) {
	reviewed := fullEntry()
	at := time.Date(2026, 12, 3, 9, 30, 0, 0, time.UTC)
	reviewed.ReviewedAt = &at
	path := "/api/v1/entries/" + testID + "/review"
	for _, body := range []string{"", "  \n", "{}", " { } "} {
		f := &fakeReviewer{entry: reviewed}
		rec := serveEntry(t, Dependencies{Reviewer: f}, httptest.NewRequest(http.MethodPut, path, strings.NewReader(body)))
		if rec.Code != http.StatusOK || !strings.HasSuffix(strings.TrimSpace(rec.Body.String()), `"needsReview":false,"reviewReasons":[],"reviewedAt":"2026-12-03T09:30:00Z"}`) {
			t.Errorf("body %q: %d %s", body, rec.Code, rec.Body)
		}
	}
	for _, body := range []string{"null", "[]", `{"reviewed": true}`, "abc", `"x"`, "{" + strings.Repeat(" ", 2000) + "}"} {
		f := &fakeReviewer{entry: reviewed}
		rec := serveEntry(t, Dependencies{Reviewer: f}, httptest.NewRequest(http.MethodPut, path, strings.NewReader(body)))
		checkError(t, rec, http.StatusBadRequest, CodeInvalidRequest)
		if f.called {
			t.Errorf("body %q: the service was called", body)
		}
	}
	f := &fakeReviewer{}
	checkError(t, serveEntry(t, Dependencies{Reviewer: f}, httptest.NewRequest(http.MethodPut, "/api/v1/entries/abc/review", nil)),
		http.StatusBadRequest, CodeInvalidID)
	if f.called {
		t.Error("the service was called for an invalid ID")
	}
}

func TestReview_Errors(t *testing.T) {
	path := "/api/v1/entries/" + testID + "/review"
	for _, c := range []struct {
		name, code, message, detail string
		err                         error
		status                      int
	}{
		{"processing", CodeEntryNotReady, "Dieser Eintrag wird noch verarbeitet.", "processing", &core.EntryNotReadyError{Status: core.EntryProcessing}, 409},
		{"failed", CodeEntryNotReady, "Dieser Eintrag konnte nicht verarbeitet werden.", "failed", &core.EntryNotReadyError{Status: core.EntryFailed}, 409},
		{"not found", CodeEntryNotFound, "Diesen Eintrag gibt es nicht.", "", core.ErrEntryNotFound, 404},
		{"database", CodeInternalError, core.EntryErrorInternal.Message, "", errors.New("connection lost"), 500},
	} {
		t.Run(c.name, func(t *testing.T) {
			rec := serveEntry(t, Dependencies{Reviewer: &fakeReviewer{err: c.err}}, httptest.NewRequest(http.MethodPut, path, nil))
			a := checkError(t, rec, c.status, c.code)
			if a.Error.Message != c.message || (c.detail != "" && a.Error.Details["status"] != c.detail) {
				t.Errorf("error = %+v", a.Error)
			}
		})
	}
}

// PATCH on an entry that is not ready: 409 ENTRY_NOT_READY with the status.
func TestCorrect_NotReady(t *testing.T) {
	for _, status := range []core.EntryStatus{core.EntryProcessing, core.EntryFailed} {
		c := &fakeCorrector{err: &core.EntryNotReadyError{Status: status}}
		rec := correct(t, c, correctionID, `{"issuer": "Labor Neu"}`)
		a := checkError(t, rec, http.StatusConflict, CodeEntryNotReady)
		if a.Error.Details["status"] != string(status) {
			t.Errorf("%s: details = %v", status, a.Error.Details)
		}
	}
}

// End to end with the real services and two users: A uploads in the
// background; correcting and reviewing answer 409 until the entry is read,
// retry only for a failed entry; B never reaches A's entry.
func TestBackground_EndToEnd(t *testing.T) {
	s := newTwoUsers(t)
	rec := s.do(textForm(t, [2]string{"text", bgText}, [2]string{"mode", "background"}), testToken)
	if rec.Code != http.StatusAccepted {
		t.Fatalf("background upload: %d %s", rec.Code, rec.Body)
	}
	var id string
	for k, e := range s.data.entries {
		if e.Status == core.EntryProcessing {
			id = k
		}
	}
	if id == "" || !strings.Contains(rec.Body.String(), `"id":"`+id+`"`) {
		t.Fatalf("no processing entry stored: %s", rec.Body)
	}
	if loc := rec.Header().Get("Location"); loc != "/api/v1/entries/"+id {
		t.Errorf("Location = %q", loc)
	}

	// The same text again: a duplicate that names the status.
	dup := checkError(t, s.do(textForm(t, [2]string{"text", bgText}, [2]string{"mode", "background"}), testToken),
		http.StatusConflict, CodeDuplicate)
	if dup.Error.Details["status"] != "processing" || dup.Error.Details["entryId"] != id {
		t.Errorf("duplicate details = %v", dup.Error.Details)
	}

	a := checkError(t, s.do(jsonRequest(http.MethodPatch, "/api/v1/entries/"+id, `{"issuer": "X"}`), testToken),
		http.StatusConflict, CodeEntryNotReady)
	if a.Error.Details["status"] != "processing" {
		t.Errorf("PATCH details = %v", a.Error.Details)
	}
	checkError(t, s.do(jsonRequest(http.MethodPut, "/api/v1/entries/"+id+"/review", ""), testToken), http.StatusConflict, CodeEntryNotReady)
	checkError(t, s.do(jsonRequest(http.MethodPost, "/api/v1/entries/"+id+"/retry", ""), testToken), http.StatusConflict, CodeEntryNotFailed)
	if rec := s.do(jsonRequest(http.MethodGet, "/api/v1/entries/"+id+"/file", ""), testToken); rec.Code != http.StatusOK {
		t.Errorf("file of a processing entry: %d", rec.Code)
	}

	// The worker failed it: retry puts it back.
	s.data.mu.Lock()
	e := s.data.entries[id]
	ee := core.EntryErrorModelUnavailable
	e.Status, e.Error = core.EntryFailed, &ee
	s.data.entries[id] = e
	s.data.mu.Unlock()
	checkError(t, s.do(jsonRequest(http.MethodPost, "/api/v1/entries/"+id+"/retry", ""), tokenB), http.StatusNotFound, CodeEntryNotFound)
	rec = s.do(jsonRequest(http.MethodPost, "/api/v1/entries/"+id+"/retry", ""), testToken)
	if rec.Code != http.StatusAccepted || !strings.Contains(rec.Body.String(), `"status":"processing","error":null`) {
		t.Errorf("retry: %d %s", rec.Code, rec.Body)
	}

	// Read: review works and stays.
	readyID := s.uploadAsA(t)
	checkError(t, s.do(jsonRequest(http.MethodPut, "/api/v1/entries/"+readyID+"/review", "{}"), tokenB), http.StatusNotFound, CodeEntryNotFound)
	first := s.do(jsonRequest(http.MethodPut, "/api/v1/entries/"+readyID+"/review", "{}"), testToken)
	if first.Code != http.StatusOK || !strings.Contains(first.Body.String(), `"needsReview":false,"reviewReasons":[],"reviewedAt":"`) {
		t.Errorf("review: %d %s", first.Code, first.Body)
	}
	second := s.do(jsonRequest(http.MethodPut, "/api/v1/entries/"+readyID+"/review", ""), testToken)
	if second.Code != http.StatusOK || second.Body.String() != first.Body.String() {
		t.Errorf("second review changed the answer:\n%s\n%s", first.Body, second.Body)
	}
}

// bgText is A's note uploaded in the background (synthetic).
const bgText = "Notiz: Blutdruck 130 zu 85, Puls 72"

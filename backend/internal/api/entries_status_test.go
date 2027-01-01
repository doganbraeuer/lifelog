package api

import (
	"encoding/json"
	"net/http"
	"slices"
	"strings"
	"testing"
	"time"

	"lifelog/backend/internal/core"
)

// Processing status and review in the timeline and the full entry
// (docs/API.md, section 2 and 3.2, proposal of 2026-12-02).

// timelineSet: two ready entries and three that are not ready.
func timelineSet() []core.EntrySummary {
	reviewed := time.Date(2026, 12, 3, 9, 0, 0, 0, time.UTC)
	ready := summary("aaaaaaaaaaaaaaaaaaaaaaaa", "2026-10-14", 10)
	ready.FileName, ready.NeedsReview = "befund.pdf", true
	old := summary("bbbbbbbbbbbbbbbbbbbbbbbb", "2026-09-02", 20)
	old.FileName, old.ReviewedAt = "brief.pdf", &reviewed
	notReady := func(id string, status core.EntryStatus, importMinute int, e *core.EntryError) core.EntrySummary {
		return core.EntrySummary{ID: id, Module: "health", FileName: id[:1] + ".jpg", Status: status, Error: e,
			ImportedAt: time.Date(2026, 11, 3, 18, importMinute, 7, 0, time.UTC)}
	}
	return []core.EntrySummary{
		ready, old,
		notReady("cccccccccccccccccccccccc", core.EntryProcessing, 50, nil),
		notReady("dddddddddddddddddddddddd", core.EntryFailed, 55, &core.EntryErrorUnreadable),
		notReady("eeeeeeeeeeeeeeeeeeeeeeee", core.EntryProcessing, 5, nil),
	}
}

type listResponse struct {
	Entries []map[string]any `json:"entries"`
	Count   int              `json:"count"`
}

func decodeList(t *testing.T, body []byte) listResponse {
	t.Helper()
	var a listResponse
	if err := json.Unmarshal(body, &a); err != nil {
		t.Fatal(err)
	}
	return a
}

func firstLetters(entries []map[string]any) []string {
	var out []string
	for _, e := range entries {
		out = append(out, e["id"].(string)[:1])
	}
	return out
}

// Without status (and with status=ready) the list is as before: only ready
// entries; the store is asked for ready ones.
func TestList_StatusReadyIsTheDefault(t *testing.T) {
	for _, query := range []string{"", "?status=ready"} {
		t.Run(query, func(t *testing.T) {
			s := &fakeStore{list: timelineSet()}
			rec := list(t, s, query)
			if rec.Code != http.StatusOK {
				t.Fatalf("status %d: %s", rec.Code, rec.Body)
			}
			if s.askedStatus != core.ListReady {
				t.Errorf("store asked for %q, want ready", s.askedStatus)
			}
			a := decodeList(t, rec.Body.Bytes())
			if a.Count != 2 || !slices.Equal(firstLetters(a.Entries), []string{"a", "b"}) {
				t.Errorf("entries %v, count %d; want [a b], 2", firstLetters(a.Entries), a.Count)
			}
		})
	}
}

// status=all: the entries that are not ready come first, newest import
// first, whatever sort and order; then the ready ones as before. count
// counts all of them.
func TestList_StatusAll(t *testing.T) {
	for _, c := range []struct {
		query string
		want  []string
	}{
		{"?status=all", []string{"d", "c", "e", "a", "b"}},
		{"?status=all&order=asc", []string{"d", "c", "e", "b", "a"}},
		{"?status=all&sort=importedAt", []string{"d", "c", "e", "b", "a"}},
	} {
		t.Run(c.query, func(t *testing.T) {
			s := &fakeStore{list: timelineSet()}
			rec := list(t, s, c.query)
			if rec.Code != http.StatusOK {
				t.Fatalf("status %d: %s", rec.Code, rec.Body)
			}
			if s.askedStatus != core.ListAll {
				t.Errorf("store asked for %q, want all", s.askedStatus)
			}
			a := decodeList(t, rec.Body.Bytes())
			if a.Count != 5 || !slices.Equal(firstLetters(a.Entries), c.want) {
				t.Errorf("entries %v, count %d; want %v, 5", firstLetters(a.Entries), a.Count, c.want)
			}
		})
	}
}

// The short form carries fileName, status, error, needsReview and
// reviewedAt; type is null while the entry is not read.
func TestList_ShortFormWithStatus(t *testing.T) {
	rec := list(t, &fakeStore{list: timelineSet()}, "?status=all")
	body := rec.Body.String()
	for _, want := range []string{
		// processing: exactly as the example in API.md section 2
		`{"id":"cccccccccccccccccccccccc","module":"health","type":null,"documentDate":null,"documentDateSource":"document",` +
			`"importedAt":"2026-11-03T18:50:07Z","issuer":null,"fileName":"c.jpg","status":"processing","error":null,` +
			`"needsReview":false,"reviewedAt":null}`,
		`"status":"failed","error":{"code":"UNREADABLE","message":"Darauf ist kein lesbares Dokument zu erkennen. Versuche es mit einem schärferen Foto."}`,
		`"type":"lab_report","documentDate":"2026-10-14"`,
		`"fileName":"befund.pdf","status":"ready","error":null,"needsReview":true,"reviewedAt":null}`,
		`"fileName":"brief.pdf","status":"ready","error":null,"needsReview":false,"reviewedAt":"2026-12-03T09:00:00Z"}`,
	} {
		if !strings.Contains(body, want) {
			t.Errorf("response misses\n%s\nin\n%s", want, body)
		}
	}
}

// The full entry carries status, error, needsReview (computed on read) and
// reviewedAt; a processing entry has type null.
func TestEntry_StatusFields(t *testing.T) {
	s := storeWithEntry()
	e := s.entries[testID]
	e.Status = ""
	s.entries[testID] = e
	rec := get(t, s, "/api/v1/entries/"+testID)
	// fullEntry has no verification: unchecked/not_run, so it needs a review.
	if !strings.HasSuffix(strings.TrimSpace(rec.Body.String()), `"status":"ready","error":null,"needsReview":true,`+
		`"reviewReasons":[{"reason":"not_checked","field":null}],"reviewedAt":null}`) {
		t.Errorf("ready entry: %s", rec.Body)
	}

	p := fullEntry()
	p.Type, p.DocumentDate, p.Issuer, p.FullText, p.Facts = "", nil, nil, "", nil
	p.Verification = core.Unchecked(core.ReasonNotRun)
	p.Status = core.EntryProcessing
	s.entries[testID] = p
	rec = get(t, s, "/api/v1/entries/"+testID)
	if rec.Code != http.StatusOK {
		t.Fatalf("processing entry: %d %s", rec.Code, rec.Body)
	}
	body := rec.Body.String()
	for _, want := range []string{`"type":null`, `"fullText":""`, `"facts":[]`, `"fileName":"befund.pdf"`,
		`"status":"unchecked","reason":"not_run"`, `"status":"processing","error":null,"needsReview":false,"reviewReasons":[],"reviewedAt":null}`} {
		if !strings.Contains(body, want) {
			t.Errorf("processing entry misses %s: %s", want, body)
		}
	}
}

// reviewReasons names what to check: a value OCR found but the second model
// read differently was only needsReview true before. The key field is null
// for a reason that is about the whole entry; the short form has no reasons.
func TestEntry_ReviewReasons(t *testing.T) {
	s := storeWithEntry()
	e := s.entries[testID]
	e.Status, e.File.MimeType = core.EntryReady, core.MimeJPEG
	e.Verification = core.Verification{Status: core.VerificationChecked, Source: core.SourceOCR, Confirmed: 2, Total: 2,
		CrossCheck: &core.CrossCheck{Agreed: []string{"issuer"}, Extra: 1},
		Fields: []core.FieldCheck{
			{Field: "issuer", Status: core.FieldConfirmed, Source: core.SourceOCR},
			{Field: "facts.f1", Status: core.FieldConfirmed, Source: core.SourceOCR},
		}}
	s.entries[testID] = e
	body := get(t, s, "/api/v1/entries/"+testID).Body.String()
	want := `"needsReview":true,"reviewReasons":[{"reason":"read_differently","field":"facts.f1"},` +
		`{"reason":"more_values","field":null}],"reviewedAt":null}`
	if !strings.Contains(body, want) {
		t.Errorf("response misses\n%s\nin\n%s", want, body)
	}

	short := list(t, &fakeStore{list: timelineSet()}, "?status=all").Body.String()
	if strings.Contains(short, "reviewReasons") {
		t.Errorf("reviewReasons in the short form: %s", short)
	}
}

// The upload answers with the same code and message a failed entry
// carries: one source for both ways.
func TestUploadCodesAreTheEntryErrorCodes(t *testing.T) {
	for code, e := range map[string]core.EntryError{
		CodeUnreadable:       core.EntryErrorUnreadable,
		CodeExtractionFailed: core.EntryErrorExtractionFailed,
		CodeModelUnavailable: core.EntryErrorModelUnavailable,
		CodeInternalError:    core.EntryErrorInternal,
	} {
		if code != e.Code {
			t.Errorf("api code %q, core code %q", code, e.Code)
		}
	}
}

// type: only read entries of these types, also with status=all. An empty type
// is no filter, like the other parameters.
func TestList_Type(t *testing.T) {
	set := timelineSet() // a and b are read, c, d and e are not
	set[1].Type = "prescription"
	for _, c := range []struct {
		query string
		want  []string
	}{
		{"?type=", []string{"a", "b"}},
		{"?type=lab_report", []string{"a"}},
		{"?type=prescription,lab_report", []string{"a", "b"}},
		{"?type=other", nil},
		{"?type=lab_report&status=all", []string{"a"}},
		{"?type=prescription,lab_report&status=all&order=asc", []string{"b", "a"}},
	} {
		t.Run(c.query, func(t *testing.T) {
			rec := list(t, &fakeStore{list: set}, c.query)
			if rec.Code != http.StatusOK {
				t.Fatalf("status %d: %s", rec.Code, rec.Body)
			}
			a := decodeList(t, rec.Body.Bytes())
			if a.Count != len(c.want) || !slices.Equal(firstLetters(a.Entries), c.want) {
				t.Errorf("entries %v, count %d; want %v", firstLetters(a.Entries), a.Count, c.want)
			}
		})
	}
	if body := list(t, &fakeStore{list: set}, "?type=other").Body.String(); !strings.Contains(body, `"entries":[]`) {
		t.Errorf("no hit must be an empty list: %s", body)
	}
}

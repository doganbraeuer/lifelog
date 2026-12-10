package api

import (
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"lifelog/backend/internal/core"
)

func seriesEntry(id, date, value, unit string) core.Entry {
	u := unit
	return core.Entry{
		ID: id, Module: "health", Type: "lab_report", DocumentDate: &date,
		ImportedAt: time.Date(2026, 12, 1, 10, 0, 0, 0, time.UTC), Status: core.EntryReady,
		Facts: []core.Fact{{ID: "f1", Name: "Hb", Value: value, Unit: &u}},
		Verification: core.Verification{Status: core.VerificationChecked,
			Fields: []core.FieldCheck{{Field: "facts.f1", Status: core.FieldConfirmed}}},
	}
}

func getSeries(t *testing.T, s *fakeStore, query string) *httptest.ResponseRecorder {
	t.Helper()
	router := NewRouter(withTestUser(Dependencies{DB: fakePinger{}, Entries: s}))
	rec := httptest.NewRecorder()
	router.ServeHTTP(rec, authorized(httptest.NewRequest(http.MethodGet, "/api/v1/series"+query, nil)))
	return rec
}

// Exactly the form of API.md 3.32: printed texts, numbers in the unit of
// the series, null where there is nothing.
func TestSeries_Response(t *testing.T) {
	s := &fakeStore{entries: map[string]core.Entry{
		"a": seriesEntry("6727a1f3c2b4e5d6f7a8b9c0", "2026-01-20", "142", "g/l"),
		"b": seriesEntry("6750a1b2c3d4e5f6a7b8c9d0", "2026-10-28", "14,0", "g/dl"),
	}}
	rec := getSeries(t, s, "")
	if rec.Code != http.StatusOK {
		t.Fatalf("status %d: %s", rec.Code, rec.Body)
	}
	want := `{"series":[{"key":"=haemoglobin|g/dl","name":"Hb","unit":"g/dl","points":[` +
		`{"entryId":"6727a1f3c2b4e5d6f7a8b9c0","factId":"f1","date":"2026-01-20","value":"142","unit":"g/l","reference":null,"flag":null,"number":14.2,"number2":null,"low":null,"high":null,"converted":true,"issuer":null},` +
		`{"entryId":"6750a1b2c3d4e5f6a7b8c9d0","factId":"f1","date":"2026-10-28","value":"14,0","unit":"g/dl","reference":null,"flag":null,"number":14,"number2":null,"low":null,"high":null,"converted":false,"issuer":null}]}]}`
	if got := strings.TrimSpace(rec.Body.String()); got != want {
		t.Errorf("body\n%s\nwant\n%s", got, want)
	}
	if s.askedModule != "health" {
		t.Errorf("module %q", s.askedModule)
	}
}

func TestSeries_EmptyAndUnknownModule(t *testing.T) {
	rec := getSeries(t, &fakeStore{}, "?module=health")
	if rec.Code != http.StatusOK || strings.TrimSpace(rec.Body.String()) != `{"series":[]}` {
		t.Errorf("empty: %d %s", rec.Code, rec.Body)
	}
	rec = getSeries(t, &fakeStore{}, "?module=sport")
	if rec.Code != http.StatusBadRequest || !strings.Contains(rec.Body.String(), `"code":"INVALID_PARAMETER"`) {
		t.Errorf("unknown module: %d %s", rec.Code, rec.Body)
	}
}

package api

import (
	"context"
	"errors"
	"fmt"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"lifelog/backend/internal/core"
	"lifelog/backend/internal/llm"
)

type fakeAsker struct {
	answer           core.Answer
	err              error
	question, module string
	lang             string
	called           bool
}

func (a *fakeAsker) Ask(ctx context.Context, _ string, question, module string) (core.Answer, error) {
	a.called, a.question, a.module = true, question, module
	a.lang = core.LanguageOf(ctx)
	return a.answer, a.err
}

func ask(t *testing.T, a *fakeAsker, body string) *httptest.ResponseRecorder {
	t.Helper()
	router := NewRouter(withTestUser(Dependencies{DB: fakePinger{}, Asker: a}))
	r := httptest.NewRequest(http.MethodPost, "/api/v1/questions", strings.NewReader(body))
	r.Header.Set("Content-Type", "application/json")
	rec := httptest.NewRecorder()
	router.ServeHTTP(rec, authorized(r))
	return rec
}

func TestQuestions_Hit(t *testing.T) {
	p := func(s string) *string { return &s }
	a := &fakeAsker{answer: core.Answer{
		Text: "Im Laborbefund steht Hämoglobin 14,2 g/dl [1].", Found: true,
		Sources: []core.Source{{Number: 1, EntryID: "6727a1f3c2b4e5d6f7a8b9c0", Module: "health",
			Type: "lab_report", Issuer: p("Labor Muster GmbH, Salzburg"), DocumentDate: p("2026-10-14"),
			Excerpt: "Hämoglobin 14,2 g/dl (Ref. 13,5-17,5)"}},
	}}
	rec := ask(t, a, `{"question": "Welchen Hämoglobinwert hatte ich im Oktober?", "module": "health"}`)

	if rec.Code != http.StatusOK {
		t.Fatalf("status = %d, body %s", rec.Code, rec.Body)
	}
	if a.question != "Welchen Hämoglobinwert hatte ich im Oktober?" || a.module != "health" {
		t.Errorf("to the service: %q / %q", a.question, a.module)
	}
	// Exactly the form from API.md 3.6.
	want := `{"answer":"Im Laborbefund steht Hämoglobin 14,2 g/dl [1].","found":true,"sources":[` +
		`{"number":1,"entryId":"6727a1f3c2b4e5d6f7a8b9c0","module":"health","type":"lab_report",` +
		`"issuer":"Labor Muster GmbH, Salzburg","documentDate":"2026-10-14","excerpt":"Hämoglobin 14,2 g/dl (Ref. 13,5-17,5)"}]}`
	if got := strings.TrimSpace(rec.Body.String()); got != want {
		t.Errorf("body =\n%s\nwant\n%s", got, want)
	}
}

// The router puts the language of Accept-Language into the context of the
// request; without the header the service gets German (older APKs).
func TestQuestions_Language(t *testing.T) {
	router := func(a *fakeAsker) http.Handler {
		return NewRouter(withTestUser(Dependencies{DB: fakePinger{}, Asker: a}))
	}
	for header, want := range map[string]string{"": "de", "en-GB,en;q=0.9": "en", "de-AT": "de", "fr": "en"} {
		a := &fakeAsker{answer: core.NoHit(want)}
		r := httptest.NewRequest(http.MethodPost, "/api/v1/questions", strings.NewReader(`{"question": "Hb?"}`))
		r.Header.Set("Content-Type", "application/json")
		if header != "" {
			r.Header.Set("Accept-Language", header)
		}
		rec := httptest.NewRecorder()
		router(a).ServeHTTP(rec, authorized(r))
		if rec.Code != http.StatusOK || a.lang != want {
			t.Errorf("%q: status %d, service got %q, want %q", header, rec.Code, a.lang, want)
		}
	}
}

func TestQuestions_NoHitIsEmptyList(t *testing.T) {
	// The app sends no module; that is allowed (default health).
	a := &fakeAsker{answer: core.Answer{Text: core.NotFoundText("de"), Sources: nil}}
	rec := ask(t, a, `{"question": "Wie wird das Wetter?"}`)

	want := `{"answer":"Dazu finde ich nichts in deinen Dokumenten.","found":false,"sources":[]}`
	if got := strings.TrimSpace(rec.Body.String()); rec.Code != 200 || got != want {
		t.Errorf("%d %s", rec.Code, got)
	}
	if a.module != "" {
		t.Errorf("module = %q, empty means default (the service decides)", a.module)
	}
}

func TestQuestions_InvalidJSON(t *testing.T) {
	for _, body := range []string{
		``, `kein json`, `{"question": 42}`, `{"qustion": "Tippfehler"}`,
		`{"question": "a"} {"question": "b"}`, `["question"]`,
	} {
		t.Run(body, func(t *testing.T) {
			a := &fakeAsker{}
			checkError(t, ask(t, a, body), 400, CodeInvalidRequest)
			if a.called {
				t.Error("service called for invalid JSON")
			}
		})
	}
}

func TestQuestions_BodyTooLarge(t *testing.T) {
	a := &fakeAsker{}
	body := `{"question": "` + strings.Repeat("a", maxQuestionBody) + `"}`
	checkError(t, ask(t, a, body), 400, CodeInvalidRequest)
}

func TestQuestions_ServiceErrors(t *testing.T) {
	cases := []struct {
		err    error
		status int
		code   string
	}{
		{core.ErrQuestionMissing, 400, CodeQuestionMissing},
		{core.ErrQuestionTooLong, 400, CodeQuestionTooLong},
		{core.ErrUnknownModule, 400, CodeInvalidRequest},
		{fmt.Errorf("Gemini HTTP 503: %w", llm.ErrUnavailable), 503, CodeModelUnavailable},
		{fmt.Errorf("blocked: %w", llm.ErrInvalidResponse), 503, CodeModelUnavailable},
		{errors.New("vector index missing"), 500, CodeInternalError},
	}
	for _, c := range cases {
		t.Run(c.code, func(t *testing.T) {
			rec := ask(t, &fakeAsker{err: c.err}, `{"question": "x", "module": "sport"}`)
			a := checkError(t, rec, c.status, c.code)
			if errors.Is(c.err, core.ErrUnknownModule) && fmt.Sprint(a.Error.Details) != "map[field:module reason:unknown_value value:sport]" {
				t.Errorf("details = %v", a.Error.Details)
			}
			for _, internal := range []string{"Gemini", "blocked", "vector index"} {
				if strings.Contains(rec.Body.String(), internal) {
					t.Errorf("internal cause in the response: %s", rec.Body)
				}
			}
		})
	}
}

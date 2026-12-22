package api

import (
	"io"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"
)

// Unknown paths and wrong methods answer in the error format of API.md,
// section 1, not with the plain text of the mux.
func TestUnrouted_ErrorFormat(t *testing.T) {
	router := newTestAccounts().router(Dependencies{})
	for _, tc := range []struct {
		name, method, path string
		status             int
		code, message      string
		allow              string // the header Allow, "" = not set
	}{
		{"unknown path", http.MethodGet, "/api/v1/nothing",
			http.StatusNotFound, "NOT_FOUND", "Diese Adresse gibt es nicht.", ""},
		{"root", http.MethodGet, "/",
			http.StatusNotFound, "NOT_FOUND", "Diese Adresse gibt es nicht.", ""},
		{"path below a route", http.MethodDelete, "/api/v1/entries/" + testID + "/nothing",
			http.StatusNotFound, "NOT_FOUND", "Diese Adresse gibt es nicht.", ""},
		{"wrong method", http.MethodDelete, "/api/v1/status",
			http.StatusMethodNotAllowed, "METHOD_NOT_ALLOWED", "Diese Methode ist hier nicht möglich.", "GET, HEAD"},
		{"wrong method, several allowed", http.MethodPut, "/api/v1/entries/" + testID,
			http.StatusMethodNotAllowed, "METHOD_NOT_ALLOWED", "Diese Methode ist hier nicht möglich.", "DELETE, GET, HEAD, PATCH"},
	} {
		t.Run(tc.name, func(t *testing.T) {
			rec := request(router, tc.method, tc.path, "Bearer "+testToken, "")
			a := checkError(t, rec, tc.status, tc.code)
			if a.Error.Message != tc.message {
				t.Errorf("message = %q, want %q", a.Error.Message, tc.message)
			}
			if a.Error.Details != nil {
				t.Errorf("details = %v, want none", a.Error.Details)
			}
			checkJSONHeader(t, rec)
			if got := rec.Header().Get("Allow"); got != tc.allow {
				t.Errorf("Allow = %q, want %q", got, tc.allow)
			}
		})
	}
}

// plainMux has the routes of the API without the middleware.
func plainMux() *http.ServeMux {
	mux := http.NewServeMux()
	for _, rt := range routes(Dependencies{}) {
		mux.HandleFunc(rt.pattern, rt.handler)
	}
	return mux
}

// isRedirect: which redirect the mux sends to the cleaned path, 301 or 307,
// depends on the Go version. So the tests compare with the mux and name none.
func isRedirect(status int) bool { return status >= 300 && status < 400 }

// Only the body is new. For every route and every method, status, Allow and
// Location are those of a mux without the middleware. Requests that reach a
// handler are left out: they never get this far.
func TestUnrouted_SameStatusAsTheMux(t *testing.T) {
	router := newTestAccounts().router(Dependencies{})
	mux := plainMux()
	paths := []string{"/", "/api/v1", "/api/v1/nothing", "/api/v1/status/", "/api/v1//entries", "/api/v1/x/../nothing", "//nothing"}
	for _, rt := range requestPerRoute(t) {
		paths = append(paths, rt.path)
	}

	seen := map[int]int{}
	redirects := 0
	for _, path := range paths {
		for _, method := range []string{http.MethodGet, http.MethodHead, http.MethodPost, http.MethodPut,
			http.MethodPatch, http.MethodDelete, http.MethodOptions} {
			if _, pattern := mux.Handler(httptest.NewRequest(method, path, nil)); pattern != "" {
				continue
			}
			want := request(mux, method, path, "", "")
			got := request(router, method, path, "Bearer "+testToken, "")
			seen[want.Code]++
			if isRedirect(want.Code) {
				redirects++
			}
			if got.Code != want.Code {
				t.Errorf("%s %s: status %d, want %d", method, path, got.Code, want.Code)
			}
			for _, h := range []string{"Allow", "Location"} {
				if got.Header().Get(h) != want.Header().Get(h) {
					t.Errorf("%s %s: %s = %q, want %q", method, path, h, got.Header().Get(h), want.Header().Get(h))
				}
			}
		}
	}
	for _, status := range []int{http.StatusNotFound, http.StatusMethodNotAllowed} {
		if seen[status] == 0 {
			t.Errorf("no request with status %d, the test would prove nothing about it: %v", status, seen)
		}
	}
	if redirects == 0 {
		t.Errorf("no request with a redirect, the test would prove nothing about it: %v", seen)
	}
}

// What is neither 404 nor 405 keeps the answer of the mux, with its body: a
// redirect to the cleaned path and the 400 for the request target "*".
func TestUnrouted_OtherAnswersUnchanged(t *testing.T) {
	router := newTestAccounts().router(Dependencies{})
	want := request(plainMux(), http.MethodGet, "/api/v1//nothing?x=1", "", "")
	if !isRedirect(want.Code) || want.Header().Get("Location") != "/api/v1/nothing?x=1" ||
		!strings.Contains(want.Body.String(), "/api/v1/nothing?x=1") {
		t.Fatalf("the mux answers %d to %q with body %q, the test would prove nothing about a redirect",
			want.Code, want.Header().Get("Location"), want.Body)
	}
	rec := request(router, http.MethodGet, "/api/v1//nothing?x=1", "Bearer "+testToken, "")
	if rec.Code != want.Code {
		t.Errorf("redirect: status %d, want %d", rec.Code, want.Code)
	}
	for _, h := range []string{"Location", "Content-Type"} {
		if rec.Header().Get(h) != want.Header().Get(h) {
			t.Errorf("redirect: %s = %q, want %q", h, rec.Header().Get(h), want.Header().Get(h))
		}
	}
	if rec.Body.String() != want.Body.String() {
		t.Errorf("redirect: body %q, want %q", rec.Body, want.Body)
	}

	r := authorized(httptest.NewRequest(http.MethodGet, "/", nil))
	r.RequestURI, r.URL.Path = "*", "*"
	rec = httptest.NewRecorder()
	router.ServeHTTP(rec, r)
	if rec.Code != http.StatusBadRequest {
		t.Errorf("request target *: %d, want 400", rec.Code)
	}
}

// The token and the start password come first: without a token nothing about
// the API can be probed, with a start password only the change is possible.
func TestUnrouted_AfterTokenAndStartPassword(t *testing.T) {
	ta := newTestAccounts()
	u := ta.addUser("tester02", "Startpasswort1", true)
	ta.addSession(u.ID, "start-token", time.Now().Add(time.Hour))
	router := ta.router(Dependencies{})
	for _, tc := range [][2]string{
		{http.MethodGet, "/api/v1/nothing"},
		{http.MethodDelete, "/api/v1/status"},
		{http.MethodGet, "/api/v1//nothing"},
	} {
		rec := request(router, tc[0], tc[1], "", "")
		checkUnauthorized(t, rec)
		if got := rec.Header().Get("Allow"); got != "" {
			t.Errorf("%s %s without a token: Allow = %q, tells the methods", tc[0], tc[1], got)
		}
		checkError(t, request(router, tc[0], tc[1], "Bearer start-token", ""), http.StatusForbidden, CodePasswordChangeRequired)
	}
}

// HEAD has no body, also not that of an error. The server of net/http
// drops it; if it did not, the next answer on the same connection would be
// read from the wrong place.
func TestUnrouted_Head(t *testing.T) {
	server := httptest.NewServer(newTestAccounts().router(Dependencies{}))
	defer server.Close()
	do := func(method, path string) (int, string) {
		t.Helper()
		r, err := http.NewRequest(method, server.URL+path, nil)
		if err != nil {
			t.Fatal(err)
		}
		res, err := server.Client().Do(authorized(r))
		if err != nil {
			t.Fatal(err)
		}
		defer func() { _ = res.Body.Close() }()
		body, err := io.ReadAll(res.Body)
		if err != nil {
			t.Fatal(err)
		}
		return res.StatusCode, string(body)
	}

	for _, tc := range []struct {
		path   string
		status int
	}{
		{"/api/v1/nothing", http.StatusNotFound},
		{"/api/v1/questions", http.StatusMethodNotAllowed},
	} {
		if status, body := do(http.MethodHead, tc.path); status != tc.status || body != "" {
			t.Errorf("HEAD %s: %d with body %q, want %d without", tc.path, status, body, tc.status)
		}
		if status, body := do(http.MethodGet, "/api/v1/me"); status != http.StatusOK || !strings.HasPrefix(body, "{") {
			t.Errorf("GET /me after it: %d %q", status, body)
		}
	}
}

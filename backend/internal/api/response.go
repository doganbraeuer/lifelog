// Package api contains the HTTP layer: router, handlers, the error format
// from docs/API.md and the JSON response types.
//
// Names on the wire are English, as in docs/API.md. The message texts stay
// German, because the app shows them.
package api

import (
	"bytes"
	"encoding/json"
	"log/slog"
	"maps"
	"net/http"

	"lifelog/backend/internal/core"
)

// Error codes from docs/API.md, section 1. More come with the endpoints.
const (
	CodeInternalError = "INTERNAL_ERROR"
	// No route for the path, or not with this method (writeUnrouted).
	CodeNotFound         = "NOT_FOUND"
	CodeMethodNotAllowed = "METHOD_NOT_ALLOWED"
)

type errorResponse struct {
	Error errorBody `json:"error"`
}

type errorBody struct {
	Code    string         `json:"code"`
	Message string         `json:"message"`
	Details map[string]any `json:"details,omitempty"`
}

// writeJSON writes value as JSON with the status.
//
// SetEscapeHTML(false): otherwise Go would write "<0,5" as "<0,5". That
// is valid JSON, but lab values should stay readable.
//
// The JSON is written into a buffer first. If encoding fails, no status has
// been sent yet, and we can cleanly answer with 500.
func writeJSON(w http.ResponseWriter, status int, value any) {
	var buf bytes.Buffer
	enc := json.NewEncoder(&buf)
	enc.SetEscapeHTML(false)
	if err := enc.Encode(value); err != nil {
		slog.Error("could not encode JSON response", "error", err)
		status = http.StatusInternalServerError
		buf.Reset()
		// The same text as every other INTERNAL_ERROR, so the app can show
		// one fixed text for the code. Marshal escapes the text, whatever
		// it contains; a map of strings cannot fail to encode.
		fallback, _ := json.Marshal(map[string]map[string]string{
			"error": {"code": CodeInternalError, "message": core.EntryErrorInternal.Message},
		})
		buf.Write(fallback)
		buf.WriteString("\n")
	}
	w.Header().Set("Content-Type", "application/json; charset=utf-8")
	w.WriteHeader(status)
	_, _ = w.Write(buf.Bytes())
}

// writeError answers in the common error format. details may be nil; then
// the field is missing in the JSON.
func writeError(w http.ResponseWriter, status int, code, message string, details map[string]any) {
	writeJSON(w, status, errorResponse{Error: errorBody{
		Code:    code,
		Message: message,
		Details: details,
	}})
}

// writeInternalError is the response for unexpected errors. The cause only
// goes into the log, never into the response.
func writeInternalError(w http.ResponseWriter, r *http.Request, err error) {
	slog.Error("internal error", "method", r.Method, "path", r.URL.Path, "error", err)
	// The same text a failed entry carries (core.EntryErrorInternal).
	writeError(w, http.StatusInternalServerError, CodeInternalError, core.EntryErrorInternal.Message, nil)
}

// writeUnrouted answers a request that matches no route. The mux decides,
// as for every other request, and writes into a buffer: it answers 404 and
// 405 in plain text, here they get the error format of the contract. 405
// keeps the header Allow of the mux. Any other answer (a redirect to the
// cleaned path, 400 for the request target "*") goes out as it is.
//
// Only for requests without a pattern: no handler of the API runs into the
// buffer.
func writeUnrouted(w http.ResponseWriter, r *http.Request, mux *http.ServeMux) {
	answer := &bufferedResponse{header: http.Header{}, status: http.StatusOK}
	mux.ServeHTTP(answer, r)
	switch answer.status {
	case http.StatusNotFound:
		writeError(w, http.StatusNotFound, CodeNotFound, "Diese Adresse gibt es nicht.", nil)
	case http.StatusMethodNotAllowed:
		w.Header().Set("Allow", answer.header.Get("Allow"))
		writeError(w, http.StatusMethodNotAllowed, CodeMethodNotAllowed,
			"Diese Methode ist hier nicht möglich.", nil)
	default:
		maps.Copy(w.Header(), answer.header)
		w.WriteHeader(answer.status)
		_, _ = w.Write(answer.body.Bytes())
	}
}

// bufferedResponse is a http.ResponseWriter that keeps the answer.
type bufferedResponse struct {
	header http.Header
	status int
	body   bytes.Buffer
}

func (b *bufferedResponse) Header() http.Header         { return b.header }
func (b *bufferedResponse) WriteHeader(status int)      { b.status = status }
func (b *bufferedResponse) Write(p []byte) (int, error) { return b.body.Write(p) }

package api

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"io"
	"net/http"

	"lifelog/backend/internal/core"
)

// Read an entry again and mark one as reviewed (docs/API.md 3.30, 3.31;
// proposals of 2026-12-02, background uploads, and 2026-12-26, a ready entry).

// Error codes of the processing status (API.md, section 1).
const (
	CodeEntryNotReady       = "ENTRY_NOT_READY"
	CodeEntryNotFailed      = "ENTRY_NOT_FAILED"
	CodeEntryHasCorrections = "ENTRY_HAS_CORRECTIONS"
)

// maxReviewBody: the review takes no body; an empty one or {} is accepted. The
// retry takes one key.
const maxReviewBody = 1 << 10

// Retrier reads a failed or a ready entry of the user again. Implemented by
// service.Uploader.
type Retrier interface {
	Retry(ctx context.Context, userID, id string, discardCorrections bool) (core.Entry, error)
}

// Reviewer marks an entry of the user as reviewed. Implemented by
// service.Corrector.
type Reviewer interface {
	Review(ctx context.Context, userID, id string) (core.Entry, error)
}

// retryHandler answers POST /api/v1/entries/{id}/retry (API.md 3.30): 202
// with the full entry in its processing form. The body is optional
// (parseRetry).
func retryHandler(rt Retrier) http.HandlerFunc {
	return func(w http.ResponseWriter, r *http.Request) {
		user, ok := requireUser(w, r)
		if !ok {
			return
		}
		id := r.PathValue("id")
		if err := core.CheckID(id); err != nil {
			writeError(w, http.StatusBadRequest, CodeInvalidID, "Diese Eintrag-ID ist ungültig.", nil)
			return
		}
		body, err := io.ReadAll(http.MaxBytesReader(w, r.Body, maxReviewBody))
		if err != nil {
			writeError(w, http.StatusBadRequest, CodeInvalidRequest, "Die Anfrage ist zu groß oder unvollständig.", nil)
			return
		}
		discard, invalid := parseRetry(body)
		if invalid != nil {
			writeError(w, http.StatusBadRequest, CodeInvalidRequest, invalid.Message, correctionDetails(invalid))
			return
		}
		e, err := rt.Retry(r.Context(), user.ID, id, discard)
		var notFailed *core.EntryNotFailedError
		var hasCorrections *core.EntryHasCorrectionsError
		var limit *core.LimitReachedError
		switch {
		case err == nil:
			writeJSON(w, http.StatusAccepted, entryToJSON(e))
		case errors.As(err, &notFailed):
			writeError(w, http.StatusConflict, CodeEntryNotFailed, "Dieser Eintrag muss nicht erneut verarbeitet werden.",
				map[string]any{"status": string(notFailed.Status)})
		case errors.As(err, &hasCorrections):
			writeError(w, http.StatusConflict, CodeEntryHasCorrections, "Beim erneuten Lesen gehen deine Korrekturen verloren.",
				map[string]any{"count": hasCorrections.Count})
		case errors.As(err, &limit):
			writeLimitReached(w, limit)
		default:
			writeEntryRequestError(w, r, err)
		}
	}
}

// reviewHandler answers PUT /api/v1/entries/{id}/review (API.md 3.31): 200
// with the full entry. The body must be empty or {}.
func reviewHandler(rv Reviewer) http.HandlerFunc {
	return func(w http.ResponseWriter, r *http.Request) {
		user, ok := requireUser(w, r)
		if !ok {
			return
		}
		id := r.PathValue("id")
		if err := core.CheckID(id); err != nil {
			writeError(w, http.StatusBadRequest, CodeInvalidID, "Diese Eintrag-ID ist ungültig.", nil)
			return
		}
		body, err := io.ReadAll(http.MaxBytesReader(w, r.Body, maxReviewBody))
		if err != nil || !emptyBody(body) {
			writeError(w, http.StatusBadRequest, CodeInvalidRequest,
				"Bitte ohne Inhalt oder mit {} schicken.", nil)
			return
		}
		e, err := rv.Review(r.Context(), user.ID, id)
		if err != nil {
			writeEntryRequestError(w, r, err)
			return
		}
		writeJSON(w, http.StatusOK, entryToJSON(e))
	}
}

// parseRetry reads the body of a retry: none, {} or discardCorrections.
func parseRetry(body []byte) (discardCorrections bool, err *core.CorrectionError) {
	if len(bytes.TrimSpace(body)) == 0 {
		return false, nil
	}
	var fields map[string]json.RawMessage
	if json.Unmarshal(body, &fields) != nil || fields == nil {
		return false, core.Invalid("Bitte ohne Inhalt oder als JSON-Objekt schicken.", "", "", nil)
	}
	const key = "discardCorrections"
	for _, name := range sortedKeys(fields) {
		if name != key {
			return false, core.Invalid("Unbekanntes Feld: "+name+".", name, core.FieldReasonUnknownField, nil)
		}
	}
	switch raw := fields[key]; string(bytes.TrimSpace(raw)) {
	case "true":
		return true, nil
	case "false", "": // "": the key is missing
		return false, nil
	default:
		return false, core.Invalid(key+" kann nur true oder false sein.", key, core.FieldReasonWrongType, asValue(raw))
	}
}

// emptyBody: no body, only whitespace, or a JSON object without keys.
func emptyBody(body []byte) bool {
	if len(bytes.TrimSpace(body)) == 0 {
		return true
	}
	var fields map[string]json.RawMessage
	return json.Unmarshal(body, &fields) == nil && fields != nil && len(fields) == 0
}

// writeEntryNotReady: 409 ENTRY_NOT_READY with the status and the message
// that fits it (API.md, section 1).
func writeEntryNotReady(w http.ResponseWriter, status core.EntryStatus) {
	message := "Dieser Eintrag wird noch verarbeitet."
	if status == core.EntryFailed {
		message = "Dieser Eintrag konnte nicht verarbeitet werden."
	}
	writeError(w, http.StatusConflict, CodeEntryNotReady, message, map[string]any{"status": string(status)})
}

// writeEntryRequestError maps the errors every request on one entry can
// have.
func writeEntryRequestError(w http.ResponseWriter, r *http.Request, err error) {
	var notReady *core.EntryNotReadyError
	switch {
	case errors.As(err, &notReady):
		writeEntryNotReady(w, notReady.Status)
	case errors.Is(err, core.ErrInvalidID):
		writeError(w, http.StatusBadRequest, CodeInvalidID, "Diese Eintrag-ID ist ungültig.", nil)
	case errors.Is(err, core.ErrEntryNotFound):
		writeError(w, http.StatusNotFound, CodeEntryNotFound, "Diesen Eintrag gibt es nicht.", nil)
	case errors.Is(err, context.Canceled):
		// The app gave up; nobody reads the response.
	default:
		writeInternalError(w, r, err)
	}
}

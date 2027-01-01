package api

import (
	"context"
	"io"
	"net/http"
	"strings"

	"lifelog/backend/internal/core"
)

// Error codes for the entry endpoints (API.md, section 1).
const (
	CodeInvalidParameter = "INVALID_PARAMETER"
)

// EntryStore is what the entry handlers need from the database. Implemented
// by store.Store, in tests by a fake. Every method filters by the user.
type EntryStore interface {
	ListSummaries(ctx context.Context, userID, module string, status core.ListStatus) ([]core.EntrySummary, error)
	GetEntry(ctx context.Context, userID, id string) (e core.Entry, found bool, err error)
	OpenFile(ctx context.Context, userID, fileID string) (content io.ReadCloser, length int64, err error)
	// SeriesEntries: the read entries of a module with facts and
	// verification, for the values over time (API.md 3.32).
	SeriesEntries(ctx context.Context, userID, module string) ([]core.Entry, error)
}

// listEntriesHandler answers GET /api/v1/entries (API.md, 3.2): only the
// user's own entries.
func listEntriesHandler(s EntryStore) http.HandlerFunc {
	return func(w http.ResponseWriter, r *http.Request) {
		user, ok := requireUser(w, r)
		if !ok {
			return
		}
		q := r.URL.Query()

		module, err := core.CheckModule(q.Get("module"))
		if err != nil {
			writeInvalidParameter(w, "module", q.Get("module"),
				"Unbekanntes Modul. Im Prototyp gibt es nur health.")
			return
		}
		sort, err := core.ParseSort(q.Get("sort"))
		if err != nil {
			writeInvalidParameter(w, "sort", q.Get("sort"),
				"Unbekannte Sortierung. Erlaubt sind documentDate und importedAt.")
			return
		}
		order, err := core.ParseSortOrder(q.Get("order"))
		if err != nil {
			writeInvalidParameter(w, "order", q.Get("order"),
				"Unbekannte Richtung. Erlaubt sind desc und asc.")
			return
		}
		// Without status (or with ready) only read entries, as before: an
		// older app never sees an entry without a type.
		status, err := core.ParseListStatus(q.Get("status"))
		if err != nil {
			writeInvalidParameter(w, "status", q.Get("status"),
				"Unbekannter Status. Erlaubt sind ready und all.")
			return
		}

		types, unknown, ok := core.ParseTypes(module, q.Get("type"))
		if !ok {
			writeInvalidParameter(w, "type", unknown,
				"Unbekannter Typ. Erlaubt sind "+strings.Join(core.AllowedTypes(module), ", ")+".")
			return
		}

		list, err := s.ListSummaries(r.Context(), user.ID, module, status)
		if err != nil {
			writeInternalError(w, r, err)
			return
		}
		list = core.OfTypes(list, types)
		// Entries that are not ready come first (core.SortEntries, rule 0).
		core.SortEntries(list, sort, order)

		writeJSON(w, http.StatusOK, entryListToJSON(list))
	}
}

func writeInvalidParameter(w http.ResponseWriter, parameter, value, message string) {
	writeError(w, http.StatusBadRequest, CodeInvalidParameter, message,
		map[string]any{"parameter": parameter, "value": value})
}

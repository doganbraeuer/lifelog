package api

import (
	"log/slog"
	"net/http"

	"lifelog/backend/internal/core"
)

// seriesHandler answers GET /api/v1/series (API.md 3.32): the checked lab
// values of the user's own entries, grouped into series. Only the user's
// entries are read; nothing is stored. The log gets numbers only, never a
// name or a value.
func seriesHandler(s EntryStore) http.HandlerFunc {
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
		entries, err := s.SeriesEntries(r.Context(), user.ID, module)
		if err != nil {
			writeInternalError(w, r, err)
			return
		}
		series := core.BuildSeries(entries)
		slog.Info("series", "user", user.ID, "module", module, "entries", len(entries), "series", len(series))
		writeJSON(w, http.StatusOK, seriesToJSON(series))
	}
}

type seriesListJSON struct {
	Series []seriesJSON `json:"series"`
}

type seriesJSON struct {
	Key    string            `json:"key"`
	Name   string            `json:"name"`
	Unit   *string           `json:"unit"`
	Points []seriesPointJSON `json:"points"`
}

type seriesPointJSON struct {
	EntryID   string   `json:"entryId"`
	FactID    string   `json:"factId"`
	Date      string   `json:"date"`
	Value     string   `json:"value"`
	Unit      *string  `json:"unit"`
	Reference *string  `json:"reference"`
	Flag      *string  `json:"flag"`
	Number    *float64 `json:"number"`
	Number2   *float64 `json:"number2"`
	Low       *float64 `json:"low"`
	High      *float64 `json:"high"`
	Converted bool     `json:"converted"`
	Issuer    *string  `json:"issuer"`
}

func seriesToJSON(list []core.Series) seriesListJSON {
	out := seriesListJSON{Series: make([]seriesJSON, 0, len(list))}
	for _, s := range list {
		js := seriesJSON{Key: s.Key, Name: s.Name, Unit: s.Unit, Points: make([]seriesPointJSON, 0, len(s.Points))}
		for _, p := range s.Points {
			js.Points = append(js.Points, seriesPointJSON{
				EntryID: p.EntryID, FactID: p.FactID, Date: p.Date, Value: p.Value, Unit: p.Unit,
				Reference: p.Reference, Flag: p.Flag, Number: p.Number, Number2: p.Number2, Low: p.Low, High: p.High,
				Converted: p.Converted, Issuer: p.Issuer,
			})
		}
		out.Series = append(out.Series, js)
	}
	return out
}

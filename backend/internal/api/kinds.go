package api

import (
	"net/http"

	"lifelog/backend/internal/core"
)

// kindsHandler answers GET /api/v1/kinds (API.md 3.33): the kinds of entries of
// a module and their fields, with the names in the language of the request. The
// answer is the same for every user. kindsOf is core.Kinds: only kinds that are
// switched on.
func kindsHandler(kindsOf func(module string) []core.Kind) http.HandlerFunc {
	return func(w http.ResponseWriter, r *http.Request) {
		value := r.URL.Query().Get("module")
		module, err := core.CheckModule(value)
		if err != nil {
			writeInvalidParameter(w, "module", value,
				"Unbekanntes Modul. Im Prototyp gibt es nur health.")
			return
		}
		writeJSON(w, http.StatusOK, kindsToJSON(module, kindsOf(module), core.LanguageOf(r.Context())))
	}
}

type kindsJSON struct {
	Module   string        `json:"module"`
	Kinds    []kindJSON    `json:"kinds"`
	Contexts []contextJSON `json:"contexts"`
}

type kindJSON struct {
	ID     string      `json:"id"`
	Name   string      `json:"name"`
	Icon   string      `json:"icon"`
	Fields []fieldJSON `json:"fields"`
}

type fieldJSON struct {
	ID    string   `json:"id"`
	Name  string   `json:"name"`
	Type  string   `json:"type"`
	Units []string `json:"units"`
	Chart bool     `json:"chart"`
}

type contextJSON struct {
	ID   string `json:"id"`
	Name string `json:"name"`
}

// kindsToJSON leaves out how a kind is recognized, read and checked, and which
// field names a series: the app needs none of it.
func kindsToJSON(module string, kinds []core.Kind, lang string) kindsJSON {
	out := kindsJSON{Module: module, Kinds: make([]kindJSON, 0, len(kinds)), Contexts: []contextJSON{}}
	for _, k := range kinds {
		kind := kindJSON{ID: k.ID, Name: core.NameIn(k.Name, lang), Icon: k.Icon, Fields: make([]fieldJSON, 0, len(k.Fields))}
		for _, f := range k.Fields {
			kind.Fields = append(kind.Fields, fieldJSON{
				ID: f.ID, Name: core.NameIn(f.Name, lang), Type: f.Type,
				Units: append([]string{}, f.Units...), // never nil
				Chart: f.Chart != nil,
			})
		}
		out.Kinds = append(out.Kinds, kind)
	}
	for _, c := range core.Contexts(module) {
		out.Contexts = append(out.Contexts, contextJSON{ID: c.ID, Name: core.NameIn(c.Name, lang)})
	}
	return out
}

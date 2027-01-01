package api

import (
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"os"
	"reflect"
	"slices"
	"testing"
	"time"

	"lifelog/backend/internal/core"
)

// healthKinds: all kinds of health in the order for display (API.md 3.33).
var healthKinds = []string{
	"doctor_letter", "lab_report", "prescription", "doctor_visit", "infusion",
	"vaccination", "measurement", "wellbeing", "examination", "other",
}

// allKinds stands in for core.Kinds as if every kind was switched on.
func allKinds(module string) []core.Kind {
	var kinds []core.Kind
	for _, id := range healthKinds {
		if k, ok := core.KindOf(module, id); ok {
			kinds = append(kinds, k)
		}
	}
	return kinds
}

// checkExample compares a response with a complete example of the contract
// (docs/examples). The app tests read the same file.
func checkExample(t *testing.T, name string, response []byte) {
	t.Helper()
	file, err := os.ReadFile("../../../docs/examples/" + name)
	if err != nil {
		t.Fatal(err)
	}
	var got, want any
	if err := json.Unmarshal(response, &got); err != nil {
		t.Fatal(err)
	}
	if err := json.Unmarshal(file, &want); err != nil {
		t.Fatalf("%s: %v", name, err)
	}
	for _, d := range differences("", got, want) {
		t.Errorf("%s%s", name, d)
	}
}

// differences names every place where two JSON values differ.
func differences(path string, got, want any) []string {
	switch w := want.(type) {
	case map[string]any:
		if g, ok := got.(map[string]any); ok {
			var all []string
			for key := range w {
				if _, ok := g[key]; !ok {
					all = append(all, fmt.Sprintf("%s.%s: missing", path, key))
				}
			}
			for key := range g {
				if _, ok := w[key]; !ok {
					all = append(all, fmt.Sprintf("%s.%s: not in the example", path, key))
					continue
				}
				all = append(all, differences(path+"."+key, g[key], w[key])...)
			}
			return all
		}
	case []any:
		if g, ok := got.([]any); ok && len(g) == len(w) {
			var all []string
			for i := range w {
				all = append(all, differences(fmt.Sprintf("%s[%d]", path, i), g[i], w[i])...)
			}
			return all
		}
	}
	if !reflect.DeepEqual(got, want) {
		return []string{fmt.Sprintf("%s: %v, want %v", path, got, want)}
	}
	return nil
}

// With every kind switched on the answer is the example of the contract, in
// both languages. A language without names gets the English ones.
func TestKinds_Examples(t *testing.T) {
	for language, example := range map[string]string{
		"de": "kinds_health_de.json", "": "kinds_health_de.json",
		"en": "kinds_health_en.json", "fr": "kinds_health_en.json",
	} {
		t.Run(language, func(t *testing.T) {
			r := httptest.NewRequest(http.MethodGet, "/api/v1/kinds?module=health", nil)
			r.Header.Set("Accept-Language", language)
			rec := httptest.NewRecorder()
			withLanguage(kindsHandler(allKinds)).ServeHTTP(rec, r)
			if rec.Code != http.StatusOK {
				t.Fatalf("status %d: %s", rec.Code, rec.Body)
			}
			checkJSONHeader(t, rec)
			checkExample(t, example, rec.Body.Bytes())
		})
	}
}

// Only kinds that are switched on are offered. Today these are the four from
// before; whoever switches one on adds it here. Without module it is health.
func TestKinds_OnlySwitchedOn(t *testing.T) {
	for _, query := range []string{"", "?module=health"} {
		rec := get(t, &fakeStore{}, "/api/v1/kinds"+query)
		if rec.Code != http.StatusOK {
			t.Fatalf("status %d: %s", rec.Code, rec.Body)
		}
		var a kindsJSON
		if err := json.Unmarshal(rec.Body.Bytes(), &a); err != nil {
			t.Fatal(err)
		}
		var ids []string
		for _, k := range a.Kinds {
			ids = append(ids, k.ID)
		}
		if want := []string{"doctor_letter", "lab_report", "prescription", "other"}; !slices.Equal(ids, want) || a.Module != "health" {
			t.Errorf("%q: kinds %q of %q, want %q of health", query, ids, a.Module, want)
		}
	}
}

// Without a token the answer is 401, like on every protected path
// (TestAuth_AllProtectedRoutesNeedToken goes through all of them).
func TestKinds_Errors(t *testing.T) {
	rec := get(t, &fakeStore{}, "/api/v1/kinds?module=sport")
	checkError(t, rec, http.StatusBadRequest, CodeInvalidParameter)
	var a errorResponse
	if err := json.Unmarshal(rec.Body.Bytes(), &a); err != nil {
		t.Fatal(err)
	}
	if a.Error.Details["parameter"] != "module" || a.Error.Details["value"] != "sport" {
		t.Errorf("details %v", a.Error.Details)
	}

	rec = httptest.NewRecorder()
	NewRouter(withTestUser(Dependencies{})).ServeHTTP(rec, httptest.NewRequest(http.MethodGet, "/api/v1/kinds", nil))
	if rec.Code != http.StatusUnauthorized {
		t.Errorf("without token: status %d, want 401", rec.Code)
	}
}

// infusionCard is the entry of docs/examples/entry_infusion_card.json: three
// rows with two preparations, a lab value without a field, and a value that a
// person added. Everything in it is invented.
func infusionCard() core.Entry {
	at := func(hms string) time.Time {
		d, err := time.Parse(time.RFC3339, "2026-12-30T"+hms+"Z")
		if err != nil {
			panic(err)
		}
		return d
	}
	checked := at("09:24:31")
	fact := func(id, name, value string, unit *string, field string, row int, date string) core.Fact {
		return core.Fact{ID: id, Name: name, Value: value, Unit: unit, Field: field, Row: row, Date: &date}
	}
	found := func(field string, x, y, w, h float64) core.FieldCheck {
		return core.FieldCheck{Field: field, Status: core.FieldConfirmed, Source: core.SourcePDFText,
			Locations: []core.Location{{Page: 1, Box: core.Box{X: x, Y: y, W: w, H: h}}}}
	}
	return core.Entry{
		ID: "677265a8c2b4e5d6f7a8b9c0", Module: "health", Type: "infusion",
		DocumentDateSource: core.DateSourceDocument, ImportedAt: at("09:20:08"),
		Issuer: ptr("Ordination Dr. Erika Beispiel"),
		FullText: "Ordination Dr. Erika Beispiel\nInfusionskarte\nMax Mustermann, geb. 01.01.1990\n\n" +
			"Blutwert vor Beginn\nFerritin 18 µg/l L 30 - 400\n\nDatum Präparat Menge Ort\n" +
			"12.01.2026 Ferromust 500 mg Ordination\n10.03.2026 Ferromust 1 g Ordination\n15.06.2026 Magnemust 200 mg Ambulanz\n\n" +
			"Nächster Termin: 07.09.2026",
		Facts: []core.Fact{
			{ID: "f1", Name: "Ferritin", Value: "18", Unit: ptr("µg/l"), Flag: ptr("L"), Reference: ptr("30 - 400"), Context: "blood"},
			fact("f2", "Präparat", "Ferromust", nil, "preparation", 1, "2026-01-12"),
			fact("f3", "Menge", "500", ptr("mg"), "amount", 1, "2026-01-12"),
			fact("f4", "Ort", "Ordination", nil, "place", 1, "2026-01-12"),
			fact("f5", "Präparat", "Ferromust", nil, "preparation", 2, "2026-03-10"),
			fact("f6", "Menge", "1", ptr("g"), "amount", 2, "2026-03-10"),
			fact("f7", "Ort", "Ordination", nil, "place", 2, "2026-03-10"),
			fact("f8", "Präparat", "Magnemust", nil, "preparation", 3, "2026-06-16"),
			fact("f9", "Menge", "200", ptr("mg"), "amount", 3, "2026-06-16"),
			fact("f10", "Ort", "Ambulanz", nil, "place", 3, "2026-06-16"),
			fact("f11", "Beschwerden", "Kopfschmerzen", nil, "symptoms", 1, "2026-01-12"),
		},
		File: core.File{ID: "677265a8c2b4e5d6f7a8b9c1", FileName: "infusionskarte.pdf", MimeType: core.MimePDF, Size: 1654,
			Sha256: "c4aabd839d981a61bfcc3c109d27cf7ead46f24603341e940476893e6fbb5fbd"},
		Corrections: []core.Correction{{Field: "facts.f11.value", Corrected: ptr("Kopfschmerzen"), CorrectedAt: checked}},
		Verification: core.Verification{
			Status: core.VerificationChecked, Source: core.SourcePDFText, Engine: "pdftotext 26.11.0", CheckedAt: &checked,
			Confirmed: 11, Corrected: 1, Total: 12, NameRowRule: true,
			Fields: []core.FieldCheck{
				found("issuer", 0.084, 0.0617, 0.2955, 0.0154),
				found("facts.f1", 0.2521, 0.1791, 0.0505, 0.011),
				found("facts.f2", 0.2521, 0.2433, 0.0766, 0.011),
				found("facts.f3", 0.437, 0.2433, 0.0561, 0.011),
				found("facts.f4", 0.605, 0.2433, 0.0775, 0.011),
				found("facts.f5", 0.2521, 0.267, 0.0766, 0.011),
				found("facts.f6", 0.437, 0.267, 0.0234, 0.011),
				found("facts.f7", 0.605, 0.267, 0.0775, 0.011),
				found("facts.f8", 0.2521, 0.2908, 0.0878, 0.011),
				found("facts.f9", 0.437, 0.2908, 0.0561, 0.011),
				found("facts.f10", 0.605, 0.2908, 0.0747, 0.011),
				{Field: "facts.f11", Status: core.FieldCorrectedUnconfirmed},
			},
		},
		Status: core.EntryReady,
	}
}

// The full entry is the example of the contract. Its kind is still switched off:
// an entry that has it is shown all the same.
func TestEntry_Example(t *testing.T) {
	e := infusionCard()
	rec := get(t, &fakeStore{entries: map[string]core.Entry{e.ID: e}}, "/api/v1/entries/"+e.ID)
	if rec.Code != http.StatusOK {
		t.Fatalf("status %d: %s", rec.Code, rec.Body)
	}
	checkExample(t, "entry_infusion_card.json", rec.Body.Bytes())
}

// The values of this entry over time are the example of the contract: one series
// in g with a value converted from mg. The second preparation has one value only,
// and so has the lab value.
func TestSeries_Example(t *testing.T) {
	e := infusionCard()
	rec := get(t, &fakeStore{entries: map[string]core.Entry{e.ID: e}}, "/api/v1/series?module=health")
	if rec.Code != http.StatusOK {
		t.Fatalf("status %d: %s", rec.Code, rec.Body)
	}
	checkExample(t, "series_infusion_card.json", rec.Body.Bytes())
}

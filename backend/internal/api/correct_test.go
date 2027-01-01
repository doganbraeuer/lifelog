package api

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"net/http"
	"net/http/httptest"
	"os"
	"reflect"
	"strings"
	"testing"
	"time"

	"lifelog/backend/internal/core"
	"lifelog/backend/internal/service"
)

const correctionID = "6727a1f3c2b4e5d6f7a8b9c0"

type fakeCorrector struct {
	entry  core.Entry
	err    error
	called bool
	id     string
	change core.Change
}

func (c *fakeCorrector) Correct(_ context.Context, _ string, id string, ch core.Change) (core.Entry, error) {
	c.called, c.id, c.change = true, id, ch
	return c.entry, c.err
}

func correct(t *testing.T, c *fakeCorrector, id, body string) *httptest.ResponseRecorder {
	t.Helper()
	router := NewRouter(withTestUser(Dependencies{DB: fakePinger{}, Corrector: c}))
	r := httptest.NewRequest(http.MethodPatch, "/api/v1/entries/"+id, strings.NewReader(body))
	r.Header.Set("Content-Type", "application/json")
	rec := httptest.NewRecorder()
	router.ServeHTTP(rec, authorized(r))
	return rec
}

func ptr(s string) *string { return &s }

func TestCorrect_SuccessExactlyAsAPIExample(t *testing.T) {
	at := time.Date(2026, 11, 3, 19, 5, 31, 0, time.UTC)
	c := &fakeCorrector{entry: core.Entry{
		ID: correctionID, Module: "health", Type: "lab_report",
		DocumentDate: ptr("2026-10-15"), ImportedAt: time.Date(2026, 11, 3, 18, 42, 7, 0, time.UTC),
		Issuer: ptr("Labor Muster GmbH, Salzburg"), FullText: "Leukozyten 6,3 G/l",
		Facts: []core.Fact{{ID: "f2", Name: "Leukozyten", Value: "6,8", Unit: ptr("G/l")}},
		File:  core.File{ID: "6727a1f3c2b4e5d6f7a8b9c1", FileName: "befund_oktober.pdf", MimeType: "application/pdf", Size: 184320, Sha256: "3f8a"},
		Corrections: []core.Correction{
			{Field: "documentDate", Recognized: ptr("2026-10-14"), Corrected: ptr("2026-10-15"), CorrectedAt: at},
			{Field: "facts.f2.value", Recognized: ptr("6,3"), Corrected: ptr("6,8"), CorrectedAt: at},
		},
		// Checked against the text layer: the corrected date is not in the
		// original, the corrected value is.
		Verification: core.Verification{
			Status: core.VerificationChecked, Source: core.SourcePDFText, Engine: "pdftotext 26.11.0",
			CheckedAt: &at, Confirmed: 1, Corrected: 2, Total: 2,
			Fields: []core.FieldCheck{
				{Field: "documentDate", Status: core.FieldCorrectedUnconfirmed, Locations: []core.Location{}},
				{Field: "facts.f2", Status: core.FieldCorrectedConfirmed, Source: core.SourcePDFText,
					Locations: []core.Location{{Page: 1, Box: core.Box{X: 0.301849, Y: 0.31571, W: 0.0988, H: 0.01426}}}},
			},
		},
		// Internal: never in the response (the body below has no revision).
		Revision: 3,
	}}
	rec := correct(t, c, correctionID, `{"documentDate": "2026-10-15", "facts": [{"id": "f2", "value": "6,8"}]}`)

	if rec.Code != http.StatusOK {
		t.Fatalf("status %d: %s", rec.Code, rec.Body)
	}
	if c.id != correctionID {
		t.Errorf("ID to the service: %q", c.id)
	}
	want := core.Change{
		DocumentDate: core.Nullable{Set: true, Value: ptr("2026-10-15")},
		Facts:        []core.FactChange{{ID: "f2", Value: ptr("6,8")}},
	}
	if !reflect.DeepEqual(c.change, want) {
		t.Errorf("change = %+v, want %+v", c.change, want)
	}
	wantBody := `{"id":"6727a1f3c2b4e5d6f7a8b9c0","module":"health","type":"lab_report","documentDate":"2026-10-15",` +
		`"documentDateSource":"document","importedAt":"2026-11-03T18:42:07Z","issuer":"Labor Muster GmbH, Salzburg","fullText":"Leukozyten 6,3 G/l",` +
		`"facts":[{"id":"f2","name":"Leukozyten","value":"6,8","unit":"G/l"}],` +
		`"file":{"id":"6727a1f3c2b4e5d6f7a8b9c1","fileName":"befund_oktober.pdf","mimeType":"application/pdf","size":184320,"sha256":"3f8a"},` +
		`"corrections":[{"field":"documentDate","recognized":"2026-10-14","corrected":"2026-10-15","correctedAt":"2026-11-03T19:05:31Z"},` +
		`{"field":"facts.f2.value","recognized":"6,3","corrected":"6,8","correctedAt":"2026-11-03T19:05:31Z"}],` +
		`"verification":{"status":"checked","reason":null,"source":"pdf_text","engine":"pdftotext 26.11.0",` +
		`"checkedAt":"2026-11-03T19:05:31Z","confirmed":1,"corrected":2,"total":2,"matchPercent":50,"fields":[` +
		`{"field":"documentDate","status":"corrected_unconfirmed","source":null,"confidence":null,"locations":[]},` +
		`{"field":"facts.f2","status":"corrected_confirmed","source":"pdf_text","confidence":null,` +
		`"locations":[{"page":1,"x":0.3018,"y":0.3157,"width":0.0988,"height":0.0143}]}]},` +
		// Processing status and review (API.md, section 2): documentDate is
		// corrected_unconfirmed, so the entry needs a review (rule 2).
		`"status":"ready","error":null,"needsReview":true,"reviewReasons":[{"reason":"not_found","field":"documentDate"},{"reason":"older_check","field":null}],"reviewedAt":null}`
	if got := strings.TrimSpace(rec.Body.String()); got != wantBody {
		t.Errorf("body =\n%s\nwant\n%s", got, wantBody)
	}
}

func TestParseChange_ThreeCases(t *testing.T) {
	// missing / null / value, for all fields.
	cases := map[string]core.Change{
		`{"type": "prescription"}`: {Type: ptr("prescription")},
		`{"documentDate": null}`:   {DocumentDate: core.Nullable{Set: true}},
		`{"issuer": "  "}`:         {Issuer: core.Nullable{Set: true, Value: ptr("  ")}}, // core removes the whitespace
		`{"issuer": null, "documentDate": "2026-10-15"}`: {
			Issuer: core.Nullable{Set: true}, DocumentDate: core.Nullable{Set: true, Value: ptr("2026-10-15")}},
		`{"facts": []}`: {Facts: []core.FactChange{}},
		`{"facts": [{"id": "f1", "unit": null}, {"id": "f2", "value": "1", "unit": "mg"}]}`: {Facts: []core.FactChange{
			{ID: "f1", Unit: core.Nullable{Set: true}},
			{ID: "f2", Value: ptr("1"), Unit: core.Nullable{Set: true, Value: ptr("mg")}},
		}},
		`{}`: {},
	}
	for body, want := range cases {
		got, err := parseChange([]byte(body))
		if err != nil {
			t.Errorf("%s: %v", body, err)
			continue
		}
		if !reflect.DeepEqual(got, want) {
			t.Errorf("%s:\n%+v\nwant\n%+v", body, got, want)
		}
	}
	// "facts" missing → nil, not an empty list (core tells them apart).
	if c, _ := parseChange([]byte(`{"type": "prescription"}`)); c.Facts != nil {
		t.Error("facts without the field are not nil")
	}
}

func TestCorrect_JSONErrors(t *testing.T) {
	cases := []struct {
		body    string
		status  int
		code    string
		details string // fmt of details, "" for none
	}{
		{``, 400, CodeInvalidRequest, ""},
		{`kein json`, 400, CodeInvalidRequest, ""},
		{`null`, 400, CodeInvalidRequest, ""},
		{`["type"]`, 400, CodeInvalidRequest, ""},
		{`{"type": "prescription"} {}`, 400, CodeInvalidRequest, ""},
		{`{"fullText": "neu"}`, 400, CodeFieldNotCorrectable, "map[field:fullText]"},
		{`{"module": "sport"}`, 400, CodeFieldNotCorrectable, "map[field:module]"},
		{`{"corrections": []}`, 400, CodeFieldNotCorrectable, "map[field:corrections]"},
		{`{"datum": "2026-10-15"}`, 400, CodeInvalidRequest, "map[field:datum reason:unknown_field]"},
		{`{"type": null}`, 400, CodeInvalidRequest, "map[field:type reason:required]"},
		{`{"type": 3}`, 400, CodeInvalidRequest, "map[field:type reason:wrong_type value:3]"},
		{`{"documentDate": 20261015}`, 400, CodeInvalidRequest, "map[field:documentDate reason:wrong_type value:2.0261015e+07]"},
		{`{"issuer": true}`, 400, CodeInvalidRequest, "map[field:issuer reason:wrong_type value:true]"},
		{`{"facts": null}`, 400, CodeInvalidRequest, "map[field:facts reason:wrong_type]"},
		{`{"facts": {"id": "f1"}}`, 400, CodeInvalidRequest, "map[field:facts reason:wrong_type]"},
		{`{"facts": ["f1"]}`, 400, CodeInvalidRequest, "map[field:facts reason:wrong_type]"},
		{`{"facts": [{"value": "1"}]}`, 400, CodeInvalidRequest, "map[field:facts reason:required]"},
		{`{"facts": [{"id": 1, "value": "1"}]}`, 400, CodeInvalidRequest, "map[field:facts reason:required]"},
		{`{"facts": [{"id": "f1", "name": "Hb"}]}`, 400, CodeFieldNotCorrectable, "map[field:facts.f1.name]"},
		{`{"facts": [{"id": "f1", "wret": "1"}]}`, 400, CodeInvalidRequest, "map[field:facts.f1.wret reason:unknown_field]"},
		{`{"facts": [{"id": "f1", "value": null}]}`, 400, CodeInvalidRequest, "map[field:facts.f1.value reason:required]"},
		{`{"facts": [{"id": "f1", "value": 14.2}]}`, 400, CodeInvalidRequest, "map[field:facts.f1.value reason:wrong_type value:14.2]"},
		{`{"facts": [{"id": "f1", "unit": 5}]}`, 400, CodeInvalidRequest, "map[field:facts.f1.unit reason:wrong_type value:5]"},
	}
	for _, c := range cases {
		t.Run(c.body, func(t *testing.T) {
			fc := &fakeCorrector{}
			a := checkError(t, correct(t, fc, correctionID, c.body), c.status, c.code)
			if got := details(a); got != c.details {
				t.Errorf("details = %s, want %s", got, c.details)
			}
			if fc.called {
				t.Error("service called despite a JSON error")
			}
		})
	}
}

func details(a errorResponse) string {
	if len(a.Error.Details) == 0 {
		return ""
	}
	return fmt.Sprint(a.Error.Details) // fmt sorts map keys
}

func TestCorrect_FixedOrderOfErrors(t *testing.T) {
	// Two errors: always the same one is reported (alphabetically), however
	// Go iterates the map.
	for range 20 {
		a := checkError(t, correct(t, &fakeCorrector{}, correctionID,
			`{"fullText": "x", "module": "y", "file": {}}`), 400, CodeFieldNotCorrectable)
		if details(a) != "map[field:file]" {
			t.Fatalf("details = %s", details(a))
		}
	}
}

func TestCorrect_InvalidIDBeforeBody(t *testing.T) {
	c := &fakeCorrector{}
	checkError(t, correct(t, c, "abc", `kein json`), 400, CodeInvalidID)
	if c.called {
		t.Error("service called")
	}
}

func TestCorrect_BodyTooLarge(t *testing.T) {
	c := &fakeCorrector{}
	body := `{"issuer": "` + strings.Repeat("a", maxCorrectionBody) + `"}`
	checkError(t, correct(t, c, correctionID, body), 400, CodeInvalidRequest)
	if c.called {
		t.Error("service called")
	}
}

func TestCorrect_ServiceErrors(t *testing.T) {
	cases := []struct {
		name    string
		err     error
		status  int
		code    string
		details string
		message string
	}{
		{"date", core.Invalid("Das Dokumentdatum ist kein gültiges Kalenderdatum.", "documentDate", core.FieldReasonInvalidFormat, "2026-02-31"),
			400, CodeInvalidRequest, "map[field:documentDate reason:invalid_format value:2026-02-31]", "kein gültiges Kalenderdatum"},
		{"fact twice", &core.CorrectionError{Kind: core.ErrInvalidCorrection, FactID: "f1", Message: "Die Info f1 kommt mehrfach vor."},
			400, CodeInvalidRequest, "map[factId:f1]", "mehrfach"},
		{"empty", core.Invalid("Die Anfrage enthält keine Änderung.", "", "", nil), 400, CodeInvalidRequest, "", "keine Änderung"},
		{"unknown fact", &core.CorrectionError{Kind: core.ErrFactNotFound, FactID: "f9", Message: "Diese Info gibt es in dem Eintrag nicht."},
			404, CodeFactNotFound, "map[factId:f9]", "gibt es in dem Eintrag nicht"},
		{"not correctable", core.NotCorrectable("fullText"), 400, CodeFieldNotCorrectable, "map[field:fullText]", "fullText"},
		{"entry missing", core.ErrEntryNotFound, 404, CodeEntryNotFound, "", "gibt es nicht"},
		{"id", core.ErrInvalidID, 400, CodeInvalidID, "", "ungültig"},
		{"internal", errors.New("Mongo: connection gone"), 500, CodeInternalError, "", "schiefgegangen"},
		// The entry changed before every attempt (API.md 4, concurrent
		// corrections): no code of its own, nothing of the request stored.
		{"changed every time", fmt.Errorf("entry %s: changed during 3 attempts, correction not stored: %w", correctionID, service.ErrEntryChanged),
			500, CodeInternalError, "", "schiefgegangen"},
	}
	for _, c := range cases {
		t.Run(c.name, func(t *testing.T) {
			rec := correct(t, &fakeCorrector{err: c.err}, correctionID, `{"type": "prescription"}`)
			a := checkError(t, rec, c.status, c.code)
			if details(a) != c.details {
				t.Errorf("details = %s, want %s", details(a), c.details)
			}
			if !strings.Contains(a.Error.Message, c.message) {
				t.Errorf("message %q does not contain %q", a.Error.Message, c.message)
			}
			if strings.Contains(rec.Body.String(), "Mongo") {
				t.Errorf("internal cause in the response: %s", rec.Body)
			}
		})
	}
}

func TestCorrect_CanceledWritesNothing(t *testing.T) {
	rec := correct(t, &fakeCorrector{err: context.Canceled}, correctionID, `{"type": "prescription"}`)
	if rec.Body.Len() != 0 {
		t.Errorf("body on cancel: %s", rec.Body)
	}
}

// The cases of the second table in API.md 3.5 that the JSON alone shows, and
// what can never be changed.
func TestCorrect_FactJSONErrors(t *testing.T) {
	for _, c := range []struct{ fact, code, details string }{
		{`{"id": "f1", "context": 1}`, CodeInvalidRequest, "map[field:facts.f1.context reason:wrong_type value:1]"},
		{`{"id": "f1", "date": 20260309}`, CodeInvalidRequest, "map[field:facts.f1.date reason:wrong_type value:2.0260309e+07]"},
		{`{"id": "f1", "field": "next"}`, CodeFieldNotCorrectable, "map[field:facts.f1.field]"},
		{`{"id": "f1", "row": 2}`, CodeFieldNotCorrectable, "map[field:facts.f1.row]"},

		{`{"id": "f1", "remove": false}`, CodeInvalidRequest, "map[field:facts.f1.remove reason:wrong_type value:false]"},
		{`{"id": "f1", "remove": null}`, CodeInvalidRequest, "map[field:facts.f1.remove reason:wrong_type]"},
		{`{"id": "f1", "remove": "true"}`, CodeInvalidRequest, "map[field:facts.f1.remove reason:wrong_type value:true]"},
		{`{"id": "f1", "remove": true, "value": "1"}`, CodeInvalidRequest, "map[field:facts.f1.value reason:not_allowed]"},
		{`{"id": "f1", "remove": true, "name": "Hb"}`, CodeInvalidRequest, "map[field:facts.f1.name reason:not_allowed]"},
		{`{"id": "f1", "remove": true, "foo": 1}`, CodeInvalidRequest, "map[field:facts.f1.foo reason:unknown_field]"},

		{`{"remove": true}`, CodeInvalidRequest, "map[field:facts reason:required]"},
		{`{"unit": "mg", "row": 1}`, CodeInvalidRequest, "map[field:facts reason:required]"},
		{`{"id": "", "field": "next", "value": "Mai"}`, CodeInvalidRequest, "map[field:facts reason:required]"},
		{`{"field": "next", "value": "Mai", "remove": true}`, CodeInvalidRequest, "map[field:facts.remove reason:not_allowed]"},
		{`{"field": "next", "name": "Kontrolle", "value": "Mai"}`, CodeInvalidRequest, "map[field:facts.name reason:not_allowed]"},
		{`{"field": "next", "name": null, "value": "Mai"}`, CodeInvalidRequest, "map[field:facts.name reason:not_allowed]"},
		{`{"field": null, "value": "Mai"}`, CodeInvalidRequest, "map[field:facts.field reason:required]"},
		{`{"field": 1, "value": "Mai"}`, CodeInvalidRequest, "map[field:facts.field reason:wrong_type value:1]"},
		{`{"name": null, "value": "Mai"}`, CodeInvalidRequest, "map[field:facts.name reason:required]"},
		{`{"name": 1, "value": "Mai"}`, CodeInvalidRequest, "map[field:facts.name reason:wrong_type value:1]"},
		{`{"name": "x", "value": null}`, CodeInvalidRequest, "map[field:facts.value reason:required]"},
		{`{"name": "x", "value": 1}`, CodeInvalidRequest, "map[field:facts.value reason:wrong_type value:1]"},
		{`{"name": "x", "value": "1", "unit": 1}`, CodeInvalidRequest, "map[field:facts.unit reason:wrong_type value:1]"},
		{`{"name": "x", "value": "1", "row": "2"}`, CodeInvalidRequest, "map[field:facts.row reason:wrong_type value:2]"},
		{`{"name": "x", "value": "1", "row": 1.5}`, CodeInvalidRequest, "map[field:facts.row reason:wrong_type value:1.5]"},
		{`{"name": "x", "value": "1", "row": null}`, CodeInvalidRequest, "map[field:facts.row reason:wrong_type]"},
		{`{"name": "x", "value": "1", "flag": "H"}`, CodeInvalidRequest, "map[field:facts.flag reason:unknown_field]"},
	} {
		t.Run(c.fact, func(t *testing.T) {
			fc := &fakeCorrector{}
			a := checkError(t, correct(t, fc, correctionID, `{"facts": [`+c.fact+`]}`), 400, c.code)
			if got := details(a); got != c.details {
				t.Errorf("details = %s, want %s", got, c.details)
			}
			if fc.called || a.Error.Message == "" {
				t.Errorf("service called %v, message %q", fc.called, a.Error.Message)
			}
		})
	}
}

// details.min comes with out_of_range (API.md, reasons for field errors).
func TestCorrect_RowOutOfRange(t *testing.T) {
	_, _, err := core.Correct(core.Entry{Module: "health", Type: "doctor_letter"},
		core.Change{Facts: []core.FactChange{{Name: ptr("x"), Value: ptr("1"), Row: new(int)}}}, time.Now())
	a := checkError(t, correct(t, &fakeCorrector{err: err}, correctionID, `{"facts": [{"name": "x", "value": "1", "row": 0}]}`), 400, CodeInvalidRequest)
	if got := details(a); got != "map[field:facts.row min:1 reason:out_of_range value:0]" {
		t.Errorf("details = %s", got)
	}
}

func TestParseChange_Facts(t *testing.T) {
	two := 2
	got, err := parseChange([]byte(`{"facts": [
		{"id": "f1", "context": "urine", "date": null},
		{"id": "f2", "remove": true},
		{"field": "next", "value": "Mai", "row": 2, "date": "2026-03-09", "context": null, "unit": null},
		{"name": "Ferritin", "value": "18", "unit": "µg/l"}]}`))
	if err != nil {
		t.Fatal(err)
	}
	null := core.Nullable{Set: true}
	value := func(s string) core.Nullable { return core.Nullable{Set: true, Value: &s} }
	want := []core.FactChange{
		{ID: "f1", Context: value("urine"), Date: null},
		{ID: "f2", Remove: true},
		{Field: ptr("next"), Value: ptr("Mai"), Row: &two, Date: value("2026-03-09"), Context: null, Unit: null},
		{Name: ptr("Ferritin"), Value: ptr("18"), Unit: value("µg/l")},
	}
	if !reflect.DeepEqual(got.Facts, want) {
		t.Errorf("got %+v, want %+v", got.Facts, want)
	}
}

// exampleCorrector corrects the infusion card with the real rules. Its check
// against the original is the one of the example: today a value without a
// printed name is never found (check-by-kind changes that).
type exampleCorrector struct{ verification core.Verification }

func (c exampleCorrector) Correct(_ context.Context, _, _ string, ch core.Change) (core.Entry, error) {
	e, _, err := core.Correct(infusionCard(), ch, time.Date(2026, 12, 30, 9, 31, 12, 0, time.UTC))
	e.Verification = c.verification
	return e, err
}

// Request and answer are the example of the contract.
func TestCorrect_Example(t *testing.T) {
	file, err := os.ReadFile("../../../docs/examples/patch_infusion_card.json")
	if err != nil {
		t.Fatal(err)
	}
	var example struct{ Request, Response json.RawMessage }
	if err := json.Unmarshal(file, &example); err != nil {
		t.Fatal(err)
	}

	v := infusionCard().Verification
	checked := time.Date(2026, 12, 30, 9, 31, 12, 0, time.UTC)
	v.CheckedAt, v.Confirmed, v.Corrected = &checked, 12, 4
	for i := range v.Fields {
		switch f := &v.Fields[i]; f.Field {
		case "facts.f8", "facts.f9", "facts.f10":
			f.Status = core.FieldCorrectedConfirmed
		case "facts.f11": // removed; the added value comes in its place
			*f = core.FieldCheck{Field: "facts.f12", Status: core.FieldCorrectedConfirmed, Source: core.SourcePDFText,
				Locations: []core.Location{{Page: 1, Box: core.Box{X: 0.2176, Y: 0.3264, W: 0.0841, H: 0.011}}}}
		}
	}
	router := NewRouter(withTestUser(Dependencies{DB: fakePinger{}, Corrector: exampleCorrector{v}}))
	rec := httptest.NewRecorder()
	router.ServeHTTP(rec, authorized(jsonRequest(http.MethodPatch, "/api/v1/entries/"+infusionCard().ID, string(example.Request))))
	if rec.Code != http.StatusOK {
		t.Fatalf("status %d: %s", rec.Code, rec.Body)
	}
	var got, want any
	if err := errors.Join(json.Unmarshal(rec.Body.Bytes(), &got), json.Unmarshal(example.Response, &want)); err != nil {
		t.Fatal(err)
	}
	for _, d := range differences("", got, want) {
		t.Errorf("patch_infusion_card.json%s", d)
	}
}

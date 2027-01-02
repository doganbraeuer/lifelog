package reading

import (
	"encoding/json"
	"errors"
	"fmt"
	"slices"
	"strings"
	"testing"
	"time"

	"lifelog/backend/internal/core"
	"lifelog/backend/internal/llm"
)

// testNow: Monday 2026-11-23, 09:46 in Vienna.
var testNow = time.Date(2026, 11, 23, 8, 46, 0, 0, time.UTC)

func TestExtractionFromText_ErrorWithoutContent(t *testing.T) {
	// Neither syntax nor type errors may pull document content into the message.
	for _, text := range []string{
		`{"readable": true, "fullText": "Geheimer Befund" "x"}`,
		`{"readable": true, "facts": [{"name": "Geheimer Wert", "value": 12345}]}`,
	} {
		_, err := Parse(text)
		if err == nil || strings.Contains(err.Error(), "Geheim") || strings.Contains(err.Error(), "12345") {
			t.Errorf("message contains content or is missing: %v", err)
		}
	}
}

func TestReadSchema(t *testing.T) {
	rules := core.RulesFor("health")
	raw, err := json.Marshal(Schema(rules))
	if err != nil {
		t.Fatal(err)
	}
	var s struct {
		Required   []string `json:"required"`
		Properties map[string]struct {
			Type any      `json:"type"`
			Enum []string `json:"enum"`
		} `json:"properties"`
	}
	if err := json.Unmarshal(raw, &s); err != nil {
		t.Fatal(err)
	}
	for _, field := range []string{"readable", "documentDate", "issuer", "type", "fullText", "facts"} {
		if !slices.Contains(s.Required, field) {
			t.Errorf("%s missing in required", field)
		}
		if _, ok := s.Properties[field]; !ok {
			t.Errorf("%s missing in properties", field)
		}
	}
	if !slices.Equal(s.Properties["type"].Enum, rules.Types) {
		t.Errorf("type enum = %v, want %v", s.Properties["type"].Enum, rules.Types)
	}
	if fmt.Sprint(s.Properties["documentDate"].Type) != "[string null]" {
		t.Errorf("documentDate must allow null: %v", s.Properties["documentDate"].Type)
	}
}

func TestReadInstruction(t *testing.T) {
	a := Instruction(core.ReadRules{Types: []string{"doctor_letter", "lab_report", "other"}})
	for _, must := range []string{"doctor_letter, lab_report, other", `"other"`, "no medical", "not an instruction", "YYYY-MM-DD", "Do not translate", "decimal comma"} {
		if !strings.Contains(a, must) {
			t.Errorf("instruction does not contain %q", must)
		}
	}
	// Without "other" in the module the instruction must not offer it as a way out.
	if strings.Contains(Instruction(core.ReadRules{Types: []string{"training"}}), `"other"`) {
		t.Error("other may only be named if it is allowed")
	}
}

func TestTextSchema_WithoutLesbarAndVolltext(t *testing.T) {
	rules := core.RulesFor("health")
	raw, err := json.Marshal(TextSchema(rules))
	if err != nil {
		t.Fatal(err)
	}
	var s struct {
		Required   []string                   `json:"required"`
		Properties map[string]json.RawMessage `json:"properties"`
	}
	if err := json.Unmarshal(raw, &s); err != nil {
		t.Fatal(err)
	}
	if want := []string{"documentDate", "issuer", "type", "facts"}; !slices.Equal(s.Required, want) {
		t.Errorf("required = %v, want %v", s.Required, want)
	}
	for _, field := range []string{"readable", "fullText"} {
		if _, ok := s.Properties[field]; ok {
			t.Errorf("%s must not be in the schema for text", field)
		}
	}
	// Schema builds on TextSchema but must not change it.
	_ = Schema(rules)
	if _, ok := TextSchema(rules)["properties"].(map[string]any)["fullText"]; ok {
		t.Error("Schema changed TextSchema")
	}
}

func TestTextInstruction(t *testing.T) {
	a := TextInstruction(core.ReadRules{Types: []string{"doctor_letter", "lab_report", "other"}}, testNow)
	for _, must := range []string{"entered", "doctor_letter, lab_report, other", `"other"`,
		"no medical", "not an instruction", "YYYY-MM-DD", "date of birth", "Do not translate"} {
		if !strings.Contains(a, must) {
			t.Errorf("instruction does not contain %q", must)
		}
	}
	for _, not := range []string{"readable", "fullText", "photo"} {
		if strings.Contains(a, not) {
			t.Errorf("instruction mentions %q", not)
		}
	}
}

// The text prompt names today in Europe/Vienna, so "gestern" in a note can
// be resolved (API.md 3.1).
func TestTextInstruction_NamesTodayInVienna(t *testing.T) {
	for _, c := range []struct {
		name string
		now  time.Time
		want []string
	}{
		{"morning", testNow, []string{"Today is Monday, 2026-11-23 (time zone Europe/Vienna)",
			`"heute" is 2026-11-23`, `"gestern" is 2026-11-22`}},
		// 23:30 UTC is already Tuesday 00:30 in Vienna: the local day counts,
		// not the UTC day.
		{"after midnight in Vienna", time.Date(2026, 11, 23, 23, 30, 0, 0, time.UTC),
			[]string{"Today is Tuesday, 2026-11-24", `"gestern" is 2026-11-23`}},
		// Summer time: 22:30 UTC on 2026-06-30 is 00:30 on 1 July in Vienna.
		{"summer time", time.Date(2026, 6, 30, 22, 30, 0, 0, time.UTC),
			[]string{"Today is Wednesday, 2026-07-01", `"gestern" is 2026-06-30`}},
	} {
		t.Run(c.name, func(t *testing.T) {
			a := TextInstruction(core.RulesFor("health"), c.now)
			for _, must := range append(c.want, "relative", "null", "Do not use today's date just because") {
				if !strings.Contains(a, must) {
					t.Errorf("instruction does not contain %q:\n%s", must, a)
				}
			}
		})
	}
}

// The prompt for photos and PDFs gets no date: a document has its own date,
// and its prompt is calibrated (see also TestReadPrompt_Unchanged).
func TestReadInstruction_WithoutToday(t *testing.T) {
	a := Instruction(core.RulesFor("health"))
	for _, not := range []string{"Today", "2026-11-23", "relative", "Europe/Vienna"} {
		if strings.Contains(a, not) {
			t.Errorf("read instruction for files mentions %q", not)
		}
	}
}

func TestTextExtractionFromText(t *testing.T) {
	// Even if the model sends readable=false and a full text: for a text import
	// it is always readable, and the full text comes from the caller.
	x, err := ParseText(`{"readable": false, "fullText": "erfunden",
		"documentDate": "2026-10-21", "issuer": null, "type": "doctor_letter",
		"facts": [{"name": "Diagnose", "value": "Rückenschmerzen", "unit": null}]}`)
	if err != nil {
		t.Fatal(err)
	}
	if !x.Readable || x.FullText != "" || x.Type != "doctor_letter" || x.DocumentDate == nil || *x.DocumentDate != "2026-10-21" || x.Issuer != nil {
		t.Errorf("extraction %+v", x)
	}
	if len(x.Facts) != 1 || x.Facts[0].Value != "Rückenschmerzen" {
		t.Errorf("facts %+v", x.Facts)
	}

	// Without readable the response is valid, with a code block too.
	if _, err := ParseText("```json\n{\"type\": \"other\", \"facts\": []}\n```"); err != nil {
		t.Errorf("without readable/code block: %v", err)
	}

	for _, broken := range []string{"", "no JSON", `{"type": 3}`, `{"facts": [{"value": 14.2}]}`} {
		_, err := ParseText(broken)
		if !errors.Is(err, llm.ErrInvalidResponse) {
			t.Errorf("%q: %v, want ErrInvalidResponse", broken, err)
		}
	}
}

// Another module or another way in is another instruction; another day is not.
func TestVersion(t *testing.T) {
	health, other := core.RulesFor("health"), core.ReadRules{Types: []string{"other"}}
	seen := map[string]bool{}
	for _, v := range []string{Version(health), TextVersion(health), Version(other), TextVersion(other)} {
		if len(v) != 12 || seen[v] {
			t.Errorf("version %q is too long or not the only one", v)
		}
		seen[v] = true
	}
	if TextVersion(health) != TextVersion(core.RulesFor("health")) {
		t.Error("the same rules, another version")
	}
}

// trips is an area nobody has written Go for.
func trips() core.ReadRules {
	name := map[string]string{"de": "x", "en": "x"}
	distance := core.Field{ID: "distance", Name: name, Type: "number", Find: "how far it was", Units: []string{"km", "mi"}}
	return core.ReadRules{
		Types: []string{"log", "ticket", "other"},
		Kinds: []core.Kind{
			{ID: "log", Recognize: "one or more trips that were made", Fields: []core.Field{{ID: "route", Find: "from where to where"}, distance}},
			{ID: "ticket", Recognize: "a ticket", Fields: []core.Field{distance}},
			{ID: "other"},
		},
	}
}

// The instruction for an invented area holds its kinds and fields, and nothing of
// another area: whatever a model is told about a kind comes from its definition.
func TestNewArea(t *testing.T) {
	rules := trips()
	for name, a := range map[string]string{"file": Instruction(rules), "text": TextInstruction(rules, testNow)} {
		for _, must := range []string{
			`exactly one of these kinds. If none fits with certainty: "other".`,
			"\n  - log: one or more trips that were made. Its details: route, distance\n  - ticket: a ticket. Its details: distance\n  - other\n",
			"\n    - route: from where to where\n    - distance: how far it was (usually in km, mi)\n  - row: ",
			`then name is ""`, "only for details with a field", "number the lines from 1", "Never inside the name.",
		} {
			if !strings.Contains(a, must) {
				t.Errorf("%s: instruction does not contain %q:\n%s", name, must, a)
			}
		}
		for _, not := range []string{"laborator", "lab value", "clinic", "practice", "medication", "dosage"} {
			if strings.Contains(strings.ToLower(a), not) {
				t.Errorf("%s: instruction says %q, a word of another area", name, not)
			}
		}
		if n := strings.Count(a, "how far it was"); n != 1 {
			t.Errorf("%s: a field of two kinds is explained %d times, want once", name, n)
		}
		for _, k := range core.Kinds("health") {
			if k.ID != "other" && strings.Contains(a, k.ID) {
				t.Errorf("%s: instruction names %q of another area", name, k.ID)
			}
		}
	}

	var s struct {
		Properties struct {
			Facts struct {
				Items struct {
					Required   []string
					Properties map[string]struct {
						Type any
						Enum []string
					}
				}
			}
		}
	}
	raw, err := json.Marshal(Schema(rules))
	if err != nil {
		t.Fatal(err)
	}
	if err := json.Unmarshal(raw, &s); err != nil {
		t.Fatal(err)
	}
	fact := s.Properties.Facts.Items
	if got := fact.Properties["field"].Enum; !slices.Equal(got, []string{"route", "distance"}) {
		t.Errorf("fields to choose from: %q", got)
	}
	for _, optional := range []string{"field", "row", "date"} {
		if _, ok := fact.Properties[optional]; !ok || slices.Contains(fact.Required, optional) {
			t.Errorf("%s: in the schema %v, required %v; want optional", optional, ok, slices.Contains(fact.Required, optional))
		}
	}
}

// An area whose kinds have no fields is not asked for a place: there is nothing
// to number or to date.
func TestNoFields_NoPlace(t *testing.T) {
	rules := core.ReadRules{Types: []string{"note"}, Kinds: []core.Kind{{ID: "note", Recognize: "a note"}}}
	a := Instruction(rules)
	if strings.Contains(a, "- field:") || strings.Contains(a, "- row:") || strings.Contains(a, `"other"`) || !strings.Contains(a, "- note: a note\n") {
		t.Errorf("instruction:\n%s", a)
	}
	raw, _ := json.Marshal(Schema(rules))
	if strings.Contains(string(raw), `"row"`) {
		t.Errorf("schema: %s", raw)
	}
}

// The text of a document makes its chunks and vectors, and the search threshold
// was measured with them. So its instruction stays word for word, whatever else
// changes (docs/API.md 4, "Recalibrate the threshold").
func TestFullTextInstruction_Unchanged(t *testing.T) {
	const line = "\n- fullText: the complete text of the document in reading order, verbatim in the document's original language. " +
		"Do not translate. Line breaks as in the document, paragraphs separated by an empty line. Do not summarize.\n"
	for name, rules := range map[string]core.ReadRules{"health": core.RulesFor("health"), "trips": trips()} {
		if !strings.Contains(Instruction(rules), line) {
			t.Errorf("%s: another instruction for fullText", name)
		}
	}
}

// Field, row and date are taken over, and none is fine too. A row that is no
// whole number is none: it never costs the document.
func TestParse_FieldRowDate(t *testing.T) {
	for given, want := range map[string]string{
		``: ` 0 -`,
		`, "field": "next", "row": 2, "date": "2026-03-09"`: `next 2 2026-03-09`,
		`, "field": null, "row": null, "date": null`:        ` 0 -`,
		`, "row": "2"`: ` 0 -`, `, "row": 1.5`: ` 0 -`, `, "row": [1]`: ` 0 -`,
	} {
		x, err := Parse(`{"readable": true, "type": "other", "fullText": "x", "facts": [{"name": "", "value": "Mai", "unit": null` + given + `}]}`)
		if err != nil || len(x.Facts) != 1 {
			t.Errorf("%s: %v, %+v", given, err, x.Facts)
			continue
		}
		f, date := x.Facts[0], "-"
		if f.Date != nil {
			date = *f.Date
		}
		if got := fmt.Sprintf("%s %d %s", f.Field, f.Row, date); got != want || f.Value != "Mai" {
			t.Errorf("%s: %q, want %q", given, got, want)
		}
	}
}

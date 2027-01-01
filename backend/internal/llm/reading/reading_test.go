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

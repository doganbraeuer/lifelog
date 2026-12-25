package gemini

import (
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"fmt"
	"slices"
	"strings"
	"testing"
	"time"

	"lifelog/backend/internal/core"
)

// Three reports as a model reads them, up to the charts: blood, blood and
// urine on one page, urine. Values of the same name and unit from blood and
// from urine are never in one chart.
func TestContexts_BloodAndUrineApart(t *testing.T) {
	var entries []core.Entry
	for _, r := range []struct{ id, date, facts string }{
		{"blood", "2026-10-20", "Kreatinin 0,95 mg/dl blood; Natrium 140 mmol/l blood; Albumin 4,4 g/dl blood"},
		{"mixed", "2026-11-03", "Kreatinin 0,92 mg/dl blood; Natrium 139 mmol/l blood; Kreatinin 98 mg/dl urine; Natrium 120 mmol/l urine; Albumin 18 mg/l urine"},
		{"urine", "2026-11-17", "Kreatinin 110 mg/dl urine; Natrium 95 mmol/l urine; Albumin 24 mg/l urine"},
	} {
		var facts []string
		for f := range strings.SplitSeq(r.facts, "; ") {
			p := strings.Fields(f)
			facts = append(facts, fmt.Sprintf(`{"name": %q, "value": %q, "unit": %q, "flag": null, "reference": null, "context": %q}`, p[0], p[1], p[2], p[3]))
		}
		x, err := extractionFromText(fmt.Sprintf(`{"readable": true, "documentDate": %q, "issuer": null, "type": "lab_report", "fullText": "x", "facts": [%s]}`,
			r.date, strings.Join(facts, ", ")))
		if err != nil {
			t.Fatal(err)
		}
		e, _, err := core.CheckExtraction(x, core.DefaultModule)
		if err != nil {
			t.Fatal(err)
		}
		now := time.Now()
		e.ID, e.Status, e.ReviewedAt = r.id, core.EntryReady, &now
		entries = append(entries, e)
	}
	var got []string
	for _, s := range core.BuildSeries(entries) {
		line := s.Name + ":"
		for _, p := range s.Points {
			line += " " + p.EntryID + " " + p.Value
		}
		got = append(got, line)
	}
	// The one albumin from blood is no chart of its own.
	want := []string{
		"Albumin (Urin): mixed 18 urine 24",
		"Kreatinin: blood 0,95 mixed 0,92", "Kreatinin (Urin): mixed 98 urine 110",
		"Natrium: blood 140 mixed 139", "Natrium (Urin): mixed 120 urine 95",
	}
	if !slices.Equal(got, want) {
		t.Errorf("charts\n%s\nwant\n%s", strings.Join(got, "\n"), strings.Join(want, "\n"))
	}
}

// The model has to choose one of the module's contexts for every value, in a
// file and in a text.
func TestContexts_AskedForEveryValue(t *testing.T) {
	rules := core.RulesFor("health")
	for name, r := range map[string]struct {
		instruction string
		schema      map[string]any
	}{
		"file": {readInstruction(rules), readSchema(rules)},
		"text": {textInstruction(rules, testNow), textSchema(rules)},
	} {
		raw, err := json.Marshal(r.schema)
		if err != nil {
			t.Fatal(err)
		}
		var s struct {
			Properties struct {
				Facts struct {
					Items struct {
						Required   []string
						Properties struct{ Context struct{ Enum []string } }
					}
				}
			}
		}
		if err := json.Unmarshal(raw, &s); err != nil {
			t.Fatal(err)
		}
		fact := s.Properties.Facts.Items
		if want := []string{"blood", "urine", "other", "none"}; !slices.Equal(fact.Properties.Context.Enum, want) || !slices.Contains(fact.Required, "context") {
			t.Errorf("%s: context %v, required %v; want %v, required", name, fact.Properties.Context.Enum, fact.Required, want)
		}
		if want := "blood (blood, serum or plasma), urine (urine, also a urine test strip), other ("; !strings.Contains(r.instruction, want) {
			t.Errorf("%s: instruction does not contain %q", name, want)
		}
	}
}

// A module without contexts gets the instruction and the schema from before
// they existed.
func TestContexts_ModuleWithoutThem(t *testing.T) {
	rules := core.ReadRules{Types: core.AllowedTypes("health")}
	schema, err := json.Marshal(readSchema(rules))
	if err != nil {
		t.Fatal(err)
	}
	sum := sha256.Sum256(append([]byte(readInstruction(rules)+"\n"), schema...))
	if got := hex.EncodeToString(sum[:]); got != "7c98cafb17373475194af709725689e03207cc60eefda8373d0cd9b76580cda0" {
		t.Errorf("another instruction than before the contexts (SHA-256 %s)", got)
	}
}

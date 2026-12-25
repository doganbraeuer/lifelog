package core

import (
	"fmt"
	"testing"
	"time"
)

func contextFact(name, value, unit, context string) ExtractedFact {
	return ExtractedFact{Name: name, Value: value, Unit: &unit, Context: context}
}

// contextEntry is the entry from a reading, reviewed by the user.
func contextEntry(t *testing.T, module, id, date string, facts ...ExtractedFact) Entry {
	t.Helper()
	e, _, err := CheckExtraction(Extraction{Readable: true, DocumentDate: &date, Type: "other", FullText: "x", Facts: facts}, module)
	if err != nil {
		t.Fatal(err)
	}
	now := time.Now()
	e.ID, e.Status, e.ReviewedAt = id, EntryReady, &now
	return e
}

func seriesText(list []Series) string {
	s := ""
	for _, x := range list {
		s += x.Name + ":"
		for _, p := range x.Points {
			s += " " + p.EntryID + "=" + p.Value
		}
		s += "\n"
	}
	return s
}

// The label stands behind the name, unless the name already says it. The ID
// is stored with the value; an answer outside the list counts as none given.
func TestContext_NameAndID(t *testing.T) {
	for _, c := range []struct{ name, context, want, wantID string }{
		{"Kreatinin", "urine", "Kreatinin (Urin)", "urine"},
		{"Kreatinin", "blood", "Kreatinin", "blood"},
		{"Blutdruck", "none", "Blutdruck", "none"},
		{"Kreatinin", "", "Kreatinin", ""},
		{"Kreatinin", "Urine", "Kreatinin", ""},
		{"Kreatinin (Urin)", "urine", "Kreatinin (Urin)", "urine"},
		{"Kreatinin im Harn", "urine", "Kreatinin im Harn", "urine"},
		{"Kreatinin im 24h-Urin", "urine", "Kreatinin im 24h-Urin", "urine"},
		{"Urin-Kreatinin", "urine", "Urin-Kreatinin", "urine"},
		{"Harnstoff", "urine", "Harnstoff (Urin)", "urine"},
		{"Taurin", "urine", "Taurin (Urin)", "urine"},
		{"Harnstoff", "blood", "Harnstoff", "blood"},
		{"Calprotectin", "other", "Calprotectin (anderes Material)", "other"},
		{"Calprotectin im Stuhl", "other", "Calprotectin im Stuhl", "other"},
	} {
		f := contextEntry(t, "health", "e", "2026-11-03", contextFact(c.name, "1", "mg/l", c.context)).Facts[0]
		if f.Name != c.want || f.Context != c.wantID {
			t.Errorf("%s, %q: name %q, context %q; want %q, %q", c.name, c.context, f.Name, f.Context, c.want, c.wantID)
		}
	}
}

// Nothing here knows blood and urine: another module has contexts of its own,
// or none; then the names stay as printed, whatever the model answers.
func TestContext_OtherModules(t *testing.T) {
	for module, contexts := range map[string][]Context{
		"label": {{ID: "per_100g"}, {ID: "per_portion", Label: "pro Portion"}},
		"plain": nil,
	} {
		moduleTypes[module], moduleContexts[module] = []string{"other"}, contexts
		t.Cleanup(func() { delete(moduleTypes, module); delete(moduleContexts, module) })
		var entries []Entry
		for i := range 2 {
			entries = append(entries, contextEntry(t, module, fmt.Sprint("e", i), fmt.Sprintf("2026-11-0%d", i+1),
				contextFact("Fett", "12", "g", "per_100g"), contextFact("Fett", "3,6", "g", "per_portion")))
		}
		// Two values with one name in one entry are ambiguous: no series.
		want := map[string]string{"label": "Fett: e0=12 e1=12\nFett (pro Portion): e0=3,6 e1=3,6\n", "plain": ""}[module]
		if got := seriesText(BuildSeries(entries)); got != want {
			t.Errorf("%s: got\n%swant\n%s", module, got, want)
		}
	}
}

// Two models that read the sections in another order still agree, and so does
// a second model that gives no context.
func TestContext_TwoModels(t *testing.T) {
	blood, urine := contextFact("Kreatinin", "0,92", "mg/dl", "blood"), contextFact("Kreatinin", "98", "mg/dl", "urine")
	bare := urine
	bare.Context = ""
	first := contextEntry(t, "health", "a", "2026-11-03", blood, urine)
	for name, second := range map[string]Entry{
		"other order": contextEntry(t, "health", "b", "2026-11-03", urine, blood),
		"no context":  contextEntry(t, "health", "c", "2026-11-03", blood, bare),
	} {
		if c := CompareReadings(first, second, "m"); len(c.Agreed) != 3 || c.Extra != 0 {
			t.Errorf("%s: agreed %v, extra %d; want the date and both values", name, c.Agreed, c.Extra)
		}
	}
}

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
	return contextEntryFrom(t, module, id, date, "x", facts...)
}

// contextEntryFrom: the same, with the text of the document.
func contextEntryFrom(t *testing.T, module, id, date, text string, facts ...ExtractedFact) Entry {
	t.Helper()
	e, _, err := CheckExtraction(Extraction{Readable: true, DocumentDate: &date, Type: "other", FullText: text, Facts: facts}, module)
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
		f := contextEntryFrom(t, "health", "e", "2026-11-03", "Material: Stuhlprobe", contextFact(c.name, "1", "mg/l", c.context)).Facts[0]
		if f.Name != c.want || f.Context != c.wantID {
			t.Errorf("%s, %q: name %q, context %q; want %q, %q", c.name, c.context, f.Name, f.Context, c.want, c.wantID)
		}
	}
}

// Flash-Lite said "other" for the blood pressure in a letter and for an
// infusion in a note (docs/ocr/2026-12-26-kinds.md). Without a material in the
// document that is no answer: the name stays, and the value stays in its chart.
func TestContext_OtherMaterialIsNamed(t *testing.T) {
	for _, c := range []struct{ text, name, want string }{
		{"Blutdruck 124/78 mmHg, Puls 66/min.", "Blutdruck", "Blutdruck"},
		{"03.11.2026 Infusion Vitamin C 7,5 g, Dr. Probe", "Infusion Vitamin C", "Infusion Vitamin C"},
		{"Appetit gut, Stuhlgang unauffällig. Blutdruck 124/78 mmHg", "Blutdruck", "Blutdruck"},
		{"Kommt im Rollstuhl. Liquorräume normal weit, Speicheldrüsen frei. Puls 66/min", "Puls", "Puls"},
		// Materials that are no words of the context on purpose, because
		// ordinary letters have them: "Haar", "Schweiß", "Fruchtwasser", "semen".
		{"Haarausfall seit Mai. Puls 66/min", "Puls", "Puls"},
		{"Kein Nachtschweiß, kein Fieber. Puls 66/min", "Puls", "Puls"},
		{"Fruchtwasser unauffällig. Blutdruck 124/78 mmHg", "Blutdruck", "Blutdruck"},
		{"Glukosemenge im Tagesprofil besprochen. Puls 66/min", "Puls", "Puls"},
		{"Please send the invoice for reimbursement. Pulse 66/min", "Pulse", "Pulse"},
		{"Stuhlgang breiig. Calprotectin im Stuhl: 45 µg/g", "Calprotectin", "Calprotectin (anderes Material)"},
		{"STUHLDIAGNOSTIK\nCalprotectin 45 µg/g", "Calprotectin", "Calprotectin (anderes Material)"},
		{"Glucose (Liquor) 62 mg/dl", "Glucose", "Glucose (anderes Material)"},
		{"Nasenabstrich: negativ", "SARS-CoV-2", "SARS-CoV-2 (anderes Material)"},
	} {
		f := contextEntryFrom(t, "health", "e", "2026-11-03", c.text, contextFact(c.name, "1", "", "other")).Facts[0]
		if f.Name != c.want || (f.Context == "other") != (c.want != c.name) {
			t.Errorf("%q: name %q, context %q; want %q", c.text, f.Name, f.Context, c.want)
		}
	}
	letter := contextEntryFrom(t, "health", "a", "2026-09-17", "Blutdruck 124/78 mmHg", contextFact("Blutdruck", "124/78", "mmHg", "other"))
	diary := contextEntryFrom(t, "health", "b", "2026-11-16", "Blutdruck 128/82 mmHg", contextFact("Blutdruck", "128/82", "mmHg", "none"))
	if got, want := seriesText(BuildSeries([]Entry{letter, diary})), "Blutdruck: a=124/78 b=128/82\n"; got != want {
		t.Errorf("chart: got %q, want %q", got, want)
	}
}

// Nothing here knows blood and urine: another module has contexts of its own,
// or none; then the names stay as printed, whatever the model answers.
func TestContext_OtherModules(t *testing.T) {
	for module, contexts := range map[string]string{
		"label": `{"id": "per_100g", "name": {"de": "pro 100 g", "en": "per 100 g"}, "hint": "column per 100 g"},
			{"id": "per_portion", "name": {"de": "pro Portion", "en": "per portion"}, "hint": "column per portion", "label": "pro Portion"}`,
		"plain": "",
	} {
		withCatalog(t, map[string]string{
			module + "/area.json":  `{"id": "` + module + `", "kinds": ["other"], "contexts": [` + contexts + `]}`,
			module + "/other.json": running["running/other.json"],
		})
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

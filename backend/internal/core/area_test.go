package core

import (
	"errors"
	"slices"
	"testing"
	"time"
)

// A new module needs files and no code: running, from the request to the chart,
// through the functions every other package uses.
func TestNewArea(t *testing.T) {
	if _, err := CheckModule("running"); !errors.Is(err, ErrUnknownModule) {
		t.Fatalf("running exists outside this test: %v", err)
	}
	withCatalog(t, running)

	if module, err := CheckModule("running"); err != nil || module != "running" {
		t.Errorf("module %q, %v", module, err)
	}
	if got := Modules(); !slices.Equal(got, []string{"health", "running"}) {
		t.Errorf("modules %v", got)
	}
	if got := AllowedTypes("running"); !slices.Equal(got, []string{"log", "other"}) {
		t.Errorf("types %v", got)
	}
	if TypeAllowed("health", "log") || TypeAllowed("running", "lab_report") {
		t.Error("a type counts in another module")
	}
	for lang, want := range map[string]string{"de": "Lauftagebuch", "en": "Running log", "fr": "Running log"} {
		if got := TypeName("running", "log", lang); got != want {
			t.Errorf("%s: name %q, want %q", lang, got, want)
		}
	}

	rules := RulesFor("running")
	var contexts []string
	for _, c := range rules.Contexts {
		contexts = append(contexts, c.ID+" "+c.Name["de"]+" "+c.Name["en"])
	}
	if want := []string{"training Training Training", "race Wettkampf Race", "none  "}; !slices.Equal(contexts, want) {
		t.Errorf("contexts %q, want %q", contexts, want)
	}

	// Two pages of a log, each with a run in training and one in a race. They
	// print "/km" for min/km, which only the settings of the module know.
	var entries []Entry
	for i, page := range []struct{ date, training, race string }{{"2026-11-03", "5:42", "4:58"}, {"2026-11-10", "5:36", "4:51"}} {
		min := "min/km"
		x := Extraction{Readable: true, DocumentDate: &page.date, Type: "log", FullText: "Pace " + page.training + " min/km\nStartnummer 77\nPace " + page.race + " min/km",
			Facts: []ExtractedFact{
				{Name: "Pace", Value: page.training, Unit: &min, Context: "training"},
				{Name: "Pace", Value: page.race, Unit: &min, Context: "race"},
			}}
		e, missing, err := CheckExtraction(x, "running")
		if err != nil || len(missing) > 0 {
			t.Fatal(err, missing)
		}
		e.ID, e.Status = string(rune('a'+i)), EntryReady
		e.Verification = Verify(e, ocrPage("Pace "+page.training+" /km", "Startnummer 77", "Pace Wettkampf "+page.race+" /km"), time.Now())
		entries = append(entries, e)
	}
	if got, want := seriesText(BuildSeries(entries)), "Pace: a=5:42 b=5:36\nPace (Wettkampf): a=4:58 b=4:51\n"; got != want {
		t.Errorf("chart: got\n%swant\n%s", got, want)
	}
	// "Ziel" is a reference label of the module: what follows is no result.
	if aim := (Fact{Name: "Pace", Value: "5:30", Unit: ptr("min/km")}); moduleConfirms("running", "Pace Ziel 5:30 /km", aim) || !moduleConfirms("running", "Pace 5:30 /km", aim) {
		t.Error("the aim of the day counts as the result, or the result does not")
	}
}

// A kind that is switched off is offered to nobody. An entry that has it, for
// example from before it was switched off, keeps it and its name.
func TestKindSwitchedOff(t *testing.T) {
	withCatalog(t, running)

	if TypeAllowed("running", "plan") || slices.Contains(AllowedTypes("running"), "plan") {
		t.Error("the kind is allowed")
	}
	rules := RulesFor("running")
	if slices.Contains(rules.Types, "plan") || slices.ContainsFunc(rules.Kinds, func(k Kind) bool { return k.ID == "plan" }) {
		t.Error("the kind is in the rules for the reading model")
	}
	var refused *ExtractionError
	if _, _, err := CheckExtraction(Extraction{Readable: true, Type: "plan", FullText: "x"}, "running"); !errors.As(err, &refused) || refused.Field != "type" {
		t.Errorf("answer of a model: %v", err)
	}
	log := Entry{ID: "a", Module: "running", Type: "log"}
	var wrong *CorrectionError
	if _, _, err := Correct(log, Change{Type: ptr("plan")}, time.Now()); !errors.As(err, &wrong) || wrong.Reason != FieldReasonUnknownValue ||
		wrong.Message != "Unbekannter Typ. Erlaubt sind log, other." {
		t.Errorf("correction to the kind: %v", err)
	}

	plan := Entry{ID: "b", Module: "running", Type: "plan"}
	corrected, changed, err := Correct(plan, Change{Issuer: Nullable{Set: true, Value: ptr("Verein Beispiel")}}, time.Now())
	if err != nil || corrected.Type != "plan" || !slices.Equal(changed, []string{"issuer"}) {
		t.Errorf("another correction: type %q, changed %v, %v", corrected.Type, changed, err)
	}
	if de, en := TypeName("running", "plan", "de"), TypeName("running", "plan", "en"); de != "Trainingsplan" || en != "Training plan" {
		t.Errorf("name %q, %q", de, en)
	}
}

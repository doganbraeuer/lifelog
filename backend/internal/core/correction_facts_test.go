package core

import (
	"errors"
	"reflect"
	"slices"
	"testing"
	"time"
)

// Context and own date of a fact, and adding and removing one (docs/API.md 3.5,
// "Kinds, own dates and added values").

// letterEntry is a doctor's letter: it has the fields reason, result, treatment
// and next. f4 was read without a value.
func letterEntry() Entry {
	return Entry{
		ID: "6727a1f3c2b4e5d6f7a8b9c0", Module: "health", Type: "doctor_letter",
		Facts: []Fact{
			{ID: "f1", Name: "Kreatinin", Value: "1,1", Unit: ptr("mg/dl")},
			{ID: "f2", Name: "Grund", Value: "Kontrolle", Field: "reason", Row: 1, Date: ptr("2026-03-09")},
			{ID: "f4", Name: "Ergebnis", Value: "", Field: "result"},
		},
		Corrections: []Correction{},
	}
}

func facts(changes ...FactChange) Change { return Change{Facts: changes} }

func factOf(t *testing.T, e Entry, id string) Fact {
	t.Helper()
	i := factIndex(e.Facts, id)
	if i < 0 {
		t.Fatalf("no fact %s in %+v", id, e.Facts)
	}
	return e.Facts[i]
}

// The label follows the context, the printed name stays, and the value moves to
// the other series.
func TestCorrect_Context(t *testing.T) {
	for _, c := range []struct {
		name, printed, was string // printed name and context as read
		to                 Nullable
		want               string // the name afterwards
	}{
		{"nothing said, urine", "Kreatinin", "", set("urine"), "Kreatinin (Urin)"},
		{"blood, urine", "Kreatinin", "blood", set("urine"), "Kreatinin (Urin)"},
		{"urine, blood", "Kreatinin (Urin)", "urine", set("blood"), "Kreatinin"},
		{"urine, nothing", "Kreatinin (Urin)", "urine", remove, "Kreatinin"},
		{"urine, other", "Kreatinin (Urin)", "urine", set("other"), "Kreatinin (anderes Material)"},
		{"the name says urine itself", "Kreatinin im Harn", "", set("urine"), "Kreatinin im Harn"},
		{"and keeps it", "Kreatinin im Harn", "urine", set("blood"), "Kreatinin im Harn"},
	} {
		t.Run(c.name, func(t *testing.T) {
			e := letterEntry()
			e.Facts[0].Name, e.Facts[0].Context = c.printed, c.was
			updated, changed := mustCorrect(t, e, facts(FactChange{ID: "f1", Context: c.to}), t1)
			if f := factOf(t, updated, "f1"); f.Name != c.want || f.Context != strOrEmpty(c.to.Value) || f.Value != "1,1" {
				t.Errorf("fact %+v, want the name %q", f, c.want)
			}
			if !slices.Equal(changed, []string{"facts.f1.context"}) {
				t.Errorf("changed %q", changed)
			}
			checkCorrections(t, updated.Corrections, Correction{Field: "facts.f1.context", Recognized: nilIfEmpty(c.was), Corrected: c.to.Value, CorrectedAt: t1})

			// Back to what was read: as before, and no correction is left.
			back, _ := mustCorrect(t, updated, facts(FactChange{ID: "f1", Context: Nullable{Set: true, Value: nilIfEmpty(c.was)}}), t2)
			if !reflect.DeepEqual(back.Facts, e.Facts) || len(back.Corrections) != 0 {
				t.Errorf("back: %+v with %d corrections, want %+v", back.Facts[0], len(back.Corrections), e.Facts[0])
			}
		})
	}
}

func nilIfEmpty(s string) *string {
	if s == "" {
		return nil
	}
	return &s
}

// The model said that there is no context: for the user the same as no answer.
func TestCorrect_ContextNone(t *testing.T) {
	e := letterEntry()
	e.Facts[0].Context = "none"
	updated, changed := mustCorrect(t, e, facts(FactChange{ID: "f1", Context: remove}), t1)
	if len(changed) != 0 || len(updated.Corrections) != 0 {
		t.Errorf("changed %q, corrections %+v", changed, updated.Corrections)
	}
}

func TestCorrect_FactDate(t *testing.T) {
	e := letterEntry()
	updated, changed := mustCorrect(t, e, facts(FactChange{ID: "f1", Date: set(" 2026-03-10 ")}, FactChange{ID: "f2", Date: set("2026-03-10")}), t1)
	if !slices.Equal(changed, []string{"facts.f1.date", "facts.f2.date"}) {
		t.Errorf("changed %q", changed)
	}
	checkCorrections(t, updated.Corrections,
		Correction{Field: "facts.f1.date", Corrected: ptr("2026-03-10"), CorrectedAt: t1},
		Correction{Field: "facts.f2.date", Recognized: ptr("2026-03-09"), Corrected: ptr("2026-03-10"), CorrectedAt: t1})

	none, _ := mustCorrect(t, updated, facts(FactChange{ID: "f2", Date: remove}), t2)
	if factOf(t, none, "f2").Date != nil || text(none.Corrections[1].Recognized) != "2026-03-09" {
		t.Errorf("without a date: %+v, %+v", factOf(t, none, "f2"), none.Corrections)
	}
	back, _ := mustCorrect(t, none, facts(FactChange{ID: "f1", Date: remove}, FactChange{ID: "f2", Date: set("2026-03-09")}), t2)
	if !reflect.DeepEqual(back.Facts, e.Facts) || len(back.Corrections) != 0 {
		t.Errorf("back: %+v, %+v", back.Facts, back.Corrections)
	}
	if text(e.Facts[1].Date) != "2026-03-09" {
		t.Error("the input was changed")
	}
}

func TestCorrect_AddFact(t *testing.T) {
	row := 2
	for _, c := range []struct {
		name string
		add  FactChange
		want Fact
	}{
		{"by field", FactChange{Field: ptr("next"), Value: ptr(" in 3 Monaten ")},
			Fact{ID: "f5", Name: "Nächster Termin", Value: "in 3 Monaten", Field: "next"}},
		{"by name", FactChange{Name: ptr(" Ferritin "), Value: ptr("18"), Unit: set("µg/l")},
			Fact{ID: "f5", Name: "Ferritin", Value: "18", Unit: ptr("µg/l")}},
		{"with everything", FactChange{Field: ptr("result"), Value: ptr("3+"), Unit: set(" "), Context: set("urine"), Date: set("2026-03-09"), Row: &row},
			Fact{ID: "f5", Name: "Ergebnis (Urin)", Value: "3+", Field: "result", Row: 2, Date: ptr("2026-03-09"), Context: "urine"}},
		{"by name with a context", FactChange{Name: ptr("Kreatinin"), Value: ptr("98"), Context: set("urine"), Date: remove},
			Fact{ID: "f5", Name: "Kreatinin (Urin)", Value: "98", Context: "urine"}},
	} {
		t.Run(c.name, func(t *testing.T) {
			e := letterEntry()
			updated, changed := mustCorrect(t, e, facts(c.add), t1)
			if len(updated.Facts) != 4 || !reflect.DeepEqual(updated.Facts[3], c.want) {
				t.Errorf("facts %+v, want %+v at the end", updated.Facts, c.want)
			}
			if !slices.Equal(changed, []string{"facts.f5.value"}) {
				t.Errorf("changed %q", changed)
			}
			checkCorrections(t, updated.Corrections, Correction{Field: "facts.f5.value", Corrected: &c.want.Value, CorrectedAt: t1})
			if !reflect.DeepEqual(e, letterEntry()) {
				t.Error("the input was changed")
			}

			// The same request again, because the first answer got lost.
			again, changed := mustCorrect(t, updated, facts(c.add), t2)
			if len(changed) != 0 || !reflect.DeepEqual(again, updated) {
				t.Errorf("the same twice: changed %q, %+v", changed, again.Facts)
			}
		})
	}
}

// Only the same addition is stored once: anything else is another value, and
// one that equals a recognized value too, because a document can say it twice.
func TestCorrect_AddAlmostTheSame(t *testing.T) {
	first := FactChange{Name: ptr("Ferritin"), Value: ptr("18"), Unit: set("µg/l"), Date: set("2026-03-09")}
	e, _ := mustCorrect(t, letterEntry(), facts(first), t1)
	row := 1
	other := func(change func(*FactChange)) FactChange { c := first; change(&c); return c }
	for name, add := range map[string]FactChange{
		"name":       other(func(c *FactChange) { c.Name = ptr("Ferritin i.S.") }),
		"value":      other(func(c *FactChange) { c.Value = ptr("19") }),
		"unit":       other(func(c *FactChange) { c.Unit = Nullable{} }),
		"date":       other(func(c *FactChange) { c.Date = set("2026-03-10") }),
		"row":        other(func(c *FactChange) { c.Row = &row }),
		"context":    other(func(c *FactChange) { c.Context = set("blood") }),
		"recognized": {Name: ptr("Kreatinin"), Value: ptr("1,1"), Unit: set("mg/dl")},
	} {
		if updated, _ := mustCorrect(t, e, facts(add), t2); len(updated.Facts) != len(e.Facts)+1 {
			t.Errorf("%s: not added", name)
		}
	}
	twice, changed := mustCorrect(t, letterEntry(), facts(first, first), t1)
	if len(twice.Facts) != 4 || len(changed) != 1 {
		t.Errorf("twice in one request: %+v, changed %q", twice.Facts, changed)
	}
}

// An added value keeps its one correction: the value is the new one, and another
// unit, date or context adds none, because nothing was recognized there.
func TestCorrect_AddedFactLater(t *testing.T) {
	e, _ := mustCorrect(t, letterEntry(), facts(FactChange{Name: ptr("Kreatinin"), Value: ptr("98")}), t1)
	updated, changed := mustCorrect(t, e, facts(FactChange{ID: "f5", Value: ptr("89"), Unit: set("mg/dl"), Context: set("urine"), Date: set("2026-03-09")}), t2)
	if want := []string{"facts.f5.value", "facts.f5.unit", "facts.f5.context", "facts.f5.date"}; !slices.Equal(changed, want) {
		t.Errorf("changed %q, want %q", changed, want)
	}
	want := Fact{ID: "f5", Name: "Kreatinin (Urin)", Value: "89", Unit: ptr("mg/dl"), Context: "urine", Date: ptr("2026-03-09")}
	if f := factOf(t, updated, "f5"); !reflect.DeepEqual(f, want) {
		t.Errorf("fact %+v, want %+v", f, want)
	}
	checkCorrections(t, updated.Corrections, Correction{Field: "facts.f5.value", Corrected: ptr("89"), CorrectedAt: t2})
}

func TestCorrect_RemoveFact(t *testing.T) {
	e, _ := mustCorrect(t, letterEntry(), facts(
		FactChange{ID: "f1", Value: ptr("1,2")},
		FactChange{Field: ptr("next"), Value: ptr("Mai")},
		FactChange{Name: ptr("Ferritin"), Value: ptr("18")}), t1)

	updated, changed := mustCorrect(t, e, facts(FactChange{ID: "f5", Remove: true}), t2)
	if !slices.Equal(changed, []string{"facts.f5"}) || factIndex(updated.Facts, "f5") >= 0 || len(updated.Facts) != 4 {
		t.Errorf("changed %q, facts %+v", changed, updated.Facts)
	}
	checkCorrections(t, updated.Corrections,
		Correction{Field: "facts.f1.value", Recognized: ptr("1,1"), Corrected: ptr("1,2"), CorrectedAt: t1},
		Correction{Field: "facts.f6.value", Corrected: ptr("18"), CorrectedAt: t1})
	if len(e.Facts) != 5 || len(e.Corrections) != 3 {
		t.Error("the input was changed")
	}
	if _, _, err := Correct(updated, facts(FactChange{ID: "f5", Remove: true}), t2); !errors.Is(err, ErrFactNotFound) {
		t.Errorf("removed twice: %v, want ErrFactNotFound", err)
	}

	// The new ID is above every one the entry had when the request arrived, also
	// if the highest one is removed by it. An equal value is added again then.
	swapped, changed := mustCorrect(t, e, facts(FactChange{Name: ptr("Ferritin"), Value: ptr("18")}, FactChange{ID: "f6", Remove: true}), t2)
	if !slices.Equal(changed, []string{"facts.f6", "facts.f7.value"}) || factIndex(swapped.Facts, "f6") >= 0 || factOf(t, swapped, "f7").Value != "18" {
		t.Errorf("changed %q, facts %+v", changed, swapped.Facts)
	}
}

// What was recognized stays, also a value the model did not read and the user
// entered later: its recognized value is "", not missing.
func TestCorrect_RecognizedIsNotRemoved(t *testing.T) {
	e, _ := mustCorrect(t, letterEntry(), facts(FactChange{ID: "f4", Value: ptr("unauffällig")}), t1)
	for _, id := range []string{"f1", "f2", "f4"} {
		_, _, err := Correct(e, facts(FactChange{ID: id, Remove: true}), t2)
		var ce *CorrectionError
		if !errors.As(err, &ce) || ce.Kind != ErrFieldNotCorrectable || ce.Field != "facts."+id {
			t.Errorf("%s: %v", id, err)
		}
	}
}

// The kind after the request says which fields there are.
func TestCorrect_AddWithANewType(t *testing.T) {
	add := FactChange{Field: ptr("medicine"), Value: ptr("Musterol")}
	updated, changed := mustCorrect(t, letterEntry(), Change{Type: ptr("prescription"), Facts: []FactChange{add}}, t1)
	if updated.Type != "prescription" || !slices.Equal(changed, []string{"type", "facts.f5.value"}) || factOf(t, updated, "f5").Name != "Medikament" {
		t.Errorf("type %s, changed %q, facts %+v", updated.Type, changed, updated.Facts)
	}
	if f := factOf(t, updated, "f2"); f.Field != "reason" {
		t.Errorf("the field of a recognized value was lost: %+v", f)
	}

	_, _, err := Correct(letterEntry(), Change{Type: ptr("prescription"), Facts: []FactChange{{Field: ptr("next"), Value: ptr("Mai")}}}, t1)
	var ce *CorrectionError
	if !errors.As(err, &ce) || ce.Field != "facts.field" || ce.Reason != FieldReasonUnknownValue {
		t.Errorf("a field of the old type: %v", err)
	}
}

// Every case of the table in 3.5 that needs the entry; the others are wrong JSON
// (api: TestCorrect_FactJSONErrors). One wrong item and nothing changes.
func TestCorrect_FactErrors(t *testing.T) {
	zero := 0
	for _, c := range []struct {
		name   string
		fact   FactChange
		field  string
		reason FieldReason
		value  any
		min    int
	}{
		{"context", FactChange{ID: "f1", Context: set("stool")}, "facts.f1.context", FieldReasonUnknownValue, "stool", 0},
		{"no context is null, not none", FactChange{ID: "f1", Context: set("none")}, "facts.f1.context", FieldReasonUnknownValue, "none", 0},
		{"context of a new one", FactChange{Name: ptr("x"), Value: ptr("1"), Context: set("")}, "facts.context", FieldReasonUnknownValue, "", 0},
		{"date", FactChange{ID: "f1", Date: set("09.03.2026")}, "facts.f1.date", FieldReasonInvalidFormat, "09.03.2026", 0},
		{"no such day", FactChange{ID: "f1", Date: set("2026-02-30")}, "facts.f1.date", FieldReasonInvalidFormat, "2026-02-30", 0},
		{"date of a new one", FactChange{Name: ptr("x"), Value: ptr("1"), Date: set("morgen")}, "facts.date", FieldReasonInvalidFormat, "morgen", 0},
		{"unknown field", FactChange{Field: ptr("amount"), Value: ptr("1")}, "facts.field", FieldReasonUnknownValue, "amount", 0},
		{"empty name", FactChange{Name: ptr(" "), Value: ptr("1")}, "facts.name", FieldReasonRequired, " ", 0},
		{"no value", FactChange{Field: ptr("next")}, "facts.value", FieldReasonRequired, nil, 0},
		{"empty value", FactChange{Field: ptr("next"), Value: ptr(" ")}, "facts.value", FieldReasonRequired, " ", 0},
		{"row 0", FactChange{Field: ptr("next"), Value: ptr("Mai"), Row: &zero}, "facts.row", FieldReasonOutOfRange, 0, 1},
		{"nothing to change", FactChange{ID: "f1"}, "facts", FieldReasonNoChange, nil, 0},
	} {
		t.Run(c.name, func(t *testing.T) {
			e := letterEntry()
			updated, _, err := Correct(e, Change{Issuer: set("Ordination"), Facts: []FactChange{{Field: ptr("next"), Value: ptr("Juni")}, c.fact}}, time.Now())
			var ce *CorrectionError
			if !errors.As(err, &ce) || ce.Kind != ErrInvalidCorrection {
				t.Fatalf("err %v", err)
			}
			least := 0
			if ce.Min != nil {
				least = *ce.Min
			}
			if ce.Field != c.field || ce.Reason != c.reason || ce.Value != c.value || least != c.min || ce.Message == "" {
				t.Errorf("field %q, reason %q, value %v, min %d, message %q", ce.Field, ce.Reason, ce.Value, least, ce.Message)
			}
			if updated.ID != "" || !reflect.DeepEqual(e, letterEntry()) {
				t.Error("something changed")
			}
		})
	}
}

// f1 is not the beginning of f10: removing one value leaves the corrections of
// the others.
func TestCorrect_RemoveKeepsLongerIDs(t *testing.T) {
	var adds []FactChange
	for _, value := range []string{"a", "b", "c", "d", "e", "f", "g", "h", "i", "j"} {
		adds = append(adds, FactChange{Name: ptr("Notiz"), Value: ptr(value)})
	}
	e, _ := mustCorrect(t, Entry{ID: "x", Module: "health", Type: "other"}, facts(adds...), t1)
	updated, _ := mustCorrect(t, e, facts(FactChange{ID: "f1", Remove: true}), t2)
	if len(updated.Facts) != 9 || len(updated.Corrections) != 9 || !isAdded(updated, "f10") {
		t.Errorf("%d facts, %d corrections, f10 added: %v", len(updated.Facts), len(updated.Corrections), isAdded(updated, "f10"))
	}
}

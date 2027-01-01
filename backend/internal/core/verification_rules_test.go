package core

import (
	"testing"
	"time"
)

// moduleConfirms: does the row show the fact, for an entry of the module?
func moduleConfirms(module, row string, f Fact, others ...Fact) bool {
	f.ID = "f1"
	e := Entry{Module: module, Facts: append([]Fact{f}, others...)}
	return Verify(e, probePages(row), time.Now()).Fields[0].Status == FieldConfirmed
}

// A category the code has never heard of: its units come from its own settings,
// and without settings from the values of the entry. No shared code changes.
func TestVerify_UnitsOfAnotherModule(t *testing.T) {
	moduleRules["running"] = newCheckRules(checkSettings{
		UnitGroups: [][]string{{"min/km", "/km"}, {"bpm", "1/min", "S/min"}},
		Units:      []string{"km/h", "kcal", "m/s", "km"},
	})
	t.Cleanup(func() { delete(moduleRules, "running") })
	fact := func(name, value, unit string) Fact { return Fact{Name: name, Value: value, Unit: &unit} }

	for _, c := range []struct {
		row  string
		f    Fact
		want bool
	}{
		{"Tempo 12,4 km/h", fact("Tempo", "12,4", "km/h"), true},
		{"Pace 5:12 min/km", fact("Pace", "5:12", "min/km"), true},
		{"Puls 148 bpm", fact("Puls", "148", "bpm"), true},
		{"Puls 148 S/min", fact("Puls", "148", "bpm"), true}, // another spelling in its settings
		{"Energie 640 kcal", fact("Energie", "640", "kcal"), true},
		{"Tempo 12,4 km/h", fact("Tempo", "12,4", "m/s"), false},
		// Two units in the row: each belongs to the value beside it.
		{"Tempo 12,4 km/h 3,4 m/s", fact("Tempo", "12,4", "km/h"), true},
		{"Tempo 12,4 km/h 3,4 m/s", fact("Tempo", "12,4", "m/s"), false},
	} {
		if got := moduleConfirms("running", c.row, c.f); got != c.want {
			t.Errorf("%q, %s %s: confirmed %v, want %v", c.row, c.f.Value, *c.f.Unit, got, c.want)
		}
	}

	// Without settings only the entry's own units are known, in their own spelling.
	if !moduleConfirms("swimming", "Tempo 3,4 m/s", fact("Tempo", "3,4", "m/s")) {
		t.Error("the unit of the value itself does not count")
	}
	if moduleConfirms("swimming", "Zellen 5,2 10^9/l", fact("Zellen", "5,2", "G/l")) {
		t.Error("a spelling from the settings of another module counts")
	}
	if moduleConfirms("swimming", "Tempo 90 m 3,4 m/s", fact("Tempo", "90", "m/s"), fact("Bahn", "50", "m")) {
		t.Error("the unit of another value of the entry is not known")
	}
}

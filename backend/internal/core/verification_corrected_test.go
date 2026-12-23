package core

import "testing"

// The user can correct a value and its unit, but not the lab's mark. So the
// mark must not keep a corrected value unconfirmed: neither one the model
// missed nor one it read that is not printed. Everything else of the row
// rule stays.
func TestCorrect_LabMarkOfACorrectedFact(t *testing.T) {
	value := func(v string) Change { return Change{Facts: []FactChange{{ID: "f1", Value: ptr(v)}}} }
	unit := func(u string) Change {
		return Change{Facts: []FactChange{{ID: "f1", Unit: Nullable{Set: true, Value: ptr(u)}}}}
	}
	const marked, unmarked = "Kalium 5,4 H 3,5 - 5,1 mmol/l", "Kalium 5,4 3,5 - 5,1 mmol/l"
	kalium := func(value, unit, flag string) Fact {
		f := Fact{ID: "f1", Name: "Kalium", Value: value, Unit: ptr(unit)}
		if flag != "" {
			f.Flag = ptr(flag)
		}
		return f
	}
	tests := []struct {
		name          string
		row           string
		fact          Fact
		change        Change
		before, after string
	}{
		{"value, printed mark missed", marked, kalium("5,9", "mmol/l", ""), value("5,4"), FieldUnconfirmed, FieldCorrectedConfirmed},
		{"value, printed mark after the unit missed", "Kalium 5,4 mmol/l H 3,5 - 5,1", kalium("5,9", "mmol/l", ""), value("5,4"), FieldUnconfirmed, FieldCorrectedConfirmed},
		{"value, printed mark read", marked, kalium("5,9", "mmol/l", "H"), value("5,4"), FieldUnconfirmed, FieldCorrectedConfirmed},
		{"value, mark read that is not printed", unmarked, kalium("5,9", "mmol/l", "H"), value("5,4"), FieldUnconfirmed, FieldCorrectedConfirmed},
		{"value, another mark read than printed", marked, kalium("5,9", "mmol/l", "L"), value("5,4"), FieldUnconfirmed, FieldCorrectedConfirmed},
		{"value, no mark at all", unmarked, kalium("5,9", "mmol/l", ""), value("5,4"), FieldUnconfirmed, FieldCorrectedConfirmed},
		{"value written with its unit, printed mark missed", "Kalium 5,4mmol/l H 3,5 - 5,1", kalium("5,9", "mmol/l", ""), value("5,4"), FieldUnconfirmed, FieldCorrectedConfirmed},
		{"unit, printed mark missed", marked, kalium("5,4", "mg/dl", ""), unit("mmol/l"), FieldUnconfirmed, FieldCorrectedConfirmed},
		{"unit, mark read that is not printed", unmarked, kalium("5,4", "mg/dl", "H"), unit("mmol/l"), FieldUnconfirmed, FieldCorrectedConfirmed},

		// The rest of the rule stays.
		{"value that is not in the row", marked, kalium("5,9", "mmol/l", ""), value("5,5"), FieldUnconfirmed, FieldCorrectedUnconfirmed},
		{"reference bound", marked, kalium("5,9", "mmol/l", "H"), value("3,5"), FieldUnconfirmed, FieldCorrectedUnconfirmed},
		{"value of another row", marked + "|Natrium 139 H mmol/l", kalium("5,9", "mmol/l", ""), value("139"), FieldUnconfirmed, FieldCorrectedUnconfirmed},
		{"unit that is not in the row", marked, kalium("5,4", "mg/dl", ""), unit("g/l"), FieldUnconfirmed, FieldCorrectedUnconfirmed},
		{"right value, wrong unit", marked, kalium("5,9", "mg/dl", ""), value("5,4"), FieldUnconfirmed, FieldCorrectedUnconfirmed},
		{"two rows with different values", marked + "|Kalium 4,1 mmol/l", kalium("5,9", "mmol/l", ""), value("5,4"), FieldUnconfirmed, FieldCorrectedUnconfirmed},

		// A correction of another field says nothing about this value.
		{"issuer corrected", marked, kalium("5,4", "mmol/l", ""), Change{Issuer: Nullable{Set: true, Value: ptr("Labor Muster")}}, FieldUnconfirmed, FieldUnconfirmed},
		{"another fact corrected", marked, kalium("5,4", "mmol/l", ""), Change{Facts: []FactChange{{ID: "f10", Value: ptr("140")}}}, FieldUnconfirmed, FieldUnconfirmed},
		{"another fact corrected, mark not printed", unmarked, kalium("5,4", "mmol/l", "H"), Change{Facts: []FactChange{{ID: "f10", Value: ptr("140")}}}, FieldUnconfirmed, FieldUnconfirmed},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			e := Entry{Module: "health", Type: "lab_report", Facts: []Fact{tt.fact, {ID: "f10", Name: "Chlorid", Value: "100"}}}
			e.Verification = Verify(e, probePages(tt.row), checkTime)
			if got := field(t, e.Verification, "facts.f1").Status; got != tt.before {
				t.Fatalf("before the correction: %s, want %s", got, tt.before)
			}
			e, _, err := Correct(e, tt.change, checkTime)
			if err != nil {
				t.Fatal(err)
			}
			if got := field(t, Verify(e, probePages(tt.row), checkTime), "facts.f1").Status; got != tt.after {
				t.Errorf("after the correction: %s, want %s", got, tt.after)
			}
		})
	}
}

// Set back to the recognized value, the fact is not corrected any more, and
// its mark counts again.
func TestCorrect_LabMarkCountsAgainAfterAReset(t *testing.T) {
	words := probePages("Kalium 5,4 H 3,5 - 5,1 mmol/l")
	e := Entry{Module: "health", Type: "lab_report",
		Facts: []Fact{{ID: "f1", Name: "Kalium", Value: "5,4", Unit: ptr("mmol/l")}}}
	for _, step := range []struct{ value, want string }{
		{"5,9", FieldCorrectedUnconfirmed},
		{"5,4", FieldUnconfirmed}, // the missed mark
	} {
		var err error
		if e, _, err = Correct(e, Change{Facts: []FactChange{{ID: "f1", Value: ptr(step.value)}}}, checkTime); err != nil {
			t.Fatal(err)
		}
		if got := field(t, Verify(e, words, checkTime), "facts.f1").Status; got != step.want {
			t.Errorf("corrected to %s: %s, want %s", step.value, got, step.want)
		}
	}
}

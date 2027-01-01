package core

import "testing"

// Two narrow rows read as one: two names stand before two numbers, and the first number
// belongs to neither for sure.
func TestVerify_TwoRowsReadAsOne(t *testing.T) {
	joined := "Segmentierte Eosinophile 52 7 % %"
	for _, c := range []struct {
		name, value, unit string
		want              bool
		readings          []string
	}{
		{"Eosinophile", "52", "%", false, []string{joined, joined, "Eosinophile 7 %"}},
		{"Eosinophile", "7", "%", true, []string{joined, joined, "Eosinophile 7 %"}},
		{"Segmentierte", "52", "%", false, []string{joined, joined}},
		{"Eosinophile", "52", "%", false, []string{"Segmentierte Eosinophile 52 L 7 % %"}},
		{"MCH", "88,4", "pg", false, []string{"MCH MCV 88,4 31,2 (27,0 - 33,0) pg"}},
		{"MCV", "88,4", "fl", false, []string{"MCH MCV 88,4 31,2 (27,0 - 33,0) fl"}},

		// One name, and the value of the time before behind it.
		{"MCH", "31,2", "pg", true, []string{"MCH 31,2 30,9 pg (27,0 - 33,0)"}},
		{"Kalium", "4,1", "mmol/l", true, []string{"Kalium im Serum 4,1 4,4 mmol/l"}},
		{"Leukozyten", "6,1", "G/l", true, []string{"Leukozyten WBC 6,1 5,9 G/l"}},
		{"HDL", "55", "mg/dl", true, []string{"HDL Cholesterin 55 51 mg/dl"}},
		{"CRP", "3,1", "mg/l", true, []string{"C-reaktives Protein CRP 3,1 2,9 mg/l"}},
		// One number.
		{"Eosinophile", "7", "%", true, []string{"Segmentierte Eosinophile 7 % 1 - 4"}},
		{"Eosinophile", "7", "%", true, []string{"Segmentierte Eosinophile 7 1 - 4 %"}},
		{"MCH", "31,2", "pg", true, []string{"MCH MCV 31,2 pg"}},
	} {
		e := Entry{Module: "health", Facts: []Fact{{ID: "f1", Name: c.name, Value: c.value, Unit: &c.unit}}}
		if got := Verify(e, scanned(c.readings...), checkTime).Fields[0].Status == FieldConfirmed; got != c.want {
			t.Errorf("%q, %s %s %s: confirmed %v", c.readings, c.name, c.value, c.unit, got)
		}
	}

	// In a text layer the rows are as they stand there.
	r := scanned("MCH MCV 88,4 31,2 pg")
	for i := range r.Words {
		r.Words[i].Source = SourcePDFText
	}
	if e := (Entry{Module: "health", Facts: []Fact{{ID: "f1", Name: "MCH", Value: "88,4", Unit: ptr("pg")}}}); Verify(e, r, checkTime).Fields[0].Status != FieldConfirmed {
		t.Error("in a text layer: not confirmed")
	}
}

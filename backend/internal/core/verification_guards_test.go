package core

import "testing"

// A scan loses the comma of a number in every reading at times. A whole number beside
// a reference whose bounds all have a decimal sign stays open.
func TestVerify_LostDecimalSign(t *testing.T) {
	for _, c := range []struct {
		name     string
		readings []string
		value    string
		unit     string
		want     bool
	}{
		{"both bounds have a sign", []string{"Monozyten 72 % 3,3 - 11,7"}, "72", "%", false},
		{"another reading has the comma", []string{"Monozyten 72 % 3,3 - 11,7", "Monozyten 7,2 % 3,3 - 11,7"}, "72", "%", false},
		{"only another reading has the reference", []string{"Monozyten 72 %", "Mcnczyten 72 % 3,3 - 11,7"}, "72", "%", false},
		{"written together", []string{"Prolaktin 55 ng/ml 4,4-22,5"}, "55", "ng/ml", false},
		{"a dash at the second bound", []string{"Basophile 13 % (0,1 -1,7)"}, "13", "%", false},
		{"bis", []string{"Monozyten 72 % 3,3 bis 11,7"}, "72", "%", false},
		{"one bound", []string{"CRP 3 mg/l < 5,0"}, "3", "mg/l", false},
		{"one bound, written together", []string{"CRP 3 mg/l <5,0"}, "3", "mg/l", false},
		{"thousandths", []string{"Strecke 85 km 0,725 - 0,950"}, "85", "km", false},

		{"the value has a sign", []string{"Monozyten 7,2 % 3,3 - 11,7"}, "7,2", "%", true},
		{"the value is a bound itself", []string{"CRP <1 mg/l <5,0"}, "<1", "mg/l", true},
		{"only one bound has a sign", []string{"Cortisol 140 ng/ml Morgens: 60,2 - 184"}, "140", "ng/ml", true},
		{"a second reference without one", []string{"Cortisol 140 ng/ml 60,2 - 184,5 Abends: 20 - 90"}, "140", "ng/ml", true},
		{"no sign", []string{"Thrombozyten 245 G/l 150 - 400"}, "245", "G/l", true},
		{"no reference", []string{"Thrombozyten 245 G/l 1,5"}, "245", "G/l", true},
		{"thousands", []string{"Leukozyten 5180 /µl 4.000 - 10.000"}, "5180", "/µl", true},
		{"the reference of the next row", []string{"Thrombozyten 245 G/l|Monozyten 7,2 % 3,3 - 11,7"}, "245", "G/l", true},
	} {
		if got := factConfirmed(c.value, c.unit, scanned(c.readings...)); got != c.want {
			t.Errorf("%s: %q, %s %s: confirmed %v", c.name, c.readings, c.value, c.unit, got)
		}
		r := scanned(c.readings[0])
		for i := range r.Words {
			r.Words[i].Source = SourcePDFText
		}
		if c.name != "only another reading has the reference" && !factConfirmed(c.value, c.unit, r) {
			t.Errorf("%s: %q in a text layer, %s %s is not confirmed", c.name, c.readings[0], c.value, c.unit)
		}
	}

	// The reference stands before the result.
	table := "Untersuchung  Norm  Einheit  Wert\nHämatokrit  36,0-46,0  %  41\nEosinophile  0,5-4,0  %  25\nMCV  80 - 96  fl  91\nKalium  3,5-5,1  mmol/l  4,6"
	checkColumns(t, SourceOCR, []string{table}, columnsCase{"Eosinophile", "25", "%", false}, columnsCase{"MCV", "91", "fl", true}, columnsCase{"Kalium", "4,6", "mmol/l", true})
	checkColumns(t, SourcePDFText, []string{table}, columnsCase{"Eosinophile", "25", "%", true})
}

// factConfirmed: is the value confirmed for the first word of the page?
func factConfirmed(value, unit string, r OCRResult) bool {
	e := Entry{Module: "health", Facts: []Fact{{ID: "f1", Name: r.Words[0].Text, Value: value, Unit: &unit}}}
	return Verify(e, r, checkTime).Fields[0].Status == FieldConfirmed
}

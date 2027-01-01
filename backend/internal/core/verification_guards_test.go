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

// One reading has a digit that the others lost: the whole number stays open, however
// many readings show it.
func TestVerify_LostDigit(t *testing.T) {
	for _, c := range []struct {
		name     string
		readings []string
		value    string
		unit     string
		want     bool
	}{
		{"the last digit", []string{"IgE 3 U/ml", "IgE 37 U/ml", "IgE 3 U/ml"}, "3", "U/ml", false},
		{"one of two", []string{"Neutrophile 1 %", "Neutrophile 11 %", "Neutrophile 1 %"}, "1", "%", false},
		{"the one with both digits", []string{"Neutrophile 1 %", "Neutrophile 11 %", "Neutrophile 1 %"}, "11", "%", false},
		{"in the middle", []string{"Ferritin 147 µg/l", "Ferritin 147 µg/l", "Ferritin 1487 µg/l"}, "147", "µg/l", false},
		{"the name misread beside it", []string{"IgE 3 U/ml", "lgF 37 U/ml", "IgE 3 U/ml"}, "3", "U/ml", false},
		{"the unit written together", []string{"IgE 3 U/ml", "IgE 37U/ml", "IgE 3 U/ml"}, "3", "U/ml", false},

		{"another digit", []string{"IgE 31 U/ml", "IgE 37 U/ml", "IgE 31 U/ml"}, "31", "U/ml", true},
		{"two digits more", []string{"IgE 3 U/ml", "IgE 371 U/ml", "IgE 3 U/ml"}, "3", "U/ml", true},
		{"another order", []string{"IgE 31 U/ml", "IgE 713 U/ml", "IgE 31 U/ml"}, "31", "U/ml", true},
		{"another reading lost the digit", []string{"IgE 37 U/ml", "IgE 3 U/ml", "IgE 37 U/ml"}, "37", "U/ml", true},
		{"a border read as a 1, with a decimal sign", []string{"Quotient 12,45 %", "Quotient 2,45 %", "Quotient 2,45 %"}, "2,45", "%", true},
		{"another row of a longer name", []string{"Natrium 141 mmol/l|Natrium im Vollblut 1741 mg/l", "Natriun|Natrium im Vollblut 1741 mg/l"}, "141", "mmol/l", true},
		{"a number elsewhere in the row", []string{"IgE 31 U/ml", "IgE 31 U/ml 310"}, "31", "U/ml", true},
	} {
		if got := factConfirmed(c.value, c.unit, scanned(c.readings...)); got != c.want {
			t.Errorf("%s: %q, %s %s: confirmed %v", c.name, c.readings, c.value, c.unit, got)
		}
	}
}

// factConfirmed: is the value confirmed for the first word of the page?
func factConfirmed(value, unit string, r OCRResult) bool {
	e := Entry{Module: "health", Facts: []Fact{{ID: "f1", Name: r.Words[0].Text, Value: value, Unit: &unit}}}
	return Verify(e, r, checkTime).Fields[0].Status == FieldConfirmed
}

package core

import (
	"testing"
	"time"
)

// scanned is a page read by OCR once per element of readings (probePages).
func scanned(readings ...string) OCRResult {
	var r OCRResult
	for i, rows := range readings {
		one := probePages(rows)
		for k := range one.Words {
			one.Words[k].Source = SourceOCR
		}
		if i == 0 {
			r = one
		} else {
			r.More = append(r.More, one.Words)
		}
	}
	return r
}

// What several readings of one page show together (readingsDisagree). The rows
// are the same row of the page in the first, second and third reading.
func TestVerify_SeveralReadings(t *testing.T) {
	flag := func(s string) *string { return &s }
	for _, c := range []struct {
		name     string
		readings []string
		value    string
		unit     string
		flag     *string
		want     bool
	}{
		{"only the third shows it", []string{"Wert", "Wert 1A,5 kg", "Wert 14,5 kg 10 - 20"}, "14,5", "kg", nil, true},
		{"none shows it", []string{"Wert", "Wert 1A,5 kg", "Wert 15,5 kg"}, "14,5", "kg", nil, false},

		// value from one reading, unit from another one at the same place
		{"unit elsewhere", []string{"Wert 14,5 kq", "Wext 14,5 kg"}, "14,5", "kg", nil, true},
		{"another unit elsewhere", []string{"Wert 14,5 kq", "Wext 14,5 cm"}, "14,5", "kg", nil, false},
		{"unit in another row", []string{"Wert 14,5 kq|Rest", "Wext 14,5|Rest 14,5 kg"}, "14,5", "kg", nil, false},
		{"unit elsewhere, but beside another number", []string{"Wert 18,5 kq", "Wext 1875 kg"}, "18,5", "kg", nil, false},
		{"a letter left of a longer unit", []string{"Wert 5 kb/g", "Wert 5 g"}, "5", "g", nil, false},

		// another number
		{"two show another one", []string{"Wert 141 kg", "Wert 147 kg", "Wert 147 kg"}, "141", "kg", nil, false},
		{"two show it", []string{"Wert 147 kg", "Wert 141 kg", "Wert 141 kg"}, "141", "kg", nil, true},
		{"one each, the first counts", []string{"Wert 141 kg", "Wert 147 kg"}, "141", "kg", nil, true},
		{"one each, not in the first", []string{"Wert 141 kg", "Wert 147 kg"}, "147", "kg", nil, false},
		{"different noise", []string{"Wert 141 kg", "Wert 7 kg", "Wert 9 kg"}, "141", "kg", nil, true},
		{"the name misread, the number beside it not", []string{"Wert 141 kg", "Wext 147 kg", "Wext 147 kg"}, "141", "kg", nil, false},

		// the decimal sign and the comparison sign
		{"a sign the others lost", []string{"Wert 46 kg", "Wert 4,6 kg", "Wert 46 kg"}, "4,6", "kg", nil, true},
		{"the lost sign makes it ten times more", []string{"Wert 46 kg", "Wert 4,6 kg", "Wert 46 kg"}, "46", "kg", nil, false},
		{"the sign elsewhere", []string{"Wert 1,41 kg", "Wert 14,1 kg"}, "1,41", "kg", nil, false},
		{"dots of a leader", []string{"Wert 31,4 kg", "Wert 31..4 kg", "Wert 3.,1.4 kg"}, "31,4", "kg", nil, true},
		{"dots, but none at the sign", []string{"Wert 314 kg", "Wert 3,1..4 kg"}, "314", "kg", nil, false},
		{"dots, but the sign elsewhere", []string{"Wert 3,14 kg", "Wert 31..4 kg"}, "3,14", "kg", nil, false},
		{"dots at a lost sign", []string{"Wert 46 kg", "Wert 4.,6 kg", "Wert 46 kg"}, "46", "kg", nil, false},
		{"a bound", []string{"Wert 5 kg", "Wert <5 kg"}, "5", "kg", nil, false},
		{"a bound the first lost", []string{"Wert 5 kg", "Wert <5 kg"}, "<5", "kg", nil, true},

		// another unit
		{"two show another unit", []string{"Wert 5 mg/dl", "Wert 5 mg/l", "Wert 5 mg/l"}, "5", "mg/dl", nil, false},
		{"two show another unit at the number", []string{"Wert 5 mg/dl", "Wert 5mg/l", "Wert 5mg/l"}, "5", "mg/dl", nil, false},
		{"two show it at the number", []string{"Wert 5 mg/dl", "Wert 5mg/l", "Wert 5mg/l"}, "5", "mg/l", nil, true},
		{"per cent at the number", []string{"Wert 5 fl", "Wert 5%", "Wert 5 %"}, "5", "fl", nil, false},
		{"a mark at the number", []string{"Wert 5 kg", "Wert 5h kg", "Wert 5 kg"}, "5", "kg", nil, true},
		{"one shows another unit", []string{"Wert 5 mg/dl", "Wert 5 mg/l", "Wert 5 mg/dl"}, "5", "mg/dl", nil, true},
		{"one each, not in the first", []string{"Wert 5 mg/dl", "Wert 5 mg/l"}, "5", "mg/l", nil, false},

		// the lab's mark
		{"a mark two show", []string{"Wert 5 kg", "Wert 5 * kg", "Wert 5 * kg"}, "5", "kg", nil, false},
		{"a mark only one shows", []string{"Wert 5 ! kg", "Wert 5 kg", "Wert 5 kg"}, "5", "kg", nil, true},
		{"a mark one of two shows", []string{"Wert 5 kg", "Wert 5 * kg"}, "5", "kg", nil, false},
		{"the mark the model read", []string{"Wert 5 kg", "Wert 5 * kg"}, "5", "kg", flag("*"), true},

		// two rows of the name
		{"another row of the name", []string{"Wert 5 kg", "Wert 5 kg|Wert 9 kg"}, "5", "kg", nil, false},

		// words and marks
		{"a word", []string{"Wert", "Wert negativ"}, "negativ", "", nil, true},
		{"more marks", []string{"Wert +", "Wert ++"}, "+", "", nil, false},
	} {
		t.Run(c.name, func(t *testing.T) {
			f := Fact{ID: "f1", Name: "Wert", Value: c.value, Flag: c.flag}
			if c.unit != "" {
				f.Unit = &c.unit
			}
			e := Entry{Facts: []Fact{f}}
			r := scanned(c.readings...)
			got := Verify(e, r, time.Now()).Fields[0].Status == FieldConfirmed
			if got != c.want {
				t.Errorf("%q: %s %s confirmed %v, want %v", c.readings, c.value, c.unit, got, c.want)
			}
			// The reasons say the same.
			if reasons := FactMissReasons(e, r); (len(reasons) == 0) != c.want {
				t.Errorf("reasons %v", reasons)
			}
		})
	}
}

// Whether a dash is a minus stays open if one reading shows it, and then the
// second model settles nothing either.
func TestVerify_SignOpenInOneReading(t *testing.T) {
	unit := "mmol/l"
	for _, value := range []string{"2", "-2"} {
		e := Entry{Facts: []Fact{{ID: "f1", Name: "Base Excess", Value: value, Unit: &unit}},
			Verification: Verification{CrossCheck: &CrossCheck{Agreed: []string{"facts.f1"}}}}
		fc := Verify(e, scanned("Base Excess", "Base Excess - 2 mmol/l"), time.Now()).Fields[0]
		if fc.Status != FieldUnconfirmed {
			t.Errorf("%s: %+v", value, fc)
		}
	}
	// The first reading lost the dash.
	e := Entry{Facts: []Fact{{ID: "f1", Name: "Base Excess", Value: "2", Unit: &unit}}}
	if fc := Verify(e, scanned("Base Excess 2 mmol/l", "Base Excess - 2 mmol/l"), time.Now()).Fields[0]; fc.Status != FieldUnconfirmed {
		t.Errorf("dash lost: %+v", fc)
	}
}

// Date and issuer count if one reading shows them; the place is the one of that
// reading. Without any text in any reading nothing is checked.
func TestVerify_DateAndIssuerInALaterReading(t *testing.T) {
	date, issuer := "2026-10-14", "Labor Muster"
	e := Entry{DocumentDate: &date, Issuer: &issuer}
	v := Verify(e, scanned("Labcr Muster|14.1O.2026", "Labor Muster|14.10.2026"), time.Now())
	if v.Confirmed != 2 || len(v.Fields[0].Locations) != 1 || v.Fields[0].Confidence == nil {
		t.Errorf("%+v", v)
	}
	if v := Verify(e, scanned("", "14.10.2026"), time.Now()); v.Confirmed != 1 {
		t.Errorf("first reading empty: %+v", v)
	}
	if v := Verify(e, scanned("", ""), time.Now()); v.Reason != ReasonNoText {
		t.Errorf("nothing read: %+v", v)
	}
}

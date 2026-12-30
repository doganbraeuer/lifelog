package core

import (
	"testing"
	"time"
)

var verifiedAt = time.Date(2026, 12, 30, 12, 0, 0, 0, time.UTC)

// printed is a page with a text layer (probePages).
func printed(rows string) OCRResult {
	r := probePages(rows)
	for i := range r.Words {
		r.Words[i].Source = SourcePDFText
	}
	return r
}

// scanConfirms: do the readings of a page confirm the value? unit "": none.
func scanConfirms(name, value, unit string, readings ...string) bool {
	f := Fact{ID: "f1", Name: name, Value: value}
	if unit != "" {
		f.Unit = &unit
	}
	return Verify(Entry{Facts: []Fact{f}}, scanned(readings...), verifiedAt).Confirmed == 1
}

func TestVerify_NameWithLookAlikeSigns(t *testing.T) {
	for _, c := range []struct {
		name, rows, value string
		want              bool
	}{
		{"Zone B1", "Zone Bl 14,5 kg", "14,5", true},
		{"Zone B1", "Zone BI 14,5 kg", "14,5", true},
		{"O2 Wert", "02 Wert 14,5 kg", "14,5", false}, // no letter left: a number
		{"Halle OG2", "Halle 0G2 14,5 kg", "14,5", true},
		{"Halle OG2", "Halle O0G2 14,5 kg", "14,5", true}, // one sign read twice
		{"Typ II", "Typ Il 14,5 kg", "14,5", true},

		// two different names
		{"Typ I", "Typ II 14,5 kg", "14,5", false},
		{"Typ II", "Typ Il 14,5 kg|Typ I 9 kg", "9", false},
		{"Zone B1", "Zone B7 14,5 kg", "14,5", false},
		{"Zone 10", "Zone 16 14,5 kg", "14,5", false},
		{"Zone B1", "Zone Blau 14,5 kg", "14,5", false},

		// The name as it is wins, whichever row comes first.
		{"Zone B1", "Zone BI 9 kg|Zone B1 14,5 kg", "14,5", true},
		{"Zone B1", "Zone BI 9 kg|Zone B1 14,5 kg", "9", false},
		// Two rows that both only look like it: nobody can tell.
		{"Zone B1", "Zone BI 9 kg|Zone Bl 14,5 kg", "14,5", false},
	} {
		if got := scanConfirms(c.name, c.value, "kg", c.rows); got != c.want {
			t.Errorf("%s = %s in %q: %v, want %v", c.name, c.value, c.rows, got, c.want)
		}
	}
	// What a PDF prints is meant.
	unit := "kg"
	e := Entry{Facts: []Fact{{ID: "f1", Name: "Zone B1", Value: "14,5", Unit: &unit}}}
	if Verify(e, printed("Zone BI 14,5 kg"), verifiedAt).Confirmed != 0 {
		t.Error("Zone BI in a PDF is Zone B1")
	}
}

func TestVerify_WordWithNumber(t *testing.T) {
	for _, c := range []struct {
		rows, value string
		want        bool
	}{
		{"Probe positiv 1:40", "positiv 1:40", true},
		{"Probe positiv 1:40 <1:10", "positiv 1:40", true},
		{"Probe Stufe 3|Rest 5", "Stufe 3", true},

		{"Probe positiv 1:40", "positiv 1:4", false},
		{"Probe positiv 1:40", "negativ 1:40", false},
		{"Probe positiv 1 : 40", "positiv 1", false},      // the number goes on
		{"Probe Mittel 110 pg", "Mittel 110", false},      // the value has a unit that is missing
		{"Probe Mittel 110 % 5", "Mittel 110", false},     // also this one
		{"Probe Mittel 110 xy/z", "Mittel 110", false},    // also one that is in no list
		{"Probe Ref. 110", "Ref. 110", false},             // the reference
		{"Probe H 110", "H 110", false},                   // the lab's mark
		{"Probe nach 60 min 155", "nach 60", false},       // a time
		{"Probe Stufe 3 *", "Stufe 3", false},             // a mark nobody read
		{"Probe Stufe 3|Probe Stufe 4", "Stufe 3", false}, // two rows
		{"Probe Stufe 3|Probe 4", "Stufe 3", false},       // two rows
		{"Probe Rest Stufe 3", "Stufe 3", false},          // not right after the name
		{"Probe|Stufe 3", "Stufe 3", false},               // another row
		{"Rest Stufe 3", "Stufe 3", false},                // another name
	} {
		e := Entry{Facts: []Fact{{ID: "f1", Name: "Probe", Value: c.value}}}
		if got := Verify(e, probePages(c.rows), verifiedAt).Fields[0].Status == FieldConfirmed; got != c.want {
			t.Errorf("%q in %q: %v, want %v", c.value, c.rows, got, c.want)
		}
	}
	// Several readings vote on its number too.
	if scanConfirms("Probe", "positiv 1:40", "", "Probe positiv 1:10", "Probe positiv 1:40", "Probe positiv 1:10") {
		t.Error("two readings show 1:10")
	}
	if !scanConfirms("Probe", "positiv 1:40", "", "Probe", "Probe positiv 1:40", "Probe positiv 1:40") {
		t.Error("not found in the further readings")
	}
}

// A decimal sign read as a colon is no other number that forbids the value, but it
// has a vote: of a pace or a time the colon is right.
func TestVerify_ColonForDecimalSign(t *testing.T) {
	for _, c := range []struct {
		value    string
		readings []string
		want     bool
	}{
		{"2,36", []string{"Wert 2:36 kg", "Wert 2,36 kg", "Wert 2,36 kg"}, true},
		{"2,36", []string{"Wert 2;36 kg", "Wert 2,36 kg", "Wert 2,36 kg"}, true},
		{"2:36", []string{"Wert 2:36 kg", "Wert 2:36 kg", "Wert 2,36 kg"}, true},
		{"2,36", []string{"Wert 2:36 kg", "Wert 2:36 kg", "Wert 2,36 kg"}, false},
		{"2,36", []string{"Wert 2:36 kg", "Wert 2,36 kg"}, false},
		{"2,36", []string{"Wert 2,36 kg", "Wert 23:6 kg"}, false},
	} {
		if got := scanConfirms("Wert", c.value, "kg", c.readings...); got != c.want {
			t.Errorf("%s in %q: %v, want %v", c.value, c.readings, got, c.want)
		}
	}
}

// Zeros the OCR made of a dotted line are no result.
func TestVerify_ZerosOfADottedLine(t *testing.T) {
	const row = "Wert . .0 .0 0 00 000 30 kg 20 - 40"
	if scanConfirms("Wert", "0", "kg", row) {
		t.Error("0 confirmed")
	}
	if !scanConfirms("Wert", "0", "kg", "Wert 0 kg 0 - 3") || !scanConfirms("Wert", "0", "kg", "Wert 0 0 - 3 kg") {
		t.Error("a real 0 not confirmed")
	}
}

// A digit the OCR made of the beginning of a dotted line is no result either.
func TestVerify_DigitBeforeADottedLine(t *testing.T) {
	for _, row := range []string{"Wert 2 0000000000000 . 23 kg 20 - 40", "Wert 2 .00.00.0000.00.0. 23 kg 20 - 40"} {
		if scanConfirms("Wert", "2", "kg", row) {
			t.Errorf("2 confirmed by %q", row)
		}
	}
	if !scanConfirms("Wert", "2", "kg", "Wert 2 kg 0000000000000 1 - 3") {
		t.Error("a value with its unit before the line not confirmed")
	}
}

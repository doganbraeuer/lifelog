package core

import (
	"strings"
	"testing"
)

// boatRules: the units of an invented category, with two that look the same.
var boatRules = newCheckRules(checkSettings{
	UnitGroups: [][]string{{"T/l", "t/m³"}, {"µg/l", "mcg/l"}, {"mU/l", "mIU/l"}},
	Units:      []string{"km/l", "km/h", "kg", "g", "ml", "l", "mA", "Gx/l", "GxI", "g/l"},
})

// boatConfirms: does the row, read by OCR, confirm "Wert <value> <unit>"?
func boatConfirms(row, value, unit string) bool {
	r := scanned(row)
	d := newDocument(arrangeRows(r.Words), false, boatRules)
	return len(d.findFactNameRow(Fact{Name: "Wert", Value: value, Unit: &unit}, false)) > 0
}

// Every unit of a module's list gets the tolerance, no unit is named in the code.
func TestUnitShape_Misreadings(t *testing.T) {
	for _, c := range []struct{ unit, read string }{
		{"km/l", "kmI"}, {"km/l", "kmA"}, {"km/l", "kmN"}, {"km/l", "km/ı"}, {"km/l", "km/1l"}, {"km/l", "km/]"}, {"km/l", "kmj"},
		{"km/h", "kmlh"}, {"T/l", "TA"}, {"T/l", "T/"}, {"T/l", "T /l"}, {"T/l", "T /I"},
		{"µg/l", "wg/l"}, {"µg/l", "WgA"}, {"mU/l", "mUA"}, {"mU/l", "mUj"}, {"ml", "mi"},
	} {
		if !boatConfirms("Wert 58,3 "+c.read+" 30 - 400", "58,3", c.unit) {
			t.Errorf("%s read as %s: not confirmed", c.unit, c.read)
		}
	}
}

func TestUnitShape_NotTheUnit(t *testing.T) {
	for _, c := range []struct{ row, value, unit, why string }{
		{"Wert 58 Km/l", "58", "kg", "another unit"},
		{"Wert 58 gA", "58", "T/l", "another unit"},
		{"Wert 58 mA", "58", "ml", "a wide letter is more than one stroke"},
		{"Wert 58 ml", "58", "mA", "a unit with a wide letter has no shape"},
		{"Wert 58 Gx1", "58", "Gx/l", "two units look like that"},
		{"Wert 58 tA", "58", "T/l", "the first letter keeps its case"},
		{"Wert 58 wg", "58", "kg", "no strokes in it"},
		{"Wert 58 T", "58", "T/l", "the strokes are missing"},
		{"Wert 58 T8", "58", "T/l", "a number"},
		{"Wert (Bahn 58 m)", "58", "ml", "the bracket closes the text"},
		{"Wert 58 g /l", "58", "g", "the beginning of g/l"},
		{"Wert 58 I", "58", "l", "a lone stroke"},
		{"Wert TA 58", "58", "T/l", "a word of the name"},
		{"Wert 58 kmA", "58", "km/h", "another unit"},
		{"Wert 58 km/Ml", "58", "km/l", "an m, not a stroke"},
		{"Wert 58 km/Nl", "58", "km/l", "an m, not a stroke"},
	} {
		if boatConfirms(c.row, c.value, c.unit) {
			t.Errorf("%q confirms %s %s (%s)", c.row, c.value, c.unit, c.why)
		}
	}
	// In the text layer of a PDF what stands there is meant.
	unit := "km/l"
	r := printed("Wert 58 kmA")
	if len(newDocument(arrangeRows(r.Words), false, boatRules).findFactNameRow(Fact{Name: "Wert", Value: "58", Unit: &unit}, false)) > 0 {
		t.Error("kmA in a PDF is km/l")
	}
}

// A unit that is in no list counts by its shape too, in every module.
func TestUnitShape_UnitOfTheEntry(t *testing.T) {
	for _, module := range []string{"health", "a module without settings"} {
		unit := "Rad/l"
		e := Entry{Module: module, Facts: []Fact{{ID: "f1", Name: "Wert", Value: "58", Unit: &unit}}}
		r := scanned("Wert 58 RadA")
		if len(newDocument(arrangeRows(r.Words), false, rulesFor(e)).findFactNameRow(e.Facts[0], false)) == 0 {
			t.Errorf("%s: RadA is no Rad/l", module)
		}
	}
	if _, ok := moduleRules["health"].shapes["Rad#"]; ok {
		t.Error("the unit of an entry got into the settings of the module")
	}
}

// Units of the settings that look the same count by no shape. Which ones do is
// written down here, so that a new unit cannot take the tolerance from another
// one unnoticed.
func TestUnitShape_NoneOfHealthLooksTheSame(t *testing.T) {
	var same []string
	for sh, u := range moduleRules["health"].shapes {
		if u == "" {
			same = append(same, sh)
		}
	}
	if len(same) > 0 {
		t.Errorf("units with the same shape: %s", strings.Join(same, ", "))
	}
}

// "/nl" on a scan is rather the misread "/µl": it is no evidence for a unit it
// would be another spelling of, only for itself.
func TestVerify_MisreadSpelling(t *testing.T) {
	for _, c := range []struct {
		unit, source string
		want         bool
	}{
		{"G/l", SourceOCR, false}, {"/nl", SourceOCR, true}, {"/µl", SourceOCR, false}, {"G/l", SourcePDFText, true},
	} {
		if got := rowConfirms(c.source, "Zellen 3042 /nl", "3042", c.unit); got != c.want {
			t.Errorf("%s, %s: %v, want %v", c.unit, c.source, got, c.want)
		}
	}
	// So it says nothing against the reading that shows the unit.
	unit := "/µl"
	e := Entry{Facts: []Fact{{ID: "f1", Name: "Zellen", Value: "3042", Unit: &unit}}}
	if v := Verify(e, scanned("Zellen 3042 /nl", "Zellen 3042 /ul", "Zellen 3042 /nl"), verifiedAt); v.Confirmed != 1 {
		t.Errorf("%+v", v.Fields)
	}
}

// One sign is not the lab's mark and the unit at once.
func TestVerify_MarkIsNoUnit(t *testing.T) {
	flag := "L"
	for _, c := range []struct {
		row, unit string
		want      bool
	}{
		{"Wert 12 L 13 - 72 kg", "l", false}, {"Wert 12 L 13 - 72 l", "l", true}, {"Wert 12 L kg", "kg", true},
	} {
		r := probePages(c.row)
		f := Fact{Name: "Wert", Value: "12", Unit: &c.unit, Flag: &flag}
		if got := len(newDocument(arrangeRows(r.Words), false, boatRules).findFactNameRow(f, false)) > 0; got != c.want {
			t.Errorf("%q, unit %s: %v, want %v", c.row, c.unit, got, c.want)
		}
	}
}

package core

import (
	"slices"
	"strings"
	"testing"
)

// rowConfirms: does the row confirm value and unit, if every word of it comes
// from source? The name is the first word.
func rowConfirms(source, row, value, unit string) bool {
	r := probePages(strings.ReplaceAll(row, "|", "¦")) // probePages splits rows at "|"
	for i := range r.Words {
		r.Words[i].Text = strings.ReplaceAll(r.Words[i].Text, "¦", "|")
		r.Words[i].Source = source
	}
	name, _, _ := strings.Cut(row, " ")
	f := Fact{ID: "f1", Name: name, Value: value, Unit: &unit}
	return len(newDocument(arrangeRows(r.Words), false, rulesFor(Entry{})).findFactNameRow(f, false)) > 0
}

// Units as Tesseract (deu) read them on invented lab reports of 125 to 300
// dpi. The value stood right in its row, only the unit did not match.
func TestOCRUnit_CommonMisreadings(t *testing.T) {
	for _, c := range []struct{ unit, read string }{
		{"µg/l", "Hg/l"}, {"µg/l", "ug/I"}, {"µg/l", "(Hg/l)"}, {"µg/dl", "Hg/di"}, {"µg/dl", "yg/d|"},
		{"µmol/l", "Hmol/l"}, {"µmol/l", "umol/I"}, {"µU/ml", "HU/mI"}, {"µU/ml", "HU/mli"},
		{"U/l", "U/I"}, {"U/l", "U/|"}, {"mU/l", "mUj/l"}, {"mg/dl", "mgj/dl"}, {"mg/dl", "mg/di"}, {"mmol/l", "mmoI/!"},
		{"T/l", "T/I"}, {"G/l", "G/!"}, {"kU/l", "KU/I"}, {"mIU/ml", "miU/mi"}, {"ml/min", "mi/min"}, {"ml/min", "mli/min"},
		{"/µl", "/yl"}, {"/nl", "/ni"}, {"/nl", "Inl"}, {"10^9/l", "10*9/I"}, {"10^9/l", "10/9/l"}, {"10^9/l", "10”9/1"},
		{"10³/µl", "103/yl"}, {"Tsd/µl", "Tsd/yl"}, {"Mio/µl", "Mio/yl"}, {"fl", "fi"}, {"fl", "fI"},
		{"pg", "p9"}, {"mg/dl", "m9/dl"}, {"µg/dl", "µ9/di"}, {"ng/ml", "n9/ml"},
	} {
		row := "Ferritin 58,3 " + c.read + " 30 - 400"
		if !rowConfirms(SourceOCR, row, "58,3", c.unit) {
			t.Errorf("%s read as %s: not confirmed", c.unit, c.read)
		}
		// The text of a PDF is no reading: what stands there is meant.
		if rowConfirms(SourcePDFText, row, "58,3", c.unit) {
			t.Errorf("%s printed as %s in a PDF: confirmed", c.unit, c.read)
		}
	}
}

// The same unit in the spellings of the blood count, printed or read.
func TestOCRUnit_SpellingsOfCells(t *testing.T) {
	for _, c := range []struct{ unit, printed string }{
		{"G/l", "10³/µl"}, {"G/l", "10^3/µl"}, {"G/l", "Tsd/µl"}, {"G/l", "Tsd./µl"}, {"G/l", "K/µl"}, {"Tsd/µl", "10^9/l"},
		{"T/l", "10⁶/µl"}, {"T/l", "Mio/µl"}, {"Mio./µl", "10^12/l"},
	} {
		for _, source := range []string{SourceOCR, SourcePDFText} {
			if !rowConfirms(source, "Zellen 5,2 "+c.printed+" 4,0 - 10,0", "5,2", c.unit) {
				t.Errorf("%s printed as %s (%s): not confirmed", c.unit, c.printed, source)
			}
		}
	}
}

// What is another unit, a value, a lab mark or a word stays unconfirmed.
func TestOCRUnit_NotTheUnit(t *testing.T) {
	for _, c := range []struct{ row, value, unit string }{
		// other units, above all a factor of 1000 away
		{"Ferritin 58 ng/l", "58", "µg/l"}, {"Ferritin 58 mg/l", "58", "µg/l"}, {"Ferritin 58 pg/I", "58", "µg/l"},
		{"Ferritin 58 nmol/I", "58", "µmol/l"}, {"Ferritin 58 mg/dI", "58", "mg/l"}, {"Dosis 58 kg", "58", "µg"},
		{"Zellen 58 10^6/I", "58", "10^9/l"}, {"Zellen 58 10?/ul", "58", "10³/µl"}, {"Zellen 58 10/I", "58", "10^9/l"},
		{"Puls 72 1/min", "72", "l/min"}, {"Puls 72 I/min", "72", "l/min"}, {"Fluss 5 l/min", "5", "1/min"},
		// grams are no cells
		{"Eiweiß 6,3 /nl", "6,3", "g/l"}, {"Eiweiß 6,3 Tsd/yl", "6,3", "g/L"}, {"Zellen 6,3 mg/dI", "6,3", "G/l"},
		{"Zellen 6,3 g/l", "6,3", "Tsd/µl"}, {"Zellen 6,3 g/I", "6,3", "G/l"}, {"Eiweiß 63 G/I", "63", "g/l"},
		// a micro sign the OCR did not recognize
		{"Eisen 52 Mg/dI", "52", "mg/dl"}, {"Eisen 52 Mg/dl", "52", "mg/dl"}, {"Kreatinin 80 Mmol/I", "80", "mmol/l"}, {"Zellen 25 /pl", "25", "Mio/µl"}, {"Eisen 52 M9/dl", "52", "mg/dl"}, {"Eisen 52 m9/dl", "52", "µg/dl"},
		// a value, or a range, with the unit written together
		{"Zellen 10,9/l 5", "5", "10^9/l"}, {"Zellen 10,3/ul 5", "5", "G/l"}, {"Zellen 10-12/l 5", "5", "T/l"}, {"GPT 1U/l 35", "35", "U/l"}, {"GPT 35 ul", "35", "U/l"},
		// lab marks and list signs
		{"Volumen 3,8 H", "3,8", "l"}, {"Volumen 3,8 L", "3,8", "l"}, {"Volumen 3,8 1", "3,8", "l"}, {"Volumen 3,8 i", "3,8", "l"},
		{"Volumen 3,8 I", "3,8", "l"}, {"Volumen 3,8 II", "3,8", "l"}, {"Volumen 3,8 ll", "3,8", "l"}, {"GOT 24 H/L", "24", "U/l"},
		{"Hämatokrit 0,42 H/L", "0,42", "l/l"},
		// words: Wednesday, a heart attack, mercury
		{"Infusion Mi 500", "500", "ml"}, {"Infusion 500 MI", "500", "ml"}, {"Dosis 75 Hg", "75", "µg"},
		// a number next to the value
		{"Zellen 58 109/70", "58", "10^9/l"}, {"Zellen 58 1/1", "58", "1/l"},
	} {
		if rowConfirms(SourceOCR, c.row, c.value, c.unit) {
			t.Errorf("%q confirms %s %s", c.row, c.value, c.unit)
		}
	}
}

// A value written together with its unit is still the result.
func TestOCRUnit_ValueWithUnitStays(t *testing.T) {
	for _, c := range []struct{ row, value, unit string }{
		{"GPT 1U/l 10 - 35", "1", "U/l"}, {"Zellen 10,9/l", "10,9", "/l"}, {"Leukozyten 103/µl", "103", "/µl"},
	} {
		if !rowConfirms(SourceOCR, c.row, c.value, c.unit) {
			t.Errorf("%q does not confirm %s %s", c.row, c.value, c.unit)
		}
	}
}

// No two different units have the same form: a misreading must not turn one
// into another.
func TestOCRUnit_KeepsUnitsApart(t *testing.T) {
	health := catalog["health"].Check
	units := slices.Concat(health.Units, slices.Concat(health.UnitGroups...), strings.Fields(`
		kg g mg µg ng pg fg l dl ml µl nl pl fl m cm mm µm nm mm² m² mm³ µm³ h min s sec Sek. ms d
		g/l g/dl mg/l mg/dl mg/ml mg/µl µg/l µg/dl µg/ml ng/l ng/dl ng/ml pg/l pg/dl pg/ml g/ml g/cm³ kg/l kg/m² g/m²
		mol/l mmol/l µmol/l nmol/l pmol/l fmol/l mmol/dl nmol/ml pmol/ml mval/l mosm/kg mosmol/kg mosmol/l mOsm/l
		U/l mU/l kU/l U/ml mU/ml µU/ml kU/ml U/dl IU/l mIU/l kIU/l µIU/l IU/ml mIU/ml µIU/ml IE/l IE/ml mIE/l mIE/ml µIE/ml kIE/l
		E/l E/ml mE/l mE/ml µE/ml kE/l AE/ml RE/ml GE/ml AU/ml RU/ml BU/ml PEI-U/ml GPL-U/ml MPL-U/ml GPL/ml MPL/ml CU
		µkat/l nkat/l µkat/ml G/l T/l /l /ml /µl /nl /pl 1/l 1/ml 1/µl 1/nl 1/pl l/l ml/ml ml/dl ml/l /min 1/min l/min ml/min ml/h µl/min
		10^3/l 10^6/l 10^9/l 10^12/l 10^3/ml 10^6/ml 10^3/µl 10^6/µl 10^9/µl Tsd/ml Mio/ml Mio/l Zellen/µl Kopien/ml KBE/ml
		% ‰ Vol% mmol/mol µmol/mol g/mol mg/g µg/g ng/g g/g U/g U/gHb mg/mmol g/mmol µg/mmol ng/mmol µmol/mmol nmol/mmol
		mg/d g/d µg/d mmol/d µmol/d nmol/d ml/d l/d 1/d mg/24h g/24h µg/24h mmol/24h µmol/24h nmol/24h ml/24h l/24h
		mg/kg µg/kg g/kg ng/kg ml/kg mmol/kg mg/m² ml/m² l/m² ml/min/1,73m² ng/ml/h nmol/h/ml µg/min mg/min
		mm/h mm/1h mm/2h cm/s m/s mmHg kPa hPa mbar cmH2O °C bpm kcal kJ kcal/d kJ/d mJ/cm² J/cm² Gy mSv V mV µV Hz dB dpt INR Index Ratio COI S/CO`))
	units = append(units, "ml/min/1,73 m²", "g/g Krea", "mg/g Krea")
	keys := rulesFor(Entry{}).unitKeys
	same := func(a, b string) bool {
		return normalizeKey(a) == normalizeKey(b) || slices.Contains(keys(a), normalizeKey(b)) || slices.Contains(keys(b), normalizeKey(a))
	}
	for i, a := range units {
		for _, b := range units[:i] {
			if ocrUnit(normalizeKey(a)) == ocrUnit(normalizeKey(b)) && !same(a, b) {
				t.Errorf("%s and %s have the same form %q", a, b, ocrUnit(normalizeKey(a)))
			}
		}
	}
}

// A unit of several words: the first one can be misread, the others have to be there.
func TestVerify_UnitOfSeveralWords(t *testing.T) {
	for row, units := range map[string][2][]string{
		"Histamin 21,3 ug/g Kreatinin":            {{"µg/g Kreatinin"}, {"mg/g Kreatinin", "ng/g Kreatinin"}},
		"Histamin 21,3 Hg/g Kreatinin 10 - 50":    {{"µg/g Kreatinin"}, {"mg/g Kreatinin", "ng/g Kreatinin"}},
		"Histamin 21,3 (10 - 50) µg/g Kreatinin":  {{"µg/g Kreatinin"}, {"mg/g Kreatinin"}},
		"Histamin 21,3 mg/g Kreatinin":            {{"mg/g Kreatinin"}, {"µg/g Kreatinin", "ng/g Kreatinin"}},
		"Histamin 21,3 ug/g Kreatin":              {nil, {"µg/g Kreatinin"}},
		"Histamin 21,3 ug/g":                      {nil, {"µg/g Kreatinin"}},
		"Histamin 21,3 ug/g|Kreatinin 0,87 mg/dl": {nil, {"µg/g Kreatinin"}},
	} {
		for i, want := range []bool{true, false} {
			for _, u := range units[i] {
				if got := readingsConfirm("21,3", u, row); got != want {
					t.Errorf("%q, 21,3 %s: confirmed %v", row, u, got)
				}
			}
		}
	}
}

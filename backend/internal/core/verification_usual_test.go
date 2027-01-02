package core

import (
	"maps"
	"slices"
	"strings"
	"testing"
	"time"
)

// readingsConfirm: is the value confirmed on a page that was read once per element of
// readings? The name is what stands before the value there.
func readingsConfirm(value, unit string, readings ...string) bool {
	return pageConfirms("health", value, unit, scanned(readings...))
}

func pageConfirms(module, value, unit string, r OCRResult) bool {
	var name []string
	for _, w := range r.Words {
		if strings.HasPrefix(w.Text, value) {
			break
		}
		name = append(name, w.Text)
	}
	e := Entry{Module: module, Facts: []Fact{{ID: "f1", Name: strings.Join(name, " "), Value: value, Unit: &unit}}}
	return Verify(e, r, time.Now()).Fields[0].Status == FieldConfirmed
}

// A misread unit counts as the one that is usual for the name. Every unit that was
// not printed stays open.
func TestUsualUnits(t *testing.T) {
	for _, c := range []struct {
		readings []string
		value    string
		yes      string // the units that are confirmed
		no       string
	}{
		{[]string{"GPT 31 un 10 - 50"}, "31", "U/l", "/µl g/l mU/l µkat/l U/ml"},
		{[]string{"GPT 31 unl"}, "31", "U/l", "/µl g/l mU/l"},
		{[]string{"GPT 31 ul"}, "31", "U/l", "U/ml"},
		{[]string{"GPT 31 UA"}, "31", "U/l", "U/ml"},
		{[]string{"GPT 31 U/I"}, "31", "U/l", "U/ml"},
		{[]string{"GPT 31 U/1"}, "31", "U/l", "U/ml"},
		{[]string{"GPT 31 U//l"}, "31", "U/l", "U/ml"},
		{[]string{"GPT 31 U/!"}, "31", "U/l", "U/ml"},
		{[]string{"GPT 31 ur"}, "31", "U/l", "U/ml"},
		{[]string{"TSH 2,1 mUn"}, "2,1", "mU/l", "mU/ml"},
		{[]string{"IgE 31 kUAN"}, "31", "kU/l", "kU/ml"},
		{[]string{"IgE 31 kUAn"}, "31", "kU/l", "kU/ml"},
		{[]string{"Kalium 4,1 mmoln"}, "4,1", "mmol/l", "mmol/ml"},
		{[]string{"Lipase 31 vl 13 - 60"}, "31", "U/l", "g/l /µl"},
		{[]string{"Ferritin 31 Hg/l", "Ferritin 31 ng/l"}, "31", "µg/l ng/ml", "ng/l mg/l pg/ml g/l"},
		{[]string{"Ferritin 31 ng/l", "Ferritin 31 Hg/l"}, "31", "µg/l", "ng/l mg/l"},
		{[]string{"Ferritin 31 pg/l 30 - 400"}, "31", "µg/l", "ng/l pg/ml mg/l"},
		{[]string{"Eisen 95 pg/di 60 - 160"}, "95", "µg/dl", "ng/dl mg/dl pg"},
		{[]string{"Erythrozyten 4,82 TA"}, "4,82", "T/l", "G/l /µl g/l"},
		{[]string{"Leukozyten 6,8 GA 4,0 - 10,0"}, "6,8", "G/l 10^9/l", "g/l T/l /µl"},
		{[]string{"Leukozyten 6,8 Tsd/pl"}, "6,8", "Tsd/µl G/l", "T/l /µl g/l"},
		{[]string{"Lymphozyten 1850 /pl"}, "1850", "/µl", "T/l G/l"},
		{[]string{"D-Dimer 0,31 mgA"}, "0,31", "mg/l", "mg/dl g/l"},
		{[]string{"TPO-AK 12 Uml"}, "12", "U/ml", "U/l IU/ml"},
		{[]string{"HbA1c 38 mmoVmol"}, "38", "mmol/mol", "mmol/l %"},

		// "g/l" and "G/l": a scan does not tell them apart, the name does.
		{[]string{"Leukozyten 6,8 G/l"}, "6,8", "G/l", "g/l"},
		{[]string{"Leukozyten 6,8 g/l"}, "6,8", "G/l", "g/l Tsd/µl"},
		{[]string{"Leukozyten 6,8 g/I"}, "6,8", "G/l", "g/l"},
		{[]string{"Albumin 44 g/l"}, "44", "g/l", "G/l"},
		{[]string{"Albumin 44 G/l"}, "44", "g/l", "G/l 10^9/l"},
		{[]string{"Albumin 44 G/I 35 - 52"}, "44", "g/l", "G/l"},

		// written together with the number
		{[]string{"IgG 11,3GN 7 - 16"}, "11,3", "g/l", "G/l mg/dl"},
		{[]string{"GPT 31UA"}, "31", "U/l", "g/l"},
		{[]string{"Leukozyten 6,8G/"}, "6,8", "G/l", "g/l"},

		// The page shows the unit: as without the table, also an unusual one.
		{[]string{"GPT 0,52 µkat/l"}, "0,52", "µkat/l", "U/l"},
		{[]string{"Pankreasamylase 0,52 µkat/l"}, "0,52", "µkat/l", "U/l"},
		{[]string{"Ferritin 31 mmol/l"}, "31", "mmol/l", "µg/l µmol/l"},
		{[]string{"Ferritin 31 mg/l"}, "31", "mg/l", "µg/l"},
		{[]string{"Harnstoff 31 mg/dl"}, "31", "mg/dl", "mmol/l mg/l"},
		{[]string{"Lipase 31 kU/l"}, "31", "kU/l", "U/l"},
		{[]string{"aPTT 31 s 25 - 37"}, "31", "s", "g %"},
		// A single letter shows too little, if it is not usual.
		{[]string{"Hämatokrit 46 S 33 - 45", "Hämatokrit 46 %", "Hämatokrit 46 S"}, "46", "%", "s"},

		// A name that is not in the table: as without it.
		{[]string{"Ablesung 6,8 G/l"}, "6,8", "G/l g/l", "T/l"},
		{[]string{"Ablesung 31 un"}, "31", "", "U/l"},
		{[]string{"Ablesung 31 s"}, "31", "s", "%"},
		{[]string{"Ferritin-Index 31 ng/l"}, "31", "ng/l", "µg/l"},
	} {
		for _, u := range strings.Fields(c.yes) {
			if !readingsConfirm(c.value, u, c.readings...) {
				t.Errorf("%q: %s %s is not confirmed", c.readings, c.value, u)
			}
		}
		for _, u := range strings.Fields(c.no) {
			if readingsConfirm(c.value, u, c.readings...) {
				t.Errorf("%q: %s %s is confirmed", c.readings, c.value, u)
			}
		}
	}
}

// The table never confirms anything alone, and it corrects no value.
func TestUsualUnits_Refused(t *testing.T) {
	for _, c := range []struct {
		name     string
		readings []string
		value    string
		units    string
	}{
		{"no unit on the page", []string{"GPT 31 10 - 50"}, "31", "U/l µkat/l"},
		{"no unit, and a word", []string{"GPT 31 normal"}, "31", "U/l"},
		{"no unit, and a mark", []string{"GPT 31 H 10 - 50"}, "31", "U/l"},
		{"a word as the name goes on", []string{"GPT un 31"}, "31", "U/l"},
		{"s. u.", []string{"GPT 31 s. u."}, "31", "U/l"},
		{"a single letter", []string{"GPT 31 u"}, "31", "U/l"},
		{"a single letter that is a gram elsewhere", []string{"Leukozyten 6,8 G"}, "6,8", "g g/l G/l"},
		{"a single letter that is a second elsewhere", []string{"Hämatokrit 46 S 33 - 45"}, "46", "s %"},
		{"a single letter in every reading", []string{"Zink 12,4 g 9,9 - 17,1", "Zink 12,4 g 9,9 - 17,1"}, "12,4", "g µg/dl"},
		{"the other number", []string{"GPT 37 un"}, "31", "U/l"},
		{"another unit in two readings", []string{"GPT 31 un", "GPT 31 mg/dl", "GPT 31 mg/dl"}, "31", "U/l"},
		{"an unusual unit in two readings", []string{"Ferritin 31 Hg/l", "Ferritin 31 mg/l", "Ferritin 31 mg/l"}, "31", "µg/l"},
		{"a usual unit that looks like two of them", []string{"Leukozyten 6800 /nl"}, "6800", "/µl G/l"},
		{"two usual units with a factor", []string{"Troponin 14 ng/l"}, "14", "µg/l ng/ml"},
		{"two usual units with a factor, misread", []string{"Troponin 14 nq/l"}, "14", "µg/l ng/l"},
		{"a factor of 1000 between name and unit", []string{"Ferritin 31 ng/l", "Ferritin 31 ng/l"}, "31", "µg/l ng/l"},
		{"the micro sign lost", []string{"Ferritin 31 g/l"}, "31", "µg/l g/l"},
		{"grams of a day", []string{"Albumin 44 g/24h"}, "44", "g/l"},
		{"a longer unit", []string{"GFR 92 mlmin/1,73m?"}, "92", "ml/min"},
		{"a misread U/ml", []string{"GPT 31 U/rnl", "GPT 31 U/ml", "GPT 31 U/ml"}, "31", "U/l"},
		{"a misread mg/ml without its slash", []string{"CRP 31 mgnl"}, "31", "mg/l"},
		{"a misread mg/ml, only its m is left", []string{"CRP 31 mgin"}, "31", "mg/l"},
		{"behind a reference label", []string{"GPT 31 Ref. 10 - 50 un"}, "31", "U/l"},
	} {
		for _, u := range strings.Fields(c.units) {
			if readingsConfirm(c.value, u, c.readings...) {
				t.Errorf("%s: %q confirms %s %s", c.name, c.readings, c.value, u)
			}
		}
	}
}

// What the OCR makes of a printed "/ml" is no "/l", which is a factor of 1000: for every name
// of the table and every unit per liter, and for the units of health without the table.
func TestUsualUnits_MilliliterIsNoLiter(t *testing.T) {
	milliliters := strings.Fields("/rnl /rn1 /rnI /nnl /nl /n1 /n /inl /iril /rl /r /Ml /Nl rnl rn1 rnI nnl inl in1 irnl /irnl rl rn nn")
	rules := moduleRules["health"]
	units := map[string]bool{}
	check := func(d *document, name, unit, read string) {
		if _, ok := d.matchAnyAt(2, rules.unitKeys(unit)); ok {
			t.Errorf("%s: %s counts as %s", name, read, unit)
		}
	}
	pagesOf := map[string]map[string]*document{}
	read := func(unit string) map[string]*document {
		head, ok := strings.CutSuffix(unit, "/l")
		if !ok || head == "" || strings.ContainsAny(head, "0123456789") || pagesOf[unit] != nil {
			return pagesOf[unit]
		}
		pages := map[string]*document{}
		for _, ml := range milliliters {
			for _, h := range []string{head, strings.Replace(head, "µ", "H", 1), strings.Replace(head, "µ", "u", 1)} {
				pages[h+ml] = newReadings(Entry{}, scanned("Wert 31 "+h+ml+" 10 - 50"))
			}
		}
		pagesOf[unit] = pages
		return pages
	}
	for _, v := range catalog["health"].usual {
		for _, u := range v.Units {
			for word, page := range read(u) {
				units[u] = true
				check(page, "no name", u, word)
				for _, name := range v.Names {
					check(page.forName(name), name, u, word)
				}
			}
		}
	}
	if len(units) < 10 {
		t.Errorf("only %d units per liter in the table", len(units))
	}
	for _, group := range rules.units {
		for word, page := range read(group[0]) {
			check(page, "no name", group[0], word)
		}
	}
}

// What stands in the text of a PDF is meant.
func TestUsualUnits_TextLayer(t *testing.T) {
	for _, c := range []struct {
		row, value, unit string
		want             bool
	}{
		{"GPT 31 un", "31", "U/l", false},
		{"Ferritin 31 pg/l", "31", "µg/l", false},
		{"Ferritin 31 ng/l", "31", "ng/l", true},
		{"Leukozyten 6,8 g/l", "6,8", "g/l", true},
		{"Leukozyten 6,8 g/l", "6,8", "G/l", true},
		// Case is the only difference, and the usual one is printed.
		{"Leukozyten 6,8 G/l", "6,8", "G/l", true},
		{"Leukozyten 6,8 G/L", "6,8", "10^9/l", true},
		{"Leukozyten 6,8 G/l", "6,8", "g/l", false},
		{"Albumin 44 g/l", "44", "g/l", true},
		{"Albumin 44 g/l", "44", "G/l", false},
	} {
		r := probePages(c.row)
		for i := range r.Words {
			r.Words[i].Source = SourcePDFText
		}
		if got := pageConfirms("health", c.value, c.unit, r); got != c.want {
			t.Errorf("%q in a PDF, %s %s: confirmed %v", c.row, c.value, c.unit, got)
		}
	}
}

// The table never makes another unit of one that is printed clearly, whatever the name:
// for every name in it and every unit laboratories print.
func TestUsualUnits_KeepUnitsApart(t *testing.T) {
	printed := strings.Fields(`g/l g/dl mg/l mg/dl mg/ml µg/l µg/dl µg/ml ng/l ng/dl ng/ml pg/ml g/ml mol/l mmol/l µmol/l nmol/l pmol/l fmol/l
		mval/l mosm/kg mosmol/kg mmol/kg U/l mU/l kU/l U/ml mU/ml µU/ml kU/ml IU/l mIU/l kIU/l IU/ml mIU/ml µIU/ml IE/l IE/ml AU/ml RE/ml
		µkat/l nkat/l G/l T/l /ml /µl /nl /pl ml/min l/min 10^3/µl 10^6/µl 10^9/l 10^12/l Tsd/µl Mio/µl % ‰ mmol/mol µmol/mol g/mol
		mg/g µg/g mg/mmol g/mmol mg/d g/d mg/24h g/24h ml/24h mmol/24h mm/h mm cm mmHg kPa fl pg fmol sek sec min h kg mg µg ml dl g U`)
	rules := moduleRules["health"]
	for _, p := range printed {
		if slices.Contains(rules.misreadings, p) {
			continue // on a scan rather "/µl"
		}
		page := newReadings(Entry{}, scanned("Wert 31 "+p+" 10 - 50"))
		for _, v := range catalog["health"].usual {
			d := page.forName(v.Names[0])
			for _, u := range v.Units {
				keys := rules.unitKeys(u)
				if _, without := page.matchAnyAt(2, keys); without || normalizeKey(p) == normalizeKey(u) {
					continue // "g/l" and "G/l" have the same key: TestUsualUnits
				}
				if _, ok := d.matchAnyAt(2, keys); ok {
					t.Errorf("%s: a printed %s counts as %s", v.Names[0], p, u)
				}
			}
		}
	}
}

// Another category has a table of its own, and one without a table knows no usual unit.
func TestUsualUnits_OfAnotherModule(t *testing.T) {
	texts := maps.Clone(running)
	confirmed := func() (tempo, wind, other bool) {
		withCatalog(t, texts)
		return pageConfirms("running", "7,9", "min/km", scanned("Tempo 7,9 minkm")),
			pageConfirms("running", "7,9", "min/km", scanned("Wind 7,9 minkm")),
			pageConfirms("running", "31", "U/l", scanned("GPT 31 un"))
	}
	if tempo, wind, other := confirmed(); tempo || wind || other {
		t.Errorf("without a table: Tempo %v, Wind %v, GPT %v confirmed", tempo, wind, other)
	}
	texts["running/usual_units.json"] = `[{ "names": ["tempo"], "units": ["min/km"] }]`
	if tempo, wind, other := confirmed(); !tempo || wind || other {
		t.Errorf("with a table: Tempo %v, Wind %v, GPT %v confirmed, want only Tempo", tempo, wind, other)
	}
}

// A unit of several words, also with the reference before it: its second half is no
// unit of its own ("/l" what is left of "/µl").
func TestUsualUnits_InTwoWords(t *testing.T) {
	for _, c := range []struct {
		row, value, yes, no string
	}{
		{"Thrombozyten 231.000 (150.00 - 350.00) G /l", "231.000", "G/l", "/µl g/l"},
		{"Leukozyten 6.120 (4.000 - 8.500) G /1", "6.120", "G/l", "/µl g/l"},
		{"Thrombozyten 231.000 G /1 150.00 - 350.00", "231.000", "G/l", "/µl g/l"},
		{"Leukozyten 6,1 (4,0 - 8,5) 10^9 /l", "6,1", "G/l", "/µl g/l"},
		{"Leukozyten 5180 (4000 - 10000) /µl", "5180", "/µl", "G/l g/l"},
		// A bound of 1 is no "/" of "/µl".
		{"Eosinophile 7 1 - 4 %", "7", "%", "G/l /µl"},
		{"Eosinophile 3,2 (1 - 4) %", "3,2", "%", "G/l"},
		// Two units stay two.
		{"Leukozyten 6,1 (4,0 - 8,5) G /l /µl", "6,1", "", "G/l /µl"},
	} {
		unit := func(u string) string { return strings.Replace(u, "G/l", "G /l", 1) }
		for _, u := range strings.Fields(c.yes) {
			if !readingsConfirm(c.value, u, c.row) || !readingsConfirm(c.value, unit(u), c.row) {
				t.Errorf("%q: %s %s is not confirmed", c.row, c.value, u)
			}
		}
		for _, u := range strings.Fields(c.no) {
			if readingsConfirm(c.value, u, c.row) {
				t.Errorf("%q: %s %s is confirmed", c.row, c.value, u)
			}
		}
	}
}

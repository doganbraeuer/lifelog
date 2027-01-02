package core

import (
	"fmt"
	"strings"
	"testing"
)

// fieldFact is a fact with a field; unit, row and date can be left out.
func fieldFact(field, value, unit string, row int, date string) Fact {
	f := Fact{Name: field, Field: field, Value: value, Row: row}
	if unit != "" {
		f.Unit = &unit
	}
	if date != "" {
		f.Date = &date
	}
	return f
}

// valueEntry is an entry of the kind with these facts, f1 to fn.
func valueEntry(kind string, facts ...Fact) Entry {
	e := Entry{Module: "health", Type: kind, Facts: facts}
	for i := range facts {
		e.Facts[i].ID = fmt.Sprint("f", i+1)
	}
	return e
}

// valueCase asks for the first fact; the other ones are right. Each reading is a page of
// columnsPage.
type valueCase struct {
	name     string
	kind     string
	facts    []Fact
	want     bool
	readings []string
}

func (c valueCase) check(t *testing.T, e Entry) {
	t.Helper()
	c.checkOn(t, e, columnsPage)
}

func (c valueCase) checkOn(t *testing.T, e Entry, makePage func(source string, readings ...string) OCRResult) {
	t.Helper()
	sources := []string{SourceOCR}
	if len(c.readings) == 1 {
		sources = append(sources, SourcePDFText)
	}
	for _, source := range sources {
		page := makePage(source, c.readings...)
		if got := field(t, Verify(e, page, checkTime), "facts.f1").Status == FieldConfirmed; got != c.want {
			t.Errorf("%s (%s): confirmed %t, want %t; %v", c.name, source, got, c.want, FactMissReasons(e, page))
		}
	}
}

func list(f ...Fact) []Fact { return f }

// A value that has a field is looked for without its name, which nobody prints.
func TestVerify_ValuesWithAField(t *testing.T) {
	plan := "Musterol  400 mg  1-0-1\nBeispielan  20 mg  0-0-1"
	// row 2 of the plan is asked for, with this fact in it
	inPlan := func(asked Fact) []Fact {
		all := list(asked)
		for _, f := range list(
			fieldFact("medicine", "Musterol", "", 1, ""), fieldFact("strength", "400", "mg", 1, ""), fieldFact("intake", "1-0-1", "", 1, ""),
			fieldFact("medicine", "Beispielan", "", 2, ""), fieldFact("strength", "20", "mg", 2, ""), fieldFact("intake", "0-0-1", "", 2, "")) {
			if f.Row != asked.Row || f.Field != asked.Field {
				all = append(all, f)
			}
		}
		return all
	}
	twice := "Musterol  400 mg  1-0-0\nMusterol  400 mg  0-0-1"
	card := "Infusionspass 2026\n12.01.  Ferromust  200 mg\n26.01.  Ferromust  500 mg"
	inCard := func(amount string) []Fact {
		return list(fieldFact("amount", amount, "mg", 2, "2026-01-26"), fieldFact("preparation", "Ferromust", "", 2, "2026-01-26"), fieldFact("preparation", "Ferromust", "", 1, "2026-01-12"))
	}
	diagnoses := "Diagnosen: Eisenmangel ohne Anämie, Vitamin-D-Mangel"
	infusion := "Infusion 500 mg\nTrägerlösung 250 ml"
	headings := "Menge (mg)  Volumen (ml)\n500  250"
	for _, c := range []valueCase{
		{"the strength of the other row", "prescription", inPlan(fieldFact("strength", "400", "mg", 2, "")), false, []string{plan}},
		{"a medicine in its row", "prescription", inPlan(fieldFact("medicine", "Beispielan", "", 2, "")), true, []string{plan}},
		{"the medicine of the other row", "prescription", inPlan(fieldFact("medicine", "Musterol", "", 2, "")), false, []string{plan}},
		{"the same medicine twice a day", "prescription", list(fieldFact("medicine", "Musterol", "", 2, ""), fieldFact("strength", "400", "mg", 2, ""), fieldFact("intake", "0-0-1", "", 2, ""),
			fieldFact("medicine", "Musterol", "", 1, ""), fieldFact("strength", "400", "mg", 1, ""), fieldFact("intake", "1-0-0", "", 1, "")), true, []string{twice}},
		{"a row that only its date tells apart", "infusion", inCard("500"), true, []string{card}},
		{"the amount of another day", "infusion", inCard("200"), false, []string{card}},
		{"two rows that say the same", "prescription", list(fieldFact("medicine", "Musterol", "", 2, ""), fieldFact("strength", "400", "mg", 2, ""),
			fieldFact("medicine", "Musterol", "", 1, ""), fieldFact("strength", "400", "mg", 1, "")), true, []string{"Musterol  400 mg\nMusterol  400 mg"}},
		{"the strength of another row in the line", "prescription", list(fieldFact("strength", "400", "mg", 1, ""), fieldFact("medicine", "Musterol", "", 1, ""),
			fieldFact("intake", "1-0-0", "", 1, ""), fieldFact("strength", "20", "mg", 2, ""), fieldFact("medicine", "Musterol", "", 2, ""), fieldFact("intake", "0-0-1", "", 2, "")), true,
			[]string{"Musterol  400 mg  1-0-0  statt 20 mg\nMusterol  20 mg  0-0-1"}},
		{"two values that only their row tells apart", "prescription", list(fieldFact("intake", "1-0-0", "", 2, ""), fieldFact("medicine", "Musterol", "", 2, ""),
			fieldFact("medicine", "Beispielan", "", 1, ""), fieldFact("intake", "0-0-1", "", 1, "")), false, []string{"Beispielan  1-0-0\nMusterol  0-0-1"}},
		{"one of several diagnoses", "doctor_letter", list(fieldFact("result", "Eisenmangel", "", 0, "")), true, []string{diagnoses}},
		// Known limit: the check cannot read a "without".
		{"what the patient does not have", "doctor_letter", list(fieldFact("result", "Anämie", "", 0, "")), true, []string{diagnoses}},
		{"only whole words", "doctor_letter", list(fieldFact("result", "Mangel", "", 0, "")), false, []string{"Diagnose: Eisenmangel"}},
		{"a word with a number", "infusion", list(fieldFact("place", "Raum 3", "", 0, "")), true, []string{"Ambulanz, Raum 3"}},
		{"a short number alone", "prescription", list(fieldFact("pack", "30", "", 0, "")), false, []string{"Seite 30 von 42"}},
		{"a short number in its row", "prescription", list(fieldFact("pack", "30", "", 2, ""), fieldFact("medicine", "Beispielan", "", 2, ""), fieldFact("medicine", "Musterol", "", 1, "")), true,
			[]string{"Musterol  20\nBeispielan  30"}},
		{"a number without the unit that is printed", "prescription", list(fieldFact("pack", "100", "", 2, ""), fieldFact("medicine", "Beispielan", "", 2, ""), fieldFact("medicine", "Musterol", "", 1, "")), false,
			[]string{"Musterol  20 mg\nBeispielan  100 mg"}},
		{"value and unit", "infusion", list(fieldFact("amount", "500", "mg", 0, "")), true, []string{infusion}},
		{"another number with this unit", "infusion", list(fieldFact("amount", "250", "mg", 0, "")), false, []string{infusion}},
		{"this number with another unit", "infusion", list(fieldFact("amount", "500", "ml", 0, "")), false, []string{infusion}},
		{"the unit in the heading", "infusion", list(fieldFact("amount", "500", "mg", 0, "")), true, []string{headings}},
		{"the unit in another heading", "infusion", list(fieldFact("amount", "500", "ml", 0, "")), false, []string{headings}},
		{"the unit behind another number of the column", "infusion", list(fieldFact("amount", "250", "ml", 0, "")), false, []string{"Menge\n500 ml\n250"}},
		{"the unit in the heading, but another word behind the number", "infusion", list(fieldFact("amount", "500", "mg", 0, "")), false, []string{"Menge (mg)\n500 Tropfen"}},
		{"the unit before its number", "measurement", list(fieldFact("pulse", "68", "/min", 0, "")), true, []string{"Puls (/min): 68"}},
		{"a text over two lines", "doctor_letter", list(fieldFact("reason", "Schmerzen im Oberbauch", "", 0, "")), true, []string{"Vorstellung wegen Schmerzen im\nOberbauch."}},
		{"a cell of two lines", "doctor_letter", list(fieldFact("reason", "Schmerzen im Oberbauch", "", 0, "")), true, []string{"Grund  Schmerzen im  dreimal täglich\n_  Oberbauch  vor dem Essen"}},
		{"a word further below", "doctor_letter", list(fieldFact("reason", "Schmerzen im Oberbauch", "", 0, "")), false, []string{"Grund  Schmerzen im  dreimal täglich\n_\n_\n_  Oberbauch"}},
		{"words of two cells", "doctor_letter", list(fieldFact("reason", "Schmerzen im Knie", "", 0, "")), false, []string{"Grund  Schmerzen im  dreimal täglich\n_  Oberbauch  Knie"}},
		{"a letter misread", "doctor_letter", list(fieldFact("medicine", "Musterol", "", 0, "")), false, []string{"Mustenol", "Mustenol", "Musterul"}},
		{"the end of a number", "infusion", list(fieldFact("amount", "000", "mg", 0, "")), false, []string{"Menge 10 000 mg"}},
		{"a limit", "infusion", list(fieldFact("amount", "5", "mg", 0, "")), false, []string{"Menge < 5 mg"}},
		{"the end of a range", "infusion", list(fieldFact("amount", "10", "mg", 0, "")), false, []string{"Menge 5 - 10 mg"}},
		{"the start of a range", "prescription", list(fieldFact("pack", "1000", "", 0, "")), false, []string{"Packung 1000 - 2000"}},
		{"a text that is the unit of a number", "infusion", list(fieldFact("preparation", "Mg", "", 0, "")), false, []string{"Oxymust 600 mg"}},
		{"a text like a unit, before its number", "infusion", list(fieldFact("preparation", "Mg", "", 0, "")), true, []string{"Mg 500 mg"}},
		{"a text like a unit, behind the number of its item", "infusion", list(fieldFact("preparation", "Mg", "", 0, "")), true, []string{"3. Mg 500 mg"}},
		{"a text like a unit, behind a date", "infusion", list(fieldFact("preparation", "Mg", "", 0, "")), true, []string{"12.01.2026 Mg 500 mg"}},
		{"a text like a unit, in the cell behind a number", "infusion", list(fieldFact("preparation", "Mg", "", 0, "")), true, []string{"2  Mg"}},
		{"a text behind a number", "infusion", list(fieldFact("preparation", "Magnemust", "", 0, "")), true, []string{"2 Magnemust"}},
	} {
		c.check(t, valueEntry(c.kind, c.facts...))
	}
}

// Every other fact keeps the rule of its name: in a lab report, without a field and in
// an entered text.
func TestVerify_ValuesOfOtherRules(t *testing.T) {
	page := columnsPage(SourceOCR, "Ferritin 18 µg/l\nMusterol 400 mg")
	amount := fieldFact("amount", "400", "mg", 0, "")
	for _, c := range []struct {
		name string
		e    Entry
		want string
	}{
		{"a field", valueEntry("prescription", amount), FieldConfirmed},
		{"a field in a lab report", valueEntry("lab_report", amount), FieldUnconfirmed},
		{"no field, another name", valueEntry("prescription", Fact{Name: "Eisen", Value: "18", Unit: ptr("µg/l")}), FieldUnconfirmed},
		{"no field, its name", valueEntry("prescription", Fact{Name: "Ferritin", Value: "18", Unit: ptr("µg/l")}), FieldConfirmed},
	} {
		if got := field(t, Verify(c.e, page, checkTime), "facts.f1").Status; got != c.want {
			t.Errorf("%s: %s, want %s", c.name, got, c.want)
		}
	}
	// A short number counts in a text only beside its name.
	e := valueEntry("prescription", fieldFact("pack", "30", "", 2, ""), fieldFact("medicine", "Musterol", "", 2, ""), fieldFact("medicine", "Beispielan", "", 1, ""))
	e.FullText = "Musterol 30\nBeispielan"
	if got := field(t, VerifyText(e, checkTime), "facts.f1").Status; got != FieldUnconfirmed {
		t.Errorf("entered text: %s", got)
	}
}

// What a person added is checked like a value that was read.
func TestVerify_AddedValueWithAField(t *testing.T) {
	e := valueEntry("infusion", fieldFact("next", "07.09.2026", "", 0, ""), fieldFact("symptoms", "Kopfweh", "", 0, ""))
	e.Corrections = []Correction{{Field: "facts.f1.value", Corrected: ptr("07.09.2026")}, {Field: "facts.f2.value", Corrected: ptr("Kopfweh")}}
	v := Verify(e, columnsPage(SourcePDFText, "Nächster Termin: 07.09.2026"), checkTime)
	if a, b := field(t, v, "facts.f1").Status, field(t, v, "facts.f2").Status; a != FieldCorrectedConfirmed || b != FieldCorrectedUnconfirmed {
		t.Errorf("in the document %s, not in it %s", a, b)
	}
}

// The place is that of the value in its own row, with every line of its cell.
func TestVerify_PlaceOfAValueWithAField(t *testing.T) {
	page := columnsPage(SourceOCR, "Musterol  400 mg  nach dem\n_  _  Frühstück\nBeispielan  400 mg  nach dem\n_  _  Essen")
	for i := range page.Words {
		page.Words[i].Confidence = 90 - float64(i)
	}
	e := valueEntry("prescription", fieldFact("strength", "400", "mg", 2, ""), fieldFact("intake", "nach dem Essen", "", 2, ""), fieldFact("medicine", "Beispielan", "", 2, ""),
		fieldFact("medicine", "Musterol", "", 1, ""))
	v := Verify(e, page, checkTime)
	strength, intake := field(t, v, "facts.f1"), field(t, v, "facts.f2")
	if len(strength.Locations) != 1 || strength.Locations[0].Box.Y != page.Words[6].Box.Y || strength.Source != SourceOCR || *strength.Confidence != 82 {
		t.Errorf("strength: %+v", strength)
	}
	if len(intake.Locations) != 2 || intake.Locations[1].Box.Y <= intake.Locations[0].Box.Y {
		t.Errorf("intake: %+v", intake)
	}
}

// The rule is for the kinds and fields of every module.
func TestVerify_ValuesOfANewModule(t *testing.T) {
	withCatalog(t, running)
	for _, c := range []struct {
		value, unit string
		row         int
		want        string
	}{{"8,5", "km", 1, FieldConfirmed}, {"8,5", "km", 2, FieldUnconfirmed}, {"8,5", "km/h", 1, FieldUnconfirmed}, {"8,5", "", 1, FieldUnconfirmed}} {
		e := valueEntry("log", fieldFact("distance", c.value, c.unit, c.row, ""), fieldFact("route", "Donauweg", "", 1, ""), fieldFact("route", "Stadtpark", "", 2, ""))
		e.Module = "running"
		if got := field(t, Verify(e, columnsPage(SourcePDFText, "Donauweg  8,5 km\nStadtpark  5,0 km"), checkTime), "facts.f1").Status; got != c.want {
			t.Errorf("%s %s in row %d: %s, want %s", c.value, c.unit, c.row, got, c.want)
		}
	}
}

func TestFactMissReasons_ValuesWithAField(t *testing.T) {
	page := columnsPage(SourceOCR, "Musterol  400 mg  1-0-1\nBeispielan  20 mg  0-0-1")
	e := valueEntry("prescription", fieldFact("strength", "400", "mg", 2, ""), fieldFact("medicine", "Beispielan", "", 2, ""), fieldFact("intake", "0-0-1", "", 2, ""),
		fieldFact("medicine", "Musterol", "", 1, ""), fieldFact("intake", "1-0-1", "", 1, ""), fieldFact("result", "Migräne", "", 0, ""), fieldFact("result", "20", "ml", 0, ""), fieldFact("pack", "30", "", 0, ""), fieldFact("note", "", "", 0, ""),
		Fact{Name: "Eisen", Value: "400"})
	got := FactMissReasons(e, page)
	// The strength of the other row makes its two details doubtful as well.
	want := map[string]int{MissValueRow: 3, MissValue: 1, MissValueUnit: 1, MissValueShort: 1, MissName: 1}
	if len(got) != len(want) {
		t.Errorf("got %v", got)
	}
	for reason, n := range want {
		if got[reason] != n {
			t.Errorf("%s: %d, want %d", reason, got[reason], n)
		}
	}
	for reason := range got {
		if strings.Contains(reason, "400") {
			t.Errorf("a value in %q", reason)
		}
	}
}

// Behind a unit a "/" is no fraction, and a dash between two numbers with the same unit is
// a range.
func TestVerify_SignBehindTheUnit(t *testing.T) {
	amount := func(value, unit string) []Fact { return list(fieldFact("amount", value, unit, 0, "")) }
	for _, c := range []valueCase{
		{"a rate behind the amount", "infusion", amount("36", "ml"), true, []string{"Oxymust: 36ml / 3ml/min"}},
		{"a rate behind the amount, with a space", "infusion", amount("36", "ml"), true, []string{"Oxymust: 36 ml / 3 ml/min"}},
		{"a fraction", "infusion", amount("36", "ml"), false, []string{"Oxymust: 36 / 72 ml"}},
		{"the start of a range with units", "infusion", amount("5", "mg"), false, []string{"Oxymust: 5 mg - 10 mg"}},
		{"the end of a range with units", "infusion", amount("10", "mg"), false, []string{"Oxymust: 5 mg - 10 mg"}},
		{"the start of a range, the units with the numbers", "infusion", amount("5", "mg"), false, []string{"Oxymust: 5mg - 10mg"}},
		{"the end of a range, the units with the numbers", "infusion", amount("10", "mg"), false, []string{"Oxymust: 5mg - 10mg"}},
		{"a dash before something else", "infusion", amount("500", "mg"), true, []string{"Ferromust 500 mg - 2 x täglich"}},
		{"a dash before another unit", "infusion", amount("500", "mg"), true, []string{"Ferromust 500 mg - 250 ml"}},
	} {
		c.check(t, valueEntry(c.kind, c.facts...))
	}
}

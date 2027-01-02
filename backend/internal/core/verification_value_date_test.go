package core

import "testing"

// A value with its own date has to stand with this date.
func TestVerify_OwnDateOfAValue(t *testing.T) {
	const line, short, named = "09.03.2026 Ferromust 500 mg", "09.03. Ferromust 500 mg", "9. März Ferromust 500 mg"
	const rows = "26.01.2026  Ferromust  250 mg\n09.03.2026  Ferromust  500 mg"
	const born = "Infusionspass 2026\nMax Mustermann, geb. 01.01.1990\n"
	for _, c := range []struct {
		name, date, documentDate string
		want                     bool
		readings                 []string
	}{
		{"in its line", "2026-03-09", "", true, []string{line}},
		{"a day that stands nowhere", "2026-03-08", "", false, []string{line}},
		{"the day of its row", "2026-03-09", "", true, []string{rows}},
		{"the day of another row", "2026-01-26", "", false, []string{rows}},
		{"9.3.26", "2026-03-09", "", true, []string{"9.3.26 Ferromust 500 mg"}},
		{"9. März 2026", "2026-03-09", "", true, []string{"9. März 2026 Ferromust 500 mg"}},
		{"2026-03-09", "2026-03-09", "", true, []string{"2026-03-09 Ferromust 500 mg"}},
		{"in the title", "2026-03-09", "", true, []string{"09.03.2026\nFerromust 500 mg"}},
		{"in the title of the part before", "2026-03-09", "", false, []string{"09.03.2026\nFerromust 250 mg\n10.04.2026\nFerromust 500 mg"}},
		{"another date in the line, this one above", "2026-03-09", "", false, []string{"09.03.2026\n10.04.2026 Ferromust 500 mg"}},
		{"below the value", "2026-03-09", "", false, []string{"Ferromust 500 mg\nNächster Termin: 09.03.2026"}},

		{"no year, only the document date", "2026-03-09", "2026-11-30", true, []string{short}},
		{"no year, not that of the document date", "2025-03-09", "2026-11-30", false, []string{short}},
		{"no year anywhere", "2026-03-09", "", false, []string{short}},
		{"the year in the title, not that of birth", "2026-03-09", "", true, []string{born + short}},
		{"the year of birth", "1990-03-09", "", false, []string{born + short}},
		{"a year that stands nowhere", "2025-03-09", "", false, []string{born + short}},
		{"a birth date by name", "2026-03-09", "2026-11-30", true, []string{"Geboren am 9. März 1990\n" + short}},
		{"two years in the title, the first", "2025-03-09", "2026-11-30", false, []string{"Infusionen 2025 / 2026\n" + short}},
		{"two years in the title, the second", "2026-03-09", "2026-11-30", false, []string{"Infusionen 2025/26\n" + short}},
		{"the year in the title before the document date", "2026-03-09", "2026-11-30", false, []string{"Infusionen 2025\n" + short}},
		{"the nearest title", "2026-03-09", "", true, []string{"Infusionen 2025\n" + short + "\nInfusionen 2026\n" + short}},
		{"no year is a number with a unit", "2026-03-09", "2026-11-30", true, []string{"Tagesdosis 2000 mg\n" + short}},
		{"a month by name", "2026-03-09", "", true, []string{born + named}},
		{"a month by name with another year", "2026-03-09", "2026-11-30", false, []string{"9. März 2025 Ferromust 500 mg"}},
		{"a date and another year behind it", "2026-03-09", "2026-11-30", false, []string{"09.03. 2025 Ferromust 500 mg"}},
		{"a number that looks like the day", "2026-03-09", "2026-11-30", false, []string{"09.03 Ferromust 500 mg"}},
		{"the year read by another reading", "2026-03-09", "", true, []string{"Infusionspass 2O26\n" + short, "Infusionspass 2026\n" + short}},
		{"another year read by another reading", "2026-03-09", "2026-11-30", false, []string{"Infusionspass 2O25\n" + short, "Infusionspass 2025\n" + short}},

		{"more readings show another day", "2026-03-09", "", false, []string{line, "09.08.2026 Ferromust 500 mg", "09.08.2026 Ferromust 500 mg"}},
		{"one reading shows another day", "2026-03-09", "", true, []string{"09.08.2026 Ferromust 500 mg", line, line}},
		{"read by another reading", "2026-03-09", "", true, []string{"O9.O3.2O26 Ferromust 500 mg", "09.03.2026 Ferromust 5OO mg"}},
	} {
		e := valueEntry("infusion", fieldFact("amount", "500", "mg", 1, c.date))
		if c.name == "the day of its row" || c.name == "the day of another row" {
			e = valueEntry("infusion", fieldFact("amount", "500", "mg", 2, c.date), fieldFact("preparation", "Ferromust", "", 2, "2026-03-09"),
				fieldFact("preparation", "Ferromust", "", 1, "2026-01-26"), fieldFact("amount", "250", "mg", 1, "2026-01-26"))
		}
		if c.documentDate != "" {
			e.DocumentDate = &c.documentDate
		}
		valueCase{name: c.name, want: c.want, readings: c.readings}.check(t, e)
	}
}

// Where a table prints the dates in its lines, a line without one does not belong to the
// date above it. That also holds for a date that stands once for several lines.
func TestVerify_LineWithoutItsDate(t *testing.T) {
	e := valueEntry("infusion", fieldFact("amount", "500", "mg", 2, "2026-01-26"), fieldFact("preparation", "Magnemust", "", 2, "2026-01-26"),
		fieldFact("preparation", "Ferromust", "", 1, "2026-01-26"), fieldFact("amount", "250", "mg", 1, "2026-01-26"))
	valueCase{name: "a date for two lines", want: false, readings: []string{"26.01.2026  Ferromust  250 mg\n_  Magnemust  500 mg"}}.check(t, e)
	valueCase{name: "a title for two lines", want: true, readings: []string{"26.01.2026\nFerromust  250 mg\nMagnemust  500 mg"}}.check(t, e)
}

// The date a person corrected is not searched, nor that of a value they added: the
// status says whether value and unit were found.
func TestVerify_CorrectedOwnDate(t *testing.T) {
	page := columnsPage(SourcePDFText, "09.03.2026 Ferromust 500 mg\nEisen 18 µg/dl")
	for _, c := range []struct {
		name, corrected, status string
	}{
		{"corrected", "facts.f1.date", FieldCorrectedConfirmed},
		{"added", "facts.f1.value", FieldCorrectedConfirmed},
		{"another one corrected", "facts.f2.date", FieldUnconfirmed},
	} {
		for _, f := range []Fact{fieldFact("amount", "500", "mg", 1, "2026-04-01"), {Name: "Eisen", Value: "18", Unit: ptr("µg/dl"), Date: ptr("2026-04-01")}} {
			e := valueEntry("infusion", f)
			e.Corrections = []Correction{{Field: c.corrected}}
			if got := field(t, Verify(e, page, checkTime), "facts.f1").Status; got != c.status {
				t.Errorf("%s, %s: %s, want %s", c.name, f.Name, got, c.status)
			}
		}
	}
}

// For a value that is found by its name its own date has to stand in the document.
func TestVerify_OwnDateOfANamedValue(t *testing.T) {
	page := probePages("Werte 09.03.2026|Ferritin 18 µg/l~Werte 10.04.|Kalium 4,1 mmol/l")
	for _, c := range []struct {
		name, value, unit, date string
		want                    bool
	}{
		{"Ferritin", "18", "µg/l", "2026-03-09", true},
		{"Ferritin", "18", "µg/l", "2026-03-08", false},
		{"Ferritin", "18", "µg/l", "2026-04-10", true}, // on the other page
		{"Kalium", "4,1", "mmol/l", "2026-04-10", true},
		{"Kalium", "4,1", "mmol/l", "2025-04-10", false},
	} {
		for _, kind := range []string{"lab_report", "infusion"} {
			e := valueEntry(kind, Fact{Name: c.name, Value: c.value, Unit: &c.unit, Date: &c.date})
			e.DocumentDate = ptr("2026-04-30")
			if got := field(t, Verify(e, page, checkTime), "facts.f1").Status == FieldConfirmed; got != c.want {
				t.Errorf("%s: %s %s: confirmed %t, want %t", kind, c.name, c.date, got, c.want)
			}
		}
	}
}

// The date of the document as the own date of a value says no more than none: a model
// often writes it to every value. Only a line or a title of another day speaks against it.
func TestVerify_DocumentDateAsOwnDate(t *testing.T) {
	const day = "2026-03-09"
	amount := list(fieldFact("amount", "500", "mg", 0, day))
	twoRows := func(date string) []Fact {
		return list(fieldFact("preparation", "Ferromust", "", 1, date), fieldFact("amount", "500", "mg", 1, date),
			fieldFact("preparation", "Magnemust", "", 2, "2026-01-26"), fieldFact("amount", "20", "mg", 2, "2026-01-26"))
	}
	for _, c := range []valueCase{
		{"a date of birth between title and line", "infusion", amount, true, []string{"Infusionsprotokoll  Datum 09.03.2026\nMax Mustermann, geb. 01.01.1990\nFerromust 500 mg"}},
		{"another date between title and line", "infusion", amount, true, []string{"Infusionsprotokoll 09.03.2026\nNächster Termin 10.04.2026\nFerromust 500 mg"}},
		{"below the value", "infusion", amount, true, []string{"Infusionsprotokoll\nFerromust 500 mg\nBeispielstadt, 09.03.2026"}},
		{"it stands nowhere", "infusion", amount, true, []string{"Infusionsprotokoll\nFerromust 500 mg"}},
		{"a value that is a date itself", "infusion", list(fieldFact("next", "10.04.2026", "", 0, day)), true, []string{"Infusionsprotokoll 09.03.2026\nNächster Termin: 10.04.2026"}},
		{"its line shows another day", "infusion", list(fieldFact("preparation", "Ferromust", "", 1, day), fieldFact("preparation", "Magnemust", "", 2, "2026-01-26")), false,
			[]string{"Ausdruck 09.03.2026\n12.01.2026  Ferromust\n26.01.2026  Magnemust"}},
		{"a title of another day", "infusion", amount, false, []string{"12.01.2026\nFerromust 250 mg\n26.01.2026\nFerromust 500 mg"}},
		{"a title of another day with its weekday", "infusion", amount, false, []string{"Ausdruck 09.03.2026\nMo., 26.01.2026\nFerromust 500 mg"}},
		{"a title of another day with the month as a word", "infusion", amount, false, []string{"Ausdruck 09.03.2026\n9. Februar 2026\nFerromust 500 mg"}},
		{"its own title, another one above", "infusion", amount, true, []string{"26.01.2026\nFerromust 250 mg\n09.03.2026\nFerromust 500 mg"}},
		{"one reading shows another day in the line", "infusion", amount, false, []string{"Ferromust 500 mg", "12.01.2026 Ferromust 500 mg", "Ferromust 500 mg"}},
		{"the line of its row in a list", "infusion", twoRows(day), true, []string{"26.01.2026  Magnemust  20 mg\n09.03.2026  Ferromust  500 mg"}},
		{"the line of another row in a list", "infusion", list(fieldFact("preparation", "Magnemust", "", 1, day), fieldFact("preparation", "Ferromust", "", 2, "2026-01-26")), false,
			[]string{"26.01.2026  Magnemust\n09.03.2026  Ferromust"}},
	} {
		e := valueEntry(c.kind, c.facts...)
		e.DocumentDate = ptr(day)
		c.check(t, e)
	}
}

// A letter of two pages prints its day only on the first one.
func TestVerify_DocumentDateOnAnotherPage(t *testing.T) {
	for _, page := range []string{"Arztbrief 09.03.2026|Max Mustermann, geb. 01.01.1990~Diagnose: Eisenmangel|Ferritin 18 µg/l", "Arztbrief~Diagnose: Eisenmangel|Ferritin 18 µg/l"} {
		e := valueEntry("doctor_letter", fieldFact("result", "Eisenmangel", "", 0, "2026-03-09"), Fact{Name: "Ferritin", Value: "18", Unit: ptr("µg/l"), Date: ptr("2026-03-09")})
		e.DocumentDate = ptr("2026-03-09")
		v := Verify(e, probePages(page), checkTime)
		for _, id := range []string{"facts.f1", "facts.f2"} {
			if got := field(t, v, id).Status; got != FieldConfirmed {
				t.Errorf("%q: %s %s", page, id, got)
			}
		}
	}
}

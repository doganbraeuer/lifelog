package core

import (
	"fmt"
	"strings"
	"testing"
)

// A table with a column per day: the day of a value is the one above its own cell.
func TestVerify_ColumnPerDay(t *testing.T) {
	const first, second = "2022-04-04", "2022-04-05"
	pressure := func(value string, row int, date string) Fact {
		return fieldFact("blood_pressure", value, "", row, date)
	}
	const table = "Datum  4.4.2022  5.4.2022\nBlutdruck  140/90  130/82"
	const words = "Datum  4.4.2022  5.4.2022\nPräparat  Ferromust  Magnemust"
	const units = "Datum  4.4.2022  5.4.2022\nBlutdruck (mmHg)  140/90  130/82\nPuls (/min)  66  68"
	const parts = "Abnahme:  12.01.2026  Befund:  14.01.2026\nFerromust  500 mg"
	const stay = "Aufenthalt 12.01.2026 bis 14.01.2026\nFerromust  500 mg"
	// The four values of units: pressure and pulse of both rows, the first of them is asked for.
	inUnits := func(asked int, day1, day2, pulse1, pulse2 string) []Fact {
		all := list(fieldFact("blood_pressure", "140/90", "mmHg", 1, day1), fieldFact("pulse", pulse1, "/min", 1, day1),
			fieldFact("blood_pressure", "130/82", "mmHg", 2, day2), fieldFact("pulse", pulse2, "/min", 2, day2))
		all[0], all[asked] = all[asked], all[0]
		return all
	}
	amount := func(date string) []Fact { return list(fieldFact("amount", "500", "mg", 0, date)) }
	for _, c := range []valueCase{
		{"the first day", "measurement", list(pressure("140/90", 1, first), pressure("130/82", 2, second)), true, []string{table}},
		{"the second day", "measurement", list(pressure("130/82", 2, second), pressure("140/90", 1, first)), true, []string{table}},
		{"the first day at every value", "measurement", list(pressure("130/82", 2, first), pressure("140/90", 1, first)), false, []string{table}},
		{"the days exchanged, the first one", "measurement", list(pressure("140/90", 1, second), pressure("130/82", 2, first)), false, []string{table}},
		{"the days exchanged, the second one", "measurement", list(pressure("130/82", 2, first), pressure("140/90", 1, second)), false, []string{table}},
		{"no row, the day of the next column", "measurement", list(pressure("140/90", 0, second)), false, []string{table}},
		{"no row, the day of the column before", "measurement", list(pressure("130/82", 0, first)), false, []string{table}},
		{"no row, its own day", "measurement", list(pressure("130/82", 0, second)), true, []string{table}},
		{"only a line of days", "measurement", list(pressure("130/82", 0, first)), false, []string{"4.4.2022  5.4.2022\n140/90  130/82"}},
		{"days without their year", "measurement", list(pressure("130/82", 2, second), pressure("140/90", 1, first)), true, []string{"Blutdruckpass 2022\nDatum  Mo 4.4.  Di 5.4.\nBlutdruck  140/90  130/82"}},
		{"days without their year, the wrong one", "measurement", list(pressure("130/82", 2, first), pressure("140/90", 1, first)), false, []string{"Blutdruckpass 2022\nDatum  Mo 4.4.  Di 5.4.\nBlutdruck  140/90  130/82"}},
		{"words", "infusion", list(preparation("Magnemust", 2, second), preparation("Ferromust", 1, first)), true, []string{words}},
		{"words, the day of the other column", "infusion", list(preparation("Magnemust", 2, first), preparation("Ferromust", 1, first)), false, []string{words}},

		{"unit in the title, pressure 1", "measurement", inUnits(0, first, second, "66", "68"), true, []string{units}},
		{"unit in the title, pulse 1", "measurement", inUnits(1, first, second, "66", "68"), true, []string{units}},
		{"unit in the title, pressure 2", "measurement", inUnits(2, first, second, "66", "68"), true, []string{units}},
		{"unit in the title, pulse 2", "measurement", inUnits(3, first, second, "66", "68"), true, []string{units}},
		{"unit in the title, the days exchanged, pressure", "measurement", inUnits(2, second, first, "66", "68"), false, []string{units}},
		{"unit in the title, the days exchanged, pulse", "measurement", inUnits(1, second, first, "66", "68"), false, []string{units}},
		{"unit in the title, the pulses exchanged, 1", "measurement", inUnits(1, first, second, "68", "66"), false, []string{units}},
		{"unit in the title, the pulses exchanged, 2", "measurement", inUnits(3, first, second, "68", "66"), false, []string{units}},
		{"a second number in a table without days", "measurement", list(fieldFact("pulse", "68", "/min", 0, "")), false, []string{"Puls (/min)  66  68"}},

		{"the day above is not read", "measurement", list(pressure("140/90", 0, second)), false, []string{strings.ReplaceAll(table, "4.4.2022", "_")}},
		{"the day above is misread", "measurement", list(pressure("140/90", 0, second)), false, []string{strings.ReplaceAll(table, "4.4.2022", "4.A.2022")}},
		{"the day above is not read, the other one is right", "measurement", list(pressure("130/82", 0, second)), true, []string{strings.ReplaceAll(table, "4.4.2022", "_")}},

		{"two dates with a title each, the first", "infusion", amount(day1), true, []string{parts}},
		{"two dates with a title each, the second", "infusion", amount("2026-01-14"), true, []string{parts}},
		{"from and until, the first", "infusion", amount(day1), true, []string{stay}},
		{"from and until, the second", "infusion", amount("2026-01-14"), true, []string{stay}},
	} {
		for _, documentDate := range []string{first, "2022-04-20"} {
			e := valueEntry(c.kind, c.facts...)
			e.DocumentDate = &documentDate
			byDate := c
			byDate.name += ", document of " + documentDate
			byDate.check(t, e)
		}
	}
}

// The same for a value that is found by its name. What the check takes for the value of the
// name is not part of this: of two numbers it is the first one.
func TestVerify_ColumnPerDayOfANamedValue(t *testing.T) {
	page := columnsPage(SourceOCR, "Datum  4.4.2022  5.4.2022\nFerritin  18 µg/l  20 µg/l")
	for _, kind := range []string{"lab_report", "infusion"} {
		for _, documentDate := range []string{"2022-04-04", "2022-04-20"} {
			for date, want := range map[string]bool{"2022-04-04": true, "2022-04-05": false, "": true} {
				f := Fact{Name: "Ferritin", Value: "18", Unit: ptr("µg/l")}
				if date != "" {
					f.Date = &date
				}
				e := valueEntry(kind, f)
				e.DocumentDate = &documentDate
				if got := field(t, Verify(e, page, checkTime), "facts.f1").Status == FieldConfirmed; got != want {
					t.Errorf("%s, document of %s, day %q: confirmed %t, want %t", kind, documentDate, date, got, want)
				}
			}
		}
	}
}

// Which lines are titles of columns, and which are not.
func TestVerify_TitlesOfColumns(t *testing.T) {
	const first, second, third = "2022-04-04", "2022-04-05", "2022-04-06"
	const three = "Datum  4.4.2022  5.4.2022  6.4.2022\nPuls (/min)  66  68  75"
	const narrow = "Datum  4.4.2022  5.4.2022\nPräparat  Ferromust lang  Magnemust lang"
	pulse := func(value, date string) []Fact { return list(fieldFact("pulse", value, "/min", 0, date)) }
	plan := func(date string) []Fact {
		return list(fieldFact("strength", "250", "mg", 2, date), fieldFact("medicine", "Beispielan", "", 2, date),
			fieldFact("medicine", "Musterol", "", 1, day1), fieldFact("strength", "500", "mg", 1, day1))
	}
	for _, c := range []valueCase{
		{"a day read as letters", "measurement", pulse("68", first), false, []string{strings.ReplaceAll(three, "5.4.2022", "Sil")}},
		{"a day read as letters, the first column", "measurement", pulse("66", first), true, []string{strings.ReplaceAll(three, "5.4.2022", "Sil")}},
		{"a day read as letters, two are left side by side", "measurement", pulse("66", second), false, []string{strings.ReplaceAll(three, "4.4.2022", "Sil")}},
		{"a day that another reading shows", "measurement", pulse("68", second), true, []string{strings.ReplaceAll(three, "5.4.2022", "_"), three}},
		{"a day that another reading shows, the wrong one", "measurement", pulse("68", first), false, []string{strings.ReplaceAll(three, "5.4.2022", "_"), three}},
		{"no title in the first reading", "measurement", pulse("68", first), false, []string{strings.Replace(three, "4.4.2022  5.4.2022  6.4.2022", "4.4.2022", 1), three, three}},
		{"a day that another reading shows, its own line has the value", "measurement", list(fieldFact("blood_pressure", "130/82", "", 0, second)), true, []string{"Datum  4.4.2022  _  6.4.2022\nBlutdruck  140/90  130/82  128/80", "Datum  4.4.2022  5.4.2022  6.4.2022\nBlutdruck  140/90  130/82  128/80"}},
		{"narrow columns, the first", "infusion", list(preparation("Ferromust", 1, first), preparation("Magnemust", 2, second)), true, []string{narrow}},
		{"narrow columns, the second", "infusion", list(preparation("Magnemust", 2, second), preparation("Ferromust", 1, first)), true, []string{narrow}},
		{"narrow columns, the second with the first day", "infusion", list(preparation("Magnemust", 0, first)), false, []string{narrow}},
		{"a number in the title that is the value as well", "infusion", list(fieldFact("amount", "20", "mg", 0, second)), false, []string{"Tag 20  4.4.2022  5.4.2022\nFerromust  20 mg  40 mg"}},
		{"a long cell below a short day", "infusion", list(fieldFact("amount", "500", "mg", 0, first)), true, []string{"Plan 2022\nDatum  4.4.  5.4.\nPräparat  Eisen 500 mg  Zink 20 mg"}},
		{"a day in the row, below other days", "infusion", list(preparation("Ferromust", 1, day1), preparation("Magnemust", 2, first)), true, []string{"Kontrolle  4.4.2022  5.4.2022\n12.01.2026  Ferromust\n4.4.2022  Magnemust"}},
		{"a line between", "measurement", pulse("68", second), true, []string{strings.ReplaceAll(three, "\n", "\nBlutdruck  140/90  130/82  128/80\n")}},
		{"a line between, the wrong day", "measurement", pulse("68", third), false, []string{strings.ReplaceAll(three, "\n", "\nBlutdruck  140/90  130/82  128/80\n")}},
		{"a word beside the only day that is read", "infusion", list(preparation("Ferromust", 1, second), preparation("Magnemust", 2, second)), false, []string{"Datum  _  5.4.2022\nPräparat  Ferromust  Magnemust"}},
		{"day, month and year in words of their own", "measurement", pulse("68", second), true, []string{"Datum  4. April 2022  5. April 2022\nPuls (/min)  66  68"}},

		{"one day above everything", "infusion", list(fieldFact("amount", "500", "mg", 0, day1)), true, []string{"Datum  12.01.2026\nFerromust  _  500 mg"}},
		{"one day, numbers of another form", "infusion", list(fieldFact("amount", "500", "mg", 0, day1)), true, []string{"Datum  12.01.2026\nFerromust  1-0-1  500 mg"}},
		{"one day behind a word", "infusion", list(fieldFact("amount", "500", "mg", 0, day1)), true, []string{"Patient  geb. 12.01.2026\nFerromust  20 mg Kapseln  500 mg"}},
		{"one day before a word", "infusion", list(fieldFact("amount", "500", "mg", 0, day1)), true, []string{"Patient  12.01.2026 Wien\nFerromust  20 mg Kapseln  500 mg"}},
		{"one day beside the table", "infusion", list(fieldFact("amount", "500", "mg", 0, day1)), true, []string{"Patient  _  _  12.01.2026\nFerromust  20 mg  500 mg"}},
		{"one day above another field", "prescription", list(fieldFact("medicine", "Musterol", "", 0, day1), fieldFact("intake", "abends", "", 0, day1)), true, []string{"Plan  _  12.01.2026\nBlister  Musterol  abends"}},
		{"from and until in the row above", "prescription", plan(day1), false, []string{"Musterol  12.01.2026  26.01.2026  500 mg\nBeispielan  250 mg"}},
	} {
		c.check(t, valueEntry(c.kind, c.facts...))
	}

	// The titles can stand on the page before.
	for date, want := range map[string]bool{first: false, second: true} {
		c := valueCase{"on the next page, " + date, "measurement", list(fieldFact("blood_pressure", "130/82", "", 0, date)), want, []string{"4.4.2022  5.4.2022\n%140/90  130/82"}}
		c.checkOn(t, valueEntry(c.kind, c.facts...), listPage)
	}
}

// On a tilted page a column does not run straight down.
func TestVerify_ColumnOfATiltedPage(t *testing.T) {
	text := "Datum  4.4.2022  5.4.2022  6.4.2022" + strings.Repeat("\nNotiz  geht  recht  gut", 25) + "\nPuls (/min)  66  68  75"
	for _, slope := range []float64{0.08, -0.08} {
		page := func(_ string, readings ...string) OCRResult {
			r := columnsPage(SourceOCR, readings...)
			for i := range r.Words {
				b := &r.Words[i].Box
				b.X, b.Y = b.X-2*slope*(b.Y-0.25), b.Y+slope*b.X
			}
			return r
		}
		for date, want := range map[string]bool{"2022-04-04": false, "2022-04-05": true, "2022-04-06": false} {
			c := valueCase{fmt.Sprint(date, ", slope ", slope), "measurement", list(fieldFact("pulse", "68", "/min", 0, date)), want, []string{text}}
			c.checkOn(t, valueEntry(c.kind, c.facts...), page)
		}
	}
}

// One of three readings can misread the titles.
func TestVerify_ColumnOfANamedValueInReadings(t *testing.T) {
	const right, wrong = "Datum  4.4.2022  5.4.2022\nFerritin  18 µg/l  20 µg/l", "Datum  5.4.2022  6.4.2022\nFerritin  18 µg/l  20 µg/l"
	for date, want := range map[string]bool{"2022-04-04": true, "2022-04-05": false} {
		e := valueEntry("lab_report", Fact{Name: "Ferritin", Value: "18", Unit: ptr("µg/l"), Date: &date})
		if got := field(t, Verify(e, columnsPage(SourceOCR, wrong, right, right), checkTime), "facts.f1").Status == FieldConfirmed; got != want {
			t.Errorf("%s: confirmed %t, want %t", date, got, want)
		}
	}
}

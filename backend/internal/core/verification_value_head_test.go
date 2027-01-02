package core

import (
	"fmt"
	"slices"
	"strings"
	"testing"
)

// labFact is a value without a field, which is found by its name.
func labFact(name, value, unit, date string) Fact {
	f := Fact{Name: name, Value: value, Unit: &unit}
	if date != "" {
		f.Date = &date
	}
	return f
}

// askEach asks for every one of the facts in turn, the others beside it.
func askEach(t *testing.T, name, kind, documentDate string, facts []Fact, want bool, readings ...string) {
	t.Helper()
	for i := range facts {
		asked := slices.Clone(facts)
		asked[0], asked[i] = asked[i], asked[0]
		e := valueEntry(kind, asked...)
		e.DocumentDate = &documentDate
		valueCase{fmt.Sprintf("%s, %s %s", name, asked[0].Name, asked[0].Value), kind, asked, want, readings}.check(t, e)
	}
}

// Many reports print their dates side by side at the top. They are no titles of columns.
func TestVerify_HeadOfAReport(t *testing.T) {
	const values = "Untersuchung  Ergebnis  Einheit  Referenz\nNatrium  139  mmol/l  135 - 145\nFerritin  18  µg/l  15 - 150"
	const plan = "Musterol  500 mg  1-0-1\nBeispielan  250 mg  0-0-1"
	const text = "Diagnose: Eisenmangel ohne Anämie, seit Monaten sehr müde und blass"
	const between = "Musterstraße 3, 5020 Beispielstadt\nBefund\n"
	heads := map[string]string{
		"three dates":   "Geburtsdatum  Abnahme  Befund\n01.01.1990  12.01.2026  26.01.2026\n",
		"behind a name": "Name  geb.  Abnahme  Befund\nMax Mustermann  01.01.1990  12.01.2026  26.01.2026\n",
		"two dates":     "Patient  geb. am  Datum\nMax Mustermann  01.01.1990  26.01.2026\n",
	}
	for name, head := range heads {
		for _, lines := range []string{"", between} {
			for date, want := range map[string]bool{day2: true, day1: strings.Contains(head, "Abnahme"), "2026-01-13": false} {
				about := fmt.Sprintf("%s, %d lines between, %s", name, strings.Count(lines, "\n"), date)
				askEach(t, about, "lab_report", day2, list(labFact("Natrium", "139", "mmol/l", date), labFact("Ferritin", "18", "µg/l", date)), want, head+lines+values)
				askEach(t, about, "prescription", day2, list(
					fieldFact("medicine", "Musterol", "", 1, date), fieldFact("strength", "500", "mg", 1, date), fieldFact("intake", "1-0-1", "", 1, date),
					fieldFact("medicine", "Beispielan", "", 2, date), fieldFact("strength", "250", "mg", 2, date), fieldFact("intake", "0-0-1", "", 2, date)), want, head+lines+plan)
				askEach(t, about, "doctor_letter", day2, list(fieldFact("result", "Eisenmangel", "", 0, date)), want, head+lines+text)
			}
		}
	}
}

// Below the days of a real table a wrong day stays open, also if few of its cells are filled.
func TestVerify_DaysAboveFewCells(t *testing.T) {
	const first, second, third = "2022-04-04", "2022-04-05", "2022-04-06"
	const diary = "Datum  4.4.2022  5.4.2022  6.4.2022\nBlutdruck (mmHg)  140/90  130/82  128/80\nGewicht  _  81,2 kg  _\nPuls (/min)  66  _  75"
	const report = "Untersuchung  12.01.2026  26.01.2026  Einheit  Referenz\nNatrium  139  141  mmol/l  135 - 145"
	weight := func(date string) []Fact { return list(fieldFact("weight", "81,2", "kg", 0, date)) }
	pulse := func(date string) []Fact { return list(fieldFact("pulse", "75", "/min", 0, date)) }
	sodium := func(date string) []Fact { return list(labFact("Natrium", "139", "mmol/l", date)) }
	for _, c := range []struct {
		valueCase
		documentDate string
	}{
		{valueCase{"weight, the day before", "measurement", weight(first), false, []string{diary}}, first},
		{valueCase{"weight, its day", "measurement", weight(second), true, []string{diary}}, first},
		{valueCase{"weight, the day after", "measurement", weight(third), false, []string{diary}}, first},
		{valueCase{"pulse, the first day", "measurement", pulse(first), false, []string{diary}}, first},
		{valueCase{"pulse, the day before", "measurement", pulse(second), false, []string{diary}}, first},
		{valueCase{"pulse, its day", "measurement", pulse(third), true, []string{diary}}, first},
		{valueCase{"a report with two days, its day", "lab_report", sodium(day1), true, []string{report}}, day2},
		{valueCase{"a report with two days, the date of the document", "lab_report", sodium(day2), false, []string{report}}, day2},
		{valueCase{"a report with an empty day", "lab_report", sodium(day2), false, []string{strings.Replace(report, "141", "_", 1)}}, day2},

		// Nobody can tell whether these days are titles.
		{valueCase{"a single cell", "measurement", weight(first), false, []string{"Datum  4.4.2022  5.4.2022\nGewicht  _  81,2 kg"}}, first},
		{valueCase{"a single cell, its day", "measurement", weight(second), true, []string{"Datum  4.4.2022  5.4.2022\nGewicht  _  81,2 kg"}}, first},
		{valueCase{"a word in the other cell", "measurement", weight(first), false, []string{"Datum  4.4.2022  5.4.2022\nGewicht  vergessen  81,2 kg"}}, first},
		{valueCase{"a title above every day", "measurement", weight(first), false, []string{"_  Beginn  Kontrolle\nDatum  4.4.2022  5.4.2022\nGewicht  _  81,2 kg"}}, first},
	} {
		e := valueEntry(c.kind, c.facts...)
		e.DocumentDate = &c.documentDate
		c.check(t, e)
	}
}

// What tells a head from titles, where the days lie near each other. 139 and its like are asked
// with the date of the document, which is the last one of the head.
func TestVerify_SignsOfAHead(t *testing.T) {
	const head = "Eingang  Abnahme  Befund\n11.01.2026  12.01.2026  26.01.2026\n"
	const wide = "_  Abnahme  _  Befund\nLabor  12.01.2026  _  26.01.2026\n"
	const person = "Name  Abnahme  Befund\nMax Mustermann  12.01.2026  26.01.2026\n"
	sodium := list(labFact("Natrium", "139", "mmol/l", day2))
	four := list(labFact("Natrium", "139", "mmol/l", day2), labFact("Ferritin", "18", "µg/l", day2), labFact("Kalium", "4,2", "mmol/l", day2), labFact("Eisen", "71", "µg/dl", day2))
	plan := list(fieldFact("medicine", "Musterol", "", 1, day2), fieldFact("strength", "500", "mg", 1, day2), fieldFact("pack", "30", "", 1, day2))
	letter := list(fieldFact("result", "Eisenmangel", "", 0, day2), fieldFact("result", "Hypertonie", "", 0, day2))
	for _, c := range []valueCase{
		{"the unit in a column of its own", "lab_report", sodium, true, []string{wide + "Natrium  139  mmol/l"}},
		{"the reference behind the unit", "lab_report", sodium, true, []string{wide + "Natrium  139 mmol/l  135 - 145"}},
		{"a reference with one end", "lab_report", list(labFact("CRP", "3", "mg/l", day2)), true, []string{wide + "CRP  3 mg/l  < 5"}},
		{"only the name below a day", "lab_report", sodium, true, []string{head + "Natrium  _  _  139 mmol/l"}},
		{"a misread reference", "lab_report", four, true, []string{head + "Natrium  139  135145  mmol/l\nFerritin  18  15 - 150  µg/l\nKalium  4,2  3,5 - 5,1  mmol/l\nEisen  71  37 - 145  µg/dl"}},
		{"a second number in most lines", "lab_report", four, false, []string{head + "Natrium  139  141  mmol/l\nFerritin  18  15  µg/l\nKalium  4,2  3,5 - 5,1  mmol/l"}},
		{"a third number in a line of three", "lab_report", four[:3], false, []string{head + "Natrium  139  141  mmol/l\nFerritin  18  15 - 150  µg/l\nKalium  4,2  3,5 - 5,1  mmol/l"}},
		{"a table with a column per day further down", "lab_report", sodium, true, []string{head + "Natrium  139  135 - 145  mmol/l\nVerlauf  10.01.2026  11.01.2026\nPuls  66  68\nGewicht  81  82"}},
		{"a misread reference behind a value with its unit", "lab_report", sodium, true, []string{head + "Natrium  139 mmol/l  135145"}},
		{"value and unit in one word", "lab_report", sodium, true, []string{wide + "Natrium  139mmol/l  135 - 145"}},
		{"the ends of the reference in columns of their own", "lab_report", four[1:2], true, []string{"Eingang  Befund\n11.01.2026  26.01.2026\nFerritin  18  15  150  µg/l"}},
		{"the ends of the reference below the day of the value", "lab_report", four[1:2], true, []string{"Eingang  Befund\n11.01.2026  Montag 26.01.2026\nFerritin  18  15  µg/l"}},
		{"value and unit between two days", "lab_report", sodium, true, []string{"Labor  11.01.2026  _  _  26.01.2026\nNatrium  _  139  mmol/l"}},
		{"strength and pack, each with its unit", "prescription", list(plan[1], plan[0], fieldFact("pack", "30", "Stück", 1, day2)), true, []string{head + "Musterol  500 mg  30 Stück"}},
		{"strength and unit in one word", "prescription", list(plan[1], fieldFact("intake", "1-0-1", "", 1, day2)), true, []string{head + "Blister  500mg  1-0-1"}},
		{"a year that one reading does not show", "doctor_letter", letter, true, []string{"Mustermann  01.01.1990  26.01.2026\nDiagnose  Eisenmangel", "Mustermann  O1.O1.199O  26.O1.2O26\nDiagnose  Eisenmangel"}},
		{"the value is the lower end of its reference", "lab_report", list(labFact("Ferritin", "15", "µg/l", day2)), true, []string{head + "Ferritin  15 µg/l  15 - 150"}},
		{"strength and pack, one without a unit", "prescription", plan, true, []string{head + "Musterol  500 mg  30"}},
		{"a text below two of the days", "prescription", list(fieldFact("intake", "dreimal täglich nach dem Essen", "", 0, day2)), true, []string{head + "Einnahme  dreimal täglich nach dem Essen"}},
		{"a running text from the margin on", "doctor_letter", letter, true, []string{person + "Diagnosen: Eisenmangel, Hypertonie seit Jahren"}},
		{"a running text before the value", "doctor_letter", letter, true, []string{person + "Wir berichten über unseren gemeinsamen Patienten\nEisenmangel"}},
		{"a running text only below the value", "doctor_letter", letter, false, []string{person + "Eisenmangel\nNächste Kontrolle in vier Wochen vereinbart"}},
		{"a running text without titles above the days", "doctor_letter", letter, false, []string{strings.SplitN(person, "\n", 2)[1] + "Diagnosen: Eisenmangel, Hypertonie seit Jahren"}},
		{"a running text below weekdays", "doctor_letter", letter, false, []string{"Tag  Montag  Montag\nDatum  12.01.2026  26.01.2026\nDiagnosen: Eisenmangel, Hypertonie seit Jahren"}},
		{"a running text below a title for both days", "doctor_letter", letter, false, []string{"Name  Abnahme und dann Befund\nMax Mustermann  12.01.2026  26.01.2026\nDiagnosen: Eisenmangel, Hypertonie seit Jahren"}},

		{"the former value behind the head", "lab_report", sodium, true, []string{head + "Natrium  139 mmol/l  135 - 145  141 mmol/l"}},
		{"two values below one day", "lab_report", list(labFact("Natrium", "139", "mmol/l", "2026-01-11")), true, []string{"Eingang  Befund\n11.01.2026  Donnerstag 29.01.2026\nNatrium  139  141  mmol/l"}},
		{"the value of a field is the lower end of its reference", "measurement", list(fieldFact("pulse", "60", "/min", 0, day2)), true, []string{wide + "Puls  60  /min  60 - 80"}},
		{"two tests side by side", "lab_report", four[:2], true, []string{wide + "Natrium  139 mmol/l  Ferritin  18 µg/l"}},
		{"a date of birth", "doctor_letter", letter, true, []string{"Mustermann  01.01.1990  26.01.2026\nDiagnose  Eisenmangel"}},
		{"a date of birth that one reading shows", "doctor_letter", letter, false, []string{"Mustermann  01.01.1990  26.01.2026\nDiagnose  Eisenmangel", "Mustermann  12.01.2026  26.01.2026\nDiagnose  Eisenmangel"}},
		{"a misread year", "doctor_letter", letter, false, []string{"Datum  12.01.2006  26.01.2026\nDiagnose  Eisenmangel"}},
		{"ten years", "doctor_letter", letter, false, []string{"Datum  12.01.2015  26.01.2026\nDiagnose  Eisenmangel"}},
		{"a date of birth, and values like those of two days", "lab_report", sodium, false, []string{"Mustermann  01.01.1990  26.01.2026\nNatrium  139 mmol/l  141 mmol/l"}},

		// The unit, the reference and the name have titles of their own in a table with two days.
		{"the unit below its title", "lab_report", sodium, false, []string{"Test  26.01.2026  12.01.2026  Einheit  Referenz\nNatrium  _  139  mmol/l  135 - 145"}},
		{"the unit beside the days without a title", "lab_report", sodium, false, []string{"Test  26.01.2026  12.01.2026\nNatrium  _  139  mmol/l  135 - 145"}},
		{"another detail as the name of the line", "wellbeing", list(fieldFact("sleep", "7", "h", 1, day2), fieldFact("symptoms", "Kopfweh", "", 1, day2)), false, []string{"Test  26.01.2026  12.01.2026\nKopfweh  _  7 h"}},
		{"the unit below its title between the days", "lab_report", sodium, false, []string{"Test  26.01.2026  12.01.2026  Einheit  11.01.2026\nNatrium  _  139  mmol/l"}},
		{"the unit below the day of the value", "lab_report", sodium, false, []string{"Test  26.01.2026  Montag 12.01.2026\nNatrium  _  139  mmol/l"}},
		{"a word that begins as a unit does", "wellbeing", list(fieldFact("sleep", "7", "h", 1, day2)), false, []string{"Test  26.01.2026  12.01.2026\nNacht  h wach  7 h"}},
		{"a range at another day", "measurement", list(fieldFact("pulse", "75", "/min", 0, day2)), false, []string{"Test  26.01.2026  12.01.2026\nPuls  60 - 70  75 /min"}},
		{"a misread unit", "lab_report", four[:2], false, []string{"Test  12.01.2026  26.01.2026\nNatrium  139 mmol/l  141 mmoll\nFerritin  18 µg/l  15 - 150"}},
		{"another detail without a title as the name of the line", "wellbeing", list(fieldFact("sleep", "7", "h", 1, day2), fieldFact("symptoms", "Kopfweh", "", 1, day2)), false, []string{"_  26.01.2026  12.01.2026\nKopfweh  _  7 h"}},
		{"another detail below its title", "wellbeing", list(fieldFact("sleep", "7", "h", 1, day2), fieldFact("symptoms", "Kopfweh", "", 1, day2)), false, []string{"Test  26.01.2026  12.01.2026  Notiz\nNacht  _  7 h  Kopfweh"}},
		{"two details below one day", "wellbeing", list(fieldFact("sleep", "7", "h", 1, day2), fieldFact("mood", "gut", "", 1, day2)), false, []string{"Test  26.01.2026  Montag 12.01.2026\nNacht  _  gut  7 h"}},
		{"the same field beside the days", "wellbeing", list(fieldFact("mood", "gut", "", 1, day2), fieldFact("mood", "matt", "", 1, day2)), false, []string{"Test  26.01.2026  12.01.2026\nNacht  _  gut  matt"}},
		{"a long name of a line below titles", "measurement", list(fieldFact("weight", "81,2", "kg", 0, day2)), false, []string{"Name  Ende  Beginn\nTest  26.01.2026  12.01.2026\nKörpergewichtsmessung nüchtern  _  81,2 kg"}},
		{"a short text before the value", "doctor_letter", letter, false, []string{person + "Gut und tief\nEisenmangel"}},
		{"weeks as titles of the days", "doctor_letter", letter, false, []string{"Name  Woche 1  Woche 2\nMax Mustermann  12.01.2026  26.01.2026\nDiagnosen: Eisenmangel, Hypertonie seit Jahren"}},
		{"the value of the next day is that of another test", "lab_report", list(four[1], four[0]), false, []string{"Test  12.01.2026  26.01.2026\nFerritin  18 µg/l  139"}},
		{"two moods, and a misread line", "wellbeing", list(fieldFact("sleep", "7", "h", 0, day2), fieldFact("mood", "gut", "", 0, day2), fieldFact("mood", "matt", "", 0, day2)), false, []string{"Test  26.01.2026  12.01.2026\nNacht  h  7\nLaune  gut  matt"}},
		{"a long value over two days", "wellbeing", list(fieldFact("sleep", "7 Stunden und 30 Minuten", "", 0, day2)), false, []string{"Test  26.01.2026  12.01.2026\nNacht  7 Stunden und 30 Minuten"}},
		{"signs above the days", "doctor_letter", letter, false, []string{"Name  ---  ---\nMax Mustermann  12.01.2026  26.01.2026\nDiagnosen: Eisenmangel, Hypertonie seit Jahren"}},
		{"a misread line in one of two readings", "lab_report", four[:3], true, []string{wide + "Natrium  139  mmol/l  135 - 145\nFerritin  18  µg/l  15 - 150\nKalium  4,2  mmol/l  3,5 - 5,1", wide + "Natrium  139  _  135\nFerritin  18\nKalium  4,2"}},
		{"another reading shows values of two days", "lab_report", sodium, false, []string{"Test  26.01.2026  12.01.2026\nNatrium  mmol/l  139", "Test  26.01.2026  12.01.2026\nNatrium  141  139"}},
	} {
		e := valueEntry(c.kind, c.facts...)
		e.DocumentDate = ptr(day2)
		c.check(t, e)
	}
}

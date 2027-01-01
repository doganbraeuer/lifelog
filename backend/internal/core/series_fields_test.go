package core

import (
	"fmt"
	"slices"
	"strings"
	"testing"
	"time"
)

// Values with a field, a row and a date of their own in the series (docs/API.md
// 3.32, "Fields and own dates"). All names and values are invented.

// placed is a fact with its place in the document. unit, field and date are ""
// for none, row 0 is none.
func placed(id, name, value, unit, field string, row int, date string) Fact {
	f := fact(id, name, value, unit, "")
	f.Field, f.Row = field, row
	if date != "" {
		f.Date = &date
	}
	return f
}

// entryOf is a read entry of the kind with checked facts. date is "" for none.
func entryOf(id, typ, date string, facts ...Fact) Entry {
	e := seriesLabEntry(id, date, facts...)
	e.Type = typ
	if date == "" {
		e.DocumentDate = nil
	}
	return e
}

// drawnText writes the series in one line each: the key, then date, value and
// number of every point.
func drawnText(all []Series) []string {
	var lines []string
	for _, s := range all {
		line := s.Key + ":"
		for _, p := range s.Points {
			line += fmt.Sprintf(" %s %s=%v", p.Date, p.Value, num(p.Number))
			if p.Number2 != nil {
				line += fmt.Sprintf("/%v", *p.Number2)
			}
		}
		lines = append(lines, line)
	}
	return lines
}

func TestBuildSeries_Fields(t *testing.T) {
	// A row of an infusion card: what, how much, when.
	card := func(row int, preparation, amount, unit, date string) []Fact {
		return []Fact{
			placed(fmt.Sprintf("p%d", row), "Präparat", preparation, "", "preparation", row, date),
			placed(fmt.Sprintf("a%d", row), "Menge", amount, unit, "amount", row, date),
		}
	}
	for _, c := range []struct {
		name    string
		entries []Entry
		want    []string
	}{
		{"one card, no document date", []Entry{entryOf("a", "infusion", "",
			slices.Concat(card(1, "Ferromust", "200", "mg", "2026-01-12"), card(2, "Ferromust", "500", "mg", "2026-03-09"))...)},
			[]string{"~ferromust|mg: 2026-01-12 200=200 2026-03-09 500=500"}},
		{"the own date before the document date", []Entry{entryOf("a", "infusion", "2026-12-01",
			slices.Concat(card(1, "Ferromust", "200", "mg", "2026-01-12"), card(2, "Ferromust", "500", "mg", "2026-03-09"))...)},
			[]string{"~ferromust|mg: 2026-01-12 200=200 2026-03-09 500=500"}},
		{"two on one day in the order of the document", []Entry{entryOf("a", "infusion", "",
			slices.Concat(card(1, "Ferromust", "500", "mg", "2026-01-12"), card(2, "Ferromust", "200", "mg", "2026-01-12"))...)},
			[]string{"~ferromust|mg: 2026-01-12 500=500 2026-01-12 200=200"}},
		{"two without an own date are ambiguous, as before", []Entry{
			entryOf("a", "infusion", "2026-01-12", slices.Concat(card(1, "Ferromust", "500", "mg", ""), card(2, "Ferromust", "200", "mg", ""))...),
			entryOf("b", "infusion", "2026-02-12", card(1, "Ferromust", "300", "mg", "")...),
			entryOf("c", "infusion", "2026-03-12", card(1, "Ferromust", "400", "mg", "")...)},
			[]string{"~ferromust|mg: 2026-02-12 300=300 2026-03-12 400=400"}},
		{"one without an own date beside one that has it", []Entry{entryOf("a", "infusion", "2026-12-01",
			slices.Concat(card(1, "Ferromust", "500", "mg", ""), card(2, "Ferromust", "200", "mg", "2026-01-12"))...)},
			[]string{"~ferromust|mg: 2026-01-12 200=200 2026-12-01 500=500"}},
		{"neither an own date nor a document date", []Entry{
			entryOf("a", "infusion", "", card(1, "Ferromust", "500", "mg", "")...),
			entryOf("b", "infusion", "", card(1, "Ferromust", "200", "mg", "")...)}, nil},

		{"two preparations are two series", []Entry{entryOf("a", "infusion", "", slices.Concat(
			card(1, "Ferromust", "200", "mg", "2026-01-12"), card(2, "Magnemust", "300", "mg", "2026-01-12"),
			card(3, "Ferromust", "500", "mg", "2026-03-09"), card(4, "Magnemust", "400", "mg", "2026-03-09"))...)},
			[]string{"~ferromust|mg: 2026-01-12 200=200 2026-03-09 500=500", "~magnemust|mg: 2026-01-12 300=300 2026-03-09 400=400"}},
		{"case and spaces of the name do not matter", []Entry{entryOf("a", "infusion", "",
			slices.Concat(card(1, "FERROMUST", "200", "mg", "2026-01-12"), card(2, " Ferromust ", "500", "mg", "2026-03-09"))...)},
			[]string{"~ferromust|mg: 2026-01-12 200=200 2026-03-09 500=500"}},
		{"no synonyms of lab values", []Entry{entryOf("a", "infusion", "", slices.Concat(
			card(1, "Eisen", "200", "mg", "2026-01-12"), card(2, "Fe", "300", "mg", "2026-02-12"), card(3, "Eisen", "500", "mg", "2026-03-09"))...)},
			[]string{"~eisen|mg: 2026-01-12 200=200 2026-03-09 500=500"}},
		{"no rows, the only preparation", []Entry{
			entryOf("a", "infusion", "2026-01-12", card(0, "Ferromust", "200", "mg", "")...),
			entryOf("b", "infusion", "2026-03-09", card(0, "Ferromust", "500", "mg", "")...)},
			[]string{"~ferromust|mg: 2026-01-12 200=200 2026-03-09 500=500"}},
		{"no rows and two preparations, or none", []Entry{
			entryOf("a", "infusion", "2026-01-12", append(card(0, "Ferromust", "200", "mg", ""), placed("x", "Präparat", "Magnemust", "", "preparation", 0, ""))...),
			entryOf("b", "infusion", "2026-03-09", append(card(0, "Ferromust", "500", "mg", ""), placed("x", "Präparat", "Magnemust", "", "preparation", 0, ""))...),
			entryOf("c", "infusion", "2026-04-09", placed("a0", "Menge", "500", "mg", "amount", 0, "")),
			entryOf("d", "infusion", "2026-05-09", placed("a0", "Menge", "500", "mg", "amount", 0, ""))}, nil},
		{"the preparation of another row does not count", []Entry{entryOf("a", "infusion", "",
			append(card(1, "Ferromust", "200", "mg", "2026-01-12"), placed("a2", "Menge", "500", "mg", "amount", 2, "2026-03-09"))...)}, nil},
		{"a preparation without a value gives no name", []Entry{entryOf("a", "infusion", "",
			slices.Concat(card(1, "", "200", "mg", "2026-01-12"), card(2, "", "500", "mg", "2026-03-09"))...)}, nil},

		{"mg, g and µg are one series", []Entry{entryOf("a", "infusion", "", slices.Concat(
			card(1, "Ferromust", "500", "mg", "2026-01-12"), card(2, "Ferromust", "250000", "ug", "2026-02-12"), card(3, "Ferromust", "7,5", "g", "2026-03-09"))...)},
			[]string{"~ferromust|g: 2026-01-12 500=0.5 2026-02-12 250000=0.25 2026-03-09 7,5=7.5"}},
		{"ml is no mass", []Entry{entryOf("a", "infusion", "", slices.Concat(
			card(1, "Ferromust", "500", "mg", "2026-01-12"), card(2, "Ferromust", "100", "ml", "2026-02-12"))...)}, nil},
		{"several usual units: none is guessed", []Entry{entryOf("a", "infusion", "", slices.Concat(
			card(1, "Ferromust", "500", "mg", "2026-01-12"), card(2, "Ferromust", "2", "", "2026-02-12"), card(3, "Ferromust", "1", "", "2026-03-09"))...)},
			[]string{"~ferromust|: 2026-02-12 2=2 2026-03-09 1=1"}},

		{"a dictated pressure and a printed one", []Entry{
			entryOf("a", "measurement", "2026-01-12", placed("f1", "Blutdruck", "128 zu 82", "", "blood_pressure", 0, "")),
			entryOf("b", "doctor_letter", "2026-03-09", placed("f1", "RR", "135/85", "mmHg", "", 0, ""))},
			[]string{"=blood_pressure|mmHg: 2026-01-12 128 zu 82=128/82 2026-03-09 135/85=135/85"}},
		{"in words only for a field", []Entry{
			entryOf("a", "doctor_letter", "2026-01-12", placed("f1", "Blutdruck", "128 zu 82", "mmHg", "", 0, "")),
			entryOf("b", "doctor_letter", "2026-03-09", placed("f1", "Blutdruck", "135/85", "mmHg", "", 0, ""))},
			[]string{"=blood_pressure|mmHg: 2026-01-12 128 zu 82=<nil> 2026-03-09 135/85=135/85"}},
		{"in words only in mmHg", []Entry{entryOf("a", "measurement", "",
			placed("f1", "Gewicht", "2 zu 1", "", "weight", 1, "2026-01-12"), placed("f2", "Gewicht", "81,5", "kg", "weight", 2, "2026-03-09"))},
			[]string{"~gewicht|kg: 2026-01-12 2 zu 1=<nil> 2026-03-09 81,5=81.5"}},
		{"a diary, one point per row", []Entry{entryOf("a", "measurement", "",
			placed("f1", "Blutdruck", "128/82", "mmHg", "blood_pressure", 1, "2026-11-02"), placed("f2", "Puls", "68", "", "pulse", 1, "2026-11-02"),
			placed("f3", "Blutdruck", "131/84", "", "blood_pressure", 2, "2026-11-03"), placed("f4", "HF", "71", "/min", "pulse", 2, "2026-11-03"))},
			[]string{"=blood_pressure|mmHg: 2026-11-02 128/82=128/82 2026-11-03 131/84=131/84", "=pulse|/min: 2026-11-02 68=68 2026-11-03 71=71"}},

		{"a field without a chart", []Entry{entryOf("a", "infusion", "",
			placed("f1", "Nächster Termin", "9", "", "next", 1, "2026-01-12"), placed("f2", "Nächster Termin", "9", "", "next", 2, "2026-03-09"))}, nil},
		{"a medication plan", []Entry{entryOf("a", "prescription", "2026-01-12",
			placed("f1", "Medikament", "Musterol", "", "medicine", 1, "2026-01-12"), placed("f2", "Stärke", "400", "mg", "strength", 1, "2026-01-12"),
			placed("f3", "Medikament", "Musterol", "", "medicine", 2, "2026-03-09"), placed("f4", "Stärke", "600", "mg", "strength", 2, "2026-03-09"),
			placed("f5", "Musterol", "400", "mg", "", 0, "2026-01-12"), placed("f6", "Musterol", "400", "mg", "", 0, "2026-03-09"))}, nil},
		{"after a correction to a kind without the field", []Entry{
			entryOf("a", "lab_report", "2026-01-12", placed("f1", "Ferromust", "200", "mg", "amount", 1, "")),
			entryOf("b", "lab_report", "2026-03-09", placed("f1", "Ferromust", "500", "mg", "amount", 1, ""))},
			[]string{"~ferromust|mg: 2026-01-12 200=200 2026-03-09 500=500"}},
		{"a kind nobody defined", []Entry{
			entryOf("a", "x_ray", "2026-01-12", fact("f1", "Hb", "14,2", "g/dl", "")),
			entryOf("b", "x_ray", "2026-03-09", fact("f1", "Hb", "14,0", "g/dl", ""))},
			[]string{"=haemoglobin|g/dl: 2026-01-12 14,2=14.2 2026-03-09 14,0=14"}},
	} {
		t.Run(c.name, func(t *testing.T) {
			if got := drawnText(BuildSeries(c.entries)); !slices.Equal(got, c.want) {
				t.Errorf("got\n  %s\nwant\n  %s", strings.Join(got, "\n  "), strings.Join(c.want, "\n  "))
			}
		})
	}
}

// The name of a series is read from the document too. If nobody found it there,
// its amount waits for the review, like an amount that was not found.
func TestBuildSeries_NameIsChecked(t *testing.T) {
	e := entryOf("a", "infusion", "",
		placed("f1", "Präparat", "Ferromust", "", "preparation", 1, "2026-01-12"), placed("f2", "Menge", "200", "mg", "amount", 1, "2026-01-12"),
		placed("f3", "Präparat", "Ferromust", "", "preparation", 2, "2026-03-09"), placed("f4", "Menge", "500", "mg", "amount", 2, "2026-03-09"),
		placed("f5", "Präparat", "Ferromust", "", "preparation", 3, "2026-06-15"), placed("f6", "Menge", "300", "mg", "amount", 3, "2026-06-15"))
	e.Verification.Fields[2].Status = FieldUnconfirmed // the name in row 2
	if got, want := drawnText(BuildSeries([]Entry{e})), []string{"~ferromust|mg: 2026-01-12 200=200 2026-06-15 300=300"}; !slices.Equal(got, want) {
		t.Errorf("before the review: %q, want %q", got, want)
	}
	at := time.Date(2026, 12, 30, 9, 0, 0, 0, time.UTC)
	e.ReviewedAt = &at
	if got, want := drawnText(BuildSeries([]Entry{e})), []string{"~ferromust|mg: 2026-01-12 200=200 2026-03-09 500=500 2026-06-15 300=300"}; !slices.Equal(got, want) {
		t.Errorf("after the review: %q, want %q", got, want)
	}
}

// A point of a field without a printed unit has the usual one. The fact, its
// name and its value stay as they are, and so does the definition.
func TestBuildSeries_UsualUnit(t *testing.T) {
	e := entryOf("a", "measurement", "",
		placed("f1", "Herzfrequenz in Ruhe", "68", "", "pulse", 1, "2026-01-12"), placed("f2", "Puls", "71", " ", "pulse", 2, "2026-03-09"))
	s := find(t, BuildSeries([]Entry{e}), "=pulse|/min")
	if s.Name != "Puls" {
		t.Errorf("name %q, want the one of the field", s.Name)
	}
	for _, p := range s.Points {
		if strOrEmpty(p.Unit) != "/min" || p.Converted {
			t.Errorf("point of %s: unit %q, converted %v", p.Date, strOrEmpty(p.Unit), p.Converted)
		}
		*p.Unit = "broken"
	}
	if e.Facts[0].Unit != nil || e.Facts[0].Name != "Herzfrequenz in Ruhe" {
		t.Errorf("the fact was changed: %+v", e.Facts[0])
	}
	if k, _ := KindOf("health", "measurement"); k.Fields[1].Units[0] != "/min" {
		t.Error("the definition was changed through a point")
	}
}

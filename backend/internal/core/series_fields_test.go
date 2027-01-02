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
			[]string{"~eisen|mg: 2026-01-12 200=200 2026-03-09 500=500", "~fe|mg: 2026-02-12 300=300"}},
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
			append(card(1, "Ferromust", "200", "mg", "2026-01-12"), placed("a2", "Menge", "500", "mg", "amount", 2, "2026-03-09"))...)},
			[]string{"~ferromust|mg: 2026-01-12 200=200"}},
		{"a preparation without a value gives no name", []Entry{entryOf("a", "infusion", "",
			slices.Concat(card(1, "", "200", "mg", "2026-01-12"), card(2, "", "500", "mg", "2026-03-09"))...)}, nil},

		{"mg, g and µg are one series", []Entry{entryOf("a", "infusion", "", slices.Concat(
			card(1, "Ferromust", "500", "mg", "2026-01-12"), card(2, "Ferromust", "250000", "ug", "2026-02-12"), card(3, "Ferromust", "7,5", "g", "2026-03-09"))...)},
			[]string{"~ferromust|g: 2026-01-12 500=0.5 2026-02-12 250000=0.25 2026-03-09 7,5=7.5"}},
		{"ml is no mass", []Entry{entryOf("a", "infusion", "", slices.Concat(
			card(1, "Ferromust", "500", "mg", "2026-01-12"), card(2, "Ferromust", "100", "ml", "2026-02-12"))...)},
			[]string{"~ferromust|mg: 2026-01-12 500=500", "~ferromust|ml: 2026-02-12 100=100"}},
		{"several usual units: none is guessed", []Entry{entryOf("a", "infusion", "", slices.Concat(
			card(1, "Ferromust", "500", "mg", "2026-01-12"), card(2, "Ferromust", "2", "", "2026-02-12"), card(3, "Ferromust", "1", "", "2026-03-09"))...)},
			[]string{"~ferromust|: 2026-02-12 2=2 2026-03-09 1=1", "~ferromust|mg: 2026-01-12 500=500"}},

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

// A card that names its preparation only in the head.
func TestBuildSeries_NameInTheHead(t *testing.T) {
	head := func(id, preparation string) Fact {
		return placed(id, "Präparat", preparation, "", "preparation", 0, "")
	}
	rows := []Fact{placed("a1", "Menge", "200", "mg", "amount", 1, "2026-01-12"), placed("a2", "Menge", "500", "mg", "amount", 2, "2026-03-09")}
	for _, c := range []struct {
		name  string
		facts []Fact
		want  []string
	}{
		{"for every row", append([]Fact{head("p", "Ferromust")}, rows...), []string{"~ferromust|mg: 2026-01-12 200=200 2026-03-09 500=500"}},
		{"two in the head", append([]Fact{head("p", "Ferromust"), head("q", "Magnemust")}, rows...), nil},
		{"none at all", rows, nil},
		{"a row with its own one: the others stay without a name", append([]Fact{head("p", "Ferromust"),
			placed("p1", "Präparat", "Magnemust", "", "preparation", 1, "2026-01-12")}, rows...), []string{"~magnemust|mg: 2026-01-12 200=200"}},
		{"a row with an empty one: nobody knows what it says", append([]Fact{head("p", "Ferromust"),
			placed("p1", "Präparat", "", "", "preparation", 1, "2026-01-12")}, rows...), nil},
		{"the name of a row does not count for an amount without a row", []Fact{
			placed("p1", "Präparat", "Ferromust", "", "preparation", 1, "2026-01-12"), placed("a", "Menge", "200", "mg", "amount", 0, "2026-01-12")}, nil},
	} {
		t.Run(c.name, func(t *testing.T) {
			if got := drawnText(BuildSeries([]Entry{entryOf("a", "infusion", "2026-06-15", c.facts...)})); !slices.Equal(got, c.want) {
				t.Errorf("got %q, want %q", got, c.want)
			}
		})
	}

	// The name has to be checked here too.
	e := entryOf("a", "infusion", "", append([]Fact{head("p", "Ferromust")}, rows...)...)
	e.Verification.Fields[0].Status = FieldUnconfirmed
	if got := BuildSeries([]Entry{e}); len(got) != 0 {
		t.Errorf("a name that nobody found: %q", drawnText(got))
	}
}

// One value of a field is worth showing, one lab value is no course.
func TestBuildSeries_OnePoint(t *testing.T) {
	got := drawnText(BuildSeries([]Entry{
		entryOf("a", "infusion", "", placed("p1", "Präparat", "Ferromust", "", "preparation", 1, "2026-01-12"),
			placed("a1", "Menge", "500", "mg", "amount", 1, "2026-01-12"), placed("f1", "Ferritin", "18", "µg/l", "", 0, "2026-01-12")),
		entryOf("b", "measurement", "2026-03-09", placed("w", "Gewicht", "81,5", "kg", "weight", 0, "")),
		entryOf("c", "doctor_letter", "2026-03-09", placed("r", "RR", "135/85", "mmHg", "", 0, "")),
	}))
	if want := []string{"~ferromust|mg: 2026-01-12 500=500", "~gewicht|kg: 2026-03-09 81,5=81.5"}; !slices.Equal(got, want) {
		t.Errorf("got %q, want %q", got, want)
	}
}

// The same card photographed again when it had more rows.
func TestBuildSeries_CardPhotographedAgain(t *testing.T) {
	type line struct{ amount, unit, date string }
	card := func(id string, day int, lines ...line) Entry {
		var facts []Fact
		for i, l := range lines {
			facts = append(facts, placed(fmt.Sprintf("p%d", i+1), "Präparat", "Ferromust", "", "preparation", i+1, l.date),
				placed(fmt.Sprintf("a%d", i+1), "Menge", l.amount, l.unit, "amount", i+1, l.date))
		}
		e := entryOf(id, "infusion", "", facts...)
		e.ImportedAt = time.Date(2026, 12, day, 9, 0, 0, 0, time.UTC)
		return e
	}
	jan, mar, jun := line{"500", "mg", "2026-01-12"}, line{"500", "mg", "2026-03-09"}, line{"1", "g", "2026-06-15"}
	weight := func(id, typ, field, value string) Entry {
		return entryOf(id, typ, "2026-01-12", placed("w", "Gewicht", value, "kg", field, 0, ""))
	}
	for _, c := range []struct {
		name    string
		entries []Entry
		want    string // entry and fact of each point
	}{
		{"every row once, from the fullest card", []Entry{card("a", 1, jan), card("b", 2, jan, mar), card("c", 3, jan, mar, jun)}, "c.a1 c.a2 c.a3"},
		{"a row that only the older photo shows", []Entry{card("a", 1, jan, mar), card("b", 2, mar, jun)}, "a.a1 b.a1 b.a2"},
		{"twice on one day on the same card stays twice", []Entry{card("a", 1, jan, jan, mar)}, "a.a1 a.a2 a.a3"},
		{"and also if the card is there twice", []Entry{card("a", 1, jan, jan), card("b", 2, jan, jan, mar)}, "b.a1 b.a2 b.a3"},
		{"as many as in the entry with the most", []Entry{card("a", 1, jan, jan), card("b", 2, jan, mar)}, "a.a1 a.a2 b.a2"},
		{"1 g is 1000 mg", []Entry{card("a", 1, jun), card("b", 2, line{"1000", "mg", "2026-06-15"})}, "b.a1"},
		{"0,1 g is 100,0 mg", []Entry{card("a", 1, line{"0,1", "g", "2026-06-15"}), card("b", 2, line{"100,0", "mg", "2026-06-15"})}, "b.a1"},
		{"another amount on the day is another infusion", []Entry{card("a", 1, jan), card("b", 2, line{"200", "mg", "2026-01-12"})}, "a.a1 b.a1"},
		{"another day too", []Entry{card("a", 1, jan), card("b", 2, mar)}, "a.a1 b.a1"},
		{"an amount that is no number, as it stands", []Entry{card("a", 1, line{"ca.  500", "mg", "2026-01-12"}), card("b", 2, line{"Ca. 500", "mg", "2026-01-12"}),
			card("c", 3, line{"ca. 500", "g", "2026-01-12"})}, "b.a1 c.a1"},
		{"1.234 is no number, 1,234 is one", []Entry{card("a", 1, line{"1.234", "g", "2026-01-12"}), card("b", 2, line{"1,234", "g", "2026-01-12"})}, "a.a1 b.a1"},
		{"imported at the same time", []Entry{card("b", 1, jan), card("a", 1, jan)}, "b.a1"},
		{"said and printed", []Entry{weight("a", "measurement", "weight", "81,5"), weight("b", "measurement", "weight", "81.5")}, "b.w"},
		{"values without a field are two measurements", []Entry{weight("a", "doctor_letter", "", "81,5"), weight("b", "doctor_letter", "", "81,5")}, "a.w b.w"},
		{"a value without a field beside one with it", []Entry{weight("a", "doctor_letter", "", "81,5"), weight("b", "measurement", "weight", "81,5")}, "a.w b.w"},
	} {
		t.Run(c.name, func(t *testing.T) {
			for range 2 { // in both orders: the database gives none
				var got []string
				for _, s := range BuildSeries(c.entries) {
					for _, p := range s.Points {
						got = append(got, p.EntryID+"."+p.FactID)
					}
				}
				if strings.Join(got, " ") != c.want {
					t.Errorf("got %q, want %q", strings.Join(got, " "), c.want)
				}
				slices.Reverse(c.entries)
			}
		})
	}
}

// Only checked values count, also when two entries have the same one.
func TestBuildSeries_RepeatedOnlyOnceChecked(t *testing.T) {
	entry := func(id string) Entry {
		return entryOf(id, "infusion", "", placed("p1", "Präparat", "Ferromust", "", "preparation", 1, "2026-01-12"),
			placed("a1", "Menge", "500", "mg", "amount", 1, "2026-01-12"))
	}
	a, b := entry("a"), entry("b")
	b.Verification.Fields[1].Status = FieldUnconfirmed
	got := BuildSeries([]Entry{a, b})
	if len(got) != 1 || len(got[0].Points) != 1 || got[0].Points[0].EntryID != "a" {
		t.Errorf("got %+v, want the value of a", got)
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

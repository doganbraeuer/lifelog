package kinddoc

import (
	"reflect"
	"slices"
	"strings"
	"testing"
	"testing/fstest"

	"lifelog/backend/internal/core"
)

// club is a kind that no module of the program has.
func club(module, id string) (core.Kind, bool) {
	return core.Kind{ID: "training", Fields: []core.Field{
		{ID: "route", Type: "text"},
		{ID: "distance", Type: "number"},
		{ID: "zone2", Type: "number"},
	}}, module == "club" && id == "training"
}

const clubFile = "club/training/week.txt"

func parse(text string, variant int) (Case, error) {
	return Parse(fstest.MapFS{clubFile: {Data: []byte(text)}}, clubFile, variant, club)
}

func mustParse(t *testing.T, text string, variant int) Case {
	t.Helper()
	c, err := parse(text, variant)
	if err != nil {
		t.Fatal(err)
	}
	return c
}

func TestParse_Details(t *testing.T) {
	const head = "date: 2026-11-30\nlooks: clean\n---\n"
	way := func(value, unit string) Way { return Way{Value: value, Unit: unit} }
	for _, tc := range []struct {
		name, text string
		printed    string // the last line
		want       []Detail
	}{
		{"number with its unit", "Gelaufen [distance:8,5 km]", "Gelaufen 8,5 km", []Detail{{Field: "distance", Way: way("8,5", "km")}}},
		{"number without a unit", "[distance:10 000]", "10 000", []Detail{{Field: "distance", Way: way("10 000", "")}}},
		{"unit with digits", "[distance:6,8 10^3/m]", "6,8 10^3/m", []Detail{{Field: "distance", Way: way("6,8", "10^3/m")}}},
		{"unit not printed here", "[zone2:52|min]", "52", []Detail{{Field: "zone2", Way: way("52", "min")}}},
		{"text keeps its last word", "[route:Rund um den See]", "Rund um den See", []Detail{{Field: "route", Way: way("Rund um den See", "")}}},
		{"other ways", "[distance:fünf Kilometer=5 km]", "fünf Kilometer", []Detail{{Field: "distance", Way: way("fünf", "Kilometer"), Other: []Way{way("5", "km")}}}},
		{"value without a field", "[name:Kalorien] [value:412 kcal], [name:Wetter] [value:sehr heiß]", "Kalorien 412 kcal, Wetter sehr heiß",
			[]Detail{{Name: "Kalorien", Way: way("412", "kcal")}, {Name: "Wetter", Way: way("sehr heiß", "")}}},
		{"several in one line have no row", "[route:Park] und [distance:5 km]", "Park und 5 km", []Detail{{Field: "route", Way: way("Park", "")}, {Field: "distance", Way: way("5", "km")}}},
		{"list", "| Tag | Strecke | km |\n| [date:16.11.] | [route:Park] | [distance:5|km] |\n| Pause | – | – |\n| [date:01.12.2025] | [route:See] | [distance:7|km] |",
			"| 01.12.2025 | See | 7 |", []Detail{
				{Field: "route", Way: way("Park", ""), Row: 1, Date: "2026-11-16", PrintedDate: "16.11."},
				{Field: "distance", Way: way("5", "km"), Row: 1, Date: "2026-11-16", PrintedDate: "16.11."},
				{Field: "route", Way: way("See", ""), Row: 2, Date: "2025-12-01", PrintedDate: "01.12.2025"},
				{Field: "distance", Way: way("7", "km"), Row: 2, Date: "2025-12-01", PrintedDate: "01.12.2025"}}},
		{"a column per day", "| Tag | [date:16.11.] | [date:17.11.] |\n| Strecke | [route:Park] | [route:See] |\n| Zone 2 (min) | [zone2:52|min] | – |\n\n| [route:A] | [distance:1 km] |\n| [route:B] | [distance:2 km] |", "| B | 2 km |", []Detail{
			{Field: "route", Way: way("Park", ""), Row: 1, Date: "2026-11-16", PrintedDate: "16.11."}, {Field: "route", Way: way("See", ""), Row: 2, Date: "2026-11-17", PrintedDate: "17.11."},
			{Field: "zone2", Way: way("52", "min"), Row: 1, Date: "2026-11-16", PrintedDate: "16.11."},
			{Field: "route", Way: way("A", ""), Row: 3}, {Field: "distance", Way: way("1", "km"), Row: 3}, {Field: "route", Way: way("B", ""), Row: 4}, {Field: "distance", Way: way("2", "km"), Row: 4}}},
		{"list without a heading", "| [route:Park] | [distance:5 km] |\n| [route:See] | [distance:7 km] |", "| See | 7 km |", []Detail{
			{Field: "route", Way: way("Park", ""), Row: 1}, {Field: "distance", Way: way("5", "km"), Row: 1},
			{Field: "route", Way: way("See", ""), Row: 2}, {Field: "distance", Way: way("7", "km"), Row: 2}}},
		{"one row is no list", "| Strecke | km |\n| [route:Park] | [distance:5|km] |", "| Park | 5 |", []Detail{{Field: "route", Way: way("Park", "")}, {Field: "distance", Way: way("5", "km")}}},
		{"form, its first row has no mark", "| Datum | 30.11.2026 |\n| Strecke | [route:Park] |\n| Distanz | [distance:5 km] |", "| Distanz | 5 km |",
			[]Detail{{Field: "route", Way: way("Park", "")}, {Field: "distance", Way: way("5", "km")}}},
		{"rows go on in a second table", "| [route:A] | [distance:1 km] |\n| [route:B] | [distance:2 km] |\n\n| [route:C] | [distance:3 km] |\n| [route:D] | [distance:4 km] |", "| D | 4 km |",
			[]Detail{{Field: "route", Way: way("A", ""), Row: 1}, {Field: "distance", Way: way("1", "km"), Row: 1}, {Field: "route", Way: way("B", ""), Row: 2}, {Field: "distance", Way: way("2", "km"), Row: 2},
				{Field: "route", Way: way("C", ""), Row: 3}, {Field: "distance", Way: way("3", "km"), Row: 3}, {Field: "route", Way: way("D", ""), Row: 4}, {Field: "distance", Way: way("4", "km"), Row: 4}}},
	} {
		c := mustParse(t, head+tc.text+"\n", 0)
		if last := c.lines[len(c.lines)-1].text; last != tc.printed || !reflect.DeepEqual(c.Details, tc.want) {
			t.Errorf("%s: printed %q, details\n%+v, want\n%+v", tc.name, last, c.Details, tc.want)
		}
		windows := mustParse(t, "\ufeff"+strings.ReplaceAll(head+tc.text+"\n", "\n", "\r\n"), 0)
		if !reflect.DeepEqual(windows, c) {
			t.Errorf("%s: with the line ends of Windows\n%+v, want\n%+v", tc.name, windows, c)
		}
	}
}

// A mistake names the file and the line.
func TestParse_Errors(t *testing.T) {
	const good = "date: 2026-11-30\nlooks: clean\n---\n"
	for _, tc := range []struct{ name, text, want string }{
		{"no head", "Gelaufen [distance:5 km]\n", `: no line "---" after the head`},
		{"unknown key", "date: 2026-11-30\nlook: clean\n---\n", `, line 2: unknown key "look" in the head`},
		{"key twice", "looks: clean\nlooks: scan\n---\n", `, line 2: "looks: scan" in the head, want each key once, as in "looks: clean, scan"`},
		{"unknown look", "date:\nlooks: clean, fax\n---\n", `, line 2: look "fax", want each once of clean, scan, photo, note`},
		{"unknown print", "looks: clean\nprint: dots\n---\n", `, line 2: print "dots", want one of ruled, dotted, leaders, italics`},
		{"no looks", "date: 2026-11-30\n---\n", ": no looks in the head"},
		{"date in the head", "date: 30.11.2026\nlooks: clean\n---\n", `, line 1: date "30.11.2026", want YYYY-MM-DD`},
		{"note without a day", "looks: note\n---\n", ": a note needs a date or now in the head: the day it is entered"},
		{"note with a table", "date: 2026-11-30\nlooks: note\n---\n\n| a |\n", ", line 5: a note has no table"},
		{"unknown field", good + "\n[distnace:5 km]\n", `, line 5: "distnace" is no field of training`},
		{"no such day", good + "[date:31.02.2026] [distance:5 km]\n", `, line 4: date "31.02.2026", want a day like 12.01.2026 or 12.01.`},
		{"day without a year", "looks: clean\n---\n[date:16.11.] [distance:5 km]\n", `, line 3: date "16.11." has no year, and the head has no date`},
		{"date of nothing", good + "Datum: [date:16.11.2026]\n", `, line 4: the date "16.11.2026" belongs to no detail of this line`},
		{"two dates", good + "[date:16.11.] [date:17.11.] [distance:5 km]\n", ", line 4: two dates"},
		{"two dates below the first row", good + "| a | b |\n| [date:16.11.] | [date:17.11.] |\n", ", line 5: two dates"},
		{"detail in a column without a day", good + "| Tag | [date:16.11.] | [date:17.11.] |\n| [route:Park] | – | – |\n", ", line 5: a detail needs one date, above its column or in its row"},
		{"day above and in the row", good + "| Tag | [date:16.11.] | [date:17.11.] |\n| [date:18.11.] | [route:Park] | – |\n", ", line 5: a detail needs one date, above its column or in its row"},
		{"no colon", good + "[distance 5 km]\n", ", line 4: a bracket that is no mark like [field:value]"},
		{"not closed", good + "[distance:5 km\n", ", line 4: a bracket that is no mark like [field:value]"},
		{"nothing marked", good + "[distance:|km]\n", ", line 4: [distance:|km]: value or unit missing, or a space too much"},
		{"space too much", good + "[route: Park]\n", ", line 4: [route: Park]: value or unit missing, or a space too much"},
		{"value without a name", good + "[value:5 km]\n", ", line 4: a value needs its [name:…] before it"},
		{"name without a value", good + "[name:Kalorien] 412\n", `, line 4: name "Kalorien" without a value`},
		{"row that does not end", good + "| a | b\n", ", line 4: a row of a table ends with |"},
		{"cell too much", good + "| a | b |\n| a | b | c |\n", ", line 5: 3 cells, but 2 in the first row of the table"},
		{"sign that no PDF font has", good + "5 ≥ 4\n", ", line 4: a PDF cannot show '≥'"},
		{"tab", good + "a\tb\n", `, line 4: a PDF cannot show '\t'`},
		{"line too long", good + strings.Repeat("Donauweg ", 20) + "\n", ", line 4: too long for the page, "},
		{"table too wide", good + strings.Repeat("| Donauweg ", 10) + "|\n", ", line 4: the table is too wide for the page"},
		{"too many lines", good + strings.Repeat("Park\n", 60), ", line 46: the page is full"},
	} {
		_, err := parse(tc.text, 0)
		if err == nil || !strings.HasPrefix(err.Error(), clubFile+tc.want) {
			t.Errorf("%s: error %q, want %q", tc.name, err, clubFile+tc.want)
		}
	}
	if _, err := Parse(fstest.MapFS{"club/swim/a.txt": {}}, "club/swim/a.txt", 0, club); err == nil || err.Error() != "club/swim/a.txt: no kind club/swim" {
		t.Errorf("unknown kind: %v", err)
	}
}

// A title says what the values below it refer to, until the next title. The contexts are
// those of the module.
func TestParse_Context(t *testing.T) {
	const file, head = "health/lab_report/a.txt", "looks: clean\n---\n"
	parse := func(text string) (Case, error) {
		return Parse(fstest.MapFS{file: {Data: []byte(head + text)}}, file, 0, core.KindOf)
	}
	c, err := parse("[name:Kalium] [value:4,1]\n[context:Harn=urine]\n| [name:Nitrit] | [value:negativ] |\n[context:Blut=blood]\n[name:Eisen] [value:52]\n")
	if err != nil {
		t.Fatal(err)
	}
	var got []string
	for _, d := range c.Details {
		got = append(got, d.Name+" "+d.Context)
	}
	if want := []string{"Kalium ", "Nitrit urine", "Eisen blood"}; !slices.Equal(got, want) || c.lines[1].text != "Harn" {
		t.Errorf("details %q, want %q, title %q", got, want, c.lines[1].text)
	}
	for _, mark := range []string{"[context:Harn]", "[context:Harn=harn]", "[context:=urine]", "| [context:Harn=urine] |"} {
		if _, err := parse(mark + "\n"); err == nil || !strings.Contains(err.Error(), "line 3: [context:") {
			t.Errorf("%s: error %v", mark, err)
		}
	}
}

// A field that is called like one of the other marks is the field.
func TestParse_FieldNamedLikeAMark(t *testing.T) {
	c, err := Parse(fstest.MapFS{clubFile: {Data: []byte("looks: clean\n---\n[name:Max] am [date:bald]\n")}}, clubFile, 0, func(string, string) (core.Kind, bool) {
		return core.Kind{Fields: []core.Field{{ID: "name", Type: "text"}, {ID: "date", Type: "date"}}}, true
	})
	want := []Detail{{Field: "name", Way: Way{Value: "Max"}}, {Field: "date", Way: Way{Value: "bald"}}}
	if err != nil || !reflect.DeepEqual(c.Details, want) {
		t.Errorf("%+v %v", c.Details, err)
	}
}

// Another variant has other digits in its numbers and nothing else, and what is
// printed fits the right answers.
func TestParse_Variant(t *testing.T) {
	const text = "date: 2026-11-30\nlooks: clean\n---\n[route:Weg 7]: [distance:120,5 km=hundertzwanzig km], [zone2:fünf min=5 min] am 30.11.\n"
	seen := map[string]bool{}
	for variant := 1; variant <= 3; variant++ {
		c := mustParse(t, text, variant)
		d := c.Details[1]
		if got := c.lines[0].text; got != "Weg 7: "+d.Value+" km, fünf min am 30.11." {
			t.Errorf("printed %q, distance %q", got, d.Value)
		}
		if len(d.Value) != 5 || d.Value[2] != '0' || d.Value[3] != ',' || d.Unit != "km" || d.Other != nil || len(c.Details[2].Other) != 1 {
			t.Errorf("details %+v", c.Details)
		}
		if !reflect.DeepEqual(c, mustParse(t, text, variant)) {
			t.Error("not the same twice")
		}
		seen[d.Value] = true
	}
	if len(seen) != 3 {
		t.Errorf("digits %v", seen)
	}
}

func TestFiles(t *testing.T) {
	files, err := Files(fstest.MapFS{clubFile: {}, "club/training/a.txt": {}, "club/.DS_Store": {}})
	if err != nil || !slices.Equal(files, []string{"club/training/a.txt", clubFile}) {
		t.Errorf("%q, %v", files, err)
	}
	for _, wrong := range []string{"training/a.txt", "club/training/a.md"} {
		if _, err := Files(fstest.MapFS{wrong: {}}); err == nil || !strings.HasPrefix(err.Error(), wrong+": ") {
			t.Errorf("%s: error %v", wrong, err)
		}
	}
	if _, err := Files(fstest.MapFS{}); err == nil {
		t.Error("no cases must be an error")
	}
}

package core

import (
	"maps"
	"testing"
)

func missed(row, value, unit string) map[MissedUnit]int {
	return MissedUnits(Entry{Facts: []Fact{{ID: "f1", Name: "Ferritin", Value: value, Unit: &unit}}}, probePages("Ferritin "+row))
}

func TestMissedUnits(t *testing.T) {
	for _, c := range []struct{ row, unit, wantUnit, wantRead string }{
		{"58 ng/l 30 - 400", "µg/l", "µg/l", "ng/l"},
		{"58 H bg/l 30 - 400", "µg/l", "µg/l", "bg/l"}, // the mark is skipped
		{"58 mu4 30 - 400", "mU/l", "mU/l", "mu#"},
		{"58 un 30 - 400", "U/l", "U/l", "un"},
		{"58 10^6/l 4 - 10", "10^9/l", "10^9/l", "10^6/l"},
		{"58 1U/mi 4 - 10", "IU/ml", "IU/ml", "#U/mi"}, // could be the number 1
		{"58", "µg/l", "µg/l", "(no word)"},
	} {
		if got := missed(c.row, "58", c.unit); !maps.Equal(got, map[MissedUnit]int{{c.wantUnit, c.wantRead}: 1}) {
			t.Errorf("%q, unit %s: %v, want %s read as %s", c.row, c.unit, got, c.wantUnit, c.wantRead)
		}
	}
	// Nothing to list: the unit is there, or something else is the reason.
	for _, row := range []string{"58 µg/l", "58 Hg/l", "58 wg/l", "59 bg/l"} {
		if got := missed(row, "58", "µg/l"); len(got) != 0 {
			t.Errorf("%q: %v, want nothing", row, got)
		}
	}
}

// The entries on the server belong to testers: a number, a name or a word of
// the document never gets out, neither from the row nor from the fact's unit,
// which a user can type.
func TestMissedUnits_NothingPrivate(t *testing.T) {
	for _, word := range []string{
		"30", "7", "4,2", "120/80", "3/4", "10/80", "109", "10.10.2026", "14/10/2026", "5-69", "<35", "2026",
		"Eva", "EVA", "Li", "Eva/Max", "Muster", "Muster/Eva", "MUSTER/EVA", "Dr.Muster", "Nüchternwert", "nüchtern", "Eisen/Ferritin",
		"befund.pdf", "a@b.at", "erniedrigt/kontrolle",
	} {
		if got := missed("58,3 "+word, "58,3", "µg/l"); !maps.Equal(got, map[MissedUnit]int{{"µg/l", "(other word)"}: 1}) {
			t.Errorf("word %q in the row: %v", word, got)
		}
		if got := missed("58 bg/l", "58", word); !maps.Equal(got, map[MissedUnit]int{{"(other unit)", "bg/l"}: 1}) {
			t.Errorf("unit %q of the fact: %v", word, got)
		}
	}
	// A number written together with a unit stays hidden.
	for word, want := range map[string]string{"25/ml": "#/ml", "120mg": "#mg", "7%": "#%", "4,2g/dl": "#,#g/dl", "100/l": "#/l"} {
		if got := missed("58,3 "+word, "58,3", "µmol/l"); !maps.Equal(got, map[MissedUnit]int{{"µmol/l", want}: 1}) {
			t.Errorf("%q: %v, want %s", word, got, want)
		}
	}
}

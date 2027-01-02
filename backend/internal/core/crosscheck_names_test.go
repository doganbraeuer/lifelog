package core

import (
	"testing"
	"time"
)

// The paper prints "Zellvolamen" and "Gammaglutran."; the first model writes
// the words it knows, the second one what stands there.
func TestPrintedNames(t *testing.T) {
	now := time.Date(2027, 1, 2, 12, 0, 0, 0, time.UTC)
	paper := ocrPage("GGT Gammaglutran. 41,75 U/l 10,5 - 65,5", "MCV Zellvolamen 88,4 fl 80 - 96", "Leukozyten 7,3 G/l 3,8 - 10,2")
	lab := func(id, name, value, unit, reference string) Fact {
		f := crossFact(id, name, value, unit, "")
		if reference != "" {
			f.Reference = ptr(reference)
		}
		return f
	}
	leuko := lab("f9", "Leukozyten", "7,3", "G/l", "3,8 - 10,2")
	mcv := lab("f1", "MCV Zellvolumen", "88,4", "fl", "80 - 96")
	tests := []struct {
		name          string
		first, second []Fact
		want          []string // the names afterwards
		agreed, extra int
	}{
		{"the original shows the other spelling",
			[]Fact{mcv, lab("f2", "GGT Gammaglutam.", "41,75", "U/l", "10,5 - 65,5"), leuko},
			[]Fact{lab("x1", "GGT Gammaglutran.", "41.75", "U/l", "10,5-65,5"), lab("x2", "MCV Zellvolamen", "88,4", "fl", ""), leuko},
			[]string{"MCV Zellvolamen", "GGT Gammaglutran.", "Leukozyten"}, 3, 0},
		{"the first spelling is the printed one",
			[]Fact{lab("f1", "MCV Zellvolamen", "88,4", "fl", "")}, []Fact{lab("x1", "MCV Zellvolumen", "88,4", "fl", "")},
			[]string{"MCV Zellvolamen"}, 0, 1},
		{"the original shows neither",
			[]Fact{mcv}, []Fact{lab("x1", "MCV Zellvulumen", "88,4", "fl", "")},
			[]string{"MCV Zellvolumen"}, 0, 1},
		{"another value",
			[]Fact{lab("f1", "MCV Zellvolumen", "38,4", "fl", "")}, []Fact{lab("x1", "MCV Zellvolamen", "88,4", "fl", "")},
			[]string{"MCV Zellvolumen"}, 0, 1},
		{"another value of the second, the first is printed",
			[]Fact{mcv}, []Fact{lab("x1", "MCV Zellvolamen", "38,4", "fl", "")},
			[]string{"MCV Zellvolumen"}, 0, 1},
		{"another unit",
			[]Fact{lab("f1", "MCV Zellvolumen", "88,4", "l", "")}, []Fact{lab("x1", "MCV Zellvolamen", "88,4", "fl", "")},
			[]string{"MCV Zellvolumen"}, 0, 1},
		{"another reference: another row",
			[]Fact{lab("f1", "MCV Zellvolumen", "88,4", "fl", "1 - 2")}, []Fact{lab("x1", "MCV Zellvolamen", "88,4", "fl", "80 - 96")},
			[]string{"MCV Zellvolumen"}, 0, 1},
		{"another name altogether",
			[]Fact{lab("f1", "Mittlere Zellgröße", "88,4", "fl", "")}, []Fact{lab("x1", "MCV Zellvolamen", "88,4", "fl", "")},
			[]string{"Mittlere Zellgröße"}, 0, 1},
		{"the first has the printed name too",
			[]Fact{mcv, lab("f2", "MCV Zellvolamen", "88,4", "fl", "")}, []Fact{lab("x1", "MCV Zellvolamen", "88,4", "fl", "")},
			[]string{"MCV Zellvolumen", "MCV Zellvolamen"}, 1, 0},
		{"the second has the other name too",
			[]Fact{mcv}, []Fact{lab("x1", "MCV Zellvolamen", "88,4", "fl", ""), lab("x2", "MCV Zellvolumen", "89", "fl", "")},
			[]string{"MCV Zellvolumen"}, 0, 1},
		{"two of the first for one of the second",
			[]Fact{mcv, lab("f2", "MCV Zellvolumea", "88,4", "fl", "")}, []Fact{lab("x1", "MCV Zellvolamen", "88,4", "fl", "")},
			[]string{"MCV Zellvolumen", "MCV Zellvolumea"}, 0, 1},
		{"two of the second for one of the first",
			[]Fact{mcv}, []Fact{lab("x1", "MCV Zellvolamen", "88,4", "fl", ""), lab("x2", "MCV Zellvolimen", "88,4", "fl", "")},
			[]string{"MCV Zellvolumen"}, 0, 2},
	}
	for _, tt := range tests {
		first := Entry{Module: "health", Type: "lab_report", Facts: tt.first}
		second := Entry{Module: "health", Type: "lab_report", Facts: tt.second}
		c := CompareReadings(first, second, "m")
		first.Verification.CrossCheck = &c
		first.Verification = Verify(first, paper, now)
		facts, n := PrintedNames(first, second, paper, now)
		changed := 0
		for i, f := range facts {
			if f.Name != tt.want[i] {
				t.Errorf("%s: name %q, want %q", tt.name, f.Name, tt.want[i])
			}
			if f.Name != tt.first[i].Name {
				changed++
			}
		}
		if n != changed {
			t.Errorf("%s: says %d changed, %d are", tt.name, n, changed)
		}
		first.Facts = facts
		if c := CompareReadings(first, second, "m"); len(c.Agreed) != tt.agreed || c.Extra != tt.extra {
			t.Errorf("%s: agreed %v, extra %d, want %d and %d", tt.name, c.Agreed, c.Extra, tt.agreed, tt.extra)
		}
	}
}

// Blood and urine are two materials, and a value with a field has no printed name.
func TestPrintedNames_OtherContextOrField(t *testing.T) {
	r := ocrPage("MCV Zellvolamen 88,4 fl")
	for name, change := range map[string]func(f *Fact){
		"context": func(f *Fact) { f.Context = "urine" },
		"field":   func(f *Fact) { f.Field = "amount" },
	} {
		f := crossFact("f1", "MCV Zellvolumen", "88,4", "fl", "")
		s := crossFact("x1", "MCV Zellvolamen", "88,4", "fl", "")
		change(&s)
		first := Entry{Module: "health", Type: "lab_report", Facts: []Fact{f}}
		first.Verification = Verify(first, r, time.Now())
		if facts, n := PrintedNames(first, Entry{Facts: []Fact{s}}, r, time.Now()); n != 0 || facts[0].Name != f.Name {
			t.Errorf("%s: name %q", name, facts[0].Name)
		}
	}
}

// Both are printed, each model left out one: two values, and one is missing.
func TestPrintedNames_BothPrinted(t *testing.T) {
	r := ocrPage("MCV Zellvolumen 88,4 fl", "MCV Zellvolamen 88,4 fl")
	first := Entry{Module: "health", Type: "lab_report", Facts: []Fact{crossFact("f1", "MCV Zellvolumen", "88,4", "fl", "")}}
	second := Entry{Facts: []Fact{crossFact("x1", "MCV Zellvolamen", "88,4", "fl", "")}}
	first.Verification = Verify(first, r, time.Now())
	if facts, n := PrintedNames(first, second, r, time.Now()); n != 0 || facts[0].Name != "MCV Zellvolumen" {
		t.Errorf("name %q", facts[0].Name)
	}
}

package core

import (
	"fmt"
	"slices"
	"strings"
	"testing"
)

// Layout survey (plan of 30.11., point F, steps 1–2): synthetic lab
// reports in typical layouts, each value as the model would return it.
// For every value the old rule does not confirm the survey names the
// reason, so we see which rule loses how many values ("15 of 51"), and it
// compares with the strict rule (findFactNameRow). No real reports, no
// model, no database.
//
// It is a measurement: it fails only if the plain layout A loses a value
// (then the survey itself is broken). Run from backend/:
//
//	go test ./internal/core -run TestLayoutSurvey -v

type surveyRow struct {
	name, value, unit, flag, ref string
}

// surveyRows: a large blood test, synthetic values. flag is the lab's
// mark (H/L), empty if within the reference range.
var surveyRows = []surveyRow{
	{"Hämoglobin", "17,2", "g/dl", "H", "12,0 - 16,0"},
	{"Erythrozyten", "4,8", "T/l", "", "4,0 - 5,2"},
	{"Hämatokrit", "42", "%", "", "36 - 46"},
	{"MCV", "88", "fl", "", "80 - 96"},
	{"MCH", "29,5", "pg", "", "27 - 33"},
	{"MCHC", "33,6", "g/dl", "", "32 - 36"},
	{"Leukozyten", "11,2", "G/l", "H", "4,0 - 10,0"},
	{"Thrombozyten", "245", "G/l", "", "150 - 400"},
	{"Natrium", "139", "mmol/l", "", "135 - 145"},
	{"Kalium", "5,4", "mmol/l", "H", "3,5 - 5,1"},
	{"Kreatinin", "0,92", "mg/dl", "H", "0,50 - 0,90"},
	{"Harnstoff", "31", "mg/dl", "", "17 - 43"},
	{"Harnsäure", "6,1", "mg/dl", "H", "2,4 - 5,7"},
	{"GOT", "24", "U/l", "", "<35"},
	{"GPT", "41", "U/l", "H", "<35"},
	{"Gamma-GT", "18", "U/l", "", "<40"},
	{"Cholesterin", "212", "mg/dl", "H", "<200"},
	{"HDL-Cholesterin", "58", "mg/dl", "", ">45"},
	{"LDL-Cholesterin", "131", "mg/dl", "H", "<130"},
	{"Triglyzeride", "98", "mg/dl", "", "<150"},
	{"Glukose", "94", "mg/dl", "", "70 - 100"},
	{"HbA1c", "5,4", "%", "", "4,0 - 6,0"},
	{"TSH", "2,1", "mU/l", "", "0,27 - 4,20"},
	{"Ferritin", "12", "ng/ml", "L", "15 - 150"},
	{"Vitamin D (25-OH)", "18", "ng/ml", "L", "30 - 100"},
	{"Zink", "62", "µg/dl", "L", "70 - 120"},
	{"CRP", "<0,5", "mg/dl", "", "<0,5"},
}

// surveySynonyms: how a lab can print a unit that the model returns in
// another common spelling.
var surveySynonyms = map[string]string{
	"µg/dl": "ug/dl",
	"G/l":   "x10^9/l",
	"T/l":   "x10^12/l",
	"mU/l":  "µIU/ml",
	"ng/ml": "µg/l",
}

type surveyLayout struct {
	name string
	line func(r surveyRow) string
}

var surveyLayouts = []surveyLayout{
	{"A  Wert Einheit Kennz. Referenz", func(r surveyRow) string {
		return surveyJoin(r.name, r.value, r.unit, r.flag, r.ref)
	}},
	{"B  Wert Kennz. Referenz Einheit", func(r surveyRow) string {
		return surveyJoin(r.name, r.value, r.flag, r.ref, r.unit)
	}},
	{"C  Wert Kennz. (Referenz) Einheit", func(r surveyRow) string {
		return surveyJoin(r.name, r.value, r.flag, "("+r.ref+")", r.unit)
	}},
	{"D  Einheit vor dem Wert", func(r surveyRow) string {
		return surveyJoin(r.name, r.unit, r.value, r.flag, r.ref)
	}},
	{"E  Einheit anders geschrieben", func(r surveyRow) string {
		unit := r.unit
		if s, ok := surveySynonyms[unit]; ok {
			unit = s
		}
		return surveyJoin(r.name, r.value, unit, r.flag, r.ref)
	}},
}

// surveyJoin joins the parts with single spaces and drops empty ones.
func surveyJoin(parts ...string) string {
	return strings.Join(strings.Fields(strings.Join(parts, " ")), " ")
}

func surveyLines(l surveyLayout) []string {
	lines := []string{
		"Labor Muster GmbH",
		"Befund vom 14.10.2026",
		"Parameter Ergebnis Einheit Referenz",
	}
	for _, r := range surveyRows {
		lines = append(lines, l.line(r))
	}
	return lines
}

func surveyFact(i int, r surveyRow, value string) Fact {
	f := Fact{ID: fmt.Sprintf("f%d", i+1), Name: r.name, Value: value, Unit: ptr(r.unit)}
	if r.flag != "" {
		f.Flag = ptr(r.flag) // the model read the lab's mark (rule 4)
	}
	return f
}

func surveyDocument(lines ...string) *document {
	return newDocument(arrangeRows(ocrPage(lines...).Words), false)
}

func TestLayoutSurvey(t *testing.T) {
	var facts []Fact
	for i, r := range surveyRows {
		facts = append(facts, surveyFact(i, r, r.value))
	}
	for li, l := range surveyLayouts {
		lines := surveyLines(l)
		d := surveyDocument(lines...)

		strict, old := 0, 0
		reasons := map[string]int{}
		var examples []string
		for i, f := range facts {
			if len(d.findFactNameRow(f)) > 0 {
				strict++
			}
			// The old rule directly: Verify uses the strict one since #47.
			if len(d.findFact(f)) > 0 {
				old++
				continue
			}
			reason := surveyReason(d, f)
			reasons[reason]++
			if len(examples) < 2 {
				examples = append(examples, fmt.Sprintf("%s → %q", reason, lines[3+i]))
			}
		}

		t.Logf("%-36s alte Regel %2d/%d · strenge Regel %2d/%d", l.name, old, len(facts), strict, len(facts))
		keys := make([]string, 0, len(reasons))
		for k := range reasons {
			keys = append(keys, k)
		}
		slices.Sort(keys)
		for _, k := range keys {
			t.Logf("      alt: %-46s %2d", k, reasons[k])
		}
		for _, ex := range examples {
			t.Logf("      z. B. %s", ex)
		}
		if li == 0 && old != len(facts) {
			t.Errorf("layout A lost %d values; the survey itself is broken", len(facts)-old)
		}
	}
}

func TestNameRowRule_AllLayouts(t *testing.T) {
	for _, l := range surveyLayouts {
		d := surveyDocument(surveyLines(l)...)
		for i, r := range surveyRows {
			if len(d.findFactNameRow(surveyFact(i, r, r.value))) == 0 {
				t.Errorf("%s: %s %s %s not confirmed", l.name, r.name, r.value, r.unit)
			}
		}
	}
}

// The model took the lower reference bound instead of the result: the old
// rule can confirm that, the strict one must not.
func TestNameRowRule_RejectsReferenceBound(t *testing.T) {
	for _, l := range surveyLayouts {
		d := surveyDocument(surveyLines(l)...)
		for i, r := range surveyRows {
			wrong := strings.Fields(r.ref)[0]
			if normalizeKey(wrong) == normalizeKey(r.value) {
				continue // CRP <0,5: the bound is the result
			}
			if len(d.findFactNameRow(surveyFact(i, r, wrong))) > 0 {
				t.Errorf("%s: %s confirmed with reference bound %s", l.name, r.name, wrong)
			}
		}
	}
}

func TestNameRowRule_Cases(t *testing.T) {
	tests := []struct {
		name string
		line string
		fact Fact
		want bool
	}{
		{"written together", "Hämoglobin 14,2g/dl 12,0 - 16,0", Fact{Name: "Hämoglobin", Value: "14,2", Unit: ptr("g/dl")}, true},
		{"unit with digits before value", "Leukozyten x10^9/l 6,8 H 4,0 - 10,0", Fact{Name: "Leukozyten", Value: "6,8", Unit: ptr("G/l"), Flag: ptr("H")}, true},
		{"superscript unit", "Leukozyten 6,8 10⁹/l 4,0 - 10,0", Fact{Name: "Leukozyten", Value: "6,8", Unit: ptr("G/l")}, true},
		{"comparison sign apart", "CRP < 0,5 mg/dl < 0,5", Fact{Name: "CRP", Value: "<0,5", Unit: ptr("mg/dl")}, true},
		{"word value", "Nitrit negativ negativ", Fact{Name: "Nitrit", Value: "negativ"}, true},
		{"value without unit", "Blutgruppe A Rh positiv", Fact{Name: "Blutgruppe", Value: "A"}, true},
		{"unit missing in line", "Hämoglobin 14,2 12,0 - 16,0", Fact{Name: "Hämoglobin", Value: "14,2", Unit: ptr("g/dl")}, false},
		{"value of another line", "Kalium 4,1 mmol/l", Fact{Name: "Natrium", Value: "4,1", Unit: ptr("mmol/l")}, false},
		{"name spelled differently: safe side", "25-OH-Vitamin D3 18 ng/ml", Fact{Name: "Vitamin D", Value: "18", Unit: ptr("ng/ml")}, false},
		// Review #42: word values, short names, two units in a line.
		{"word value: result", "Nitrit positiv negativ", Fact{Name: "Nitrit", Value: "positiv"}, true},
		{"word value: reference not taken", "Nitrit positiv negativ", Fact{Name: "Nitrit", Value: "negativ"}, false},
		{"short name: Mg is not mg/dl", "Kreatinin 0,92 mg/dl H 0,50 - 0,90", Fact{Name: "Mg", Value: "0,50"}, false},
		{"short name: MCH is not MCHC", "MCHC 33,6 g/dl 32 - 36", Fact{Name: "MCH", Value: "33,6", Unit: ptr("g/dl")}, false},
		{"two units: own unit next to value", "HbA1c 5,4 % 36 mmol/mol", Fact{Name: "HbA1c", Value: "5,4", Unit: ptr("%")}, true},
		{"two units: other unit is not enough", "HbA1c 5,4 % 36 mmol/mol", Fact{Name: "HbA1c", Value: "5,4", Unit: ptr("mmol/mol")}, false},
		{"two units: flag between value and unit", "Glukose 94 H mg/dl 5,2 mmol/l", Fact{Name: "Glukose", Value: "94", Unit: ptr("mg/dl"), Flag: ptr("H")}, true},
		{"two units, unit far away: safe side", "Glukose 94 H 70 - 100 mg/dl 5,2 mmol/l", Fact{Name: "Glukose", Value: "94", Unit: ptr("mg/dl"), Flag: ptr("H")}, false},
		// Rule 4, the lab's mark (plan item H).
		{"flag read and printed", "Kalium 5,4 H 3,5 - 5,1 mmol/l", Fact{Name: "Kalium", Value: "5,4", Unit: ptr("mmol/l"), Flag: ptr("H")}, true},
		{"flag invented", "Kalium 4,1 3,5 - 5,1 mmol/l", Fact{Name: "Kalium", Value: "4,1", Unit: ptr("mmol/l"), Flag: ptr("H")}, false},
		{"flag missed after value", "Kalium 5,4 H 3,5 - 5,1 mmol/l", Fact{Name: "Kalium", Value: "5,4", Unit: ptr("mmol/l")}, false},
		{"flag missed after unit", "Kalium 5,4 mmol/l H 3,5 - 5,1", Fact{Name: "Kalium", Value: "5,4", Unit: ptr("mmol/l")}, false},
		{"flag between value and unit", "Kalium 5,4 H mmol/l 3,5 - 5,1", Fact{Name: "Kalium", Value: "5,4", Unit: ptr("mmol/l"), Flag: ptr("H")}, true},
		{"wrong flag", "Kalium 5,4 H 3,5 - 5,1 mmol/l", Fact{Name: "Kalium", Value: "5,4", Unit: ptr("mmol/l"), Flag: ptr("L")}, false},
		// "+" counts as a mark when looking for the first value, so a urine
		// strip value stays orange (accepted in review #42, safe side).
		{"urine ++ stays orange", "Eiweiß ++ negativ", Fact{Name: "Eiweiß", Value: "++"}, false},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			d := surveyDocument(tt.line)
			if got := len(d.findFactNameRow(tt.fact)) > 0; got != tt.want {
				t.Errorf("findFactNameRow(%q in %q) = %v, want %v", tt.fact.Value, tt.line, got, tt.want)
			}
		})
	}
}

// surveyReason: why a fact was not confirmed.
func surveyReason(d *document, f Fact) string {
	value := normalizeKey(f.Value)
	vm := d.find(value)
	if len(vm) == 0 {
		return "Wert fehlt im Text"
	}
	if f.Unit == nil {
		return "kurzer Wert nicht in der Namenszeile"
	}
	unit := normalizeKey(*f.Unit)
	for _, m := range vm {
		for k := range d.tokens {
			if k >= m.first && k <= m.last || !d.tokensOnSameLine(m.first, k) {
				continue
			}
			if u, ok := d.matchAt(k, unit); ok && d.tokensOnSameLine(k, u.last) {
				if k < m.first {
					return "Einheit vor dem Wert"
				}
				return fmt.Sprintf("Einheit zu weit hinten (%d Wörter dazwischen)", k-m.last-1)
			}
		}
	}
	return "Einheit nicht in der Zeile (andere Schreibweise?)"
}

// FactMissReasons names the kind of problem, never content.
func TestFactMissReasons(t *testing.T) {
	tests := []struct {
		name string
		line []string
		fact Fact
		want string
	}{
		{"name missing", []string{"Wert 14,2 g/dl"}, Fact{Name: "Hämoglobin", Value: "14,2", Unit: ptr("g/dl")}, MissName},
		{"nothing", []string{"Labor Muster GmbH"}, Fact{Name: "Hämoglobin", Value: "14,2", Unit: ptr("g/dl")}, MissNameAndValue},
		{"next row", []string{"Hämoglobin", "14,2 g/dl"}, Fact{Name: "Hämoglobin", Value: "14,2", Unit: ptr("g/dl")}, MissNextRow},
		{"other first", []string{"Hämoglobin 12,0 14,2 g/dl"}, Fact{Name: "Hämoglobin", Value: "14,2", Unit: ptr("g/dl")}, MissOtherFirst},
		{"unit missing", []string{"Hämoglobin 14,2"}, Fact{Name: "Hämoglobin", Value: "14,2", Unit: ptr("g/dl")}, MissUnitInRow},
		{"two units", []string{"HbA1c 5,4 % 36 mmol/mol"}, Fact{Name: "HbA1c", Value: "5,4", Unit: ptr("mmol/mol")}, MissUnitNextToValue},
		{"flag", []string{"Kalium 5,4 H mmol/l"}, Fact{Name: "Kalium", Value: "5,4", Unit: ptr("mmol/l")}, MissFlag},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			tt.fact.ID = "f1"
			got := FactMissReasons(Entry{Facts: []Fact{tt.fact}}, ocrPage(tt.line...))
			if got[tt.want] != 1 || len(got) != 1 {
				t.Errorf("reasons = %v, want 1 × %q", got, tt.want)
			}
			for reason := range got {
				if strings.Contains(reason, tt.fact.Value) || strings.Contains(reason, tt.fact.Name) {
					t.Errorf("reason %q contains content", reason)
				}
			}
		})
	}
}

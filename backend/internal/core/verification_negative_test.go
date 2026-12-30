package core

import (
	"slices"
	"strings"
	"testing"
)

// confirms: does the row rule confirm {name, value, unit} in rows (as in
// TestNameRowRule_Probes: "|" starts the next row)?
func confirms(t *testing.T, rows, name, value, unit string) bool {
	t.Helper()
	f := Fact{ID: "f1", Name: name, Value: value}
	if unit != "" {
		f.Unit = ptr(unit)
	}
	v := Verify(Entry{Facts: []Fact{f}}, probePages(rows), checkTime)
	return field(t, v, "facts.f1").Status == FieldConfirmed
}

// negativeNames: names whose values are often negative, as documents print
// them. The comments say why they are in the settings of health
// (often_negative in area.json).
var negativeNames = []string{
	// Base excess of a blood gas analysis, reference about -2 to +3: negative
	// in every metabolic acidosis. The short forms as analyzers print them
	// (standard, actual, in blood, in vitro, in the extracellular fluid, a
	// trailing c for calculated).
	"Basenüberschuss", "Basenüberschuß", "Basenueberschuss", "Basen-Überschuss", "BASENÜBERSCHUSS",
	"Basenexzess", "Basen-Exzess", "Basenabweichung", "Base Excess", "Base-Excess",
	"BE", "BE(ecf)", "BE (ecf)", "BE-ecf", "BEecf", "BE(B)", "BEb", "BEact", "BEvt",
	"SBE", "SBEc", "ABE", "ABEc", "cBase(Ecf)", "cBaseEcf",
	// Deviation from a mean in standard deviations: about half of all values
	// are negative, and a low bone density always is.
	"T-Score", "T Score", "TScore", "Z-Score", "T-Wert", "Z-Wert", "T-Score LWS", "LWS T-Score", "BMI-SDS", "SD-Score", "BMI SD-Score",
	// Refraction of the eye in dioptres: the sphere is negative for every
	// short-sighted eye, the cylinder in the usual minus notation.
	"Sphäre", "Sph", "Sphere", "Zylinder", "Zyl.", "Cylinder", "Cyl",
	// Strain of the heart muscle in an ultrasound report: it shortens, so the
	// value is negative.
	"GLS", "Global Longitudinal Strain", "Longitudinalstrain",
}

// A lone dash or the word "minus" between such a name and its number, or a
// lone dash between the number and its unit, leaves the sign open: the row
// confirms neither reading, whatever else stands in between.
func TestNegativeNames_LoneDashConfirmsNeither(t *testing.T) {
	rows := []string{
		"NAME - 2 mmol/l",
		"NAME – 2 mmol/l",
		"NAME − 2 mmol/l",
		"NAME - 2mmol/l",
		"NAME mmol/l - 2",
		"NAME - mmol/l 2",
		"NAME H - 2 mmol/l",
		"NAME - H 2 mmol/l",
		"NAME: - 2 mmol/l",
		"NAME : - 2 mmol/l",
		"NAME - : 2 mmol/l",
		"NAME (-) 2 mmol/l",
		"NAME - 2 mmol/l -2 - +3",
		"NAME - 2 -2 - 3 mmol/l",
		"NAME - 2 mmol/l (-2 - 3)",
		"NAME - 2 mmol/l Ref. -2 - 3",
		"NAME ― 2 mmol/l",
		"NAME ─ 2 mmol/l",
		"NAME arteriell - 2 mmol/l",
		"NAME - arteriell 2 mmol/l",
		"NAME - arteriell - 2 mmol/l",
		"NAME - ca. 2 mmol/l",
		"NAME -ca. 2 mmol/l",
		"NAME - mEq/l 2 mmol/l",
		"NAME - mEq/l 2",
		"NAME -* 2 mmol/l",
		"NAME *- 2 mmol/l",
		"NAME /- 2 mmol/l",
		"NAME +/- 2 mmol/l",
		"NAME 60 min - 2 mmol/l",
		"NAME - 60 min 2 mmol/l",
		"NAME minus 2 mmol/l",
		"NAME Minus 2 mmol/l",
		"NAME: (minus) 2 mmol/l",
		"NAME arteriell minus ca. 2 mmol/l",
		"NAME 2 - mmol/l",
		"NAME 2 – mmol/l -2 - +3",
		"NAME 2 - H mmol/l",
		"NAME 2 H - mmol/l",
		"NAME - 2 mmol/l|NAME - 2 mmol/l",
		"NAME - 2 mmol/l|NAME 2 mmol/l",
		"NAME - 2 mmol/l|NAME -2 mmol/l",
	}
	for _, name := range negativeNames {
		t.Run(name, func(t *testing.T) {
			t.Parallel()
			for _, row := range rows {
				row = strings.ReplaceAll(row, "NAME", name)
				for _, value := range []string{"2", "-2", "+2"} {
					for _, unit := range []string{"mmol/l", ""} {
						if confirms(t, row, name, value, unit) {
							t.Errorf("{%s, %q, %q} confirmed in %q", name, value, unit, row)
						}
					}
				}
			}
		})
	}
}

// Everything that leaves no doubt about the sign confirms as for any other
// name, and a dash that is no minus stays what it is.
func TestNegativeNames_ClearSignConfirms(t *testing.T) {
	tests := []struct{ row, value, unit string }{
		{"NAME -2 mmol/l", "-2", "mmol/l"},
		{"NAME –2 mmol/l", "-2", "mmol/l"},
		{"NAME −2 mmol/l", "-2", "mmol/l"},
		{"NAME -2mmol/l", "-2", "mmol/l"},
		{"NAME mmol/l -2 -2 - 3", "-2", "mmol/l"},
		{"NAME H: -2 mmol/l", "-2", "mmol/l"},
		{"NAME -2 mmol/l -2 - +3", "-2", "mmol/l"},
		{"NAME - -2 mmol/l", "-2", "mmol/l"},
		{"NAME – −2 mmol/l", "-2", "mmol/l"},
		{"NAME - mmol/l -2", "-2", "mmol/l"},
		{"NAME +2 mmol/l", "+2", "mmol/l"},
		{"NAME - +2 mmol/l", "+2", "mmol/l"},
		{"NAME 2 mmol/l", "2", "mmol/l"},
		{"NAME 2 mmol/l -2 - 3", "2", "mmol/l"},
		{"NAME: 2 -2 - 3 mmol/l", "2", "mmol/l"},
		{"NAME 2 -2 - 3 mmol/l", "2", "mmol/l"},
		{"NAME 2 (-2 - 3) mmol/l", "2", "mmol/l"},
		{"NAME 2 mmol/l - ", "2", "mmol/l"},
		{"NAME 2 mmol/l - unauffällig", "2", "mmol/l"},
		{"NAME arteriell 2 mmol/l", "2", "mmol/l"},
		{"NAME ca. 2 mmol/l", "2", "mmol/l"},
		{"NAME ―2 mmol/l", "-2", "mmol/l"},
		{"NAME ─2 mmol/l", "-2", "mmol/l"},
		{"NAME arteriell -2 mmol/l", "-2", "mmol/l"},
		// The dash is the result, "no result" on many reports.
		{"NAME -", "-", ""},
		{"NAME - Ref. -2 - 3", "-", ""},
		{"NAME - 2 - 3 mmol/l", "-", ""},
		{"NAME – negativ", "–", ""},
	}
	for _, name := range negativeNames {
		t.Run(name, func(t *testing.T) {
			t.Parallel()
			for _, tt := range tests {
				row := strings.ReplaceAll(tt.row, "NAME", name)
				if !confirms(t, row, name, tt.value, tt.unit) {
					t.Errorf("{%s, %q, %q} not confirmed in %q", name, tt.value, tt.unit, row)
				}
			}
		})
	}
}

// Whether a name is one of them is read from the fact and from the row.
func TestNegativeNames_FactAndRow(t *testing.T) {
	tests := []struct {
		name              string
		rows              string
		fact, value, unit string
		want              bool
	}{
		{"the row names more", "T-Score LWS - 2,5", "T-Score", "2,5", "", false},
		{"the name stands before the fact's name", "T-Score LWS - 2,5", "LWS", "2,5", "", false},
		{"the name stands after the fact's name", "LWS T-Score - 2,5", "LWS", "2,5", "", false},
		{"the name is only in the fact", "LWS - 2,5", "LWS T-Score", "2,5", "", false},
		{"dash at the end of the name", "Basenüberschuss- 2 mmol/l", "Basenüberschuss", "2", "mmol/l", false},
		{"dash at the end of the next word", "Basenüberschuss arteriell- 2 mmol/l", "Basenüberschuss", "2", "mmol/l", false},
		{"another known unit after the dash, no unit read", "Basenüberschuss - mmol/l 2", "Basenüberschuss", "2", "", false},
		{"a clear row next to a doubtful one", "BE - 2 mmol/l|BE 3 mmol/l", "BE", "3", "mmol/l", false},
		{"dash between the row's name and the fact's name", "T-Score - LWS 2,5", "LWS", "2,5", "", false},
		{"the same, both words in the fact", "T-Score - LWS 2,5", "T-Score LWS", "2,5", "", false},
		{"dash before the name", "LWS - T-Score 2,5", "LWS T-Score", "2,5", "", true},
		{"dash before the name, the fact names the first word", "LWS - T-Score 2,5", "LWS", "2,5", "", true},
		{"dash before the first word of the row's name", "BGA - Basenüberschuss 2 mmol/l", "Basenüberschuss", "2", "mmol/l", true},
		{"dash at the start of the name", "BGA -Basenüberschuss 2 mmol/l", "Basenüberschuss", "2", "mmol/l", false},
		{"dash at the start of the row's name", "BGA -BE Mittel 2 mmol/l", "Mittel", "2", "mmol/l", true},
		{"dash between two results", "T-Score 1,2 - Z-Score 0,5", "Z-Score", "0,5", "", true},
		{"dash between a result and the next name", "Sph 1,50 - Zyl 0,75", "Sph", "1,50", "", true},
		{"another name after the result of such a name", "BE -2,0 mmol/l Kalium - 4,1 mmol/l", "Kalium", "4,1", "mmol/l", true},

		// Not one of these names: the dash only separates.
		{"LDL cholesterol", "LDL-Cholesterin - 104 mg/dl", "LDL-Cholesterin", "104", "mg/dl", true},
		{"LDL cholesterol, a minus nobody can tell", "LDL-Cholesterin - 104 mg/dl", "LDL-Cholesterin", "-104", "mg/dl", false},
		{"dash at the end of another name", "Kalium- 4,1 mmol/l", "Kalium", "4,1", "mmol/l", true},
		{"BE inside a word", "HBe-Antigen - 2 IU/l", "HBe-Antigen", "2", "IU/l", true},
		{"B and e as two words", "Hepatitis B e - 2 IU/l", "Hepatitis B e", "2", "IU/l", true},
		{"Zylinder inside a word", "Zylinderepithelien - 2", "Zylinderepithelien", "2", "", true},
		{"T and Wert inside words", "Gesamt-Wert - 2 mg/dl", "Gesamt-Wert", "2", "mg/dl", true},
		{"beb inside a word", "Bebauung - 2", "Bebauung", "2", "", true},
		{"beact inside a word", "Beacti - 2", "Beacti", "2", "", true},
		{"bevt inside a word", "BEVTX - 2", "BEVTX", "2", "", true},
		{"cbaseecf inside a word", "XcBaseEcf - 2", "XcBaseEcf", "2", "", true},
		{"sdscore inside a word", "HWSD-Score - 2", "HWSD-Score", "2", "", true},
		{"sphere inside words", "Atmosphere - 2", "Atmosphere", "2", "", true},
		{"sphere at the start of a word", "Spherezyten - 2", "Spherezyten", "2", "", true},
		{"cylinder inside a word", "Cylinderepithel - 2", "Cylinderepithel", "2", "", true},
		{"strain inside a word", "Longitudinalstraining - 2", "Longitudinalstraining", "2", "", true},
		{"typing error, not listed", "T-Skore - 2", "T-Skore", "2", "", true},
		{"word minus, another name", "Kalium minus 4,1 mmol/l", "Kalium", "4,1", "mmol/l", true},
		{"dash before the unit, another name", "Kalium 4,1 - mmol/l", "Kalium", "4,1", "mmol/l", true},
		{"dash before a word, another name", "Kalium - ca. 4,1 mmol/l", "Kalium", "4,1", "mmol/l", true},

		// Known limits: the row rule cannot see these.
		{"limit: the name stands in the row above", "Region T-Score|LWS - 2,5", "LWS", "2,5", "", true},
		{"limit: a year between the name and the number", "T-Score 2026 LWS - 2,5", "LWS", "2,5", "", true},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			if got := confirms(t, tt.rows, tt.fact, tt.value, tt.unit); got != tt.want {
				t.Errorf("{%s, %s} in %q: confirmed = %v, want %v", tt.fact, tt.value, tt.rows, got, tt.want)
			}
		})
	}
}

// In every layout of the survey a lone dash before the number changes
// nothing for the usual values.
func TestNegativeNames_SurveyRowsKeepTheDash(t *testing.T) {
	for _, l := range surveyLayouts {
		for i, r := range surveyRows {
			if isBound(r.value) {
				continue // the dash before a bound is the result
			}
			dashed := r
			dashed.value = "- " + r.value
			if d := surveyDocument(l.line(dashed)); len(d.findFactNameRow(surveyFact(i, r, r.value), false)) == 0 {
				t.Errorf("%s: %q does not confirm %s", l.name, l.line(dashed), r.value)
			}
		}
	}
}

// The other dash characters count as a dash for every name, like "–".
func TestNameRowRule_OtherDashes(t *testing.T) {
	for _, dash := range []string{"-", "–", "―", "─"} {
		for _, tt := range []struct {
			row, name, value, unit string
			want                   bool
		}{
			{"LDL-Cholesterin DASH 104 mg/dl", "LDL-Cholesterin", "104", "mg/dl", true},
			{"Eiweiß DASH negativ", "Eiweiß", "-", "", true},
			{"Eiweiß DASH negativ", "Eiweiß", "negativ", "", false},
			{"Glukose 70 DASH 100 mg/dl", "Glukose", "70", "mg/dl", false},
			{"Basenüberschuss DASH2 mmol/l", "Basenüberschuss", "-2", "mmol/l", true},
			{"Basenüberschuss DASH2 mmol/l", "Basenüberschuss", "2", "mmol/l", false},
		} {
			row := strings.ReplaceAll(tt.row, "DASH", dash)
			if got := confirms(t, row, tt.name, tt.value, tt.unit); got != tt.want {
				t.Errorf("{%s, %s} in %q: confirmed = %v, want %v", tt.name, tt.value, row, got, tt.want)
			}
		}
	}
}

// Two models that read the same number look at the same unclear dash: their
// agreement does not settle its sign, so the user is asked. Every other
// value the text recognition did not find is still confirmed by it.
func TestVerify_ModelsDoNotSettleTheSign(t *testing.T) {
	tests := []struct {
		name                    string
		rows, fact, value, unit string
		status, source          string
	}{
		{"number", "Basenüberschuss - 2 mmol/l", "Basenüberschuss", "2", "mmol/l", FieldUnconfirmed, ""},
		{"negative number", "Basenüberschuss - 2 mmol/l", "Basenüberschuss", "-2", "mmol/l", FieldUnconfirmed, ""},
		{"number with a plus", "Basenüberschuss - 2 mmol/l", "Basenüberschuss", "+2", "mmol/l", FieldUnconfirmed, ""},
		{"word minus", "Basenüberschuss minus 2 mmol/l", "Basenüberschuss", "-2", "mmol/l", FieldUnconfirmed, ""},
		{"dash before the unit", "Basenüberschuss 2 - mmol/l", "Basenüberschuss", "2", "mmol/l", FieldUnconfirmed, ""},
		{"the row names it", "T-Score LWS - 2,5", "LWS", "2,5", "", FieldUnconfirmed, ""},
		{"unit misread too", "Basenüberschuss - 2 mmoI/I", "Basenüberschuss", "2", "mmol/l", FieldUnconfirmed, ""},

		{"clear sign", "Basenüberschuss -2 mmol/l", "Basenüberschuss", "-2", "mmol/l", FieldConfirmed, SourceOCR},
		{"clear sign, read without it", "Basenüberschuss -2 mmol/l", "Basenüberschuss", "2", "mmol/l", FieldConfirmed, SourceModel},
		{"number misread by the text recognition", "Basenüberschuss - 7 mmol/l", "Basenüberschuss", "2", "mmol/l", FieldConfirmed, SourceModel},
		{"value missing in the text", "Basenüberschuss mmol/l", "Basenüberschuss", "2", "mmol/l", FieldConfirmed, SourceModel},
		{"name missing in the text", "Kalium 4,1 mmol/l", "Basenüberschuss", "-2", "mmol/l", FieldConfirmed, SourceModel},
		{"only the unit misread", "Basenüberschuss 2 rnrno/", "Basenüberschuss", "2", "mmol/l", FieldConfirmed, SourceModel},
		{"unit misread in a common way", "Basenüberschuss 2 mmoI/I", "Basenüberschuss", "2", "mmol/l", FieldConfirmed, SourceOCR},
		{"mark not read", "Basenüberschuss 2 H mmol/l", "Basenüberschuss", "2", "mmol/l", FieldConfirmed, SourceModel},
		{"ambiguous name", "Basenüberschuss - 2 mmol/l|Basenüberschuss 3 mmol/l", "Basenüberschuss", "3", "mmol/l", FieldConfirmed, SourceModel},
		{"another name, dash before the number", "Kalium - 4,1 mmol/l", "Kalium", "4,1", "mmol/l", FieldConfirmed, SourceOCR},
		{"another name, negative number", "Kalium - 4,1 mmol/l", "Kalium", "-4,1", "mmol/l", FieldConfirmed, SourceModel},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			e := Entry{File: File{MimeType: MimeJPEG}, Facts: []Fact{crossFact("f1", tt.fact, tt.value, tt.unit, "")}}
			e.Verification.CrossCheck = &CrossCheck{Model: "m", Agreed: []string{"facts.f1"}}
			e.Verification = Verify(e, probePages(tt.rows), checkTime)
			got := field(t, e.Verification, "facts.f1")
			if got.Status != tt.status || got.Source != tt.source {
				t.Errorf("%s from %q, want %s from %q", got.Status, got.Source, tt.status, tt.source)
			}
			var want []ReviewReason
			if tt.status == FieldUnconfirmed {
				want = []ReviewReason{{Reason: ReviewNotFound, Field: "facts.f1"}}
			}
			if reasons := ReviewReasons(e); !slices.Equal(reasons, want) {
				t.Errorf("review reasons %v, want %v", reasons, want)
			}
		})
	}
}

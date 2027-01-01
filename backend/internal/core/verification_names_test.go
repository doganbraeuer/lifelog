package core

import (
	"maps"
	"slices"
	"strings"
	"testing"
)

// Laboratories print the same value under many names. All of them know its units.
func TestUsualUnits_NamesAsPrinted(t *testing.T) {
	for _, c := range []struct {
		row, value, yes, no string
	}{
		{"SGPT 31 ul 10 - 50", "31", "U/l", "µU/l mU/l /µl"},
		{"GOT 37C 31 un", "31", "U/l", "/µl"},
		{"GPT (ALAT) 37 °C 31 un", "31", "U/l", "/µl"},
		{"Gamma GT (37°C) 31 un", "31", "U/l", "/µl"},
		{"Alkal. Phosphatase i. S. 71 ul", "71", "U/l", "µU/l"},
		{"Kreatinin im Serum 0,87 mg/di", "0,87", "mg/dl", "mg/l"},
		{"Ferritin, quantitativ (CLIA) 31 pg/l", "31", "µg/l", "ng/l"},
		{"Immunglobulin IgG 11,3 G/l", "11,3", "g/l", "G/l"},
		{"Leukocyten 6,8 g/l", "6,8", "G/l", "g/l"},
		{"THROM 245 g/l", "245", "G/l", "g/l"},
		{"SEGA 3,1 g/l", "3,1", "G/l", "g/l"},

		// A number of cells is no share of them.
		{"Neutrophile absolut 2,2 G/l", "2,2", "G/l", "g/l %"},
		{"abs. Lymphozyten 2,2 g/l", "2,2", "G/l", "g/l"},
		{"Lymphozyten 22 $", "22", "", "G/l"},

		// Another value: as without the table.
		{"Leukozyten im Urin 31 g/l", "31", "g/l G/l", "/µl"},
		{"Kalium im Vollblut 31 un", "31", "", "U/l mmol/l"},
		{"Albumin Kreatinin Quotient 31 G/l", "31", "g/l G/l", ""},
		{"GPT Ratio 31 un", "31", "", "U/l"},
		{"Serum 31 un", "31", "", "U/l"},
	} {
		for _, u := range strings.Fields(c.yes) {
			if !readingsConfirm(c.value, u, c.row) {
				t.Errorf("%q: %s %s is not confirmed", c.row, c.value, u)
			}
		}
		for _, u := range strings.Fields(c.no) {
			if readingsConfirm(c.value, u, c.row) {
				t.Errorf("%q: %s %s is confirmed", c.row, c.value, u)
			}
		}
	}
}

// "absolut" leaves the shares out, and what is no addition leaves no name.
func TestUsualUnits_Additions(t *testing.T) {
	rules := moduleRules["health"]
	units := func(name string) string {
		var all []string
		for _, u := range rules.usualFor(name) {
			all = append(all, u.spellings[0])
		}
		return strings.Join(all, " ")
	}
	for name, want := range map[string]string{
		"Neutrophile":             units("neutrophile"),
		"Neutrophile  im Serum":   units("neutrophile"),
		"Neutrophile absolut":     "G/l /µl",
		"Neutrophile (abs.)":      "G/l /µl",
		"abs. Neutrophile 37 °C":  "G/l /µl",
		"Hämatokrit absolut":      "",
		"Neutrophile im Urin":     "",
		"Neutrophile (Urin) 37C":  "",
		"Neutrophile-Index":       "",
		"Kalium Quotient":         "",
		"HbA1c nüchtern (HPLC)":   units("hba1c"),
		"im Serum":                "",
		"":                        "",
		"37C":                     "",
		"Hämoglobin im Vollblut ": "",
	} {
		if got := units(name); got != want {
			t.Errorf("%q: %q, want %q", name, got, want)
		}
	}
}

// Another module has additions of its own.
func TestUsualUnits_AdditionsOfAnotherModule(t *testing.T) {
	texts := maps.Clone(running)
	texts["running/area.json"] = strings.Replace(texts["running/area.json"], `"units":`, `"name_additions": [{ "words": ["bergauf"] }], "units":`, 1)
	texts["running/usual_units.json"] = `[{ "names": ["tempo"], "units": ["min/km"] }]`
	withCatalog(t, texts)
	for row, want := range map[string]bool{"Tempo bergauf 7,9 minkm": true, "Tempo bergab 7,9 minkm": false, "Tempo nüchtern 7,9 minkm": false} {
		if got := pageConfirms("running", "7,9", "min/km", scanned(row)); got != want {
			t.Errorf("%q: confirmed %v", row, got)
		}
	}
}

// The names that are for the check only do not change the charts.
func TestSeriesSynonyms_WithoutTheNamesOfTheCheck(t *testing.T) {
	for _, name := range []string{"SGOT", "SGPT", "Gamma GT", "Leukocyten", "Thrombocyten", "LEUCO", "THROM", "Serumeisen", "Vit. B12", "HDL - Cholesterin", "GOT 37C", "Kreatinin im Serum", "Neutrophile absolut"} {
		if s := seriesName(name); !strings.HasPrefix(s, "~") {
			t.Errorf("%q is drawn as %s", name, s)
		}
		if len(moduleRules["health"].usualFor(name)) == 0 {
			t.Errorf("%q has no usual units", name)
		}
	}
	if n := len(SeriesSynonyms); n != 30 || !slices.Contains(SeriesSynonyms["got"], "asat") {
		t.Errorf("%d values for the charts", n)
	}
}

package core

import (
	"errors"
	"slices"
	"testing"
)

func TestCheckModule(t *testing.T) {
	for value, want := range map[string]string{"": "health", "health": "health"} {
		got, err := CheckModule(value)
		if err != nil || got != want {
			t.Errorf("CheckModule(%q) = %q, %v", value, got, err)
		}
	}
	// Modules from the app that are not yet valid in the backend are errors.
	for _, value := range []string{"nutrition", "sport", "Health", " health", "gesundheit"} {
		if _, err := CheckModule(value); !errors.Is(err, ErrUnknownModule) {
			t.Errorf("CheckModule(%q): want ErrUnknownModule, got %v", value, err)
		}
	}
}

func TestTypes(t *testing.T) {
	if !TypeAllowed("health", "lab_report") {
		t.Error("lab_report must be allowed in health")
	}
	if TypeAllowed("health", "kochrezept") || TypeAllowed("sport", "prescription") {
		t.Error("unknown type or unknown module must not be allowed")
	}
	if len(AllowedTypes("sport")) != 0 {
		t.Error("unknown module must return an empty list of types")
	}

	// AllowedTypes returns a copy; the catalog stays unchanged.
	types := AllowedTypes("health")
	types[0] = "broken"
	if TypeAllowed("health", "broken") {
		t.Error("catalog was changed through the returned list")
	}

	if got := Modules(); !slices.Equal(got, []string{"health"}) {
		t.Errorf("Modules() = %v", got)
	}
}

func TestTypeName_EveryTypeHasAName(t *testing.T) {
	for _, module := range Modules() {
		for _, typ := range AllowedTypes(module) {
			if name := TypeName(module, typ, LanguageGerman); name == typ || name == "" {
				t.Errorf("type %s in %s has no display name", typ, module)
			}
		}
	}
	if TypeName("health", "lab_report", "de") != "Laborbefund" || TypeName("health", "lab_report", "en") != "Lab report" || TypeName("health", "lab_report", "fr") != "Lab report" {
		t.Error("lab_report must be called Laborbefund, as in the app")
	}
	if TypeName("health", "x_ray", "de") != "x_ray" {
		t.Error("unknown types keep their code")
	}
}

// The filter of the timeline: one type or several, only those that are offered.
func TestParseTypes(t *testing.T) {
	for _, c := range []struct {
		value   string
		want    []string
		unknown string
		ok      bool
	}{
		{"", nil, "", true},
		{"lab_report", []string{"lab_report"}, "", true},
		{"prescription,lab_report", []string{"prescription", "lab_report"}, "", true},
		{"kochrezept", nil, "kochrezept", false},
		{"lab_report,kochrezept", nil, "kochrezept", false},
		{"infusion", nil, "infusion", false}, // in the catalog, but not switched on
		{"Lab_report", nil, "Lab_report", false},
		{"lab_report, prescription", nil, " prescription", false},
		{"lab_report,", nil, "", false},
		{",", nil, "", false},
	} {
		types, unknown, ok := ParseTypes("health", c.value)
		if !slices.Equal(types, c.want) || unknown != c.unknown || ok != c.ok {
			t.Errorf("%q: %q, %q, %v; want %q, %q, %v", c.value, types, unknown, ok, c.want, c.unknown, c.ok)
		}
	}
}

func TestOfTypes(t *testing.T) {
	entries := func() []EntrySummary {
		return []EntrySummary{
			{ID: "a", Type: "lab_report", Status: EntryReady},
			{ID: "b", Type: "prescription"}, // stored before the status existed
			{ID: "c", Status: EntryProcessing},
			{ID: "d", Type: "lab_report", Status: EntryProcessing}, // is read again
			{ID: "e", Status: EntryFailed},
			{ID: "f", Type: "infusion", Status: EntryReady}, // its kind was switched off
		}
	}
	for _, c := range []struct {
		types []string
		want  string
	}{
		{nil, "abcdef"},
		{[]string{"lab_report"}, "a"},
		{[]string{"lab_report", "prescription"}, "ab"},
		{[]string{"other"}, ""},
	} {
		got := ""
		for _, e := range OfTypes(entries(), c.types) {
			got += e.ID
		}
		if got != c.want {
			t.Errorf("%q: %q, want %q", c.types, got, c.want)
		}
	}
}

// What a person can choose: every context with a name, and a copy of it.
func TestContexts(t *testing.T) {
	var ids []string
	for _, c := range Contexts("health") {
		ids = append(ids, c.ID)
		c.Name["de"] = "broken"
	}
	if want := []string{"blood", "urine", "other"}; !slices.Equal(ids, want) {
		t.Errorf("contexts %q, want %q", ids, want)
	}
	if name := Contexts("health")[0].Name["de"]; name != "Blut" {
		t.Errorf("name %q: the catalog was changed through the returned list", name)
	}
	if got := Contexts("sport"); len(got) != 0 {
		t.Errorf("contexts of an unknown module: %v", got)
	}
}

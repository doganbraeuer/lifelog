package core

import (
	"encoding/json"
	"io/fs"
	"maps"
	"strings"
	"testing"
	"testing/fstest"
)

// running is a module that exists only in tests: these three files are all it
// needs. The kind "plan" is switched off.
var running = map[string]string{
	"running/area.json": `{
  "id": "running",
  "kinds": ["log", "plan", "other"],
  "contexts": [
    { "id": "training", "name": { "de": "Training", "en": "Training" }, "hint": "an ordinary run" },
    { "id": "race", "name": { "de": "Wettkampf", "en": "Race" }, "hint": "a run against others", "label": "Wettkampf",
      "named": true, "words": ["startnummer"], "except": ["startnummernband"] },
    { "id": "none", "hint": "the document does not say" }
  ],
  "check_settings": {
    "unit_groups": [["min/km", "/km"]],
    "units": ["km", "km/h"],
    "reference_labels": ["ziel"]
  }
}`,
	"running/log.json": `{
  "id": "log",
  "name": { "de": "Lauftagebuch", "en": "Running log" },
  "icon": "run",
  "recognize": "one or more runs with distance and time",
  "fields": [
    { "id": "route", "name": { "de": "Strecke", "en": "Route" }, "type": "text", "find": "where the person ran" },
    { "id": "distance", "name": { "de": "Distanz", "en": "Distance" }, "type": "number", "find": "how far",
      "units": ["km"], "chart": { "name_from": "route" } }
  ],
  "check": "value",
  "on": true
}`,
	"running/plan.json": `{
  "id": "plan",
  "name": { "de": "Trainingsplan", "en": "Training plan" },
  "icon": "plan",
  "recognize": "runs that are planned",
  "fields": [
    { "id": "distance", "name": { "de": "Distanz", "en": "Distance" }, "type": "number", "find": "how far", "units": ["km"] }
  ],
  "check": "table",
  "no_chart": true,
  "on": false
}`,
	"running/other.json": `{
  "id": "other", "name": { "de": "Sonstiges", "en": "Other" }, "icon": "file", "recognize": "",
  "fields": [], "check": "value", "on": true
}`,
}

func filesOf(texts map[string]string) fs.FS {
	files := fstest.MapFS{}
	for name, text := range texts {
		files[name] = &fstest.MapFile{Data: []byte(text)}
	}
	return files
}

// withCatalog adds the modules of the files for one test.
func withCatalog(t *testing.T, texts map[string]string) {
	t.Helper()
	c, err := loadCatalog(filesOf(texts))
	if err != nil {
		t.Fatal(err)
	}
	for module, a := range c {
		catalog[module] = a
		t.Cleanup(func() { delete(catalog, module); delete(moduleRules, module) })
	}
	maps.Copy(moduleRules, c.checkRules())
}

// A mistake in a definition stops the program at the start and every test, so
// the message has to say where it is.
func TestLoadCatalog_BrokenFile(t *testing.T) {
	const area, log, plan, other = "running/area.json", "running/log.json", "running/plan.json", "running/other.json"
	for _, c := range []struct{ name, file, old, new, want string }{
		{"unknown key", log, `"find": "how far"`, `"fnd": "how far"`, `running/log.json: json: unknown field "fnd"`},
		{"unknown key of a context", area, `"except"`, `"without"`, `running/area.json: json: unknown field "without"`},
		{"comma missing", log, `"icon": "run",`, `"icon": "run"`, `running/log.json, line 5: invalid character '"'`},
		{"text for a list", log, `["km"]`, `"km"`, `running/log.json, line 9: json: cannot unmarshal string`},
		{"file cut off", log, running[log][100:], ``, `running/log.json: unexpected EOF`},
		{"two definitions in one file", other, "\n}", "\n}\n{}", `running/other.json, line 5: more text after the definition`},
		{"ID unlike the file name", log, `"id": "log"`, `"id": "diary"`, `running/log.json: id "diary" in the file of "log"`},
		{"ID unlike the folder", area, `"id": "running"`, `"id": "sport"`, `running/area.json: id "sport" in the folder "running"`},
		{"name missing", log, `"name": { "de": "Lauftagebuch", "en": "Running log" },`, ``, `running/log.json: name missing in "de"`},
		{"name missing in one language", log, `, "en": "Running log"`, ``, `running/log.json: name missing in "en"`},
		{"icon missing", log, `"icon": "run",`, ``, `running/log.json: icon missing`},
		{"recognize missing", log, `"recognize": "one or more runs with distance and time",`, ``, `running/log.json: recognize missing`},
		{"unknown check", log, `"check": "value"`, `"check": "row"`, `running/log.json: check "row"`},
		{"field without find", log, `, "find": "where the person ran"`, ``, `running/log.json: field "route": find missing`},
		{"field without a name", log, `"name": { "de": "Strecke", "en": "Route" }, `, ``, `running/log.json: field "route": name missing in "de"`},
		{"field of an unknown type", log, `"type": "text"`, `"type": "string"`, `running/log.json: field "route": type "string"`},
		{"field twice", log, `"id": "route"`, `"id": "distance"`, `running/log.json: field "distance" twice`},
		{"field with another type in another kind", plan, `"type": "number"`, `"type": "text"`, `running/plan.json: field "distance": type differs from the one in another kind`},
		{"field with another find in another kind", plan, `"how far"`, `"the kilometres"`, `running/plan.json: field "distance": find differs from the one in another kind`},
		{"field with another name in another kind", plan, `"de": "Distanz"`, `"de": "Strecke"`, `running/plan.json: field "distance": name differs from the one in another kind`},
		{"field with another unit in another kind", plan, `["km"]`, `["m"]`, `running/plan.json: field "distance": units differs from the one in another kind`},
		{"name_from without that field", log, `"name_from": "route"`, `"name_from": "place"`, `running/log.json: field "distance": name_from "place"`},
		{"context without a name", area, `"name": { "de": "Training", "en": "Training" }, `, ``, `running/area.json: context "training": name missing in "de"`},
		{"context without a hint", area, `, "hint": "an ordinary run"`, ``, `running/area.json: context "training": hint missing`},
		{"context twice", area, `"id": "training"`, `"id": "race"`, `running/area.json: context "race" twice`},
		{"none with a name", area, `"id": "none"`, `"id": "none", "name": { "de": "keins", "en": "none" }`, `running/area.json: context "none": has no name`},
		{"named without words", area, `"words": ["startnummer"], `, ``, `running/area.json: context "race": named without words`},
		{"word in upper case", area, `["startnummer"]`, `["Startnummer"]`, `running/area.json: context "race": word "Startnummer"`},
		{"unknown key of the check", area, `"unit_groups"`, `"groups"`, `running/area.json: json: unknown field "groups"`},
		{"unit group with one spelling", area, `["min/km", "/km"]`, `["min/km"]`, `running/area.json: check_settings: unit_groups: ["min/km"]`},
		{"reference label that never matches", area, `["ziel"]`, `["Ziel:"]`, `running/area.json: check_settings: reference_labels: "Ziel:", want "ziel"`},
		{"file not in the list", "running/race.json", ``, running[log], `running/race.json: not in the list of kinds`},
		{"another file in the folder", "running/plan.txt", ``, `later`, `running/plan.txt: not in the list of kinds`},
		{"listed file missing", area, `"plan"`, `"diary"`, `running/diary.json`},
		{"kind twice in the list", area, `"plan"`, `"log"`, `running/area.json: kinds: "log" twice`},
		{"no kind at all", area, `["log", "plan", "other"]`, `[]`, `running/area.json: no kinds`},
		{`no "other"`, area, `, "other"`, ``, `running/area.json: kinds: no "other"`},
		{`"other" switched off`, other, `"on": true`, `"on": false`, `running/other.json: must be on`},
		{"folder without area.json", "sport/other.json", ``, running[other], `sport/area.json`},
	} {
		texts := maps.Clone(running)
		if c.old != "" && strings.Count(texts[c.file], c.old) != 1 {
			t.Fatalf("%s: %q is not once in %s", c.name, c.old, c.file)
		}
		texts[c.file] = strings.Replace(texts[c.file], c.old, c.new, 1)
		if _, err := loadCatalog(filesOf(texts)); err == nil || !strings.Contains(err.Error(), c.want) {
			t.Errorf("%s: got %v, want %q", c.name, err, c.want)
		}
	}
	if _, err := loadCatalog(filesOf(running)); err != nil {
		t.Errorf("the files without a mistake: %v", err)
	}
}

// The same for the table of usual units, which a module may have.
func TestLoadCatalog_BrokenUsualUnits(t *testing.T) {
	const good = `{ "id": "pace", "names": ["tempo", "pace"], "units": ["min/km"] }`
	load := func(table string) error {
		texts := maps.Clone(running)
		texts["running/usual_units.json"] = table
		_, err := loadCatalog(filesOf(texts))
		return err
	}
	for _, c := range []struct{ name, table, want string }{
		{"unknown key", `[{ "names": ["tempo"], "unit": ["min/km"] }]`, `json: unknown field "unit"`},
		{"no name", `[{ "names": [], "units": ["min/km"] }]`, `no name`},
		{"name that is never looked up", `[{ "names": ["Tempo"], "units": ["min/km"] }]`, `name "Tempo", want "tempo"`},
		{"name twice", `[` + good + `, { "names": ["pace"], "units": ["km/h"] }]`, `name "pace" twice`},
		{"id twice", `[` + good + `, { "id": "pace", "names": ["zeit"], "units": ["km/h"] }]`, `id "pace" twice`},
		{"id with a space", `[{ "id": "my pace", "names": ["tempo"] }]`, `id: only a-z`},
		{"neither id nor units", `[{ "names": ["tempo"] }]`, `neither id nor units`},
		{"unit twice", `[{ "names": ["tempo"], "units": ["km/h", "km/h"] }]`, `unit "km/h"`},
	} {
		err := load(c.table)
		if err == nil || !strings.HasPrefix(err.Error(), "running/usual_units.json: ") || !strings.Contains(err.Error(), c.want) {
			t.Errorf("%s: got %v, want %q", c.name, err, c.want)
		}
	}
	if err := load(`[` + good + `, { "names": ["zeit"], "units": ["km/h"] }, { "id": "steps", "names": ["schritte"] }]`); err != nil {
		t.Errorf("the table without a mistake: %v", err)
	}
	// Without check_settings no value is looked up by a unit.
	texts := maps.Clone(running)
	texts["running/area.json"] = `{ "id": "running", "kinds": ["log", "plan", "other"] }`
	texts["running/usual_units.json"] = `[` + good + `]`
	if _, err := loadCatalog(filesOf(texts)); err == nil || !strings.Contains(err.Error(), "area.json has no check_settings") {
		t.Errorf("a table without check_settings: %v", err)
	}
}

// Every module names its fields for itself: "distance" of another one may be
// something else.
func TestLoadCatalog_FieldsOfAnotherModule(t *testing.T) {
	texts := maps.Clone(running)
	texts["travel/area.json"] = `{ "id": "travel", "kinds": ["other"] }`
	texts["travel/other.json"] = strings.Replace(running["running/other.json"], `"fields": []`,
		`"fields": [{ "id": "distance", "name": { "de": "Entfernung", "en": "Distance" }, "type": "text", "find": "from where to where" }]`, 1)
	c, err := loadCatalog(filesOf(texts))
	if err != nil {
		t.Fatal(err)
	}
	if f, ok := c["travel"].kinds[0].FieldOf("distance"); !ok || f.Type != "text" {
		t.Errorf("distance of travel: %+v", f)
	}
}

// Requests read the catalog at the same time, so nothing a caller does to what
// it got may reach it.
func TestCatalog_GivesCopies(t *testing.T) {
	withCatalog(t, running)
	state := func() string {
		all := map[string]any{}
		for module, a := range catalog {
			all[module] = []any{a.Order, a.Contexts, a.Check, a.kinds}
		}
		text, err := json.Marshal(all)
		if err != nil {
			t.Fatal(err)
		}
		return string(text)
	}
	before := state()
	change := func(k Kind) {
		k.Name["de"] = "changed"
		for i := range k.Fields {
			f := &k.Fields[i]
			f.Name["de"] = "changed"
			if len(f.Units) > 0 {
				f.Units[0] = "changed"
			}
			if f.Chart != nil {
				f.Chart.NameFrom = "changed"
			}
			f.ID = "changed"
		}
	}
	for _, module := range Modules() {
		AllowedTypes(module)[0] = "changed"
		rules := RulesFor(module)
		rules.Types[0] = "changed"
		for _, k := range append(Kinds(module), rules.Kinds...) {
			change(k)
		}
		for i := range rules.Contexts {
			c := &rules.Contexts[i]
			for _, words := range [][]string{c.Words, c.Except} {
				if len(words) > 0 {
					words[0] = "changed"
				}
			}
			if c.Name != nil {
				c.Name["de"] = "changed"
			}
			c.ID = "changed"
		}
	}
	k, _ := KindOf("running", "log")
	change(k)
	if after := state(); after != before {
		t.Errorf("the catalog changed\n%s\nwas\n%s", after, before)
	}
}

// What the definitions say about drawing.
func TestCatalog_Chart(t *testing.T) {
	withCatalog(t, running)
	log, _ := KindOf("running", "log")
	plan, _ := KindOf("running", "plan")
	distance, ok := log.FieldOf("distance")
	if !ok || distance.Chart == nil || distance.Chart.NameFrom != "route" {
		t.Errorf("distance: %+v", distance)
	}
	if route, ok := log.FieldOf("route"); !ok || route.Chart != nil {
		t.Errorf("route: %+v", route)
	}
	if _, ok := log.FieldOf("weather"); ok {
		t.Error("a field nobody defined")
	}
	if log.NoChart || !plan.NoChart {
		t.Errorf("no_chart: log %v, plan %v", log.NoChart, plan.NoChart)
	}
}

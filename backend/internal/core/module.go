package core

import (
	"errors"
	"slices"
	"sort"
	"strings"
	"unicode"
)

// DefaultModule applies when a request names no module.
const DefaultModule = "health"

// moduleTypes is the module catalog: which modules exist and which types are
// allowed within each module. A type is only valid in its module, so another
// module may use the same type code with a different meaning (e.g. "other").
//
// Further modules (nutrition, recipes, sport) are added once their types are
// defined (docs/API.md, section "Modules").
var moduleTypes = map[string][]string{
	"health": {"doctor_letter", "lab_report", "prescription", "other"},
}

// typeNames are the display names of the types per language, exactly as
// the app shows them (app/lib/l10n/app_de.arb and app_en.arb, keys
// type…). The answer prompt uses them, so that answers name a document
// the same way as the app ("Laborbefund", not "Laborbericht").
var typeNames = map[string]map[string]map[string]string{
	LanguageGerman: {
		"health": {
			"doctor_letter": "Arztbrief",
			"lab_report":    "Laborbefund",
			"prescription":  "Rezept",
			"other":         "Sonstiges",
		},
	},
	LanguageEnglish: {
		"health": {
			"doctor_letter": "Doctor's letter",
			"lab_report":    "Lab report",
			"prescription":  "Prescription",
			"other":         "Other",
		},
	},
}

// TypeName returns the display name of a type in its module, in the
// language. A language without names gets the English name. For an unknown
// type it returns the code itself, so nothing is lost.
func TypeName(module, typ, lang string) string {
	names, ok := typeNames[lang]
	if !ok {
		names = typeNames[LanguageEnglish]
	}
	if name, ok := names[module][typ]; ok {
		return name
	}
	return typ
}

// ErrUnknownModule: the value is not a known module.
var ErrUnknownModule = errors.New("unknown module")

// CheckModule returns the module for a request. An empty value gives the
// default module. Case matters: "Health" is unknown.
func CheckModule(value string) (string, error) {
	if value == "" {
		return DefaultModule, nil
	}
	if _, ok := moduleTypes[value]; !ok {
		return "", ErrUnknownModule
	}
	return value, nil
}

// AllowedTypes returns the types of a module (a copy, so nobody changes the
// catalog). For an unknown module the result is empty.
func AllowedTypes(module string) []string {
	return slices.Clone(moduleTypes[module])
}

// Context is one answer to the question what a value refers to: blood or
// urine, per 100 g or per portion. Values with the same name and unit but
// another context are not the same measurement.
type Context struct {
	ID    string
	Hint  string   // explains the ID to the reading model, in English
	Label string   // stands behind the name ("Kreatinin (Urin)"); "" leaves the name as printed
	Words []string // lower case; a name with one of these words says it already
	// Named: the answer counts only if the document has one of Words, also
	// inside a longer one ("Stuhlprobe"), but not in one of Except
	// ("Stuhlgang").
	Named  bool
	Except []string
}

// inText: does the text have one of Words outside Except?
func (c Context) inText(text string) bool {
	text = strings.ToLower(text)
	for _, w := range c.Except {
		text = strings.ReplaceAll(text, w, " ")
	}
	return slices.ContainsFunc(c.Words, func(w string) bool { return strings.Contains(text, w) })
}

// moduleContexts: the contexts of a module. For a module without an entry the
// model is not asked, and the names stay as printed.
var moduleContexts = map[string][]Context{
	"health": {
		{ID: "blood", Hint: "blood, serum or plasma"},
		{ID: "urine", Hint: "urine, also a urine test strip", Label: "Urin",
			Words: []string{"urin", "harn", "urine", "spontanurin", "spontanharn", "sammelurin", "sammelharn", "morgenurin", "morgenharn"}},
		// Named: the model also said "other" for a blood pressure in a letter.
		// Left out of Words because ordinary letters have them: "Haar"
		// (Haarausfall), "Schweiß" (Nachtschweiß), "Fruchtwasser", "semen"
		// (reimbursement, Glukosemenge).
		{ID: "other", Hint: "any other specimen", Label: "anderes Material", Named: true,
			Words: []string{"stuhl", "fäzes", "liquor", "speichel", "sputum", "punktat", "abstrich", "ejakulat", "sperma",
				"stool", "faeces", "feces", "csf", "saliva", "swab", "sperm"},
			Except: []string{"stuhlgang", "rollstuhl", "liquorräume", "speicheldrüse", "salivary gland"}},
		{ID: "none", Hint: "the document does not say, or it is no laboratory value"},
	},
}

// checkSettings is what the comparison with the original (Verify) knows about
// the values of a module. The rules themselves know no unit and no word of a
// module.
type checkSettings struct {
	// UnitGroups: spellings that mean the same unit. Compared in normalized
	// form (normalizeKey): case does not count, and NFKC turns the micro sign
	// into µ (Greek mu) and "10⁹" into "109".
	UnitGroups [][]string
	// Units: further common units. A unit of this list stands for itself, also
	// if only its case tells it from a spelling of a group ("g/l", grams, from
	// "G/l").
	Units []string
	// Doubtful: spellings that do not count for a unit with this ending,
	// although they are in its group, because the page can mean something else
	// by them.
	Doubtful map[string][]string
	// Misreadings: spellings that are also what the OCR makes of another unit. On
	// a scan they count only for a value that has this very unit.
	Misreadings []string
	// OftenNegative: names whose values are regularly negative. A lone dash
	// next to their number can be a minus (signOpen), for every other name it
	// only separates. Compared by checkRules.oftenNegative.
	OftenNegative []string
	// ReferenceLabels: after these words a row holds the reference, not the
	// result. Normalized, so "Ref." is "ref".
	ReferenceLabels []string
}

// moduleChecks: the settings of a module for the comparison with the original.
// For a module without an entry only the units of the entry's own values
// count, each in its own spelling (rulesFor).
var moduleChecks = map[string]checkSettings{
	"health": {
		UnitGroups: [][]string{
			{"µg/dl", "ug/dl", "mcg/dl"},
			{"µg/l", "ug/l", "mcg/l", "ng/ml"},
			{"ng/l", "pg/ml"},
			{"G/l", "x10^9/l", "10^9/l", "x10⁹/l", "10⁹/l", "/nl", "Gpt/l",
				"10^3/µl", "10³/µl", "x10^3/µl", "x10³/µl", "Tsd/µl", "Tsd./µl", "K/µl"},
			{"T/l", "x10^12/l", "10^12/l", "x10¹²/l", "10¹²/l", "/pl", "Tpt/l",
				"10^6/µl", "10⁶/µl", "x10^6/µl", "x10⁶/µl", "Mio/µl", "Mio./µl"},
			{"mU/l", "mIU/l", "µIU/ml", "uIU/ml", "µU/ml", "uU/ml"},
			{"U/l", "IU/l", "IE/l"},
			{"fl", "µm³", "µm^3"},
		},
		Units: []string{
			"%", "g/dl", "mg/dl", "mg/l", "g/l", "mmol/l", "µmol/l", "nmol/l", "pmol/l",
			"mmol/mol", "pg", "ng/dl", "ml/min", "ml/min/1,73m²", "mval/l", "mosm/kg",
		},
		// "g/l" can be grams, and "/nl" or "/pl" is also what the OCR makes of
		// "/µl". The other way round "3042 /nl" on a scan are no 3042 G/l.
		Doubtful:    map[string][]string{"/µl": {"G/l", "/nl", "/pl"}},
		Misreadings: []string{"/nl", "/pl"},
		// Known limits, the number is then confirmed without its sign: the name
		// stands only in the header row above ("T-Score" over "LWS - 2,5"). A
		// year or another number stands between the name and the value ("T-Score
		// 2026 LWS - 2,5" for "LWS"). The text recognition drops the dash.
		OftenNegative: []string{
			// Base excess of a blood gas analysis, reference about -2 to +3:
			// negative in every metabolic acidosis. The short forms as analyzers
			// print them (standard, actual, in blood, in vitro, in the
			// extracellular fluid, a trailing c for calculated).
			"Basenüberschuss", "Basenexzess", "Basenexcess", "Basenabweichung", "Base Excess",
			"BE", "BEecf", "BEb", "BEact", "BEvt", "SBE", "SBEc", "ABE", "ABEc", "cBase", "cBaseEcf",
			// Deviation from a mean in standard deviations: about half of all
			// values are negative, and a low bone density always is.
			"T-Score", "Z-Score", "T-Wert", "Z-Wert", "SDS", "SD-Score",
			// Refraction of the eye in dioptres: the sphere is negative for every
			// short-sighted eye, the cylinder in the usual minus notation.
			"Sphäre", "Sphere", "Sph", "Zylinder", "Zyl", "Cylinder", "Cyl",
			// Strain of the heart muscle in an ultrasound report: it shortens, so
			// the value is negative.
			"GLS", "Strain", "Longitudinalstrain",
		},
		ReferenceLabels: []string{"ref", "referenz", "referenzbereich", "norm", "normbereich"},
	},
}

// ReadRules is what a reading model has to know about a module.
type ReadRules struct {
	Types    []string  // the allowed types
	Contexts []Context // empty: the module has none
}

// RulesFor returns the read rules of a module.
func RulesFor(module string) ReadRules {
	return ReadRules{Types: AllowedTypes(module), Contexts: slices.Clone(moduleContexts[module])}
}

// inContext returns the name and the context to store for a value the model
// read. The label of the context goes behind the name, unless a word of the
// name says it already ("Kreatinin im Harn"; "Harnstoff" does not). So
// everything that goes by the name keeps such values apart: the charts, the
// comparison of two models, the lists in the app. An answer that is not in the
// list of the module counts as none given, and so does one that the text of the
// document has to name and does not.
func inContext(module, name, id, text string) (string, string) {
	i := slices.IndexFunc(moduleContexts[module], func(c Context) bool { return c.ID == id })
	if i < 0 {
		return name, ""
	}
	c := moduleContexts[module][i]
	if c.Named && !c.inText(text) {
		return name, ""
	}
	words := strings.FieldsFunc(strings.ToLower(name), func(r rune) bool { return !unicode.IsLetter(r) })
	if c.Label == "" || slices.ContainsFunc(words, func(w string) bool { return slices.Contains(c.Words, w) }) {
		return name, id
	}
	return name + " (" + c.Label + ")", id
}

// TypeAllowed checks whether typ exists in the module.
func TypeAllowed(module, typ string) bool {
	return slices.Contains(moduleTypes[module], typ)
}

// Modules returns all known modules, sorted alphabetically.
func Modules() []string {
	m := make([]string, 0, len(moduleTypes))
	for name := range moduleTypes {
		m = append(m, name)
	}
	sort.Strings(m)
	return m
}

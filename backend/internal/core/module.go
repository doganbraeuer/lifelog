package core

import (
	"errors"
	"maps"
	"slices"
	"strings"
	"unicode"
)

// DefaultModule applies when a request names no module.
const DefaultModule = "health"

// TypeName returns the display name of a type in its module, in the
// language, also of one that is switched off. The answer prompt uses it, so
// that answers name a document the same way as the app ("Laborbefund", not
// "Laborbericht"). A language without names gets the English name. For an
// unknown type it returns the code itself, so nothing is lost.
func TypeName(module, typ, lang string) string {
	k := kindOf(module, typ)
	if k == nil {
		return typ
	}
	return NameIn(k.Name, lang)
}

// NameIn returns a name of the catalog in the language. A language without
// names gets the English one.
func NameIn(name map[string]string, lang string) string {
	if n := name[lang]; n != "" {
		return n
	}
	return name[LanguageEnglish]
}

// ErrUnknownModule: the value is not a known module.
var ErrUnknownModule = errors.New("unknown module")

// CheckModule returns the module for a request. An empty value gives the
// default module. Case matters: "Health" is unknown.
func CheckModule(value string) (string, error) {
	if value == "" {
		return DefaultModule, nil
	}
	if catalog[value] == nil {
		return "", ErrUnknownModule
	}
	return value, nil
}

// AllowedTypes returns the types of a module that are switched on, in the order
// for display. For an unknown module the result is empty.
func AllowedTypes(module string) []string {
	var types []string
	for _, k := range Kinds(module) {
		types = append(types, k.ID)
	}
	return types
}

// ParseTypes reads the query parameter "type": one type, or several with commas
// between them. Empty gives nil, no filter. ok is false if one of them is not in
// the module or not switched on; unknown is this one, not the whole list.
func ParseTypes(module, value string) (types []string, unknown string, ok bool) {
	if value == "" {
		return nil, "", true
	}
	types = strings.Split(value, ",")
	for _, typ := range types {
		if !TypeAllowed(module, typ) {
			return nil, typ, false
		}
	}
	return types, "", true
}

// OfTypes returns the entries that have one of the types. An entry that is not
// read yet has none, so it is left out. Without types every entry stays.
func OfTypes(entries []EntrySummary, types []string) []EntrySummary {
	if len(types) == 0 {
		return entries
	}
	return slices.DeleteFunc(entries, func(e EntrySummary) bool {
		return StatusOrReady(e.Status) != EntryReady || !slices.Contains(types, e.Type)
	})
}

// Context is one answer to the question what a value refers to: blood or
// urine, per 100 g or per portion. Values with the same name and unit but
// another context are not the same measurement.
type Context struct {
	ID    string            `json:"id"`
	Name  map[string]string `json:"name"`  // per language, for choosing one; contextNone has none
	Hint  string            `json:"hint"`  // explains the ID to the reading model, in English
	Label string            `json:"label"` // stands behind the name ("Kreatinin (Urin)"), in every language the same; "" leaves the name as printed
	Words []string          `json:"words"` // lower case; a name with one of these words says it already
	// Named: the answer counts only if the document has one of Words, also
	// inside a longer one ("Stuhlprobe"), but not in one of Except
	// ("Stuhlgang").
	Named  bool     `json:"named"`
	Except []string `json:"except"`
	// Titles: lower case; further words that say it in the title above the rows of a
	// document ("Harnstatus"), only for the check (inPart)
	Titles []string `json:"titles"`
}

func (c Context) clone() Context {
	c.Name = maps.Clone(c.Name)
	c.Words, c.Except, c.Titles = slices.Clone(c.Words), slices.Clone(c.Except), slices.Clone(c.Titles)
	return c
}

// inText: does the text have one of Words outside Except?
func (c Context) inText(text string) bool {
	text = strings.ToLower(text)
	for _, w := range c.Except {
		text = strings.ReplaceAll(text, w, " ")
	}
	return slices.ContainsFunc(c.Words, func(w string) bool { return strings.Contains(text, w) })
}

// checkSettings is what the comparison with the original (Verify) knows about
// the values of a module ("check_settings" in its area.json). The rules
// themselves know no unit and no word of a module.
type checkSettings struct {
	// UnitGroups: spellings that mean the same unit. Compared in normalized
	// form (normalizeKey): case does not count, and NFKC turns the micro sign
	// into µ (Greek mu) and "10⁹" into "109".
	UnitGroups [][]string `json:"unit_groups"`
	// Units: further common units. A unit of this list stands for itself, also
	// if only its case tells it from a spelling of a group ("g/l", grams, from
	// "G/l").
	Units []string `json:"units"`
	// Doubtful: spellings that do not count for a unit with this ending,
	// although they are in its group, because the page can mean something else
	// by them: for "10^3/µl" not "G/l", which can be grams per litre, and not
	// "/nl" or "/pl", which is also what the OCR makes of "/µl".
	Doubtful map[string][]string `json:"doubtful"`
	// Misreadings: spellings that are also what the OCR makes of another unit. On
	// a scan they count only for a value that has this very unit: "3042 /nl"
	// there is rather "/µl" and no 3042 G/l.
	Misreadings []string `json:"misreadings"`
	// OftenNegative: names whose values are regularly negative. A lone dash
	// next to their number can be a minus (signOpen), for every other name it
	// only separates. Compared by checkRules.oftenNegative.
	//
	// Known limits, the number is then confirmed without its sign: the name
	// stands only in the header row above ("T-Score" over "LWS - 2,5"). A year
	// or another number stands between the name and the value ("T-Score 2026
	// LWS - 2,5" for "LWS"). The text recognition drops the dash.
	OftenNegative []string `json:"often_negative"`
	// ReferenceLabels: after these words a row holds the reference, not the
	// result. Normalized, so "Ref." is "ref".
	ReferenceLabels []string `json:"reference_labels"`
	// NameAdditions: words a document prints before or behind the name of a value that
	// do not make another value of it: how or in what it was measured. A name with them
	// has the usual units of the name without them (usualFor).
	NameAdditions []nameAddition `json:"name_additions"`
}

// nameAddition: words as in usualValue.Names, they also count in brackets.
type nameAddition struct {
	Words []string `json:"words"`
	// Without: usual units the value does not have with one of these words, as a number
	// of cells is no share of them. In the spelling of usualValue.Units.
	Without []string `json:"without"`
}

// usualValue is a measured value as documents of a module print it (usualUnitsFile).
type usualValue struct {
	// ID: values with one are drawn over time under it, whatever of its names a
	// document prints (SeriesSynonyms). Without one the names are for the check only.
	ID string `json:"id"`
	// Names as in SeriesSynonyms: lower case, and only names that can mean nothing else.
	Names []string `json:"names"`
	// Units that are usual for the value. On a scan they help to tell which unit a
	// misread word is (usualAt). Spellings as in checkSettings; one of a group stands
	// for the group.
	Units []string `json:"units"`
}

// ReadRules is what a reading model has to know about a module.
type ReadRules struct {
	Types    []string  // the allowed types
	Kinds    []Kind    // the same, with what to look for in each. Nothing uses it yet.
	Contexts []Context // empty: the module has none
}

// Contexts returns what a value of the module can refer to, for a person to
// choose from: without the answer that there is none. Empty if the module has
// no contexts.
func Contexts(module string) []Context {
	var contexts []Context
	for _, c := range contextsOf(module) {
		if c.ID != contextNone {
			contexts = append(contexts, c.clone())
		}
	}
	return contexts
}

// RulesFor returns the read rules of a module (a copy).
func RulesFor(module string) ReadRules {
	r := ReadRules{Types: AllowedTypes(module), Kinds: Kinds(module)}
	for _, c := range contextsOf(module) {
		r.Contexts = append(r.Contexts, c.clone())
	}
	return r
}

// inContext returns the name and the context to store for a value the model
// read. The label of the context goes behind the name, unless a word of the
// name says it already ("Kreatinin im Harn"; "Harnstoff" does not). So
// everything that goes by the name keeps such values apart: the charts, the
// comparison of two models, the lists in the app. An answer that is not in the
// list of the module counts as none given, and so does one that the text of the
// document has to name and does not.
func inContext(module, name, id, text string) (string, string) {
	contexts := contextsOf(module)
	i := slices.IndexFunc(contexts, func(c Context) bool { return c.ID == id })
	if i < 0 {
		return name, ""
	}
	c := contexts[i]
	if c.Named && !c.inText(text) {
		return name, ""
	}
	return c.labelled(name), id
}

// labelled returns the name with the label of the context behind it, unless a
// word of the name says it already.
func (c Context) labelled(name string) string {
	words := strings.FieldsFunc(strings.ToLower(name), func(r rune) bool { return !unicode.IsLetter(r) })
	if c.Label == "" || slices.ContainsFunc(words, func(w string) bool { return slices.Contains(c.Words, w) }) {
		return name
	}
	return name + " (" + c.Label + ")"
}

// TypeAllowed checks whether typ exists in the module and is switched on.
func TypeAllowed(module, typ string) bool {
	k := kindOf(module, typ)
	return k != nil && k.On
}

// UnitsOf returns the units the check knows for a module (a copy), each with all
// of its spellings; nil for a module without settings.
func UnitsOf(module string) [][]string {
	a := catalog[module]
	if a == nil || a.Check == nil {
		return nil
	}
	var units [][]string
	for _, g := range a.Check.UnitGroups {
		units = append(units, slices.Clone(g))
	}
	for _, u := range a.Check.Units {
		units = append(units, []string{u})
	}
	return units
}

// Modules returns all known modules, sorted alphabetically.
func Modules() []string { return slices.Sorted(maps.Keys(catalog)) }

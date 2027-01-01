package core

import (
	"errors"
	"fmt"
	"slices"
	"strconv"
	"strings"
	"time"
)

// Nullable is a value in a correction that can be missing, null or contain a
// text. JSON knows these three cases, Go pointers only two:
//
//	Nullable{}                        missing in the request → unchanged
//	Nullable{Set: true}               "field": null          → remove the value
//	Nullable{Set: true, Value: &s}    "field": "…"           → set the value
type Nullable struct {
	Set   bool
	Value *string
}

// FactChange changes a fact, or with Remove takes away one that a person added.
// Without ID it adds one: then Field or Name says what it is, and Value is
// required.
//
// Value nil means unchanged; null is not allowed for the value and is rejected
// already when reading the JSON.
type FactChange struct {
	ID      string
	Value   *string
	Unit    Nullable
	Context Nullable
	Date    Nullable
	Remove  bool

	// Only for a fact to add, either Field or Name.
	Field *string
	Name  *string
	Row   *int
}

// adds: is this a fact to add? One without all three names nothing at all.
func (c FactChange) adds() bool { return c.ID == "" && (c.Field != nil || c.Name != nil) }

// Change is the content of PATCH /entries/{id} (API.md 3.5).
type Change struct {
	Type         *string // nil: unchanged (null is not allowed)
	DocumentDate Nullable
	Issuer       Nullable
	// Facts: nil means "facts" is missing in the request. An empty list means
	// "facts": [] and changes nothing.
	Facts []FactChange
}

// isEmpty: the request names not a single field, like the body {}.
func (c Change) isEmpty() bool {
	return c.Type == nil && !c.DocumentDate.Set && !c.Issuer.Set && c.Facts == nil
}

// Kinds of correction errors. The API turns them into the codes in API.md 3.5.
var (
	ErrInvalidCorrection   = errors.New("invalid correction")    // 400 INVALID_REQUEST
	ErrFieldNotCorrectable = errors.New("field not correctable") // 400 FIELD_NOT_CORRECTABLE
	ErrFactNotFound        = errors.New("fact not found")        // 404 FACT_NOT_FOUND
)

// CorrectionError describes what is wrong with a correction.
//
// Message is a German sentence for the app. Field, Value and FactID go into
// details. Error() deliberately does not contain the value: errors can end
// up in the log, and values can be health data.
type CorrectionError struct {
	Kind    error  // ErrInvalidCorrection, ErrFieldNotCorrectable or ErrFactNotFound
	Message string // for the app, German
	Field   string // e.g. "documentDate", "facts.f2.value"; empty if it is about a fact as a whole
	FactID  string // for errors concerning a fact as a whole
	Value   any    // the rejected value, only for details; nil if it does not belong there
	// Reason: the rule the field breaks (details.reason); only with Field.
	Reason FieldReason
	// Min: the smallest allowed value (details.min); nil if the rule has none.
	Min *int
}

func (e *CorrectionError) Error() string {
	target := e.Field
	if target == "" && e.FactID != "" {
		target = "facts." + e.FactID
	}
	if target == "" {
		return e.Kind.Error()
	}
	return e.Kind.Error() + ": " + target
}

// Is makes errors.Is(err, ErrInvalidCorrection) etc. true.
func (e *CorrectionError) Is(target error) bool { return target == e.Kind }

// Invalid builds an error of kind ErrInvalidCorrection. The API also uses it
// for errors that show up while reading the JSON.
func Invalid(message, field string, reason FieldReason, value any) *CorrectionError {
	return &CorrectionError{Kind: ErrInvalidCorrection, Message: message, Field: field, Reason: reason, Value: value}
}

// NotCorrectable builds an error of kind ErrFieldNotCorrectable.
func NotCorrectable(field string) *CorrectionError {
	return &CorrectionError{
		Kind:    ErrFieldNotCorrectable,
		Message: fmt.Sprintf("Das Feld %s kann nicht korrigiert werden.", field),
		Field:   field,
	}
}

// update is a checked new value for a field path like "documentDate" or
// "facts.f2.unit".
type update struct {
	field string
	value *string
}

// checkedChange is a change in which everything is right.
type checkedChange struct {
	updates []update
	removed []string // IDs of facts a person added
	added   []Fact   // still without an ID
}

// Correct checks the change against the entry and applies it (API.md 2,
// rules for corrections, and 3.5).
//
// Procedure: everything is checked first. Only if everything is valid are
// the values written. On an error the result is therefore never half
// changed.
//
// Rules:
//  1. Afterwards the field holds the current value.
//  2. At most one correction per field. Recognized stays the original
//     value, Corrected and CorrectedAt show the latest state.
//  3. Back to the recognized value: the correction disappears.
//  4. If a value does not change, no correction is created.
//
// A fact that a person added has one correction, its value with Recognized nil:
// that is how it is told apart from a recognized one (isAdded). Another unit,
// date or context of it adds none, because nothing was recognized there.
//
// First the values change, then added facts are removed, then new ones are
// added at the end, with IDs above the highest one of e. A fact equal to one a
// person added before is not added again: the answer to the first request may
// have got lost.
//
// Whitespace at the edges is removed; an empty issuer or unit counts as
// null, an empty value is an error.
//
// e is not changed. changed names the fields whose value really changed, in
// this order; if the list is empty, the caller does not need to store
// anything. It only contains field names, never values, so it may be logged:
// "facts.f5.value" also for an added fact, "facts.f5" for a removed one.
func Correct(e Entry, c Change, now time.Time) (updated Entry, changed []string, err error) {
	checked, err := checkChange(e, c)
	if err != nil {
		return Entry{}, nil, err
	}

	updated = e
	updated.Facts = slices.Clone(e.Facts)
	updated.Corrections = slices.Clone(e.Corrections)
	if updated.Corrections == nil {
		updated.Corrections = []Correction{}
	}
	changed = []string{}

	// A date set from the import day (DateSourceImport) was not recognized:
	// the model found no date. A request that sets documentDate therefore
	// starts from null and removes the mark; then the normal rules apply. A
	// new date becomes a correction with recognized null; null removes the
	// date without a correction (API.md 3.5).
	importDateCleared := c.DocumentDate.Set && e.DocumentDateSource == DateSourceImport
	if importDateCleared {
		updated.DocumentDate = nil
		updated.DocumentDateSource = DateSourceDocument
	}

	for _, u := range checked.updates {
		if apply(&updated, u.field, u.value, now.UTC()) {
			changed = append(changed, u.field)
		}
	}
	if importDateCleared && !slices.Contains(changed, "documentDate") {
		changed = append(changed, "documentDate") // the stored entry still has the import day
	}
	for _, id := range checked.removed {
		path := "facts." + id
		updated.Facts = slices.DeleteFunc(updated.Facts, func(f Fact) bool { return f.ID == id })
		updated.Corrections = slices.DeleteFunc(updated.Corrections, func(c Correction) bool { return strings.HasPrefix(c.Field, path+".") })
		changed = append(changed, path)
	}
	next := highestFactID(e.Facts) + 1
	for _, f := range checked.added {
		if slices.ContainsFunc(updated.Facts, func(o Fact) bool { return isAdded(updated, o.ID) && sameFact(o, f) }) {
			continue
		}
		f.ID = fmt.Sprintf("f%d", next)
		next++
		value, field := f.Value, "facts."+f.ID+".value"
		updated.Facts = append(updated.Facts, f)
		updated.Corrections = append(updated.Corrections, Correction{Field: field, Corrected: &value, CorrectedAt: now.UTC()})
		changed = append(changed, field)
	}
	return updated, changed, nil
}

// isAdded: did a person add this fact? A recognized one without a value has the
// recognized value "", not nil.
func isAdded(e Entry, id string) bool {
	return slices.ContainsFunc(e.Corrections, func(c Correction) bool {
		return c.Field == "facts."+id+".value" && c.Recognized == nil
	})
}

// sameFact compares what a person says about a fact when adding it.
func sameFact(a, b Fact) bool {
	return a.Field == b.Field && a.Name == b.Name && a.Value == b.Value && equal(a.Unit, b.Unit) &&
		a.Row == b.Row && equal(a.Date, b.Date) && a.SaidContext() == b.SaidContext()
}

// highestFactID returns the largest number of the IDs f1, f2, …
func highestFactID(facts []Fact) int {
	highest := 0
	for _, f := range facts {
		if n, err := strconv.Atoi(strings.TrimPrefix(f.ID, "f")); err == nil {
			highest = max(highest, n)
		}
	}
	return highest
}

// checkChange checks everything and returns the new values as a list of
// field paths. Order: type, document date, issuer, then the facts in the
// order of the request. This way the same request always reports the same
// error.
func checkChange(e Entry, c Change) (checkedChange, error) {
	if c.isEmpty() {
		return checkedChange{}, Invalid("Die Anfrage enthält keine Änderung.", "", "", nil)
	}
	var checked checkedChange
	kind := e.Type // after the request: it says which fields exist

	if c.Type != nil {
		typ := strings.TrimSpace(*c.Type)
		if !TypeAllowed(e.Module, typ) {
			return checkedChange{}, Invalid(
				fmt.Sprintf("Unbekannter Typ. Erlaubt sind %s.", strings.Join(AllowedTypes(e.Module), ", ")),
				"type", FieldReasonUnknownValue, *c.Type)
		}
		checked.updates = append(checked.updates, update{"type", &typ})
		kind = typ
	}

	if c.DocumentDate.Set {
		date, err := checkDay(c.DocumentDate, "Das Dokumentdatum", "documentDate")
		if err != nil {
			return checkedChange{}, err
		}
		checked.updates = append(checked.updates, update{"documentDate", date})
	}

	if c.Issuer.Set {
		checked.updates = append(checked.updates, update{"issuer", trimmedOrNil(c.Issuer.Value)})
	}

	seen := map[string]bool{}
	for _, fc := range c.Facts {
		if fc.adds() {
			f, err := checkAddition(e.Module, kind, fc)
			if err != nil {
				return checkedChange{}, err
			}
			checked.added = append(checked.added, f)
			continue
		}
		if fc.ID == "" {
			return checkedChange{}, Invalid("Jede Info braucht eine id.", "facts", FieldReasonRequired, nil)
		}
		if seen[fc.ID] {
			return checkedChange{}, &CorrectionError{Kind: ErrInvalidCorrection, FactID: fc.ID, Field: "facts", Reason: FieldReasonDuplicate,
				Message: fmt.Sprintf("Die Info %s kommt mehrfach vor.", fc.ID)}
		}
		seen[fc.ID] = true
		if fc.Value == nil && !fc.Unit.Set && !fc.Context.Set && !fc.Date.Set && !fc.Remove {
			return checkedChange{}, &CorrectionError{Kind: ErrInvalidCorrection, FactID: fc.ID, Field: "facts", Reason: FieldReasonNoChange,
				Message: fmt.Sprintf("Die Info %s enthält keine Änderung.", fc.ID)}
		}
		if factIndex(e.Facts, fc.ID) < 0 {
			return checkedChange{}, &CorrectionError{Kind: ErrFactNotFound, FactID: fc.ID,
				Message: "Diese Info gibt es in dem Eintrag nicht."}
		}
		path := "facts." + fc.ID
		if fc.Remove {
			if !isAdded(e, fc.ID) {
				return checkedChange{}, &CorrectionError{Kind: ErrFieldNotCorrectable, Field: path,
					Message: "Ein erkannter Wert kann nicht entfernt werden."}
			}
			checked.removed = append(checked.removed, fc.ID)
			continue
		}
		if fc.Value != nil {
			value, err := checkValue(fc.Value, path)
			if err != nil {
				return checkedChange{}, err
			}
			checked.updates = append(checked.updates, update{path + ".value", &value})
		}
		if fc.Unit.Set {
			checked.updates = append(checked.updates, update{path + ".unit", trimmedOrNil(fc.Unit.Value)})
		}
		if fc.Context.Set {
			context, err := checkContext(e.Module, fc.Context, path)
			if err != nil {
				return checkedChange{}, err
			}
			checked.updates = append(checked.updates, update{path + ".context", context})
		}
		if fc.Date.Set {
			date, err := checkDay(fc.Date, "Das Datum", path+".date")
			if err != nil {
				return checkedChange{}, err
			}
			checked.updates = append(checked.updates, update{path + ".date", date})
		}
	}
	return checked, nil
}

// checkAddition checks a fact to add. typ is the type the entry has after the
// request. The fact has no ID yet, and neither do the paths of the errors
// ("facts.value").
func checkAddition(module, typ string, fc FactChange) (Fact, error) {
	var f Fact
	if fc.Field != nil {
		kind, _ := KindOf(module, typ)
		field, ok := kind.FieldOf(strings.TrimSpace(*fc.Field))
		if !ok {
			return Fact{}, Invalid("Dieses Feld gibt es bei dieser Art von Eintrag nicht.", "facts.field", FieldReasonUnknownValue, *fc.Field)
		}
		f.Field, f.Name = field.ID, field.Name[LanguageGerman]
	} else if f.Name = strings.TrimSpace(*fc.Name); f.Name == "" {
		return Fact{}, Invalid("Der Name darf nicht leer sein.", "facts.name", FieldReasonRequired, *fc.Name)
	}
	value, err := checkValue(fc.Value, "facts")
	if err != nil {
		return Fact{}, err
	}
	context, err := checkContext(module, fc.Context, "facts")
	if err != nil {
		return Fact{}, err
	}
	if f.Date, err = checkDay(fc.Date, "Das Datum", "facts.date"); err != nil {
		return Fact{}, err
	}
	if fc.Row != nil {
		if *fc.Row < 1 {
			least := 1
			return Fact{}, &CorrectionError{Kind: ErrInvalidCorrection, Message: "Die Zeile muss mindestens 1 sein.",
				Field: "facts.row", Reason: FieldReasonOutOfRange, Value: *fc.Row, Min: &least}
		}
		f.Row = *fc.Row
	}
	f.Value, f.Unit = value, trimmedOrNil(fc.Unit.Value)
	setContext(module, &f, context)
	return f, nil
}

// checkValue: path is "facts.f2", or "facts" for a fact to add.
func checkValue(value *string, path string) (string, error) {
	const message = "Der Wert darf nicht leer sein."
	if value == nil {
		return "", Invalid(message, path+".value", FieldReasonRequired, nil)
	}
	v := strings.TrimSpace(*value)
	if v == "" {
		return "", Invalid(message, path+".value", FieldReasonRequired, *value)
	}
	return v, nil
}

// checkContext: an ID of the contexts a person can choose, or nil.
func checkContext(module string, context Nullable, path string) (*string, error) {
	if context.Value == nil {
		return nil, nil
	}
	id := strings.TrimSpace(*context.Value)
	var allowed []string
	for _, c := range Contexts(module) {
		allowed = append(allowed, c.ID)
	}
	if !slices.Contains(allowed, id) {
		return nil, Invalid(fmt.Sprintf("Unbekannter Bezug. Erlaubt sind %s.", strings.Join(allowed, ", ")),
			path+".context", FieldReasonUnknownValue, *context.Value)
	}
	return &id, nil
}

// checkDay: a day or nil. subject begins the German message.
func checkDay(date Nullable, subject, path string) (*string, error) {
	if date.Value == nil {
		return nil, nil
	}
	d := strings.TrimSpace(*date.Value)
	if err := CheckDate(d); err != nil {
		message := subject + " muss im Format JJJJ-MM-TT angegeben werden."
		if errors.Is(err, ErrNoSuchDay) {
			message = subject + " ist kein gültiges Kalenderdatum."
		}
		return nil, Invalid(message, path, FieldReasonInvalidFormat, *date.Value)
	}
	return &d, nil
}

// apply writes a checked value and maintains the corrections following
// rules 2 to 4. Result: whether the value changed.
func apply(e *Entry, field string, value *string, now time.Time) bool {
	old := read(e, field)
	if equal(old, value) {
		return false // rule 4
	}

	i := slices.IndexFunc(e.Corrections, func(c Correction) bool { return c.Field == field })
	if id, part := factPath(field); i < 0 && part != "value" && isAdded(*e, id) {
		write(e, field, value) // nothing was recognized here
		return true
	}
	// If there is no correction yet, the current value is the recognized one.
	recognized := old
	if i >= 0 {
		recognized = e.Corrections[i].Recognized
	}

	write(e, field, value)

	switch {
	case equal(value, recognized): // rule 3: reset
		if i >= 0 {
			e.Corrections = slices.Delete(e.Corrections, i, i+1)
		}
	case i >= 0: // rule 2: recognized stays, latest state
		e.Corrections[i].Corrected = value
		e.Corrections[i].CorrectedAt = now
	default:
		e.Corrections = append(e.Corrections, Correction{Field: field, Recognized: recognized, Corrected: value, CorrectedAt: now})
	}
	return true
}

// read returns the current value of a field path. The paths are checked, so
// the facts exist.
//
// Important: return a copy for type and value, never &e.Type. apply keeps
// the old value as "recognized" and then overwrites the field; a pointer into
// the field would then point to the new value. The *string fields (date,
// issuer, unit) are not critical: write replaces the pointer there but never
// changes the text it points to.
func read(e *Entry, field string) *string {
	switch field {
	case "type":
		typ := e.Type
		return &typ
	case "documentDate":
		return e.DocumentDate
	case "issuer":
		return e.Issuer
	}
	id, part := factPath(field)
	fact := e.Facts[factIndex(e.Facts, id)]
	switch part {
	case "value":
		value := fact.Value
		return &value
	case "context":
		if context := fact.SaidContext(); context != "" {
			return &context
		}
		return nil
	case "date":
		return fact.Date
	}
	return fact.Unit
}

// write sets a field path. Facts is a copy (Correct), so the original stays
// untouched. Type and value are never nil after the check.
func write(e *Entry, field string, value *string) {
	switch field {
	case "type":
		e.Type = *value
		return
	case "documentDate":
		e.DocumentDate = value
		return
	case "issuer":
		e.Issuer = value
		return
	}
	id, part := factPath(field)
	fact := &e.Facts[factIndex(e.Facts, id)]
	switch part {
	case "value":
		fact.Value = *value
	case "context":
		setContext(e.Module, fact, value)
	case "date":
		fact.Date = value
	default:
		fact.Unit = value
	}
}

// setContext changes what a fact refers to, and the label behind its name with
// it ("Kreatinin" and "Kreatinin (Urin)"). The printed name stays. A document
// that prints the name with the very same label cannot be told apart from one
// where the backend put it there.
func setContext(module string, f *Fact, id *string) {
	for _, c := range contextsOf(module) {
		if c.ID == f.Context && c.Label != "" {
			f.Name = strings.TrimSuffix(f.Name, " ("+c.Label+")")
		}
	}
	f.Context = ""
	if id == nil {
		return
	}
	for _, c := range contextsOf(module) {
		if c.ID == *id {
			f.Name, f.Context = c.labelled(f.Name), c.ID
		}
	}
}

// factPath splits "facts.f2.value" into "f2" and "value". Any other field gives
// "" and "".
func factPath(field string) (id, part string) {
	rest, ok := strings.CutPrefix(field, "facts.")
	i := strings.LastIndexByte(rest, '.')
	if !ok || i < 0 {
		return "", ""
	}
	return rest[:i], rest[i+1:]
}

func factIndex(facts []Fact, id string) int {
	return slices.IndexFunc(facts, func(f Fact) bool { return f.ID == id })
}

// equal compares two optional values: both nil or both the same text.
func equal(a, b *string) bool {
	if a == nil || b == nil {
		return a == nil && b == nil
	}
	return *a == *b
}

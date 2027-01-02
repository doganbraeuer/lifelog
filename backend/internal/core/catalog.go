package core

import (
	"bytes"
	"embed"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"io/fs"
	"maps"
	"path"
	"regexp"
	"slices"
	"strings"
)

// The catalog says which modules there are and which kinds of entries each of
// them has. It is data: one folder per module with area.json, and one file per
// kind. A new kind is a new file, and no shared code knows a word of it. A module
// can also have a table of its measured values (usualUnitsFile). The
// keys are explained in backend/README.md, "Kinds of entries".

//go:embed catalog
var catalogFiles embed.FS

// Kind is one kind of entry ("type" in the API) and what to look for in it.
type Kind struct {
	ID        string            `json:"id"`
	Name      map[string]string `json:"name"`      // per language
	Icon      string            `json:"icon"`      // a key, the app maps it to a picture
	Recognize string            `json:"recognize"` // for the reading model: what such a document is
	Fields    []Field           `json:"fields"`
	Check     string            `json:"check"` // CheckTable or CheckValue
	// NoChart: values without a field are no measurements (the doses of a
	// prescription), so they are not drawn.
	NoChart bool `json:"no_chart"`
	On      bool `json:"on"` // false: not offered to the model and the app yet
}

// Field is a detail a kind of entry usually has. Every one is optional.
type Field struct {
	ID    string            `json:"id"`
	Name  map[string]string `json:"name"`
	Type  string            `json:"type"` // text, number or date: for the keyboard
	Find  string            `json:"find"` // for the reading model
	Units []string          `json:"units"`
	Chart *FieldChart       `json:"chart"` // nil: not drawn
}

// FieldChart: how the values of a field are drawn.
type FieldChart struct {
	NameFrom string `json:"name_from"` // the series has the name in this field of the same row; "": the name of the field
}

// How a value is checked against the original.
const (
	CheckTable = "table" // name, value and unit stand in one row
	CheckValue = "value" // the value stands in the document, nobody prints its name
)

// typeOther is the kind for everything that fits no other one. The reading
// model has to be able to say so in every module.
const typeOther = "other"

// contextNone is the context of a value that has none. It is an answer for the
// reading model only, so it has no name.
const contextNone = "none"

// area is a module as its folder describes it.
type area struct {
	ID       string    `json:"id"`
	Order    []string  `json:"kinds"` // in the order for display
	Contexts []Context `json:"contexts"`
	// Check: the settings for the comparison with the original. Without them
	// only the units of the entry's own values count, each in its own spelling
	// (rulesFor).
	Check *checkSettings `json:"check_settings"`

	kinds []Kind       // in this order
	usual []usualValue // from usualUnitsFile, nil without one
}

type catalogData map[string]*area

// catalog is loaded once and never changed: requests read it at the same time.
// So everything that leaves this package is a copy.
var catalog = func() catalogData {
	files, err := fs.Sub(catalogFiles, "catalog")
	if err != nil {
		panic(err)
	}
	c, err := loadCatalog(files)
	if err != nil {
		panic("catalog: " + err.Error()) // so a broken file never gets past the tests
	}
	return c
}()

// loadCatalog reads the folders. Every error starts with the file to look at.
func loadCatalog(files fs.FS) (catalogData, error) {
	dirs, err := fs.ReadDir(files, ".")
	if err != nil {
		return nil, err
	}
	c := catalogData{}
	for _, dir := range dirs {
		name := path.Join(dir.Name(), "area.json")
		a := &area{}
		if err := readJSON(files, name, a); err != nil {
			return nil, err
		}
		if err := a.valid(dir.Name()); err != nil {
			return nil, fmt.Errorf("%s: %w", name, err)
		}
		if err := a.loadKinds(files); err != nil {
			return nil, err
		}
		if err := a.loadUsual(files); err != nil {
			return nil, err
		}
		c[a.ID] = a
	}
	return c, nil
}

func (a *area) loadKinds(files fs.FS) error {
	known := map[string]Field{} // by ID, of all kinds of the module
	for _, id := range a.Order {
		name := path.Join(a.ID, id+".json")
		var k Kind
		if err := readJSON(files, name, &k); err != nil {
			return err
		}
		if err := k.valid(id, known); err != nil {
			return fmt.Errorf("%s: %w", name, err)
		}
		a.kinds = append(a.kinds, k)
	}
	found, err := fs.ReadDir(files, a.ID)
	if err != nil {
		return err
	}
	for _, f := range found {
		id, isJSON := strings.CutSuffix(f.Name(), ".json")
		if f.Name() != "area.json" && f.Name() != usualUnitsFile && (!isJSON || !slices.Contains(a.Order, id)) {
			return fmt.Errorf("%s: not in the list of kinds in area.json", path.Join(a.ID, f.Name()))
		}
	}
	return nil
}

// usualUnitsFile: the names of the measured values and the units they usually have.
const usualUnitsFile = "usual_units.json"

func (a *area) loadUsual(files fs.FS) error {
	name := path.Join(a.ID, usualUnitsFile)
	if _, err := fs.Stat(files, name); errors.Is(err, fs.ErrNotExist) {
		return nil
	}
	if err := readJSON(files, name, &a.usual); err != nil {
		return err
	}
	if a.Check == nil {
		return fmt.Errorf("%s: area.json has no check_settings", name)
	}
	seen := map[string]bool{}
	for _, v := range a.usual {
		if err := v.valid(seen); err != nil {
			return fmt.Errorf("%s: %q: %w", name, v.Names, err)
		}
	}
	return nil
}

// readJSON reads one file. An unknown key is a mistake, not a comment.
func readJSON(files fs.FS, name string, to any) error {
	data, err := fs.ReadFile(files, name)
	if err != nil {
		return err // names the file
	}
	d := json.NewDecoder(bytes.NewReader(data))
	d.DisallowUnknownFields()
	if err := d.Decode(to); err != nil {
		var syntax *json.SyntaxError
		var typ *json.UnmarshalTypeError
		switch {
		case errors.As(err, &syntax):
			return fmt.Errorf("%s, line %d: %w", name, lineAt(data, syntax.Offset), err)
		case errors.As(err, &typ):
			return fmt.Errorf("%s, line %d: %w", name, lineAt(data, typ.Offset), err)
		}
		return fmt.Errorf("%s: %w", name, err)
	}
	if _, err := d.Token(); err != io.EOF {
		return fmt.Errorf("%s, line %d: more text after the definition", name, lineAt(data, d.InputOffset()))
	}
	return nil
}

func lineAt(data []byte, offset int64) int {
	return 1 + bytes.Count(data[:min(int(offset), len(data))], []byte("\n"))
}

var idPattern = regexp.MustCompile(`^[a-z][a-z0-9_]*$`)

func (a *area) valid(folder string) error {
	switch {
	case a.ID != folder:
		return fmt.Errorf("id %q in the folder %q", a.ID, folder)
	case len(a.Order) == 0:
		return errors.New("no kinds")
	case !slices.Contains(a.Order, typeOther):
		return fmt.Errorf("kinds: no %q, for what fits no other kind", typeOther)
	}
	for i, id := range a.Order {
		if slices.Contains(a.Order[:i], id) {
			return fmt.Errorf("kinds: %q twice", id)
		}
	}
	for i, c := range a.Contexts {
		if err := c.valid(); err != nil {
			return fmt.Errorf("context %q: %w", c.ID, err)
		}
		if slices.ContainsFunc(a.Contexts[:i], func(o Context) bool { return o.ID == c.ID }) {
			return fmt.Errorf("context %q twice", c.ID)
		}
	}
	if a.Check != nil {
		if err := a.Check.valid(); err != nil {
			return fmt.Errorf("check_settings: %w", err)
		}
	}
	return nil
}

func (s checkSettings) valid() error {
	for _, g := range s.UnitGroups {
		if len(g) < 2 {
			return fmt.Errorf("unit_groups: %q has no other spelling, it belongs into units", g)
		}
	}
	for _, label := range s.ReferenceLabels {
		if label == "" || label != normalizeKey(label) {
			return fmt.Errorf("reference_labels: %q, want %q", label, normalizeKey(label))
		}
	}
	for _, a := range s.NameAdditions {
		for _, w := range a.Words {
			if w == "" || w != normalizeName(w) {
				return fmt.Errorf("name_additions: %q, want %q", w, normalizeName(w))
			}
		}
	}
	return nil
}

// valid checks an entry of usualUnitsFile. seen: the names and IDs of the ones before it.
func (v usualValue) valid(seen map[string]bool) error {
	switch {
	case len(v.Names) == 0:
		return errors.New("no name")
	case v.ID != "" && !idPattern.MatchString(v.ID):
		return errors.New("id: only a-z, 0-9 and _")
	case v.ID != "" && seen["="+v.ID]:
		return fmt.Errorf("id %q twice", v.ID)
	case v.ID == "" && len(v.Units) == 0:
		return errors.New("neither id nor units")
	}
	seen["="+v.ID] = true
	for _, n := range v.Names {
		if n == "" || n != normalizeName(n) {
			return fmt.Errorf("name %q, want %q", n, normalizeName(n))
		}
		if seen["~"+n] {
			return fmt.Errorf("name %q twice", n)
		}
		seen["~"+n] = true
	}
	for i, u := range v.Units {
		if normalizeKey(u) == "" || slices.Contains(v.Units[:i], u) {
			return fmt.Errorf("unit %q empty or twice", u)
		}
	}
	return nil
}

func (c Context) valid() error {
	switch {
	case !idPattern.MatchString(c.ID):
		return errors.New("id: only a-z, 0-9 and _")
	case c.Hint == "":
		return errors.New("hint missing")
	case c.ID == contextNone && len(c.Name) > 0:
		return errors.New("has no name, it is never offered")
	case c.Named && len(c.Words) == 0:
		return errors.New("named without words")
	}
	for _, w := range slices.Concat(c.Words, c.Except, c.Titles) {
		if w == "" || w != strings.ToLower(w) {
			return fmt.Errorf("word %q: lower case only", w)
		}
	}
	if c.ID == contextNone {
		return nil
	}
	return validName(c.Name)
}

// validName: does the name exist in every language the backend answers in?
func validName(name map[string]string) error {
	for _, lang := range slices.Sorted(maps.Keys(languages)) {
		if name[lang] == "" {
			return fmt.Errorf("name missing in %q", lang)
		}
	}
	return nil
}

func (k Kind) valid(id string, known map[string]Field) error {
	switch {
	case k.ID != id:
		return fmt.Errorf("id %q in the file of %q", k.ID, id)
	case !idPattern.MatchString(k.ID):
		return errors.New("id: only a-z, 0-9 and _")
	case k.Icon == "":
		return errors.New("icon missing")
	case k.Recognize == "" && k.ID != typeOther:
		return errors.New("recognize missing")
	case k.Check != CheckTable && k.Check != CheckValue:
		return fmt.Errorf("check %q, want %q or %q", k.Check, CheckTable, CheckValue)
	case !k.On && k.ID == typeOther:
		return errors.New("must be on")
	}
	if err := validName(k.Name); err != nil {
		return err
	}
	own := map[string]bool{}
	for _, f := range k.Fields {
		if own[f.ID] {
			return fmt.Errorf("field %q twice", f.ID)
		}
		if err := f.valid(known); err != nil {
			return fmt.Errorf("field %q: %w", f.ID, err)
		}
		own[f.ID], known[f.ID] = true, f
	}
	for _, f := range k.Fields {
		if f.Chart != nil && f.Chart.NameFrom != "" && !own[f.Chart.NameFrom] {
			return fmt.Errorf("field %q: name_from %q is no field of this kind", f.ID, f.Chart.NameFrom)
		}
	}
	return nil
}

func (f Field) valid(known map[string]Field) error {
	switch {
	case !idPattern.MatchString(f.ID):
		return errors.New("id: only a-z, 0-9 and _")
	case !slices.Contains([]string{"text", "number", "date"}, f.Type):
		return fmt.Errorf("type %q, want text, number or date", f.Type)
	case f.Find == "":
		return errors.New("find missing")
	}
	if err := validName(f.Name); err != nil {
		return err
	}
	if other, ok := known[f.ID]; ok {
		if key := f.differsIn(other); key != "" {
			return fmt.Errorf("%s differs from the one in another kind", key)
		}
	}
	return nil
}

// differsIn returns the key in which a field differs from the one with the same
// ID in another kind of the module, "" if in none: the same ID means the same
// thing in every kind. Only chart may differ, its name_from is a field of the
// kind. Another module has fields of its own.
func (f Field) differsIn(other Field) string {
	switch {
	case !maps.Equal(f.Name, other.Name):
		return "name"
	case f.Type != other.Type:
		return "type"
	case f.Find != other.Find:
		return "find"
	case !slices.Equal(f.Units, other.Units):
		return "units"
	}
	return ""
}

// Kinds returns the kinds of a module that are switched on, in the order for
// display. For an unknown module the result is empty.
func Kinds(module string) []Kind {
	var kinds []Kind
	if a := catalog[module]; a != nil {
		for _, k := range a.kinds {
			if k.On {
				kinds = append(kinds, k.clone())
			}
		}
	}
	return kinds
}

// KindOf returns a kind, also one that is switched off: an entry that has it
// keeps it. ok is false for an unknown one.
func KindOf(module, typ string) (k Kind, ok bool) {
	if p := kindOf(module, typ); p != nil {
		return p.clone(), true
	}
	return Kind{}, false
}

// kindOf is KindOf without the copy, nil for an unknown kind.
func kindOf(module, typ string) *Kind {
	if a := catalog[module]; a != nil {
		if i := slices.IndexFunc(a.kinds, func(k Kind) bool { return k.ID == typ }); i >= 0 {
			return &a.kinds[i]
		}
	}
	return nil
}

// FieldOf returns the field of a kind.
func (k Kind) FieldOf(id string) (f Field, ok bool) {
	if i := slices.IndexFunc(k.Fields, func(f Field) bool { return f.ID == id }); i >= 0 {
		return k.Fields[i], true
	}
	return Field{}, false
}

func (k Kind) clone() Kind {
	k.Name = maps.Clone(k.Name)
	k.Fields = slices.Clone(k.Fields)
	for i := range k.Fields {
		f := &k.Fields[i]
		f.Name, f.Units = maps.Clone(f.Name), slices.Clone(f.Units)
		if f.Chart != nil {
			chart := *f.Chart
			f.Chart = &chart
		}
	}
	return k
}

// contextsOf returns the contexts of a module. For a module without any the
// model is not asked, and the names stay as printed.
func contextsOf(module string) []Context {
	if a := catalog[module]; a != nil {
		return a.Contexts
	}
	return nil
}

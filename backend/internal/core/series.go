package core

import (
	"regexp"
	"slices"
	"sort"
	"strconv"
	"strings"
	"time"
)

// Values over time (docs/API.md 3.32, statistics G): the checked lab
// values of a user's documents, grouped into series for charts.
//
// Nothing here assesses a value (CLAUDE.md): no trend, no average, no
// "too high". The only computations are grouping, reading numbers as
// printed and converting between prefixes of the same unit, which is
// plain arithmetic and the same for every substance.
//
// What of a kind of entry is drawn, and under which name, says its
// definition (Kind.NoChart, Field.Chart); nothing here knows a kind.

// Series is one value (e.g. haemoglobin) in one unit, over time.
type Series struct {
	Key    string  // canonical name + "|" + unit of the series
	Name   string  // as printed in the newest point
	Unit   *string // unit of the series (that of the newest point); nil without a unit
	Points []SeriesPoint
}

// SeriesPoint is one value of one document. Value, Unit, Reference and Flag
// are as printed; Number, Low and High are in the unit of the series.
type SeriesPoint struct {
	EntryID   string
	FactID    string
	Date      string // the own date of the value, otherwise the document date; YYYY-MM-DD
	Value     string
	Unit      *string // of a field without a printed one: its usual unit
	Reference *string
	Flag      *string
	Number    *float64 // nil if Value is no plain number ("<0,5", "negativ")
	// Number2: the second number of a pair printed as "135/85" in mmHg
	// (blood pressure: Number the upper, Number2 the lower value); nil
	// otherwise. Two numbers as printed, no assessment.
	Number2   *float64
	Low       *float64 // nil if open or not readable
	High      *float64
	Converted bool    // Unit differs from the unit of the series
	Issuer    *string // issuer of the entry, so the app can show whose range it is

	name       string    // as printed, or the one its field gives it; for Series.Name
	numbers    string    // Value as the numbers are read from it
	importedAt time.Time // for the order on the same date
	order      int       // position of the fact in the entry
	factor     float64   // prefix factor of Unit to the base unit; 0 without
	ofField    bool      // the value of a field of its kind
}

// MinSeriesPoints: a series needs at least this many points; one lab value is
// no course. A value with a field counts from the first one: when an infusion
// was given is worth showing by itself.
const MinSeriesPoints = 2

// BuildSeries groups the facts of entries into series (API.md 3.32). Only
// facts of ready entries count that are drawn (drawn) and have a date, their
// own one or the document date, and only checked values: the field was found in the original (confirmed or
// corrected_confirmed), or read the same by two models (confirmed with
// source model, decided so for the test weeks), or the user reviewed the
// entry. A value in the original that the second model read differently waits
// for the review. The value that names a series has to be checked too.
//
// Facts with a date of their own are all points, also several of one entry
// and of one day, in the order of the document. Of the others an entry gives
// at most one point per series. If two of them fall into the same series (a
// blood count and a urine status both with "Leukozyten"), both are left out:
// which one belongs to the course is ambiguous, and a wrong point is worse
// than a missing one. The facts are counted before the check filter, checked
// or not: a confirmed Glukose 11 next to an unconfirmed Glukose 12 is just as
// ambiguous.
//
// A card that was photographed again when it had more rows gives its values
// once (withoutRepeats).
//
// The result is sorted by name, then unit, and never nil.
func BuildSeries(entries []Entry) []Series {
	groups := map[string][]SeriesPoint{}
	for _, e := range entries {
		if StatusOrReady(e.Status) != EntryReady {
			continue
		}
		kind := kindOf(e.Module, e.Type)
		drawings := make([]drawing, len(e.Facts))
		perKey := map[string]int{} // of the facts without a date of their own
		for i, f := range e.Facts {
			d, ok := drawn(kind, e.Facts, f)
			if !ok {
				continue
			}
			drawings[i] = d
			if f.Date == nil {
				perKey[d.key]++
			}
		}
		confirmed := confirmedFacts(e)
		checked := func(id string) bool { return e.ReviewedAt != nil || confirmed[id] }
		for i, f := range e.Facts {
			d, date := drawings[i], f.Date
			if date == nil {
				date = e.DocumentDate
			}
			if d.key == "" || date == nil || !isDate(*date) || f.Date == nil && perKey[d.key] > 1 ||
				!checked(f.ID) || d.namedBy != "" && !checked(d.namedBy) {
				continue
			}
			groups[d.key] = append(groups[d.key], SeriesPoint{
				EntryID:    e.ID,
				FactID:     f.ID,
				Date:       *date,
				Value:      f.Value,
				Unit:       d.unit,
				Reference:  f.Reference,
				Flag:       f.Flag,
				name:       d.name,
				numbers:    d.numbers,
				importedAt: e.ImportedAt,
				order:      i,
				factor:     d.factor,
				ofField:    d.ofField,
				Issuer:     e.Issuer,
			})
		}
	}

	out := []Series{}
	for key, points := range groups {
		points = withoutRepeats(points)
		if len(points) < MinSeriesPoints && !points[0].ofField {
			continue
		}
		sort.SliceStable(points, func(i, j int) bool {
			a, b := points[i], points[j]
			if a.Date != b.Date {
				return a.Date < b.Date
			}
			if !a.importedAt.Equal(b.importedAt) {
				return a.importedAt.Before(b.importedAt)
			}
			if a.EntryID != b.EntryID {
				return a.EntryID < b.EntryID
			}
			return a.order < b.order
		})
		newest := points[len(points)-1]
		for i := range points {
			p := &points[i]
			// Same prefix factor (or no known unit): nothing to convert.
			scale := 1.0
			if p.factor != 0 && newest.factor != 0 && p.factor != newest.factor {
				scale = p.factor / newest.factor
				p.Converted = true
			}
			// A pair has no band (API.md 3.32): one range cannot belong to
			// two numbers. Reference stays as printed.
			if first, second, ok := ParsePair(p.numbers, p.Unit); ok {
				p.Number, p.Number2 = first, second
				continue
			}
			p.Number = scaled(ParseNumber(p.numbers), scale)
			low, high := ParseReference(p.Reference)
			p.Low, p.High = scaled(low, scale), scaled(high, scale)
		}
		name, _, _ := strings.Cut(key, "|")
		s := Series{Name: newest.name, Unit: trimmed(newest.Unit), Points: points}
		s.Key = name + "|" + strOrEmpty(s.Unit)
		out = append(out, s)
	}
	sort.Slice(out, func(i, j int) bool {
		a, b := strings.ToLower(out[i].Name), strings.ToLower(out[j].Name)
		if a != b {
			return a < b
		}
		return strOrEmpty(out[i].Unit) < strOrEmpty(out[j].Unit)
	})
	return out
}

// withoutRepeats leaves out the values with a field that several entries have
// for the same day: an infusion card is photographed again and again while it
// fills up, and the letter of the doctor may name the same infusion. Of each
// day and amount the entry that has it most often gives its points, so two
// infusions of one day stay two. If several have it as often, the one imported
// last does, which is the fullest card.
//
// points are those of one series. The other facts stay as they are: two reports
// that print the same value on one day are two measurements.
func withoutRepeats(points []SeriesPoint) []SeriesPoint {
	type given struct{ date, amount string }
	type source struct {
		entry      string
		importedAt time.Time
		count      int
	}
	byEntry := map[given]map[string]*source{}
	for _, p := range points {
		if !p.ofField {
			continue
		}
		g := given{p.Date, p.amount()}
		if byEntry[g] == nil {
			byEntry[g] = map[string]*source{}
		}
		if byEntry[g][p.EntryID] == nil {
			byEntry[g][p.EntryID] = &source{entry: p.EntryID, importedAt: p.importedAt}
		}
		byEntry[g][p.EntryID].count++
	}
	from := map[given]string{}
	for g, entries := range byEntry {
		var best *source
		for _, s := range entries {
			if best == nil || s.count > best.count ||
				s.count == best.count && (s.importedAt.After(best.importedAt) ||
					s.importedAt.Equal(best.importedAt) && s.entry > best.entry) {
				best = s
			}
		}
		from[g] = best.entry
	}
	var out []SeriesPoint
	for _, p := range points {
		if !p.ofField || from[given{p.Date, p.amount()}] == p.EntryID {
			out = append(out, p)
		}
	}
	return out
}

// amount is the same for two values of a series that say the same: "1" g and
// "1000" mg, "128/82" and "128 zu 82". What is no number counts as it stands.
func (p SeriesPoint) amount() string {
	factor := p.factor
	if factor == 0 {
		factor = 1
	}
	number := func(v *float64) string { return strconv.FormatFloat(*scaled(v, factor), 'g', -1, 64) }
	if first, second, ok := ParsePair(p.numbers, p.Unit); ok {
		return "=" + number(first) + "/" + number(second)
	}
	if v := ParseNumber(p.numbers); v != nil {
		return "=" + number(v)
	}
	one := 1.0
	return "~" + normalizeName(p.numbers) + "|" + number(&one)
}

// drawing says how a fact goes into the series.
type drawing struct {
	key     string // of its series: name and unit group
	name    string
	unit    *string
	factor  float64
	numbers string // the value as its numbers are read
	namedBy string // ID of the fact that names the series; "" if none does
	ofField bool   // it is the value of a field
}

// drawn returns how a fact of an entry of this kind is drawn. ok is false if it
// is not: it has no value, or the definition of the kind says so. kind is nil
// for a kind nobody defined.
//
//   - A fact without a field is drawn under its own name, unless the kind has
//     NoChart. So is one whose field the kind does not have (any more): the user
//     corrected the type.
//   - A fact with a field is drawn if the field has a chart, under the name of
//     the field or, with NameFrom, under the value of that field in the same row
//     (namedFor). None or several of them there: nobody knows what was measured.
func drawn(kind *Kind, facts []Fact, f Fact) (d drawing, ok bool) {
	if f.Value == "" {
		return drawing{}, false
	}
	if kind == nil {
		kind = &Kind{}
	}
	d = drawing{name: strings.TrimSpace(f.Name), unit: f.Unit, numbers: f.Value}
	nameKey := seriesName(f.Name)
	field, isField := kind.FieldOf(f.Field)
	switch {
	case !isField:
		if kind.NoChart {
			return drawing{}, false
		}
	case field.Chart == nil:
		return drawing{}, false
	default:
		d.ofField = true
		if trimmed(f.Unit) == nil && len(field.Units) == 1 {
			unit := field.Units[0]
			d.unit = &unit
		}
		d.numbers = pairInWords.ReplaceAllString(strings.TrimSpace(f.Value), "$1/$2")
		if field.Chart.NameFrom == "" {
			d.name = field.Name[LanguageGerman]
			nameKey = seriesName(d.name)
			break
		}
		named, ok := namedFor(facts, field.Chart.NameFrom, f.Row)
		if !ok {
			return drawing{}, false
		}
		d.name, d.namedBy = strings.TrimSpace(named.Value), named.ID
		// As it stands: the synonyms are names of lab values.
		nameKey = ownName(d.name)
	}
	group, factor := unitGroupOf(d.unit)
	d.key, d.factor = nameKey+"|"+group, factor
	return d, true
}

// namedFor returns the fact with this field that stands for the row: the only one
// in it. If no row has one, not even an empty one, it is the only one outside of
// the rows: the head of a card names the preparation, its lines only say when
// and how much.
func namedFor(facts []Fact, field string, row int) (Fact, bool) {
	inRows := slices.ContainsFunc(facts, func(f Fact) bool { return f.Field == field && f.Row != 0 })
	if !inRows {
		row = 0
	}
	return onlyInRow(facts, field, row)
}

// onlyInRow returns the fact with this field in the row, if there is exactly
// one. Row 0 are the facts outside of every row.
func onlyInRow(facts []Fact, field string, row int) (found Fact, ok bool) {
	for _, f := range facts {
		if f.Field != field || f.Row != row || strings.TrimSpace(f.Value) == "" {
			continue
		}
		if ok {
			return Fact{}, false
		}
		found, ok = f, true
	}
	return found, ok
}

// pairInWords: two numbers the way a person says them, "128 zu 82". It counts
// only for a field and only in mmHg (ParsePair).
var pairInWords = regexp.MustCompile(`^(\d+(?:[.,]\d+)?)\s+(?i:zu)\s+(\d+(?:[.,]\d+)?)$`)

// confirmedFacts: the IDs of the facts whose current value was found in the
// original or read the same by two models, without those the entry still asks
// the user to review (ReviewReasons: the second model read the value
// differently).
func confirmedFacts(e Entry) map[string]bool {
	out := map[string]bool{}
	for _, fc := range e.Verification.Fields {
		id, ok := strings.CutPrefix(fc.Field, "facts.")
		if ok && (fc.Status == FieldConfirmed || fc.Status == FieldCorrectedConfirmed) {
			out[id] = true
		}
	}
	for _, r := range ReviewReasons(e) {
		delete(out, strings.TrimPrefix(r.Field, "facts."))
	}
	return out
}

func isDate(s string) bool {
	_, err := time.Parse("2006-01-02", s)
	return err == nil
}

func scaled(v *float64, factor float64) *float64 {
	if v == nil {
		return nil
	}
	// Round away the noise of the division (14.200000000000001) to 12
	// significant digits: relative, so a very small converted value
	// (0.000012) keeps its digits; far more than any lab prints.
	r, _ := strconv.ParseFloat(strconv.FormatFloat(*v*factor, 'g', 12, 64), 64)
	return &r
}

func trimmed(s *string) *string {
	if s == nil || strings.TrimSpace(*s) == "" {
		return nil
	}
	t := strings.TrimSpace(*s)
	return &t
}

func strOrEmpty(s *string) string {
	if s == nil {
		return ""
	}
	return *s
}

// ---------------------------------------------------------------------
// Names
// ---------------------------------------------------------------------

// SeriesSynonyms maps a canonical value to the names documents print for it: the
// values with an id in the files usual_units.json of the modules (usualValue).
// Names are compared after normalizeName (lower case, single spaces). Only
// exact names are merged: a list entry is a deliberate statement that two
// spellings mean the same measurement. Never add a name that could also
// mean something else (TestSeriesSynonyms_KeepApart lists pairs that must
// stay apart, e.g. "hb" and "hba1c").
// "tg" is missing on purpose: it stands for triglycerides and for thyroglobulin.
var SeriesSynonyms = func() map[string][]string {
	m := map[string][]string{}
	for _, module := range Modules() {
		for _, v := range catalog[module].usual {
			if v.ID != "" {
				m[v.ID] = append(m[v.ID], v.Names...)
			}
		}
	}
	return m
}()

// synonymIndex: normalized name → canonical value.
var synonymIndex = func() map[string]string {
	m := map[string]string{}
	for canonical, names := range SeriesSynonyms {
		for _, n := range names {
			m[normalizeName(n)] = canonical
		}
	}
	return m
}()

var spaces = regexp.MustCompile(`\s+`)

// normalizeName: lower case, trimmed, single spaces.
func normalizeName(s string) string {
	return spaces.ReplaceAllString(strings.ToLower(strings.TrimSpace(s)), " ")
}

// seriesName is the name part of the group key: "=" and the canonical
// value of a known synonym, otherwise "~" and the normalized name. The two
// prefixes keep an unknown name from ever colliding with a known value.
func seriesName(name string) string {
	if c, ok := synonymIndex[normalizeName(name)]; ok {
		return "=" + c
	}
	return ownName(name)
}

// ownName is the name part of the group key for a name that is no synonym.
func ownName(name string) string { return "~" + normalizeName(name) }

// ---------------------------------------------------------------------
// Units
// ---------------------------------------------------------------------

// unitFactors: units that differ only by a prefix, as factor to a base
// unit per group. Converting inside a group is the same for every
// substance (g/l and g/dl, µmol/l and mmol/l). Between groups there is no
// conversion: mg/dl ↔ mmol/l would need the molar mass of the substance.
// U and IU are different groups on purpose.
var unitFactors = map[string]struct {
	group  string
	factor float64
}{
	// mass per volume, base g/l
	"g/l": {"mass", 1}, "g/dl": {"mass", 10}, "mg/dl": {"mass", 1e-2}, "mg/l": {"mass", 1e-3},
	"µg/ml": {"mass", 1e-3}, "µg/dl": {"mass", 1e-5}, "µg/l": {"mass", 1e-6}, "ng/ml": {"mass", 1e-6},
	"ng/dl": {"mass", 1e-8}, "ng/l": {"mass", 1e-9}, "pg/ml": {"mass", 1e-9},
	// amount per volume, base mol/l
	"mol/l": {"molar", 1}, "mmol/l": {"molar", 1e-3}, "µmol/l": {"molar", 1e-6},
	"nmol/l": {"molar", 1e-9}, "pmol/l": {"molar", 1e-12},
	// cells per volume, base /l
	"G/l": {"cells", 1e9}, "/nl": {"cells", 1e9}, "10^9/l": {"cells", 1e9}, "x10^9/l": {"cells", 1e9},
	"Tsd/µl": {"cells", 1e9}, "10^3/µl": {"cells", 1e9}, "T/l": {"cells", 1e12}, "/pl": {"cells", 1e12},
	"10^12/l": {"cells", 1e12}, "x10^12/l": {"cells", 1e12}, "Mio/µl": {"cells", 1e12},
	"10^6/µl": {"cells", 1e12},
	// Not "/µl": urine sediment counts cells per µl too ("Leukozyten 25 /µl"),
	// and in the group they would join the blood count ("6,5 G/l"). Per µl
	// stands for itself.
	// enzyme units per volume, base U/l
	"U/l": {"enzyme", 1}, "mU/l": {"enzyme", 1e-3}, "U/ml": {"enzyme", 1e3}, "µU/ml": {"enzyme", 1e-3},
	// mass, base g
	"g": {"weight", 1}, "mg": {"weight", 1e-3}, "µg": {"weight", 1e-6},
	// international units per volume, base IU/l
	"IU/l": {"iu", 1}, "mIU/l": {"iu", 1e-3}, "IU/ml": {"iu", 1e3}, "µIU/ml": {"iu", 1e-3},
}

// normalizeUnit: no spaces, the micro sign for both µ and μ, "u" before g,
// mol, U and IU read as µ, and the volume (after "/") in lower case. The
// numerator keeps its case: "G/l" (cells) is not "g/l" (grams).
func normalizeUnit(s string) string {
	s = strings.Join(strings.Fields(s), "")
	s = strings.ReplaceAll(s, "μ", "µ")
	s = strings.ReplaceAll(s, "×", "x")
	num, den, ok := strings.Cut(s, "/")
	for _, unit := range []string{"g", "mol", "U", "IU"} {
		if num == "u"+unit {
			num = "µ" + unit
		}
	}
	if !ok {
		return num
	}
	den = strings.ToLower(den)
	if den == "ul" {
		den = "µl"
	}
	return num + "/" + den
}

// unitGroupOf returns the group part of the key and the prefix factor of a
// unit. A known unit gives its group and factor; any other unit stands for
// itself (factor 0: never converted); no unit gives "" and 0.
func unitGroupOf(unit *string) (string, float64) {
	if unit == nil || strings.TrimSpace(*unit) == "" {
		return "", 0
	}
	n := normalizeUnit(*unit)
	if u, ok := unitFactors[n]; ok {
		return "#" + u.group, u.factor
	}
	return n, 0
}

// ---------------------------------------------------------------------
// Numbers
// ---------------------------------------------------------------------

var plainNumber = regexp.MustCompile(`^[+-]?\d+(?:[.,]\d+)?$`)

// ParseNumber reads a value printed as a plain decimal number, with "," or
// "." as decimal separator ("14,2", "14.2", "128", "-1,5"). Everything else
// gives nil: "<0,5", "negativ", "120/80", "1.234,5". A dot followed by
// exactly three digits after a non-zero integer part ("1.234") is
// ambiguous (thousands or decimals) and gives nil too.
func ParseNumber(s string) *float64 {
	s = strings.TrimSpace(strings.ReplaceAll(s, "−", "-"))
	if !plainNumber.MatchString(s) {
		return nil
	}
	if intPart, frac, ok := strings.Cut(strings.TrimLeft(s, "+-"), "."); ok && len(frac) == 3 && strings.TrimLeft(intPart, "0") != "" {
		return nil
	}
	v, err := strconv.ParseFloat(strings.Replace(s, ",", ".", 1), 64)
	if err != nil {
		return nil
	}
	return &v
}

var pairNumber = regexp.MustCompile(`^(\d+(?:[.,]\d+)?)\s*/\s*(\d+(?:[.,]\d+)?)$`)

// ParsePair reads a pair of numbers printed as "135/85" (also "135 / 85")
// when the unit is mmHg: a blood pressure, upper and lower value. Any other
// unit gives ok = false, so "1/2" or a date is never read as a pair. The
// pair is never converted (mmHg has no prefixes in unitFactors).
func ParsePair(value string, unit *string) (first, second *float64, ok bool) {
	if unit == nil || !strings.EqualFold(strings.Join(strings.Fields(*unit), ""), "mmHg") {
		return nil, nil, false
	}
	m := pairNumber.FindStringSubmatch(strings.TrimSpace(value))
	if m == nil {
		return nil, nil, false
	}
	first, second = ParseNumber(m[1]), ParseNumber(m[2])
	if first == nil || second == nil {
		return nil, nil, false
	}
	return first, second, true
}

var (
	rangeBoth  = regexp.MustCompile(`^([+-]?\d+(?:[.,]\d+)?)\s*(?:-|–|—|bis)\s*([+-]?\d+(?:[.,]\d+)?)$`)
	rangeUpper = regexp.MustCompile(`^(?:<|<=|≤)\s*([+-]?\d+(?:[.,]\d+)?)$`)
	rangeLower = regexp.MustCompile(`^(?:>|>=|≥)\s*([+-]?\d+(?:[.,]\d+)?)$`)
)

// ParseReference reads a reference range printed as "a - b" (also "–",
// "—", "bis"), "< b", "<= b", "≤ b", "> a", ">= a" or "≥ a". Anything else
// gives nil for both; the app then shows the text.
func ParseReference(ref *string) (low, high *float64) {
	if ref == nil {
		return nil, nil
	}
	s := strings.TrimSpace(strings.ReplaceAll(*ref, "−", "-"))
	if m := rangeBoth.FindStringSubmatch(s); m != nil {
		low, high = ParseNumber(m[1]), ParseNumber(m[2])
		if low == nil || high == nil || *low > *high {
			return nil, nil
		}
		return low, high
	}
	if m := rangeUpper.FindStringSubmatch(s); m != nil {
		return nil, ParseNumber(m[1])
	}
	if m := rangeLower.FindStringSubmatch(s); m != nil {
		return ParseNumber(m[1]), nil
	}
	return nil, nil
}

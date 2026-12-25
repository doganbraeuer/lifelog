package core

import (
	"slices"
	"strings"
	"testing"
	"time"
)

func ptrS(s string) *string { return &s }

// seriesLabEntry: a ready lab report with confirmed facts.
func seriesLabEntry(id, date string, facts ...Fact) Entry {
	e := Entry{ID: id, Module: "health", Type: "lab_report", DocumentDate: ptrS(date),
		ImportedAt: time.Date(2026, 12, 1, 10, 0, 0, 0, time.UTC), Status: EntryReady, Facts: facts}
	e.Verification.Status = VerificationChecked
	for _, f := range facts {
		e.Verification.Fields = append(e.Verification.Fields, FieldCheck{Field: "facts." + f.ID, Status: FieldConfirmed})
	}
	return e
}

func fact(id, name, value, unit, ref string) Fact {
	f := Fact{ID: id, Name: name, Value: value}
	if unit != "" {
		f.Unit = ptrS(unit)
	}
	if ref != "" {
		f.Reference = ptrS(ref)
	}
	return f
}

// num: the number or nil, for messages.
func num(v *float64) any {
	if v == nil {
		return nil
	}
	return *v
}

func numbers(s Series) []any {
	var out []any
	for _, p := range s.Points {
		if p.Number == nil {
			out = append(out, nil)
		} else {
			out = append(out, *p.Number)
		}
	}
	return out
}

func find(t *testing.T, all []Series, key string) Series {
	t.Helper()
	for _, s := range all {
		if s.Key == key {
			return s
		}
	}
	var keys []string
	for _, s := range all {
		keys = append(keys, s.Key)
	}
	t.Fatalf("no series %q, have %v", key, keys)
	return Series{}
}

func TestBuildSeries_SynonymsAndOrder(t *testing.T) {
	got := BuildSeries([]Entry{
		seriesLabEntry("c", "2026-10-28", fact("f1", "Hämoglobin (Hb)", "14,2", "g/dl", "13,5 - 17,5")),
		seriesLabEntry("a", "2026-01-20", fact("f3", "Hb", "13,1", "g/dl", "13,5-17,5")),
		seriesLabEntry("b", "2026-05-02", fact("f2", "HGB", "13.8", "g/dl", "")),
	})
	if len(got) != 1 {
		t.Fatalf("want one series, got %d: %+v", len(got), got)
	}
	s := got[0]
	if s.Key != "=haemoglobin|g/dl" || s.Name != "Hämoglobin (Hb)" || strOrEmpty(s.Unit) != "g/dl" {
		t.Errorf("series %q %q %q", s.Key, s.Name, strOrEmpty(s.Unit))
	}
	if !slices.Equal(numbers(s), []any{13.1, 13.8, 14.2}) {
		t.Errorf("numbers %v, want oldest first", numbers(s))
	}
	p := s.Points[0]
	if p.EntryID != "a" || p.FactID != "f3" || p.Date != "2026-01-20" || *p.Low != 13.5 || *p.High != 17.5 || p.Converted {
		t.Errorf("first point %+v", p)
	}
	if s.Points[1].Low != nil || s.Points[1].High != nil {
		t.Error("a point without a range has no band")
	}
}

// The dangerous pairs never end up in one series, even when they share the
// beginning of the name.
func TestSeriesSynonyms_KeepApart(t *testing.T) {
	for _, pair := range [][2]string{
		{"Hb", "HbA1c"}, {"Eisen", "Ferritin"}, {"LDL", "HDL"}, {"Glukose", "HbA1c"},
		{"Kreatinin", "Harnstoff"}, {"Hämoglobin", "Hämatokrit"}, {"GOT", "GPT"},
		{"Glukose", "Glukose im Urin"}, {"Leukozyten", "Leukozyten im Urin"}, {"GFR", "Kreatinin"},
	} {
		if seriesName(pair[0]) == seriesName(pair[1]) {
			t.Errorf("%q and %q in one series", pair[0], pair[1])
		}
	}
	// No name belongs to two values.
	seen := map[string]string{}
	for canonical, names := range SeriesSynonyms {
		for _, n := range names {
			if n != normalizeName(n) {
				t.Errorf("%q: write it normalized (%q)", n, normalizeName(n))
			}
			if other, ok := seen[n]; ok && other != canonical {
				t.Errorf("%q in %s and %s", n, other, canonical)
			}
			seen[n] = canonical
		}
	}
	// An unknown name stands for itself, also if it looks like a canonical
	// key.
	if seriesName("haemoglobin") != "=haemoglobin" || seriesName("Neuwert") != "~neuwert" || seriesName("=haemoglobin") == "=haemoglobin" {
		t.Error("prefix of known values")
	}
	if seriesName("  LEUKOZYTEN ") != seriesName("wbc") {
		t.Error("case and spaces")
	}
}

func TestBuildSeries_Units(t *testing.T) {
	got := BuildSeries([]Entry{
		seriesLabEntry("a", "2026-01-01", fact("f1", "Hb", "142", "g/l", "135 - 175")),
		seriesLabEntry("b", "2026-02-01", fact("f1", "Hb", "14,0", "g/dL", "13,5 - 17,5")),
		// Hb in mmol/l: another kind of unit, never converted.
		seriesLabEntry("c", "2026-03-01", fact("f1", "Hb", "8,7", "mmol/l", "")),
		seriesLabEntry("d", "2026-04-01", fact("f1", "Hb", "8,9", "mmol/l", "")),
		// Cells: G/l and /nl are the same unit.
		seriesLabEntry("e", "2026-01-01", fact("f2", "Leukozyten", "6,8", "G/l", "4,0 - 10,0")),
		seriesLabEntry("f", "2026-02-01", fact("f2", "Leukozyten", "7,1", "/nl", "")),
	})
	hb := find(t, got, "=haemoglobin|g/dL")
	if !slices.Equal(numbers(hb), []any{14.2, 14.0}) {
		t.Errorf("g/l → g/dl: %v", numbers(hb))
	}
	first := hb.Points[0]
	if !first.Converted || *first.Low != 13.5 || *first.High != 17.5 || first.Value != "142" || strOrEmpty(first.Unit) != "g/l" {
		t.Errorf("converted point %+v (value and unit stay as printed)", first)
	}
	if hb.Points[1].Converted {
		t.Error("the newest point is in the unit of the series")
	}
	molar := find(t, got, "=haemoglobin|mmol/l")
	if !slices.Equal(numbers(molar), []any{8.7, 8.9}) {
		t.Errorf("mmol/l: %v", numbers(molar))
	}
	leuko := find(t, got, "=leukocytes|/nl")
	if !slices.Equal(numbers(leuko), []any{6.8, 7.1}) || leuko.Points[0].Converted {
		t.Errorf("G/l = /nl: %v, converted %v", numbers(leuko), leuko.Points[0].Converted)
	}
}

func TestBuildSeries_WhichValuesCount(t *testing.T) {
	unconfirmed := seriesLabEntry("u", "2026-02-01", fact("f1", "CRP", "1,2", "mg/dl", ""))
	unconfirmed.Verification.Fields[0].Status = FieldUnconfirmed
	reviewed := unconfirmed
	reviewed.ID = "r"
	reviewed.DocumentDate = ptrS("2026-03-01")
	now := time.Now()
	reviewed.ReviewedAt = &now
	corrected := seriesLabEntry("k", "2026-04-01", fact("f1", "CRP", "0,8", "mg/dl", ""))
	corrected.Verification.Fields[0].Status = FieldCorrectedConfirmed
	noDate := seriesLabEntry("n", "2026-05-01", fact("f1", "CRP", "0,7", "mg/dl", ""))
	noDate.DocumentDate = nil
	failed := seriesLabEntry("x", "2026-06-01", fact("f1", "CRP", "0,6", "mg/dl", ""))
	failed.Status = EntryFailed
	first := seriesLabEntry("a", "2026-01-01", fact("f1", "CRP", "1,5", "mg/dl", ""))

	crp := find(t, BuildSeries([]Entry{unconfirmed, reviewed, corrected, noDate, failed, first}), "=crp|mg/dl")
	var ids []string
	for _, p := range crp.Points {
		ids = append(ids, p.EntryID)
	}
	if !slices.Equal(ids, []string{"a", "r", "k"}) {
		t.Errorf("points from %v, want a (confirmed), r (reviewed), k (corrected and confirmed)", ids)
	}
}

// A value in the original that the second model read differently waits for its
// review; one that both read the same, or that the user corrected, does not.
func TestBuildSeries_ReadDifferently(t *testing.T) {
	photo := func(id, date, value string, agreed ...string) Entry {
		e := seriesLabEntry(id, date, fact("f1", "CRP", value, "mg/dl", ""))
		e.Verification.Source = SourceOCR
		e.Verification.CrossCheck = &CrossCheck{Agreed: agreed}
		return e
	}
	same := photo("same", "2026-01-01", "0,8", "facts.f1")
	differs := photo("differs", "2026-02-01", "13,1")
	corrected := photo("corrected", "2026-03-01", "1,2")
	corrected.Verification.Fields[0].Status = FieldCorrectedConfirmed

	points := func(entries ...Entry) (ids []string) {
		for _, p := range find(t, BuildSeries(entries), "=crp|mg/dl").Points {
			ids = append(ids, p.EntryID)
		}
		return ids
	}
	if got := points(same, differs, corrected); !slices.Equal(got, []string{"same", "corrected"}) {
		t.Errorf("before the review: points from %v, want same and corrected", got)
	}
	differs.ReviewedAt = &checkTime
	if got := points(same, differs, corrected); !slices.Equal(got, []string{"same", "differs", "corrected"}) {
		t.Errorf("after the review: points from %v, want all three", got)
	}
}

// A fact read without a value is no point, not even in a reviewed entry, and
// does not make another one ambiguous.
func TestBuildSeries_FactWithoutValue(t *testing.T) {
	a := seriesLabEntry("a", "2026-01-01", fact("f1", "Glukose", "", "mg/dl", ""), fact("f2", "Glukose", "92", "mg/dl", ""))
	b := seriesLabEntry("b", "2026-02-01", fact("f1", "Glukose", "95", "mg/dl", ""))
	c := seriesLabEntry("c", "2026-03-01", fact("f1", "Glukose", "", "mg/dl", ""))
	a.ReviewedAt, c.ReviewedAt = &checkTime, &checkTime
	if got := numbers(find(t, BuildSeries([]Entry{a, b, c}), "=glucose|mg/dl")); !slices.Equal(got, []any{92.0, 95.0}) {
		t.Errorf("points %v, want 92 and 95", got)
	}
}

func TestBuildSeries_OnePointAndTexts(t *testing.T) {
	got := BuildSeries([]Entry{
		seriesLabEntry("a", "2026-01-01", fact("f1", "CRP", "<0,5", "mg/dl", "< 0,5"), fact("f2", "Ferritin", "80", "ng/ml", "")),
		seriesLabEntry("b", "2026-02-01", fact("f1", "CRP", "0,9", "mg/dl", "< 0,5")),
	})
	if len(got) != 1 {
		t.Fatalf("Ferritin has one point and is left out; got %d series", len(got))
	}
	if !slices.Equal(numbers(got[0]), []any{nil, 0.9}) {
		t.Errorf("„<0,5“ is no number: %v", numbers(got[0]))
	}
	if p := got[0].Points[0]; p.Low != nil || *p.High != 0.5 {
		t.Errorf("„< 0,5“ → only high: %+v", p)
	}
	if BuildSeries(nil) == nil {
		t.Error("never nil")
	}
}

func TestBuildSeries_SortedByName(t *testing.T) {
	var entries []Entry
	for i, d := range []string{"2026-01-01", "2026-02-01"} {
		id := string(rune('a' + i))
		entries = append(entries, seriesLabEntry(id, d,
			fact("f1", "Kalium", "4", "mmol/l", ""), fact("f2", "crp", "1", "mg/dl", ""), fact("f3", "Natrium", "140", "mmol/l", "")))
	}
	var names []string
	for _, s := range BuildSeries(entries) {
		names = append(names, s.Name)
	}
	if !slices.Equal(names, []string{"crp", "Kalium", "Natrium"}) {
		t.Errorf("order %v", names)
	}
}

// Blood pressure „135/85“ in mmHg: two numbers, upper and lower value.
func TestBuildSeries_BloodPressure(t *testing.T) {
	got := BuildSeries([]Entry{
		seriesLabEntry("a", "2026-09-02", fact("f1", "Blutdruck", "128/82", "mmHg", "")),
		seriesLabEntry("b", "2026-11-05", fact("f1", "Blutdruck", "135 / 85", "mmHg", "")),
	})
	bp := find(t, got, "=blood_pressure|mmHg")
	if !slices.Equal(numbers(bp), []any{128.0, 135.0}) {
		t.Errorf("upper values %v", numbers(bp))
	}
	if *bp.Points[0].Number2 != 82 || *bp.Points[1].Number2 != 85 {
		t.Errorf("lower values %v, %v", *bp.Points[0].Number2, *bp.Points[1].Number2)
	}
}

// A pair has no band (API.md 3.32): low and high stay nil whatever the
// reference says; the reference itself stays as printed.
func TestBuildSeries_PairHasNoBand(t *testing.T) {
	refs := []string{"100 - 140", "< 140", "<140/90"}
	got := BuildSeries([]Entry{
		seriesLabEntry("a", "2026-09-02", fact("f1", "Blutdruck", "128/82", "mmHg", refs[0])),
		seriesLabEntry("b", "2026-10-02", fact("f1", "Blutdruck", "135/85", "mmHg", refs[1])),
		seriesLabEntry("c", "2026-11-05", fact("f1", "Blutdruck", "130/80", "mmHg", refs[2])),
	})
	bp := find(t, got, "=blood_pressure|mmHg")
	if !slices.Equal(numbers(bp), []any{128.0, 135.0, 130.0}) {
		t.Errorf("upper values %v", numbers(bp))
	}
	for i, p := range bp.Points {
		if p.Number2 == nil {
			t.Errorf("%s: no lower value", p.EntryID)
		}
		if p.Low != nil || p.High != nil {
			t.Errorf("%s: a pair has no band, got low %v high %v", p.EntryID, num(p.Low), num(p.High))
		}
		if strOrEmpty(p.Reference) != refs[i] {
			t.Errorf("%s: reference %q, want %q as printed", p.EntryID, strOrEmpty(p.Reference), refs[i])
		}
	}
}

// Two facts of one entry in one series leave out both, also when only one
// of them is checked: the unchecked one still makes the entry ambiguous.
func TestBuildSeries_AmbiguousCountsUncheckedFacts(t *testing.T) {
	mixed := seriesLabEntry("a", "2026-01-01",
		fact("f1", "Glukose", "11", "mg/dl", ""), fact("f2", "Glukose", "12", "mg/dl", ""))
	mixed.Verification.Fields[1].Status = FieldUnconfirmed
	reviewed := seriesLabEntry("r", "2026-01-15",
		fact("f1", "Glukose", "13", "mg/dl", ""), fact("f2", "Glukose", "14", "mg/dl", ""))
	for i := range reviewed.Verification.Fields {
		reviewed.Verification.Fields[i].Status = FieldUnconfirmed
	}
	now := time.Now()
	reviewed.ReviewedAt = &now
	b := seriesLabEntry("b", "2026-02-01", fact("f1", "Glukose", "95", "mg/dl", ""))
	c := seriesLabEntry("c", "2026-03-01", fact("f1", "Glukose", "98", "mg/dl", ""))

	glucose := find(t, BuildSeries([]Entry{mixed, reviewed, b, c}), "=glucose|mg/dl")
	var ids []string
	for _, p := range glucose.Points {
		ids = append(ids, p.EntryID)
	}
	if !slices.Equal(ids, []string{"b", "c"}) {
		t.Errorf("points from %v, want b and c (a and r have two values in the series: ambiguous)", ids)
	}
}

func TestParsePair(t *testing.T) {
	mmHg, kg := ptrS("mmHg"), ptrS("kg")
	if a, b, ok := ParsePair("120/80", ptrS(" mmhg ")); !ok || *a != 120 || *b != 80 {
		t.Errorf("120/80 mmhg: %v %v %v", a, b, ok)
	}
	for _, c := range []struct {
		value string
		unit  *string
	}{
		{"120/80", kg}, {"120/80", nil}, {"1/2", ptrS("Tbl")}, {"120", mmHg},
		{"120/80/60", mmHg}, {"<120/80", mmHg}, {"120-80", mmHg},
	} {
		if _, _, ok := ParsePair(c.value, c.unit); ok {
			t.Errorf("%q %v must not be a pair", c.value, c.unit)
		}
	}
}

// Dylan's review of #67: blood and urine in one report, „TG“, prescriptions,
// „RR“, issuer, small converted values.
func TestBuildSeries_ReviewPoints(t *testing.T) {
	// A blood count and a urine status in one report: „Leukozyten“ twice.
	// /µl is not in the group of G/l, so the urine value stands apart; the
	// report still gives no point for G/l if it had two of those.
	both := seriesLabEntry("a", "2026-01-01",
		fact("f1", "Leukozyten", "6,5", "G/l", ""), fact("f2", "Leukozyten", "25", "/µl", ""))
	twice := seriesLabEntry("b", "2026-02-01",
		fact("f1", "Leukozyten", "6,9", "G/l", ""), fact("f2", "Leukozyten", "7,0", "/nl", ""))
	third := seriesLabEntry("c", "2026-03-01", fact("f1", "Leukozyten", "7,2", "G/l", ""))
	urine := seriesLabEntry("d", "2026-03-01", fact("f1", "Leukozyten", "10", "/µl", ""))
	got := BuildSeries([]Entry{both, twice, third, urine})
	blood := find(t, got, "=leukocytes|G/l")
	var ids []string
	for _, p := range blood.Points {
		ids = append(ids, p.EntryID)
	}
	if !slices.Equal(ids, []string{"a", "c"}) {
		t.Errorf("blood count from %v, want a and c (b has two values: ambiguous, left out)", ids)
	}
	if !slices.Equal(numbers(find(t, got, "=leukocytes|/µl")), []any{25.0, 10.0}) {
		t.Error("urine /µl is its own series")
	}

	// „TG“ (also thyroglobulin) never joins the triglycerides.
	if seriesName("TG") == seriesName("Triglyceride") {
		t.Error("TG and Triglyceride in one series")
	}
	// „RR“ is blood pressure.
	if seriesName("RR") != seriesName("Blutdruck") {
		t.Error("RR is not Blutdruck")
	}

	// Prescriptions give no points.
	rx := func(id, date string) Entry {
		e := seriesLabEntry(id, date, fact("f1", "Ibuprofen", "400", "mg", ""))
		e.Type = TypePrescription
		return e
	}
	if got := BuildSeries([]Entry{rx("x", "2026-01-01"), rx("y", "2026-02-01")}); len(got) != 0 {
		t.Errorf("prescriptions gave %d series", len(got))
	}

	// The issuer comes along; a tiny converted value keeps its digits.
	issued := seriesLabEntry("i", "2026-01-01", fact("f1", "Vitamin B12", "0,012", "µg/l", ""))
	issued.Issuer = ptrS("Labor Muster GmbH")
	later := seriesLabEntry("j", "2026-02-01", fact("f1", "Vitamin B12", "250", "pg/ml", ""))
	b12 := find(t, BuildSeries([]Entry{issued, later}), "=vitamin_b12|pg/ml")
	if strOrEmpty(b12.Points[0].Issuer) != "Labor Muster GmbH" || b12.Points[1].Issuer != nil {
		t.Errorf("issuer %v / %v", b12.Points[0].Issuer, b12.Points[1].Issuer)
	}
	if *b12.Points[0].Number != 12 {
		t.Errorf("0,012 µg/l = %v pg/ml, want 12", *b12.Points[0].Number)
	}
}

func TestScaled_Relative(t *testing.T) {
	for _, c := range []struct{ v, f, want float64 }{
		{142, 0.1, 14.2}, {0.000012, 1e-3, 0.000000012}, {1.23456789e-7, 1, 1.23456789e-7},
	} {
		if got := *scaled(&c.v, c.f); got != c.want {
			t.Errorf("%v × %v = %v, want %v", c.v, c.f, got, c.want)
		}
	}
}

func TestParseNumber(t *testing.T) {
	for in, want := range map[string]any{
		"14,2": 14.2, "14.2": 14.2, "128": 128.0, "-1,5": -1.5, " 6,8 ": 6.8, "0.123": 0.123, "1,234": 1.234, "−2": -2.0,
		"<0,5": nil, ">90": nil, "negativ": nil, "+": nil, "120/80": nil, "1.234,5": nil, "1.234": nil, "": nil, "14,2 g/dl": nil, "1,2,3": nil,
	} {
		got := ParseNumber(in)
		if (got == nil) != (want == nil) || got != nil && *got != want.(float64) {
			t.Errorf("ParseNumber(%q) = %v, want %v", in, got, want)
		}
	}
}

func TestParseReference(t *testing.T) {
	f := func(v *float64) any {
		if v == nil {
			return nil
		}
		return *v
	}
	for in, want := range map[string][2]any{
		"13,5 - 17,5": {13.5, 17.5}, "13,5-17,5": {13.5, 17.5}, "4,0 – 10,0": {4.0, 10.0}, "4 bis 10": {4.0, 10.0},
		"-2 - 2": {-2.0, 2.0}, "< 0,5": {nil, 0.5}, "<=5": {nil, 5.0}, "≤ 5": {nil, 5.0}, "> 60": {60.0, nil}, "≥60": {60.0, nil},
		"negativ": {nil, nil}, "siehe Befund": {nil, nil}, "10 - 4": {nil, nil}, "1.000 - 2.000": {nil, nil},
	} {
		low, high := ParseReference(ptrS(in))
		if f(low) != want[0] || f(high) != want[1] {
			t.Errorf("ParseReference(%q) = %v, %v; want %v", in, f(low), f(high), want)
		}
	}
	if l, h := ParseReference(nil); l != nil || h != nil {
		t.Error("nil")
	}
}

func TestNormalizeUnit(t *testing.T) {
	for in, want := range map[string]string{
		"g/dL": "g/dl", " mg / dl ": "mg/dl", "μmol/l": "µmol/l", "umol/L": "µmol/l", "ug/l": "µg/l",
		"G/l": "G/l", "x 10^9/L": "x10^9/l", "/ul": "/µl", "uU/ml": "µU/ml", "%": "%",
	} {
		if got := normalizeUnit(in); got != want {
			t.Errorf("normalizeUnit(%q) = %q, want %q", in, got, want)
		}
	}
	if g1, _ := unitGroupOf(ptrS("G/l")); g1 == func() string { g, _ := unitGroupOf(ptrS("g/l")); return g }() {
		t.Error("G/l (cells) is not g/l (grams)")
	}
	if g, f := unitGroupOf(ptrS("%")); g != "%" || f != 0 {
		t.Errorf("unknown unit: %q %v", g, f)
	}
	if !strings.HasPrefix(func() string { g, _ := unitGroupOf(ptrS("mmol/l")); return g }(), "#") {
		t.Error("known unit group")
	}
}

package core

import (
	"strings"
	"testing"
)

// One name in two parts of a report (verification_part.go).

const (
	bloodRows = "Leukozyten  6,3  G/l  4,0 - 10,0|Hämoglobin  13,9  g/dl  13,5 - 17,5"
	urineRows = "Leukozyten  negativ|Eiweiß  negativ"
	twoParts  = "Blutbild|" + bloodRows + "|Harn|" + urineRows
)

// said is a fact with what the model says it refers to, named as the upload does it.
func said(name, value, unit, context string) Fact {
	name, context = inContext("health", name, context, "")
	f := Fact{ID: "f1", Name: name, Value: value, Context: context}
	if unit != "" {
		f.Unit = ptr(unit)
	}
	return f
}

func TestVerify_SameNameInTwoParts(t *testing.T) {
	blood := func(context string) Fact { return said("Leukozyten", "6,3", "G/l", context) }
	urine := func(context string) Fact { return said("Leukozyten", "negativ", "", context) }
	count := func(context string) Fact { return said("Leukozyten", "25", "/µl", context) }
	strip := "Blutbild|" + bloodRows + "|Harn|Leukozyten  25  /µl  0 - 10|Eiweiß  negativ"
	chemistry := "Harn|Leukozyten  negativ|Klinische Chemie|Leukozyten  6,3  G/l"
	sentence := "Der Harn wurde am 12.01.2026 untersucht.|Leukozyten  6,3  G/l|Leukozyten  negativ"
	columns := "Blutbild  Ergebnis  Einheit  Referenz|" + bloodRows + "|Harn  Ergebnis  Einheit  Referenz|" + urineRows
	for _, c := range []struct {
		name, rows string
		fact       Fact
		want       bool
	}{
		{"blood", twoParts, blood("blood"), true},
		{"urine", twoParts, urine("urine"), true},
		{"blood as urine", twoParts, blood("urine"), false},
		{"urine as blood", twoParts, urine("blood"), false},
		{"other material", twoParts, blood("other"), false},
		{"blood, nothing said", twoParts, blood(""), false},
		{"urine, nothing said", twoParts, urine(""), false},
		{"blood, said that the document does not say", twoParts, blood("none"), false},

		{"number in both, blood", strip, blood("blood"), true},
		{"number in both, urine", strip, count("urine"), true},
		{"number in both, blood as urine", strip, blood("urine"), false},
		{"number in both, urine as blood", strip, count("blood"), false},
		{"number of the other part, blood", strip, said("Leukozyten", "25", "G/l", "blood"), false},

		{"no title above the blood, blood", bloodRows + "|Harn|" + urineRows, blood("blood"), true},
		{"no title above the blood, urine", bloodRows + "|Harn|" + urineRows, urine("urine"), true},
		{"no title above the blood, blood as urine", bloodRows + "|Harn|" + urineRows, blood("urine"), false},
		{"no title above the blood, urine as blood", bloodRows + "|Harn|" + urineRows, urine("blood"), false},
		{"no title above the blood, said that the document does not say", bloodRows + "|Harn|" + urineRows, blood("none"), false},
		{"no title above the urine, blood", "Blutbild|" + bloodRows + "|" + urineRows, blood("blood"), false},
		{"no title above the urine, urine", "Blutbild|" + bloodRows + "|" + urineRows, urine("urine"), false},

		{"no title above the urine in front, urine", urineRows + "|Blutbild|" + bloodRows, urine("urine"), false},
		{"no title above the urine in front, urine as blood", urineRows + "|Blutbild|" + bloodRows, urine("blood"), false},

		{"urine first, blood", "Harn|" + urineRows + "|Blutbild|" + bloodRows, blood("blood"), true},
		{"urine first, urine", "Harn|" + urineRows + "|Blutbild|" + bloodRows, urine("urine"), true},
		{"urine first, blood as urine", "Harn|" + urineRows + "|Blutbild|" + bloodRows, blood("urine"), false},
		{"urine first, urine as blood", "Harn|" + urineRows + "|Blutbild|" + bloodRows, urine("blood"), false},

		{"a title without a known word, blood", chemistry, blood("blood"), true},
		{"a title without a known word, blood as urine", chemistry, blood("urine"), false},
		{"a title without a known word, urine as blood", chemistry, urine("blood"), false},

		{"a sentence, blood", sentence, blood("blood"), false},
		{"a sentence, blood as urine", sentence, blood("urine"), false},
		{"a sentence, urine", sentence, urine("urine"), false},

		{"titles of columns beside, blood", columns, blood("blood"), true},
		{"titles of columns beside, urine", columns, urine("urine"), true},
		{"titles of columns beside, urine as blood", columns, urine("blood"), false},

		// A row of the strip is no title, also if its name is the word of another part.
		{"a row called Blut, urine", "Blutbild|" + bloodRows + "|Harn|Blut  negativ|" + urineRows, urine("urine"), true},
		{"a row called Blut, urine as blood", "Blutbild|" + bloodRows + "|Harn|Blut  negativ|" + urineRows, urine("blood"), false},
		{"a wrapped name ends no more than its part", "Blutbild|" + bloodRows + "|Harn|Spezifisches|Gewicht  1,015|" + urineRows, urine("blood"), false},

		{"blood alone as the title, blood", "Blut|" + bloodRows + "|Harn|" + urineRows, blood("blood"), true},
		{"dense rows, urine as blood", "Leukozyten 6,3 G/l|Harn|Blut negativ|Leukozyten negativ", urine("blood"), false},
		{"both in one title, blood as urine", "Material: Blut, Harn|" + bloodRows + "|Teststreifen im Harn vom 12.01.2026|" + urineRows, blood("urine"), false},
		{"a title with a date, blood as urine", "Harn vom 12.01.2026|" + urineRows + "|Harnsediment|Epithelien  wenige|Blutbild vom 12.01.2026|" + bloodRows, blood("urine"), false},

		// What ends a part or not.
		{"a compound as the title", "Blutbild|" + bloodRows + "|Harnstatus|" + urineRows, urine("urine"), true},
		{"a title with a hyphen", "Blutbild|" + bloodRows + "|Harn-Status|" + urineRows, urine("urine"), true},
		{"a row above without a number", "Blutbild|" + bloodRows + "|Harn|Eiweiß  negativ|Leukozyten  negativ", urine("urine"), true},
		{"a dense row above with a number", "Blutbild|" + bloodRows + "|Harn|Eiweiß 12mg/dl|Leukozyten  negativ", urine("urine"), true},
		{"a remark of many words", "Blutbild|" + bloodRows + "|Harn|Mittelstrahl nach Angabe der Station|" + urineRows, urine("urine"), true},
		{"a remark with a period", "Blutbild|" + bloodRows + "|Harn|Klar, hellgelb.|" + urineRows, urine("urine"), true},
		{"two parts in one title, blood as urine", "Blutbild und Harn|" + bloodRows + "|Klinische Chemie|" + urineRows, blood("urine"), false},

		{"a name that stands once", "Harn|Leukozyten  6,3  G/l", blood("blood"), true},
		{"a name that stands once, other part", "Harn|Leukozyten  6,3  G/l", blood("urine"), true},
	} {
		for source, page := range map[string]OCRResult{"text": tablePage(c.rows), "scan": scannedTable(c.rows)} {
			if got := confirmsInHealth(t, page, c.fact); got != c.want {
				t.Errorf("%s, %s: confirmed = %v, want %v", c.name, source, got, c.want)
			}
		}
	}
}

// A title the OCR lost or misread. One reading with the titles is enough, unless another
// one shows two numbers for the name (readingsDisagree). The other part never counts.
func TestVerify_PartsInSeveralReadings(t *testing.T) {
	lost := strings.Replace(twoParts, "|Harn|", "|", 1)
	misread := strings.Replace(twoParts, "|Harn|", "|Ham|", 1)
	lostValue := strings.Replace(twoParts, "6,3  G/l  4,0", "4,0", 1)
	for _, c := range []struct {
		name         string
		readings     []string
		blood, urine bool
	}{
		{"every title", []string{twoParts, twoParts, twoParts}, true, true},
		{"lost in one", []string{twoParts, twoParts, lost}, false, true},
		{"lost in the first", []string{lost, twoParts, twoParts}, false, true},
		{"lost in all", []string{lost, lost, lost}, false, false},
		{"misread in one", []string{twoParts, twoParts, misread}, true, true},
		{"misread in all", []string{misread, misread, misread}, true, true},
		{"blood value lost in the first", []string{lostValue, twoParts, twoParts}, true, true},
	} {
		page := scannedTable(c.readings[0])
		for _, rows := range c.readings[1:] {
			page.More = append(page.More, scannedTable(rows).Words)
		}
		for _, q := range []struct {
			value, unit, context string
			want                 bool
		}{
			{"6,3", "G/l", "blood", c.blood}, {"negativ", "", "urine", c.urine},
			{"6,3", "G/l", "urine", false}, {"negativ", "", "blood", false},
		} {
			if got := confirmsInHealth(t, page, said("Leukozyten", q.value, q.unit, q.context)); got != q.want {
				t.Errorf("%s: %s as %s: confirmed = %v, want %v", c.name, q.value, q.context, got, q.want)
			}
		}
	}
}

// Only the OCR reads "Harn" as "Ham"; the text of a PDF says what it says.
func TestVerify_MisreadTitleOnlyOnScan(t *testing.T) {
	page := tablePage(strings.Replace(twoParts, "|Harn|", "|Ham|", 1))
	if confirmsInHealth(t, page, said("Leukozyten", "negativ", "", "urine")) {
		t.Error("Ham counts as Harn in the text of a PDF")
	}
}

// The first reading lost the value of the blood, so there the name has one result.
func TestVerify_OtherPartInOneReading(t *testing.T) {
	for _, c := range []struct {
		title, context string
		want           bool
	}{
		{"Harn", "urine", true}, {"Harn", "blood", false},
		{"Harn vom 12.01.2026", "blood", false},
		{"Harn", "", true}, {"Harn", "none", true}, // nothing said: as it is without titles
	} {
		page := scannedTable("Blutbild|Leukozyten  4,0 - 10,0|" + c.title + "|" + urineRows)
		page.More = [][]OCRWord{scannedTable("Blutbild|" + bloodRows + "|" + c.title + "|" + urineRows).Words}
		if got := confirmsInHealth(t, page, said("Leukozyten", "negativ", "", c.context)); got != c.want {
			t.Errorf("below %s as %q: confirmed = %v, want %v", c.title, c.context, got, c.want)
		}
	}
}

func confirmsInHealth(t *testing.T, r OCRResult, f Fact) bool {
	t.Helper()
	v := Verify(Entry{Module: "health", Type: "lab_report", Facts: []Fact{f}}, r, checkTime)
	return field(t, v, "facts.f1").Status == FieldConfirmed
}

// scannedTable is tablePage as the OCR reads it.
func scannedTable(rows string) OCRResult {
	r := tablePage(rows)
	r.Pages[0].Source = SourceOCR
	for i := range r.Words {
		r.Words[i].Source = SourceOCR
	}
	return r
}

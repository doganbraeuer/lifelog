package core

import (
	"fmt"
	"math"
	"regexp"
	"slices"
	"strings"
	"sync"
	"time"
	"unicode/utf8"
)

// Values of Verification and FieldCheck (docs/API.md, section 2,
// verification).
const (
	VerificationChecked   = "checked"
	VerificationUnchecked = "unchecked"

	FieldConfirmed   = "confirmed"
	FieldUnconfirmed = "unconfirmed"
	// The user corrected the field; the corrected value was (not) found.
	FieldCorrectedConfirmed   = "corrected_confirmed"
	FieldCorrectedUnconfirmed = "corrected_unconfirmed"

	SourcePDFText = "pdf_text" // PDF page with a text layer: words read from the PDF itself
	SourceOCR     = "ocr"      // photo or PDF page without a text layer: OCR
	SourceText    = "text"     // text import: compared against the entered text
	SourceMixed   = "mixed"    // only for the entry: a PDF whose pages used pdf_text and ocr

	ReasonOCRUnavailable      = "ocr_unavailable"       // OCR switched off or not installed
	ReasonOCRFailed           = "ocr_failed"            // error or time limit
	ReasonUnsupportedFileType = "unsupported_file_type" // e.g. HEIC
	ReasonTooManyPages        = "too_many_pages"        // PDF over the page limit
	ReasonImageTooLarge       = "image_too_large"       // image over the pixel limit, not decoded
	ReasonNoText              = "no_text"               // OCR found no text at all
	ReasonNotRun              = "not_run"               // entry from before verification existed
)

const (
	// maxLocations: at most this many locations per field, best first.
	maxLocations = 3
	// unitWindow: the unit must start within this many words after the
	// value. Room for a flag like "H" or "*" in between.
	unitWindow = 3
	// shortValueChars: a value without a unit that is at most this long
	// (e.g. "98") only counts in the line of the fact's name.
	shortValueChars = 3
)

// Verification is the check of an entry's recognized values by a second
// reader (OCR, or the entered text for a text import).
type Verification struct {
	Status    string     // VerificationChecked or VerificationUnchecked
	Reason    string     // only for unchecked, e.g. ReasonOCRFailed
	Source    string     // SourcePDFText, SourceOCR, SourceText or SourceMixed; empty for unchecked
	Engine    string     // e.g. "pdftotext 26.11.0"; empty for text and unchecked
	CheckedAt *time.Time // nil for unchecked
	Confirmed int        // fields whose current value was found (also corrected ones)
	Corrected int        // fields the user corrected
	Total     int
	Fields    []FieldCheck // never nil
	// NameRowRule: true if Verify looked for every value only in the row of
	// its name (findFactNameRow, verification_namerow.go). Only then can a
	// digital PDF (pdf_text) count as needing no review (ReviewReasons,
	// rule 3). Verify sets it since 2026-12-03 (plan item F); VerifyText does
	// not (an entered text has no rows). Entries checked before keep false
	// until ocrcheck -recheck -write. Stored, not part of the API response.
	NameRowRule bool
	// CrossCheck: what a second reading model read the same (crosscheck.go);
	// nil if there was none (PDF with a text layer, text import, no second
	// model, or the second model was unavailable). Verify takes it over
	// from the entry's previous verification, so a later check keeps it.
	CrossCheck *CrossCheck
}

// MatchPercent is Confirmed/Total in percent, rounded. nil if the entry is
// unchecked or no field was checked.
func (v Verification) MatchPercent() *int {
	if v.Status != VerificationChecked || v.Total == 0 {
		return nil
	}
	p := int(math.Round(float64(v.Confirmed) * 100 / float64(v.Total)))
	return &p
}

// FieldCheck is the result for one field.
type FieldCheck struct {
	Field      string // "documentDate", "issuer" or "facts.<id>"
	Status     string // FieldConfirmed, FieldUnconfirmed, FieldCorrectedConfirmed or FieldCorrectedUnconfirmed
	Source     string // how it was found: source of the first location; empty if not found
	Confidence *int   // lowest OCR confidence of the matched OCR words; nil if there are none
	Locations  []Location
	// Recognized: the check of the recognized value, kept while the field is
	// corrected but its new value could not be searched, because the words
	// of the original were missing (VerifyWithoutWords). Setting the field
	// back to the recognized value restores it; Verify drops it. nil
	// otherwise. Stored, not part of the API response.
	Recognized *FieldCheck
}

// Location is a place in the original: a rectangle on a page (file) or a
// range in the full text (text import, Page 0).
type Location struct {
	Page       int // starting at 1; 0 = range in the text
	Box        Box
	Start, End int // code points, End exclusive (only if Page is 0)
}

// Unchecked is the verification of an entry that could not be checked.
func Unchecked(reason string) Verification {
	return Verification{Status: VerificationUnchecked, Reason: reason, Fields: []FieldCheck{}}
}

// UncheckedAfter is Unchecked for an entry checked before: it keeps the
// cross-check of prev, the entry's previous verification. The cross-check
// is made once at upload and cannot be made again; a later check that
// finds text (PATCH, Verifier, ocrcheck -recheck) uses it again (Verify).
func UncheckedAfter(prev Verification, reason string) Verification {
	v := Unchecked(reason)
	v.CrossCheck = prev.CrossCheck
	return v
}

// Verify checks the entry's current values against what was read from the
// file. If nothing was read at all, the entry counts as unchecked
// (ReasonNoText): a blank page says nothing about whether the values are
// right. Its cross-check stays (UncheckedAfter).
//
// The words are first arranged in visual rows (arrangeRows), so a table
// row counts as one line even if the program read it column by column.
func Verify(e Entry, r OCRResult, now time.Time) Verification {
	d := newReadings(e, r)
	if d == nil {
		return UncheckedAfter(e.Verification, ReasonNoText)
	}
	return d.verify(e, d.source(), r.Engine, now)
}

// newReadings returns the readings of the file (OCRResult.More), the first one
// with text as the document and the others in its field more; nil if nothing was
// read at all. Facts are checked by the strict rule (NameRowRule).
func newReadings(e Entry, r OCRResult) *document {
	rules := rulesFor(e)
	var readings []*document
	for _, words := range append([][]OCRWord{r.Words}, r.More...) {
		if d := newDocument(arrangeRows(words), false, rules); len(d.tokens) > 0 {
			d.nameRow = true
			readings = append(readings, d)
		}
	}
	if len(readings) == 0 {
		return nil
	}
	leading := leadingColumns(readings)
	for _, r := range readings {
		r.leading, r.file = leading, readings
	}
	readings[0].more = readings[1:]
	return readings[0]
}

// source of the whole document: the one source of all words, or
// SourceMixed if a PDF used its text layer on some pages and OCR on others.
func (d *document) source() string {
	source := ""
	for _, t := range d.tokens {
		switch s := d.words[t.word].Source; {
		case source == "":
			source = s
		case s != source:
			return SourceMixed
		}
	}
	return source
}

// VerifyText checks the entry's values against its full text (text import).
func VerifyText(e Entry, now time.Time) Verification {
	return newDocument(WordsFromText(e.FullText), true, rulesFor(e)).verify(e, SourceText, "", now)
}

// token is a word in normalized form. Words whose normalized form is empty
// (lone punctuation) get no token.
type token struct {
	key  string
	word int    // index into document.words
	unit string // the word as a unit the OCR may have misread (readUnit)
}

// document is the text a value is searched in.
type document struct {
	words  []OCRWord
	tokens []token
	text   bool // text import: locations are ranges, no confidence
	scan   bool // words of it were read by OCR
	// nameRow: facts are checked by the strict rule (findFactNameRow) and
	// the result carries NameRowRule. Files only.
	nameRow bool
	rules   *checkRules     // of the module of the entry
	more    []*document     // further readings of the same file (OCRResult.More)
	file    []*document     // all readings of it, this one too; nil for a text
	leading []leadingColumn // of all readings
	// usual: the units that are usual for the name the document is read for, and what its
	// words count as by them (forName). Empty: the module has no table, or not this name.
	usual []*usualUnit
	reads []usualRead
}

func newDocument(words []OCRWord, text bool, rules *checkRules) *document {
	d := &document{words: words, text: text, rules: rules}
	for i, w := range words {
		d.scan = d.scan || w.Source == SourceOCR
		k := normalizeWord(w.Text)
		if k == "" {
			continue
		}
		star := !text && starNumber.MatchString(k)
		if star {
			k = strings.TrimLeft(k, "*")
		}
		d.tokens = append(d.tokens, token{key: k, word: i, unit: readUnit(w)})
		if star { // as if it stood behind the number, where most print it
			d.tokens = append(d.tokens, token{key: "*", word: i})
		}
	}
	return d
}

// starNumber: a mark of the lab printed right before the number: "*6.2", "*6%",
// "*15mg/l". Not a power ("*10^9/l"), nor a whole number alone: "*1" is a footnote.
var starNumber = regexp.MustCompile(`^\*{1,2}(\d+\.\d+(%|\pL.*)?|\d+(%|\pL+/\pL.*))$`)

// match is a run of tokens, first and last inclusive.
type match struct{ first, last int }

func (d *document) verify(e Entry, source, engine string, now time.Time) Verification {
	at := now.UTC()
	v := Verification{
		Status:      VerificationChecked,
		Source:      source,
		Engine:      engine,
		CheckedAt:   &at,
		Fields:      []FieldCheck{},
		NameRowRule: d.nameRow,
		CrossCheck:  e.Verification.CrossCheck,
	}
	add := func(field string, by *document, best, all []match, open bool) {
		fc := by.fieldCheck(field, best, all)
		// Not found in the original, but the second model read exactly
		// this value: confirmed by the model. Not for a corrected field:
		// the models agreed on the value before the correction. Nor if it is
		// open what the value is: both models look at the same unclear dash
		// (signOpen), or both read none.
		if fc.Status == FieldUnconfirmed && !corrected(e, field) && !open && v.CrossCheck.agreed(field) {
			fc.Status = FieldConfirmed
			fc.Source = SourceModel
		}
		if corrected(e, field) {
			if fc.Status == FieldConfirmed {
				fc.Status = FieldCorrectedConfirmed
			} else {
				fc.Status = FieldCorrectedUnconfirmed
			}
		}
		v.Fields = append(v.Fields, fc)
	}
	// A date the backend set from the import day is not in the text, so it is
	// not checked at all (like a date set to null): no red "not found" for a
	// value nobody read (API.md, verification).
	if e.DocumentDate != nil && e.DocumentDateSource != DateSourceImport {
		by, _, all := d.inAnyReading(func(r *document) (best, all []match) {
			all = r.findDate(*e.DocumentDate)
			return all, all
		})
		if d.text {
			// An entered text often says "gestern" instead of the date; the
			// model resolves it against the import day (API.md 3.1).
			for _, w := range RelativeDateWords(*e.DocumentDate, e.ImportedAt) {
				all = append(all, d.find(normalizeKey(w))...)
			}
			all = append(all, d.findEnglishDate(*e.DocumentDate, e.ImportedAt)...)
			all = sortedUnique(all)
		}
		add("documentDate", by, head(all), all, false)
	}
	if e.Issuer != nil {
		by, best, all := d.inAnyReading(func(r *document) (best, all []match) { return r.findIssuer(*e.Issuer) })
		add("issuer", by, best, all, false)
	}
	var values *valueCheck
	if d.nameRow {
		values = newValueCheck(e, d)
	}
	days := sync.OnceValue(func() *valueCheck { return readingsOf(e, d) })
	for _, f := range e.Facts {
		var all []match
		by, signOpen := d, false
		switch {
		case values.checks(f):
			by, all, _ = values.find(f)
			add("facts."+f.ID, by, all, all, f.Value == "")
			continue
		case d.nameRow:
			var reason string
			by, all, reason = d.findByName(e, f, days)
			signOpen = reason == MissSign
		default:
			all = d.findFact(f)
		}
		add("facts."+f.ID, by, head(all), all, signOpen || f.Value == "")
	}
	v.count()
	return v
}

// count sets Total, Confirmed and Corrected from the fields.
func (v *Verification) count() {
	v.Total = len(v.Fields)
	v.Confirmed, v.Corrected = 0, 0
	for _, fc := range v.Fields {
		switch fc.Status {
		case FieldConfirmed:
			v.Confirmed++
		case FieldCorrectedConfirmed:
			v.Confirmed++
			v.Corrected++
		case FieldCorrectedUnconfirmed:
			v.Corrected++
		}
	}
}

// corrected: does e.Corrections hold an item for this field? For a fact
// ("facts.f2") a correction of its value or unit counts ("facts.f2.value",
// "facts.f2.unit"). A correction back to the recognized value has been
// removed already (rule 3), so the field then counts as not corrected.
func corrected(e Entry, field string) bool {
	return slices.ContainsFunc(e.Corrections, func(c Correction) bool {
		return c.Field == field || strings.HasPrefix(c.Field, field+".")
	})
}

// head returns the first match as a list, or nil.
func head(all []match) []match {
	if len(all) == 0 {
		return nil
	}
	return all[:1]
}

// fieldCheck builds the result. best are the matches that confirm the field
// (their confidence counts), all are shown as locations (best first).
func (d *document) fieldCheck(field string, best, all []match) FieldCheck {
	fc := FieldCheck{Field: field, Status: FieldUnconfirmed, Locations: []Location{}}
	if len(best) == 0 {
		return fc
	}
	fc.Status = FieldConfirmed
	fc.Source = d.words[d.tokens[all[0].first].word].Source
	for _, m := range all {
		for _, l := range d.locations(m) {
			if len(fc.Locations) < maxLocations {
				fc.Locations = append(fc.Locations, l)
			}
		}
	}
	// Only OCR has a confidence; the text layer and entered text are exact.
	lowest, found := math.Inf(1), false
	for _, m := range best {
		for wi := d.tokens[m.first].word; wi <= d.tokens[m.last].word; wi++ {
			if w := d.words[wi]; w.Source == SourceOCR {
				lowest, found = min(lowest, w.Confidence), true
			}
		}
	}
	if found {
		c := int(math.Round(lowest))
		fc.Confidence = &c
	}
	return fc
}

// locations: for a text one range from the first to the last word; for a
// file one rectangle per line, enclosing all words of the match in that
// line (also punctuation in between).
func (d *document) locations(m match) []Location {
	firstWord, lastWord := d.tokens[m.first].word, d.tokens[m.last].word
	if d.text {
		// Without punctuation at the edges, so "mmHg," marks only "mmHg".
		first, last := d.words[firstWord], d.words[lastWord]
		lead := utf8.RuneCountInString(first.Text) - utf8.RuneCountInString(strings.TrimLeft(first.Text, edgePunctuation))
		trail := utf8.RuneCountInString(last.Text) - utf8.RuneCountInString(strings.TrimRight(last.Text, edgePunctuation))
		return []Location{{Start: first.Start + lead, End: last.End - trail}}
	}
	var out []Location
	for wi := firstWord; wi <= lastWord; wi++ {
		w := d.words[wi]
		if wi > firstWord && sameLine(d.words[wi-1], w) {
			out[len(out)-1].Box = out[len(out)-1].Box.union(w.Box)
			continue
		}
		out = append(out, Location{Page: w.Page, Box: w.Box})
	}
	return out
}

func sameLine(a, b OCRWord) bool { return a.Page == b.Page && a.Line == b.Line }

// tokensOnSameLine: are tokens i and j in the same line?
func (d *document) tokensOnSameLine(i, j int) bool {
	return sameLine(d.words[d.tokens[i].word], d.words[d.tokens[j].word])
}

// find returns all runs of tokens whose keys, joined without separators,
// equal key, in reading order. A run starts and ends at word boundaries, so
// "4" does not match inside "14".
func (d *document) find(key string) []match {
	if key == "" {
		return nil
	}
	var out []match
	for i := range d.tokens {
		if m, ok := d.matchAt(i, key); ok {
			out = append(out, m)
		}
	}
	return out
}

// matchAt checks whether the tokens starting at i spell exactly key.
func (d *document) matchAt(i int, key string) (match, bool) {
	rest := key
	for j := i; j < len(d.tokens); j++ {
		k := d.tokens[j].key
		if !strings.HasPrefix(rest, k) {
			return match{}, false
		}
		rest = rest[len(k):]
		if rest == "" {
			return match{i, j}, true
		}
	}
	return match{}, false
}

// findDate searches all common German forms of the date (see DateForms).
func (d *document) findDate(date string) []match {
	var all []match
	for _, form := range DateForms(date) {
		all = append(all, d.find(normalizeKey(form))...)
	}
	return sortedUnique(all)
}

// findIssuer: the whole issuer as one run (also across lines), or else
// every comma-separated part somewhere in the document. best are the
// matches that confirm it; nil if it is not confirmed.
func (d *document) findIssuer(issuer string) (best, all []match) {
	if all := d.find(normalizeKey(issuer)); len(all) > 0 {
		return all[:1], all
	}
	parts := strings.Split(issuer, ",")
	var found []match
	for _, p := range parts {
		key := normalizeKey(p)
		if key == "" {
			continue
		}
		ms := d.find(key)
		if len(ms) == 0 {
			return nil, nil
		}
		found = append(found, ms[0])
	}
	if len(found) < 2 { // no comma, or only one non-empty part: already covered above
		return nil, nil
	}
	return found, found
}

// findFact searches value and unit. Rules (docs/API.md, verification):
//   - With a unit: the unit follows the value in the same line within
//     unitWindow words, or is written together with it ("14,2g/dl").
//   - Without a unit: the value alone; a short value (≤ shortValueChars)
//     only in the line of the fact's name.
//   - Matches in the line of the name come first.
func (d *document) findFact(f Fact) []match {
	value := normalizeKey(f.Value)
	if value == "" {
		return nil
	}
	unit := ""
	if f.Unit != nil {
		unit = normalizeKey(*f.Unit)
	}

	var all []match
	if unit != "" {
		for _, m := range d.find(value + unit) {
			if d.tokensOnSameLine(m.first, m.last) {
				all = append(all, m)
			}
		}
		for _, m := range d.find(value) {
			for k := m.last + 1; k <= m.last+unitWindow && k < len(d.tokens); k++ {
				if !d.tokensOnSameLine(m.last, k) {
					break
				}
				if u, ok := d.matchAt(k, unit); ok && d.tokensOnSameLine(k, u.last) {
					all = append(all, match{m.first, u.last})
					break
				}
			}
		}
	} else {
		all = d.find(value)
		if utf8.RuneCountInString(value) <= shortValueChars {
			all = slices.DeleteFunc(all, func(m match) bool { return !d.onNameLine(m, f.Name) })
		}
	}

	all = sortedUnique(all)
	// Matches in the line of the name first; otherwise reading order.
	slices.SortStableFunc(all, func(a, b match) int {
		return boolRank(d.onNameLine(b, f.Name)) - boolRank(d.onNameLine(a, f.Name))
	})
	return all
}

// onNameLine: does a word in the line of the match start with the first
// word of the name? Prefix, so that "Glukose" also finds "Glukose-nüchtern".
func (d *document) onNameLine(m match, name string) bool {
	fields := strings.Fields(name)
	if len(fields) == 0 {
		return false
	}
	first := normalizeWord(fields[0])
	if first == "" {
		return false
	}
	for i := m.first - 1; i >= 0 && d.tokensOnSameLine(i, m.first); i-- {
		if strings.HasPrefix(d.tokens[i].key, first) {
			return true
		}
	}
	for i := m.last + 1; i < len(d.tokens) && d.tokensOnSameLine(i, m.first); i++ {
		if strings.HasPrefix(d.tokens[i].key, first) {
			return true
		}
	}
	return false
}

func boolRank(b bool) int {
	if b {
		return 1
	}
	return 0
}

// sortedUnique sorts by position and removes duplicates.
func sortedUnique(ms []match) []match {
	slices.SortFunc(ms, func(a, b match) int {
		if a.first != b.first {
			return a.first - b.first
		}
		return a.last - b.last
	})
	return slices.Compact(ms)
}

// monthNames per month: full name, Austrian name, abbreviations. Matching
// is case-insensitive and ignores a trailing point ("Okt.").
var monthNames = [12][]string{
	{"Januar", "Jänner", "Jan", "Jän"},
	{"Februar", "Feber", "Feb"},
	{"März", "Mär", "Mrz"},
	{"April", "Apr"},
	{"Mai"},
	{"Juni", "Jun"},
	{"Juli", "Jul"},
	{"August", "Aug"},
	{"September", "Sept", "Sep"},
	{"Oktober", "Okt"},
	{"November", "Nov"},
	{"Dezember", "Dez"},
}

// weekdayNames: German weekday names, indexed by time.Weekday (Sunday = 0).
var weekdayNames = [7]string{"Sonntag", "Montag", "Dienstag", "Mittwoch", "Donnerstag", "Freitag", "Samstag"}

// RelativeDateWords returns the German words with which an entered text can
// name date, seen from the day of its import in Europe/Vienna: "heute" for
// the import day, "gestern" one day before, "vorgestern" two days before,
// and the weekday ("Montag") for one to seven days before ("letzten
// Montag"). Only for text imports; a document on paper has its own date.
// The English words: englishRelativeWords.
// An invalid date or a date after the import day gives no words.
func RelativeDateWords(date string, importedAt time.Time) []string {
	daysBefore, weekday, ok := daysBeforeImport(date, importedAt)
	if !ok {
		return nil
	}
	var words []string
	switch daysBefore {
	case 0:
		words = append(words, "heute")
	case 1:
		words = append(words, "gestern")
	case 2:
		words = append(words, "vorgestern")
	}
	if daysBefore >= 1 && daysBefore <= 7 {
		words = append(words, weekdayNames[weekday])
	}
	return words
}

// daysBeforeImport returns how many days a date "YYYY-MM-DD" lies before the
// day of the import in Europe/Vienna (negative after it), and its weekday.
// ok is false for an invalid date.
func daysBeforeImport(date string, importedAt time.Time) (days int, weekday time.Weekday, ok bool) {
	d, err := time.Parse(time.DateOnly, date)
	if err != nil || !isDateFormat(date) {
		return 0, 0, false
	}
	day, err := time.Parse(time.DateOnly, LocalDay(importedAt))
	if err != nil {
		return 0, 0, false
	}
	// Both are midnight UTC, so the difference is whole days.
	return int(day.Sub(d).Hours() / 24), d.Weekday(), true
}

// DateForms returns the forms in which a date "YYYY-MM-DD" can appear on a
// German document, e.g. for 2026-01-20: "20.01.2026", "20.1.2026",
// "20.01.26", "2026-01-20", "20/01/2026", "20. Jänner 2026" … An invalid
// date gives no forms.
func DateForms(date string) []string {
	t, err := time.Parse("2006-01-02", date)
	if err != nil || !isDateFormat(date) {
		return nil
	}
	d, m, y := t.Day(), int(t.Month()), t.Year()
	forms := []string{
		fmt.Sprintf("%02d.%02d.%04d", d, m, y),
		fmt.Sprintf("%d.%d.%04d", d, m, y),
		fmt.Sprintf("%02d.%02d.%02d", d, m, y%100),
		fmt.Sprintf("%d.%d.%02d", d, m, y%100),
		fmt.Sprintf("%04d-%02d-%02d", y, m, d),
		fmt.Sprintf("%02d/%02d/%04d", d, m, y),
		fmt.Sprintf("%d/%d/%04d", d, m, y),
		fmt.Sprintf("%02d-%02d-%04d", d, m, y),
	}
	for _, name := range monthNames[m-1] {
		forms = append(forms,
			fmt.Sprintf("%d. %s %04d", d, name, y),
			fmt.Sprintf("%02d. %s %04d", d, name, y))
	}
	// For day and month ≥ 10, "20.10.2026" comes out twice; keep each once.
	seen := map[string]bool{}
	return slices.DeleteFunc(forms, func(f string) bool {
		dup := seen[f]
		seen[f] = true
		return dup
	})
}

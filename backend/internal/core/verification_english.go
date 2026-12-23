package core

import (
	"slices"
	"strconv"
	"strings"
	"time"
	"unicode"
)

// English dates in an entered text (docs/API.md, verification, rule 2).
// Only for text imports: a file is searched for the forms of DateForms
// alone. German and English count in every text, whatever language the app
// has: the language of a text says nothing about the language of the app.

// englishMonths per month: the full name, then its abbreviations,
// normalized (normalizeWord), so without the point of "Oct.".
var englishMonths = [12][]string{
	{"january", "jan"},
	{"february", "feb"},
	{"march", "mar"},
	{"april", "apr"},
	{"may"},
	{"june", "jun"},
	{"july", "jul"},
	{"august", "aug"},
	{"september", "sept", "sep"},
	{"october", "oct"},
	{"november", "nov"},
	{"december", "dec"},
}

// englishWeekdays, normalized, indexed by time.Weekday (Sunday = 0).
var englishWeekdays = [7]string{"sunday", "monday", "tuesday", "wednesday", "thursday", "friday", "saturday"}

// findEnglishDate searches the English forms of a date "YYYY-MM-DD" in an
// entered text: written out, or as a word seen from the day of the import.
func (d *document) findEnglishDate(date string, importedAt time.Time) []match {
	var all []match
	for _, form := range englishDateForms(date) {
		for _, m := range d.findWords(form.words) {
			if d.isWrittenDate(m, form) {
				all = append(all, m)
			}
		}
	}
	for _, form := range englishRelativeWords(date, importedAt) {
		for _, m := range d.findWords(form) {
			if d.isRelativeDate(m) {
				all = append(all, m)
			}
		}
	}
	return all
}

// englishDate is one written form of a date: its normalized words, and per
// word whether a point after it belongs to the form.
type englishDate struct {
	words []string
	point []bool
}

// englishDateForms returns the written forms of a date, always with the
// month as a word and the full year: "October 14, 2026", "Oct. 14th 2026",
// "14 October 2026", "14th of October 2026". A point belongs to an
// abbreviated month and to a day right in front of the month ("14. October
// 2026"). Never a numeric American form: in 10/11/2026 nobody knows which
// number is the month. An invalid date gives no forms.
func englishDateForms(date string) []englishDate {
	t, err := time.Parse(time.DateOnly, date)
	if err != nil || !isDateFormat(date) {
		return nil
	}
	day, year := strconv.Itoa(t.Day()), date[:4]
	days := []string{day, day + ordinalEnding(t.Day())}
	if t.Day() < 10 {
		days = append(days, "0"+day)
	}
	var forms []englishDate
	for i, month := range englishMonths[t.Month()-1] {
		short := i > 0
		for j, day := range days {
			forms = append(forms,
				englishDate{[]string{month, day, year}, []bool{short, false, false}},
				// Not after an ordinal ending: "14th." ends a sentence.
				englishDate{[]string{day, month, year}, []bool{j != 1, short, false}},
				englishDate{[]string{day, "of", month, year}, []bool{false, false, short, false}})
		}
	}
	return forms
}

// isWrittenDate: do the words of m follow each other as in one date? Inside
// it only the points of the form count and a comma before the year, each
// directly after the word before it. Every other mark separates, also one in
// front of the next word: "Average in October: 14, 2026 patients" and "im
// April 14 ,2026 mg" name no day.
func (d *document) isWrittenDate(m match, form englishDate) bool {
	for i := m.first; i < m.last; i++ {
		marks, ok := d.marksAfter(i)
		if form.point[i-m.first] {
			marks = strings.TrimPrefix(marks, ".")
		}
		if i == m.last-1 {
			marks = strings.TrimPrefix(marks, ",")
		}
		if !ok || marks != "" {
			return false
		}
	}
	return true
}

// ordinalEnding: 1st, 2nd, 3rd, 4th, 11th, 12th, 13th, 21st …
func ordinalEnding(day int) string {
	if day/10 != 1 {
		switch day % 10 {
		case 1:
			return "st"
		case 2:
			return "nd"
		case 3:
			return "rd"
		}
	}
	return "th"
}

// englishRelativeWords returns the English expressions for a date as
// normalized words, for the same days as RelativeDateWords. Where they
// count: isRelativeDate.
func englishRelativeWords(date string, importedAt time.Time) [][]string {
	before, weekday, ok := daysBeforeImport(date, importedAt)
	if !ok {
		return nil
	}
	var forms [][]string
	switch before {
	case 0:
		forms = append(forms, []string{"today"})
	case 1:
		forms = append(forms, []string{"yesterday"})
	case 2:
		forms = append(forms, []string{"day", "before", "yesterday"})
	}
	if before >= 1 && before <= 7 {
		forms = append(forms, []string{englishWeekdays[weekday]})
	}
	return forms
}

// isRelativeDate: does the English expression m stand on its own? Not after
// "before" or "before the": "yesterday" in "the day before yesterday" names
// another day. Quotes, brackets, dashes, an ellipsis and a line break
// between them change nothing, nor does a hyphen ("day-before yesterday").
// Only a single mark at the end of "before" separates: "Never had this
// before. Yesterday …". The words of m itself must follow each other
// without any mark.
func (d *document) isRelativeDate(m match) bool {
	for i := m.first; i < m.last; i++ {
		if marks, ok := d.marksAfter(i); !ok || marks != "" {
			return false
		}
	}
	the := false
	for i := m.first - 1; i >= 0; i-- {
		key := d.tokens[i].key
		parts := strings.FieldsFunc(key, func(r rune) bool { return !unicode.IsLetter(r) && !unicode.IsDigit(r) })
		n := len(parts)
		if n > 0 && !the && parts[n-1] == "the" {
			the = true
			n--
		}
		if n == 0 { // a lone dash, or only "the"
			continue
		}
		if parts[n-1] != "before" {
			return true
		}
		_, after := edgeMarks(d.words[d.tokens[i].word].Text)
		return strings.HasSuffix(key, "before") && len(after) == 1 && strings.Contains(".,;:!?", after)
	}
	return true
}

// marksAfter returns the punctuation directly after token i. ok is false if
// more than white space follows it before the next token: a mark in front of
// that token, or a word of punctuation alone.
func (d *document) marksAfter(i int) (marks string, ok bool) {
	a, b := d.tokens[i].word, d.tokens[i+1].word
	_, marks = edgeMarks(d.words[a].Text)
	before, _ := edgeMarks(d.words[b].Text)
	return marks, b == a+1 && before == ""
}

// findWords returns all runs of tokens that are exactly these words. Unlike
// find it never joins tokens, so "October 1, 2, 2026" is not October 12.
func (d *document) findWords(words []string) []match {
	var out []match
	for i := 0; i+len(words) <= len(d.tokens); i++ {
		if slices.EqualFunc(d.tokens[i:i+len(words)], words, func(t token, w string) bool { return t.key == w }) {
			out = append(out, match{i, i + len(words) - 1})
		}
	}
	return out
}

package core

import (
	"fmt"
	"testing"
	"time"
)

// English dates in an entered text (docs/API.md, verification, rule 2).

// importedMonday: Monday 2026-11-23, 09:46 in Vienna.
var importedMonday = time.Date(2026, 11, 23, 8, 46, 0, 0, time.UTC)

// textDate checks date against an entered text. marked is the text of each
// location.
func textDate(t *testing.T, text, date string) (status string, marked []string) {
	t.Helper()
	e := Entry{DocumentDate: ptr(date), DocumentDateSource: DateSourceDocument,
		ImportedAt: importedMonday, FullText: text}
	fc := field(t, VerifyText(e, checkTime), "documentDate")
	for _, l := range fc.Locations {
		marked = append(marked, string([]rune(text)[l.Start:l.End]))
	}
	return fc.Status, marked
}

func TestVerifyText_EnglishWrittenDates(t *testing.T) {
	for _, c := range []struct{ text, date, marked string }{
		{"Lab report, October 14, 2026: all fine.", "2026-10-14", "October 14, 2026"},
		{"october 14 2026", "2026-10-14", "october 14 2026"},
		{"On Oct 14 2026 I saw the doctor.", "2026-10-14", "Oct 14 2026"},
		{"Oct. 14, 2026", "2026-10-14", "Oct. 14, 2026"},
		{"Oct. 14 2026", "2026-10-14", "Oct. 14 2026"},
		{"October 14th, 2026", "2026-10-14", "October 14th, 2026"},
		{"14 October 2026", "2026-10-14", "14 October 2026"},
		{"14 October, 2026", "2026-10-14", "14 October, 2026"},
		{"14 Oct 2026", "2026-10-14", "14 Oct 2026"},
		{"14 Oct. 2026", "2026-10-14", "14 Oct. 2026"},
		{"14 Oct., 2026", "2026-10-14", "14 Oct., 2026"},
		{"14. October 2026", "2026-10-14", "14. October 2026"},
		{"14. Oct. 2026", "2026-10-14", "14. Oct. 2026"},
		{"the 14th of October 2026", "2026-10-14", "14th of October 2026"},
		{"the 14 of October, 2026", "2026-10-14", "14 of October, 2026"},
		{"14th October 2026", "2026-10-14", "14th October 2026"},
		{"October\n14, 2026", "2026-10-14", "October\n14, 2026"},
		{"(October 14, 2026)", "2026-10-14", "October 14, 2026"},
		{"Seen: October 14, 2026.", "2026-10-14", "October 14, 2026"},
		{"October 4, 2026", "2026-10-04", "October 4, 2026"},
		{"Oct 04, 2026", "2026-10-04", "Oct 04, 2026"},
		{"04 Oct 2026", "2026-10-04", "04 Oct 2026"},
		{"May 1st, 2026", "2026-05-01", "May 1st, 2026"},
		{"Sept. 2nd 2026", "2026-09-02", "Sept. 2nd 2026"},
		{"Sep 3rd 2026", "2026-09-03", "Sep 3rd 2026"},
		{"March 11th, 2026", "2026-03-11", "March 11th, 2026"},
		{"March 12th, 2026", "2026-03-12", "March 12th, 2026"},
		{"March 13th, 2026", "2026-03-13", "March 13th, 2026"},
		{"March 21st, 2026", "2026-03-21", "March 21st, 2026"},
		{"March 22nd, 2026", "2026-03-22", "March 22nd, 2026"},
		{"March 23rd, 2026", "2026-03-23", "March 23rd, 2026"},
		{"March 31st, 2026", "2026-03-31", "March 31st, 2026"},
	} {
		status, marked := textDate(t, c.text, c.date)
		if status != FieldConfirmed || len(marked) != 1 || marked[0] != c.marked {
			t.Errorf("%q, %s: %s %q, want confirmed %q", c.text, c.date, status, marked, c.marked)
		}
	}
}

// Every month, with its full name and its abbreviations.
func TestVerifyText_EnglishMonths(t *testing.T) {
	for m, names := range [][]string{
		{"January", "Jan", "Jan."}, {"February", "Feb", "Feb."}, {"March", "Mar", "Mar."},
		{"April", "Apr", "Apr."}, {"May"}, {"June", "Jun", "Jun."}, {"July", "Jul", "Jul."},
		{"August", "Aug", "Aug."}, {"September", "Sep", "Sep.", "Sept", "Sept."},
		{"October", "Oct", "Oct."}, {"November", "Nov", "Nov."}, {"December", "Dec", "Dec."},
	} {
		date := fmt.Sprintf("2026-%02d-07", m+1)
		for _, name := range names {
			for _, text := range []string{name + " 7, 2026", "7 " + name + " 2026", "7th of " + name + " 2026"} {
				if status, _ := textDate(t, text, date); status != FieldConfirmed {
					t.Errorf("%q, %s: %s", text, date, status)
				}
			}
		}
	}
}

func TestVerifyText_EnglishWrittenDatesNotConfirmed(t *testing.T) {
	for _, c := range []struct{ text, date string }{
		{"October 14, 2026", "2026-10-04"},
		{"October 14, 2026", "2026-10-01"},
		{"October 14, 2026", "2026-11-14"},
		{"October 14, 2026", "2025-10-14"},
		{"October 14", "2026-10-14"},     // no year
		{"October 14, 26", "2026-10-14"}, // no full year
		{"October 2026", "2026-10-20"},
		{"14nd of October 2026", "2026-10-14"}, // no ordinal
		{"October 11st, 2026", "2026-10-11"},
		{"October 14 of 2026", "2026-10-14"},
		{"Octob 14, 2026", "2026-10-14"},
		// Two days are not one.
		{"October 1, 2, 2026", "2026-10-12"},
		// Never a numeric American form: nobody knows which is the month.
		{"10/14/2026", "2026-10-14"},
		{"10/11/2026", "2026-10-11"},
		{"10-14-2026", "2026-10-14"},
		// Without a space the comma can be a decimal comma.
		{"October 14,2026", "2026-10-14"},
		{"October 14.2026", "2026-10-14"},
		{"Average in October: 14.2026 mg", "2026-10-14"},
		{"Mittelwert im April: 14,2026 mg", "2026-04-14"},
		{"Dosis im November: 2,2025 mg täglich", "2025-11-02"},
		// Any other mark inside separates: these are not one date.
		{"Average in October: 14, 2026 patients", "2026-10-14"},
		{"Better in October. 14, 2026 patients", "2026-10-14"},
		{"Better in May. 14, 2026 patients", "2026-05-14"},
		{"October; 14, 2026", "2026-10-14"},
		{"October, 14, 2026", "2026-10-14"},
		{"October – 14, 2026", "2026-10-14"},
		{"October (14), 2026", "2026-10-14"},
		{"October 14 (2026)", "2026-10-14"},
		{"“October” 14, 2026", "2026-10-14"},
		{"October 14: 2026", "2026-10-14"},
		{"October 14; 2026", "2026-10-14"},
		{"October 14. 2026", "2026-10-14"},
		{"October 14 , 2026", "2026-10-14"},
		{"October 14 ... 2026", "2026-10-14"},
		{"14, October 2026", "2026-10-14"},
		{"14 October. 2026", "2026-10-14"},
		{"14: October 2026", "2026-10-14"},
		{"14th. October 2026", "2026-10-14"},
		{"14. of October 2026", "2026-10-14"},
		{"14 of, October 2026", "2026-10-14"},
		// A mark in front of the next word separates too.
		{"Die Dosis betrug im April 14 ,2026 mg", "2026-04-14"},
		{"Oct .14, 2026", "2026-10-14"},
		{"14 .October 2026", "2026-10-14"},
		{"14 October ,2026", "2026-10-14"},
		{"Oct. ,14 2026", "2026-10-14"},
		{"14 Oct. ,2026", "2026-10-14"},
	} {
		if status, marked := textDate(t, c.text, c.date); status != FieldUnconfirmed {
			t.Errorf("%q, %s: %s %q, want unconfirmed", c.text, c.date, status, marked)
		}
	}
}

func TestVerifyText_EnglishRelativeWords(t *testing.T) {
	const sun, sat, fri = "2026-11-22", "2026-11-21", "2026-11-20"
	for _, c := range []struct {
		name, text, date string
		marked           []string // nil: unconfirmed
	}{
		{"today", "Headache since early today.", "2026-11-23", []string{"today"}},
		{"yesterday", "Yesterday my blood pressure was 130/85.", sun, []string{"Yesterday"}},
		{"day before yesterday", "Saw the doctor the day before yesterday.", sat, []string{"day before yesterday"}},
		{"without the", "Day before yesterday: 130/85", sat, []string{"Day before yesterday"}},
		{"weekday", "Last Monday dentist, all fine.", "2026-11-16", []string{"Monday"}},
		{"weekday one day before", "Sunday 130/85", sun, []string{"Sunday"}},
		{"wrong day", "Yesterday 130/85", sat, nil},
		{"weekday eight days before", "Sunday 130/85", "2026-11-15", nil},
		{"today's weekday is no day before", "Monday 130/85", "2026-11-23", nil},
		{"after the import day", "tomorrow, Tuesday", "2026-11-24", nil},

		// "yesterday" is part of the longer expression.
		{"trap", "Saw the doctor the day before yesterday.", sun, nil},
		{"trap, line break", "Saw the doctor the day\nbefore\r\nyesterday.", sun, nil},
		{"line break", "Saw the doctor the day\nbefore\r\nyesterday.", sat, []string{"day\nbefore\r\nyesterday"}},
		{"trap, capital letters", "THE DAY BEFORE YESTERDAY 130/85", sun, nil},
		{"both, yesterday", "The day before yesterday 150/95, yesterday 130/85.", sun, []string{"yesterday"}},
		{"both, day before", "Yesterday 130/85, the day before yesterday 150/95.", sat, []string{"day before yesterday"}},
		{"both, not three days", "Yesterday 130/85, the day before yesterday 150/95.", fri, nil},

		// "before" right in front names an earlier day.
		{"two days before yesterday", "Fever two days before yesterday.", sun, nil},
		{"two days before yesterday is not two days", "Fever two days before yesterday.", sat, nil},
		{"day before the day before yesterday", "Fever the day before the day before yesterday.", sat, nil},
		{"day before today", "Fever the day before today.", "2026-11-23", nil},
		{"day before Monday", "Fever the day before Monday.", "2026-11-16", nil},

		// Punctuation separates: another sentence or an aside.
		{"new sentence", "Never had this before. Yesterday 150/95.", sun, []string{"Yesterday"}},
		{"new sentence, day before", "Dizzy the day before. Yesterday 150/95.", sun, []string{"Yesterday"}},
		{"new sentence is not two days", "Dizzy the day before. Yesterday 150/95.", sat, nil},
		{"comma", "As before, today 130/85.", "2026-11-23", []string{"today"}},

		// Only one mark at the end of "before" separates.
		{"quote", "Fever the day before “yesterday”.", sun, nil},
		{"straight quote", "Fever the day before \"yesterday\".", sun, nil},
		{"quote around before", "Fever the day “before” yesterday.", sun, nil},
		{"quote around before, day before", "Fever the day “before” yesterday.", sat, nil},
		{"bracket", "Fever the day before (yesterday).", sun, nil},
		{"dash", "Fever the day before – yesterday.", sun, nil},
		{"dash at the word", "Fever the day before –yesterday.", sun, nil},
		{"ellipsis", "Fever the day before... yesterday.", sun, nil},
		{"ellipsis, one character", "Fever the day before… yesterday.", sun, nil},
		{"ellipsis on its own", "Fever the day before ... yesterday.", sun, nil},
		{"mark on its own", "Fever the day before . yesterday.", sun, nil},
		{"hyphen and line break", "Fever the day before-\nyesterday.", sun, nil},
		{"hyphen joins", "Fever the day-before yesterday.", sun, nil},
		{"hyphen joins, day before", "Fever the day-before yesterday.", sat, nil},
		{"before the", "Fever before the “today”.", "2026-11-23", nil},
		{"dash, before the", "Fever before – the – yesterday.", sun, nil},
		{"weekday in quotes", "Fever the day before “Monday”.", "2026-11-16", nil},
		{"full stop", "The day before. Yesterday 130/85.", sun, []string{"Yesterday"}},
		{"colon", "Before: yesterday 130/85.", sun, []string{"yesterday"}},
		{"semicolon", "Same as before; yesterday 130/85.", sun, []string{"yesterday"}},
		{"exclamation mark", "Never before! Yesterday 130/85.", sun, []string{"Yesterday"}},
		{"question mark, bracket", "Like before? (Yesterday) 130/85.", sun, []string{"Yesterday"}},
		{"dash as a bullet", "– Yesterday 130/85", sun, []string{"Yesterday"}},
		{"dash after another word", "Dizzy – yesterday 130/85", sun, []string{"yesterday"}},
		{"marks inside the expression", "Fever the day before, yesterday.", sat, nil},

		{"part of a word", "yesterdayish todays", sun, nil},
		{"German and English", "Gestern 130/85, yesterday 131/85", sun, []string{"Gestern", "yesterday"}},
	} {
		status, marked := textDate(t, c.text, c.date)
		want := FieldConfirmed
		if c.marked == nil {
			want = FieldUnconfirmed
		}
		if status != want || fmt.Sprint(marked) != fmt.Sprint(c.marked) {
			t.Errorf("%s: %q, %s: %s %q, want %s %q", c.name, c.text, c.date, status, marked, want, c.marked)
		}
	}
}

// A file has its own date and is checked as before: neither the English
// words nor the English forms count in it.
func TestVerify_FileWithoutEnglishDates(t *testing.T) {
	for _, c := range []struct{ line, date string }{
		{"Report of yesterday", "2026-11-22"},
		{"October 14, 2026", "2026-10-14"},
		{"14th of October 2026", "2026-10-14"},
	} {
		e := Entry{DocumentDate: ptr(c.date), DocumentDateSource: DateSourceDocument, ImportedAt: importedMonday}
		if fc := field(t, Verify(e, ocrPage(c.line), checkTime), "documentDate"); fc.Status != FieldUnconfirmed {
			t.Errorf("file with %q: %s, want unconfirmed", c.line, fc.Status)
		}
	}
}

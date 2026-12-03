package core

import (
	"errors"
	"slices"
	"testing"
	"time"
)

func TestStatusOrReady(t *testing.T) {
	for in, want := range map[EntryStatus]EntryStatus{
		"":              EntryReady, // entry stored before 2026-12-02
		EntryReady:      EntryReady,
		EntryProcessing: EntryProcessing,
		EntryFailed:     EntryFailed,
	} {
		if got := StatusOrReady(in); got != want {
			t.Errorf("StatusOrReady(%q) = %q, want %q", in, got, want)
		}
	}
}

// reviewEntry builds a ready file entry (PDF) with a checked verification
// of the given source and field statuses.
func reviewEntry(source string, fields ...string) Entry {
	v := Verification{Status: VerificationChecked, Source: source, Fields: []FieldCheck{}}
	for i, s := range fields {
		v.Fields = append(v.Fields, FieldCheck{Field: "facts.f" + string(rune('1'+i)), Status: s})
		if s == FieldConfirmed || s == FieldCorrectedConfirmed {
			v.Confirmed++
		}
	}
	v.Total = len(fields)
	return Entry{Status: EntryReady, File: File{MimeType: MimePDF}, Verification: v}
}

// textEntry is a ready text import.
func textEntry(fields ...string) Entry {
	e := reviewEntry(SourceText, fields...)
	e.File = File{FileName: TextFileName, MimeType: MimeText}
	return e
}

// The rules of docs/API.md, section 2, "When an entry needs a review".
func TestNeedsReview(t *testing.T) {
	reviewed := time.Date(2026, 12, 3, 9, 30, 0, 0, time.UTC)
	withNameRowRule := func(e Entry) Entry { e.Verification.NameRowRule = true; return e }
	with := func(e Entry, f func(*Entry)) Entry { f(&e); return e }

	cases := []struct {
		name  string
		entry Entry
		want  bool
	}{
		// Entries stored before: no status, no verification (before
		// 2026-11-11 or seed data) → unchecked/not_run → rule 1.
		{"old entry without status and verification", Entry{File: File{MimeType: MimePDF}}, true},
		{"old entry without status, read as not_run", Entry{Verification: Unchecked(ReasonNotRun), File: File{MimeType: MimePDF}}, true},
		{"old text import without verification", Entry{File: File{MimeType: MimeText}}, true},

		// Rule 3: a digital PDF needs a review until the check requires the
		// row of the name (plan item F); then all confirmed is enough.
		{"pdf_text, all confirmed, without NameRowRule", reviewEntry(SourcePDFText, FieldConfirmed, FieldConfirmed), true},
		{"pdf_text, all confirmed, with NameRowRule", withNameRowRule(reviewEntry(SourcePDFText, FieldConfirmed, FieldConfirmed)), false},
		{"pdf_text, corrected and confirmed, with NameRowRule", withNameRowRule(reviewEntry(SourcePDFText, FieldConfirmed, FieldCorrectedConfirmed)), false},
		{"ocr, all confirmed", reviewEntry(SourceOCR, FieldConfirmed), true},
		{"ocr, all confirmed, with NameRowRule", withNameRowRule(reviewEntry(SourceOCR, FieldConfirmed)), true},
		{"mixed, all confirmed", reviewEntry(SourceMixed, FieldConfirmed), true},
		{"mixed, all confirmed, with NameRowRule", withNameRowRule(reviewEntry(SourceMixed, FieldConfirmed)), true},

		// Rule 1.
		{"unchecked, OCR failed", with(reviewEntry(""), func(e *Entry) { e.Verification = Unchecked(ReasonOCRFailed) }), true},
		{"unchecked, not_run", with(reviewEntry(""), func(e *Entry) { e.Verification = Unchecked(ReasonNotRun) }), true},

		// Rule 2, also with NameRowRule.
		{"unconfirmed field", withNameRowRule(reviewEntry(SourcePDFText, FieldConfirmed, FieldUnconfirmed)), true},
		{"corrected_unconfirmed field", withNameRowRule(reviewEntry(SourcePDFText, FieldCorrectedUnconfirmed)), true},
		{"text import with an unconfirmed field", textEntry(FieldConfirmed, FieldUnconfirmed), true},
		{"text import with a corrected_unconfirmed field", textEntry(FieldCorrectedUnconfirmed), true},

		// Rule 4.
		{"file with total 0", withNameRowRule(reviewEntry(SourcePDFText)), true},
		{"text import with total 0", textEntry(), false},

		// Text imports: the user wrote the text.
		{"text import, all confirmed", textEntry(FieldConfirmed, FieldConfirmed), false},

		// Reviewed: false, whatever the rules say.
		{"reviewed photo", with(reviewEntry(SourceOCR, FieldUnconfirmed), func(e *Entry) { e.ReviewedAt = &reviewed }), false},
		{"reviewed old entry", Entry{ReviewedAt: &reviewed}, false},

		// Not ready: never.
		{"processing", Entry{Status: EntryProcessing, Verification: Unchecked(ReasonNotRun), File: File{MimeType: MimePDF}}, false},
		{"failed", Entry{Status: EntryFailed, Error: &EntryErrorUnreadable, Verification: Unchecked(ReasonNotRun), File: File{MimeType: MimePDF}}, false},
	}
	for _, c := range cases {
		t.Run(c.name, func(t *testing.T) {
			if got := NeedsReview(c.entry); got != c.want {
				t.Errorf("NeedsReview = %v, want %v (%+v)", got, c.want, c.entry.Verification)
			}
		})
	}
}

func TestParseListStatus(t *testing.T) {
	for in, want := range map[string]ListStatus{"": ListReady, "ready": ListReady, "all": ListAll} {
		got, err := ParseListStatus(in)
		if err != nil || got != want {
			t.Errorf("ParseListStatus(%q) = %q, %v, want %q", in, got, err, want)
		}
	}
	for _, in := range []string{"processing", "failed", "READY", "alle", " all"} {
		if _, err := ParseListStatus(in); !errors.Is(err, ErrUnknownValue) {
			t.Errorf("ParseListStatus(%q): err = %v, want ErrUnknownValue", in, err)
		}
	}
}

// Rule 0 of the timeline (API.md 3.2, status=all): entries that are not
// ready come first, newest import first, whatever field and order; the rest
// is sorted as before.
func TestSortEntries_NotReadyFirst(t *testing.T) {
	notReady := func(id string, status EntryStatus, importMinute int) EntrySummary {
		s := e(id, "", importMinute)
		s.Status = status
		return s
	}
	set := func() []EntrySummary {
		return []EntrySummary{
			e("a", "2026-10-14", 10),
			notReady("p1", EntryProcessing, 50),
			e("c", "", 5),
			notReady("f1", EntryFailed, 55),
			e("b", "2026-09-02", 20),
			notReady("p2", EntryProcessing, 1),
			{ID: "r", Status: EntryReady, DocumentDate: ptrString("2026-11-01"), ImportedAt: time.Date(2026, 11, 3, 18, 2, 0, 0, time.UTC)},
		}
	}
	for _, c := range []struct {
		sort  Sort
		order SortOrder
		want  []string
	}{
		{ByDocumentDate, Descending, []string{"f1", "p1", "p2", "r", "a", "b", "c"}},
		{ByDocumentDate, Ascending, []string{"f1", "p1", "p2", "b", "a", "r", "c"}},
		{ByImportedAt, Descending, []string{"f1", "p1", "p2", "b", "a", "c", "r"}},
		{ByImportedAt, Ascending, []string{"f1", "p1", "p2", "r", "c", "a", "b"}},
	} {
		list := set()
		SortEntries(list, c.sort, c.order)
		if got := ids(list); !slices.Equal(got, c.want) {
			t.Errorf("%s %s: %v, want %v", c.sort, c.order, got, c.want)
		}
	}

	// Same import time: by id descending, so the order is unique.
	same := []EntrySummary{notReady("p1", EntryProcessing, 7), notReady("p3", EntryFailed, 7), notReady("p2", EntryProcessing, 7)}
	SortEntries(same, ByDocumentDate, Ascending)
	if got := ids(same); !slices.Equal(got, []string{"p3", "p2", "p1"}) {
		t.Errorf("tie: %v, want [p3 p2 p1]", got)
	}
}

func ptrString(s string) *string { return &s }

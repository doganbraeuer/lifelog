package core

import "fmt"

// Processing status and review (docs/API.md, section 2 "Processing status
// and review", proposal of 2026-12-02 for background uploads).

// EntryStatus says how far an entry has been read. Never call it just
// "status" in code: verification.status exists too.
type EntryStatus string

const (
	// EntryProcessing: accepted with mode=background, the worker has not
	// read it yet. Nothing is read: no type, date, issuer, facts or chunks.
	EntryProcessing EntryStatus = "processing"
	// EntryReady: read and stored, like every entry before 2026-12-02 and
	// every synchronous upload.
	EntryReady EntryStatus = "ready"
	// EntryFailed: reading failed, see Entry.Error; the original is kept.
	EntryFailed EntryStatus = "failed"
)

// StatusOrReady: an entry stored before 2026-12-02 has no status; it was
// read completely, so it is ready (no migration needed).
func StatusOrReady(s EntryStatus) EntryStatus {
	if s == "" {
		return EntryReady
	}
	return s
}

// EntryError says why reading a failed entry failed (docs/API.md, section
// 2, field error): code and German message, the same as a synchronous upload
// answers (3.1).
type EntryError struct {
	Code    string
	Message string
}

// The errors a failed entry can have. The synchronous upload answers with
// the same code and message (api.writeUploadError), so both ways read the
// texts from here.
var (
	EntryErrorUnreadable = EntryError{Code: "UNREADABLE",
		Message: "Darauf ist kein lesbares Dokument zu erkennen. Versuche es mit einem schärferen Foto."}
	EntryErrorExtractionFailed = EntryError{Code: "EXTRACTION_FAILED",
		Message: "Das Dokument konnte nicht ausgelesen werden. Bitte versuche es noch einmal."}
	EntryErrorModelUnavailable = EntryError{Code: "MODEL_UNAVAILABLE",
		Message: "Die Texterkennung ist gerade nicht erreichbar. Bitte versuche es später noch einmal."}
	EntryErrorInternal = EntryError{Code: "INTERNAL_ERROR",
		Message: "Da ist im Backend etwas schiefgegangen. Bitte versuche es später noch einmal."}
)

// EntryNotReadyError: the entry is processing or failed, so it cannot be
// corrected or marked as reviewed (409 ENTRY_NOT_READY, details.status).
type EntryNotReadyError struct {
	Status EntryStatus
}

func (e *EntryNotReadyError) Error() string {
	return fmt.Sprintf("entry is %s, not ready", e.Status)
}

// EntryHasCorrectionsError: reading the entry again would lose what the user
// corrected and added (409 ENTRY_HAS_CORRECTIONS, details.count).
type EntryHasCorrectionsError struct {
	Count int
}

func (e *EntryHasCorrectionsError) Error() string {
	return fmt.Sprintf("entry has %d corrections", e.Count)
}

// EntryNotFailedError: an entry that is being read cannot be read again (409
// ENTRY_NOT_FAILED, details.status).
type EntryNotFailedError struct {
	Status EntryStatus
}

func (e *EntryNotFailedError) Error() string {
	return fmt.Sprintf("entry is %s, not failed", e.Status)
}

// ReviewReason says why an entry needs a review (docs/API.md, section 2,
// reviewReasons). Field is the field it is about, named as in the
// verification ("documentDate", "issuer", "facts.<id>"); empty for a reason
// that is about the whole entry.
type ReviewReason struct {
	Reason string
	Field  string
}

// The values of ReviewReason.Reason, in the order of the rules
// (ReviewReasons).
const (
	ReviewNotChecked        = "not_checked"        // rule 1
	ReviewNotFound          = "not_found"          // rule 2, with a field
	ReviewReadDifferently   = "read_differently"   // rule 3, with a field
	ReviewMoreValues        = "more_values"        // rule 3
	ReviewNoSecondReading   = "no_second_reading"  // rule 3
	ReviewOlderCheck        = "older_check"        // rule 3
	ReviewNothingRecognized = "nothing_recognized" // rule 4
)

// ReviewReasons says why the user should check the recognized values
// against the original (docs/API.md, section 2, "When an entry needs a
// review"). It is the one place for the rules: an entry needs a review if
// there is at least one reason (NeedsReview). They are computed on every
// read, so entries stored before need no migration.
//
// Only a ready entry that is not reviewed yet can need a review. The result
// holds every reason that applies, in the order of the rules, then of the
// fields; nil if there is none:
//
//  1. not_checked: the verification is unchecked, nothing could be
//     compared. Also an entry without verification (stored before
//     2026-11-11, seed data). Always alone: the other rules read the result
//     of the check, and there is none.
//  2. not_found: a field is unconfirmed or corrected_unconfirmed.
//  3. The values were found by OCR (source ocr or mixed: a photo or a
//     scanned page). They count as safe only if a second reading model read
//     every field the same (CrossCheck, plan of 10.12.). read_differently:
//     a confirmed field it did not read the same; a corrected field is
//     excepted (rule 2 covers it), and the issuer, which the original shows:
//     the other model only chose another part of the letterhead, such as the
//     practice for the doctor. more_values: it read a value the first
//     model did not (Extra). no_second_reading: there is no CrossCheck, so
//     no field can be named. older_check: found in a PDF text layer
//     (pdf_text), but the check did not yet require every value in the row
//     of its name (NameRowRule, plan item F). A text import needs none.
//  4. nothing_recognized: it is a file and total is 0, so nothing was
//     confirmed. A text import with total 0 needs no review: the user wrote
//     the text.
//
// No reason means "no check needed", not "certainly correct".
func ReviewReasons(e Entry) []ReviewReason {
	if StatusOrReady(e.Status) != EntryReady || e.ReviewedAt != nil {
		return nil
	}
	v := e.Verification
	if v.Status != VerificationChecked { // rule 1, also the zero value
		return []ReviewReason{{Reason: ReviewNotChecked}}
	}
	var reasons []ReviewReason
	for _, f := range v.Fields { // rule 2
		if f.Status == FieldUnconfirmed || f.Status == FieldCorrectedUnconfirmed {
			reasons = append(reasons, ReviewReason{Reason: ReviewNotFound, Field: f.Field})
		}
	}
	switch v.Source { // rule 3
	case SourceOCR, SourceMixed:
		c := v.CrossCheck
		if c == nil {
			reasons = append(reasons, ReviewReason{Reason: ReviewNoSecondReading})
			break
		}
		for _, f := range v.Fields {
			if f.Status == FieldConfirmed && f.Field != "issuer" && !c.agreed(f.Field) {
				reasons = append(reasons, ReviewReason{Reason: ReviewReadDifferently, Field: f.Field})
			}
		}
		if c.Extra > 0 {
			reasons = append(reasons, ReviewReason{Reason: ReviewMoreValues})
		}
	case SourcePDFText:
		if !v.NameRowRule {
			reasons = append(reasons, ReviewReason{Reason: ReviewOlderCheck})
		}
	}
	textImport := e.File.MimeType == MimeText
	if v.Total == 0 && !textImport { // rule 4
		reasons = append(reasons, ReviewReason{Reason: ReviewNothingRecognized})
	}
	return reasons
}

// NeedsReview says whether the user should check the recognized values
// against the original: there is at least one reason (ReviewReasons). The
// full entry and the short form both use it.
func NeedsReview(e Entry) bool {
	return len(ReviewReasons(e)) > 0
}

// ListStatus is the query parameter "status" of GET /entries (API.md 3.2):
// which entries the timeline lists.
type ListStatus string

const (
	// ListReady: only ready entries, as before 2026-12-02; an older app never
	// sees an entry without a type.
	ListReady ListStatus = "ready"
	// ListAll: also the entries that are processing or failed.
	ListAll ListStatus = "all"
)

// ParseListStatus reads the query parameter "status". Empty gives the
// default ListReady.
func ParseListStatus(value string) (ListStatus, error) {
	switch ListStatus(value) {
	case "", ListReady:
		return ListReady, nil
	case ListAll:
		return ListAll, nil
	}
	return "", ErrUnknownValue
}

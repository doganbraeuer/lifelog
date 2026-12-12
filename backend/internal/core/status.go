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

// EntryNotFailedError: only a failed entry can be read again (409
// ENTRY_NOT_FAILED, details.status).
type EntryNotFailedError struct {
	Status EntryStatus
}

func (e *EntryNotFailedError) Error() string {
	return fmt.Sprintf("entry is %s, not failed", e.Status)
}

// NeedsReview says whether the user should check the recognized values
// against the original (docs/API.md, section 2, "When an entry needs a
// review"). It is computed on every read, for the full entry and the short
// form, so entries stored before need no migration.
//
// Only a ready entry that is not reviewed yet can need a review; then any of
// these is enough:
//
//  1. The verification is unchecked: nothing could be compared. Also an
//     entry without verification (stored before 2026-11-11, seed data).
//  2. A field is unconfirmed or corrected_unconfirmed.
//  3. The values were found by OCR (source ocr or mixed: a photo or a
//     scanned page), unless a second reading model read every field the
//     same (CrossCheck, plan of 10.12.): every field it did not agree on
//     needs a review, a corrected field excepted (rule 2 covers it), and
//     so does a value only the second model read (Extra). Or in a PDF text
//     layer (pdf_text) while the check does not yet require every value in
//     the row of its name (NameRowRule, plan item F). A text import needs
//     none.
//  4. It is a file and total is 0: nothing was recognized, so nothing was
//     confirmed. A text import with total 0 needs no review: the user wrote
//     the text.
//
// false means "no check needed", not "certainly correct".
func NeedsReview(e Entry) bool {
	if StatusOrReady(e.Status) != EntryReady || e.ReviewedAt != nil {
		return false
	}
	v := e.Verification
	if v.Status != VerificationChecked { // rule 1, also the zero value
		return true
	}
	for _, f := range v.Fields { // rule 2
		if f.Status == FieldUnconfirmed || f.Status == FieldCorrectedUnconfirmed {
			return true
		}
	}
	switch v.Source { // rule 3
	case SourceOCR, SourceMixed:
		c := v.CrossCheck
		if c == nil || c.Extra > 0 {
			return true
		}
		for _, f := range v.Fields {
			if f.Status == FieldConfirmed && !c.agreed(f.Field) {
				return true
			}
		}
	case SourcePDFText:
		if !v.NameRowRule {
			return true
		}
	}
	textImport := e.File.MimeType == MimeText
	return v.Total == 0 && !textImport // rule 4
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

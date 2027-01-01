// Package core contains the domain logic without database, network or HTTP:
// types, module catalog, sorting and validation rules. Everything here is
// deterministic and covered by unit tests.
package core

import (
	"errors"
	"time"
)

// ErrDuplicate: there already is an entry with exactly this file (same
// SHA-256 hash). The store reports it when the unique index fires.
var ErrDuplicate = errors.New("duplicate: file already exists")

// ErrEntryNotFound: there is no entry with this ID
// (→ 404 ENTRY_NOT_FOUND).
var ErrEntryNotFound = errors.New("entry not found")

// ErrInvalidID: the ID is not an ObjectId (24 hex characters).
var ErrInvalidID = errors.New("invalid ID")

// ErrOriginalMissing: the entry exists, but its original file does not. Must
// not happen (the file is stored before the entry and deleted after it); if
// it does, it is an internal error.
var ErrOriginalMissing = errors.New("original file missing")

// CheckID checks whether id looks like an ObjectId: exactly 24 hex
// characters. This way the API answers "/entries/abc" with 400 instead of
// 404, and the database is not even asked.
func CheckID(id string) error {
	if len(id) != 24 {
		return ErrInvalidID
	}
	for _, r := range id {
		if !('0' <= r && r <= '9' || 'a' <= r && r <= 'f' || 'A' <= r && r <= 'F') {
			return ErrInvalidID
		}
	}
	return nil
}

// Where the document date comes from (docs/API.md, section 2,
// documentDateSource).
const (
	// DateSourceDocument: the date is from the document or the text, or
	// there is none. Also for entries stored before the field existed.
	DateSourceDocument = "document"
	// DateSourceImport: a text import named no date, so the backend set the
	// day of the import (Europe/Vienna). This date is not in the text and
	// is therefore never checked by the verification.
	DateSourceImport = "import"
)

// Entry is a full entry as in docs/API.md, section 2.
type Entry struct {
	ID string // ObjectId as hex string (24 characters)
	// UserID is the owner (docs/API.md, per-user data). The store fills it
	// when reading; it is never part of the API response.
	UserID       string
	Module       string  // e.g. "health"
	Type         string  // e.g. "lab_report", valid within the module; "" while not read (processing, failed)
	DocumentDate *string // "YYYY-MM-DD" or nil if not recognized
	// DocumentDateSource is DateSourceDocument or DateSourceImport.
	DocumentDateSource string
	ImportedAt         time.Time // UTC
	Issuer             *string   // issuing body or nil
	FullText           string
	Facts              []Fact
	File               File
	Corrections        []Correction
	Verification       Verification // check by a second reader; zero value until the upload sets it

	// Status: processing, ready or failed (docs/API.md, section 2). ""
	// counts as ready (StatusOrReady).
	Status EntryStatus
	// Error: why reading failed; for EntryFailed, and for a ready entry whose
	// new reading failed (Rereading). nil otherwise.
	Error *EntryError
	// ReviewedAt: when the user marked the entry as checked (PUT
	// /entries/{id}/review); nil until then. UTC.
	ReviewedAt *time.Time
	// ModelWaits: how often the upload worker put reading off because the
	// model was unavailable (service.ModelWaitDelays). Internal, never part
	// of the API.
	ModelWaits int
	// Reading: how the entry was read; nil for one read before this was stored
	// (2027-01-01). Internal, never part of the API.
	Reading *Reading
	// Rereading: a ready entry is being read again (docs/API.md 3.30). Only
	// together with EntryProcessing. The store keeps the old reading until the
	// new one is complete; whoever asks gets the ProcessingForm. Internal, never
	// part of the API.
	Rereading bool
	// Revision counts the writes of the values and the verification
	// (store: SaveCorrection, SaveCheck, CompleteEntry). A correction
	// or a check is stored only if the entry still has the revision it was
	// computed from (docs/API.md 4, concurrent corrections). 0 for an entry
	// stored before the counter existed. Internal, never part of the API.
	Revision int
}

// Fact is an extracted fact. Value always stays a string, exactly as on the
// document ("14,2", "<0,5"), so nothing is lost by conversion. It is "" if the
// model named the fact but read no value for it.
type Fact struct {
	ID    string // "f1", "f2", …
	Name  string
	Value string
	Unit  *string // nil if the document names no unit
	// Flag: the mark the lab printed next to the value because it is
	// outside the reference range ("H", "L", "+", "*"), exactly as printed;
	// nil if none. Only the lab's own mark, never computed by us or the
	// model (plan of 30.11., point H: no assessment of values).
	Flag *string
	// Reference: the reference range as printed ("12,0 - 16,0", "< 35");
	// nil if none.
	Reference *string
	// Context: what the value refers to, an ID from ReadRules.Contexts; "" if
	// the model was not asked or gave no answer of the list. The label behind
	// the name shows it too (inContext).
	Context string
	// Field: which detail of its kind the value is (Kind.Fields), "" if none.
	// It stays when the user corrects the type to a kind without this field, so
	// it is a field again when the type is set back.
	Field string
	// Row: values with the same number belong together in the document (one
	// infusion of a card), from 1; 0 if the document has only one of them.
	Row int
	// Date: the own date of the value, "YYYY-MM-DD"; nil if it has none, then
	// the document date counts.
	Date *string
}

// ProcessingForm is an entry while it is read (docs/API.md 3.1, "In the
// background"): what it is called and where its file is, nothing that was
// recognized, corrected or checked.
func (e Entry) ProcessingForm() Entry {
	return Entry{
		ID: e.ID, UserID: e.UserID, Module: e.Module, ImportedAt: e.ImportedAt, File: e.File,
		DocumentDateSource: DateSourceDocument,
		Facts:              []Fact{},
		Corrections:        []Correction{},
		Verification:       Unchecked(ReasonNotRun),
		Status:             EntryProcessing,
		ModelWaits:         e.ModelWaits,
		Rereading:          e.Rereading,
		Revision:           e.Revision,
	}
}

// Reading says how an entry was read, so that later it can be told which entries
// were read with an older instruction.
type Reading struct {
	Model       string // e.g. "gemini-3.1-flash-lite", also a stand-in
	Instruction string // reading.Version or reading.TextVersion
	At          time.Time
}

// SaidContext is Context without the answer that there is none: for a reader it
// says the same as no answer.
func (f Fact) SaidContext() string {
	if f.Context == contextNone {
		return ""
	}
	return f.Context
}

// File refers to the stored original file.
type File struct {
	ID       string
	FileName string
	MimeType string
	Size     int64
	Sha256   string // finds duplicates: over the content, for a text import over its day and the text
}

// Correction records the originally recognized and the corrected value.
type Correction struct {
	Field       string
	Recognized  *string
	Corrected   *string
	CorrectedAt time.Time
}

// EntrySummary is the short form for the timeline (without full text, facts
// etc.).
type EntrySummary struct {
	ID                 string
	Module             string
	Type               string // "" while not read
	DocumentDate       *string
	DocumentDateSource string // DateSourceDocument or DateSourceImport
	ImportedAt         time.Time
	Issuer             *string

	// FileName (= File.FileName), so the app can name an entry without a
	// type.
	FileName   string
	Status     EntryStatus // "" counts as ready
	Error      *EntryError
	ReviewedAt *time.Time
	// NeedsReview is NeedsReview of the full entry, computed by the store
	// when it reads the short form.
	NeedsReview bool
}

// DateSourceOrDocument: an entry stored before 2026-11-23 has no source; its
// date always came from the document (or is null).
func DateSourceOrDocument(source string) string {
	if source == "" {
		return DateSourceDocument
	}
	return source
}

// ImportDate gives a text import without a document date the day of its
// import in Europe/Vienna and marks it (DateSourceImport). Entries with a
// date are not changed. The caller only calls it for text imports; files
// keep a missing date (API.md 3.1).
func ImportDate(e *Entry) {
	if e.DocumentDate != nil {
		return
	}
	day := LocalDay(e.ImportedAt)
	e.DocumentDate = &day
	e.DocumentDateSource = DateSourceImport
}

// Chunk is a piece of the full text with its embedding, the basis of search
// (POST /questions). The module is stored in the chunk itself so the vector
// search can filter by it directly.
type Chunk struct {
	EntryID   string
	Module    string
	Position  int // order within the full text, starting at 1
	Text      string
	Embedding []float32
}

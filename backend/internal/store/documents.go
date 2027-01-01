package store

import (
	"fmt"
	"time"

	"go.mongodb.org/mongo-driver/v2/bson"

	"lifelog/backend/internal/core"
)

// The *Doc types describe how an entry looks in MongoDB. They are separate
// from the core types, so the domain logic knows nothing about BSON.
//
// Stored are:
//   - _id as ObjectId
//   - documentDate as string "YYYY-MM-DD" or null. A string instead of a
//     BSON date, so no time zone can shift the date.
//   - importedAt as BSON date (UTC)
//   - lists always as array, never as null
//
// The BSON field names are the same as the JSON names of the API.

type entryDoc struct {
	ID bson.ObjectID `bson:"_id"`
	// UserID is the owner. omitempty: a forgotten owner leaves the field out
	// (the entry is then visible to nobody) instead of storing a zero ID.
	UserID bson.ObjectID `bson:"userId,omitempty"`
	Module string        `bson:"module"`
	// Type is null while the entry is not read yet (processing, failed).
	Type         *string `bson:"type"`
	DocumentDate *string `bson:"documentDate"`
	// DocumentDateSource is missing in entries stored before 2026-11-23;
	// reading them gives core.DateSourceDocument.
	DocumentDateSource string          `bson:"documentDateSource,omitempty"`
	ImportedAt         time.Time       `bson:"importedAt"`
	Issuer             *string         `bson:"issuer"`
	FullText           string          `bson:"fullText"`
	Facts              []factDoc       `bson:"facts"`
	File               fileDoc         `bson:"file"`
	Corrections        []correctionDoc `bson:"corrections"`
	// Verification is missing in entries stored before 2026-11-11 and in
	// seed entries; reading them gives unchecked/not_run.
	Verification *verificationDoc `bson:"verification,omitempty"`

	// Status (processing, ready, failed) is missing in entries stored
	// before 2026-12-02; reading them gives ready (no migration). Always
	// written for new entries.
	Status     string         `bson:"status,omitempty"`
	Error      *entryErrorDoc `bson:"error,omitempty"`
	ReviewedAt *time.Time     `bson:"reviewedAt,omitempty"`
	// Internal, never in the API (queue.go): QueuedAt is the place of a
	// processing entry in the worker's queue (index status_queued), set to
	// importedAt when the entry is accepted and to the time of a retry.
	// Attempts counts how often the worker started it; LockedUntil reserves
	// a started entry for the worker that claimed it.
	QueuedAt    *time.Time `bson:"queuedAt,omitempty"`
	Attempts    int        `bson:"attempts,omitempty"`
	LockedUntil *time.Time `bson:"lockedUntil,omitempty"`
	// ModelWaits: how often reading was put off because the model was
	// unavailable (PostponeEntry; core.Entry.ModelWaits).
	ModelWaits int `bson:"modelWaits,omitempty"`
	// Rereading (core.Entry.Rereading): a ready entry is being read again. Its
	// fields above are still the old reading; toCore gives the processing form.
	Rereading bool `bson:"rereading,omitempty"`
	// Reading (core.Entry.Reading) is missing in entries read before 2027-01-01.
	Reading *readingDoc `bson:"reading,omitempty"`
	// Revision (core.Entry.Revision): raised by every write of the values
	// or the verification; the conditional writes filter by it
	// (revisionIs). Missing in entries stored before 2026-12-17 and in new
	// entries until their first such write: 0 (no migration). toEntryDoc
	// never sets it, so an inserted entry starts without it.
	Revision int `bson:"revision,omitempty"`
}

// readingDoc has exactly the fields of core.Reading.
type readingDoc struct {
	Model       string    `bson:"model"`
	Instruction string    `bson:"instruction"`
	At          time.Time `bson:"at"`
}

func toReadingDoc(r *core.Reading) *readingDoc {
	if r == nil {
		return nil
	}
	d := readingDoc(*r)
	d.At = d.At.UTC()
	return &d
}

func (d *readingDoc) toCore() *core.Reading {
	if d == nil {
		return nil
	}
	r := core.Reading(*d)
	r.At = r.At.UTC()
	return &r
}

// entryErrorDoc is entry.error: why reading failed (core.Entry.Error).
type entryErrorDoc struct {
	Code    string `bson:"code"`
	Message string `bson:"message"`
}

func toEntryErrorDoc(e *core.EntryError) *entryErrorDoc {
	if e == nil {
		return nil
	}
	return &entryErrorDoc{Code: e.Code, Message: e.Message}
}

func (d *entryErrorDoc) toCore() *core.EntryError {
	if d == nil {
		return nil
	}
	return &core.EntryError{Code: d.Code, Message: d.Message}
}

// utcOrNil returns a copy of t in UTC, nil for nil.
func utcOrNil(t *time.Time) *time.Time {
	if t == nil {
		return nil
	}
	u := t.UTC()
	return &u
}

// typeOrNull: an entry that is not read yet has no type; stored as null,
// like a missing date or issuer.
func typeOrNull(t string) *string {
	if t == "" {
		return nil
	}
	return &t
}

func typeOrEmpty(t *string) string {
	if t == nil {
		return ""
	}
	return *t
}

// factDoc and correctionDoc have exactly the field names of core.Fact and
// core.Correction, so they can be converted directly (factDoc(f)).
type factDoc struct {
	ID        string  `bson:"id"`
	Name      string  `bson:"name"`
	Value     string  `bson:"value"`
	Unit      *string `bson:"unit,omitempty"`
	Flag      *string `bson:"flag,omitempty"`
	Reference *string `bson:"reference,omitempty"`
	Context   string  `bson:"context,omitempty"`
	Field     string  `bson:"field,omitempty"`
	Row       int     `bson:"row,omitempty"`
	Date      *string `bson:"date,omitempty"`
}

type fileDoc struct {
	ID       bson.ObjectID `bson:"id"`
	FileName string        `bson:"fileName"`
	MimeType string        `bson:"mimeType"`
	Size     int64         `bson:"size"`
	Sha256   string        `bson:"sha256"`
}

type correctionDoc struct {
	Field       string    `bson:"field"`
	Recognized  *string   `bson:"recognized"`
	Corrected   *string   `bson:"corrected"`
	CorrectedAt time.Time `bson:"correctedAt"`
}

// entrySummaryDoc only reads the fields the timeline needs, plus what
// core.NeedsReview needs: the file type and parts of the verification.
type entrySummaryDoc struct {
	ID                 bson.ObjectID  `bson:"_id"`
	Module             string         `bson:"module"`
	Type               *string        `bson:"type"`
	DocumentDate       *string        `bson:"documentDate"`
	DocumentDateSource string         `bson:"documentDateSource,omitempty"`
	ImportedAt         time.Time      `bson:"importedAt"`
	Issuer             *string        `bson:"issuer"`
	File               summaryFileDoc `bson:"file"`
	Status             string         `bson:"status,omitempty"`
	Error              *entryErrorDoc `bson:"error,omitempty"`
	ReviewedAt         *time.Time     `bson:"reviewedAt,omitempty"`
	Rereading          bool           `bson:"rereading,omitempty"`
	// Verification holds only status, source, total, nameRowRule,
	// crossCheck and the field and status of each field (summaryProjection).
	Verification *verificationDoc `bson:"verification,omitempty"`
}

type summaryFileDoc struct {
	FileName string `bson:"fileName"`
	MimeType string `bson:"mimeType"`
}

// summaryProjection tells MongoDB which fields to send for the list. Full
// text, facts etc. stay in the database, the response stays small. The
// verification fields are what core.NeedsReview reads.
var summaryProjection = bson.D{
	{Key: "module", Value: 1},
	{Key: "type", Value: 1},
	{Key: "documentDate", Value: 1},
	{Key: "documentDateSource", Value: 1},
	{Key: "importedAt", Value: 1},
	{Key: "issuer", Value: 1},
	{Key: "file.fileName", Value: 1},
	{Key: "file.mimeType", Value: 1},
	{Key: "status", Value: 1},
	{Key: "error", Value: 1},
	{Key: "reviewedAt", Value: 1},
	{Key: "rereading", Value: 1},
	{Key: "verification.status", Value: 1},
	{Key: "verification.source", Value: 1},
	{Key: "verification.total", Value: 1},
	{Key: "verification.nameRowRule", Value: 1},
	{Key: "verification.fields.field", Value: 1},
	{Key: "verification.fields.status", Value: 1},
	{Key: "verification.crossCheck", Value: 1},
}

func toEntryDoc(e core.Entry) (entryDoc, error) {
	id, err := bson.ObjectIDFromHex(e.ID)
	if err != nil {
		return entryDoc{}, fmt.Errorf("invalid entry ID: %w", err)
	}
	fileID, err := bson.ObjectIDFromHex(e.File.ID)
	if err != nil {
		return entryDoc{}, fmt.Errorf("invalid file ID: %w", err)
	}

	facts := make([]factDoc, 0, len(e.Facts))
	for _, f := range e.Facts {
		facts = append(facts, factDoc(f))
	}
	corrections := make([]correctionDoc, 0, len(e.Corrections))
	for _, c := range e.Corrections {
		c.CorrectedAt = c.CorrectedAt.UTC()
		corrections = append(corrections, correctionDoc(c))
	}

	status := core.StatusOrReady(e.Status)
	var queuedAt *time.Time
	if status == core.EntryProcessing {
		// Accepted now: it joins the worker's queue at its import time.
		queuedAt = utcOrNil(&e.ImportedAt)
	}

	return entryDoc{
		ID:                 id,
		Module:             e.Module,
		Type:               typeOrNull(e.Type),
		DocumentDate:       e.DocumentDate,
		DocumentDateSource: e.DocumentDateSource,
		ImportedAt:         e.ImportedAt.UTC(),
		Issuer:             e.Issuer,
		FullText:           e.FullText,
		Facts:              facts,
		File: fileDoc{
			ID:       fileID,
			FileName: e.File.FileName,
			MimeType: e.File.MimeType,
			Size:     e.File.Size,
			Sha256:   e.File.Sha256,
		},
		Corrections:  corrections,
		Verification: toVerificationDoc(e.Verification),
		Status:       string(status),
		Error:        toEntryErrorDoc(e.Error),
		ReviewedAt:   utcOrNil(e.ReviewedAt),
		Reading:      toReadingDoc(e.Reading),
		QueuedAt:     queuedAt,
	}, nil
}

func (d entryDoc) toCore() core.Entry {
	facts := make([]core.Fact, 0, len(d.Facts))
	for _, f := range d.Facts {
		facts = append(facts, core.Fact(f))
	}
	corrections := make([]core.Correction, 0, len(d.Corrections))
	for _, c := range d.Corrections {
		corrections = append(corrections, core.Correction(c))
	}
	e := core.Entry{
		ID:                 d.ID.Hex(),
		UserID:             hexOrEmpty(d.UserID),
		Module:             d.Module,
		Type:               typeOrEmpty(d.Type),
		DocumentDate:       d.DocumentDate,
		DocumentDateSource: core.DateSourceOrDocument(d.DocumentDateSource),
		ImportedAt:         d.ImportedAt.UTC(),
		Issuer:             d.Issuer,
		FullText:           d.FullText,
		Facts:              facts,
		File: core.File{
			ID:       d.File.ID.Hex(),
			FileName: d.File.FileName,
			MimeType: d.File.MimeType,
			Size:     d.File.Size,
			Sha256:   d.File.Sha256,
		},
		Corrections:  corrections,
		Verification: d.Verification.toCore(),
		Status:       core.StatusOrReady(core.EntryStatus(d.Status)),
		Error:        d.Error.toCore(),
		ReviewedAt:   utcOrNil(d.ReviewedAt),
		ModelWaits:   d.ModelWaits,
		Reading:      d.Reading.toCore(),
		Rereading:    d.Rereading,
		Revision:     d.Revision,
	}
	if e.Rereading {
		return e.ProcessingForm()
	}
	return e
}

// hexOrEmpty: "" for a missing owner instead of 24 zeros.
func hexOrEmpty(id bson.ObjectID) string {
	if id.IsZero() {
		return ""
	}
	return id.Hex()
}

// toCore also computes NeedsReview, with the same function as the full
// entry, from the projected file type and verification.
func (d entrySummaryDoc) toCore() core.EntrySummary {
	if d.Rereading { // the processing form, as entryDoc.toCore
		d.Type, d.DocumentDate, d.DocumentDateSource, d.Issuer, d.ReviewedAt, d.Verification = nil, nil, "", nil, nil, nil
	}
	s := core.EntrySummary{
		ID:                 d.ID.Hex(),
		Module:             d.Module,
		Type:               typeOrEmpty(d.Type),
		DocumentDate:       d.DocumentDate,
		DocumentDateSource: core.DateSourceOrDocument(d.DocumentDateSource),
		ImportedAt:         d.ImportedAt.UTC(),
		Issuer:             d.Issuer,
		FileName:           d.File.FileName,
		Status:             core.StatusOrReady(core.EntryStatus(d.Status)),
		Error:              d.Error.toCore(),
		ReviewedAt:         utcOrNil(d.ReviewedAt),
	}
	s.NeedsReview = core.NeedsReview(core.Entry{
		Status:       s.Status,
		ReviewedAt:   s.ReviewedAt,
		File:         core.File{FileName: d.File.FileName, MimeType: d.File.MimeType},
		Verification: d.Verification.toCore(),
	})
	return s
}

// chunkDoc is a chunk in the collection "chunks".
//
// The embedding is stored as a plain array of numbers (768 numbers). Atlas
// Vector Search reads exactly this field (path "embedding"); "userId" and
// "module" are registered there as filter fields.
type chunkDoc struct {
	ID        bson.ObjectID `bson:"_id"`
	UserID    bson.ObjectID `bson:"userId,omitempty"`
	EntryID   bson.ObjectID `bson:"entryId"`
	Module    string        `bson:"module"`
	Position  int           `bson:"position"`
	Text      string        `bson:"text"`
	Embedding []float32     `bson:"embedding"`
}

func toChunkDoc(c core.Chunk) (chunkDoc, error) {
	entryID, err := bson.ObjectIDFromHex(c.EntryID)
	if err != nil {
		return chunkDoc{}, fmt.Errorf("invalid entry ID in chunk: %w", err)
	}
	if len(c.Embedding) == 0 {
		return chunkDoc{}, fmt.Errorf("chunk %d has no embedding", c.Position)
	}
	return chunkDoc{
		ID:        bson.NewObjectID(),
		EntryID:   entryID,
		Module:    c.Module,
		Position:  c.Position,
		Text:      c.Text,
		Embedding: c.Embedding,
	}, nil
}

func (d chunkDoc) toCore() core.Chunk {
	return core.Chunk{
		EntryID:   d.EntryID.Hex(),
		Module:    d.Module,
		Position:  d.Position,
		Text:      d.Text,
		Embedding: d.Embedding,
	}
}

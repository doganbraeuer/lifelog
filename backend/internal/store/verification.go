package store

import (
	"context"
	"errors"
	"fmt"
	"time"

	"go.mongodb.org/mongo-driver/v2/bson"
	"go.mongodb.org/mongo-driver/v2/mongo"
	"go.mongodb.org/mongo-driver/v2/mongo/options"

	"lifelog/backend/internal/core"
)

// collOCR holds the words read from each original (text layer or OCR),
// one document per entry with _id = the entry's ID. PATCH checks corrected
// values against them without reading the original again (API.md 3.5).
const collOCR = "ocr"

// verificationDoc is entry.verification in MongoDB. matchPercent is not
// stored; it follows from confirmed and total.
type verificationDoc struct {
	Status    string          `bson:"status"`
	Reason    string          `bson:"reason,omitempty"`
	Source    string          `bson:"source,omitempty"`
	Engine    string          `bson:"engine,omitempty"`
	CheckedAt *time.Time      `bson:"checkedAt,omitempty"`
	Confirmed int             `bson:"confirmed"`
	Corrected int             `bson:"corrected"`
	Total     int             `bson:"total"`
	Fields    []fieldCheckDoc `bson:"fields"`
	// NameRowRule: every value was only looked for in the row of its name
	// (core.Verification.NameRowRule). Missing = false.
	NameRowRule bool `bson:"nameRowRule,omitempty"`
	// CrossCheck: the comparison with a second reading model
	// (core.CrossCheck). Missing = none.
	CrossCheck *crossCheckDoc `bson:"crossCheck,omitempty"`
}

type crossCheckDoc struct {
	Model  string   `bson:"model"`
	Agreed []string `bson:"agreed"`
	Extra  int      `bson:"extra"`
}

type fieldCheckDoc struct {
	Field      string        `bson:"field"`
	Status     string        `bson:"status"`
	Source     string        `bson:"source,omitempty"`
	Confidence *int          `bson:"confidence,omitempty"`
	Locations  []locationDoc `bson:"locations"`
	// Recognized: the check of the recognized value, kept while a correction
	// could not be checked (core.FieldCheck.Recognized). Not in the API.
	Recognized *fieldCheckDoc `bson:"recognized,omitempty"`
}

// locationDoc: page 0 means a range in the full text (start, end).
type locationDoc struct {
	Page   int     `bson:"page"`
	X      float64 `bson:"x,omitempty"`
	Y      float64 `bson:"y,omitempty"`
	Width  float64 `bson:"width,omitempty"`
	Height float64 `bson:"height,omitempty"`
	Start  int     `bson:"start,omitempty"`
	End    int     `bson:"end,omitempty"`
}

// toVerificationDoc: nil for the zero value (an entry from cmd/seed, or
// one stored before verification existed), so the field is left out.
func toVerificationDoc(v core.Verification) *verificationDoc {
	if v.Status == "" {
		return nil
	}
	d := &verificationDoc{
		Status: v.Status, Reason: v.Reason, Source: v.Source, Engine: v.Engine,
		Confirmed: v.Confirmed, Corrected: v.Corrected, Total: v.Total,
		Fields:      make([]fieldCheckDoc, 0, len(v.Fields)),
		NameRowRule: v.NameRowRule,
	}
	if c := v.CrossCheck; c != nil {
		agreed := c.Agreed
		if agreed == nil {
			agreed = []string{}
		}
		d.CrossCheck = &crossCheckDoc{Model: c.Model, Agreed: agreed, Extra: c.Extra}
	}
	if v.CheckedAt != nil {
		t := v.CheckedAt.UTC()
		d.CheckedAt = &t
	}
	for _, f := range v.Fields {
		d.Fields = append(d.Fields, toFieldCheckDoc(f))
	}
	return d
}

func toFieldCheckDoc(f core.FieldCheck) fieldCheckDoc {
	fd := fieldCheckDoc{Field: f.Field, Status: f.Status, Source: f.Source, Confidence: f.Confidence,
		Locations: make([]locationDoc, 0, len(f.Locations))}
	for _, l := range f.Locations {
		fd.Locations = append(fd.Locations, locationDoc{
			Page: l.Page, X: l.Box.X, Y: l.Box.Y, Width: l.Box.W, Height: l.Box.H, Start: l.Start, End: l.End,
		})
	}
	if f.Recognized != nil {
		r := toFieldCheckDoc(*f.Recognized)
		fd.Recognized = &r
	}
	return fd
}

// toCore: a missing verification becomes unchecked/not_run (API.md).
func (d *verificationDoc) toCore() core.Verification {
	if d == nil {
		return core.Unchecked(core.ReasonNotRun)
	}
	v := core.Verification{
		Status: d.Status, Reason: d.Reason, Source: d.Source, Engine: d.Engine,
		Confirmed: d.Confirmed, Corrected: d.Corrected, Total: d.Total,
		Fields:      make([]core.FieldCheck, 0, len(d.Fields)),
		NameRowRule: d.NameRowRule,
	}
	if c := d.CrossCheck; c != nil {
		agreed := c.Agreed
		if agreed == nil {
			agreed = []string{}
		}
		v.CrossCheck = &core.CrossCheck{Model: c.Model, Agreed: agreed, Extra: c.Extra}
	}
	if d.CheckedAt != nil {
		t := d.CheckedAt.UTC()
		v.CheckedAt = &t
	}
	for _, fd := range d.Fields {
		v.Fields = append(v.Fields, fd.toCore())
	}
	return v
}

func (fd fieldCheckDoc) toCore() core.FieldCheck {
	f := core.FieldCheck{Field: fd.Field, Status: fd.Status, Source: fd.Source, Confidence: fd.Confidence,
		Locations: make([]core.Location, 0, len(fd.Locations))}
	for _, l := range fd.Locations {
		f.Locations = append(f.Locations, core.Location{
			Page: l.Page, Box: core.Box{X: l.X, Y: l.Y, W: l.Width, H: l.Height}, Start: l.Start, End: l.End,
		})
	}
	if fd.Recognized != nil {
		r := fd.Recognized.toCore()
		f.Recognized = &r
	}
	return f
}

// ocrDoc holds the words read from one original.
type ocrDoc struct {
	EntryID bson.ObjectID `bson:"_id"`
	UserID  bson.ObjectID `bson:"userId,omitempty"` // owner, as on the entry
	Engine  string        `bson:"engine"`
	Pages   []ocrPageDoc  `bson:"pages"`
	Words   []ocrWordDoc  `bson:"words"`
	// More are the further readings of a scan (core.OCRResult.More). Missing = none:
	// a document from before 2026-12-30, or a file that was read once.
	More [][]ocrWordDoc `bson:"more,omitempty"`
}

type ocrPageDoc struct {
	Number int     `bson:"number"`
	Source string  `bson:"source"`
	Width  float64 `bson:"width"`
	Height float64 `bson:"height"`
}

type ocrWordDoc struct {
	Text       string  `bson:"text"`
	Source     string  `bson:"source"`
	Confidence float64 `bson:"confidence,omitempty"` // only OCR has one
	Page       int     `bson:"page"`
	Line       int     `bson:"line"`
	X          float64 `bson:"x"`
	Y          float64 `bson:"y"`
	Width      float64 `bson:"width"`
	Height     float64 `bson:"height"`
}

// maxStoredWords: with more words than this in all readings, only the first one is
// stored. A word needs up to 200 bytes, and MongoDB takes 16 MB per document. Ten
// pages have about 5,000 words per reading.
const maxStoredWords = 60_000

func toOCRDoc(entryID string, r core.OCRResult) (ocrDoc, error) {
	id, err := bson.ObjectIDFromHex(entryID)
	if err != nil {
		return ocrDoc{}, fmt.Errorf("invalid entry ID: %w", err)
	}
	d := ocrDoc{EntryID: id, Engine: r.Engine,
		Pages: make([]ocrPageDoc, 0, len(r.Pages)), Words: toWordDocs(r.Words)}
	for _, p := range r.Pages {
		d.Pages = append(d.Pages, ocrPageDoc(p))
	}
	total := len(r.Words)
	for _, words := range r.More {
		total += len(words)
	}
	if total <= maxStoredWords {
		for _, words := range r.More {
			d.More = append(d.More, toWordDocs(words))
		}
	}
	return d, nil
}

func toWordDocs(words []core.OCRWord) []ocrWordDoc {
	docs := make([]ocrWordDoc, 0, len(words))
	for _, w := range words {
		docs = append(docs, ocrWordDoc{
			Text: w.Text, Source: w.Source, Confidence: w.Confidence, Page: w.Page, Line: w.Line,
			X: w.Box.X, Y: w.Box.Y, Width: w.Box.W, Height: w.Box.H,
		})
	}
	return docs
}

func (d ocrDoc) toCore() core.OCRResult {
	r := core.OCRResult{Engine: d.Engine,
		Pages: make([]core.OCRPage, 0, len(d.Pages)), Words: wordsToCore(d.Words)}
	for _, p := range d.Pages {
		r.Pages = append(r.Pages, core.OCRPage(p))
	}
	for _, words := range d.More {
		r.More = append(r.More, wordsToCore(words))
	}
	return r
}

func wordsToCore(docs []ocrWordDoc) []core.OCRWord {
	words := make([]core.OCRWord, 0, len(docs))
	for _, w := range docs {
		words = append(words, core.OCRWord{
			Text: w.Text, Source: w.Source, Confidence: w.Confidence, Page: w.Page, Line: w.Line,
			Box: core.Box{X: w.X, Y: w.Y, W: w.Width, H: w.Height},
		})
	}
	return words
}

// SaveOCR stores the words read from the user's original. The upload calls
// it before SaveEntry (file → chunks → words → entry), so it cannot require
// the entry. The worker calls it before CompleteEntry and removes the words
// again if that finds no entry. A check of an existing entry stores its
// words with SaveCheck instead, together with the verification.
func (s *Store) SaveOCR(ctx context.Context, userID, entryID string, r core.OCRResult) error {
	uid, err := ownerID(userID)
	if err != nil {
		return err
	}
	doc, err := toOCRDoc(entryID, r)
	if err != nil {
		return err
	}
	doc.UserID = uid
	if err := s.replaceOCR(ctx, doc); err != nil {
		return fmt.Errorf("save ocr words: %w", err)
	}
	return nil
}

// replaceOCR stores doc as the words of its entry. Replace instead of
// insert: a repeated upload step must not fail because of a leftover
// document with the same _id, and a new check replaces the words of the
// one before. The filter contains the owner: a document of another user
// with this _id is never replaced (the upsert then fails on the duplicate
// _id).
func (s *Store) replaceOCR(ctx context.Context, doc ocrDoc) error {
	_, err := s.ocr.ReplaceOne(ctx, bson.D{{Key: "_id", Value: doc.EntryID}, {Key: "userId", Value: doc.UserID}}, doc,
		options.Replace().SetUpsert(true))
	return err
}

// GetOCR returns the stored words of the user's entry. found is false if
// there are none (text import, unchecked entry, or an entry from before
// verification existed).
func (s *Store) GetOCR(ctx context.Context, userID, entryID string) (r core.OCRResult, found bool, err error) {
	uid, err := ownerID(userID)
	if err != nil {
		return core.OCRResult{}, false, err
	}
	id, err := bson.ObjectIDFromHex(entryID)
	if err != nil {
		return core.OCRResult{}, false, core.ErrInvalidID
	}
	var doc ocrDoc
	err = s.ocr.FindOne(ctx, bson.D{{Key: "_id", Value: id}, {Key: "userId", Value: uid}}).Decode(&doc)
	if errors.Is(err, mongo.ErrNoDocuments) {
		return core.OCRResult{}, false, nil
	}
	if err != nil {
		return core.OCRResult{}, false, fmt.Errorf("read ocr words: %w", err)
	}
	return doc.toCore(), true, nil
}

// DeleteOCR removes the stored words of the user's entry. If there are
// none, that is not an error (text import, or a delete that is repeated).
func (s *Store) DeleteOCR(ctx context.Context, userID, entryID string) error {
	uid, err := ownerID(userID)
	if err != nil {
		return err
	}
	id, err := bson.ObjectIDFromHex(entryID)
	if err != nil {
		return fmt.Errorf("invalid entry ID: %w", err)
	}
	if _, err := s.ocr.DeleteOne(ctx, bson.D{{Key: "_id", Value: id}, {Key: "userId", Value: uid}}); err != nil {
		return fmt.Errorf("delete ocr words: %w", err)
	}
	return nil
}

// SaveCheck stores the result of a check of the user's entry (cmd/ocrcheck
// fills in the verification of entries stored before 2026-11-11, or checks
// every entry again): the verification and, if words is not nil, the words
// it was computed from. Only if the entry is ready and still has revision,
// the revision the check was computed from; the stored revision then goes up
// by 1. Nothing else of the entry is touched. An entry that is being read
// again shows no values (core.Entry.ProcessingForm), so a check of it is
// empty; stored, it would replace the check that RestoreEntry gives back.
//
// With words, both are stored in one transaction: either the verification
// and the words, or nothing. A check that is not stored therefore never
// replaces the words of the check before, which the entry's verification
// and its next correction refer to (API.md 4, concurrent corrections).
//
// found is false if nothing was stored: the entry does not exist
// (anymore), is not the user's, is not ready, or changed since it was read;
// the caller reads it again to tell these apart.
func (s *Store) SaveCheck(ctx context.Context, userID, entryID string, revision int, v core.Verification, words *core.OCRResult) (found bool, err error) {
	uid, err := ownerID(userID)
	if err != nil {
		return false, err
	}
	id, err := bson.ObjectIDFromHex(entryID)
	if err != nil {
		return false, fmt.Errorf("invalid entry ID: %w", err)
	}
	filter := bson.D{{Key: "_id", Value: id}, {Key: "userId", Value: uid}, readyOnly, revisionIs(revision)}
	update := bson.D{{Key: "$set", Value: bson.D{{Key: "verification", Value: toVerificationDoc(v)}}}, raiseRevision}
	if words == nil {
		res, err := s.entries.UpdateOne(ctx, filter, update)
		if err != nil {
			return false, fmt.Errorf("save check: %w", err)
		}
		return res.MatchedCount > 0, nil
	}

	doc, err := toOCRDoc(entryID, *words)
	if err != nil {
		return false, err
	}
	doc.UserID = uid
	sess, err := s.client.StartSession()
	if err != nil {
		return false, fmt.Errorf("save check: %w", err)
	}
	defer sess.EndSession(context.WithoutCancel(ctx))
	// The driver runs this again after a transient conflict (e.g. with a
	// correction or a delete of the same entry); the update then sees the
	// entry as it is now. If it matches nothing, nothing was written, and
	// the empty transaction is committed.
	stored, err := sess.WithTransaction(ctx, func(ctx context.Context) (any, error) {
		res, err := s.entries.UpdateOne(ctx, filter, update)
		if err != nil {
			return false, err
		}
		if res.MatchedCount == 0 {
			return false, nil
		}
		if err := s.replaceOCR(ctx, doc); err != nil {
			return false, err
		}
		return true, nil
	})
	if err != nil {
		return false, fmt.Errorf("save check: %w", err)
	}
	return stored.(bool), nil
}

// OCRIDs returns the entry IDs of all stored words of the user, so
// cmd/ocrcheck can find words whose entry no longer exists.
func (s *Store) OCRIDs(ctx context.Context, userID string) ([]string, error) {
	uid, err := ownerID(userID)
	if err != nil {
		return nil, err
	}
	cur, err := s.ocr.Find(ctx, bson.D{{Key: "userId", Value: uid}}, options.Find().SetProjection(bson.D{{Key: "_id", Value: 1}}))
	if err != nil {
		return nil, fmt.Errorf("list ocr words: %w", err)
	}
	var docs []struct {
		ID bson.ObjectID `bson:"_id"`
	}
	if err := cur.All(ctx, &docs); err != nil {
		return nil, fmt.Errorf("list ocr words: %w", err)
	}
	ids := make([]string, 0, len(docs))
	for _, d := range docs {
		ids = append(ids, d.ID.Hex())
	}
	return ids, nil
}

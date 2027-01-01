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

// The worker's queue (docs/API.md 3.1 "In the background", 3.30; proposal
// of 2026-12-02). The queue is the entries with status processing, ordered
// by queuedAt. The internal fields attempts and lockedUntil are never part
// of the API.

// ClaimNextEntry takes the oldest processing entry of ALL users (by
// queuedAt, then _id) that no worker holds: lockedUntil is missing or before
// now. In one atomic step it adds 1 to attempts and reserves the entry until
// lockedUntil, so a second worker on the same database (another backend)
// never takes an entry that is being read. found is false if nothing is
// waiting.
//
// This is the only store function that reads entries without a user: the
// queue serves everybody. It returns the owner in e.UserID, and every later
// step (OpenFile, SaveChunks, CompleteEntry, …) passes it on and filters by
// it.
func (s *Store) ClaimNextEntry(ctx context.Context, now, lockedUntil time.Time) (e core.Entry, attempts int, found bool, err error) {
	filter := bson.D{
		{Key: "status", Value: string(core.EntryProcessing)},
		{Key: "$or", Value: bson.A{
			bson.D{{Key: "lockedUntil", Value: nil}}, // missing or null
			bson.D{{Key: "lockedUntil", Value: bson.D{{Key: "$lt", Value: now.UTC()}}}},
		}},
	}
	update := bson.D{
		{Key: "$inc", Value: bson.D{{Key: "attempts", Value: 1}}},
		{Key: "$set", Value: bson.D{{Key: "lockedUntil", Value: lockedUntil.UTC()}}},
	}
	opts := options.FindOneAndUpdate().
		SetSort(bson.D{{Key: "queuedAt", Value: 1}, {Key: "_id", Value: 1}}).
		SetReturnDocument(options.After)
	var doc entryDoc
	err = s.entries.FindOneAndUpdate(ctx, filter, update, opts).Decode(&doc)
	if errors.Is(err, mongo.ErrNoDocuments) {
		return core.Entry{}, 0, false, nil
	}
	if err != nil {
		return core.Entry{}, 0, false, fmt.Errorf("claim entry: %w", err)
	}
	return doc.toCore(), doc.Attempts, true, nil
}

// stillProcessing is the filter of the worker's conditional updates: the
// user's entry, only while it is still processing.
func stillProcessing(uid, id bson.ObjectID) bson.D {
	return bson.D{{Key: "_id", Value: id}, {Key: "userId", Value: uid}, {Key: "status", Value: string(core.EntryProcessing)}}
}

// CompleteEntry stores what the worker read and sets the entry ready, as
// the last step of reading it: type, document date and its source, issuer,
// full text, facts, corrections, verification and reading; the error and the lock
// are removed. Only if the user's entry still exists and is still
// processing: found is false if it was deleted (or is no longer processing)
// in the meantime; then nothing is changed and the worker removes its chunks
// and words again. Like every write of the values, it raises the revision
// (core.Entry.Revision).
func (s *Store) CompleteEntry(ctx context.Context, userID string, e core.Entry) (found bool, err error) {
	uid, err := ownerID(userID)
	if err != nil {
		return false, err
	}
	// The same conversion as when saving, so lists, times and null look the
	// same.
	doc, err := toEntryDoc(e)
	if err != nil {
		return false, err
	}
	res, err := s.entries.UpdateOne(ctx, stillProcessing(uid, doc.ID), readingOf(doc))
	if err != nil {
		return false, fmt.Errorf("complete entry: %w", err)
	}
	return res.MatchedCount > 0, nil
}

// readingOf is the update that sets everything recognized and makes the entry
// ready. Nobody has reviewed these values, and it is no longer read again.
func readingOf(doc entryDoc) bson.D {
	return bson.D{
		{Key: "$set", Value: bson.D{
			{Key: "type", Value: doc.Type},
			{Key: "documentDate", Value: doc.DocumentDate},
			{Key: "documentDateSource", Value: doc.DocumentDateSource},
			{Key: "issuer", Value: doc.Issuer},
			{Key: "fullText", Value: doc.FullText},
			{Key: "facts", Value: doc.Facts},
			{Key: "corrections", Value: doc.Corrections},
			{Key: "verification", Value: doc.Verification},
			{Key: "reading", Value: doc.Reading},
			{Key: "status", Value: string(core.EntryReady)},
		}},
		// modelWaits too: a ready entry waits for nothing (Dylan, #53).
		{Key: "$unset", Value: bson.D{{Key: "error", Value: ""}, {Key: "lockedUntil", Value: ""}, {Key: "modelWaits", Value: ""},
			{Key: "reviewedAt", Value: ""}, {Key: "rereading", Value: ""}}},
		raiseRevision,
	}
}

// ReplaceReading ends reading a ready entry again: CompleteEntry, together with
// the chunks and the words (nil: there are none), in one transaction. So the
// entry always has the parts that belong to it, and an error leaves the old
// reading complete. found is false, and nothing is changed, if the entry was
// deleted or is no longer processing.
func (s *Store) ReplaceReading(ctx context.Context, userID string, e core.Entry, chunks []core.Chunk, words *core.OCRResult) (found bool, err error) {
	uid, err := ownerID(userID)
	if err != nil {
		return false, err
	}
	doc, err := toEntryDoc(e)
	if err != nil {
		return false, err
	}
	newChunks, err := chunkDocs(uid, chunks)
	if err != nil {
		return false, err
	}
	var newWords *ocrDoc
	if words != nil {
		w, err := toOCRDoc(e.ID, *words)
		if err != nil {
			return false, err
		}
		w.UserID = uid
		newWords = &w
	}
	sess, err := s.client.StartSession()
	if err != nil {
		return false, fmt.Errorf("replace reading: %w", err)
	}
	defer sess.EndSession(context.WithoutCancel(ctx))
	// The driver runs this again after a transient conflict, e.g. with a delete
	// of the same entry; the update then sees the entry as it is now. So the
	// errors inside are returned as they are, without text around them.
	stored, err := sess.WithTransaction(ctx, func(ctx context.Context) (any, error) {
		res, err := s.entries.UpdateOne(ctx, stillProcessing(uid, doc.ID), readingOf(doc))
		if err != nil {
			return false, err
		}
		if res.MatchedCount == 0 {
			return false, nil
		}
		if _, err := s.chunks.DeleteMany(ctx, chunksOf(uid, doc.ID)); err != nil {
			return false, err
		}
		if len(newChunks) > 0 {
			if _, err := s.chunks.InsertMany(ctx, newChunks); err != nil {
				return false, err
			}
		}
		if newWords != nil {
			return true, s.replaceOCR(ctx, *newWords)
		}
		_, err = s.ocr.DeleteOne(ctx, bson.D{{Key: "_id", Value: doc.ID}, {Key: "userId", Value: uid}})
		return true, err
	})
	if err != nil {
		return false, fmt.Errorf("replace reading: %w", err)
	}
	return stored.(bool), nil
}

// RestoreEntry ends reading a ready entry again without a new reading: it is
// ready as it was, and error says why. Nothing of the old reading was touched, so
// there is nothing else to restore. found is false if the entry was deleted or is
// not being read again.
func (s *Store) RestoreEntry(ctx context.Context, userID, id string, e core.EntryError) (found bool, err error) {
	uid, err := ownerID(userID)
	if err != nil {
		return false, err
	}
	oid, err := bson.ObjectIDFromHex(id)
	if err != nil {
		return false, fmt.Errorf("invalid entry ID: %w", err)
	}
	res, err := s.entries.UpdateOne(ctx, append(stillProcessing(uid, oid), bson.E{Key: "rereading", Value: true}), bson.D{
		{Key: "$set", Value: bson.D{
			{Key: "status", Value: string(core.EntryReady)},
			{Key: "error", Value: toEntryErrorDoc(&e)},
		}},
		{Key: "$unset", Value: bson.D{{Key: "lockedUntil", Value: ""}, {Key: "modelWaits", Value: ""}, {Key: "rereading", Value: ""}}},
	})
	if err != nil {
		return false, fmt.Errorf("restore entry: %w", err)
	}
	return res.MatchedCount > 0, nil
}

// FailEntry marks the user's processing entry as failed with the error
// (code and German message) and removes the lock. Nothing read is stored;
// the original stays. found is false if the entry was deleted or is no
// longer processing.
func (s *Store) FailEntry(ctx context.Context, userID, id string, e core.EntryError) (found bool, err error) {
	uid, err := ownerID(userID)
	if err != nil {
		return false, err
	}
	oid, err := bson.ObjectIDFromHex(id)
	if err != nil {
		return false, fmt.Errorf("invalid entry ID: %w", err)
	}
	res, err := s.entries.UpdateOne(ctx, stillProcessing(uid, oid), bson.D{
		{Key: "$set", Value: bson.D{
			{Key: "status", Value: string(core.EntryFailed)},
			{Key: "error", Value: toEntryErrorDoc(&e)},
		}},
		{Key: "$unset", Value: bson.D{{Key: "lockedUntil", Value: ""}}},
	})
	if err != nil {
		return false, fmt.Errorf("fail entry: %w", err)
	}
	return res.MatchedCount > 0, nil
}

// PostponeEntry puts reading the user's processing entry off until until,
// because the model was unavailable: the entry stays processing and keeps
// its place in the queue, but nobody claims it before until (lockedUntil).
// modelWaits + 1, attempts back to 0 (a postponed attempt finished; the
// crash guard MaxAttempts counts only starts without an end), the error
// stays unset. Only if it is still processing: found is false if it was
// deleted in the meantime.
func (s *Store) PostponeEntry(ctx context.Context, userID, id string, until time.Time) (found bool, err error) {
	uid, err := ownerID(userID)
	if err != nil {
		return false, err
	}
	oid, err := bson.ObjectIDFromHex(id)
	if err != nil {
		return false, fmt.Errorf("invalid entry ID: %w", err)
	}
	res, err := s.entries.UpdateOne(ctx, stillProcessing(uid, oid), bson.D{
		{Key: "$set", Value: bson.D{
			{Key: "lockedUntil", Value: until.UTC()},
			{Key: "attempts", Value: 0},
		}},
		{Key: "$inc", Value: bson.D{{Key: "modelWaits", Value: 1}}},
	})
	if err != nil {
		return false, fmt.Errorf("postpone entry: %w", err)
	}
	return res.MatchedCount > 0, nil
}

// RetryEntry puts the user's failed entry back into the queue (API.md
// 3.30): status processing, no error, start count 0, no model waits, at
// the end of the queue (queuedAt = now), no lock. Only if it is still failed: found is
// false if it was deleted or another retry was faster.
func (s *Store) RetryEntry(ctx context.Context, userID, id string, now time.Time) (found bool, err error) {
	uid, err := ownerID(userID)
	if err != nil {
		return false, err
	}
	oid, err := bson.ObjectIDFromHex(id)
	if err != nil {
		return false, fmt.Errorf("invalid entry ID: %w", err)
	}
	res, err := s.entries.UpdateOne(ctx,
		bson.D{{Key: "_id", Value: oid}, {Key: "userId", Value: uid}, {Key: "status", Value: string(core.EntryFailed)}},
		bson.D{
			{Key: "$set", Value: bson.D{
				{Key: "status", Value: string(core.EntryProcessing)},
				{Key: "attempts", Value: 0},
				{Key: "queuedAt", Value: now.UTC()},
			}},
			{Key: "$unset", Value: bson.D{{Key: "error", Value: ""}, {Key: "lockedUntil", Value: ""}, {Key: "modelWaits", Value: ""}}},
		})
	if err != nil {
		return false, fmt.Errorf("retry entry: %w", err)
	}
	return res.MatchedCount > 0, nil
}

// RereadEntry puts the user's ready entry into the queue to read it again
// (API.md 3.30), like RetryEntry. Its old reading stays stored (rereading). Only
// if it is ready and still has revision, the revision the caller saw: a
// correction stored since then would be lost without the user knowing. The
// revision goes up, so a correction computed before is not stored on an entry
// that is being read: it looks again and finds it processing.
func (s *Store) RereadEntry(ctx context.Context, userID, id string, revision int, now time.Time) (found bool, err error) {
	uid, err := ownerID(userID)
	if err != nil {
		return false, err
	}
	oid, err := bson.ObjectIDFromHex(id)
	if err != nil {
		return false, fmt.Errorf("invalid entry ID: %w", err)
	}
	res, err := s.entries.UpdateOne(ctx,
		bson.D{{Key: "_id", Value: oid}, {Key: "userId", Value: uid}, readyOnly, revisionIs(revision)},
		bson.D{
			{Key: "$set", Value: bson.D{
				{Key: "status", Value: string(core.EntryProcessing)},
				{Key: "attempts", Value: 0},
				{Key: "queuedAt", Value: now.UTC()},
				{Key: "rereading", Value: true},
			}},
			{Key: "$unset", Value: bson.D{{Key: "error", Value: ""}, {Key: "lockedUntil", Value: ""}, {Key: "modelWaits", Value: ""}}},
			raiseRevision,
		})
	if err != nil {
		return false, fmt.Errorf("read entry again: %w", err)
	}
	return res.MatchedCount > 0, nil
}

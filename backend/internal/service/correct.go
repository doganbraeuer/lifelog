package service

import (
	"context"
	"errors"
	"fmt"
	"log/slog"
	"time"

	"lifelog/backend/internal/core"
)

// ErrEntryChanged: the entry changed between reading it and storing what
// was computed from it (another correction, or a check by cmd/ocrcheck).
// Never an API code of its own: a correction applies the request again
// (Correct), and after the last attempt the request answers 500.
var ErrEntryChanged = errors.New("entry changed since it was read")

// correctAttempts: how often Correct applies a request to the entry as it
// is stored. Each new attempt needs another write of the same entry in the
// few milliseconds between reading and storing.
const correctAttempts = 3

// CorrectionStore is what correcting and reviewing need from the database.
// Implemented by store.Store. Every method filters by the user.
type CorrectionStore interface {
	GetEntry(ctx context.Context, userID, id string) (e core.Entry, found bool, err error)
	GetOCR(ctx context.Context, userID, entryID string) (r core.OCRResult, found bool, err error)
	// SaveCorrection stores only if the entry still has e.Revision; found
	// is false if it changed or no longer exists.
	//
	// Both writes return the entry as it is stored after them, read in the
	// same step: the answer of a request then has what another request
	// stored in the meantime (a review, corrected values).
	SaveCorrection(ctx context.Context, userID string, e core.Entry) (stored core.Entry, found bool, err error)
	MarkReviewed(ctx context.Context, userID, id string, at time.Time) (stored core.Entry, found bool, err error)
}

// Corrector corrects recognized values of an entry (docs/API.md 3.5).
type Corrector struct {
	store CorrectionStore
	now   func() time.Time
}

func NewCorrector(s CorrectionStore) *Corrector {
	return &Corrector{store: s, now: time.Now}
}

// Correct:
//
//  1. Check the user and the ID, load the user's entry. An entry of another
//     user is "not found", and nothing is changed. An entry that is not
//     ready (processing, failed) has nothing to correct yet:
//     *core.EntryNotReadyError (409 ENTRY_NOT_READY). If a ready entry
//     starts to be read again after this step, its revision goes up
//     (store.RereadEntry): step 5 stores nothing, and the next attempt
//     finds it processing here.
//  2. core.Correct: check everything, then apply rules 1–4.
//  3. If nothing changed: write nothing, return the entry unchanged
//     (API.md 3.5).
//  4. Check the values again (reverify), so corrected fields show whether
//     the new value is in the original.
//  5. Store the correctable fields and the verification, only if the
//     entry still has the revision read in step 1 (store.SaveCorrection).
//     The answer is the entry as stored, so a review stored since step 1
//     is in it (a review does not raise the revision).
//
// If another write came between steps 1 and 5 (a simultaneous correction,
// or a check by cmd/ocrcheck), nothing is stored and the request starts
// again at step 1 with the entry as it is now: both changes are kept, and
// a field changed by both ends with the value of the later request (API.md
// 4, concurrent corrections). All attempts use the same correctedAt. A
// change that no longer applies answers as if it came first: the entry was
// deleted (core.ErrEntryNotFound), or its values already apply (no write).
// After the last of correctAttempts attempts the entry is read once more,
// without another write: if it was deleted, the error is
// core.ErrEntryNotFound as on the first attempt; otherwise it wraps
// ErrEntryChanged. Either way nothing of the request is stored.
//
// Errors: core.ErrNoUser, core.ErrInvalidID, core.ErrEntryNotFound,
// *core.EntryNotReadyError, the errors of core.Correct
// (*core.CorrectionError), ErrEntryChanged or an internal error.
func (c *Corrector) Correct(ctx context.Context, userID, id string, ch core.Change) (core.Entry, error) {
	// Milliseconds, because MongoDB stores times with that precision: the
	// response and a later query then show the same (as on upload).
	now := c.now().UTC().Truncate(time.Millisecond)
	for attempt := 1; ; attempt++ {
		e, err := c.readyEntry(ctx, userID, id)
		if err != nil {
			return core.Entry{}, err
		}
		updated, saved, err := c.apply(ctx, userID, e, ch, now)
		if err != nil || saved {
			return updated, err
		}
		if attempt == correctAttempts {
			// A miss means changed or deleted; only a read tells them apart.
			if _, found, err := c.store.GetEntry(ctx, userID, id); err != nil {
				return core.Entry{}, err
			} else if !found {
				return core.Entry{}, core.ErrEntryNotFound
			}
			return core.Entry{}, fmt.Errorf("entry %s: changed during %d attempts, correction not stored: %w",
				id, correctAttempts, ErrEntryChanged)
		}
		// Only IDs and the count, never values.
		slog.Info("entry changed while correcting, applying the correction again", "entry", id, "user", userID,
			"attempt", attempt+1)
	}
}

// apply runs steps 2–5 of Correct on the entry e as read. saved is false if
// the entry changed (or was deleted) since it was read; then nothing is
// stored. Without a change it stores nothing and reports saved, with the
// entry as read.
func (c *Corrector) apply(ctx context.Context, userID string, e core.Entry, ch core.Change, now time.Time) (core.Entry, bool, error) {
	updated, changed, err := core.Correct(e, ch, now)
	if err != nil {
		return core.Entry{}, false, err
	}
	if len(changed) == 0 {
		slog.Info("correction without change", "entry", e.ID, "user", userID)
		return updated, true, nil
	}

	updated.Verification, err = c.reverify(ctx, userID, updated, changed, now)
	if err != nil {
		return core.Entry{}, false, err
	}

	stored, saved, err := c.store.SaveCorrection(ctx, userID, updated)
	if err != nil || !saved {
		return core.Entry{}, false, err
	}
	// Only field names and counts, never values.
	slog.Info("correction saved", "entry", e.ID, "user", userID, "fields", changed,
		"confirmed", stored.Verification.Confirmed, "corrected", stored.Verification.Corrected)
	return stored, true, nil
}

// readyEntry checks the user and the ID and loads the user's entry; it must
// be ready.
func (c *Corrector) readyEntry(ctx context.Context, userID, id string) (core.Entry, error) {
	if userID == "" {
		return core.Entry{}, core.ErrNoUser
	}
	if err := core.CheckID(id); err != nil {
		return core.Entry{}, err
	}
	e, found, err := c.store.GetEntry(ctx, userID, id)
	if err != nil {
		return core.Entry{}, err
	}
	if !found {
		return core.Entry{}, core.ErrEntryNotFound
	}
	if status := core.StatusOrReady(e.Status); status != core.EntryReady {
		return core.Entry{}, &core.EntryNotReadyError{Status: status}
	}
	return e, nil
}

// Review marks the user's entry as checked (docs/API.md 3.31): the user has
// compared the recognized values with the original. It sets reviewedAt to
// now; if it is already set, the first time stays and nothing changes
// (idempotent). Also allowed for an entry with needsReview false.
// Corrections do not set it, and it is never taken back. The answer is the
// entry as stored, with a correction that came in the meantime.
//
// Errors: core.ErrNoUser, core.ErrInvalidID, core.ErrEntryNotFound,
// *core.EntryNotReadyError (processing or failed) or an internal error.
func (c *Corrector) Review(ctx context.Context, userID, id string) (core.Entry, error) {
	e, err := c.readyEntry(ctx, userID, id)
	if err != nil {
		return core.Entry{}, err
	}
	if e.ReviewedAt != nil {
		return e, nil
	}
	at := c.now().UTC().Truncate(time.Millisecond)
	stored, found, err := c.store.MarkReviewed(ctx, userID, id, at)
	if err != nil {
		return core.Entry{}, err
	}
	if !found {
		// Deleted in the meantime, or a simultaneous review was faster.
		current, found, err := c.store.GetEntry(ctx, userID, id)
		if err != nil {
			return core.Entry{}, err
		}
		if !found {
			return core.Entry{}, core.ErrEntryNotFound
		}
		if current.ReviewedAt == nil {
			return core.Entry{}, fmt.Errorf("entry %s: review not stored", id)
		}
		return current, nil
	}
	slog.Info("entry reviewed", "entry", id, "user", userID)
	return stored, nil
}

// reverify checks the corrected entry against what was read at upload,
// without reading the original again:
//
//   - unchecked stays unchecked (nothing was read).
//   - Text import: against the full text, which never changes.
//   - File: against the words stored at upload (collection ocr).
//
// If the words of a checked entry are missing (must not happen: the upload
// stores them before the entry), a warning is logged and the changed fields
// cannot be checked: core.VerifyWithoutWords makes a corrected field
// corrected_unconfirmed and keeps every other field. The correction itself
// is still saved.
func (c *Corrector) reverify(ctx context.Context, userID string, e core.Entry, changed []string, now time.Time) (core.Verification, error) {
	old := e.Verification
	if old.Status != core.VerificationChecked {
		return old, nil
	}
	if old.Source == core.SourceText {
		return core.VerifyText(e, now), nil
	}
	words, found, err := c.store.GetOCR(ctx, userID, e.ID)
	if err != nil {
		return core.Verification{}, err
	}
	if !found {
		slog.Warn("ocr words missing, changed fields not checked", "entry", e.ID, "fields", changed)
		return core.VerifyWithoutWords(e, changed), nil
	}
	return core.Verify(e, words, now), nil
}

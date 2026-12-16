package service

import (
	"context"
	"fmt"
	"log/slog"
	"time"

	"lifelog/backend/internal/core"
)

// CorrectionStore is what correcting and reviewing need from the database.
// Implemented by store.Store. Every method filters by the user.
type CorrectionStore interface {
	GetEntry(ctx context.Context, userID, id string) (e core.Entry, found bool, err error)
	GetOCR(ctx context.Context, userID, entryID string) (r core.OCRResult, found bool, err error)
	SaveCorrection(ctx context.Context, userID string, e core.Entry) (found bool, err error)
	MarkReviewed(ctx context.Context, userID, id string, at time.Time) (found bool, err error)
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
//     *core.EntryNotReadyError (409 ENTRY_NOT_READY). A ready entry stays
//     ready, so no later step can meet another status.
//  2. core.Correct: check everything, then apply rules 1–4.
//  3. If nothing changed: write nothing, return the entry unchanged
//     (API.md 3.5).
//  4. Check the values again (reverify), so corrected fields show whether
//     the new value is in the original.
//  5. Store the correctable fields and the verification.
//
// Without a lock: two simultaneous corrections of the same entry can
// overwrite each other (API.md 4, concurrent corrections).
//
// Errors: core.ErrNoUser, core.ErrInvalidID, core.ErrEntryNotFound,
// *core.EntryNotReadyError, the errors of core.Correct
// (*core.CorrectionError) or an internal error.
func (c *Corrector) Correct(ctx context.Context, userID, id string, ch core.Change) (core.Entry, error) {
	e, err := c.readyEntry(ctx, userID, id)
	if err != nil {
		return core.Entry{}, err
	}

	// Milliseconds, because MongoDB stores times with that precision: the
	// response and a later query then show the same (as on upload).
	now := c.now().UTC().Truncate(time.Millisecond)
	updated, changed, err := core.Correct(e, ch, now)
	if err != nil {
		return core.Entry{}, err
	}
	if len(changed) == 0 {
		slog.Info("correction without change", "entry", id, "user", userID)
		return updated, nil
	}

	updated.Verification, err = c.reverify(ctx, userID, updated, changed, now)
	if err != nil {
		return core.Entry{}, err
	}

	found, err := c.store.SaveCorrection(ctx, userID, updated)
	if err != nil {
		return core.Entry{}, err
	}
	if !found {
		// Deleted between reading and writing.
		return core.Entry{}, core.ErrEntryNotFound
	}
	// Only field names and counts, never values.
	slog.Info("correction saved", "entry", id, "user", userID, "fields", changed,
		"confirmed", updated.Verification.Confirmed, "corrected", updated.Verification.Corrected)
	return updated, nil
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
// Corrections do not set it, and it is never taken back.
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
	found, err := c.store.MarkReviewed(ctx, userID, id, at)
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
	e.ReviewedAt = &at
	return e, nil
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

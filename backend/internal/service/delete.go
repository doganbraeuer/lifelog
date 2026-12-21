package service

import (
	"context"
	"log/slog"
	"time"

	"lifelog/backend/internal/core"
)

// DeleteStore is what deleting needs from the database. Implemented by
// store.Store. Every method filters by the user. DeleteChunks, DeleteOCR and
// DeleteFile must not return an error if there is nothing (left) to delete.
type DeleteStore interface {
	GetEntry(ctx context.Context, userID, id string) (e core.Entry, found bool, err error)
	DeleteChunks(ctx context.Context, userID, entryID string) error
	DeleteOCR(ctx context.Context, userID, entryID string) error
	DeleteFile(ctx context.Context, userID, id string) error
	DeleteEntry(ctx context.Context, userID, id string) (found bool, err error)
}

// deleteTimeout: time for the four delete steps. They keep running without
// the request's context (see Delete), so they need a limit of their own.
const deleteTimeout = 30 * time.Second

// Deleter deletes an entry with its chunks, stored words and original file
// (docs/API.md 3.7).
type Deleter struct {
	store DeleteStore
}

func NewDeleter(s DeleteStore) *Deleter {
	return &Deleter{store: s}
}

// Delete:
//
//  1. Check the user and the ID, load the user's entry (it names the ID of
//     the original file). An entry of another user is "not found".
//  2. Delete the chunks: from now on search no longer finds the entry.
//  3. Delete the words read from the original (collection ocr).
//  4. Delete the original file. If it is already missing, that is no error.
//  5. Delete the entry last.
//  6. Delete the words once more: a check by cmd/ocrcheck -write may have
//     stored them between steps 3 and 5, and its conditional update of the
//     verification may have found the entry still there. Only if the entry
//     was not ready (processing, or failed and perhaps retried at the same
//     moment), the chunks too: the worker may have stored chunks and words
//     between steps 2 and 5, and its final conditional update may have
//     found the entry still there. What the worker stores after step 5, it
//     removes itself, because it then finds the entry gone (settle,
//     docs/API.md 3.7). A check stores nothing after step 5: its
//     transaction matches no entry. The upload is not given back.
//
// Every step filters by the user, so even a wrong ID can never delete
// something of someone else.
//
// If a step fails, Delete stops. The entry is then still visible, and
// calling again cleans up the rest.
//
// From step 2 on, deleting runs to completion even if the app drops the
// connection (context.WithoutCancel). Otherwise an entry without file and
// chunks could be left behind, which the timeline shows but whose original
// can no longer be opened.
//
// Errors: core.ErrNoUser, core.ErrInvalidID, core.ErrEntryNotFound (also
// when deleting a second time, and for entries of other users) or an
// internal error.
func (d *Deleter) Delete(ctx context.Context, userID, id string) error {
	if userID == "" {
		return core.ErrNoUser
	}
	if err := core.CheckID(id); err != nil {
		return err
	}
	e, found, err := d.store.GetEntry(ctx, userID, id)
	if err != nil {
		return err
	}
	if !found {
		return core.ErrEntryNotFound
	}

	ctx, cancel := context.WithTimeout(context.WithoutCancel(ctx), deleteTimeout)
	defer cancel()

	if err := d.store.DeleteChunks(ctx, userID, id); err != nil {
		return err
	}
	if err := d.store.DeleteOCR(ctx, userID, id); err != nil {
		return err
	}
	if err := d.store.DeleteFile(ctx, userID, e.File.ID); err != nil {
		return err
	}
	found, err = d.store.DeleteEntry(ctx, userID, id)
	if err != nil {
		return err
	}
	if !found {
		// A simultaneous call was faster.
		return core.ErrEntryNotFound
	}
	// Step 6. The entry is gone already, so a failure here only leaves parts
	// nobody can see (questions drop chunks without an entry); it is
	// logged, and deleting counts as done.
	if core.StatusOrReady(e.Status) != core.EntryReady {
		if err := d.store.DeleteChunks(ctx, userID, id); err != nil {
			slog.Error("delete: chunks of an entry that was being read not removed", "entry", id, "error", err)
		}
	}
	if err := d.store.DeleteOCR(ctx, userID, id); err != nil {
		slog.Error("delete: ocr words stored while the entry was deleted not removed", "entry", id, "error", err)
	}
	// Only IDs, never content.
	slog.Info("entry deleted", "entry", id, "user", userID)
	return nil
}

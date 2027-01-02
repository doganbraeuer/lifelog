package service

import (
	"context"
	"errors"
	"fmt"
	"io"
	"log/slog"
	"time"

	"lifelog/backend/internal/core"
	"lifelog/backend/internal/llm"
)

// Uploads in the background (docs/API.md 3.1 "In the background", 3.30;
// proposal of 2026-12-02).

// WorkerStore is what the worker needs from the database. Implemented by
// store.Store. ClaimNextEntry is the only method without a user: the queue
// serves all users. Every later step passes the owner of the claimed entry
// on, and the store filters by it.
type WorkerStore interface {
	ClaimNextEntry(ctx context.Context, now, lockedUntil time.Time) (e core.Entry, attempts int, found bool, err error)
	OpenFile(ctx context.Context, userID, fileID string) (content io.ReadCloser, length int64, err error)
	GetEntry(ctx context.Context, userID, id string) (e core.Entry, found bool, err error)
	SaveChunks(ctx context.Context, userID string, chunks []core.Chunk) error
	DeleteChunks(ctx context.Context, userID, entryID string) error
	SaveOCR(ctx context.Context, userID, entryID string, r core.OCRResult) error
	DeleteOCR(ctx context.Context, userID, entryID string) error
	CompleteEntry(ctx context.Context, userID string, e core.Entry) (found bool, err error)
	FailEntry(ctx context.Context, userID, id string, e core.EntryError) (found bool, err error)
	PostponeEntry(ctx context.Context, userID, id string, until time.Time) (found bool, err error)
	// ReplaceReading and RestoreEntry end reading a ready entry again
	// (core.Entry.Rereading): with the new reading, all of it or nothing, or with
	// the old one.
	ReplaceReading(ctx context.Context, userID string, e core.Entry, chunks []core.Chunk, words *core.OCRResult) (found bool, err error)
	RestoreEntry(ctx context.Context, userID, id string, e core.EntryError) (found bool, err error)
}

// ModelWaitDelays: if the model is unavailable (MODEL_UNAVAILABLE, e.g.
// Gemini overloaded), the worker does not mark the entry failed at once but
// reads it again after these pauses; only after the last one it becomes
// failed. Gemini overloads usually last minutes, and a user who uploaded
// 30 files should not have to tap „Erneut versuchen“ for each (Dylan,
// 2026-12-03). Meanwhile the entry stays processing (spinner in the app).
var ModelWaitDelays = []time.Duration{2 * time.Minute, 10 * time.Minute, 30 * time.Minute}

const (
	// MaxAttempts: an entry is started at most this often. One that is
	// still processing after that (the backend crashed or was stopped while
	// reading it each time) becomes failed with INTERNAL_ERROR, so no entry
	// stays processing forever.
	MaxAttempts = 3
	// WorkerPoll: how often the worker looks for entries without being
	// woken: after a restart, and for entries whose lock has ended.
	WorkerPoll = 30 * time.Second
	// entryTimeout: one entry may take this long, as a guard against a
	// hanging call; one hanging entry must not block the only queue. The
	// limits inside add up to at most 250 s: reading 110 s, embedding 20 s
	// and the second model 120 s (stand-in or cross-check, never both). OCR
	// runs at the same time as reading and embedding and has less time than
	// both together (BackgroundOCRTimeout, 120 s). The rest is for loading and
	// storing.
	entryTimeout = 5 * time.Minute
	// entryLock: a claimed entry is reserved this long (lockedUntil). Longer
	// than entryTimeout and cleaning up (cleanupTimeout), so no second
	// worker (a second backend on the same database) takes an entry that is
	// being read. After a crash the entry is read again at the latest when
	// the lock ends.
	entryLock = 7 * time.Minute
)

// UploadWorker reads the entries accepted with mode=background, one after
// another, in the order they were accepted, for all users together. There
// is exactly one per process (cmd/server). It uses the Uploader's steps 4–6
// (read), so both ways read the same.
type UploadWorker struct {
	store    WorkerStore
	uploader *Uploader
	now      func() time.Time
	poll     time.Duration
	timeout  time.Duration
	waits    []time.Duration // ModelWaitDelays; shorter in tests
}

// NewUploadWorker creates the worker for the entries u accepts. It wakes up
// when u accepts or retries an entry.
func NewUploadWorker(s WorkerStore, u *Uploader) *UploadWorker {
	return &UploadWorker{store: s, uploader: u, now: time.Now, poll: WorkerPoll, timeout: entryTimeout, waits: ModelWaitDelays}
}

// Run works until ctx ends: it reads every entry that is waiting, then
// waits until it is woken or the poll interval has passed. ctx is the
// worker's own (never a request's); when it ends, the entry being read stays
// processing and is read again after the restart.
func (w *UploadWorker) Run(ctx context.Context) {
	slog.Info("upload worker started", "poll", w.poll)
	t := time.NewTicker(w.poll)
	defer t.Stop()
	for {
		for w.next(ctx) {
		}
		select {
		case <-ctx.Done():
			slog.Info("upload worker stopped")
			return
		case <-w.uploader.wake:
		case <-t.C:
		}
	}
}

// next claims one entry and reads it. It returns false if nothing is
// waiting, if the worker is stopping, or if the database failed (claim,
// complete or fail): then the worker waits for the next tick or wake
// instead of trying again at once. The same after a panic outside process
// (claim or fail): the entry is read again when its lock ends.
func (w *UploadWorker) next(ctx context.Context) (goOn bool) {
	if ctx.Err() != nil {
		return false
	}
	var e core.Entry
	defer func() {
		if panicked(recover(), e.ID, "queue") != nil {
			goOn = false
		}
	}()
	now := w.now()
	e, attempts, found, err := w.store.ClaimNextEntry(ctx, now, now.Add(entryLock))
	if err != nil {
		if ctx.Err() == nil {
			slog.Error("upload worker", "step", "claim", "code", core.EntryErrorInternal.Code, "error", err)
		}
		return false
	}
	if !found {
		return false
	}
	if attempts > MaxAttempts {
		return w.giveUp(ctx, e)
	}
	return w.process(ctx, e)
}

// process reads the claimed entry: load the original, steps 4–6, store. A
// panic ends the step like an error of it.
func (w *UploadWorker) process(ctx context.Context, e core.Entry) (goOn bool) {
	start := time.Now()
	ectx, cancel := context.WithTimeout(ctx, w.timeout)
	defer cancel()
	step := "load"
	defer func() {
		if perr := panicked(recover(), e.ID, step); perr != nil {
			if step == "save" {
				goOn = w.settle(ctx, e, perr, start)
			} else {
				goOn = w.fail(ctx, e, step, perr, start)
			}
		}
	}()

	data, err := readOriginal(ectx, w.store, e.UserID, e.File.ID)
	if err != nil {
		return w.fail(ctx, e, step, err, start)
	}
	step = "read"
	in := w.uploader.inputOf(e, data)
	in.noRefund = e.ModelWaits > 0 // given back at the first unavailable attempt already
	// No client is waiting: no earlier limits for the model calls, and more
	// time for reading the original.
	r, err := w.uploader.read(ectx, in, e, w.now().UTC().Truncate(time.Millisecond), readLimits{ocr: BackgroundOCRTimeout, allReadings: true})
	if err != nil {
		return w.fail(ctx, e, step, err, start)
	}
	step = "save"
	return w.save(ctx, ectx, e, r, start)
}

// save stores what was read: chunks, then the words, then the entry with
// status ready LAST, as a conditional update (CompleteEntry: only if the
// entry still exists and is still processing). Until then a question finds
// nothing (only ready entries are sources). If the entry was deleted in the
// meantime, the worker removes its chunks and words again, also when it is
// stopping (settle).
//
// An entry that is read again still has its old chunks and words. They are
// replaced together with the entry in one step (ReplaceReading), so an error in
// the middle never leaves it without them.
func (w *UploadWorker) save(ctx, ectx context.Context, e core.Entry, r readResult, start time.Time) bool {
	if e.Rereading {
		found, err := w.store.ReplaceReading(ectx, e.UserID, r.entry, r.chunks, r.words)
		return w.saved(ctx, e, found, err, start)
	}
	// What an interrupted attempt may have left, so nothing is stored twice.
	if err := w.removeParts(ectx, e); err != nil {
		return w.settle(ctx, e, err, start)
	}
	if err := w.store.SaveChunks(ectx, e.UserID, r.chunks); err != nil {
		return w.settle(ctx, e, err, start)
	}
	if r.words != nil {
		if err := w.store.SaveOCR(ectx, e.UserID, e.ID, *r.words); err != nil {
			return w.settle(ctx, e, err, start)
		}
	}
	found, err := w.store.CompleteEntry(ectx, e.UserID, r.entry)
	return w.saved(ctx, e, found, err, start)
}

// saved ends the last step of save, which returned found and err.
func (w *UploadWorker) saved(ctx context.Context, e core.Entry, found bool, err error, start time.Time) bool {
	if err != nil {
		w.settle(ctx, e, err, start)
		return false // the database failed: wait before the next entry
	}
	if !found {
		return w.settle(ctx, e, nil, start)
	}
	slog.Info("upload worker: entry ready", "entry", e.ID, "step", "save", "duration", time.Since(start))
	return true
}

// settle ends a save that did not succeed: err is the error of a save step,
// or nil if CompleteEntry found no processing entry. It reads the entry
// again with a context of its own: a worker that is stopping may have been
// interrupted after a delete of the entry had finished, and then nothing
// would read the entry again and remove what was stored.
//
//   - Deleted: its chunks and words are removed. No refund.
//   - Ready: CompleteEntry was applied and only its answer was lost;
//     everything stays.
//   - Otherwise (still processing, or the read failed): after an error, as
//     fail (a stopping worker leaves the entry processing); without one, the
//     result is discarded. Of an entry that is read again nothing is removed:
//     ReplaceReading stored nothing, and the parts are those of the old reading.
func (w *UploadWorker) settle(ctx context.Context, e core.Entry, err error, start time.Time) bool {
	cctx, cancel := cleanupContext(ctx)
	defer cancel()
	current, found, rerr := w.store.GetEntry(cctx, e.UserID, e.ID)
	switch {
	case rerr == nil && found && core.StatusOrReady(current.Status) == core.EntryReady:
		slog.Info("upload worker: entry ready", "entry", e.ID, "step", "save", "duration", time.Since(start))
		return ctx.Err() == nil
	case rerr == nil && !found:
		w.discard(cctx, e, start)
		return ctx.Err() == nil
	case err != nil:
		return w.fail(ctx, e, "save", err, start)
	case e.Rereading:
		slog.Warn("upload worker: result discarded, the entry changed while it was read again", "entry", e.ID,
			"step", "save", "duration", time.Since(start))
		return true
	default:
		w.discard(cctx, e, start)
		return true
	}
}

// discard removes the chunks and words of an entry deleted while it was
// read: nothing of it is stored.
func (w *UploadWorker) discard(ctx context.Context, e core.Entry, start time.Time) {
	if err := w.removeParts(ctx, e); err != nil {
		slog.Error("upload worker: parts of a deleted entry not removed", "entry", e.ID, "step", "save",
			"code", core.EntryErrorInternal.Code, "error", err)
	}
	slog.Info("upload worker: entry deleted while it was read, result discarded", "entry", e.ID,
		"step", "save", "duration", time.Since(start))
}

// fail ends a failed attempt: nothing read is kept (chunks and words are
// removed), the original stays, and the entry becomes failed with the same
// code and German message as a synchronous upload. The upload was already
// given back to the daily limit if the model was unavailable (read). The
// verification never makes an entry fail: it is never an error here.
//
// An entry that was read again becomes ready with its old reading, and nothing
// of it is removed (removeNew, end).
//
// If the worker is stopping, nothing changes: the entry stays processing and
// is read again after the restart. fail returns false if FailEntry failed
// (the database), so the worker waits.
func (w *UploadWorker) fail(ctx context.Context, e core.Entry, step string, err error, start time.Time) bool {
	if ctx.Err() != nil {
		slog.Info("upload worker: interrupted, entry stays processing", "entry", e.ID, "step", step)
		return false
	}
	ee := entryErrorOf(err)
	cctx, cancel := cleanupContext(ctx)
	defer cancel()
	w.removeNew(cctx, e, step)
	if ee.Code == core.EntryErrorModelUnavailable.Code && e.ModelWaits < len(w.waits) {
		return w.postpone(cctx, e, step, start)
	}
	if ee.Code == core.EntryErrorInternal.Code {
		// Only for an internal error the cause is logged, as for a
		// synchronous upload: store and driver messages, never content.
		slog.Error("upload worker: entry failed", "entry", e.ID, "step", step, "code", ee.Code,
			"duration", time.Since(start), "error", err)
	} else {
		slog.Warn("upload worker: entry failed", "entry", e.ID, "step", step, "code", ee.Code,
			"duration", time.Since(start))
	}
	return w.end(cctx, e, ee)
}

// removeNew removes what an attempt may have stored. Of an entry that is read
// again nothing is stored before its last step: the parts are the old ones, and
// they stay.
func (w *UploadWorker) removeNew(ctx context.Context, e core.Entry, step string) {
	if e.Rereading {
		return
	}
	if err := w.removeParts(ctx, e); err != nil {
		slog.Error("upload worker: parts not removed", "entry", e.ID, "step", step,
			"code", core.EntryErrorInternal.Code, "error", err)
	}
}

// end marks an entry that could not be read: failed, or ready with its old
// reading if it was read again. It returns false if the database failed.
func (w *UploadWorker) end(ctx context.Context, e core.Entry, ee core.EntryError) bool {
	mark := w.store.FailEntry
	if e.Rereading {
		mark = w.store.RestoreEntry
	}
	// found false: deleted in the meantime, nothing left to mark.
	if _, err := mark(ctx, e.UserID, e.ID, ee); err != nil {
		slog.Error("upload worker", "entry", e.ID, "step", "fail", "code", core.EntryErrorInternal.Code, "error", err)
		return false
	}
	if e.Rereading {
		slog.Info("upload worker: entry keeps its old reading", "entry", e.ID)
	}
	return true
}

// postpone puts reading off after an unavailable model (ModelWaitDelays):
// the entry stays processing and is claimed again after the pause.
func (w *UploadWorker) postpone(ctx context.Context, e core.Entry, step string, start time.Time) bool {
	pause := w.waits[e.ModelWaits]
	if _, err := w.store.PostponeEntry(ctx, e.UserID, e.ID, w.now().Add(pause)); err != nil {
		slog.Error("upload worker", "entry", e.ID, "step", "postpone", "code", core.EntryErrorInternal.Code, "error", err)
		return false
	}
	// found false: deleted in the meantime, nothing to put off.
	slog.Warn("upload worker: model unavailable, reading again later", "entry", e.ID, "step", step,
		"code", core.EntryErrorModelUnavailable.Code, "wait", e.ModelWaits+1, "of", len(w.waits),
		"pause", pause, "duration", time.Since(start))
	return true
}

// giveUp marks an entry that was started MaxAttempts times without
// finishing as failed (INTERNAL_ERROR), without reading it again. One that was
// read again keeps its old reading (end).
func (w *UploadWorker) giveUp(ctx context.Context, e core.Entry) bool {
	cctx, cancel := cleanupContext(ctx)
	defer cancel()
	w.removeNew(cctx, e, "claim")
	ee := core.EntryErrorInternal // a copy, never the package variable itself
	slog.Error("upload worker: entry failed", "entry", e.ID, "step", "claim", "code", ee.Code,
		"error", fmt.Sprintf("started %d times without finishing", MaxAttempts))
	return w.end(cctx, e, ee)
}

// removeParts deletes the chunks and words of the entry. Deleting nothing is
// no error.
func (w *UploadWorker) removeParts(ctx context.Context, e core.Entry) error {
	if err := w.store.DeleteChunks(ctx, e.UserID, e.ID); err != nil {
		return err
	}
	return w.store.DeleteOCR(ctx, e.UserID, e.ID)
}

// cleanupContext: cleaning up and marking an entry failed run without the
// worker's context (the time limit of the entry may be over) but with a
// limit of their own.
func cleanupContext(ctx context.Context) (context.Context, context.CancelFunc) {
	return context.WithTimeout(context.WithoutCancel(ctx), cleanupTimeout)
}

// entryErrorOf maps what reading returned to the error of a failed entry,
// with the same code and message as a synchronous upload answers
// (api.writeUploadError). The result is a copy: the package variables of
// core must never be shared, or every failed entry would point to the same
// value.
func entryErrorOf(err error) core.EntryError {
	var e core.EntryError
	switch {
	case errors.Is(err, core.ErrUnreadable):
		e = core.EntryErrorUnreadable
	case errors.Is(err, core.ErrInvalidExtraction), errors.Is(err, llm.ErrInvalidResponse):
		e = core.EntryErrorExtractionFailed
	case errors.Is(err, llm.ErrUnavailable):
		e = core.EntryErrorModelUnavailable
	default:
		e = core.EntryErrorInternal
	}
	return e
}

// fileOpener is the part of the store that opens a user's original.
type fileOpener interface {
	OpenFile(ctx context.Context, userID, fileID string) (content io.ReadCloser, length int64, err error)
}

// readOriginal reads the user's original file from the database into memory
// (at most 10 MB, like an upload). For the worker and the Verifier.
func readOriginal(ctx context.Context, s fileOpener, userID, fileID string) ([]byte, error) {
	r, _, err := s.OpenFile(ctx, userID, fileID)
	if err != nil {
		return nil, err
	}
	defer r.Close()
	data, err := io.ReadAll(io.LimitReader(r, core.MaxFileBytes+1))
	if err != nil {
		return nil, fmt.Errorf("read original: %w", err)
	}
	if len(data) > core.MaxFileBytes {
		return nil, errors.New("original larger than 10 MB")
	}
	return data, nil
}

// retryAttempts: how often Retry looks at the entry. Each new attempt needs
// another write of it in the moment between reading and the update.
const retryAttempts = 3

// Retry reads an entry again (docs/API.md 3.30), a failed one or a ready one:
//
//  1. The entry must belong to the user (core.ErrEntryNotFound) and not be
//     processing (*core.EntryNotFailedError with its status). A ready one with
//     corrections or added values would lose them: without discardCorrections
//     *core.EntryHasCorrectionsError, and nothing changes.
//  2. Count it against the daily limit uploads, like a new upload: reading
//     calls the vision LLM again.
//  3. Set processing, remove the error, start count 0, and put it at the end
//     of the queue (queuedAt now), as a conditional update on what step 1 saw.
//     ID, import time and original stay, and of a ready entry also its old
//     reading, until the new one is complete. Then wake the worker.
//
// If the entry changed between reading and the update, step 1 looks at it again:
// it was deleted, another request was faster, or it has a correction now. The
// upload is given back if the entry is not read.
//
// Errors: core.ErrNoUser, core.ErrInvalidID, core.ErrEntryNotFound,
// *core.EntryNotFailedError, *core.EntryHasCorrectionsError,
// *core.LimitReachedError, ErrEntryChanged or an internal error.
func (u *Uploader) Retry(ctx context.Context, userID, id string, discardCorrections bool) (core.Entry, error) {
	if userID == "" {
		return core.Entry{}, core.ErrNoUser
	}
	if err := core.CheckID(id); err != nil {
		return core.Entry{}, err
	}
	counted := false
	refused := func(err error) (core.Entry, error) {
		if counted {
			u.usage.Refund(ctx, userID, core.LimitUploads)
		}
		return core.Entry{}, err
	}
	for range retryAttempts {
		e, found, err := u.store.GetEntry(ctx, userID, id)
		if err != nil {
			return refused(err)
		}
		if !found {
			return refused(core.ErrEntryNotFound)
		}
		status := core.StatusOrReady(e.Status)
		switch {
		case status == core.EntryProcessing:
			return refused(&core.EntryNotFailedError{Status: status})
		case status == core.EntryReady && len(e.Corrections) > 0 && !discardCorrections:
			return refused(&core.EntryHasCorrectionsError{Count: len(e.Corrections)})
		}
		if !counted {
			if err := u.usage.Use(ctx, userID, core.LimitUploads); err != nil {
				return core.Entry{}, err
			}
			counted = true
		}
		now := u.now().UTC().Truncate(time.Millisecond)
		if status == core.EntryReady {
			found, err = u.store.RereadEntry(ctx, userID, id, e.Revision, now)
		} else {
			found, err = u.store.RetryEntry(ctx, userID, id, now)
		}
		if err != nil {
			return refused(err)
		}
		if found {
			slog.Info("retry accepted", "entry", id, "user", userID, "was", status)
			u.wakeWorker()
			return e.ProcessingForm(), nil
		}
	}
	return refused(fmt.Errorf("entry %s: changed during %d attempts, not read again: %w", id, retryAttempts, ErrEntryChanged))
}

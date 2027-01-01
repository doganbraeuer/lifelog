package service

import (
	"context"
	"errors"
	"fmt"
	"reflect"
	"sync"
	"testing"
	"time"

	"lifelog/backend/internal/core"
	"lifelog/backend/internal/llm"
)

// Reading a ready entry again (docs/API.md 3.30): the old reading stays until
// the new one is complete, and nothing of it is lost, whatever fails.

// kept is everything that reading an entry again may replace, and must not lose.
type kept struct {
	entry  core.Entry
	chunks []core.Chunk
	words  core.OCRResult
}

// keptOf returns what is stored of the entry. The error and the revision are
// left out: a failed new reading changes them on purpose.
func (b *bg) keptOf(t *testing.T, id string) kept {
	t.Helper()
	q := b.entry(t, id)
	b.store.mu.Lock()
	defer b.store.mu.Unlock()
	q.e.Error, q.e.Revision = nil, 0
	return kept{entry: q.e, chunks: b.store.chunks[id].chunks, words: b.store.ocr[id].words}
}

// reviewedEntry is an entry of testUser that was read and reviewed; corrected:
// with one correction.
func (b *bg) reviewedEntry(t *testing.T, corrected bool) core.Entry {
	t.Helper()
	ctx := context.Background()
	e := b.accept(t, testUser, pdf)
	b.worker.next(ctx)
	if corrected {
		b.correctIssuer(t, e.ID)
	}
	if _, err := b.corrector.Review(ctx, testUser, e.ID); err != nil {
		t.Fatal(err)
	}
	q := b.entry(t, e.ID)
	if q.e.Status != core.EntryReady || q.e.ReviewedAt == nil || (len(q.e.Corrections) == 1) != corrected {
		t.Fatalf("setup: %+v", q.e)
	}
	if file, chunks, words := b.store.parts(e); !file || !chunks || !words {
		t.Fatalf("setup: file %v, chunks %v, words %v", file, chunks, words)
	}
	return q.e
}

// correctIssuer stores a correction, each time another value.
func (b *bg) correctIssuer(t *testing.T, id string) {
	t.Helper()
	value := fmt.Sprintf("Labor Neu %d", b.entry(t, id).e.Revision)
	change := core.Change{Issuer: core.Nullable{Set: true, Value: &value}}
	if _, err := b.corrector.Correct(context.Background(), testUser, id, change); err != nil {
		t.Fatal(err)
	}
}

// newReading is what the model says the second time.
func newReading() core.Extraction {
	x := extraction()
	x.Type, x.Issuer, x.DocumentDate = "doctor_letter", ptr("Ordination Muster"), ptr("2026-10-15")
	x.FullText = "Ordination Muster\n\nKein Befund"
	x.Facts = []core.ExtractedFact{{Name: "Untersuchung", Value: "Thorax", Context: "Ordination"}}
	x.Model, x.Instruction = "model-2", "0123456789ab"
	return x
}

func TestReread_ReplacesTheReading(t *testing.T) {
	b := newBG()
	ctx := context.Background()
	before := b.reviewedEntry(t, false)
	old := b.keptOf(t, before.ID)
	b.reader.Extraction = newReading()
	b.clock.Advance(time.Hour)

	got, err := b.uploader.Retry(ctx, testUser, before.ID, false)
	if err != nil {
		t.Fatal(err)
	}
	stored, _, err := b.store.GetEntry(ctx, testUser, before.ID)
	if err != nil {
		t.Fatal(err)
	}
	for name, e := range map[string]core.Entry{"answer": got, "entry while it is read": stored} {
		if e.Status != core.EntryProcessing || e.Type != "" || e.DocumentDate != nil || e.Issuer != nil || e.FullText != "" ||
			e.Facts == nil || len(e.Facts) != 0 || e.Corrections == nil || len(e.Corrections) != 0 || e.ReviewedAt != nil ||
			e.Error != nil || e.Verification.Status != core.VerificationUnchecked || e.Reading != nil {
			t.Errorf("%s = %+v, want the processing form", name, e)
		}
		if e.ID != before.ID || e.Module != before.Module || !e.ImportedAt.Equal(before.ImportedAt) || e.File != before.File {
			t.Errorf("%s: ID, module, import time or file changed: %+v", name, e)
		}
	}
	if q := b.entry(t, before.ID); q.attempts != 0 || q.lockedUntil != nil || !q.queuedAt.Equal(b.clock.Now()) {
		t.Errorf("not at the end of the queue: attempts %d, lock %v, queuedAt %v", q.attempts, q.lockedUntil, q.queuedAt)
	}
	// The old reading is stored until the new one is complete.
	if during := b.keptOf(t, before.ID); !reflect.DeepEqual(during.chunks, old.chunks) || !reflect.DeepEqual(during.words, old.words) ||
		during.entry.FullText != old.entry.FullText || !reflect.DeepEqual(during.entry.Facts, old.entry.Facts) {
		t.Errorf("while it is read: %+v\nwant the old reading %+v", during, old)
	}
	if counted, refunded := b.usage.counts(); counted != 2 || refunded != 0 {
		t.Errorf("counted %d, refunded %d; want 2 (upload and retry), 0", counted, refunded)
	}

	if !b.worker.next(ctx) {
		t.Fatal("the worker did not run")
	}
	now := b.entry(t, before.ID)
	e := now.e
	if e.Status != core.EntryReady || e.Error != nil || e.Rereading || now.lockedUntil != nil {
		t.Errorf("after reading: status %q, error %v, rereading %v, lock %v", e.Status, e.Error, e.Rereading, now.lockedUntil)
	}
	if e.Type != "doctor_letter" || *e.Issuer != "Ordination Muster" || *e.DocumentDate != "2026-10-15" ||
		e.FullText != newReading().FullText || len(e.Facts) != 1 || e.Facts[0].Name != "Untersuchung" {
		t.Errorf("after reading: %+v, want the new reading", e)
	}
	if e.Reading == nil || e.Reading.Model != "model-2" || e.Reading.Instruction != "0123456789ab" || !e.Reading.At.Equal(b.clock.Now()) {
		t.Errorf("reading = %+v", e.Reading)
	}
	if e.ReviewedAt != nil || len(e.Corrections) != 0 {
		t.Errorf("reviewedAt %v, corrections %v; nobody has checked the new values", e.ReviewedAt, e.Corrections)
	}
	if e.ID != before.ID || !e.ImportedAt.Equal(before.ImportedAt) || e.File != before.File {
		t.Errorf("ID, import time or file changed: %+v", e)
	}
	// Only new chunks, none of the old ones.
	after := b.keptOf(t, before.ID)
	if len(after.chunks) == 0 {
		t.Error("no chunks")
	}
	for _, c := range after.chunks {
		for _, o := range old.chunks {
			if c.Text == o.Text {
				t.Errorf("old chunk %q is still there", o.Text)
			}
		}
	}
}

// Whatever fails, the entry is afterwards as it was, with its corrections, its
// review, its chunks and its words. Only error says why, until it is read again.
func TestReread_FailsInEveryStep(t *testing.T) {
	errDB := errors.New("connection lost")
	tries := func(n int) func(*testing.T, *bg) {
		return func(t *testing.T, b *bg) {
			for range n {
				b.worker.next(context.Background())
				b.clock.Advance(time.Hour)
			}
		}
	}
	for _, c := range []struct {
		name           string
		break_, repair func(b *bg)
		run            func(*testing.T, *bg)
		want           core.EntryError
	}{
		{"original missing", func(b *bg) { b.store.setErr("OpenFile", errDB) }, func(b *bg) { b.store.setErr("OpenFile", nil) },
			tries(1), core.EntryErrorInternal},
		{"not readable", func(b *bg) { b.reader.Err = core.ErrUnreadable }, func(b *bg) { b.reader.Err = nil },
			tries(1), core.EntryErrorUnreadable},
		{"model unavailable until the pauses are over", func(b *bg) {
			b.worker.waits = []time.Duration{time.Minute, 5 * time.Minute}
			b.reader.Err = fmt.Errorf("503: %w", llm.ErrUnavailable)
		}, func(b *bg) { b.reader.Err = nil }, tries(3), core.EntryErrorModelUnavailable},
		{"embeddings", func(b *bg) { b.embedder.Err = errDB }, func(b *bg) { b.embedder.Err = nil },
			tries(1), core.EntryErrorInternal},
		{"storing", func(b *bg) { b.store.setErr("ReplaceReading", errDB) }, func(b *bg) { b.store.setErr("ReplaceReading", nil) },
			tries(1), core.EntryErrorInternal},
		{"never finishes", func(*bg) {}, func(*bg) {}, func(t *testing.T, b *bg) {
			for range MaxAttempts { // claimed, and then the process is gone
				if _, _, found, err := b.store.ClaimNextEntry(context.Background(), b.clock.Now(), b.clock.Now().Add(entryLock)); err != nil || !found {
					t.Fatalf("claim: %v, %v", found, err)
				}
				b.clock.Advance(time.Hour)
			}
			b.worker.next(context.Background())
		}, core.EntryErrorInternal},
	} {
		t.Run(c.name, func(t *testing.T) {
			b := newBG()
			ctx := context.Background()
			id := b.reviewedEntry(t, true).ID
			before := b.keptOf(t, id)
			b.reader.Extraction = newReading()
			if _, err := b.uploader.Retry(ctx, testUser, id, true); err != nil {
				t.Fatal(err)
			}
			c.break_(b)
			c.run(t, b)

			q := b.entry(t, id)
			if q.e.Status != core.EntryReady || q.e.Error == nil || *q.e.Error != c.want || q.lockedUntil != nil {
				t.Errorf("status %q, error %+v, lock %v; want ready with %s", q.e.Status, q.e.Error, q.lockedUntil, c.want.Code)
			}
			if after := b.keptOf(t, id); !reflect.DeepEqual(after, before) {
				t.Errorf("after the failed reading\n%+v\nwant as before\n%+v", after, before)
			}

			// The next reading works and removes the error.
			c.repair(b)
			if _, err := b.uploader.Retry(ctx, testUser, id, true); err != nil {
				t.Fatal(err)
			}
			if e := b.entry(t, id).e; e.Error != nil {
				t.Errorf("error %+v while it is read again, want none", e.Error)
			}
			b.worker.next(ctx)
			if e := b.entry(t, id).e; e.Status != core.EntryReady || e.Error != nil || e.Type != "doctor_letter" || len(e.Corrections) != 0 {
				t.Errorf("after the next reading: %+v", e)
			}
		})
	}
}

// The database fails while the entry is set back: it stays in the queue with its
// old reading, and the next attempt ends it.
func TestReread_RestoringFails(t *testing.T) {
	b := newBG()
	ctx := context.Background()
	id := b.reviewedEntry(t, true).ID
	before := b.keptOf(t, id)
	if _, err := b.uploader.Retry(ctx, testUser, id, true); err != nil {
		t.Fatal(err)
	}
	b.reader.Err = core.ErrUnreadable
	b.store.setErr("RestoreEntry", errors.New("connection lost"))
	if b.worker.next(ctx) {
		t.Error("next returned true although the database failed")
	}
	if q := b.entry(t, id); q.e.Status != core.EntryProcessing || !q.e.Rereading {
		t.Fatalf("status %q, rereading %v; want still in the queue", q.e.Status, q.e.Rereading)
	}
	b.store.setErr("RestoreEntry", nil)
	b.clock.Advance(time.Hour)
	b.worker.next(ctx)
	if after := b.keptOf(t, id); !reflect.DeepEqual(after, before) {
		t.Errorf("after the second attempt\n%+v\nwant as before\n%+v", after, before)
	}
}

// The model is unavailable for a while: the entry waits with its old reading.
func TestReread_PauseKeepsTheReading(t *testing.T) {
	b := newBG()
	b.worker.waits = []time.Duration{time.Minute}
	ctx := context.Background()
	id := b.reviewedEntry(t, false).ID
	old := b.keptOf(t, id)
	if _, err := b.uploader.Retry(ctx, testUser, id, false); err != nil {
		t.Fatal(err)
	}
	b.reader.Err = fmt.Errorf("503: %w", llm.ErrUnavailable)
	b.worker.next(ctx)
	if q := b.entry(t, id); q.e.Status != core.EntryProcessing || q.e.ModelWaits != 1 {
		t.Fatalf("status %q, waits %d; want a pause", q.e.Status, q.e.ModelWaits)
	}
	if during := b.keptOf(t, id); !reflect.DeepEqual(during.chunks, old.chunks) || !reflect.DeepEqual(during.words, old.words) ||
		during.entry.FullText != old.entry.FullText {
		t.Errorf("during the pause %+v, want the old reading", during)
	}
	b.reader.Err, b.reader.Extraction = nil, newReading()
	b.clock.Advance(2 * time.Minute)
	b.worker.next(ctx)
	if e := b.entry(t, id).e; e.Status != core.EntryReady || e.Type != "doctor_letter" || e.ModelWaits != 0 {
		t.Errorf("after the pause: %+v", e)
	}
}

// Shutting down while an entry is read again: it stays in the queue with its old
// reading, and the next start reads it.
func TestReread_Shutdown(t *testing.T) {
	b := newBG()
	id := b.reviewedEntry(t, true).ID
	before := b.keptOf(t, id)
	if _, err := b.uploader.Retry(context.Background(), testUser, id, true); err != nil {
		t.Fatal(err)
	}
	br := newBlockingReader(b.reader)
	b.uploader.reader = br
	ctx, stop := context.WithCancel(context.Background())
	done := make(chan bool)
	go func() { done <- b.worker.next(ctx) }()
	waitStarted(t, br)
	stop()
	<-done
	q := b.entry(t, id)
	if q.e.Status != core.EntryProcessing || !q.e.Rereading {
		t.Errorf("status %q, rereading %v; want still in the queue", q.e.Status, q.e.Rereading)
	}
	if during := b.keptOf(t, id); !reflect.DeepEqual(during.chunks, before.chunks) || !reflect.DeepEqual(during.words, before.words) {
		t.Error("the old chunks or words are gone")
	}
	close(br.release)
	b.reader.Extraction = newReading()
	b.clock.Advance(time.Hour)
	b.newWorker().next(context.Background())
	if e := b.entry(t, id).e; e.Status != core.EntryReady || e.Type != "doctor_letter" {
		t.Errorf("after the restart: %+v", e)
	}
}

// Corrections are only discarded if the user agreed.
func TestReread_Corrections(t *testing.T) {
	b := newBG()
	ctx := context.Background()
	id := b.reviewedEntry(t, true).ID
	before, countedBefore := b.entry(t, id), 0
	countedBefore, _ = b.usage.counts()

	var hc *core.EntryHasCorrectionsError
	if _, err := b.uploader.Retry(ctx, testUser, id, false); !errors.As(err, &hc) || hc.Count != 1 {
		t.Fatalf("err = %v, want EntryHasCorrectionsError with 1", err)
	}
	if after := b.entry(t, id); !reflect.DeepEqual(after, before) {
		t.Errorf("the entry changed: %+v", after)
	}
	if counted, _ := b.usage.counts(); counted != countedBefore {
		t.Errorf("counted %d, want %d: nothing is read", counted, countedBefore)
	}

	if _, err := b.uploader.Retry(ctx, testUser, id, true); err != nil {
		t.Fatal(err)
	}
	b.worker.next(ctx)
	if e := b.entry(t, id).e; e.Status != core.EntryReady || len(e.Corrections) != 0 || *e.Issuer != "Labor Muster GmbH" {
		t.Errorf("after reading: issuer %q, corrections %v; want the value of the document", *e.Issuer, e.Corrections)
	}
}

// A correction in the moment between looking at the entry and the update is not
// lost without asking: the request looks again. With the user's agreement it is
// discarded like the others.
func TestReread_CorrectedInTheMoment(t *testing.T) {
	for _, discard := range []bool{false, true} {
		t.Run(fmt.Sprintf("discard=%v", discard), func(t *testing.T) {
			b := newBG()
			id := b.reviewedEntry(t, false).ID
			b.store.beforeRetry = func() { b.correctIssuer(t, id) }
			_, err := b.uploader.Retry(context.Background(), testUser, id, discard)
			counted, refunded := b.usage.counts()
			if discard {
				if err != nil || counted != 2 || refunded != 0 {
					t.Errorf("err %v, counted %d, refunded %d; want accepted, counted once", err, counted, refunded)
				}
				return
			}
			var hc *core.EntryHasCorrectionsError
			if !errors.As(err, &hc) || hc.Count != 1 {
				t.Errorf("err = %v, want EntryHasCorrectionsError with 1", err)
			}
			if e := b.entry(t, id).e; e.Status != core.EntryReady || len(e.Corrections) != 1 {
				t.Errorf("status %q, %d corrections; want ready with the correction", e.Status, len(e.Corrections))
			}
			if refunded != 1 {
				t.Errorf("refunded %d, want 1", refunded)
			}
		})
	}
}

// An entry that changes in every such moment is not read, and the upload is given
// back.
func TestReread_ChangedEveryTime(t *testing.T) {
	b := newBG()
	id := b.reviewedEntry(t, false).ID
	var again func()
	again = func() {
		b.correctIssuer(t, id)
		b.store.mu.Lock()
		b.store.beforeRetry = again
		b.store.mu.Unlock()
	}
	b.store.beforeRetry = again
	if _, err := b.uploader.Retry(context.Background(), testUser, id, true); !errors.Is(err, ErrEntryChanged) {
		t.Errorf("err = %v, want ErrEntryChanged", err)
	}
	if _, refunded := b.usage.counts(); refunded != 1 {
		t.Errorf("refunded %d, want 1", refunded)
	}
	if e := b.entry(t, id).e; e.Status != core.EntryReady {
		t.Errorf("status %q, want ready", e.Status)
	}
}

// While it is read again, the entry cannot be corrected or reviewed.
func TestReread_NoCorrectionMeanwhile(t *testing.T) {
	b := newBG()
	ctx := context.Background()
	id := b.reviewedEntry(t, false).ID
	if _, err := b.uploader.Retry(ctx, testUser, id, false); err != nil {
		t.Fatal(err)
	}
	var nr *core.EntryNotReadyError
	change := core.Change{Issuer: core.Nullable{Set: true, Value: ptr("X")}}
	if _, err := b.corrector.Correct(ctx, testUser, id, change); !errors.As(err, &nr) || nr.Status != core.EntryProcessing {
		t.Errorf("correct: err = %v, want EntryNotReadyError", err)
	}
	if _, err := b.corrector.Review(ctx, testUser, id); !errors.As(err, &nr) {
		t.Errorf("review: err = %v, want EntryNotReadyError", err)
	}
}

// Requests at the same time read the entry once and count once.
func TestReread_SeveralAtOnce(t *testing.T) {
	b := newBG()
	ctx := context.Background()
	id := b.reviewedEntry(t, false).ID
	read := b.reader.Calls()
	const n = 8
	errs := make([]error, n)
	var wg sync.WaitGroup
	for i := range n {
		wg.Go(func() { _, errs[i] = b.uploader.Retry(ctx, testUser, id, false) })
	}
	wg.Wait()
	accepted := 0
	for _, err := range errs {
		var nf *core.EntryNotFailedError
		switch {
		case err == nil:
			accepted++
		case !errors.As(err, &nf) || nf.Status != core.EntryProcessing:
			t.Errorf("err = %v, want EntryNotFailedError with processing", err)
		}
	}
	if accepted != 1 {
		t.Errorf("accepted %d times, want once", accepted)
	}
	if counted, _ := b.usage.counts(); counted != 2 {
		t.Errorf("counted %d, want 2 (upload and one retry)", counted)
	}
	for b.worker.next(ctx) {
	}
	if calls := b.reader.Calls() - read; calls != 1 {
		t.Errorf("read %d times, want once", calls)
	}
}

// Deleting while the entry is read again leaves nothing behind: before the new
// reading is stored, in the middle of the delete, and if a delete meets a request
// to read a ready entry again.
func TestReread_Delete(t *testing.T) {
	ctx := context.Background()
	t.Run("while it is read", func(t *testing.T) {
		b := newBG()
		id := b.reviewedEntry(t, false).ID
		if _, err := b.uploader.Retry(ctx, testUser, id, false); err != nil {
			t.Fatal(err)
		}
		b.store.beforeReplace = func() {
			if err := b.deleter.Delete(ctx, testUser, id); err != nil {
				t.Error(err)
			}
		}
		if !b.worker.next(ctx) {
			t.Error("next returned false")
		}
		if !b.store.isEmpty() {
			t.Error("parts of the entry left")
		}
	})
	t.Run("retried and read in the middle of the delete", func(t *testing.T) {
		b := newBG()
		id := b.reviewedEntry(t, false).ID
		b.store.onFirstDeleteChunks = func() {
			if _, err := b.uploader.Retry(ctx, testUser, id, false); err != nil {
				t.Errorf("retry: %v", err)
			}
			b.worker.next(ctx)
		}
		if err := b.deleter.Delete(ctx, testUser, id); err != nil {
			t.Fatal(err)
		}
		if !b.store.isEmpty() {
			t.Error("parts of the entry left")
		}
	})
}

// The new reading finds no entry to store it on, and the database does not say
// why: nothing is removed, the entry may have been finished by another worker.
func TestReread_NotStoredRemovesNothing(t *testing.T) {
	b := newBG()
	ctx := context.Background()
	id := b.reviewedEntry(t, false).ID
	if _, err := b.uploader.Retry(ctx, testUser, id, false); err != nil {
		t.Fatal(err)
	}
	b.store.beforeReplace = func() {
		b.clock.Advance(time.Hour)
		b.newWorker().next(ctx)
		b.store.setErr("GetEntry", errors.New("connection lost"))
	}
	b.worker.next(ctx)
	q := b.entry(t, id)
	if file, chunks, words := b.store.parts(q.e); q.e.Status != core.EntryReady || !file || !chunks || !words {
		t.Errorf("status %q, file %v, chunks %v, words %v; want ready with everything", q.e.Status, file, chunks, words)
	}
}

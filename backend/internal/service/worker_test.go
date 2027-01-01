package service

import (
	"bytes"
	"context"
	"errors"
	"fmt"
	"io"
	"slices"
	"sync"
	"sync/atomic"
	"testing"
	"time"

	"lifelog/backend/internal/core"
	"lifelog/backend/internal/llm"
	"lifelog/backend/internal/llm/fake"
	ocrfake "lifelog/backend/internal/ocr/fake"
)

// Uploads in the background (docs/API.md 3.1 "In the background", 3.7,
// 3.30): accept, the worker, retry and deleting while an entry is read.
// Everything runs against queueStore, an in-memory store that behaves like
// store.Store (owner filter, conditional updates, queue with lock) and is
// safe for the worker's goroutine.

// testClock is a settable clock, safe for several goroutines.
type testClock struct {
	mu sync.Mutex
	t  time.Time
}

func newTestClock() *testClock {
	return &testClock{t: time.Date(2026, 12, 3, 9, 0, 0, 0, time.UTC)}
}

func (c *testClock) Now() time.Time {
	c.mu.Lock()
	defer c.mu.Unlock()
	return c.t
}

func (c *testClock) Advance(d time.Duration) {
	c.mu.Lock()
	defer c.mu.Unlock()
	c.t = c.t.Add(d)
}

// lockedUsage is fakeUsage behind a mutex: the request counts, the worker
// refunds.
type lockedUsage struct {
	mu sync.Mutex
	u  *fakeUsage
}

func (l *lockedUsage) Use(ctx context.Context, userID string, kind core.LimitKind) error {
	l.mu.Lock()
	defer l.mu.Unlock()
	return l.u.Use(ctx, userID, kind)
}

func (l *lockedUsage) Refund(ctx context.Context, userID string, kind core.LimitKind) {
	l.mu.Lock()
	defer l.mu.Unlock()
	l.u.Refund(ctx, userID, kind)
}

// counts returns how many uploads are counted now and how many were given
// back.
func (l *lockedUsage) counts() (counted, refunded int) {
	l.mu.Lock()
	defer l.mu.Unlock()
	return l.u.calls[core.LimitUploads], l.u.refunds[core.LimitUploads]
}

func (l *lockedUsage) setLimit(n int) {
	l.mu.Lock()
	defer l.mu.Unlock()
	l.u.limit = n
}

// queued is an entry with the internal queue fields of store.Store.
type queued struct {
	e           core.Entry
	attempts    int
	queuedAt    time.Time
	lockedUntil *time.Time
}

// view is the entry as store.Store returns it: while it is read again, e is
// still the old reading, and everyone gets the processing form.
func (q *queued) view() core.Entry {
	if q.e.Rereading {
		return q.e.ProcessingForm()
	}
	return copyEntry(q.e)
}

type storedFile struct {
	owner string
	data  []byte
}

type ownedChunks struct {
	owner  string
	chunks []core.Chunk
}

type ownedWords struct {
	owner string
	words core.OCRResult
}

type storeCall struct{ method, userID string }

type queueStore struct {
	mu      sync.Mutex
	entries map[string]*queued
	files   map[string]storedFile
	chunks  map[string]ownedChunks // entry ID →
	ocr     map[string]ownedWords  // entry ID →
	calls   []storeCall
	errs    map[string]error // method → error
	claims  int

	// hideHashOnce: the first EntryByHash finds nothing, as when the same
	// file arrives twice at the same moment (only the unique index sees it).
	hideHashOnce bool
	// onFirstDeleteChunks runs once, after the first DeleteChunks, outside
	// the lock: to let the worker or a retry run in the middle of a delete.
	onFirstDeleteChunks func()
	// beforeRetry runs once at the start of RetryEntry and RereadEntry, outside
	// the lock. beforeReplace runs at the start of ReplaceReading.
	beforeRetry, beforeReplace func()
}

func newQueueStore() *queueStore {
	return &queueStore{entries: map[string]*queued{}, files: map[string]storedFile{},
		chunks: map[string]ownedChunks{}, ocr: map[string]ownedWords{}, errs: map[string]error{}}
}

// begin records the call and returns the error set for the method. The
// caller holds the lock.
func (s *queueStore) begin(method, userID string) error {
	s.calls = append(s.calls, storeCall{method, userID})
	return s.errs[method]
}

func (s *queueStore) setErr(method string, err error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	s.errs[method] = err
}

// copyEntry returns a copy that shares no pointer with the store, as BSON
// does.
func copyEntry(e core.Entry) core.Entry {
	if e.Error != nil {
		ee := *e.Error
		e.Error = &ee
	}
	if e.ReviewedAt != nil {
		t := *e.ReviewedAt
		e.ReviewedAt = &t
	}
	e.Facts = slices.Clone(e.Facts)
	e.Corrections = slices.Clone(e.Corrections)
	return e
}

// own returns the user's entry, or nil.
func (s *queueStore) own(userID, id string) *queued {
	q, ok := s.entries[id]
	if !ok || q.e.UserID != userID {
		return nil
	}
	return q
}

func (s *queueStore) EntryByHash(_ context.Context, userID, sha string) (string, core.EntryStatus, bool, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	if err := s.begin("EntryByHash", userID); err != nil {
		return "", "", false, err
	}
	if s.hideHashOnce {
		s.hideHashOnce = false
		return "", "", false, nil
	}
	for _, q := range s.entries {
		if q.e.UserID == userID && q.e.File.Sha256 == sha {
			return q.e.ID, core.StatusOrReady(q.e.Status), true, nil
		}
	}
	return "", "", false, nil
}

func (s *queueStore) SaveFile(_ context.Context, userID, id, _, _ string, data []byte) error {
	s.mu.Lock()
	defer s.mu.Unlock()
	if err := s.begin("SaveFile", userID); err != nil {
		return err
	}
	s.files[id] = storedFile{owner: userID, data: slices.Clone(data)}
	return nil
}

func (s *queueStore) DeleteFile(_ context.Context, userID, id string) error {
	s.mu.Lock()
	defer s.mu.Unlock()
	if err := s.begin("DeleteFile", userID); err != nil {
		return err
	}
	if f, ok := s.files[id]; ok && f.owner == userID {
		delete(s.files, id)
	}
	return nil
}

func (s *queueStore) OpenFile(_ context.Context, userID, fileID string) (io.ReadCloser, int64, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	if err := s.begin("OpenFile", userID); err != nil {
		return nil, 0, err
	}
	f, ok := s.files[fileID]
	if !ok || f.owner != userID {
		return nil, 0, core.ErrOriginalMissing
	}
	return io.NopCloser(bytes.NewReader(f.data)), int64(len(f.data)), nil
}

func (s *queueStore) SaveChunks(_ context.Context, userID string, chunks []core.Chunk) error {
	s.mu.Lock()
	defer s.mu.Unlock()
	if err := s.begin("SaveChunks", userID); err != nil {
		return err
	}
	for _, c := range chunks {
		oc := s.chunks[c.EntryID]
		oc.owner = userID
		oc.chunks = append(oc.chunks, c)
		s.chunks[c.EntryID] = oc
	}
	return nil
}

func (s *queueStore) DeleteChunks(_ context.Context, userID, entryID string) error {
	s.mu.Lock()
	if err := s.begin("DeleteChunks", userID); err != nil {
		s.mu.Unlock()
		return err
	}
	if oc, ok := s.chunks[entryID]; ok && oc.owner == userID {
		delete(s.chunks, entryID)
	}
	hook := s.onFirstDeleteChunks
	s.onFirstDeleteChunks = nil
	s.mu.Unlock()
	if hook != nil {
		hook()
	}
	return nil
}

func (s *queueStore) SaveOCR(_ context.Context, userID, entryID string, r core.OCRResult) error {
	s.mu.Lock()
	defer s.mu.Unlock()
	if err := s.begin("SaveOCR", userID); err != nil {
		return err
	}
	s.ocr[entryID] = ownedWords{owner: userID, words: r}
	return nil
}

func (s *queueStore) DeleteOCR(_ context.Context, userID, entryID string) error {
	s.mu.Lock()
	defer s.mu.Unlock()
	if err := s.begin("DeleteOCR", userID); err != nil {
		return err
	}
	if w, ok := s.ocr[entryID]; ok && w.owner == userID {
		delete(s.ocr, entryID)
	}
	return nil
}

func (s *queueStore) GetOCR(_ context.Context, userID, entryID string) (core.OCRResult, bool, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	if err := s.begin("GetOCR", userID); err != nil {
		return core.OCRResult{}, false, err
	}
	w, ok := s.ocr[entryID]
	if !ok || w.owner != userID {
		return core.OCRResult{}, false, nil
	}
	return w.words, true, nil
}

// SaveEntry inserts, with the unique index (owner, sha256); a processing
// entry joins the queue at its import time.
func (s *queueStore) SaveEntry(_ context.Context, userID string, e core.Entry) error {
	s.mu.Lock()
	defer s.mu.Unlock()
	if err := s.begin("SaveEntry", userID); err != nil {
		return err
	}
	for _, q := range s.entries {
		if q.e.UserID == userID && q.e.File.Sha256 == e.File.Sha256 {
			return core.ErrDuplicate
		}
	}
	e = copyEntry(e)
	e.UserID = userID
	e.Status = core.StatusOrReady(e.Status)
	s.entries[e.ID] = &queued{e: e, queuedAt: e.ImportedAt}
	return nil
}

func (s *queueStore) GetEntry(_ context.Context, userID, id string) (core.Entry, bool, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	if err := s.begin("GetEntry", userID); err != nil {
		return core.Entry{}, false, err
	}
	q := s.own(userID, id)
	if q == nil {
		return core.Entry{}, false, nil
	}
	return q.view(), true, nil
}

func (s *queueStore) DeleteEntry(_ context.Context, userID, id string) (bool, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	if err := s.begin("DeleteEntry", userID); err != nil {
		return false, err
	}
	if s.own(userID, id) == nil {
		return false, nil
	}
	delete(s.entries, id)
	return true, nil
}

func (s *queueStore) SaveCorrection(_ context.Context, userID string, e core.Entry) (core.Entry, bool, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	if err := s.begin("SaveCorrection", userID); err != nil {
		return core.Entry{}, false, err
	}
	q := s.own(userID, e.ID)
	if q == nil || q.e.Revision != e.Revision { // as store.Store: only the revision read
		return core.Entry{}, false, nil
	}
	q.e.Type, q.e.DocumentDate, q.e.DocumentDateSource, q.e.Issuer = e.Type, e.DocumentDate, e.DocumentDateSource, e.Issuer
	q.e.Facts, q.e.Corrections, q.e.Verification = slices.Clone(e.Facts), slices.Clone(e.Corrections), e.Verification
	q.e.Revision++
	return q.e, true, nil
}

// ClaimNextEntry as store.Store: the oldest processing entry of anyone
// that is not locked, attempts + 1, locked until lockedUntil.
func (s *queueStore) ClaimNextEntry(_ context.Context, now, lockedUntil time.Time) (core.Entry, int, bool, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	s.claims++
	if err := s.begin("ClaimNextEntry", ""); err != nil {
		return core.Entry{}, 0, false, err
	}
	var next *queued
	for _, q := range s.entries {
		if q.e.Status != core.EntryProcessing || (q.lockedUntil != nil && !q.lockedUntil.Before(now)) {
			continue
		}
		if next == nil || q.queuedAt.Before(next.queuedAt) || (q.queuedAt.Equal(next.queuedAt) && q.e.ID < next.e.ID) {
			next = q
		}
	}
	if next == nil {
		return core.Entry{}, 0, false, nil
	}
	next.attempts++
	until := lockedUntil
	next.lockedUntil = &until
	return next.view(), next.attempts, true, nil
}

func (s *queueStore) CompleteEntry(_ context.Context, userID string, e core.Entry) (bool, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	if err := s.begin("CompleteEntry", userID); err != nil {
		return false, err
	}
	q := s.own(userID, e.ID)
	if q == nil || q.e.Status != core.EntryProcessing {
		return false, nil
	}
	q.complete(e)
	return true, nil
}

// complete sets everything recognized and makes the entry ready.
func (q *queued) complete(e core.Entry) {
	q.e.Type, q.e.DocumentDate, q.e.DocumentDateSource, q.e.Issuer = e.Type, e.DocumentDate, e.DocumentDateSource, e.Issuer
	q.e.FullText, q.e.Facts, q.e.Corrections, q.e.Verification = e.FullText, slices.Clone(e.Facts), slices.Clone(e.Corrections), e.Verification
	q.e.Status, q.e.Error, q.lockedUntil = core.EntryReady, nil, nil
	q.e.Reading, q.e.ReviewedAt, q.e.Rereading = e.Reading, nil, false
	q.e.ModelWaits = 0
	q.e.Revision++
}

// ReplaceReading as store.Store: the entry, its chunks and its words in one
// step. An error set for it changes nothing.
func (s *queueStore) ReplaceReading(_ context.Context, userID string, e core.Entry, chunks []core.Chunk, words *core.OCRResult) (bool, error) {
	s.runHook(&s.beforeReplace)
	s.mu.Lock()
	defer s.mu.Unlock()
	if err := s.begin("ReplaceReading", userID); err != nil {
		return false, err
	}
	q := s.own(userID, e.ID)
	if q == nil || q.e.Status != core.EntryProcessing {
		return false, nil
	}
	q.complete(e)
	s.chunks[e.ID] = ownedChunks{owner: userID, chunks: slices.Clone(chunks)}
	delete(s.ocr, e.ID)
	if words != nil {
		s.ocr[e.ID] = ownedWords{owner: userID, words: *words}
	}
	return true, nil
}

// RestoreEntry as store.Store: ready with the old reading, and the error.
func (s *queueStore) RestoreEntry(_ context.Context, userID, id string, ee core.EntryError) (bool, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	if err := s.begin("RestoreEntry", userID); err != nil {
		return false, err
	}
	q := s.own(userID, id)
	if q == nil || q.e.Status != core.EntryProcessing || !q.e.Rereading {
		return false, nil
	}
	q.e.Status, q.e.Error, q.e.Rereading, q.e.ModelWaits, q.lockedUntil = core.EntryReady, &ee, false, 0, nil
	return true, nil
}

// RereadEntry as store.Store: a ready entry at this revision joins the queue,
// its reading stays.
func (s *queueStore) RereadEntry(_ context.Context, userID, id string, revision int, now time.Time) (bool, error) {
	s.runHook(&s.beforeRetry)
	s.mu.Lock()
	defer s.mu.Unlock()
	if err := s.begin("RereadEntry", userID); err != nil {
		return false, err
	}
	q := s.own(userID, id)
	if q == nil || core.StatusOrReady(q.e.Status) != core.EntryReady || q.e.Revision != revision {
		return false, nil
	}
	q.e.Status, q.e.Error, q.attempts, q.queuedAt, q.lockedUntil = core.EntryProcessing, nil, 0, now, nil
	q.e.Rereading, q.e.ModelWaits = true, 0
	q.e.Revision++
	return true, nil
}

// runHook runs *hook once, outside the lock.
func (s *queueStore) runHook(hook *func()) {
	s.mu.Lock()
	h := *hook
	*hook = nil
	s.mu.Unlock()
	if h != nil {
		h()
	}
}

func (s *queueStore) FailEntry(_ context.Context, userID, id string, ee core.EntryError) (bool, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	if err := s.begin("FailEntry", userID); err != nil {
		return false, err
	}
	q := s.own(userID, id)
	if q == nil || q.e.Status != core.EntryProcessing {
		return false, nil
	}
	q.e.Status, q.e.Error, q.lockedUntil = core.EntryFailed, &ee, nil
	return true, nil
}

func (s *queueStore) RetryEntry(_ context.Context, userID, id string, now time.Time) (bool, error) {
	s.runHook(&s.beforeRetry)
	s.mu.Lock()
	defer s.mu.Unlock()
	if err := s.begin("RetryEntry", userID); err != nil {
		return false, err
	}
	q := s.own(userID, id)
	if q == nil || q.e.Status != core.EntryFailed {
		return false, nil
	}
	q.e.Status, q.e.Error, q.attempts, q.queuedAt, q.lockedUntil = core.EntryProcessing, nil, 0, now, nil
	q.e.ModelWaits = 0
	return true, nil
}

// PostponeEntry as store.Store: still processing, locked until until,
// attempts 0, modelWaits + 1.
func (s *queueStore) PostponeEntry(_ context.Context, userID, id string, until time.Time) (bool, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	if err := s.begin("PostponeEntry", userID); err != nil {
		return false, err
	}
	q := s.own(userID, id)
	if q == nil || q.e.Status != core.EntryProcessing {
		return false, nil
	}
	q.attempts, q.lockedUntil = 0, &until
	q.e.ModelWaits++
	return true, nil
}

// snapshot returns a copy of the entry with its queue fields; ok false if
// it does not exist.
func (s *queueStore) snapshot(id string) (q queued, ok bool) {
	s.mu.Lock()
	defer s.mu.Unlock()
	p, ok := s.entries[id]
	if !ok {
		return queued{}, false
	}
	q = *p
	q.e = copyEntry(p.e)
	return q, true
}

// parts reports whether a file, chunks or words of the entry are stored.
func (s *queueStore) parts(e core.Entry) (file, chunks, words bool) {
	s.mu.Lock()
	defer s.mu.Unlock()
	_, file = s.files[e.File.ID]
	_, chunks = s.chunks[e.ID]
	_, words = s.ocr[e.ID]
	return file, chunks, words
}

// isEmpty: no entry, file, chunk or word is left.
func (s *queueStore) isEmpty() bool {
	s.mu.Lock()
	defer s.mu.Unlock()
	return len(s.entries) == 0 && len(s.files) == 0 && len(s.chunks) == 0 && len(s.ocr) == 0
}

func (s *queueStore) claimCount() int {
	s.mu.Lock()
	defer s.mu.Unlock()
	return s.claims
}

func (s *queueStore) callsSince(mark int) []storeCall {
	s.mu.Lock()
	defer s.mu.Unlock()
	return slices.Clone(s.calls[mark:])
}

func (s *queueStore) mark() int {
	s.mu.Lock()
	defer s.mu.Unlock()
	return len(s.calls)
}

// blockingReader is a vision LLM that reports when it starts and answers
// only once release is closed, or with the context's error.
type blockingReader struct {
	*fake.Reader
	started chan struct{}
	release chan struct{}
}

func newBlockingReader(r *fake.Reader) *blockingReader {
	return &blockingReader{Reader: r, started: make(chan struct{}, 8), release: make(chan struct{})}
}

func (r *blockingReader) ReadDocument(ctx context.Context, data []byte, mime string, rules core.ReadRules) (core.Extraction, error) {
	r.started <- struct{}{}
	select {
	case <-r.release:
		return r.Reader.ReadDocument(ctx, data, mime, rules)
	case <-ctx.Done():
		return core.Extraction{}, ctx.Err()
	}
}

func waitStarted(t *testing.T, r *blockingReader) {
	t.Helper()
	select {
	case <-r.started:
	case <-time.After(5 * time.Second):
		t.Fatal("the reader was not called")
	}
}

// bg wires uploader, worker, deleter and corrector to one queueStore.
type bg struct {
	store     *queueStore
	reader    *fake.Reader
	embedder  *fake.Embedder
	usage     *lockedUsage
	clock     *testClock
	uploader  *Uploader
	worker    *UploadWorker
	deleter   *Deleter
	corrector *Corrector
}

func newBG() *bg {
	b := &bg{
		store:    newQueueStore(),
		reader:   &fake.Reader{Extraction: extraction()},
		embedder: &fake.Embedder{},
		usage:    &lockedUsage{u: newFakeUsage()},
		clock:    newTestClock(),
	}
	var n atomic.Int64
	rec := &ocrfake.Recognizer{Result: ocrResult("Labor Muster GmbH\nBefund vom 14.10.2026\nHämoglobin 14,2 g/dl\nCRP <0,5 mg/dl")}
	b.uploader = NewUploader(b.store, b.reader, b.embedder, rec, b.usage, func() string { return fmt.Sprintf("%024x", n.Add(1)) })
	b.uploader.now = b.clock.Now
	b.worker = b.newWorker()
	b.deleter = NewDeleter(b.store)
	b.corrector = NewCorrector(b.store)
	b.corrector.now = b.clock.Now
	return b
}

// newWorker is another worker on the same store, as after a restart.
func (b *bg) newWorker() *UploadWorker {
	w := NewUploadWorker(b.store, b.uploader)
	w.now = b.clock.Now
	// Without model waits, so MODEL_UNAVAILABLE fails at once as before;
	// the waits have their own test (TestWorker_ModelWaits).
	w.waits = nil
	return w
}

// accept uploads data of the user with mode=background.
func (b *bg) accept(t *testing.T, userID, data string) core.Entry {
	t.Helper()
	e, err := b.uploader.Upload(context.Background(), userID, Upload{Data: []byte(data), FileName: "befund_2024_03.pdf", Background: true})
	if err != nil {
		t.Fatal(err)
	}
	return e
}

func (b *bg) entry(t *testing.T, id string) queued {
	t.Helper()
	q, ok := b.store.snapshot(id)
	if !ok {
		t.Fatalf("entry %s missing", id)
	}
	return q
}

// waitFor polls cond for up to 5 seconds.
func waitFor(t *testing.T, what string, cond func() bool) {
	t.Helper()
	deadline := time.Now().Add(5 * time.Second)
	for !cond() {
		if time.Now().After(deadline) {
			t.Fatalf("timed out waiting for %s", what)
		}
		time.Sleep(5 * time.Millisecond)
	}
}

// Accept (API.md 3.1, in the background): steps 1–3, then the original and
// an entry with status processing, nothing read yet, no model called, the
// worker woken.
func TestBackground_AcceptFile(t *testing.T) {
	b := newBG()
	b.clock.Advance(123456789 * time.Nanosecond) // milliseconds only
	e, err := b.uploader.Upload(context.Background(), testUser, Upload{Data: []byte(pdf), FileName: "befund_2024_03.pdf", Background: true})
	if err != nil {
		t.Fatal(err)
	}

	if e.Status != core.EntryProcessing || e.Type != "" || e.DocumentDate != nil || e.Issuer != nil || e.FullText != "" ||
		e.Facts == nil || len(e.Facts) != 0 || e.Corrections == nil || len(e.Corrections) != 0 || e.Error != nil || e.ReviewedAt != nil {
		t.Errorf("entry = %+v, want the processing form of API.md 3.1", e)
	}
	if want := core.Unchecked(core.ReasonNotRun); e.Verification.Status != want.Status || e.Verification.Reason != want.Reason {
		t.Errorf("verification = %+v, want unchecked/not_run", e.Verification)
	}
	if e.DocumentDateSource != core.DateSourceDocument || e.Module != "health" {
		t.Errorf("source %q, module %q", e.DocumentDateSource, e.Module)
	}
	if e.File.FileName != "befund_2024_03.pdf" || e.File.MimeType != core.MimePDF || e.File.Size != int64(len(pdf)) || e.File.Sha256 == "" {
		t.Errorf("file = %+v", e.File)
	}
	if want := b.clock.Now().Truncate(time.Millisecond); !e.ImportedAt.Equal(want) {
		t.Errorf("importedAt = %v, want %v", e.ImportedAt, want)
	}

	q := b.entry(t, e.ID)
	if q.e.Status != core.EntryProcessing || !q.queuedAt.Equal(e.ImportedAt) || q.attempts != 0 {
		t.Errorf("stored: status %q, queuedAt %v, attempts %d", q.e.Status, q.queuedAt, q.attempts)
	}
	if file, chunks, words := b.store.parts(e); !file || chunks || words {
		t.Errorf("file %v, chunks %v, words %v; want only the file", file, chunks, words)
	}
	var methods []string
	for _, c := range b.store.callsSince(0) {
		methods = append(methods, c.method)
	}
	if want := []string{"EntryByHash", "SaveFile", "SaveEntry"}; !slices.Equal(methods, want) {
		t.Errorf("store calls %v, want %v", methods, want)
	}
	if b.reader.Calls() != 0 || b.embedder.Calls() != 0 {
		t.Error("a model was called in the request")
	}
	if counted, _ := b.usage.counts(); counted != 1 {
		t.Errorf("counted %d uploads, want 1", counted)
	}
	if len(b.uploader.wake) != 1 {
		t.Error("the worker was not woken")
	}
}

// A text works in the background too.
func TestBackground_AcceptText(t *testing.T) {
	b := newBG()
	e, err := b.uploader.UploadText(context.Background(), testUser, TextUpload{Text: "Blutdruck 130 zu 85", Background: true})
	if err != nil {
		t.Fatal(err)
	}
	if e.Status != core.EntryProcessing || e.File.FileName != core.TextFileName || e.File.MimeType != core.MimeText || e.DocumentDate != nil {
		t.Errorf("entry = %+v", e)
	}
	if n, _ := b.reader.TextCalls(); n != 0 {
		t.Error("the language model was called in the request")
	}
}

// A second upload of the same file is a duplicate that names the status;
// if both arrive at the same moment, the unique index catches it, and the
// file of the second is removed again.
func TestBackground_AcceptDuplicate(t *testing.T) {
	b := newBG()
	first := b.accept(t, testUser, pdf)
	_, err := b.uploader.Upload(context.Background(), testUser, Upload{Data: []byte(pdf), Background: true})
	var de *DuplicateError
	if !errors.As(err, &de) || de.EntryID != first.ID || de.Status != core.EntryProcessing {
		t.Fatalf("err = %v, want DuplicateError of %s with status processing", err, first.ID)
	}

	b.store.mu.Lock()
	b.store.hideHashOnce = true
	b.store.mu.Unlock()
	_, err = b.uploader.Upload(context.Background(), testUser, Upload{Data: []byte(pdf), Background: true})
	if !errors.As(err, &de) || de.EntryID != first.ID || de.Status != core.EntryProcessing {
		t.Fatalf("simultaneous: err = %v, want DuplicateError of %s", err, first.ID)
	}
	b.store.mu.Lock()
	files := len(b.store.files)
	b.store.mu.Unlock()
	if files != 1 {
		t.Errorf("%d files stored, want only the first", files)
	}
}

// The worker reads an accepted entry with the steps of the synchronous
// upload: ready with values, chunks and words; the file stays; the lock is
// gone. Then there is nothing left to do.
func TestWorker_ReadsAcceptedEntry(t *testing.T) {
	b := newBG()
	e := b.accept(t, testUser, pdf)
	b.clock.Advance(time.Minute)

	if !b.worker.next(context.Background()) {
		t.Fatal("next returned false")
	}
	q := b.entry(t, e.ID)
	got := q.e
	if got.Status != core.EntryReady || got.Type != "lab_report" || got.DocumentDate == nil || *got.DocumentDate != "2026-10-14" ||
		got.Issuer == nil || len(got.Facts) != 2 || got.FullText == "" || got.Error != nil {
		t.Errorf("entry = %+v, want ready with the read values", got)
	}
	if got.Verification.Status != core.VerificationChecked || got.Verification.CheckedAt == nil || !got.Verification.CheckedAt.Equal(b.clock.Now()) {
		t.Errorf("verification = %+v, want checked now", got.Verification)
	}
	if !got.ImportedAt.Equal(e.ImportedAt) || got.File != e.File {
		t.Errorf("import time or file changed: %v %+v", got.ImportedAt, got.File)
	}
	if q.lockedUntil != nil || q.attempts != 1 {
		t.Errorf("lockedUntil %v, attempts %d; want none, 1", q.lockedUntil, q.attempts)
	}
	if file, chunks, words := b.store.parts(e); !file || !chunks || !words {
		t.Errorf("file %v, chunks %v, words %v; want all three", file, chunks, words)
	}
	if b.reader.Calls() != 1 {
		t.Errorf("reader called %d times", b.reader.Calls())
	}
	if counted, refunded := b.usage.counts(); counted != 1 || refunded != 0 {
		t.Errorf("counted %d, refunded %d", counted, refunded)
	}
	if b.worker.next(context.Background()) {
		t.Error("next returned true with an empty queue")
	}
}

// A text import is read with the import time as "today", and without a
// date gets the day of its import.
func TestWorker_ReadsAcceptedText(t *testing.T) {
	b := newBG()
	x := extraction()
	x.DocumentDate = nil
	b.reader.Extraction = x
	e, err := b.uploader.UploadText(context.Background(), testUser, TextUpload{Text: "Hämoglobin 14,2 g/dl", Background: true})
	if err != nil {
		t.Fatal(err)
	}
	b.clock.Advance(26 * time.Hour) // read the next day
	if !b.worker.next(context.Background()) {
		t.Fatal("next returned false")
	}
	got := b.entry(t, e.ID).e
	if got.Status != core.EntryReady || got.FullText != "Hämoglobin 14,2 g/dl" {
		t.Errorf("entry = %+v", got)
	}
	if !b.reader.TextNow().Equal(e.ImportedAt) {
		t.Errorf("model got %v as today, want the import time %v", b.reader.TextNow(), e.ImportedAt)
	}
	if got.DocumentDate == nil || *got.DocumentDate != core.LocalDay(e.ImportedAt) || got.DocumentDateSource != core.DateSourceImport {
		t.Errorf("date %v (%s), want the import day", got.DocumentDate, got.DocumentDateSource)
	}
}

// Every failure makes the entry failed with the code and German message of
// the synchronous upload; nothing read is kept, the file stays. After
// MODEL_UNAVAILABLE the upload is given back.
func TestWorker_FailureCodes(t *testing.T) {
	cases := []struct {
		name     string
		setup    func(b *bg, e core.Entry)
		want     core.EntryError
		refunded int
		keepFile bool
	}{
		{"unreadable", func(b *bg, _ core.Entry) { b.reader.Err = core.ErrUnreadable }, core.EntryErrorUnreadable, 0, true},
		{"invalid extraction", func(b *bg, _ core.Entry) {
			b.reader.Err = &core.ExtractionError{Field: "type", Reason: "unknown"}
		}, core.EntryErrorExtractionFailed, 0, true},
		{"invalid model response", func(b *bg, _ core.Entry) {
			b.reader.Err = fmt.Errorf("broken JSON: %w", llm.ErrInvalidResponse)
		}, core.EntryErrorExtractionFailed, 0, true},
		{"vision LLM unavailable", func(b *bg, _ core.Entry) {
			b.reader.Err = fmt.Errorf("Gemini 503: %w", llm.ErrUnavailable)
		}, core.EntryErrorModelUnavailable, 1, true},
		{"embeddings unavailable", func(b *bg, _ core.Entry) {
			b.embedder.Err = fmt.Errorf("Gemini 429: %w", llm.ErrUnavailable)
		}, core.EntryErrorModelUnavailable, 1, true},
		{"chunks not stored", func(b *bg, _ core.Entry) { b.store.setErr("SaveChunks", errDB) }, core.EntryErrorInternal, 0, true},
		{"words not stored", func(b *bg, _ core.Entry) { b.store.setErr("SaveOCR", errDB) }, core.EntryErrorInternal, 0, true},
		{"original missing", func(b *bg, e core.Entry) {
			b.store.mu.Lock()
			delete(b.store.files, e.File.ID)
			b.store.mu.Unlock()
		}, core.EntryErrorInternal, 0, false},
	}
	for _, c := range cases {
		t.Run(c.name, func(t *testing.T) {
			b := newBG()
			e := b.accept(t, testUser, pdf)
			c.setup(b, e)
			if !b.worker.next(context.Background()) {
				t.Fatal("next returned false")
			}
			q := b.entry(t, e.ID)
			if q.e.Status != core.EntryFailed || q.e.Error == nil || *q.e.Error != c.want {
				t.Errorf("status %q, error %+v; want failed with %+v", q.e.Status, q.e.Error, c.want)
			}
			if q.e.Type != "" || len(q.e.Facts) != 0 || q.lockedUntil != nil {
				t.Errorf("something read was kept or the lock stayed: %+v, lock %v", q.e, q.lockedUntil)
			}
			if file, chunks, words := b.store.parts(e); file != c.keepFile || chunks || words {
				t.Errorf("file %v, chunks %v, words %v; want file %v and nothing else", file, chunks, words, c.keepFile)
			}
			if _, refunded := b.usage.counts(); refunded != c.refunded {
				t.Errorf("refunded %d, want %d", refunded, c.refunded)
			}
		})
	}
}

// The errors of core are package variables: a failed entry gets a copy,
// so changing it changes neither the variable nor another entry.
func TestWorker_EntryErrorIsACopy(t *testing.T) {
	want := core.EntryErrorUnreadable
	b := newBG()
	b.reader.Err = core.ErrUnreadable
	first := b.accept(t, testUser, pdf)
	second := b.accept(t, testUser, pdf+" zweites")
	b.worker.next(context.Background())
	b.worker.next(context.Background())

	b.store.mu.Lock()
	b.store.entries[first.ID].e.Error.Message = "geändert"
	stored := b.store.entries[second.ID].e.Error
	b.store.mu.Unlock()
	if core.EntryErrorUnreadable != want {
		t.Errorf("core.EntryErrorUnreadable changed to %+v", core.EntryErrorUnreadable)
	}
	if stored == nil || *stored != want {
		t.Errorf("the other entry's error is %+v, want %+v", stored, want)
	}
	if stored == &core.EntryErrorUnreadable {
		t.Error("the entry points to the package variable")
	}

	e := entryErrorOf(core.ErrUnreadable)
	e.Message = "geändert"
	if core.EntryErrorUnreadable != want {
		t.Error("entryErrorOf returned the package variable itself")
	}
}

// Deleting while the worker reads: afterwards nothing is left (entry,
// file, chunks, words), and the upload is not given back.
func TestWorker_DeleteWhileReading(t *testing.T) {
	b := newBG()
	br := newBlockingReader(b.reader)
	b.uploader.reader = br
	e := b.accept(t, testUser, pdf)

	done := make(chan bool)
	go func() { done <- b.worker.next(context.Background()) }()
	waitStarted(t, br)
	if err := b.deleter.Delete(context.Background(), testUser, e.ID); err != nil {
		t.Fatal(err)
	}
	close(br.release)
	if !<-done {
		t.Error("next returned false")
	}
	if !b.store.isEmpty() {
		b.store.mu.Lock()
		t.Errorf("left after deleting: %d entries, %d files, %d chunks, %d words",
			len(b.store.entries), len(b.store.files), len(b.store.chunks), len(b.store.ocr))
		b.store.mu.Unlock()
	}
	if _, refunded := b.usage.counts(); refunded != 0 {
		t.Errorf("refunded %d, want 0", refunded)
	}
}

// The worker finishes between the delete's first steps and the deletion of
// the entry (it stores its chunks after the delete removed them, and its
// conditional update still finds the entry). The delete removes chunks and
// words once more for an entry that was not ready, so nothing is left.
func TestDelete_WorkerFinishesInTheMiddle(t *testing.T) {
	b := newBG()
	e := b.accept(t, testUser, pdf)
	b.store.mu.Lock()
	b.store.onFirstDeleteChunks = func() {
		if !b.worker.next(context.Background()) {
			t.Error("the worker did not run")
		}
	}
	b.store.mu.Unlock()

	if err := b.deleter.Delete(context.Background(), testUser, e.ID); err != nil {
		t.Fatal(err)
	}
	if !b.store.isEmpty() {
		t.Error("parts of the entry left after deleting")
	}
}

// A failed entry is deleted while a retry and the worker run in the middle:
// it was not ready when the delete read it, so the delete clears again.
func TestDelete_FailedEntryRetriedInTheMiddle(t *testing.T) {
	b := newBG()
	b.reader.Err = core.ErrUnreadable
	e := b.accept(t, testUser, pdf)
	b.worker.next(context.Background())
	if b.entry(t, e.ID).e.Status != core.EntryFailed {
		t.Fatal("setup: entry not failed")
	}
	b.reader.Err = nil
	b.store.mu.Lock()
	b.store.onFirstDeleteChunks = func() {
		if _, err := b.uploader.Retry(context.Background(), testUser, e.ID, false); err != nil {
			t.Errorf("retry: %v", err)
		}
		b.worker.next(context.Background())
	}
	b.store.mu.Unlock()

	if err := b.deleter.Delete(context.Background(), testUser, e.ID); err != nil {
		t.Fatal(err)
	}
	if !b.store.isEmpty() {
		t.Error("parts of the entry left after deleting")
	}
}

// Shutting down while reading: the entry stays processing, nothing is
// refunded or stored. After the restart a new worker leaves it alone while
// it is locked and reads it once the lock has ended (attempts 2).
func TestWorker_ShutdownLeavesEntryProcessing(t *testing.T) {
	b := newBG()
	br := newBlockingReader(b.reader)
	b.uploader.reader = br
	e := b.accept(t, testUser, pdf)

	ctx, cancel := context.WithCancel(context.Background())
	done := make(chan bool)
	go func() { done <- b.worker.next(ctx) }()
	waitStarted(t, br)
	cancel()
	if <-done {
		t.Error("next returned true while stopping")
	}
	q := b.entry(t, e.ID)
	if q.e.Status != core.EntryProcessing || q.e.Error != nil || q.attempts != 1 ||
		q.lockedUntil == nil || !q.lockedUntil.Equal(b.clock.Now().Add(entryLock)) {
		t.Errorf("after shutdown: status %q, error %v, attempts %d, lock %v", q.e.Status, q.e.Error, q.attempts, q.lockedUntil)
	}
	if _, chunks, words := b.store.parts(e); chunks || words {
		t.Error("parts stored although interrupted")
	}
	if _, refunded := b.usage.counts(); refunded != 0 {
		t.Errorf("refunded %d after a shutdown", refunded)
	}

	b.uploader.reader = b.reader // after the restart the model answers
	w := b.newWorker()
	b.clock.Advance(time.Minute)
	if w.next(context.Background()) {
		t.Error("a locked entry was claimed")
	}
	b.clock.Advance(entryLock)
	if !w.next(context.Background()) {
		t.Fatal("the entry was not read after its lock ended")
	}
	if q := b.entry(t, e.ID); q.e.Status != core.EntryReady || q.attempts != 2 {
		t.Errorf("status %q, attempts %d; want ready, 2", q.e.Status, q.attempts)
	}
}

// stoppingStore is the worker's store when the backend stops while the
// worker stores what it read: the stop (cancel) comes right after the step
// stopAfter succeeded, and like the MongoDB driver every call with a
// canceled context fails. For "CompleteEntry" the update is applied, but
// its answer is lost. beforeChunks runs once, before SaveChunks.
type stoppingStore struct {
	*queueStore
	stopAfter    string
	stop         context.CancelFunc
	beforeChunks func()
}

func (s *stoppingStore) stopIf(step string) {
	if s.stopAfter == step {
		s.stop()
	}
}

func (s *stoppingStore) SaveChunks(ctx context.Context, userID string, chunks []core.Chunk) error {
	if err := ctx.Err(); err != nil {
		return err
	}
	if f := s.beforeChunks; f != nil {
		s.beforeChunks = nil
		f()
	}
	err := s.queueStore.SaveChunks(ctx, userID, chunks)
	s.stopIf("SaveChunks")
	return err
}

func (s *stoppingStore) SaveOCR(ctx context.Context, userID, entryID string, r core.OCRResult) error {
	if err := ctx.Err(); err != nil {
		return err
	}
	err := s.queueStore.SaveOCR(ctx, userID, entryID, r)
	s.stopIf("SaveOCR")
	return err
}

func (s *stoppingStore) CompleteEntry(ctx context.Context, userID string, e core.Entry) (bool, error) {
	if err := ctx.Err(); err != nil {
		return false, err
	}
	found, err := s.queueStore.CompleteEntry(ctx, userID, e)
	if s.stopAfter == "CompleteEntry" {
		s.stop()
		return false, context.Canceled
	}
	return found, err
}

func (s *stoppingStore) GetEntry(ctx context.Context, userID, id string) (core.Entry, bool, error) {
	if err := ctx.Err(); err != nil {
		return core.Entry{}, false, err
	}
	return s.queueStore.GetEntry(ctx, userID, id)
}

func (s *stoppingStore) DeleteChunks(ctx context.Context, userID, entryID string) error {
	if err := ctx.Err(); err != nil {
		return err
	}
	return s.queueStore.DeleteChunks(ctx, userID, entryID)
}

func (s *stoppingStore) DeleteOCR(ctx context.Context, userID, entryID string) error {
	if err := ctx.Err(); err != nil {
		return err
	}
	return s.queueStore.DeleteOCR(ctx, userID, entryID)
}

func (s *stoppingStore) FailEntry(ctx context.Context, userID, id string, ee core.EntryError) (bool, error) {
	if err := ctx.Err(); err != nil {
		return false, err
	}
	return s.queueStore.FailEntry(ctx, userID, id, ee)
}

// The backend stops while the worker stores what it read. If the entry was
// deleted before (its delete finished before the worker stored its chunks),
// nothing reads it again, so the worker removes what it stored, with a
// context of its own. If the entry is still there, it stays processing and
// is read again after the restart; if the final update was applied,
// everything stays.
func TestWorker_StopWhileStoring(t *testing.T) {
	for _, tt := range []struct {
		name      string
		deleted   bool
		stopAfter string
	}{
		{"deleted, stop after the words", true, "SaveOCR"},
		{"deleted, stop after the chunks", true, "SaveChunks"},
		{"still there, stop after the words", false, "SaveOCR"},
		{"completed, its answer lost", false, "CompleteEntry"},
	} {
		t.Run(tt.name, func(t *testing.T) {
			b := newBG()
			e := b.accept(t, testUser, pdf)
			ctx, stop := context.WithCancel(context.Background())
			defer stop()
			s := &stoppingStore{queueStore: b.store, stopAfter: tt.stopAfter, stop: stop}
			if tt.deleted {
				s.beforeChunks = func() {
					if err := b.deleter.Delete(context.Background(), testUser, e.ID); err != nil {
						t.Errorf("delete: %v", err)
					}
				}
			}
			b.worker.store = s

			if b.worker.next(ctx) {
				t.Error("next returned true while stopping")
			}
			_, chunks, words := b.store.parts(e)
			q, exists := b.store.snapshot(e.ID)
			switch {
			case tt.deleted:
				if !b.store.isEmpty() {
					t.Errorf("left after the stop: entry %v, chunks %v, words %v", exists, chunks, words)
				}
			case tt.stopAfter == "CompleteEntry":
				if !exists || q.e.Status != core.EntryReady || !chunks || !words {
					t.Errorf("entry %v (%s), chunks %v, words %v; want ready with chunks and words", exists, q.e.Status, chunks, words)
				}
			default:
				if !exists || q.e.Status != core.EntryProcessing || q.e.Error != nil || q.attempts != 1 {
					t.Fatalf("entry %v, status %q, error %v, attempts %d; want processing after one attempt",
						exists, q.e.Status, q.e.Error, q.attempts)
				}
				// After the restart it is read again, once its lock has ended.
				w := b.newWorker()
				b.clock.Advance(entryLock + time.Second)
				if !w.next(context.Background()) {
					t.Fatal("the entry was not read after the restart")
				}
				if q := b.entry(t, e.ID); q.e.Status != core.EntryReady {
					t.Errorf("after the restart: status %q, want ready", q.e.Status)
				}
			}
			if _, refunded := b.usage.counts(); refunded != 0 {
				t.Errorf("refunded %d, want 0", refunded)
			}
		})
	}
}

// Started three times without finishing (each time the backend stopped):
// the fourth claim marks it failed with INTERNAL_ERROR without reading it,
// and removes what a start left.
func TestWorker_GivesUpAfterThreeStarts(t *testing.T) {
	b := newBG()
	br := newBlockingReader(b.reader)
	b.uploader.reader = br
	e := b.accept(t, testUser, pdf)

	for i := 1; i <= MaxAttempts; i++ {
		ctx, cancel := context.WithCancel(context.Background())
		done := make(chan bool)
		go func() { done <- b.worker.next(ctx) }()
		waitStarted(t, br)
		cancel()
		<-done
		b.clock.Advance(entryLock + time.Second)
	}
	if err := b.store.SaveChunks(context.Background(), testUser, []core.Chunk{{EntryID: e.ID, Text: "Rest"}}); err != nil {
		t.Fatal(err)
	}

	if !b.worker.next(context.Background()) {
		t.Fatal("next returned false")
	}
	q := b.entry(t, e.ID)
	if q.e.Status != core.EntryFailed || q.e.Error == nil || *q.e.Error != core.EntryErrorInternal || q.lockedUntil != nil {
		t.Errorf("status %q, error %+v, lock %v; want failed with INTERNAL_ERROR", q.e.Status, q.e.Error, q.lockedUntil)
	}
	if len(br.started) != 0 {
		t.Error("the entry was read a fourth time")
	}
	if file, chunks, _ := b.store.parts(e); !file || chunks {
		t.Errorf("file %v, chunks %v; want the file and no chunks", file, chunks)
	}
}

// Run: woken by an accept, and the poll finds an entry nobody woke it for
// (left before a restart). It stops with its context.
func TestWorker_RunWakesAndPolls(t *testing.T) {
	b := newBG()
	b.worker.poll = 20 * time.Millisecond
	ctx, cancel := context.WithCancel(context.Background())
	stopped := make(chan struct{})
	go func() {
		b.worker.Run(ctx)
		close(stopped)
	}()

	e := b.accept(t, testUser, pdf)
	waitFor(t, "the accepted entry to be ready", func() bool {
		q, _ := b.store.snapshot(e.ID)
		return q.e.Status == core.EntryReady
	})

	// Stored directly: no wake, as for an entry left before a restart.
	left := core.Entry{ID: fmt.Sprintf("%024x", 999), Module: "health", Status: core.EntryProcessing, ImportedAt: b.clock.Now(),
		Verification: core.Unchecked(core.ReasonNotRun), Facts: []core.Fact{}, Corrections: []core.Correction{},
		File: core.File{ID: fmt.Sprintf("%024x", 998), FileName: "alt.pdf", MimeType: core.MimePDF, Sha256: "alt"}}
	if err := b.store.SaveFile(ctx, otherUser, left.File.ID, left.File.FileName, core.MimePDF, []byte(pdf+" alt")); err != nil {
		t.Fatal(err)
	}
	if err := b.store.SaveEntry(ctx, otherUser, left); err != nil {
		t.Fatal(err)
	}
	waitFor(t, "the left entry to be ready", func() bool {
		q, _ := b.store.snapshot(left.ID)
		return q.e.Status == core.EntryReady
	})

	cancel()
	select {
	case <-stopped:
	case <-time.After(5 * time.Second):
		t.Fatal("Run did not stop")
	}
}

// If the database fails, the worker waits for the next tick or wake
// instead of trying again at once.
func TestWorker_DatabaseErrorsDoNotLoop(t *testing.T) {
	b := newBG()
	b.store.setErr("ClaimNextEntry", errDB)
	b.worker.poll = 20 * time.Millisecond
	ctx, cancel := context.WithCancel(context.Background())
	stopped := make(chan struct{})
	go func() {
		b.worker.Run(ctx)
		close(stopped)
	}()
	time.Sleep(200 * time.Millisecond)
	cancel()
	<-stopped
	// One claim at the start and about one per tick; a loop would make
	// thousands.
	if n := b.store.claimCount(); n < 1 || n > 30 {
		t.Errorf("%d claims in 200 ms with a tick of 20 ms", n)
	}

	// CompleteEntry and FailEntry fail: next reports it, so Run waits.
	for _, failing := range [][]string{{"CompleteEntry", "FailEntry"}, {"CompleteEntry"}} {
		b := newBG()
		b.accept(t, testUser, pdf)
		for _, m := range failing {
			b.store.setErr(m, errDB)
		}
		if b.worker.next(context.Background()) {
			t.Errorf("%v failing: next returned true", failing)
		}
	}
	b = newBG()
	b.accept(t, testUser, pdf)
	b.reader.Err = core.ErrUnreadable
	b.store.setErr("FailEntry", errDB)
	if b.worker.next(context.Background()) {
		t.Error("FailEntry failing: next returned true")
	}
}

// The queue serves all users, but every step for an entry passes its own
// owner on: only the claim has no user.
func TestWorker_PassesTheOwnerOfEachEntry(t *testing.T) {
	b := newBG()
	a := b.accept(t, testUser, pdf)
	o := b.accept(t, otherUser, pdf)
	mark := b.store.mark()
	b.worker.next(context.Background())
	b.worker.next(context.Background())

	owners := map[string]bool{}
	for _, c := range b.store.callsSince(mark) {
		switch {
		case c.method == "ClaimNextEntry":
			if c.userID != "" {
				t.Errorf("claim with user %q", c.userID)
			}
		case c.userID != testUser && c.userID != otherUser:
			t.Errorf("%s with user %q", c.method, c.userID)
		default:
			owners[c.userID] = true
		}
	}
	if !owners[testUser] || !owners[otherUser] {
		t.Errorf("owners seen: %v", owners)
	}
	b.store.mu.Lock()
	defer b.store.mu.Unlock()
	if b.store.chunks[a.ID].owner != testUser || b.store.chunks[o.ID].owner != otherUser {
		t.Error("chunks stored with the wrong owner")
	}
	if b.store.entries[a.ID].e.Status != core.EntryReady || b.store.entries[o.ID].e.Status != core.EntryReady {
		t.Error("not both entries ready")
	}
}

// failedEntry accepts pdf of testUser and lets the worker fail it.
func (b *bg) failedEntry(t *testing.T, data string) core.Entry {
	t.Helper()
	b.reader.Err = core.ErrUnreadable
	e := b.accept(t, testUser, data)
	b.worker.next(context.Background())
	b.reader.Err = nil
	if b.entry(t, e.ID).e.Status != core.EntryFailed {
		t.Fatal("setup: entry not failed")
	}
	return e
}

// Retry (API.md 3.30): a failed entry goes back to the end of the queue,
// counted against the daily limit, and the worker reads it.
func TestRetry_FailedEntry(t *testing.T) {
	b := newBG()
	e := b.failedEntry(t, pdf)
	<-b.uploader.wake // the signal of the accept
	b.clock.Advance(10 * time.Minute)

	got, err := b.uploader.Retry(context.Background(), testUser, e.ID, false)
	if err != nil {
		t.Fatal(err)
	}
	if got.Status != core.EntryProcessing || got.Error != nil || got.ID != e.ID || !got.ImportedAt.Equal(e.ImportedAt) {
		t.Errorf("answer = %+v, want the processing form", got)
	}
	q := b.entry(t, e.ID)
	if q.e.Status != core.EntryProcessing || q.e.Error != nil || q.attempts != 0 || q.lockedUntil != nil ||
		!q.queuedAt.Equal(b.clock.Now()) {
		t.Errorf("stored: status %q, error %v, attempts %d, lock %v, queuedAt %v", q.e.Status, q.e.Error, q.attempts, q.lockedUntil, q.queuedAt)
	}
	if counted, _ := b.usage.counts(); counted != 2 {
		t.Errorf("counted %d, want 2 (upload and retry)", counted)
	}
	if len(b.uploader.wake) != 1 {
		t.Error("the worker was not woken")
	}
	if !b.worker.next(context.Background()) || b.entry(t, e.ID).e.Status != core.EntryReady {
		t.Error("the retried entry was not read")
	}
}

func TestRetry_Errors(t *testing.T) {
	b := newBG()
	failed := b.failedEntry(t, pdf)
	processing := b.accept(t, testUser, pdf+" in Arbeit")
	ctx := context.Background()

	var nf *core.EntryNotFailedError
	if _, err := b.uploader.Retry(ctx, testUser, processing.ID, false); !errors.As(err, &nf) || nf.Status != core.EntryProcessing {
		t.Errorf("processing: err = %v", err)
	}
	for _, c := range []struct {
		name, user, id string
		want           error
	}{
		{"other user", otherUser, failed.ID, core.ErrEntryNotFound},
		{"unknown", testUser, fmt.Sprintf("%024x", 777), core.ErrEntryNotFound},
		{"invalid ID", testUser, "abc", core.ErrInvalidID},
		{"no user", "", failed.ID, core.ErrNoUser},
	} {
		if _, err := b.uploader.Retry(ctx, c.user, c.id, false); !errors.Is(err, c.want) {
			t.Errorf("%s: err = %v, want %v", c.name, err, c.want)
		}
	}

	// Daily limit reached: 429, the entry stays failed.
	counted, _ := b.usage.counts()
	b.usage.setLimit(counted)
	var le *core.LimitReachedError
	if _, err := b.uploader.Retry(ctx, testUser, failed.ID, false); !errors.As(err, &le) || le.Limit != core.LimitUploads {
		t.Errorf("limit: err = %v", err)
	}
	if b.entry(t, failed.ID).e.Status != core.EntryFailed {
		t.Error("the entry changed although the limit was reached")
	}
	b.usage.setLimit(0)

	// Deleted between reading and the update: the upload is given back.
	b.store.mu.Lock()
	b.store.beforeRetry = func() { _ = b.deleter.Delete(ctx, testUser, failed.ID) }
	b.store.mu.Unlock()
	_, refundedBefore := b.usage.counts()
	if _, err := b.uploader.Retry(ctx, testUser, failed.ID, false); !errors.Is(err, core.ErrEntryNotFound) {
		t.Errorf("deleted meanwhile: err = %v", err)
	}
	if _, refunded := b.usage.counts(); refunded != refundedBefore+1 {
		t.Errorf("refunded %d, want %d", refunded, refundedBefore+1)
	}

}

func (s *queueStore) MarkReviewed(_ context.Context, userID, id string, at time.Time) (core.Entry, bool, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	if err := s.begin("MarkReviewed", userID); err != nil {
		return core.Entry{}, false, err
	}
	q := s.own(userID, id)
	if q == nil || q.e.Status != core.EntryReady || q.e.ReviewedAt != nil {
		return core.Entry{}, false, nil
	}
	t := at
	q.e.ReviewedAt = &t
	return q.e, true, nil
}

// An unavailable model does not fail the entry at once: the worker puts
// it off by each pause of ModelWaitDelays (here 1 and 5 minutes), the
// entry stays processing, nobody claims it before the pause is over, and
// the upload is given back only once. After the last pause it fails with
// MODEL_UNAVAILABLE. A model that is back in time makes it ready.
func TestWorker_ModelWaits(t *testing.T) {
	for _, recovers := range []bool{false, true} {
		t.Run(fmt.Sprintf("recovers=%v", recovers), func(t *testing.T) {
			b := newBG()
			b.worker.waits = []time.Duration{time.Minute, 5 * time.Minute}
			e := b.accept(t, testUser, pdf)
			b.reader.Err = fmt.Errorf("Gemini 503: %w", llm.ErrUnavailable)

			for i, pause := range b.worker.waits {
				if !b.worker.next(context.Background()) {
					t.Fatalf("attempt %d: next returned false", i+1)
				}
				q := b.entry(t, e.ID)
				if q.e.Status != core.EntryProcessing || q.e.Error != nil || q.e.ModelWaits != i+1 || q.attempts != 0 {
					t.Fatalf("after attempt %d: status %q, error %v, waits %d, attempts %d; want processing, no error, waits %d, attempts 0",
						i+1, q.e.Status, q.e.Error, q.e.ModelWaits, q.attempts, i+1)
				}
				if file, chunks, words := b.store.parts(e); !file || chunks || words {
					t.Errorf("file %v, chunks %v, words %v; want only the file", file, chunks, words)
				}
				// Not claimed before the pause is over.
				b.clock.Advance(pause - time.Second)
				if b.worker.next(context.Background()) {
					t.Fatalf("attempt %d: claimed before the pause of %v was over", i+1, pause)
				}
				b.clock.Advance(2 * time.Second)
			}
			if recovers {
				b.reader.Err = nil
			}
			if !b.worker.next(context.Background()) {
				t.Fatal("last attempt: next returned false")
			}
			q := b.entry(t, e.ID)
			switch {
			case recovers && (q.e.Status != core.EntryReady || q.e.ModelWaits != 0):
				t.Errorf("status %q, waits %d; want ready with 0 waits once the model is back", q.e.Status, q.e.ModelWaits)
			case !recovers && (q.e.Status != core.EntryFailed || q.e.Error == nil || *q.e.Error != core.EntryErrorModelUnavailable):
				t.Errorf("status %q, error %+v; want failed with MODEL_UNAVAILABLE after the last pause", q.e.Status, q.e.Error)
			}
			if _, refunded := b.usage.counts(); refunded != 1 {
				t.Errorf("refunded %d times, want once", refunded)
			}
		})
	}
}

// Other errors still fail at once, without a wait.
func TestWorker_ModelWaitsOnlyForUnavailable(t *testing.T) {
	b := newBG()
	b.worker.waits = []time.Duration{time.Minute}
	e := b.accept(t, testUser, pdf)
	b.reader.Err = core.ErrUnreadable
	b.worker.next(context.Background())
	if q := b.entry(t, e.ID); q.e.Status != core.EntryFailed || q.e.ModelWaits != 0 {
		t.Errorf("status %q, waits %d; want failed at once", q.e.Status, q.e.ModelWaits)
	}
}

// „Erneut versuchen“ after the last wait starts with all waits again.
func TestWorker_RetryResetsModelWaits(t *testing.T) {
	b := newBG()
	b.worker.waits = []time.Duration{time.Minute}
	e := b.accept(t, testUser, pdf)
	b.reader.Err = fmt.Errorf("Gemini 503: %w", llm.ErrUnavailable)
	b.worker.next(context.Background())
	b.clock.Advance(2 * time.Minute)
	b.worker.next(context.Background())
	if q := b.entry(t, e.ID); q.e.Status != core.EntryFailed {
		t.Fatalf("status %q, want failed", q.e.Status)
	}
	if _, err := b.uploader.Retry(context.Background(), testUser, e.ID, false); err != nil {
		t.Fatal(err)
	}
	if q := b.entry(t, e.ID); q.e.Status != core.EntryProcessing || q.e.ModelWaits != 0 {
		t.Errorf("status %q, waits %d; want processing with 0 waits", q.e.Status, q.e.ModelWaits)
	}
}

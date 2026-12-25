package service

import (
	"context"
	"errors"
	"slices"
	"testing"
	"time"

	"lifelog/backend/internal/core"
	"lifelog/backend/internal/llm/fake"
)

// Storing an upload when the client goes away (docs/API.md 3.1): an entry
// never loses its original, and whoever sends the file again finds the entry
// with everything it needs.

// driverStore is a queueStore that answers like the MongoDB driver: a call
// whose context is over does nothing and returns the context's error, and
// a call can do its work and still return an error, because the answer got
// lost.
type driverStore struct {
	*queueStore
	// after runs when the method has done its work, before it answers. If
	// the context of the call is over then, the caller gets its error.
	after map[string]func()
	// lost: the method does its work, but the caller gets this error.
	lost map[string]error
	// delay: the method takes this long; it does nothing if its context
	// ends before.
	delay map[string]time.Duration
}

func newDriverStore(s *queueStore) *driverStore {
	return &driverStore{queueStore: s, after: map[string]func(){}, lost: map[string]error{}, delay: map[string]time.Duration{}}
}

func (s *driverStore) do(ctx context.Context, method string, work func() error) error {
	if err := ctx.Err(); err != nil {
		return err
	}
	if d := s.delay[method]; d > 0 {
		if err := sleepCtx(ctx, d); err != nil {
			return err
		}
	}
	if err := work(); err != nil {
		return err
	}
	if f := s.after[method]; f != nil {
		f()
	}
	if err := s.lost[method]; err != nil {
		return err
	}
	return ctx.Err()
}

func (s *driverStore) EntryByHash(ctx context.Context, userID, sha string) (id string, status core.EntryStatus, found bool, err error) {
	err = s.do(ctx, "EntryByHash", func() (err error) {
		id, status, found, err = s.queueStore.EntryByHash(ctx, userID, sha)
		return err
	})
	if err != nil {
		return "", "", false, err
	}
	return id, status, found, nil
}

func (s *driverStore) GetEntry(ctx context.Context, userID, id string) (e core.Entry, found bool, err error) {
	err = s.do(ctx, "GetEntry", func() (err error) {
		e, found, err = s.queueStore.GetEntry(ctx, userID, id)
		return err
	})
	if err != nil {
		return core.Entry{}, false, err
	}
	return e, found, nil
}

func (s *driverStore) SaveFile(ctx context.Context, userID, id, fileName, mimeType string, data []byte) error {
	return s.do(ctx, "SaveFile", func() error { return s.queueStore.SaveFile(ctx, userID, id, fileName, mimeType, data) })
}

func (s *driverStore) DeleteFile(ctx context.Context, userID, id string) error {
	return s.do(ctx, "DeleteFile", func() error { return s.queueStore.DeleteFile(ctx, userID, id) })
}

func (s *driverStore) SaveChunks(ctx context.Context, userID string, chunks []core.Chunk) error {
	return s.do(ctx, "SaveChunks", func() error { return s.queueStore.SaveChunks(ctx, userID, chunks) })
}

func (s *driverStore) DeleteChunks(ctx context.Context, userID, entryID string) error {
	return s.do(ctx, "DeleteChunks", func() error { return s.queueStore.DeleteChunks(ctx, userID, entryID) })
}

func (s *driverStore) SaveOCR(ctx context.Context, userID, entryID string, r core.OCRResult) error {
	return s.do(ctx, "SaveOCR", func() error { return s.queueStore.SaveOCR(ctx, userID, entryID, r) })
}

func (s *driverStore) DeleteOCR(ctx context.Context, userID, entryID string) error {
	return s.do(ctx, "DeleteOCR", func() error { return s.queueStore.DeleteOCR(ctx, userID, entryID) })
}

func (s *driverStore) SaveEntry(ctx context.Context, userID string, e core.Entry) error {
	return s.do(ctx, "SaveEntry", func() error { return s.queueStore.SaveEntry(ctx, userID, e) })
}

// uploadCase is one of the four ways to upload, with the store calls that
// store it, in their order.
type uploadCase struct {
	name             string
	text, background bool
	steps            []string
}

var uploadCases = []uploadCase{
	{"file in the background", false, true, []string{"SaveFile", "SaveEntry"}},
	{"text in the background", true, true, []string{"SaveFile", "SaveEntry"}},
	{"file", false, false, []string{"SaveFile", "SaveChunks", "SaveOCR", "SaveEntry"}},
	{"text", true, false, []string{"SaveFile", "SaveChunks", "SaveEntry"}},
}

// data is what the case uploads.
func (c uploadCase) data() string {
	if c.text {
		return enteredText
	}
	return pdf
}

func (c uploadCase) upload(ctx context.Context, u *Uploader) (core.Entry, error) {
	if c.text {
		return u.UploadText(ctx, testUser, TextUpload{Text: enteredText, Background: c.background})
	}
	return u.Upload(ctx, testUser, Upload{Data: []byte(pdf), FileName: "befund_2024_03.pdf", Background: c.background})
}

// newStoring wires the uploader of a bench to a driverStore.
func newStoring() (*bg, *driverStore) {
	b := newBG()
	s := newDriverStore(b.store)
	b.uploader.store = s
	return b, s
}

// wantStored: the entry is stored with its original and, if it was read in
// the request, its chunks and words, and nothing was deleted. In the
// background the worker was woken.
func (c uploadCase) wantStored(t *testing.T, b *bg, e core.Entry) {
	t.Helper()
	q, ok := b.store.snapshot(e.ID)
	if !ok {
		t.Fatal("no entry is stored")
	}
	want := core.EntryReady
	if c.background {
		want = core.EntryProcessing
	}
	if e.Status != want || q.e.Status != want || q.e.UserID != testUser {
		t.Errorf("status: answered %q, stored %q, owner %q; want %q of the user", e.Status, q.e.Status, q.e.UserID, want)
	}
	c.wantParts(t, b, q.e)
	if woken := len(b.uploader.wake) == 1; woken != c.background {
		t.Errorf("worker woken: %v, want %v", woken, c.background)
	}
}

// wantParts: the original of e is stored unchanged, chunks and words
// exactly if the case stores them, and nothing was deleted.
func (c uploadCase) wantParts(t *testing.T, b *bg, e core.Entry) {
	t.Helper()
	b.store.mu.Lock()
	f := b.store.files[e.File.ID]
	b.store.mu.Unlock()
	if string(f.data) != c.data() || f.owner != testUser {
		t.Errorf("original: %d bytes of owner %q, want the %d uploaded bytes of the user", len(f.data), f.owner, len(c.data()))
	}
	_, chunks, words := b.store.parts(e)
	if wantChunks, wantWords := slices.Contains(c.steps, "SaveChunks"), slices.Contains(c.steps, "SaveOCR"); chunks != wantChunks || words != wantWords {
		t.Errorf("chunks %v, words %v; want %v, %v", chunks, words, wantChunks, wantWords)
	}
	for _, call := range b.store.callsSince(0) {
		if slices.Contains([]string{"DeleteFile", "DeleteChunks", "DeleteOCR"}, call.method) {
			t.Errorf("%s was called", call.method)
		}
	}
}

// wantDuplicate: sending the same again names the entry id.
func (c uploadCase) wantDuplicate(t *testing.T, b *bg, id string) {
	t.Helper()
	_, err := c.upload(context.Background(), b.uploader)
	var de *DuplicateError
	if !errors.As(err, &de) || de.EntryID != id {
		t.Errorf("second upload: err = %v, want DuplicateError of %q", err, id)
	}
}

// The client goes away while its upload is being stored: after any step,
// the upload is stored completely, and sending it again finds the entry.
// After SaveEntry the database has kept the entry, but its answer would no
// longer reach a call that ends with the client's connection.
func TestStoring_ClientGone(t *testing.T) {
	for _, c := range uploadCases {
		for _, step := range c.steps {
			t.Run(c.name+", during "+step, func(t *testing.T) {
				b, s := newStoring()
				ctx, leave := context.WithCancel(context.Background())
				defer leave()
				s.after[step] = leave

				e, err := c.upload(ctx, b.uploader)
				if err != nil {
					t.Errorf("err = %v, want the stored entry", err)
				}
				if ctx.Err() == nil {
					t.Fatalf("%s was never called, the test would prove nothing", step)
				}
				if e.ID == "" { // the error above; what is stored now?
					for id := range b.store.entries {
						e.ID = id
					}
				}
				c.wantStored(t, b, e)
				c.wantDuplicate(t, b, e.ID)
			})
		}
	}
}

// The same file twice at the same moment: only the unique index notices.
// The parts of the slower upload are removed, the entry of the faster one
// and its parts stay as they are.
func TestStoring_RealDuplicate(t *testing.T) {
	for _, c := range uploadCases {
		t.Run(c.name, func(t *testing.T) {
			b, _ := newStoring()
			first, err := c.upload(context.Background(), b.uploader)
			if err != nil {
				t.Fatal(err)
			}
			before, _ := b.store.snapshot(first.ID)
			chunks := len(b.store.chunks[first.ID].chunks)
			if c.background {
				<-b.uploader.wake
			}

			b.store.hideHashOnce = true
			_, err = c.upload(context.Background(), b.uploader)
			var de *DuplicateError
			if !errors.As(err, &de) || de.EntryID != first.ID || de.Status != first.Status {
				t.Fatalf("err = %v, want DuplicateError of %s with status %s", err, first.ID, first.Status)
			}
			if n := countCalls(b.store, "SaveFile"); n != 2 {
				t.Fatalf("SaveFile called %d times, want 2: the second upload was not stored first", n)
			}
			if len(b.store.entries) != 1 || len(b.store.files) != 1 || len(b.store.chunks) > 1 || len(b.store.ocr) > 1 {
				t.Errorf("entries %d, files %d, entries with chunks %d, with words %d; want only those of the first",
					len(b.store.entries), len(b.store.files), len(b.store.chunks), len(b.store.ocr))
			}
			after, _ := b.store.snapshot(first.ID)
			if after.e.Status != before.e.Status || after.e.File != before.e.File || !after.e.ImportedAt.Equal(before.e.ImportedAt) {
				t.Errorf("the existing entry changed: %+v, before %+v", after.e, before.e)
			}
			file, hasChunks, words := b.store.parts(first)
			if !file || hasChunks != (chunks > 0) || len(b.store.chunks[first.ID].chunks) != chunks || words != slices.Contains(c.steps, "SaveOCR") {
				t.Errorf("parts of the existing entry: file %v, chunks %d (before %d), words %v",
					file, len(b.store.chunks[first.ID].chunks), chunks, words)
			}
			if len(b.uploader.wake) != 0 {
				t.Error("the worker was woken for a duplicate")
			}
		})
	}
}

func countCalls(s *queueStore, method string) int {
	n := 0
	for _, c := range s.callsSince(0) {
		if c.method == method {
			n++
		}
	}
	return n
}

// leavingUsage lets the client go away while its upload is being counted,
// the last step before a background upload is stored.
type leavingUsage struct {
	UsageCounter
	leave func()
}

func (u leavingUsage) Use(ctx context.Context, userID string, kind core.LimitKind) error {
	defer u.leave()
	return u.UsageCounter.Use(ctx, userID, kind)
}

// leavingReader lets the client go away while the model reads. The model
// answers all the same (err nil), or its call ends with err.
type leavingReader struct {
	*fake.Reader
	leave func()
	err   error
}

func (r leavingReader) ReadDocument(ctx context.Context, data []byte, mime string, rules core.ReadRules) (core.Extraction, error) {
	r.leave()
	if r.err != nil {
		return core.Extraction{}, r.err
	}
	return r.Reader.ReadDocument(ctx, data, mime, rules)
}

func (r leavingReader) ReadText(ctx context.Context, text string, rules core.ReadRules, now time.Time) (core.Extraction, error) {
	r.leave()
	if r.err != nil {
		return core.Extraction{}, r.err
	}
	return r.Reader.ReadText(ctx, text, rules, now)
}

// The client is gone before storing begins: nothing is stored, and nothing
// is given back.
func TestStoring_ClientGoneBefore(t *testing.T) {
	check := func(t *testing.T, b *bg, ctx context.Context, err error) {
		t.Helper()
		if ctx.Err() == nil {
			t.Fatal("the client never went away, the test would prove nothing")
		}
		if !errors.Is(err, context.Canceled) {
			t.Errorf("err = %v, want context.Canceled", err)
		}
		if !b.store.isEmpty() {
			t.Errorf("stored: entries %d, files %d, chunks %d, words %d; want nothing",
				len(b.store.entries), len(b.store.files), len(b.store.chunks), len(b.store.ocr))
		}
		if counted, refunded := b.usage.counts(); counted != 1 || refunded != 0 {
			t.Errorf("counted %d, refunded %d; want 1, 0", counted, refunded)
		}
	}
	for _, c := range uploadCases {
		t.Run(c.name+", while it is counted", func(t *testing.T) {
			b, _ := newStoring()
			ctx, leave := context.WithCancel(context.Background())
			defer leave()
			b.uploader.usage = leavingUsage{b.usage, leave}
			_, err := c.upload(ctx, b.uploader)
			check(t, b, ctx, err)
		})
		if c.background {
			continue
		}
		for name, readErr := range map[string]error{"the model answers": nil, "the model call ends": context.Canceled} {
			t.Run(c.name+", while the model reads, "+name, func(t *testing.T) {
				b, _ := newStoring()
				ctx, leave := context.WithCancel(context.Background())
				defer leave()
				b.uploader.reader = leavingReader{b.reader, leave, readErr}
				_, err := c.upload(ctx, b.uploader)
				check(t, b, ctx, err)
			})
		}
	}
}

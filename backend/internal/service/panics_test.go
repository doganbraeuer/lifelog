package service

import (
	"bytes"
	"context"
	"io"
	"log/slog"
	"strings"
	"sync/atomic"
	"testing"
	"testing/synctest"
	"time"

	"lifelog/backend/internal/core"
	"lifelog/backend/internal/llm"
	"lifelog/backend/internal/llm/fake"
	"lifelog/backend/internal/ocr"
	ocrfake "lifelog/backend/internal/ocr/fake"
)

// One document must never stop the backend: whatever panics while an entry is read,
// only that entry fails. Without the recovery these tests end the whole test run.

// secret is what a panic could carry out of a document: never in the log.
const secret = "Hämoglobin 14,2"

// boom panics the first time it is called, or always.
type boom struct {
	done   atomic.Bool
	always bool
}

func (b *boom) pass() {
	if !b.done.Swap(true) || b.always {
		panic("no such row: " + secret)
	}
}

// The fakes with a panic in front.
type boomReader struct {
	*fake.Reader
	*boom
}

func (r boomReader) ReadDocument(ctx context.Context, data []byte, mime string, rules core.ReadRules) (core.Extraction, error) {
	r.pass()
	return r.Reader.ReadDocument(ctx, data, mime, rules)
}

type boomEmbedder struct {
	*fake.Embedder
	*boom
}

func (e boomEmbedder) EmbedChunks(ctx context.Context, texts []string) ([][]float32, error) {
	e.pass()
	return e.Embedder.EmbedChunks(ctx, texts)
}

type boomRecognizer struct {
	*ocrfake.Recognizer
	*boom
}

func (r boomRecognizer) Recognize(ctx context.Context, data []byte, mime string) (core.OCRResult, error) {
	r.pass()
	return r.Recognizer.Recognize(ctx, data, mime)
}

// boomRereader panics in the first reading, or else in the further ones.
type boomRereader struct {
	*ocrfake.Recognizer
	first, further func()
}

func (r boomRereader) First(ctx context.Context, data []byte, mime string) (core.OCRResult, func(context.Context) core.OCRResult, error) {
	r.first()
	one, err := r.Recognize(ctx, data, mime)
	return one, func(context.Context) core.OCRResult {
		r.further()
		return one
	}, err
}

var _ ocr.Rereader = boomRereader{}

// boomStore panics in one method.
type boomStore struct {
	*queueStore
	*boom
	method string
}

func (s boomStore) at(method string) {
	if s.method == method {
		s.pass()
	}
}

func (s boomStore) ClaimNextEntry(ctx context.Context, now, until time.Time) (core.Entry, int, bool, error) {
	s.at("ClaimNextEntry")
	return s.queueStore.ClaimNextEntry(ctx, now, until)
}

func (s boomStore) OpenFile(ctx context.Context, userID, id string) (io.ReadCloser, int64, error) {
	s.at("OpenFile")
	return s.queueStore.OpenFile(ctx, userID, id)
}

func (s boomStore) SaveOCR(ctx context.Context, userID, id string, r core.OCRResult) error {
	s.at("SaveOCR")
	return s.queueStore.SaveOCR(ctx, userID, id, r)
}

func (s boomStore) FailEntry(ctx context.Context, userID, id string, e core.EntryError) (bool, error) {
	s.at("FailEntry")
	return s.queueStore.FailEntry(ctx, userID, id, e)
}

// waitingRecognizer reads until its context ends, and counts who still does.
type waitingRecognizer struct{ reading *atomic.Int32 }

func (r waitingRecognizer) Recognize(ctx context.Context, _ []byte, _ string) (core.OCRResult, error) {
	r.reading.Add(1)
	defer r.reading.Add(-1)
	<-ctx.Done()
	return core.OCRResult{}, ctx.Err()
}

// Two photos. Reading the first one panics somewhere.
func TestPanic_OnlyTheEntryFails(t *testing.T) {
	recognizer := func() *ocrfake.Recognizer {
		return &ocrfake.Recognizer{Result: ocrResult("Labor Muster GmbH\nHämoglobin 14,2 g/dl")}
	}
	second := func() *fake.Reader { return &fake.Reader{Extraction: extraction()} }
	nothing := func() {}
	for _, tt := range []struct {
		place   string
		arrange func(b *bg, x *boom)
		file    string // "": a photo
		// store: only the worker does this step, the rest is the same in a synchronous
		// upload.
		store bool
	}{
		{place: "first model", arrange: func(b *bg, x *boom) { b.uploader.reader = boomReader{b.reader, x} }},
		{place: "embedding", arrange: func(b *bg, x *boom) { b.uploader.embedder = boomEmbedder{b.embedder, x} }},
		{place: "second model beside the first", arrange: func(b *bg, x *boom) {
			b.uploader.recognizer = recognizer()
			b.uploader.WithSecondReader(boomReader{second(), x}, "claude-test")
		}},
		{place: "second model after the check of a scan", file: pdf, arrange: func(b *bg, x *boom) {
			b.uploader.recognizer = recognizer()
			b.uploader.WithSecondReader(boomReader{second(), x}, "claude-test")
		}},
		{place: "second model stands in, photo", arrange: func(b *bg, x *boom) {
			b.reader.Err = llm.ErrUnavailable
			b.uploader.WithSecondReader(boomReader{second(), x}, "claude-test")
		}},
		{place: "second model stands in, PDF", file: pdf, arrange: func(b *bg, x *boom) {
			b.reader.Err = llm.ErrUnavailable
			b.uploader.WithSecondReader(boomReader{second(), x}, "claude-test")
		}},
		{place: "text recognition", arrange: func(b *bg, x *boom) { b.uploader.recognizer = boomRecognizer{recognizer(), x} }},
		{place: "first of several readings", arrange: func(b *bg, x *boom) {
			b.uploader.recognizer = boomRereader{recognizer(), x.pass, nothing}
		}},
		{place: "further readings", arrange: func(b *bg, x *boom) {
			b.uploader.recognizer = boomRereader{recognizer(), nothing, x.pass}
		}},
		{place: "loading the original", store: true, arrange: func(b *bg, x *boom) { b.worker.store = boomStore{b.store, x, "OpenFile"} }},
		{place: "storing", store: true, arrange: func(b *bg, x *boom) { b.worker.store = boomStore{b.store, x, "SaveOCR"} }},
	} {
		if tt.file == "" {
			tt.file = jpeg
		}
		t.Run(tt.place+"/background", func(t *testing.T) {
			log := captureLog(t)
			synctest.Test(t, func(t *testing.T) { // ends only if no goroutine stays behind
				b, x := newBG(), &boom{}
				tt.arrange(b, x)
				one, two := b.accept(t, testUser, tt.file+"1"), b.accept(t, testUser, tt.file+"2")
				for range 2 {
					if !b.worker.next(t.Context()) {
						t.Fatal("the worker does not go on")
					}
				}

				got := b.entry(t, one.ID)
				if got.e.Status != core.EntryFailed || got.e.Error == nil || *got.e.Error != core.EntryErrorInternal {
					t.Errorf("first entry %s, %+v; want failed with INTERNAL_ERROR", got.e.Status, got.e.Error)
				}
				if file, chunks, words := b.store.parts(one); !file || chunks || words {
					t.Errorf("first entry: file %v, chunks %v, words %v; want only the file", file, chunks, words)
				}
				if got := b.entry(t, two.ID); got.e.Status != core.EntryReady {
					t.Errorf("next entry %s, want ready", got.e.Status)
				}
				// Counted like any other internal error: once each, nothing given back.
				if counted, refunded := b.usage.counts(); counted != 2 || refunded != 0 {
					t.Errorf("counted %d, given back %d; want 2, 0", counted, refunded)
				}
				checkLog(t, log, one.ID)

				if _, err := b.uploader.Retry(t.Context(), testUser, one.ID, false); err != nil {
					t.Fatal(err)
				}
				b.worker.next(t.Context())
				if got := b.entry(t, one.ID); got.e.Status != core.EntryReady {
					t.Errorf("tried again: %s, want ready", got.e.Status)
				}
			})
		})
		if tt.store {
			continue
		}
		t.Run(tt.place+"/synchronous", func(t *testing.T) {
			log := captureLog(t)
			synctest.Test(t, func(t *testing.T) {
				b, x := newBG(), &boom{}
				tt.arrange(b, x)
				up := Upload{Data: []byte(tt.file), FileName: "foto.jpg"}
				_, err := b.uploader.Upload(t.Context(), testUser, up)
				if err == nil || entryErrorOf(err) != core.EntryErrorInternal || strings.Contains(err.Error(), secret) {
					t.Errorf("error %v, want an internal one without content", err)
				}
				if counted, refunded := b.usage.counts(); counted != 1 || refunded != 0 {
					t.Errorf("counted %d, given back %d; want 1, 0", counted, refunded)
				}
				checkLog(t, log, "000000000000000000000001")
				if e, err := b.uploader.Upload(t.Context(), testUser, up); err != nil || e.Status != core.EntryReady {
					t.Errorf("tried again: %s, %v; want ready", e.Status, err)
				}
			})
		})
	}
}

// An entry that is read again keeps its old reading.
func TestPanic_ReadAgainKeepsTheReading(t *testing.T) {
	b := newBG()
	e := b.accept(t, testUser, pdf)
	b.worker.next(t.Context())
	if _, err := b.uploader.Retry(t.Context(), testUser, e.ID, false); err != nil {
		t.Fatal(err)
	}
	b.uploader.reader = boomReader{b.reader, &boom{}}
	if !b.worker.next(t.Context()) {
		t.Error("the worker does not go on")
	}
	got := b.entry(t, e.ID)
	if got.e.Status != core.EntryReady || len(got.e.Facts) == 0 || got.e.Error == nil || *got.e.Error != core.EntryErrorInternal {
		t.Errorf("status %s, %d facts, error %+v; want ready with the old facts and INTERNAL_ERROR", got.e.Status, len(got.e.Facts), got.e.Error)
	}
}

// The first model panics while the original is being read: that reading ends at once,
// not when its time is over.
func TestPanic_StopsTheOtherReadings(t *testing.T) {
	synctest.Test(t, func(t *testing.T) {
		b := newBG()
		var reading atomic.Int32
		b.uploader.recognizer = waitingRecognizer{&reading}
		b.uploader.reader = boomReader{b.reader, &boom{}}
		b.accept(t, testUser, jpeg)
		b.worker.next(t.Context())
		synctest.Wait()
		if n := reading.Load(); n != 0 {
			t.Errorf("%d goroutines still read", n)
		}
	})
}

// A panic while claiming or marking an entry: the worker goes on, and the entry is read
// when its lock has ended.
func TestPanic_InTheQueue(t *testing.T) {
	for _, method := range []string{"ClaimNextEntry", "FailEntry"} {
		t.Run(method, func(t *testing.T) {
			log := captureLog(t)
			b := newBG()
			b.worker.store = boomStore{b.store, &boom{always: true}, method}
			if method == "FailEntry" {
				b.uploader.reader = boomReader{b.reader, &boom{}}
			}
			e := b.accept(t, testUser, pdf)
			if b.worker.next(t.Context()) {
				t.Error("went on at once, want a pause")
			}
			if strings.Contains(log.String(), secret) {
				t.Errorf("content in the log: %s", log)
			}
			b.worker.store = b.store
			b.clock.Advance(2 * entryLock)
			b.worker.next(t.Context())
			if got := b.entry(t, e.ID); got.e.Status != core.EntryReady {
				t.Errorf("status %s, want ready", got.e.Status)
			}
		})
	}
}

// captureLog returns what the test logs.
func captureLog(t *testing.T) *bytes.Buffer {
	t.Helper()
	var log bytes.Buffer // the handler of slog locks
	old := slog.Default()
	slog.SetDefault(slog.New(slog.NewTextHandler(&log, nil)))
	t.Cleanup(func() { slog.SetDefault(old) })
	return &log
}

// checkLog: the log names the entry and the place of the panic, nothing of the document
// and not the file.
func checkLog(t *testing.T, log *bytes.Buffer, entry string) {
	t.Helper()
	synctest.Wait() // nobody writes it any more
	var line string
	for l := range strings.Lines(log.String()) {
		if strings.Contains(l, "panic while an entry was read") {
			line += l
		}
	}
	if strings.Count(line, "\n") != 1 || !strings.Contains(line, "entry="+entry) || !strings.Contains(line, "(panics_test.go:") {
		t.Errorf("log of the panic: %q; want one line with entry %s and the place", line, entry)
	}
	for _, content := range []string{secret, "no such row", "befund_2024_03", "foto.jpg"} {
		if strings.Contains(log.String(), content) {
			t.Errorf("%q in the log: %s", content, log)
		}
	}
}

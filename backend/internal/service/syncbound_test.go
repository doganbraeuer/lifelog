package service

import (
	"context"
	"errors"
	"fmt"
	"testing"
	"testing/synctest"
	"time"

	"lifelog/backend/internal/core"
	"lifelog/backend/internal/llm"
	"lifelog/backend/internal/llm/fake"
)

// How long a synchronous upload with a second reading model takes, with
// slow model calls: reading 49 s (just within SyncReadLimit), embedding
// 20 s, the second model 60 s. The tests run in a synctest bubble: its
// clock moves only while every goroutine waits, so the real delays and
// limits cost no time and every duration is exact.
const (
	slowReading   = 49 * time.Second
	slowEmbedding = 20 * time.Second
	slowSecond    = 60 * time.Second
)

// slowReader answers like its fake after delay. If ctx ends first, the
// model is unavailable, as the real clients say it.
type slowReader struct {
	*fake.Reader
	delay time.Duration
}

func (r slowReader) ReadDocument(ctx context.Context, data []byte, mime string, rules core.ReadRules) (core.Extraction, error) {
	if err := sleepCtx(ctx, r.delay); err != nil {
		return core.Extraction{}, fmt.Errorf("%w: %w", err, llm.ErrUnavailable)
	}
	return r.Reader.ReadDocument(ctx, data, mime, rules)
}

// slowEmbedder embeds like its fake after slowEmbedding, or ends with ctx.
type slowEmbedder struct{ *fake.Embedder }

func (e slowEmbedder) EmbedChunks(ctx context.Context, texts []string) ([][]float32, error) {
	if err := sleepCtx(ctx, slowEmbedding); err != nil {
		return nil, err
	}
	return e.Embedder.EmbedChunks(ctx, texts)
}

func sleepCtx(ctx context.Context, d time.Duration) error {
	t := time.NewTimer(d)
	defer t.Stop()
	select {
	case <-t.C:
		return nil
	case <-ctx.Done():
		return ctx.Err()
	}
}

// slowSetup: the first model answers after first (with firstErr), the
// second after second.
func slowSetup(first time.Duration, firstErr error, second time.Duration) (setup, *fake.Reader) {
	s := newSetup()
	s.reader.Err = firstErr
	s.uploader.reader = slowReader{s.reader, first}
	s.uploader.embedder = slowEmbedder{s.embedder}
	secondFake := &fake.Reader{Extraction: extraction()}
	s.uploader.WithSecondReader(slowReader{secondFake, second}, "claude-test")
	return s, secondFake
}

// upload uploads data synchronously and checks how long it took.
func upload(t *testing.T, s setup, data, name string, want time.Duration) (core.Entry, error) {
	t.Helper()
	start := time.Now()
	e, err := s.uploader.Upload(context.Background(), testUser, Upload{Data: []byte(data), FileName: name})
	if took := time.Since(start); took != want {
		t.Errorf("%s took %v, want %v", name, took, want)
	}
	return e, err
}

// A photo: both models read at the same time, the cross-check costs no
// extra time and stays.
func TestSyncBound_Photo(t *testing.T) {
	synctest.Test(t, func(t *testing.T) {
		s, _ := slowSetup(slowReading, nil, slowSecond)
		e, err := upload(t, s, jpeg, "foto.jpg", slowReading+slowEmbedding)
		if err != nil {
			t.Fatal(err)
		}
		if e.Verification.CrossCheck == nil {
			t.Error("a cross-check within the limit was left out")
		}
	})
}

// A scanned PDF: the second model starts only after reading and embedding
// (69 s) and would end at 129 s. In the synchronous upload its call is
// canceled at SyncCrossCheckLimit: stored without the cross-check, needs
// review.
func TestSyncBound_ScannedPDFLateCrossCheck(t *testing.T) {
	synctest.Test(t, func(t *testing.T) {
		s, _ := slowSetup(slowReading, nil, slowSecond)
		e, err := upload(t, s, pdf, "scan.pdf", SyncCrossCheckLimit)
		if err != nil {
			t.Fatal(err)
		}
		if e.Verification.CrossCheck != nil || !core.NeedsReview(e) {
			t.Errorf("crossCheck %+v, needsReview %v: want none, review", e.Verification.CrossCheck, core.NeedsReview(e))
		}
		if len(s.store.entries) != 1 {
			t.Errorf("%d entries stored, want 1", len(s.store.entries))
		}
	})
}

// Stand-in: the first model is unavailable after 49 s; the second one would
// need 60 s more, and the embedding 20 s after that (129 s). In the
// synchronous upload its call is canceled at SyncStandInLimit: the first
// model's error stays, and the upload is given back.
func TestSyncBound_LateStandIn(t *testing.T) {
	synctest.Test(t, func(t *testing.T) {
		s, _ := slowSetup(slowReading, llm.ErrUnavailable, slowSecond)
		_, err := upload(t, s, pdf, "befund.pdf", SyncStandInLimit)
		if !errors.Is(err, llm.ErrUnavailable) {
			t.Errorf("err %v, want llm.ErrUnavailable", err)
		}
		if s.usage.refunds[core.LimitUploads] != 1 {
			t.Errorf("refunds %d, want 1", s.usage.refunds[core.LimitUploads])
		}
		if len(s.store.entries) != 0 {
			t.Errorf("%d entries stored, want none", len(s.store.entries))
		}
	})
}

// The same for a photo, whose second reading already runs: the upload
// waits for it only until SyncStandInLimit. 75 s instead of slowSecond,
// which would end at the limit itself.
func TestSyncBound_LatePhotoStandIn(t *testing.T) {
	synctest.Test(t, func(t *testing.T) {
		s, _ := slowSetup(slowReading, llm.ErrUnavailable, 75*time.Second)
		_, err := upload(t, s, jpeg, "foto.jpg", SyncStandInLimit)
		if !errors.Is(err, llm.ErrUnavailable) {
			t.Errorf("err %v, want llm.ErrUnavailable", err)
		}
	})
}

// A stand-in within the limit still reads the entry.
func TestSyncBound_StandInInTime(t *testing.T) {
	synctest.Test(t, func(t *testing.T) {
		s, second := slowSetup(5*time.Second, llm.ErrUnavailable, 30*time.Second)
		e, err := upload(t, s, pdf, "befund.pdf", 35*time.Second+slowEmbedding)
		if err != nil {
			t.Fatal(err)
		}
		if e.Status != core.EntryReady || second.Calls() != 1 {
			t.Errorf("status %s, second model calls %d", e.Status, second.Calls())
		}
	})
}

// The worker (mode=background) has no client waiting: it keeps the late
// cross-check of a scanned PDF.
func TestSyncBound_WorkerNotCapped(t *testing.T) {
	synctest.Test(t, func(t *testing.T) {
		s, _ := slowSetup(slowReading, nil, slowSecond)
		q := newQueueStore()
		s.uploader.store = q
		e, err := s.uploader.Upload(context.Background(), testUser, Upload{Data: []byte(pdf), FileName: "scan.pdf", Background: true})
		if err != nil {
			t.Fatal(err)
		}
		w := NewUploadWorker(q, s.uploader)
		w.waits = nil
		start := time.Now()
		if !w.next(context.Background()) {
			t.Fatal("worker read nothing")
		}
		if took, want := time.Since(start), slowReading+slowEmbedding+slowSecond; took != want {
			t.Errorf("worker took %v, want %v", took, want)
		}
		got, ok := q.snapshot(e.ID)
		if !ok || got.e.Status != core.EntryReady || got.e.Verification.CrossCheck == nil {
			t.Errorf("worker entry %+v, want ready with a cross-check", got.e)
		}
	})
}

// A long document takes the first model 80 s. The synchronous upload gives
// up at SyncReadLimit: 503, and the upload is given back.
func TestSyncBound_LongDocument(t *testing.T) {
	synctest.Test(t, func(t *testing.T) {
		s := newSetup()
		s.uploader.reader = slowReader{s.reader, 80 * time.Second}
		_, err := upload(t, s, pdf, "befund.pdf", SyncReadLimit)
		if !errors.Is(err, llm.ErrUnavailable) {
			t.Errorf("err %v, want llm.ErrUnavailable", err)
		}
		if s.usage.refunds[core.LimitUploads] != 1 {
			t.Errorf("refunds %d, want 1", s.usage.refunds[core.LimitUploads])
		}
	})
}

// The slowest scanned PDF in the background: every model call takes as long
// as its client lets it (reading 110 s, embedding 20 s, the second model
// 120 s). It is still read and cross-checked within entryTimeout, and the
// lock of the entry lasts longer than that and cleaning up.
func TestSyncBound_WorkerHasTimeForAll(t *testing.T) {
	synctest.Test(t, func(t *testing.T) {
		s, _ := slowSetup(110*time.Second, nil, 120*time.Second)
		q := newQueueStore()
		s.uploader.store = q
		e, err := s.uploader.Upload(context.Background(), testUser, Upload{Data: []byte(pdf), FileName: "scan.pdf", Background: true})
		if err != nil {
			t.Fatal(err)
		}
		NewUploadWorker(q, s.uploader).next(context.Background())
		got, _ := q.snapshot(e.ID)
		if got.e.Status != core.EntryReady || got.e.Verification.CrossCheck == nil {
			t.Errorf("status %s, error %+v, cross-check %+v: want ready with a cross-check", got.e.Status, got.e.Error, got.e.Verification.CrossCheck)
		}
	})
	if entryLock <= entryTimeout+cleanupTimeout {
		t.Errorf("entryLock %v is not longer than entryTimeout %v and cleanupTimeout %v", entryLock, entryTimeout, cleanupTimeout)
	}
}

// Storing has a limit of its own, because the client's connection no longer
// ends it: a database that hangs at any step ends the upload at
// storeTimeout. Cleaning up does not depend on that limit: nothing is left.
func TestSyncBound_HangingStore(t *testing.T) {
	for _, c := range uploadCases {
		for _, step := range c.steps {
			for _, limit := range []time.Duration{storeTimeout, time.Second} {
				t.Run(c.name+", "+step+", "+limit.String(), func(t *testing.T) {
					synctest.Test(t, func(t *testing.T) {
						b, s := newStoring()
						b.uploader.storeTimeout = limit
						s.delay[step] = time.Hour
						start := time.Now()
						_, err := c.upload(context.Background(), b.uploader)
						if took := time.Since(start); took != limit {
							t.Errorf("took %v, want %v", took, limit)
						}
						if !errors.Is(err, context.DeadlineExceeded) {
							t.Errorf("err = %v, want context.DeadlineExceeded", err)
						}
						if !b.store.isEmpty() {
							t.Error("something is still stored")
						}
						if len(b.uploader.wake) != 0 {
							t.Error("the worker was woken for nothing")
						}
					})
				})
			}
		}
	}
}

// serverWriteTimeout is the WriteTimeout of the server (cmd/server), which
// starts when the form has been received.
const serverWriteTimeout = 150 * time.Second

// The slowest synchronous upload: reading takes until SyncCrossCheckLimit,
// then the database hangs while the entry is stored, answers late whether it
// is there, and hangs while the parts are removed. The upload still ends
// well within the server's WriteTimeout, so the app gets an answer.
func TestSyncBound_HangingStoreStillAnswers(t *testing.T) {
	synctest.Test(t, func(t *testing.T) {
		s, _ := slowSetup(slowReading, nil, slowSecond)
		d := newDriverStore(newQueueStore())
		const lateAnswer = cleanupTimeout - time.Millisecond
		d.delay["SaveEntry"], d.delay["GetEntry"], d.delay["DeleteChunks"] = time.Hour, lateAnswer, time.Hour
		s.uploader.store = d
		want := SyncCrossCheckLimit + storeTimeout + lateAnswer + cleanupTimeout
		if _, err := upload(t, s, pdf, "scan.pdf", want); !errors.Is(err, context.DeadlineExceeded) {
			t.Errorf("err = %v, want context.DeadlineExceeded", err)
		}
		if margin := serverWriteTimeout - want; margin < 10*time.Second {
			t.Errorf("only %v left until the server gives up the connection", margin)
		}
	})
}

// The database stores the entry, but answers only after storeTimeout, and
// asking for the entry hangs. The upload ends, and nothing is deleted.
func TestSyncBound_HangingQuestion(t *testing.T) {
	for _, c := range uploadCases {
		t.Run(c.name, func(t *testing.T) {
			synctest.Test(t, func(t *testing.T) {
				b, s := newStoring()
				const answer = storeTimeout + time.Second
				s.after["SaveEntry"] = func() { time.Sleep(answer) }
				s.delay["GetEntry"] = time.Hour
				start := time.Now()
				_, err := c.upload(context.Background(), b.uploader)
				if took, want := time.Since(start), answer+cleanupTimeout; took != want {
					t.Errorf("took %v, want %v", took, want)
				}
				if !errors.Is(err, context.DeadlineExceeded) {
					t.Errorf("err = %v, want context.DeadlineExceeded", err)
				}
				if len(b.store.entries) != 1 {
					t.Fatalf("%d entries stored, want 1", len(b.store.entries))
				}
				for _, q := range b.store.entries {
					c.wantParts(t, b, q.e)
				}
			})
		})
	}
}

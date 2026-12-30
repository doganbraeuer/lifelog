package service

import (
	"context"
	"testing"
	"testing/synctest"
	"time"

	"lifelog/backend/internal/core"
	"lifelog/backend/internal/ocr"
	ocrfake "lifelog/backend/internal/ocr/fake"
)

// How long reading the original may take: 30 s while a client waits, 2
// minutes in the background and in cmd/ocrcheck. The clock is synctest's, as
// in syncbound_test.go.

// slowRecognizer answers like its fake after delay, or ends with ctx.
type slowRecognizer struct {
	*ocrfake.Recognizer
	delay time.Duration
}

var _ ocr.Recognizer = slowRecognizer{}

func (r slowRecognizer) Recognize(ctx context.Context, data []byte, mime string) (core.OCRResult, error) {
	if err := sleepCtx(ctx, r.delay); err != nil {
		return core.OCRResult{}, err
	}
	return r.Recognizer.Recognize(ctx, data, mime)
}

// background accepts scan.pdf for the worker.
func background(t *testing.T, s setup, q *queueStore) string {
	t.Helper()
	s.uploader.store = q
	e, err := s.uploader.Upload(context.Background(), testUser, Upload{Data: []byte(pdf), FileName: "scan.pdf", Background: true})
	if err != nil {
		t.Fatal(err)
	}
	return e.ID
}

// A scan of ten pages that takes 90 s to read: checked in the background,
// unchecked (ocr_failed, after 30 s) in a synchronous upload.
func TestOCRLimit_LongScan(t *testing.T) {
	const longScan = 90 * time.Second
	run := func(name string, f func(t *testing.T)) {
		t.Run(name, func(t *testing.T) { synctest.Test(t, f) })
	}
	run("synchronous", func(t *testing.T) {
		s := newSetup()
		s.uploader.recognizer = slowRecognizer{s.ocr, longScan}
		e, err := upload(t, s, pdf, "scan.pdf", 30*time.Second)
		if err != nil {
			t.Fatal(err)
		}
		if e.Verification.Reason != core.ReasonOCRFailed {
			t.Errorf("verification %+v, want ocr_failed", e.Verification)
		}
	})
	run("background", func(t *testing.T) {
		s, q := newSetup(), newQueueStore()
		s.uploader.recognizer = slowRecognizer{s.ocr, longScan}
		id := background(t, s, q)
		NewUploadWorker(q, s.uploader).next(context.Background())
		got, _ := q.snapshot(id)
		if got.e.Status != core.EntryReady || got.e.Verification.Status != core.VerificationChecked {
			t.Errorf("status %s, verification %+v, want ready and checked", got.e.Status, got.e.Verification)
		}
	})
	run("ocrcheck", func(t *testing.T) {
		store := newFakeVerifyStore()
		store.files[throwawayFile] = []byte(pdf)
		ver, _, err := NewVerifier(store, slowRecognizer{newSetup().ocr, longScan}).Check(context.Background(), oldEntry(core.MimePDF))
		if err != nil || ver.Status != core.VerificationChecked {
			t.Errorf("%+v, %v, want checked", ver, err)
		}
	})
}

// Reading the original for nearly 2 minutes leaves enough of entryTimeout for
// the cross-check and storing, even if both models need all of their time. An
// OCR that hangs ends after 2 minutes.
func TestOCRLimit_FitsIntoOneEntry(t *testing.T) {
	for _, tt := range []struct {
		name         string
		reading, ocr time.Duration
		reason       string
	}{
		{"fast model, slow OCR", 5 * time.Second, 119 * time.Second, ""},
		{"slow model, slow OCR", 110 * time.Second, 119 * time.Second, ""},
		{"OCR hangs", 5 * time.Second, time.Hour, core.ReasonOCRFailed},
	} {
		t.Run(tt.name, func(t *testing.T) {
			synctest.Test(t, func(t *testing.T) {
				s, _ := slowSetup(tt.reading, nil, 120*time.Second)
				q := newQueueStore()
				s.uploader.recognizer = slowRecognizer{s.ocr, tt.ocr}
				id := background(t, s, q)
				start := time.Now()
				NewUploadWorker(q, s.uploader).next(context.Background())
				got, _ := q.snapshot(id)
				v := got.e.Verification
				if got.e.Status != core.EntryReady || v.Reason != tt.reason || (v.CrossCheck != nil) != (tt.reason == "") {
					t.Errorf("status %s, error %+v, verification %+v", got.e.Status, got.e.Error, v)
				}
				// 50 s stay for loading and storing.
				if took := time.Since(start); took > entryTimeout-50*time.Second {
					t.Errorf("took %v of %v", took, entryTimeout)
				}
			})
		})
	}
}

// ctxStore ends with its context, as the database does.
type ctxStore struct{ *queueStore }

func (s ctxStore) DeleteChunks(ctx context.Context, userID, entryID string) error {
	if err := ctx.Err(); err != nil {
		return err
	}
	return s.queueStore.DeleteChunks(ctx, userID, entryID)
}

// Stopping the backend ends a long OCR at once; the entry stays processing
// and is read again after the restart.
func TestOCRLimit_ShutdownEndsIt(t *testing.T) {
	synctest.Test(t, func(t *testing.T) {
		s, q := newSetup(), newQueueStore()
		s.uploader.recognizer = slowRecognizer{s.ocr, 100 * time.Second}
		id := background(t, s, q)
		ctx, cancel := context.WithTimeout(context.Background(), 60*time.Second)
		defer cancel()
		start := time.Now()
		NewUploadWorker(ctxStore{q}, s.uploader).Run(ctx)
		if took := time.Since(start); took != 60*time.Second {
			t.Errorf("the worker stopped after %v, want at once after 60 s", took)
		}
		if got, _ := q.snapshot(id); got.e.Status != core.EntryProcessing {
			t.Errorf("status %s, want processing", got.e.Status)
		}
	})
}

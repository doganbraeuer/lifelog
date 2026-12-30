package service

import (
	"context"
	"testing"
	"testing/synctest"
	"time"

	"lifelog/backend/internal/core"
	"lifelog/backend/internal/ocr"
)

// A scan is read several times (ocr.Rereader). The clock is synctest's.

// rereader reads page after page: the first reading takes first, every further
// one each.
type rereader struct {
	slowRecognizer
	each time.Duration
	more [][]core.OCRWord
}

var _ ocr.Rereader = rereader{}

func (r rereader) First(ctx context.Context, data []byte, mime string) (core.OCRResult, func(context.Context) core.OCRResult, error) {
	first, err := r.Recognize(ctx, data, mime)
	return first, func(ctx context.Context) core.OCRResult {
		all := first
		for _, words := range r.more {
			if sleepCtx(ctx, r.each) != nil {
				break
			}
			all.More = append(all.More, words)
		}
		return all
	}, err
}

// scan is a scan whose first reading misses the date and whose third one shows
// it. The models need 49 + 20 s.
func scan(s setup, first, each time.Duration) rereader {
	r := s.ocr.Result
	for i := range r.Words {
		r.Words[i].Source = core.SourceOCR
	}
	all := r.Words
	s.ocr.Result.Words = all[:1]
	return rereader{slowRecognizer{s.ocr, first}, each, [][]core.OCRWord{all[:1], all}}
}

// A synchronous upload takes the time of the models. The further readings use
// it, and end when it is over.
func TestReadings_SynchronousUploadDoesNotWait(t *testing.T) {
	const pages = 5 * time.Second // the first reading
	for _, tt := range []struct {
		name          string
		first, second time.Duration // of the models
		each, want    time.Duration
		confirmed     bool // by the third reading
	}{
		{"done before the models", slowReading, 0, 5 * time.Second, slowReading + slowEmbedding, true},
		{"still reading when the models are done", 0, 0, 8 * time.Second, slowEmbedding, false},
		// The second model reads a PDF only after the first reading.
		{"done while the second model reads", 0, 6 * time.Second, 10 * time.Second, slowEmbedding + 6*time.Second, true},
	} {
		t.Run(tt.name, func(t *testing.T) {
			synctest.Test(t, func(t *testing.T) {
				s, _ := slowSetup(tt.first, nil, tt.second)
				if tt.second == 0 {
					s.uploader.second = nil
				}
				s.uploader.recognizer = scan(s, pages, tt.each)
				e, err := upload(t, s, pdf, "scan.pdf", tt.want)
				if err != nil {
					t.Fatal(err)
				}
				if e.Verification.Status != core.VerificationChecked || found(e) != tt.confirmed {
					t.Errorf("verification %+v", e.Verification)
				}
				if (e.Verification.CrossCheck != nil) != (tt.second > 0) {
					t.Errorf("cross-check %+v", e.Verification.CrossCheck)
				}
			})
		})
	}
}

// found: is the date found in the original?
func found(e core.Entry) bool { return e.Verification.Fields[0].Source == core.SourceOCR }

// In the background nobody waits: all readings count, and when the time is over
// those so far, never ocr_failed.
func TestReadings_Background(t *testing.T) {
	for _, tt := range []struct {
		name      string
		each      time.Duration
		confirmed bool
	}{
		{"in time", 50 * time.Second, true},
		{"not in time", 70 * time.Second, false},
	} {
		t.Run(tt.name, func(t *testing.T) {
			synctest.Test(t, func(t *testing.T) {
				s, q := newSetup(), newQueueStore()
				s.uploader.recognizer = scan(s, 5*time.Second, tt.each)
				id := background(t, s, q)
				NewUploadWorker(q, s.uploader).next(context.Background())
				got, _ := q.snapshot(id)
				if v := got.e.Verification; v.Status != core.VerificationChecked || found(got.e) != tt.confirmed {
					t.Errorf("verification %+v", v)
				}
			})
		})
	}
}

// The first reading finds no text at all, a later one does: checked.
func TestReadings_OnlyALaterOneFindsText(t *testing.T) {
	synctest.Test(t, func(t *testing.T) {
		s := newSetup()
		r := scan(s, time.Second, 0)
		s.ocr.Result.Words = nil
		s.uploader.recognizer = r
		e, err := upload(t, s, pdf, "scan.pdf", time.Second)
		if err != nil {
			t.Fatal(err)
		}
		if e.Verification.Status != core.VerificationChecked || !found(e) {
			t.Errorf("verification %+v", e.Verification)
		}
	})
}

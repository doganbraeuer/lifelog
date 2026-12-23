package service

import (
	"context"
	"errors"
	"fmt"
	"reflect"
	"testing"
	"time"

	"lifelog/backend/internal/core"
)

// readyEntry accepts data of testUser and lets the worker read it.
func (b *bg) readyEntry(t *testing.T, data string) core.Entry {
	t.Helper()
	e := b.accept(t, testUser, data)
	if !b.worker.next(context.Background()) || b.entry(t, e.ID).e.Status != core.EntryReady {
		t.Fatal("setup: entry not ready")
	}
	return e
}

// Review (API.md 3.31): sets reviewedAt once; calling again changes
// nothing, the first time stays. needsReview is then false.
func TestReview_MarksOnce(t *testing.T) {
	b := newBG()
	e := b.readyEntry(t, pdf)
	ctx := context.Background()
	if core.NeedsReview(b.entry(t, e.ID).e) == false {
		t.Fatal("setup: a photo-checked file should need a review")
	}
	b.clock.Advance(1234567 * time.Nanosecond)
	first := b.clock.Now().Truncate(time.Millisecond)

	got, err := b.corrector.Review(ctx, testUser, e.ID)
	if err != nil {
		t.Fatal(err)
	}
	if got.ReviewedAt == nil || !got.ReviewedAt.Equal(first) || core.NeedsReview(got) {
		t.Errorf("reviewedAt %v, needsReview %v; want %v, false", got.ReviewedAt, core.NeedsReview(got), first)
	}
	if stored := b.entry(t, e.ID).e.ReviewedAt; stored == nil || !stored.Equal(first) {
		t.Errorf("stored reviewedAt %v", stored)
	}

	b.clock.Advance(time.Hour)
	mark := b.store.mark()
	again, err := b.corrector.Review(ctx, testUser, e.ID)
	if err != nil {
		t.Fatal(err)
	}
	if again.ReviewedAt == nil || !again.ReviewedAt.Equal(first) {
		t.Errorf("second review: reviewedAt %v, want the first %v", again.ReviewedAt, first)
	}
	for _, c := range b.store.callsSince(mark) {
		if c.method == "MarkReviewed" {
			t.Error("the second review wrote to the store")
		}
	}

	// A correction afterwards keeps the review.
	if _, err := b.corrector.Correct(ctx, testUser, e.ID, core.Change{Issuer: core.Nullable{Set: true, Value: ptr("Labor Neu")}}); err != nil {
		t.Fatal(err)
	}
	if r := b.entry(t, e.ID).e.ReviewedAt; r == nil || !r.Equal(first) {
		t.Errorf("after a correction: reviewedAt %v", r)
	}
}

// A simultaneous review was faster: the answer is the stored first time.
func TestReview_Simultaneous(t *testing.T) {
	b := newBG()
	e := b.readyEntry(t, pdf)
	earlier := b.clock.Now().Add(-time.Minute)
	b.store.mu.Lock()
	b.store.entries[e.ID].e.ReviewedAt = nil
	b.store.mu.Unlock()
	// GetEntry sees no review, then another request stores one before ours.
	ctx := context.Background()
	c := NewCorrector(&writeBetweenStore{queueStore: b.store, before: func() {
		if _, _, err := b.store.MarkReviewed(ctx, testUser, e.ID, earlier); err != nil {
			t.Fatal(err)
		}
	}})
	c.now = b.clock.Now
	got, err := c.Review(ctx, testUser, e.ID)
	if err != nil {
		t.Fatal(err)
	}
	if got.ReviewedAt == nil || !got.ReviewedAt.Equal(earlier) {
		t.Errorf("reviewedAt %v, want the earlier %v", got.ReviewedAt, earlier)
	}
}

// writeBetweenStore runs another request (before) between the read of a
// request and its write.
type writeBetweenStore struct {
	*queueStore
	before func()
}

func (s *writeBetweenStore) MarkReviewed(ctx context.Context, userID, id string, at time.Time) (core.Entry, bool, error) {
	s.before()
	return s.queueStore.MarkReviewed(ctx, userID, id, at)
}

func (s *writeBetweenStore) SaveCorrection(ctx context.Context, userID string, e core.Entry) (core.Entry, bool, error) {
	s.before()
	return s.queueStore.SaveCorrection(ctx, userID, e)
}

// A review is stored while a correction is being computed. It does not
// raise the revision, so the correction is stored as well, and its answer
// is the stored entry: corrected and reviewed.
func TestCorrect_AnswerWithReviewInBetween(t *testing.T) {
	b := newBG()
	e := b.readyEntry(t, pdf)
	ctx := context.Background()
	reviewed := b.clock.Now().UTC().Truncate(time.Millisecond)
	c := NewCorrector(&writeBetweenStore{queueStore: b.store, before: func() {
		if _, err := b.corrector.Review(ctx, testUser, e.ID); err != nil {
			t.Fatal(err)
		}
	}})
	c.now = b.clock.Now

	got, err := c.Correct(ctx, testUser, e.ID, core.Change{Issuer: core.Nullable{Set: true, Value: ptr("Labor Neu")}})
	if err != nil {
		t.Fatal(err)
	}
	if got.Issuer == nil || *got.Issuer != "Labor Neu" {
		t.Errorf("issuer = %v, want the corrected one", got.Issuer)
	}
	if got.ReviewedAt == nil || !got.ReviewedAt.Equal(reviewed) || core.NeedsReview(got) {
		t.Errorf("reviewedAt = %v, needsReview %v; want the stored review %v, false", got.ReviewedAt, core.NeedsReview(got), reviewed)
	}
	if stored := b.entry(t, e.ID).e; !reflect.DeepEqual(got, stored) {
		t.Errorf("answer\n%+v\nstored\n%+v", got, stored)
	}
}

// A correction is stored while a review is on its way: the review is
// stored, and its answer has the corrected values.
func TestReview_AnswerWithCorrectionInBetween(t *testing.T) {
	b := newBG()
	e := b.readyEntry(t, pdf)
	ctx := context.Background()
	c := NewCorrector(&writeBetweenStore{queueStore: b.store, before: func() {
		if _, err := b.corrector.Correct(ctx, testUser, e.ID, core.Change{Issuer: core.Nullable{Set: true, Value: ptr("Labor Neu")}}); err != nil {
			t.Fatal(err)
		}
	}})
	c.now = b.clock.Now

	got, err := c.Review(ctx, testUser, e.ID)
	if err != nil {
		t.Fatal(err)
	}
	if got.Issuer == nil || *got.Issuer != "Labor Neu" || len(got.Corrections) != 1 {
		t.Errorf("issuer %v, %d corrections; want the values after the correction", got.Issuer, len(got.Corrections))
	}
	if got.ReviewedAt == nil {
		t.Error("reviewedAt = nil after the review")
	}
	if stored := b.entry(t, e.ID).e; !reflect.DeepEqual(got, stored) {
		t.Errorf("answer\n%+v\nstored\n%+v", got, stored)
	}
}

// Review and correction need a ready entry: processing or failed is
// ENTRY_NOT_READY with the status, and nothing is written.
func TestReviewAndCorrect_NotReady(t *testing.T) {
	b := newBG()
	failed := b.failedEntry(t, pdf)
	processing := b.accept(t, testUser, pdf+" in Arbeit")
	ctx := context.Background()

	for _, c := range []struct {
		id   string
		want core.EntryStatus
	}{{processing.ID, core.EntryProcessing}, {failed.ID, core.EntryFailed}} {
		mark := b.store.mark()
		var nr *core.EntryNotReadyError
		if _, err := b.corrector.Review(ctx, testUser, c.id); !errors.As(err, &nr) || nr.Status != c.want {
			t.Errorf("review of %s: err = %v", c.want, err)
		}
		if _, err := b.corrector.Correct(ctx, testUser, c.id, core.Change{Issuer: core.Nullable{Set: true, Value: ptr("X")}}); !errors.As(err, &nr) || nr.Status != c.want {
			t.Errorf("correction of %s: err = %v", c.want, err)
		}
		for _, call := range b.store.callsSince(mark) {
			if call.method != "GetEntry" {
				t.Errorf("%s: %s called, want only reading", c.want, call.method)
			}
		}
	}
}

func TestReview_Errors(t *testing.T) {
	b := newBG()
	e := b.readyEntry(t, pdf)
	ctx := context.Background()
	for _, c := range []struct {
		name, user, id string
		want           error
	}{
		{"other user", otherUser, e.ID, core.ErrEntryNotFound},
		{"unknown", testUser, fmt.Sprintf("%024x", 777), core.ErrEntryNotFound},
		{"invalid ID", testUser, "abc", core.ErrInvalidID},
		{"no user", "", e.ID, core.ErrNoUser},
	} {
		if _, err := b.corrector.Review(ctx, c.user, c.id); !errors.Is(err, c.want) {
			t.Errorf("%s: err = %v, want %v", c.name, err, c.want)
		}
	}
	if b.entry(t, e.ID).e.ReviewedAt != nil {
		t.Error("the entry was marked by a failed request")
	}
}

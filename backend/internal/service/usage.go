package service

import (
	"context"
	"errors"
	"log/slog"
	"time"

	"lifelog/backend/internal/core"
	"lifelog/backend/internal/llm"
)

// UsageCounter counts one accepted request against the user's daily limit
// (docs/API.md, daily limits). Implemented by Usage; the upload, the
// questions and the transcription handler call Use after their input checks
// and before any model call, and Refund if the request then fails because
// the model was unavailable.
type UsageCounter interface {
	Use(ctx context.Context, userID string, kind core.LimitKind) error
	Refund(ctx context.Context, userID string, kind core.LimitKind)
}

// UsageStore is what the daily limits need from the database. Implemented
// by store.Store.
type UsageStore interface {
	IncrementUsage(ctx context.Context, userID, day string, kind core.LimitKind, max int, expiresAt time.Time) (allowed bool, err error)
	DecrementUsage(ctx context.Context, userID, day string, kind core.LimitKind) error
}

// Limits per user and day (config: LIMIT_UPLOADS_PER_DAY,
// LIMIT_QUESTIONS_PER_DAY, LIMIT_TRANSCRIPTIONS_PER_DAY). 0 switches a
// limit off (docs/API.md, daily limits): nothing is counted for it.
type Limits struct {
	Uploads        int
	Questions      int
	Transcriptions int
}

// of returns the limit of kind. known is false for an unknown kind, which
// is never allowed (unlike 0, which means off).
func (l Limits) of(kind core.LimitKind) (max int, known bool) {
	switch kind {
	case core.LimitUploads:
		return l.Uploads, true
	case core.LimitQuestions:
		return l.Questions, true
	case core.LimitTranscriptions:
		return l.Transcriptions, true
	}
	return 0, false
}

// usageKeep: counters are kept two days after their day ends, then MongoDB
// deletes them (TTL index). Only for looking into the database; the limit
// itself only reads today's counter.
const usageKeep = 48 * time.Hour

// Usage checks and counts the daily limits. Admins have the same limits as
// everyone else.
type Usage struct {
	store  UsageStore
	limits Limits
	now    func() time.Time
}

func NewUsage(s UsageStore, l Limits) *Usage {
	return &Usage{store: s, limits: l, now: time.Now}
}

// Use counts one request of the user. At the limit it returns
// *core.LimitReachedError and counts nothing. Checking and counting are one
// atomic step in the database, so parallel requests cannot pass the limit.
// A database error is returned as it is: no request gets through without
// being counted. A limit of 0 is off: Use allows the request without asking
// the database.
func (u *Usage) Use(ctx context.Context, userID string, kind core.LimitKind) error {
	if userID == "" {
		return core.ErrNoUser
	}
	max, known := u.limits.of(kind)
	if !known {
		return &core.LimitReachedError{Limit: kind}
	}
	if max == 0 {
		return nil
	}
	now := u.now()
	allowed, err := u.store.IncrementUsage(ctx, userID, core.UsageDay(now), kind, max,
		core.UsageDayEnd(now).Add(usageKeep))
	if err != nil {
		return err
	}
	if !allowed {
		slog.Info("daily limit reached", "user", userID, "limit", string(kind))
		return &core.LimitReachedError{Limit: kind}
	}
	return nil
}

// refundTimeout limits the database call of Refund. It runs on its own
// context: the request may already be canceled when it fails.
const refundTimeout = 5 * time.Second

// Refund gives back one counted request of the user whose model call failed
// because the model was unavailable (llm.ErrUnavailable, 503
// MODEL_UNAVAILABLE): an overload at the provider is not the user's fault
// and costs no model budget. Retry also uses it when the entry changed
// before it could be queued again, so nothing will be read. It never fails
// the request: a database error is only logged, and the request then simply
// stays counted. For a background upload the worker refunds, possibly on a
// later day than the upload was counted.
//
// It refunds on today's counter (Europe/Vienna). A request counted shortly
// before midnight that fails after it is refunded on the new day, if that
// counter is above 0, otherwise not at all; one request either way.
//
// With the limit off (0) nothing was counted, so nothing is given back.
func (u *Usage) Refund(ctx context.Context, userID string, kind core.LimitKind) {
	if userID == "" {
		return
	}
	if max, known := u.limits.of(kind); !known || max == 0 {
		return
	}
	ctx, cancel := context.WithTimeout(context.WithoutCancel(ctx), refundTimeout)
	defer cancel()
	if err := u.store.DecrementUsage(ctx, userID, core.UsageDay(u.now()), kind); err != nil {
		slog.Warn("daily limit not refunded", "user", userID, "limit", string(kind), "error", err)
		return
	}
	slog.Info("daily limit refunded", "user", userID, "limit", string(kind))
}

// refundIfUnavailable refunds the request if err means the model was
// unavailable, and returns err unchanged, so a caller can write
// `return ..., refundIfUnavailable(...)`. Other errors (an invalid model
// response, a database error) stay counted: the model may have worked.
func refundIfUnavailable(ctx context.Context, usage UsageCounter, userID string, kind core.LimitKind, err error) error {
	if errors.Is(err, llm.ErrUnavailable) {
		usage.Refund(ctx, userID, kind)
	}
	return err
}

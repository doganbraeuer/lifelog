package gemini

import (
	"context"
	"log/slog"
	"math/rand/v2"
	"time"

	"google.golang.org/genai"
)

// retrier runs a call and repeats it if Gemini is overloaded (503) or
// reports a limit (429). It keeps trying as long as the deadline of the
// context leaves time for a wait plus a sensible new attempt, so a short
// overload (often only seconds) no longer ends the request after the first
// few failures. maxAttempts is only a safety net, e.g. for a context
// without a deadline.
//
// Waits grow exponentially (base, 2·base, 4·base, …) up to maxWait, and
// each wait is randomized ("jitter", see equalJitter): when many clients
// retry an overloaded service after exactly the same waits, they hit it
// again at the same moment and prolong the overload.
//
// Other errors (400, 404, 500, 504, network) are not retried.
type retrier struct {
	maxAttempts  int           // all attempts together, including the first
	base         time.Duration // first wait before jitter
	maxWait      time.Duration // no wait grows beyond this (before jitter)
	minRemaining time.Duration // this much time must remain after waiting
	jitter       func(time.Duration) time.Duration
	now          func() time.Time
	sleep        func(context.Context, time.Duration) error
	label        string // for the log, e.g. "read gemini-3.8-flash"
}

func defaultRetrier(label string) retrier {
	return retrier{
		maxAttempts:  10,
		base:         time.Second,
		maxWait:      8 * time.Second,
		minRemaining: 5 * time.Second,
		jitter:       equalJitter,
		now:          time.Now,
		sleep:        sleepWithContext,
		label:        label,
	}
}

func (r retrier) run(ctx context.Context, call func(context.Context) error) error {
	backoff := r.base
	for attempt := 1; ; attempt++ {
		err := call(ctx)
		if err == nil || !retryable(err) {
			return err
		}
		if attempt >= r.maxAttempts {
			slog.Warn("Gemini overloaded, giving up after the maximum number of attempts",
				"call", r.label, "attempts", attempt)
			return err
		}
		wait := r.jitter(backoff)
		if !r.hasTime(ctx, wait) {
			slog.Warn("Gemini overloaded, no time left for another attempt",
				"call", r.label, "attempt", attempt)
			return err
		}
		slog.Warn("Gemini overloaded, retrying",
			"call", r.label, "attempt", attempt, "wait", wait.Round(time.Millisecond), "http", httpCode(err))
		if serr := r.sleep(ctx, wait); serr != nil {
			return serr // deadline passed or request canceled
		}
		backoff = min(2*backoff, r.maxWait)
	}
}

// hasTime: does minRemaining still remain until the deadline after waiting?
func (r retrier) hasTime(ctx context.Context, wait time.Duration) bool {
	deadline, ok := ctx.Deadline()
	if !ok {
		return true
	}
	return deadline.Sub(r.now()) >= wait+r.minRemaining
}

// equalJitter returns a random wait between d/2 and d. Half of the wait is
// fixed, so retries never come too fast; the other half spreads the clients
// apart.
func equalJitter(d time.Duration) time.Duration {
	half := d / 2
	if half <= 0 {
		return d
	}
	return half + rand.N(half+1)
}

// retryable: only 429 (limit) and 503 (overloaded).
func retryable(err error) bool {
	code := httpCode(err)
	return code == 429 || code == 503
}

// httpCode returns the HTTP status of a Gemini error, or 0.
func httpCode(err error) int {
	var api genai.APIError
	if asError(err, &api) {
		return api.Code
	}
	return 0
}

func sleepWithContext(ctx context.Context, d time.Duration) error {
	t := time.NewTimer(d)
	defer t.Stop()
	select {
	case <-t.C:
		return nil
	case <-ctx.Done():
		return ctx.Err()
	}
}

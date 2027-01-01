package gemini

import (
	"context"
	"errors"
	"net"
	"slices"
	"testing"
	"time"

	"google.golang.org/genai"

	"lifelog/backend/internal/core"
	"lifelog/backend/internal/llm"
	"lifelog/backend/internal/llm/reading"
)

// clock is a virtual clock: sleep only moves it forward and records the
// waits. This way tests take no real seconds.
type clock struct {
	now    time.Time
	waited []time.Duration
	err    error // if set, sleep fails with it
}

func (c *clock) retrier() retrier {
	r := defaultRetrier("test")
	r.jitter = func(d time.Duration) time.Duration { return d } // deterministic waits
	r.now = func() time.Time { return c.now }
	r.sleep = func(_ context.Context, d time.Duration) error {
		if c.err != nil {
			return c.err
		}
		c.waited = append(c.waited, d)
		c.now = c.now.Add(d)
		return nil
	}
	return r
}

// script returns the errors in order (nil = success) and counts calls.
type script struct {
	errs  []error
	calls int
}

func (s *script) call(context.Context) error {
	s.calls++
	if s.calls <= len(s.errs) {
		return s.errs[s.calls-1]
	}
	return nil
}

var (
	e429 = genai.APIError{Code: 429, Message: "Quota exceeded"}
	e503 = genai.APIError{Code: 503, Message: "high demand"}
)

// withDeadline returns a context whose deadline lies `remaining` after c.now.
func withDeadline(t *testing.T, c *clock, remaining time.Duration) context.Context {
	ctx, cancel := context.WithDeadline(context.Background(), c.now.Add(remaining))
	t.Cleanup(cancel)
	return ctx
}

func TestRetrier(t *testing.T) {
	cases := []struct {
		name      string
		errs      []error
		remaining time.Duration // 0 = no deadline
		calls     int
		waited    []time.Duration
		result    error // nil = success
	}{
		{"immediate success", nil, 50 * time.Second, 1, nil, nil},
		{"503, 503, then success", []error{e503, e503}, 50 * time.Second, 3,
			[]time.Duration{time.Second, 2 * time.Second}, nil},
		{"429 three times, then success", []error{e429, e429, e429}, 50 * time.Second, 4,
			[]time.Duration{time.Second, 2 * time.Second, 4 * time.Second}, nil},
		// Waits grow up to 8 s; the retrier keeps going while 5 s remain after
		// the next wait: 1+2+4+8+8 = 23 s, another 8 s + 5 s no longer fit in 30 s.
		{"overloaded for long: retries until the deadline", repeatErr(e503, 20), 30 * time.Second, 6,
			[]time.Duration{time.Second, 2 * time.Second, 4 * time.Second, 8 * time.Second, 8 * time.Second}, e503},
		// Without a deadline only maxAttempts (10) ends the retries.
		{"no deadline: at most 10 attempts", repeatErr(e503, 20), 0, 10,
			[]time.Duration{time.Second, 2 * time.Second, 4 * time.Second, 8 * time.Second,
				8 * time.Second, 8 * time.Second, 8 * time.Second, 8 * time.Second, 8 * time.Second}, e503},
		{"mixed 429 and 503", []error{e429, e503}, 50 * time.Second, 3,
			[]time.Duration{time.Second, 2 * time.Second}, nil},
		{"500 is not retried", []error{genai.APIError{Code: 500}}, 50 * time.Second, 1, nil, genai.APIError{Code: 500}},
		{"504 is not retried", []error{genai.APIError{Code: 504}}, 50 * time.Second, 1, nil, genai.APIError{Code: 504}},
		{"400 is not retried", []error{genai.APIError{Code: 400}}, 50 * time.Second, 1, nil, genai.APIError{Code: 400}},
		{"network error is not retried", []error{&net.DNSError{Err: "x"}}, 50 * time.Second, 1, nil, &net.DNSError{Err: "x"}},
		{"retried without deadline", []error{e503}, 0, 2, []time.Duration{time.Second}, nil},
		// Total limit: 5 s must remain after waiting.
		{"deadline 5.5 s: 1 s wait + 5 s remaining does not fit", []error{e503, e503}, 5500 * time.Millisecond, 1, nil, e503},
		{"deadline 7.5 s: first retry yes, second (2 s + 5 s with 6.5 s left) no",
			[]error{e503, e503, e503}, 7500 * time.Millisecond, 2, []time.Duration{time.Second}, e503},
		{"deadline exactly 6 s: 1 s + 5 s just fits", []error{e503}, 6 * time.Second, 2, []time.Duration{time.Second}, nil},
	}
	for _, c := range cases {
		t.Run(c.name, func(t *testing.T) {
			cl := &clock{now: time.Now()}
			ctx := context.Background()
			if c.remaining > 0 {
				ctx = withDeadline(t, cl, c.remaining)
			}
			s := &script{errs: c.errs}

			err := cl.retrier().run(ctx, s.call)

			if s.calls != c.calls {
				t.Errorf("calls = %d, want %d", s.calls, c.calls)
			}
			if !slices.Equal(cl.waited, c.waited) {
				t.Errorf("waits = %v, want %v", cl.waited, c.waited)
			}
			if c.result == nil && err != nil {
				t.Errorf("want success, got %v", err)
			}
			if c.result != nil && (err == nil || err.Error() != c.result.Error()) {
				t.Errorf("error = %v, want %v", err, c.result)
			}
		})
	}
}

// repeatErr returns n times err.
func repeatErr(err error, n int) []error {
	errs := make([]error, n)
	for i := range errs {
		errs[i] = err
	}
	return errs
}

// The jitter changes the waits, not the backoff they are taken from: with a
// jitter of "half", the waits are half of 1 s, 2 s, 4 s.
func TestRetrier_JitterAppliesToEachWait(t *testing.T) {
	cl := &clock{now: time.Now()}
	r := cl.retrier()
	r.jitter = func(d time.Duration) time.Duration { return d / 2 }
	s := &script{errs: []error{e503, e503, e503}}

	if err := r.run(withDeadline(t, cl, 50*time.Second), s.call); err != nil {
		t.Fatal(err)
	}
	want := []time.Duration{500 * time.Millisecond, time.Second, 2 * time.Second}
	if !slices.Equal(cl.waited, want) {
		t.Errorf("waits = %v, want %v", cl.waited, want)
	}
}

func TestEqualJitter(t *testing.T) {
	for _, d := range []time.Duration{time.Second, 8 * time.Second, 3 * time.Millisecond} {
		low, high := d, time.Duration(0)
		for range 1000 {
			w := equalJitter(d)
			if w < d/2 || w > d {
				t.Fatalf("equalJitter(%v) = %v, want between %v and %v", d, w, d/2, d)
			}
			low, high = min(low, w), max(high, w)
		}
		// Really random: 1000 draws do not all land on the same value.
		if low == high {
			t.Errorf("equalJitter(%v) always %v", d, low)
		}
	}
	for _, d := range []time.Duration{0, time.Nanosecond} {
		if w := equalJitter(d); w != d {
			t.Errorf("equalJitter(%v) = %v, want %v unchanged", d, w, d)
		}
	}
}

func TestRetrier_CanceledWhileWaiting(t *testing.T) {
	cl := &clock{now: time.Now(), err: context.Canceled}
	s := &script{errs: []error{e503, e503}}

	err := cl.retrier().run(context.Background(), s.call)

	if !errors.Is(err, context.Canceled) || s.calls != 1 {
		t.Errorf("err = %v, calls = %d; want Canceled after 1 call", err, s.calls)
	}
}

func TestSleepWithContext(t *testing.T) {
	if err := sleepWithContext(context.Background(), time.Millisecond); err != nil {
		t.Errorf("normal sleep: %v", err)
	}
	ctx, cancel := context.WithCancel(context.Background())
	cancel()
	start := time.Now()
	if err := sleepWithContext(ctx, time.Hour); !errors.Is(err, context.Canceled) {
		t.Errorf("canceled: %v", err)
	}
	if time.Since(start) > time.Second {
		t.Error("sleep waited despite cancellation")
	}
}

// --- In Gemini: retries and fallback model working together ---

// fakeNetwork replaces the two SDK calls. Per model name a list of errors
// (nil = success) that are returned in order.
type fakeNetwork struct {
	errs  map[string][]error
	calls []string // model names in call order
}

func (n *fakeNetwork) next(model string) error {
	n.calls = append(n.calls, model)
	list := n.errs[model]
	if len(list) == 0 {
		return nil
	}
	n.errs[model] = list[1:]
	return list[0]
}

func (n *fakeNetwork) generate(_ context.Context, m string, _ []*genai.Content, _ *genai.GenerateContentConfig) (*genai.GenerateContentResponse, error) {
	if err := n.next(m); err != nil {
		return nil, err
	}
	return response(validResponse, genai.FinishReasonStop), nil
}

func (n *fakeNetwork) embed(_ context.Context, m string, contents []*genai.Content, _ *genai.EmbedContentConfig) (*genai.EmbedContentResponse, error) {
	if err := n.next(m); err != nil {
		return nil, err
	}
	resp := &genai.EmbedContentResponse{}
	for range contents {
		resp.Embeddings = append(resp.Embeddings, &genai.ContentEmbedding{Values: make([]float32, llm.EmbeddingDimensions)})
	}
	return resp, nil
}

func testGemini(n *fakeNetwork, fallback string) *Gemini {
	return &Gemini{
		s: Settings{
			APIKey: "SECRET", Model: "main", FallbackModel: fallback, EmbeddingModel: "embed",
			FallbackReserve: 20 * time.Second,
		},
		generate:          n.generate,
		embedAPI:          n.embed,
		readTimeout:       readTimeout,
		answerTimeout:     answerTimeout,
		transcribeTimeout: transcribeTimeout,
		newRetrier: func(label string) retrier {
			r := defaultRetrier(label)
			r.sleep = func(context.Context, time.Duration) error { return nil } // do not really wait
			// 3 attempts per model keep the expected call lists short here;
			// TestRetrier covers the defaults (until the deadline, at most 10).
			r.maxAttempts = 3
			return r
		},
	}
}

func TestReadDocument_RetriesAndFallback(t *testing.T) {
	cases := []struct {
		name        string
		errs        map[string][]error
		fallback    string
		calls       []string
		unavailable bool // expected result; otherwise success or another error
		success     bool
	}{
		{"main model works after one retry",
			map[string][]error{"main": {e503}}, "fallback",
			[]string{"main", "main"}, false, true},
		{"main model stays overloaded, fallback works",
			map[string][]error{"main": {e503, e429, e503}}, "fallback",
			[]string{"main", "main", "main", "fallback"}, false, true},
		{"the fallback is retried as well",
			map[string][]error{"main": {e503, e503, e503}, "fallback": {e503, e429}}, "fallback",
			[]string{"main", "main", "main", "fallback", "fallback", "fallback"}, false, true},
		{"both models stay overloaded: unavailable",
			map[string][]error{"main": {e503, e503, e503}, "fallback": {e503, e503, e503}}, "fallback",
			[]string{"main", "main", "main", "fallback", "fallback", "fallback"}, true, false},
		{"without fallback model: unavailable after three attempts",
			map[string][]error{"main": {e503, e503, e503}}, "",
			[]string{"main", "main", "main"}, true, false},
		{"504 is not retried, but the fallback applies",
			map[string][]error{"main": {genai.APIError{Code: 504}}}, "fallback",
			[]string{"main", "fallback"}, false, true},
		{"400 is no availability problem: no fallback",
			map[string][]error{"main": {genai.APIError{Code: 400}}}, "fallback",
			[]string{"main"}, false, false},
	}
	for _, c := range cases {
		t.Run(c.name, func(t *testing.T) {
			n := &fakeNetwork{errs: c.errs}
			g := testGemini(n, c.fallback)

			x, err := g.ReadDocument(context.Background(), []byte("%PDF-"), "application/pdf", core.ReadRules{Types: []string{"lab_report"}})

			if !slices.Equal(n.calls, c.calls) {
				t.Errorf("calls = %v, want %v", n.calls, c.calls)
			}
			if got := errors.Is(err, llm.ErrUnavailable); got != c.unavailable {
				t.Errorf("ErrUnavailable = %v, want %v (%v)", got, c.unavailable, err)
			}
			if c.success && (err != nil || x.Type != "lab_report") {
				t.Errorf("want success, got %+v, %v", x, err)
			}
			if c.success && (x.Model != c.calls[len(c.calls)-1] || x.Instruction != reading.Version(core.ReadRules{Types: []string{"lab_report"}})) {
				t.Errorf("read by %q with %q, want the last model called", x.Model, x.Instruction)
			}
			if !c.success && err == nil {
				t.Error("want an error")
			}
		})
	}
}

func TestEmbed_RetriesWithoutFallback(t *testing.T) {
	n := &fakeNetwork{errs: map[string][]error{"embed": {e429}}}
	g := testGemini(n, "fallback")
	v, err := g.EmbedChunks(context.Background(), []string{"a", "b"})
	if err != nil || len(v) != 2 {
		t.Fatalf("v = %d, err = %v", len(v), err)
	}
	if !slices.Equal(n.calls, []string{"embed", "embed"}) {
		t.Errorf("calls = %v", n.calls)
	}

	// If the embedding model stays overloaded, there is no fallback.
	n = &fakeNetwork{errs: map[string][]error{"embed": {e503, e503, e503}}}
	g = testGemini(n, "fallback")
	if _, err := g.EmbedQuestion(context.Background(), "x"); !errors.Is(err, llm.ErrUnavailable) {
		t.Errorf("err = %v", err)
	}
	if !slices.Equal(n.calls, []string{"embed", "embed", "embed"}) {
		t.Errorf("calls = %v (no other model allowed)", n.calls)
	}
}

func TestEmbed_EmptyListWithoutCall(t *testing.T) {
	n := &fakeNetwork{errs: map[string][]error{}}
	v, err := testGemini(n, "").EmbedChunks(context.Background(), nil)
	if err != nil || v == nil || len(v) != 0 || len(n.calls) != 0 {
		t.Errorf("v = %#v, err = %v, calls = %v", v, err, n.calls)
	}
}

func TestNew_FallbackEqualToMainIsIgnored(t *testing.T) {
	g, err := New(context.Background(), Settings{
		APIKey: "x", Model: "gemini-3.8-flash", FallbackModel: "gemini-3.8-flash", EmbeddingModel: "e",
	})
	if err != nil {
		t.Fatal(err)
	}
	if g.s.FallbackModel != "" {
		t.Errorf("fallback = %q, want empty", g.s.FallbackModel)
	}
}

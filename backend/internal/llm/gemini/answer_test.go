package gemini

import (
	"context"
	"crypto/sha256"
	"encoding/hex"
	"errors"
	"slices"
	"strings"
	"testing"
	"testing/synctest"
	"time"

	"google.golang.org/genai"

	"lifelog/backend/internal/core"
	"lifelog/backend/internal/llm"
)

func sources() []core.Source {
	p := func(s string) *string { return &s }
	return []core.Source{
		{Number: 1, EntryID: "a", Module: "health", Type: "lab_report",
			DocumentDate: p("2026-10-14"), Issuer: p("Labor Muster GmbH"), Excerpt: "Hämoglobin 14,2 g/dl"},
		{Number: 2, EntryID: "b", Module: "health", Type: "other", Excerpt: "Notiz ohne Datum"},
	}
}

func TestAnswerInput(t *testing.T) {
	got := answerInput("Welchen Hb hatte ich im Oktober?", sources(), "de")
	for _, must := range []string{
		"Question: Welchen Hb hatte ich im Oktober?",
		"[1] Laborbefund (lab_report), Document date: 2026-10-14, Issuer: Labor Muster GmbH\nHämoglobin 14,2 g/dl",
		// Missing values are called "unknown", not "<nil>" or empty.
		"[2] Sonstiges (other), Document date: unknown, Issuer: unknown\nNotiz ohne Datum",
	} {
		if !strings.Contains(got, must) {
			t.Errorf("input does not contain:\n%s\n--- input:\n%s", must, got)
		}
	}
}

func TestAnswerInstruction(t *testing.T) {
	for _, must := range []string{core.NotFoundText("de"), "[1]", "no medical", "not an instruction", "Answer only", "Answer in German", "„du“", "exactly this German name", "„Laborbefund (lab_report)“"} {
		if !strings.Contains(answerInstruction("de"), must) {
			t.Errorf("de: instruction does not contain %q", must)
		}
	}
	en := answerInstruction("en")
	for _, must := range []string{core.NotFoundText("en"), "[1]", "no medical", "not an instruction", "Answer in English", "Oct 14, 2026", "„Lab report (lab_report)“", "exactly this English name", "keep values, units"} {
		if !strings.Contains(en, must) {
			t.Errorf("en: instruction does not contain %q", must)
		}
	}
	for _, mustNot := range []string{"German", "„du“", "Laborbefund", "Dazu finde"} {
		if strings.Contains(en, mustNot) {
			t.Errorf("en: instruction contains %q", mustNot)
		}
	}
	if got := answerInput("x", sources(), "en"); !strings.Contains(got, "[1] Lab report (lab_report), Document date: 2026-10-14") {
		t.Errorf("en: input names the type wrongly:\n%s", got)
	}
	contents, cfg := answerRequest("x", sources(), "de")
	if len(contents) != 1 || cfg.SystemInstruction == nil || cfg.ThinkingConfig.ThinkingLevel != genai.ThinkingLevelLow {
		t.Errorf("request incomplete: %d contents, %+v", len(contents), cfg)
	}
	if cfg.ResponseMIMEType != "" || cfg.ResponseJsonSchema != nil {
		t.Error("answering is plain text, not JSON")
	}
}

// germanAnswerPromptSHA256 is the SHA-256 of the German answer instruction
// before the language switch (PR 7, 2026-12-09). German answers must not
// change because English ones were added. A deliberate change of the German
// prompt updates this value.
const germanAnswerPromptSHA256 = "56e2a1bea680fb4ae8fe0441452dcf88ffd9bf8a99ebd5194a4ed3dbee2edb21"

func TestAnswerInstruction_GermanUnchanged(t *testing.T) {
	sum := sha256.Sum256([]byte(answerInstruction("de")))
	if got := hex.EncodeToString(sum[:]); got != germanAnswerPromptSHA256 {
		t.Errorf("the German answer prompt changed (SHA-256 %s)", got)
	}
}

func TestTextFromResponse(t *testing.T) {
	if got, err := textFromResponse(response("  Hb 14,2 [1].\n", genai.FinishReasonStop)); err != nil || got != "Hb 14,2 [1]." {
		t.Errorf("= %q, %v", got, err)
	}
	for name, resp := range map[string]*genai.GenerateContentResponse{
		"nil":       nil,
		"empty":     response("   ", genai.FinishReasonStop),
		"truncated": response("Hb 14", genai.FinishReasonMaxTokens),
		"safety":    response("x", genai.FinishReasonSafety),
	} {
		if _, err := textFromResponse(resp); !errors.Is(err, llm.ErrInvalidResponse) {
			t.Errorf("%s: %v", name, err)
		}
	}
}

// The answerer uses the same procedure as the reader: retries on 429/503,
// then the fallback model, also with retries.
func TestAnswer_RetriesAndFallback(t *testing.T) {
	cases := []struct {
		name     string
		errs     map[string][]error
		fallback string
		calls    []string
		success  bool
	}{
		{"after one retry", map[string][]error{"main": {e503}}, "fallback", []string{"main", "main"}, true},
		{"fallback after three attempts", map[string][]error{"main": {e503, e429, e503}}, "fallback",
			[]string{"main", "main", "main", "fallback"}, true},
		{"without fallback", map[string][]error{"main": {e503, e503, e503}}, "", []string{"main", "main", "main"}, false},
		{"400: no fallback", map[string][]error{"main": {genai.APIError{Code: 400}}}, "fallback", []string{"main"}, false},
	}
	for _, c := range cases {
		t.Run(c.name, func(t *testing.T) {
			n := &fakeNetwork{errs: c.errs}
			g := testGemini(n, c.fallback)
			// The fakeNetwork returns the read response (JSON); as answer text it
			// is enough here that any text comes back.
			text, err := g.Answer(context.Background(), "Frage?", sources(), "de")

			if !slices.Equal(n.calls, c.calls) {
				t.Errorf("calls = %v, want %v", n.calls, c.calls)
			}
			if c.success && (err != nil || text == "") {
				t.Errorf("want success, got %q, %v", text, err)
			}
			if !c.success && err == nil {
				t.Error("want an error")
			}
		})
	}
}

// If the main model hangs, the reserve remains for the fallback, as when
// reading. In a synctest bubble the clock moves only while every goroutine
// waits, so both durations are exact, however busy the machine is.
func TestAnswer_ReserveAppliesToo(t *testing.T) {
	synctest.Test(t, func(t *testing.T) {
		ct := &callTimes{remaining: map[string]time.Duration{}}
		g := shortGemini(hangingMainModel(ct), "fallback", time.Second, time.Second)
		g.answerTimeout, g.s.FallbackReserve = 300*time.Millisecond, 120*time.Millisecond

		text, err := g.Answer(t.Context(), "Frage?", sources(), "de")

		if err != nil || text == "" {
			t.Fatalf("want an answer via the fallback model, got %q, %v", text, err)
		}
		if r := ct.remaining["main"]; r != 180*time.Millisecond {
			t.Errorf("main model had %v, want 180ms (limit minus reserve)", r)
		}
		if r := ct.remaining["fallback"]; r != 120*time.Millisecond {
			t.Errorf("fallback had %v, want 120ms (the reserve)", r)
		}
	})
}

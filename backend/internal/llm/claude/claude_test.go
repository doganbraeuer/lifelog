package claude

import (
	"context"
	"encoding/json"
	"errors"
	"go/build"
	"io"
	"net/http"
	"net/http/httptest"
	"slices"
	"strings"
	"testing"

	"lifelog/backend/internal/core"
	"lifelog/backend/internal/llm"
	"lifelog/backend/internal/llm/reading"
)

const okAnswer = `{"readable":true,"documentDate":"2026-10-14","issuer":"Labor Test","type":"lab_report","fullText":"Hb 14,2 g/dl","facts":[{"name":"Hb","value":"14,2","unit":"g/dl","flag":null,"reference":"12,0 - 16,0"}]}`

func server(t *testing.T, code int, body string, check func(map[string]any, http.Header)) *Claude {
	t.Helper()
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		raw, _ := io.ReadAll(r.Body)
		var req map[string]any
		if err := json.Unmarshal(raw, &req); err != nil {
			t.Errorf("request is not JSON: %v", err)
		}
		if check != nil {
			check(req, r.Header)
		}
		w.WriteHeader(code)
		_, _ = io.WriteString(w, body)
	}))
	t.Cleanup(srv.Close)
	c, err := New(Settings{APIKey: "sk-ant-test", Model: "claude-haiku-5-5", Endpoint: srv.URL})
	if err != nil {
		t.Fatal(err)
	}
	return c
}

func message(stop, text string) string {
	b, _ := json.Marshal(map[string]any{"stop_reason": stop, "content": []any{map[string]any{"type": "text", "text": text}}})
	return string(b)
}

func TestReadDocumentParsesAnswer(t *testing.T) {
	c := server(t, 200, message("end_turn", okAnswer), func(req map[string]any, h http.Header) {
		if h.Get("x-api-key") != "sk-ant-test" || h.Get("anthropic-version") == "" {
			t.Errorf("headers missing: %v", h)
		}
		if req["model"] != "claude-haiku-5-5" {
			t.Errorf("model = %v", req["model"])
		}
		content := req["messages"].([]any)[0].(map[string]any)["content"].([]any)
		if typ := content[0].(map[string]any)["type"]; typ != "document" {
			t.Errorf("a PDF must be sent as document, got %v", typ)
		}
		schema := req["output_config"].(map[string]any)["format"].(map[string]any)["schema"].(map[string]any)
		if schema["additionalProperties"] != false {
			t.Error("schema root needs additionalProperties false")
		}
		item := schema["properties"].(map[string]any)["facts"].(map[string]any)["items"].(map[string]any)
		if item["additionalProperties"] != false {
			t.Error("fact objects need additionalProperties false")
		}
	})
	x, err := c.ReadDocument(context.Background(), []byte("%PDF"), "application/pdf", core.ReadRules{Types: []string{"lab_report", "other"}})
	if err != nil {
		t.Fatal(err)
	}
	if !x.Readable || len(x.Facts) != 1 || x.Facts[0].Value != "14,2" || *x.DocumentDate != "2026-10-14" {
		t.Errorf("extraction = %+v", x)
	}
	if x.Model != "claude-haiku-5-5" || x.Instruction != reading.Version(core.ReadRules{Types: []string{"lab_report", "other"}}) {
		t.Errorf("read by %q with %q", x.Model, x.Instruction)
	}
}

func TestImageIsSentAsImage(t *testing.T) {
	c := server(t, 200, message("end_turn", okAnswer), func(req map[string]any, _ http.Header) {
		content := req["messages"].([]any)[0].(map[string]any)["content"].([]any)
		if typ := content[0].(map[string]any)["type"]; typ != "image" {
			t.Errorf("a photo must be sent as image, got %v", typ)
		}
	})
	if _, err := c.ReadDocument(context.Background(), []byte{0xff, 0xd8}, "image/jpeg", core.ReadRules{Types: []string{"other"}}); err != nil {
		t.Fatal(err)
	}
}

func TestOverloadIsUnavailable(t *testing.T) {
	for _, code := range []int{429, 500, 529} {
		c := server(t, code, `{"type":"error","error":{"type":"overloaded_error","message":"Overloaded"}}`, nil)
		_, err := c.ReadDocument(context.Background(), nil, "image/png", core.ReadRules{Types: []string{"other"}})
		if !errors.Is(err, llm.ErrUnavailable) {
			t.Errorf("HTTP %d: err = %v, want ErrUnavailable", code, err)
		}
	}
}

func TestBadKeyIsNotUnavailable(t *testing.T) {
	c := server(t, 401, `{"type":"error","error":{"type":"authentication_error","message":"invalid x-api-key sk-ant-test"}}`, nil)
	_, err := c.ReadDocument(context.Background(), nil, "image/png", core.ReadRules{Types: []string{"other"}})
	if err == nil || errors.Is(err, llm.ErrUnavailable) {
		t.Fatalf("err = %v", err)
	}
	if strings.Contains(err.Error(), "sk-ant-test") {
		t.Error("the key must not appear in the error")
	}
}

func TestTruncatedOrRefusedIsInvalid(t *testing.T) {
	for _, stop := range []string{"max_tokens", "refusal"} {
		c := server(t, 200, message(stop, `{"readable":`), nil)
		_, err := c.ReadDocument(context.Background(), nil, "image/png", core.ReadRules{Types: []string{"other"}})
		if !errors.Is(err, llm.ErrInvalidResponse) {
			t.Errorf("%s: err = %v, want ErrInvalidResponse", stop, err)
		}
	}
}

func TestNewNeedsKey(t *testing.T) {
	if _, err := New(Settings{Model: "claude-haiku-5-5"}); err == nil {
		t.Error("missing key must be an error")
	}
}

// ReadValues asks without the full text: no fullText in the schema, and
// the result has none.
func TestReadValuesLeavesOutFullText(t *testing.T) {
	answer := `{"readable":true,"documentDate":"2026-10-14","issuer":null,"type":"lab_report","facts":[]}`
	c := server(t, 200, message("end_turn", answer), func(req map[string]any, _ http.Header) {
		schema := req["output_config"].(map[string]any)["format"].(map[string]any)["schema"].(map[string]any)
		if _, ok := schema["properties"].(map[string]any)["fullText"]; ok {
			t.Error("schema still asks for fullText")
		}
		for _, r := range schema["required"].([]any) {
			if r == "fullText" {
				t.Error("fullText still required")
			}
		}
	})
	x, err := c.ReadValues(context.Background(), []byte{0xff, 0xd8}, "image/jpeg", core.ReadRules{Types: []string{"lab_report"}})
	if err != nil {
		t.Fatal(err)
	}
	if x.FullText != "" || !x.Readable || *x.DocumentDate != "2026-10-14" {
		t.Errorf("extraction = %+v", x)
	}
}

// Accepts: an image only up to the size the Messages API takes (10 MB as
// base64, about 7.5 MB as a file); a PDF always (the upload allows 10 MiB);
// HEIC never.
func TestAccepts(t *testing.T) {
	c, err := New(Settings{APIKey: "test-key", Model: "claude-test"})
	if err != nil {
		t.Fatal(err)
	}
	atLimit := make([]byte, MaxImageBase64Bytes/4*3) // 7,500,000 bytes → exactly 10,000,000 as base64
	over := make([]byte, len(atLimit)+1)             // 10,000,004 as base64
	tests := []struct {
		name string
		data []byte
		mime string
		want bool
	}{
		{"small photo", []byte{0xff, 0xd8}, "image/jpeg", true},
		{"JPEG at the limit", atLimit, "image/jpeg", true},
		{"JPEG over the limit", over, "image/jpeg", false},
		{"PNG over the limit", over, "image/png", false},
		{"WebP over the limit", over, "image/webp", false},
		{"large PDF", make([]byte, 10<<20), "application/pdf", true},
		{"HEIC", []byte{0}, "image/heic", false},
	}
	for _, tt := range tests {
		if got := c.Accepts(tt.data, tt.mime); got != tt.want {
			t.Errorf("%s: Accepts = %v, want %v", tt.name, got, tt.want)
		}
	}
}

// The two reading models share the task (internal/llm/reading), not each other:
// either of them can be replaced alone.
func TestReadersDoNotKnowEachOther(t *testing.T) {
	const llm = "lifelog/backend/internal/llm/"
	for dir, not := range map[string][]string{".": {llm + "gemini"}, "../gemini": {llm + "claude"}, "../reading": {llm + "gemini", llm + "claude"}} {
		p, err := build.ImportDir(dir, 0)
		if err != nil {
			t.Fatal(err)
		}
		for _, name := range not {
			if slices.Contains(p.Imports, name) {
				t.Errorf("%s imports %s", p.Name, name)
			}
		}
	}
}

// Package claude reads documents with Anthropic's Claude models: the second
// reading model next to Gemini. It cross-checks Gemini's values and stands
// in when Gemini is overloaded.
//
// It talks to the Messages API over plain HTTP (no SDK, no new
// dependency) and uses the same prompt and schema as Gemini
// (reading.Instruction, reading.Schema), so both models get exactly the
// same task.
package claude

import (
	"bytes"
	"context"
	"encoding/base64"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net"
	"net/http"
	"strings"
	"time"

	"lifelog/backend/internal/config"
	"lifelog/backend/internal/core"
	"lifelog/backend/internal/llm"
	"lifelog/backend/internal/llm/reading"
)

const (
	endpoint   = "https://api.anthropic.com/v1/messages"
	apiVersion = "2023-06-01"
	// maxTokens: a full lab report with full text needs a few thousand
	// tokens; the limit only stops a runaway answer.
	maxTokens = 16000
)

// MaxImageBase64Bytes: the Messages API takes at most 10 MB per image,
// measured on the base64 data ("10 MB (base64-encoded) on the Claude API",
// https://platform.claude.com/docs/en/build-with-claude/vision, section
// "Request limits", checked 2026-12-16). A larger image is answered with
// 400. The page does not say whether MB means 10^6 or 2^20 bytes; this is
// the smaller one. Base64 makes 4 bytes of every 3, so as a file that is
// about 7.5 MB, while the upload allows 10 MiB (core.MaxFileBytes).
const MaxImageBase64Bytes = 10_000_000

// Accepts: can the Messages API take this file? An image (JPEG, PNG, WebP)
// only up to MaxImageBase64Bytes as base64; a PDF always (the upload limit
// of 10 MiB is far below the API's request limit); anything else, such as
// HEIC, never. The upload asks it before it lets the model read a file
// (service.Uploader), so no call ends in a 400 that costs a cross-check.
// The size limit of 8000 × 8000 pixels per image is not checked here.
func (c *Claude) Accepts(data []byte, mimeType string) bool {
	switch mimeType {
	case core.MimeJPEG, core.MimePNG, core.MimeWebP:
		return base64.StdEncoding.EncodedLen(len(data)) <= MaxImageBase64Bytes
	case core.MimePDF:
		return true
	}
	return false
}

// Settings for New.
type Settings struct {
	APIKey  string
	Model   string        // e.g. "claude-haiku-5-5"
	Timeout time.Duration // per call; 0 means 120 s
	// Endpoint only for tests; "" means the real API.
	Endpoint string
	// ValuesOnly: ReadDocument leaves out the full text, like ReadValues
	// (for cmd/readcheck, to measure the cheaper cross-check).
	ValuesOnly bool
}

// Claude reads documents with one Claude model.
type Claude struct {
	key, model, endpoint string
	client               *http.Client
	valuesOnly           bool
}

// New checks the settings. It makes no call.
func New(s Settings) (*Claude, error) {
	if strings.TrimSpace(s.APIKey) == "" {
		return nil, errors.New("ANTHROPIC_API_KEY missing (.env)")
	}
	if strings.TrimSpace(s.Model) == "" {
		return nil, errors.New("claude: model missing")
	}
	if s.Timeout == 0 {
		s.Timeout = 120 * time.Second
	}
	if s.Endpoint == "" {
		s.Endpoint = endpoint
	}
	return &Claude{key: s.APIKey, model: s.Model, endpoint: s.Endpoint, client: &http.Client{Timeout: s.Timeout},
		valuesOnly: s.ValuesOnly}, nil
}

// ReadDocument sends the document (PDF, JPEG or PNG) to Claude and returns
// the unchecked extraction, like gemini.ReadDocument. No retries here: the
// caller decides what to do when the model is unavailable.
func (c *Claude) ReadDocument(ctx context.Context, data []byte, mimeType string, rules core.ReadRules) (core.Extraction, error) {
	return c.read(ctx, data, mimeType, rules, !c.valuesOnly)
}

// ReadValues reads only what the cross-check compares: readable, date,
// issuer, type and facts, without the full text. The full text is most of
// the answer, and output tokens are the expensive part: this roughly
// halves the cost of a cross-check. FullText of the result is "".
func (c *Claude) ReadValues(ctx context.Context, data []byte, mimeType string, rules core.ReadRules) (core.Extraction, error) {
	return c.read(ctx, data, mimeType, rules, false)
}

func (c *Claude) read(ctx context.Context, data []byte, mimeType string, rules core.ReadRules, fullText bool) (core.Extraction, error) {
	body, err := json.Marshal(c.request(data, mimeType, rules, fullText))
	if err != nil {
		return core.Extraction{}, err
	}
	req, err := http.NewRequestWithContext(ctx, http.MethodPost, c.endpoint, bytes.NewReader(body))
	if err != nil {
		return core.Extraction{}, err
	}
	req.Header.Set("x-api-key", c.key)
	req.Header.Set("anthropic-version", apiVersion)
	req.Header.Set("content-type", "application/json")

	resp, err := c.client.Do(req)
	if err != nil {
		return core.Extraction{}, c.translate(err)
	}
	defer resp.Body.Close()
	raw, err := io.ReadAll(io.LimitReader(resp.Body, 4<<20))
	if err != nil {
		return core.Extraction{}, c.translate(err)
	}
	if resp.StatusCode != http.StatusOK {
		return core.Extraction{}, httpError(resp.StatusCode, raw, c.key)
	}
	text, err := textFromResponse(raw)
	if err != nil {
		return core.Extraction{}, err
	}
	x, err := reading.Parse(text)
	x.Model, x.Instruction = c.model, reading.Version(rules)
	return x, err
}

// valuesOnlyNote: the instruction stays the same as Gemini's; only the
// full text is left out, by this note and by the schema.
const valuesOnlyNote = "Transcribe this document, but leave out the full text: the schema has no fullText field. All other fields exactly as instructed."

func (c *Claude) request(data []byte, mimeType string, rules core.ReadRules, fullText bool) map[string]any {
	block := "image"
	if mimeType == "application/pdf" {
		block = "document"
	}
	task := "Transcribe this document."
	schema := reading.Schema(rules)
	if !fullText {
		task = valuesOnlyNote
		delete(schema["properties"].(map[string]any), "fullText")
		schema["required"] = []string{"readable", "documentDate", "issuer", "type", "facts"}
	}
	return map[string]any{
		"model":      c.model,
		"max_tokens": maxTokens,
		"system":     reading.Instruction(rules),
		"messages": []any{map[string]any{
			"role": "user",
			"content": []any{
				map[string]any{
					"type": block,
					"source": map[string]any{
						"type":       "base64",
						"media_type": mimeType,
						"data":       base64.StdEncoding.EncodeToString(data),
					},
				},
				map[string]any{"type": "text", "text": task},
			},
		}},
		"output_config": map[string]any{
			"format": map[string]any{
				"type":   "json_schema",
				"schema": strict(schema),
			},
		},
	}
}

// strict adds "additionalProperties": false to every object of the schema;
// the Messages API requires it for JSON outputs.
func strict(v any) any {
	switch s := v.(type) {
	case map[string]any:
		out := make(map[string]any, len(s)+1)
		for k, x := range s {
			out[k] = strict(x)
		}
		if s["type"] == "object" {
			out["additionalProperties"] = false
		}
		return out
	case []any:
		out := make([]any, len(s))
		for i, x := range s {
			out[i] = strict(x)
		}
		return out
	}
	return v
}

type responseJSON struct {
	StopReason string `json:"stop_reason"`
	Content    []struct {
		Type string `json:"type"`
		Text string `json:"text"`
	} `json:"content"`
}

// textFromResponse gets the JSON text and checks that the answer is
// complete. Error messages contain no document content.
func textFromResponse(raw []byte) (string, error) {
	var r responseJSON
	if err := json.Unmarshal(raw, &r); err != nil {
		return "", fmt.Errorf("Claude response not readable: %w", llm.ErrInvalidResponse)
	}
	switch r.StopReason {
	case "end_turn", "stop_sequence", "":
	case "max_tokens":
		return "", fmt.Errorf("Claude response truncated (token limit): %w", llm.ErrInvalidResponse)
	default:
		return "", fmt.Errorf("Claude response finished with %s: %w", r.StopReason, llm.ErrInvalidResponse)
	}
	var b strings.Builder
	for _, c := range r.Content {
		if c.Type == "text" {
			b.WriteString(c.Text)
		}
	}
	text := strings.TrimSpace(b.String())
	if text == "" {
		return "", fmt.Errorf("empty Claude response text: %w", llm.ErrInvalidResponse)
	}
	return text, nil
}

// httpError: 429, 529 (overloaded) and 5xx can pass if tried later
// (llm.ErrUnavailable); 4xx means our request or key is wrong. Only the
// error type and message of the API are kept, never the request.
func httpError(code int, raw []byte, key string) error {
	var e struct {
		Error struct {
			Type    string `json:"type"`
			Message string `json:"message"`
		} `json:"error"`
	}
	_ = json.Unmarshal(raw, &e)
	text := config.Mask(strings.TrimSpace(e.Error.Type+": "+e.Error.Message), key)
	if code == 408 || code == 429 || code >= 500 {
		return fmt.Errorf("Claude HTTP %d: %s: %w", code, text, llm.ErrUnavailable)
	}
	return fmt.Errorf("Claude HTTP %d: %s", code, text)
}

func (c *Claude) translate(err error) error {
	if errors.Is(err, context.Canceled) {
		return fmt.Errorf("Claude call canceled: %w", context.Canceled)
	}
	text := config.Mask(err.Error(), c.key)
	var netErr net.Error
	if errors.Is(err, context.DeadlineExceeded) || errors.As(err, &netErr) {
		return fmt.Errorf("Claude: %s: %w", text, llm.ErrUnavailable)
	}
	return fmt.Errorf("Claude: %s", text)
}

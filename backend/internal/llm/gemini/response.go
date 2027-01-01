package gemini

import (
	"fmt"
	"strings"

	"google.golang.org/genai"

	"lifelog/backend/internal/core"
	"lifelog/backend/internal/llm"
	"lifelog/backend/internal/llm/reading"
)

// extractionFromResponse gets the JSON text from the Gemini response and
// checks whether the response is complete at all.
func extractionFromResponse(resp *genai.GenerateContentResponse) (core.Extraction, error) {
	text, err := textFromResponse(resp)
	if err != nil {
		return core.Extraction{}, err
	}
	return reading.Parse(text)
}

// textFromResponse gets the text from a Gemini response and checks that it
// is complete (not blocked, not truncated, not empty). Shared by reading and
// answering.
func textFromResponse(resp *genai.GenerateContentResponse) (string, error) {
	if resp == nil {
		return "", fmt.Errorf("empty response: %w", llm.ErrInvalidResponse)
	}
	if fb := resp.PromptFeedback; fb != nil && fb.BlockReason != "" {
		return "", fmt.Errorf("request blocked (%s): %w", fb.BlockReason, llm.ErrInvalidResponse)
	}
	if len(resp.Candidates) == 0 || resp.Candidates[0] == nil {
		return "", fmt.Errorf("no response candidates: %w", llm.ErrInvalidResponse)
	}
	switch reason := resp.Candidates[0].FinishReason; reason {
	case "", genai.FinishReasonStop:
		// complete
	case genai.FinishReasonMaxTokens:
		return "", fmt.Errorf("response truncated (token limit): %w", llm.ErrInvalidResponse)
	default:
		return "", fmt.Errorf("response finished with %s: %w", reason, llm.ErrInvalidResponse)
	}
	text := strings.TrimSpace(resp.Text())
	if text == "" {
		return "", fmt.Errorf("empty response text: %w", llm.ErrInvalidResponse)
	}
	return text, nil
}

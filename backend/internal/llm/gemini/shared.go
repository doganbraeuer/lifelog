package gemini

import "lifelog/backend/internal/core"

// The read prompt, its schema and the parsing of the answer are shared with
// the second reading model (internal/llm/claude): both models must get
// exactly the same task, otherwise comparing their values says nothing.
// The functions only pass through; the prompt itself stays here, where
// prompt_guard_test.go protects it.

// ReadInstruction is the system instruction for reading a document.
func ReadInstruction(allowedTypes []string) string { return readInstruction(allowedTypes) }

// ReadSchema is the JSON schema of the answer when reading a document.
func ReadSchema(allowedTypes []string) map[string]any { return readSchema(allowedTypes) }

// ExtractionFromText parses the JSON answer of a reading model. Error
// messages never contain document content.
func ExtractionFromText(text string) (core.Extraction, error) { return extractionFromText(text) }

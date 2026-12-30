package local

import (
	"testing"

	"lifelog/backend/internal/ocr/tesseract"
)

// A second language that is not installed is reported, and the first one reads
// instead: the same readings, never fewer.
func TestNew_SecondLanguage(t *testing.T) {
	p, missing := New(tesseract.DefaultLanguage, "")
	if missing.Engine != nil {
		t.Skipf("Tesseract not installed: %v", missing.Engine)
	}
	if missing.Second != nil || len(p.Again) != 2 {
		t.Errorf("without a second language: %v, %d further readings", missing.Second, len(p.Again))
	}
	q, missing := New(tesseract.DefaultLanguage, "no_such_language")
	if missing.Second == nil || len(q.Again) != 2 || q.Again[0].Engine.Name() != p.Engine.Name() {
		t.Errorf("not installed: %v, %d further readings by %s", missing.Second, len(q.Again), q.Again[0].Engine.Name())
	}
	if n := Names(q); len(n) != len(Names(p)) {
		t.Errorf("programs %q", n)
	}
}

func TestNew_WithoutTesseract(t *testing.T) {
	p, missing := New("no_such_language", "")
	if missing.Engine == nil || p.Engine != nil || p.Again != nil {
		t.Errorf("%v, pipeline %+v", missing.Engine, p)
	}
}

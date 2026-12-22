package main

import (
	"context"
	"errors"
	"strings"
	"testing"

	"lifelog/backend/internal/core"
)

type countingReader struct{ calls int }

func (r *countingReader) ReadDocument(context.Context, []byte, string, []string) (core.Extraction, error) {
	r.calls++
	return core.Extraction{}, nil
}

func TestCheckModelsStartsAllReadersBeforeReading(t *testing.T) {
	files, err := documents("../../testdata/readcheck-material")
	if err != nil {
		t.Fatal(err)
	}
	first := &countingReader{}
	unavailable := errors.New("missing configuration")
	factory := func(model string) (reader, error) {
		if model == "second" {
			return nil, unavailable
		}
		return first, nil
	}
	_, err = checkModels(t.Context(), []string{"first", " second "}, files, factory)
	if !errors.Is(err, unavailable) || !strings.Contains(err.Error(), "second") {
		t.Errorf("want error naming second model and wrapping configuration failure, got %v", err)
	}
	if first.calls != 0 {
		t.Errorf("first reader made %d calls before setup failed, want zero", first.calls)
	}
}

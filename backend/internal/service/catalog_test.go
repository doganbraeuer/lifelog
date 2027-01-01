package service

import (
	"context"
	"sync"
	"testing"
	"time"

	"lifelog/backend/internal/core"
	"lifelog/backend/internal/llm/fake"
)

// writingReader writes into the rules it gets, as a model client may do while
// it builds its request.
type writingReader struct{ *fake.Reader }

func (r writingReader) ReadText(ctx context.Context, text string, rules core.ReadRules, now time.Time) (core.Extraction, error) {
	rules.Types[0] = "changed"
	for _, k := range rules.Kinds {
		k.Name["de"] = "changed"
		for i := range k.Fields {
			k.Fields[i].Name["de"] = "changed"
		}
	}
	for _, c := range rules.Contexts {
		for i := range c.Words {
			c.Words[i] = "changed"
		}
	}
	return r.Reader.ReadText(ctx, text, rules, now)
}

// Requests share the kinds of entries, which are loaded once: uploads at the
// same time get rules of their own. go test -race sees it if they do not.
func TestUpload_AtTheSameTime(t *testing.T) {
	var uploads sync.WaitGroup
	for range 8 {
		s := newSetup()
		s.uploader.reader = writingReader{s.reader}
		uploads.Go(func() {
			for range 5 {
				if _, err := s.uploader.UploadText(context.Background(), testUser, TextUpload{Text: enteredText}); err != nil {
					t.Error(err)
				}
				if name := core.TypeName("health", "lab_report", "de"); name != "Laborbefund" {
					t.Errorf("name %q", name)
				}
			}
		})
	}
	uploads.Wait()
}

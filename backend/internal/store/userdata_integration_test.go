package store

// Only runs with LIFELOG_MONGO_TEST=1 (see integration_test.go).

import (
	"context"
	"os"
	"strings"
	"sync"
	"testing"

	"go.mongodb.org/mongo-driver/v2/event"
	"go.mongodb.org/mongo-driver/v2/mongo"
	"go.mongodb.org/mongo-driver/v2/mongo/options"

	"lifelog/backend/internal/config"
	"lifelog/backend/internal/core"
)

// beforeDeletingEntries runs do once, just before the store sends its next
// delete of entries: only the collection of the entries gets a client that
// reports its commands. do itself uses the store's own client.
func beforeDeletingEntries(t *testing.T, s *Store, ctx context.Context, do func()) {
	t.Helper()
	c, err := config.Load(os.Getenv) // testStore has loaded the .env
	if err != nil {
		t.Fatal(err)
	}
	var once sync.Once
	client, err := mongo.Connect(options.Client().ApplyURI(c.MongoURI).SetMonitor(&event.CommandMonitor{
		Started: func(_ context.Context, e *event.CommandStartedEvent) {
			if e.CommandName == "delete" {
				once.Do(do)
			}
		},
	}))
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { _ = client.Disconnect(context.Background()) })
	if err := client.Ping(ctx, nil); err != nil {
		t.Fatal(err)
	}
	s.entries = client.Database(s.db.Name()).Collection(collEntries)
}

// An upload stores chunks, words and originals while the user's data is
// deleted: after the first pass over them, before the entries are gone.
// Nothing of it is left, in GridFS and on disk, and the counts include it.
func TestIntegration_DeleteUserData_PartsStoredMeanwhile(t *testing.T) {
	s, ctx := testStore(t)
	storeEntryOf(t, s, ctx, userA, strings.Repeat("a7", 32))
	storeEntryOf(t, s, ctx, userB, strings.Repeat("b7", 32))
	d, err := NewDiskFiles(t.TempDir(), testKey())
	if err != nil {
		t.Fatal(err)
	}

	stored := false
	beforeDeletingEntries(t, s, ctx, func() {
		entryID := NewID()
		if err := s.SaveChunks(ctx, userA, []core.Chunk{{EntryID: entryID, Module: "health", Position: 1,
			Text: "Hämoglobin 14,2 g/dl", Embedding: unitVector(0)}}); err != nil {
			t.Error(err)
		}
		if err := s.SaveOCR(ctx, userA, entryID, core.OCRResult{Engine: "tesseract", Words: []core.OCRWord{{Text: "14,2", Page: 1}}}); err != nil {
			t.Error(err)
		}
		// One original in GridFS, one on disk.
		if err := s.SaveFile(ctx, userA, NewID(), "a.pdf", core.MimePDF, []byte("%PDF-1.7 synthetisch")); err != nil {
			t.Error(err)
		}
		s.disk = d
		if err := s.SaveFile(ctx, userA, NewID(), "b.pdf", core.MimePDF, []byte("%PDF-1.7 synthetisch")); err != nil {
			t.Error(err)
		}
		stored = true
	})

	deleted, err := s.DeleteUserData(ctx, userA)
	if err != nil {
		t.Fatal(err)
	}
	if !stored {
		t.Fatal("nothing was stored meanwhile, the test would prove nothing")
	}
	if want := (DataCounts{Entries: 1, Chunks: 2, OCR: 2, Files: 3}); deleted != want {
		t.Errorf("deleted = %+v, want %+v", deleted, want)
	}
	if left, err := s.CountUserData(ctx, userA); err != nil || left.Total() != 0 {
		t.Errorf("left = %+v, %v; want nothing", left, err)
	}
	if other, err := s.CountUserData(ctx, userB); err != nil || other != (DataCounts{Entries: 1, Chunks: 1, OCR: 1, Files: 1}) {
		t.Errorf("data of the other user = %+v, %v; want untouched", other, err)
	}
}

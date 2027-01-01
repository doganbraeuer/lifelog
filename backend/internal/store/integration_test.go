package store

// Integration tests against a real MongoDB (Atlas). They only run with
//
//	LIFELOG_MONGO_TEST=1 go test ./internal/store/ -run Integration -v
//
// They do NOT use the database from MONGODB_DB but a database of their own,
// "<MONGODB_DB>_integration_test", and drop it again at the end. If there
// are collections that do not come from this test, the test stops instead of
// deleting anything.

import (
	"bytes"
	"context"
	"errors"
	"io"
	"os"
	"reflect"
	"slices"
	"strings"
	"testing"
	"time"

	"go.mongodb.org/mongo-driver/v2/bson"

	"lifelog/backend/internal/config"
	"lifelog/backend/internal/core"
)

var ownCollections = []string{collEntries, collChunks, collOCR, bucketFiles + ".files", bucketFiles + ".chunks",
	collUsers, collSessions, collAuditLog, collUsage, collRoutines, collRoutineLogs}

// testOwner owns the entries of the tests that are about one user only.
// The tests about separation use their own users (separation_integration_test.go).
const testOwner = "6730aaaaaaaaaaaaaaaaaaaa"

func testStore(t *testing.T) (*Store, context.Context) {
	t.Helper()
	if os.Getenv("LIFELOG_MONGO_TEST") != "1" {
		t.Skip("integration test skipped (set LIFELOG_MONGO_TEST=1)")
	}
	if err := config.FindDotenv(); err != nil {
		t.Fatal(err)
	}
	c, err := config.Load(os.Getenv)
	if err != nil {
		t.Fatal(err)
	}

	ctx, cancel := context.WithTimeout(context.Background(), 60*time.Second)
	t.Cleanup(cancel)

	name := c.MongoDB + "_integration_test"
	s, err := Connect(ctx, c.MongoURI, name)
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { _ = s.Disconnect(context.Background()) })

	existing, err := s.db.ListCollectionNames(ctx, bson.D{})
	if err != nil {
		t.Fatal(err)
	}
	for _, coll := range existing {
		if !slices.Contains(ownCollections, coll) {
			t.Fatalf("database %q contains foreign collection %q – test stops so it deletes nothing", name, coll)
		}
	}

	// Start clean and clean up at the end.
	if err := s.db.Drop(ctx); err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() {
		ctx, cancel := context.WithTimeout(context.Background(), 30*time.Second)
		defer cancel()
		if err := s.db.Drop(ctx); err != nil {
			t.Errorf("test database %q not dropped: %v", name, err)
		}
	})
	t.Logf("test database: %s", name)

	if err := s.CreateIndexes(ctx); err != nil {
		t.Fatal(err)
	}
	return s, ctx
}

// testEntry is synthetic. hash determines the file's sha256.
// DocumentDateSource and Status hold the values the store reads back for
// them, so a read entry can be compared with reflect.DeepEqual. UserID stays
// empty: the owner is the argument of SaveEntry, and tests that compare set
// it after saving.
func testEntry(id, fileID, hash string) core.Entry {
	return core.Entry{
		ID: id, Module: "health", Type: "lab_report",
		DocumentDate:       ptr("2026-10-14"),
		DocumentDateSource: core.DateSourceDocument,
		Status:             core.EntryReady,
		ImportedAt:         time.Date(2026, 11, 4, 12, 0, 0, 0, time.UTC),
		Issuer:             ptr("Labor Muster GmbH"),
		FullText:           "Hämoglobin 14,2 g/dl",
		Facts:              []core.Fact{{ID: "f1", Name: "Hämoglobin", Value: "14,2", Unit: ptr("g/dl")}},
		File: core.File{ID: fileID, FileName: "befund.pdf", MimeType: core.MimePDF,
			Size: 9, Sha256: hash},
		Corrections:  []core.Correction{},
		Verification: sampleVerification(), // from documents_test.go
	}
}

// Field, row and own date of a value come back from the database as they went
// in, for the entry and for the charts. A value without them has none.
func TestIntegration_FactFieldRowDate(t *testing.T) {
	s, ctx := testStore(t)
	e := testEntry(NewID(), NewID(), strings.Repeat("cd", 32))
	e.Facts = append(e.Facts,
		core.Fact{ID: "f2", Name: "Menge", Value: "500", Unit: ptr("mg"), Field: "amount", Row: 1, Date: ptr("2026-01-12")},
		core.Fact{ID: "f3", Name: "Menge", Value: "1", Unit: ptr("g"), Field: "amount", Row: 2, Date: ptr("2026-03-10")})
	if err := s.SaveEntry(ctx, testOwner, e); err != nil {
		t.Fatal(err)
	}
	got, found, err := s.GetEntry(ctx, testOwner, e.ID)
	if err != nil || !found || !reflect.DeepEqual(got.Facts, e.Facts) {
		t.Errorf("GetEntry: found %v, %v, facts %+v, want %+v", found, err, got.Facts, e.Facts)
	}
	list, err := s.SeriesEntries(ctx, testOwner, "health")
	if err != nil || len(list) != 1 || !reflect.DeepEqual(list[0].Facts, e.Facts) {
		t.Errorf("SeriesEntries: %v, %+v", err, list)
	}
}

func TestIntegration_SaveFindDelete(t *testing.T) {
	s, ctx := testStore(t)

	// Creating the indexes a second time must not break anything.
	if err := s.CreateIndexes(ctx); err != nil {
		t.Fatalf("CreateIndexes is not repeatable: %v", err)
	}

	entryID, fileID := NewID(), NewID()
	hash := strings.Repeat("ab", 32)
	data := []byte("%PDF-1.7 synthetic")

	// 1. File in GridFS, with metadata.
	if err := s.SaveFile(ctx, testOwner, fileID, "befund.pdf", core.MimePDF, data); err != nil {
		t.Fatal(err)
	}
	oid, _ := bson.ObjectIDFromHex(fileID)
	stream, err := s.files.OpenDownloadStream(ctx, oid)
	if err != nil {
		t.Fatal(err)
	}
	read, _ := io.ReadAll(stream)
	_ = stream.Close()
	if !bytes.Equal(read, data) {
		t.Errorf("file changed: %q", read)
	}
	if f := stream.GetFile(); f.Name != "befund.pdf" || !strings.Contains(f.Metadata.String(), core.MimePDF) {
		t.Errorf("file metadata: %s / %s", f.Name, f.Metadata)
	}

	// 2. Chunks.
	chunks := []core.Chunk{
		{EntryID: entryID, Module: "health", Position: 1, Text: "Teil 1", Embedding: []float32{0.1, 0.2}},
		{EntryID: entryID, Module: "health", Position: 2, Text: "Teil 2", Embedding: []float32{0.3, 0.4}},
	}
	if err := s.SaveChunks(ctx, testOwner, chunks); err != nil {
		t.Fatal(err)
	}
	if err := s.SaveChunks(ctx, testOwner, nil); err != nil {
		t.Errorf("empty list: %v", err)
	}
	checkChunkCount(t, s, ctx, entryID, 2)

	// 3. Entry last, then findable via the hash and in the list.
	if _, _, found, err := s.EntryByHash(ctx, testOwner, hash); err != nil || found {
		t.Fatalf("before saving: found=%v, err=%v", found, err)
	}
	if err := s.SaveEntry(ctx, testOwner, testEntry(entryID, fileID, hash)); err != nil {
		t.Fatal(err)
	}
	id, status, found, err := s.EntryByHash(ctx, testOwner, hash)
	if err != nil || !found || id != entryID || status != core.EntryReady {
		t.Fatalf("EntryByHash = %q, %q, %v, %v", id, status, found, err)
	}
	list, err := s.ListSummaries(ctx, testOwner, "health", core.ListReady)
	if err != nil || len(list) != 1 || list[0].ID != entryID {
		t.Fatalf("ListSummaries = %+v, %v", list, err)
	}

	// Read the full entry and open the file through the store.
	e, found, err := s.GetEntry(ctx, testOwner, entryID)
	if err != nil || !found || e.FullText != "Hämoglobin 14,2 g/dl" || len(e.Facts) != 1 || e.File.ID != fileID {
		t.Fatalf("GetEntry = %+v, %v, %v", e, found, err)
	}
	if _, found, err := s.GetEntry(ctx, testOwner, NewID()); err != nil || found {
		t.Errorf("unknown ID: found=%v, err=%v", found, err)
	}
	content, length, err := s.OpenFile(ctx, testOwner, fileID)
	if err != nil {
		t.Fatal(err)
	}
	read, _ = io.ReadAll(content)
	_ = content.Close()
	if length != int64(len(data)) || !bytes.Equal(read, data) {
		t.Errorf("OpenFile: length %d, content %q", length, read)
	}

	// 4. Delete in the order of API.md 3.7, every step repeatable.
	for round := 1; round <= 2; round++ {
		if err := s.DeleteChunks(ctx, testOwner, entryID); err != nil {
			t.Fatalf("round %d, chunks: %v", round, err)
		}
		if err := s.DeleteFile(ctx, testOwner, fileID); err != nil {
			t.Fatalf("round %d, file: %v", round, err)
		}
		found, err := s.DeleteEntry(ctx, testOwner, entryID)
		if err != nil || found != (round == 1) {
			t.Fatalf("round %d, entry: found=%v, err=%v", round, found, err)
		}
	}
	checkChunkCount(t, s, ctx, entryID, 0)
	if _, _, err := s.OpenFile(ctx, testOwner, fileID); !errors.Is(err, core.ErrOriginalMissing) {
		t.Errorf("after deleting: want ErrOriginalMissing, got %v", err)
	}
	if _, _, found, _ := s.EntryByHash(ctx, testOwner, hash); found {
		t.Error("hash still present after deleting: the same file could not be uploaded again")
	}
}

func TestIntegration_DuplicateViaIndex(t *testing.T) {
	s, ctx := testStore(t)
	hash := strings.Repeat("cd", 32)

	if err := s.SaveEntry(ctx, testOwner, testEntry(NewID(), NewID(), hash)); err != nil {
		t.Fatal(err)
	}
	// Second entry with another ID but the same hash: the unique index must
	// reject it, even without a prior check.
	err := s.SaveEntry(ctx, testOwner, testEntry(NewID(), NewID(), hash))
	if !errors.Is(err, core.ErrDuplicate) {
		t.Fatalf("want ErrDuplicate, got %v", err)
	}

	// Another hash works.
	if err := s.SaveEntry(ctx, testOwner, testEntry(NewID(), NewID(), strings.Repeat("ef", 32))); err != nil {
		t.Errorf("another hash: %v", err)
	}
}

func checkChunkCount(t *testing.T, s *Store, ctx context.Context, entryID string, want int64) {
	t.Helper()
	oid, _ := bson.ObjectIDFromHex(entryID)
	n, err := s.chunks.CountDocuments(ctx, bson.D{{Key: "entryId", Value: oid}})
	if err != nil {
		t.Fatal(err)
	}
	if n != want {
		t.Errorf("%d chunks, want %d", n, want)
	}
}

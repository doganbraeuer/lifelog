package store

import (
	"bytes"
	"errors"
	"io"
	"testing"

	"go.mongodb.org/mongo-driver/v2/bson"

	"lifelog/backend/internal/core"
)

// Only runs with LIFELOG_MONGO_TEST=1 (see integration_test.go). The store
// paths with originals on disk: new files go to disk, old ones are still
// read from GridFS, nobody reads another user's file, deleting a user
// counts and deletes both, and MoveFilesToDisk moves the old ones.
func TestIntegration_DiskFiles(t *testing.T) {
	s, ctx := testStore(t)
	const other = "6730bbbbbbbbbbbbbbbbbbbb"

	// An old file, stored before FILES_DIR was set: GridFS.
	oldID := NewID()
	if err := s.SaveFile(ctx, testOwner, oldID, "old.pdf", "application/pdf", []byte("old original")); err != nil {
		t.Fatal(err)
	}

	d, err := NewDiskFiles(t.TempDir(), testKey())
	if err != nil {
		t.Fatal(err)
	}
	s.disk = d

	newID := NewID()
	if err := s.SaveFile(ctx, testOwner, newID, "new.pdf", "application/pdf", []byte("new original")); err != nil {
		t.Fatal(err)
	}
	inGridFS := func(id string) bool {
		t.Helper()
		oid, _ := bson.ObjectIDFromHex(id)
		n, err := s.fileDocs.CountDocuments(ctx, bson.D{{Key: "_id", Value: oid}})
		if err != nil {
			t.Fatal(err)
		}
		return n > 0
	}
	if inGridFS(newID) {
		t.Error("new file went to GridFS, not to disk")
	}

	read := func(user, id string) ([]byte, error) {
		t.Helper()
		content, _, err := s.OpenFile(ctx, user, id)
		if err != nil {
			return nil, err
		}
		defer content.Close()
		return io.ReadAll(content)
	}
	for id, want := range map[string]string{oldID: "old original", newID: "new original"} {
		got, err := read(testOwner, id)
		if err != nil || !bytes.Equal(got, []byte(want)) {
			t.Errorf("OpenFile(%s) = %q, %v; want %q", id, got, err, want)
		}
		if _, err := read(other, id); !errors.Is(err, core.ErrOriginalMissing) {
			t.Errorf("other user opens %s: err = %v, want ErrOriginalMissing", id, err)
		}
	}

	if c, err := s.CountUserData(ctx, testOwner); err != nil || c.Files != 2 {
		t.Fatalf("CountUserData files = %d, %v; want 2 (GridFS + disk)", c.Files, err)
	}

	var results []MoveResult
	if err := s.MoveFilesToDisk(ctx, true, func(r MoveResult) { results = append(results, r) }); err != nil {
		t.Fatal(err)
	}
	if len(results) != 1 || results[0].FileID != oldID || !results[0].Removed {
		t.Fatalf("MoveFilesToDisk = %+v; want only the old file, removed from GridFS", results)
	}
	if inGridFS(oldID) {
		t.Error("old file still in GridFS after -remove")
	}
	if got, err := read(testOwner, oldID); err != nil || string(got) != "old original" {
		t.Errorf("old file after the move = %q, %v", got, err)
	}

	deleted, err := s.DeleteUserData(ctx, testOwner)
	if err != nil || deleted.Files != 2 {
		t.Fatalf("DeleteUserData files = %d, %v; want 2", deleted.Files, err)
	}
	if c, err := s.CountUserData(ctx, testOwner); err != nil || c.Files != 0 {
		t.Errorf("after delete: files = %d, %v; want 0", c.Files, err)
	}
}

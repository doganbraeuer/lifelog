package store

import (
	"context"
	"strings"
	"testing"
	"time"

	"go.mongodb.org/mongo-driver/v2/bson"

	"lifelog/backend/internal/core"
)

// storedRevision reads the revision field of the entry document as stored;
// exists is false if the document has none.
func storedRevision(t *testing.T, s *Store, ctx context.Context, id string) (rev any, exists bool) {
	t.Helper()
	oid, err := bson.ObjectIDFromHex(id)
	if err != nil {
		t.Fatal(err)
	}
	var raw bson.M
	if err := s.entries.FindOne(ctx, bson.D{{Key: "_id", Value: oid}}).Decode(&raw); err != nil {
		t.Fatal(err)
	}
	rev, exists = raw["revision"]
	return rev, exists
}

// The revision of a correction: a new entry has none (revision 0, as an
// entry stored before the counter existed); every stored correction raises
// it by 1; a correction computed from an older revision, of another user or
// of a deleted entry stores nothing.
func TestIntegration_RevisionOfCorrections(t *testing.T) {
	s, ctx := testStore(t)
	e := testEntry(NewID(), NewID(), strings.Repeat("b2", 32))
	if err := s.SaveEntry(ctx, testOwner, e); err != nil {
		t.Fatal(err)
	}
	if rev, exists := storedRevision(t, s, ctx, e.ID); exists {
		t.Fatalf("new entry stored with revision %v, want no field", rev)
	}
	read, _, err := s.GetEntry(ctx, testOwner, e.ID)
	if err != nil || read.Revision != 0 {
		t.Fatalf("read revision %d, %v; want 0", read.Revision, err)
	}

	now := time.Date(2026, 12, 17, 11, 0, 0, 0, time.UTC)
	correct := func(from core.Entry, value string) core.Entry {
		t.Helper()
		c, _, err := core.Correct(from, core.Change{Facts: []core.FactChange{{ID: "f1", Value: ptr(value)}}}, now)
		if err != nil {
			t.Fatal(err)
		}
		return c
	}
	save := func(c core.Entry, user string) bool {
		t.Helper()
		found, err := s.SaveCorrection(ctx, user, c)
		if err != nil {
			t.Fatal(err)
		}
		return found
	}

	if !save(correct(read, "14,0"), testOwner) {
		t.Fatal("correction of revision 0 (no field) not stored")
	}
	if rev, _ := storedRevision(t, s, ctx, e.ID); rev != int32(1) {
		t.Errorf("stored revision %v (%T), want int32 1", rev, rev)
	}
	if save(correct(read, "13,0"), testOwner) {
		t.Error("correction of revision 0 stored over revision 1")
	}
	read, _, _ = s.GetEntry(ctx, testOwner, e.ID)
	if read.Revision != 1 || read.Facts[0].Value != "14,0" {
		t.Fatalf("revision %d, f1 %q; want 1, 14,0", read.Revision, read.Facts[0].Value)
	}
	if save(correct(read, "12,0"), userB) {
		t.Error("another user's correction stored")
	}
	if !save(correct(read, "13,5"), testOwner) {
		t.Fatal("correction of the current revision not stored")
	}
	read, _, _ = s.GetEntry(ctx, testOwner, e.ID)
	if read.Revision != 2 || read.Facts[0].Value != "13,5" {
		t.Errorf("revision %d, f1 %q; want 2, 13,5", read.Revision, read.Facts[0].Value)
	}

	if _, err := s.DeleteEntry(ctx, testOwner, e.ID); err != nil {
		t.Fatal(err)
	}
	if save(correct(read, "11,0"), testOwner) {
		t.Error("correction of a deleted entry stored")
	}
	if _, exists, _ := s.GetEntry(ctx, testOwner, e.ID); exists {
		t.Error("SaveCorrection created the deleted entry again")
	}
}

// Only runs with LIFELOG_MONGO_TEST=1 (see integration_test.go).
//
// Two corrections computed from the same read of an entry: the first is
// stored, the second must not overwrite it, because the entry changed
// after it was read.
func TestIntegration_SaveCorrectionAfterAnotherWrite(t *testing.T) {
	s, ctx := testStore(t)
	e := testEntry(NewID(), NewID(), strings.Repeat("a1", 32))
	if err := s.SaveEntry(ctx, testOwner, e); err != nil {
		t.Fatal(err)
	}
	read, _, err := s.GetEntry(ctx, testOwner, e.ID)
	if err != nil {
		t.Fatal(err)
	}

	now := time.Date(2026, 12, 17, 11, 0, 0, 0, time.UTC)
	first, _, err := core.Correct(read, core.Change{Facts: []core.FactChange{{ID: "f1", Value: ptr("14,0")}}}, now)
	if err != nil {
		t.Fatal(err)
	}
	second, _, err := core.Correct(read, core.Change{Issuer: core.Nullable{Set: true, Value: ptr("Labor B")}}, now)
	if err != nil {
		t.Fatal(err)
	}
	if found, err := s.SaveCorrection(ctx, testOwner, first); err != nil || !found {
		t.Fatalf("first correction: found %v, %v", found, err)
	}
	found, err := s.SaveCorrection(ctx, testOwner, second)
	if err != nil {
		t.Fatal(err)
	}
	if found {
		t.Error("second correction stored over the first, although the entry changed after it was read")
	}
	got, _, err := s.GetEntry(ctx, testOwner, e.ID)
	if err != nil {
		t.Fatal(err)
	}
	if got.Facts[0].Value != "14,0" || len(got.Corrections) != 1 {
		t.Errorf("stored f1 %q with %d corrections, want the first correction (14,0, 1 correction)", got.Facts[0].Value, len(got.Corrections))
	}
}

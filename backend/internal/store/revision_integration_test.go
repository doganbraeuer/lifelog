package store

// Integration tests of the revision counter (core.Entry.Revision, API.md 4,
// concurrent corrections). Only run with LIFELOG_MONGO_TEST=1 (see
// integration_test.go), in the database of their own. They create no search
// index. All data is synthetic.

import (
	"context"
	"errors"
	"fmt"
	"reflect"
	"slices"
	"strings"
	"testing"
	"time"

	"go.mongodb.org/mongo-driver/v2/bson"

	"lifelog/backend/internal/core"
	"lifelog/backend/internal/service"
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
		_, found, err := s.SaveCorrection(ctx, user, c)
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

// A check (cmd/ocrcheck -write) computed from an older revision is not
// stored over a correction made in the meantime; one computed from the
// current revision is, and raises it. Another user and a deleted entry:
// nothing is stored.
func TestIntegration_RevisionOfVerifications(t *testing.T) {
	s, ctx := testStore(t)
	e := testEntry(NewID(), NewID(), strings.Repeat("c3", 32))
	if err := s.SaveEntry(ctx, testOwner, e); err != nil {
		t.Fatal(err)
	}
	read, _, err := s.GetEntry(ctx, testOwner, e.ID)
	if err != nil {
		t.Fatal(err)
	}
	// A correction lands after the check read revision 0.
	corrected, _, err := core.Correct(read, core.Change{Facts: []core.FactChange{{ID: "f1", Value: ptr("14,0")}}},
		time.Date(2026, 12, 17, 11, 0, 0, 0, time.UTC))
	if err != nil {
		t.Fatal(err)
	}
	corrected.Verification.Fields = []core.FieldCheck{{Field: "facts.f1", Status: core.FieldCorrectedUnconfirmed, Locations: []core.Location{}}}
	if _, found, err := s.SaveCorrection(ctx, testOwner, corrected); err != nil || !found {
		t.Fatalf("correction: found %v, %v", found, err)
	}

	stale := sampleVerification()
	if found, err := s.SaveCheck(ctx, testOwner, e.ID, 0, stale, nil); err != nil || found {
		t.Errorf("check of revision 0 over revision 1: found %v, %v", found, err)
	}
	got, _, _ := s.GetEntry(ctx, testOwner, e.ID)
	if got.Revision != 1 || len(got.Verification.Fields) != 1 || got.Verification.Fields[0].Status != core.FieldCorrectedUnconfirmed {
		t.Fatalf("revision %d, verification %+v; want 1 and the correction's", got.Revision, got.Verification)
	}
	if found, err := s.SaveCheck(ctx, userB, e.ID, 1, stale, nil); err != nil || found {
		t.Errorf("another user: found %v, %v", found, err)
	}
	if found, err := s.SaveCheck(ctx, testOwner, e.ID, 1, stale, nil); err != nil || !found {
		t.Fatalf("check of the current revision: found %v, %v", found, err)
	}
	got, _, _ = s.GetEntry(ctx, testOwner, e.ID)
	if got.Revision != 2 || !reflect.DeepEqual(got.Verification, stale) {
		t.Errorf("revision %d, verification %+v; want 2 and the check stored", got.Revision, got.Verification)
	}

	if _, err := s.DeleteEntry(ctx, testOwner, e.ID); err != nil {
		t.Fatal(err)
	}
	words := reading("after the delete", "14,0")
	if found, err := s.SaveCheck(ctx, testOwner, e.ID, 2, stale, &words); err != nil || found {
		t.Errorf("deleted entry: found %v, %v", found, err)
	}
	if _, found, err := s.GetOCR(ctx, testOwner, e.ID); err != nil || found {
		t.Errorf("deleted entry: words stored (%v, %v)", found, err)
	}
}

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
	if _, found, err := s.SaveCorrection(ctx, testOwner, first); err != nil || !found {
		t.Fatalf("first correction: found %v, %v", found, err)
	}
	_, found, err := s.SaveCorrection(ctx, testOwner, second)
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

// Both writes return the entry as it is stored after them, also what
// another request stored since the entry was read: a review stored before
// the correction (it does not raise the revision), and corrected values
// stored before the review.
func TestIntegration_WritesReturnTheStoredEntry(t *testing.T) {
	now := time.Date(2026, 12, 17, 11, 0, 0, 0, time.UTC)
	for _, reviewFirst := range []bool{true, false} {
		t.Run(fmt.Sprintf("reviewFirst=%v", reviewFirst), func(t *testing.T) {
			s, ctx := testStore(t)
			e := testEntry(NewID(), NewID(), strings.Repeat("a7", 32))
			if err := s.SaveEntry(ctx, testOwner, e); err != nil {
				t.Fatal(err)
			}
			read, _, err := s.GetEntry(ctx, testOwner, e.ID)
			if err != nil {
				t.Fatal(err)
			}
			corrected, _, err := core.Correct(read, core.Change{Facts: []core.FactChange{{ID: "f1", Value: ptr("14,0")}}}, now)
			if err != nil {
				t.Fatal(err)
			}
			writes := []func() (core.Entry, bool, error){
				func() (core.Entry, bool, error) { return s.MarkReviewed(ctx, testOwner, e.ID, now) },
				func() (core.Entry, bool, error) { return s.SaveCorrection(ctx, testOwner, corrected) },
			}
			if !reviewFirst {
				slices.Reverse(writes)
			}
			var answer core.Entry
			for _, write := range writes {
				stored, found, err := write()
				if err != nil || !found {
					t.Fatalf("write: found %v, %v", found, err)
				}
				answer = stored
			}
			if answer.Facts[0].Value != "14,0" || answer.ReviewedAt == nil || !answer.ReviewedAt.Equal(now) || answer.Revision != 1 {
				t.Errorf("answer of the second write: f1 %q, reviewedAt %v, revision %d; want 14,0, %v, 1",
					answer.Facts[0].Value, answer.ReviewedAt, answer.Revision, now)
			}
			got, _, err := s.GetEntry(ctx, testOwner, e.ID)
			if err != nil {
				t.Fatal(err)
			}
			if !reflect.DeepEqual(answer, got) {
				t.Errorf("answer\n%+v\nstored\n%+v", answer, got)
			}
		})
	}
}

// reading is a synthetic OCR reading of the page "Hämoglobin <value> g/dl"
// by engine, one word per box.
func reading(engine, value string) core.OCRResult {
	r := core.OCRResult{Engine: engine, Pages: []core.OCRPage{{Number: 1, Source: core.SourceOCR, Width: 500, Height: 500}}}
	for i, w := range []string{"Hämoglobin", value, "g/dl"} {
		r.Words = append(r.Words, core.OCRWord{Text: w, Source: core.SourceOCR, Page: 1, Line: 1, Confidence: 98,
			Box: core.Box{X: float64(i) * 0.2, Y: 0.2, W: 0.13, H: 0.04}})
	}
	return r
}

// Two checks of the same original read it differently (A: Hämoglobin 14,2,
// B: 11,2). Only a check that is stored leaves its words: later
// corrections check against the words the stored verification came from.
// First a second check loses to the first one, then a correction wins
// over a check; each time a correction of another field follows.
func TestIntegration_RejectedCheckStoresNoWords(t *testing.T) {
	s, ctx := testStore(t)
	e := testEntry(NewID(), NewID(), strings.Repeat("d4", 32))
	if err := s.SaveEntry(ctx, testOwner, e); err != nil {
		t.Fatal(err)
	}
	read := func() core.Entry {
		t.Helper()
		x, found, err := s.GetEntry(ctx, testOwner, e.ID)
		if err != nil || !found {
			t.Fatalf("read entry: found %v, %v", found, err)
		}
		return x
	}
	storedWords := func() string {
		t.Helper()
		w, found, err := s.GetOCR(ctx, testOwner, e.ID)
		if err != nil || !found {
			t.Fatalf("read words: found %v, %v", found, err)
		}
		return w.Engine
	}
	fact := func(x core.Entry) string {
		for _, f := range x.Verification.Fields {
			if f.Field == "facts.f1" {
				return f.Status
			}
		}
		return ""
	}
	now := time.Date(2026, 12, 17, 12, 0, 0, 0, time.UTC)
	a, b := reading("reading A", "14,2"), reading("reading B", "11,2")
	v, c := service.NewVerifier(s, nil), service.NewCorrector(s)

	// 1 → 2: both checks read the same revision; A is stored first.
	first := read()
	if err := v.Save(ctx, first, core.Verify(first, a, now), &a); err != nil {
		t.Fatal(err)
	}
	if err := v.Save(ctx, first, core.Verify(first, b, now), &b); !errors.Is(err, service.ErrEntryChanged) {
		t.Fatalf("second check: err = %v, want ErrEntryChanged", err)
	}
	if got := read(); got.Verification.Engine != a.Engine || got.Revision != 1 {
		t.Fatalf("verification of %q, revision %d; want that of the first check, 1", got.Verification.Engine, got.Revision)
	}
	if got := storedWords(); got != a.Engine {
		t.Errorf("words of %q stored, want those of the stored check %q", got, a.Engine)
	}
	// 3: a correction of the issuer checks the fact against those words.
	changed, err := c.Correct(ctx, testOwner, e.ID, core.Change{Issuer: core.Nullable{Set: true, Value: ptr("Labor B")}})
	if err != nil {
		t.Fatal(err)
	}
	if fact(changed) != core.FieldConfirmed {
		t.Errorf("after a correction of the issuer, 14,2 is %s, want %s", fact(changed), core.FieldConfirmed)
	}

	// 4: check A is stored again (the words are A's whatever happened above).
	current := read()
	if err := v.Save(ctx, current, core.Verify(current, a, now), &a); err != nil {
		t.Fatal(err)
	}
	// → 5: check B reads the entry, then the value is corrected to 11,2
	// (not in A's words) before B is stored.
	old := read()
	proposed := core.Verify(old, b, now)
	fixed, err := c.Correct(ctx, testOwner, e.ID, core.Change{Facts: []core.FactChange{{ID: "f1", Value: ptr("11,2")}}})
	if err != nil {
		t.Fatal(err)
	}
	if fact(fixed) != core.FieldCorrectedUnconfirmed {
		t.Fatalf("correction to 11,2 is %s, want %s", fact(fixed), core.FieldCorrectedUnconfirmed)
	}
	if err := v.Save(ctx, old, proposed, &b); !errors.Is(err, service.ErrEntryChanged) {
		t.Fatalf("check after the correction: err = %v, want ErrEntryChanged", err)
	}
	if got := read(); got.Revision != fixed.Revision || fact(got) != core.FieldCorrectedUnconfirmed {
		t.Fatalf("revision %d, facts.f1 %s; want the correction's (%d, %s)", got.Revision, fact(got), fixed.Revision, core.FieldCorrectedUnconfirmed)
	}
	if got := storedWords(); got != a.Engine {
		t.Errorf("words of %q stored, want %q", got, a.Engine)
	}
	// 6: another correction of the issuer must not confirm 11,2.
	next, err := c.Correct(ctx, testOwner, e.ID, core.Change{Issuer: core.Nullable{Set: true, Value: ptr("Labor C")}})
	if err != nil {
		t.Fatal(err)
	}
	if fact(next) != core.FieldCorrectedUnconfirmed {
		t.Errorf("after a correction of the issuer, 11,2 is %s, want %s: confirmed by the words of a check that was not stored",
			fact(next), core.FieldCorrectedUnconfirmed)
	}
}

// cancelAfterCheck cancels the context right after a check was handed to
// the database, as when the run stops at that moment.
type cancelAfterCheck struct {
	*Store
	cancel context.CancelFunc
}

func (c cancelAfterCheck) SaveCheck(ctx context.Context, userID, entryID string, revision int, v core.Verification, words *core.OCRResult) (bool, error) {
	found, err := c.Store.SaveCheck(ctx, userID, entryID, revision, v, words)
	c.cancel()
	return found, err
}

// A check read before a delete and stored after it, while the run stops:
// nothing of the entry is left, neither the entry nor words.
func TestIntegration_CheckAfterADeleteStoresNothing(t *testing.T) {
	s, ctx := testStore(t)
	e := storeEntryOf(t, s, ctx, testOwner, strings.Repeat("e5", 32))
	snapshot, found, err := s.GetEntry(ctx, testOwner, e.ID)
	if err != nil || !found {
		t.Fatalf("read entry: found %v, %v", found, err)
	}
	if err := service.NewDeleter(s).Delete(ctx, testOwner, e.ID); err != nil {
		t.Fatal(err)
	}

	words := reading("check after the delete", "14,2")
	stopping, cancel := context.WithCancel(ctx)
	defer cancel()
	v := service.NewVerifier(cancelAfterCheck{Store: s, cancel: cancel}, nil)
	now := time.Date(2026, 12, 17, 12, 0, 0, 0, time.UTC)
	if err := v.Save(stopping, snapshot, core.Verify(snapshot, words, now), &words); err == nil {
		t.Error("check of a deleted entry reported as stored")
	}
	n, err := s.CountUserData(ctx, testOwner)
	if err != nil {
		t.Fatal(err)
	}
	if n.Entries != 0 || n.OCR != 0 || n.Chunks != 0 || n.Files != 0 {
		t.Errorf("left after the delete: %+v", n)
	}
}

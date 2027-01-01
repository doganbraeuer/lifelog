package store

// Integration tests for the processing status and review (docs/API.md,
// section 2, proposal of 2026-12-02). Only run with LIFELOG_MONGO_TEST=1
// (see integration_test.go), in the database of their own; only these:
//
//	LIFELOG_MONGO_TEST=1 go test ./internal/store/ -run IntegrationBackground -v
//
// They create no search index. All data is synthetic.

import (
	"context"
	"reflect"
	"slices"
	"testing"
	"time"

	"go.mongodb.org/mongo-driver/v2/bson"

	"lifelog/backend/internal/core"
)

// saveWithStatus stores an entry of userID with the given status: ready
// with values, or processing/failed without (as accepted in the
// background). hash determines file.sha256.
func saveWithStatus(t *testing.T, s *Store, ctx context.Context, userID, hash string, status core.EntryStatus, importMinute int) core.Entry {
	t.Helper()
	e := testEntry(NewID(), NewID(), hash)
	e.ImportedAt = time.Date(2026, 12, 3, 9, importMinute, 0, 0, time.UTC)
	e.Status = status
	if status != core.EntryReady {
		e.Type, e.DocumentDate, e.Issuer, e.FullText = "", nil, nil, ""
		e.Facts = []core.Fact{}
		e.Verification = core.Unchecked(core.ReasonNotRun)
	}
	if status == core.EntryFailed {
		e.Error = &core.EntryErrorExtractionFailed
	}
	if err := s.SaveEntry(ctx, userID, e); err != nil {
		t.Fatal(err)
	}
	e.UserID = userID
	return e
}

func summaryIDs(list []core.EntrySummary) []string {
	ids := make([]string, 0, len(list))
	for _, s := range list {
		ids = append(ids, s.ID)
	}
	slices.Sort(ids)
	return ids
}

// The timeline filter: without status=all only ready entries, including an
// old entry without status; with all everything. Every list only the
// user's own.
func TestIntegrationBackground_ListSummariesByStatus(t *testing.T) {
	s, ctx := testStore(t)
	ready := saveWithStatus(t, s, ctx, userA, "h-ready", core.EntryReady, 1)
	processing := saveWithStatus(t, s, ctx, userA, "h-processing", core.EntryProcessing, 2)
	failed := saveWithStatus(t, s, ctx, userA, "h-failed", core.EntryFailed, 3)
	saveWithStatus(t, s, ctx, userB, "h-b", core.EntryProcessing, 4)

	// An entry stored before 2026-12-02: no status field at all.
	old := testEntry(NewID(), NewID(), "h-old")
	if err := s.SaveEntry(ctx, userA, old); err != nil {
		t.Fatal(err)
	}
	oid, _ := bson.ObjectIDFromHex(old.ID)
	if _, err := s.entries.UpdateByID(ctx, oid, bson.D{{Key: "$unset", Value: bson.D{{Key: "status", Value: ""}}}}); err != nil {
		t.Fatal(err)
	}

	readyList, err := s.ListSummaries(ctx, userA, "health", core.ListReady)
	if err != nil {
		t.Fatal(err)
	}
	want := []string{ready.ID, old.ID}
	slices.Sort(want)
	if got := summaryIDs(readyList); !slices.Equal(got, want) {
		t.Errorf("ready: %v, want %v", got, want)
	}

	all, err := s.ListSummaries(ctx, userA, "health", core.ListAll)
	if err != nil {
		t.Fatal(err)
	}
	want = []string{ready.ID, old.ID, processing.ID, failed.ID}
	slices.Sort(want)
	if got := summaryIDs(all); !slices.Equal(got, want) {
		t.Errorf("all: %v, want %v", got, want)
	}
	for _, sum := range all {
		switch sum.ID {
		case old.ID:
			if sum.Status != core.EntryReady {
				t.Errorf("old entry: status %q, want ready", sum.Status)
			}
		case processing.ID:
			if sum.Status != core.EntryProcessing || sum.Type != "" || sum.NeedsReview || sum.FileName != "befund.pdf" {
				t.Errorf("processing: %+v", sum)
			}
		case failed.ID:
			if sum.Status != core.EntryFailed || sum.Error == nil || *sum.Error != core.EntryErrorExtractionFailed {
				t.Errorf("failed: %+v", sum)
			}
		}
	}
}

// The projection of the short form really delivers what needsReview needs
// (verification.fields.status, nameRowRule, file.mimeType), and type null
// arrives as no type.
func TestIntegrationBackground_ShortFormNeedsReview(t *testing.T) {
	s, ctx := testStore(t)

	pdf := testEntry(NewID(), NewID(), "h-pdf")
	pdf.Status = core.EntryReady
	pdf.Verification = core.Verification{Status: core.VerificationChecked, Source: core.SourcePDFText, Confirmed: 1, Total: 1,
		Fields: []core.FieldCheck{{Field: "facts.f1", Status: core.FieldConfirmed, Locations: []core.Location{{Page: 1}}}}}
	if err := s.SaveEntry(ctx, userA, pdf); err != nil {
		t.Fatal(err)
	}
	safe := testEntry(NewID(), NewID(), "h-safe")
	safe.Status = core.EntryReady
	safe.Verification = pdf.Verification
	safe.Verification.NameRowRule = true
	if err := s.SaveEntry(ctx, userA, safe); err != nil {
		t.Fatal(err)
	}
	unconfirmed := testEntry(NewID(), NewID(), "h-unconfirmed")
	unconfirmed.Status = core.EntryReady
	unconfirmed.Verification = safe.Verification
	unconfirmed.Verification.Fields = []core.FieldCheck{{Field: "facts.f1", Status: core.FieldUnconfirmed, Locations: []core.Location{}}}
	if err := s.SaveEntry(ctx, userA, unconfirmed); err != nil {
		t.Fatal(err)
	}
	processing := saveWithStatus(t, s, ctx, userA, "h-processing", core.EntryProcessing, 5)

	list, err := s.ListSummaries(ctx, userA, "health", core.ListAll)
	if err != nil {
		t.Fatal(err)
	}
	want := map[string]bool{pdf.ID: true, safe.ID: false, unconfirmed.ID: true, processing.ID: false}
	for _, sum := range list {
		if sum.NeedsReview != want[sum.ID] {
			t.Errorf("%s: needsReview %v, want %v", sum.ID, sum.NeedsReview, want[sum.ID])
		}
		if sum.ID == processing.ID && sum.Type != "" {
			t.Errorf("processing: type %q, want none", sum.Type)
		}
		if sum.ID == safe.ID && (sum.Type != "lab_report" || sum.FileName != "befund.pdf") {
			t.Errorf("ready: %+v", sum)
		}
	}

	// The full entry says the same.
	got, found, err := s.GetEntry(ctx, userA, processing.ID)
	if err != nil || !found || got.Type != "" || got.Status != core.EntryProcessing {
		t.Errorf("GetEntry(processing) = %+v, %v, %v", got, found, err)
	}
	if got, _, _ := s.GetEntry(ctx, userA, safe.ID); core.NeedsReview(got) || !got.Verification.NameRowRule {
		t.Errorf("GetEntry(safe): nameRowRule %v, needsReview %v", got.Verification.NameRowRule, core.NeedsReview(got))
	}
}

// Sources of an answer only from ready entries: SummariesByIDs leaves out
// processing and failed entries even if their chunks were found.
func TestIntegrationBackground_SummariesByIDsOnlyReady(t *testing.T) {
	s, ctx := testStore(t)
	ready := saveWithStatus(t, s, ctx, userA, "h-ready", core.EntryReady, 1)
	processing := saveWithStatus(t, s, ctx, userA, "h-processing", core.EntryProcessing, 2)
	failed := saveWithStatus(t, s, ctx, userA, "h-failed", core.EntryFailed, 3)

	m, err := s.SummariesByIDs(ctx, userA, []string{ready.ID, processing.ID, failed.ID})
	if err != nil {
		t.Fatal(err)
	}
	if _, ok := m[ready.ID]; !ok || len(m) != 1 {
		t.Errorf("SummariesByIDs = %v, want only the ready entry", m)
	}
}

// The duplicate check finds an entry in every status and names it.
func TestIntegrationBackground_EntryByHashNamesStatus(t *testing.T) {
	s, ctx := testStore(t)
	for _, status := range []core.EntryStatus{core.EntryReady, core.EntryProcessing, core.EntryFailed} {
		e := saveWithStatus(t, s, ctx, userA, "h-"+string(status), status, 1)
		id, got, found, err := s.EntryByHash(ctx, userA, e.File.Sha256)
		if err != nil || !found || id != e.ID || got != status {
			t.Errorf("%s: EntryByHash = %q, %q, %v, %v", status, id, got, found, err)
		}
		if _, _, found, _ := s.EntryByHash(ctx, userB, e.File.Sha256); found {
			t.Errorf("%s: found for another user", status)
		}
	}
}

// The index of the worker's queue exists.
func TestIntegrationBackground_StatusQueuedIndex(t *testing.T) {
	s, ctx := testStore(t)
	specs, err := s.entries.Indexes().ListSpecifications(ctx)
	if err != nil {
		t.Fatal(err)
	}
	for _, spec := range specs {
		if spec.Name == "status_queued" {
			return
		}
	}
	t.Error("index status_queued missing")
}

// The claim takes the oldest processing entry of all users (by queuedAt),
// reserves it, and does not hand it out again while it is locked; after the
// lock it is the same entry with attempts 2. Ready and failed entries are
// never claimed.
func TestIntegrationBackground_ClaimOrderAndLock(t *testing.T) {
	s, ctx := testStore(t)
	saveWithStatus(t, s, ctx, userA, "h-ready", core.EntryReady, 0)
	saveWithStatus(t, s, ctx, userA, "h-failed", core.EntryFailed, 0)
	second := saveWithStatus(t, s, ctx, userA, "h-second", core.EntryProcessing, 20)
	first := saveWithStatus(t, s, ctx, userB, "h-first", core.EntryProcessing, 10)

	now := time.Date(2026, 12, 3, 10, 0, 0, 0, time.UTC)
	e, attempts, found, err := s.ClaimNextEntry(ctx, now, now.Add(5*time.Minute))
	if err != nil || !found || e.ID != first.ID || attempts != 1 || e.UserID != userB {
		t.Fatalf("first claim = %s (owner %s), %d, %v, %v; want %s of B, 1", e.ID, e.UserID, attempts, found, err, first.ID)
	}
	if e.Status != core.EntryProcessing || e.File.ID != first.File.ID {
		t.Errorf("claimed entry: %+v", e)
	}
	e, _, found, err = s.ClaimNextEntry(ctx, now.Add(time.Minute), now.Add(6*time.Minute))
	if err != nil || !found || e.ID != second.ID {
		t.Fatalf("second claim = %s, %v, %v; want %s (the first is locked)", e.ID, found, err, second.ID)
	}
	if _, _, found, err := s.ClaimNextEntry(ctx, now.Add(2*time.Minute), now.Add(7*time.Minute)); err != nil || found {
		t.Fatalf("claim while both are locked: found %v, %v", found, err)
	}

	e, attempts, found, err = s.ClaimNextEntry(ctx, now.Add(5*time.Minute+time.Second), now.Add(11*time.Minute))
	if err != nil || !found || e.ID != first.ID || attempts != 2 {
		t.Fatalf("claim after the lock = %s, %d, %v, %v; want %s with attempts 2", e.ID, attempts, found, err, first.ID)
	}
}

// CompleteEntry stores the read values and sets ready, only for a
// processing entry of the user; it removes error and lock.
func TestIntegrationBackground_CompleteEntry(t *testing.T) {
	s, ctx := testStore(t)
	p := saveWithStatus(t, s, ctx, userA, "h-p", core.EntryProcessing, 1)
	now := time.Date(2026, 12, 3, 10, 0, 0, 0, time.UTC)
	if _, _, found, err := s.ClaimNextEntry(ctx, now, now.Add(5*time.Minute)); err != nil || !found {
		t.Fatalf("claim: %v, %v", found, err)
	}

	read := testEntry(p.ID, p.File.ID, p.File.Sha256)
	read.Status = core.EntryReady
	if found, err := s.CompleteEntry(ctx, userB, read); err != nil || found {
		t.Errorf("as another user: found %v, %v", found, err)
	}
	if found, err := s.CompleteEntry(ctx, userA, read); err != nil || !found {
		t.Fatalf("CompleteEntry: found %v, %v", found, err)
	}
	got, _, err := s.GetEntry(ctx, userA, p.ID)
	if err != nil || got.Status != core.EntryReady || got.Type != "lab_report" || got.FullText != read.FullText ||
		len(got.Facts) != 1 || got.Verification.Status != core.VerificationChecked || !got.ImportedAt.Equal(p.ImportedAt) {
		t.Errorf("after CompleteEntry: %+v, %v", got, err)
	}
	// Like every write of the values, it raises the revision.
	if got.Revision != 1 {
		t.Errorf("revision after CompleteEntry %d, want 1", got.Revision)
	}
	var raw bson.M
	oid, _ := bson.ObjectIDFromHex(p.ID)
	if err := s.entries.FindOne(ctx, bson.D{{Key: "_id", Value: oid}}).Decode(&raw); err != nil {
		t.Fatal(err)
	}
	for _, field := range []string{"lockedUntil", "error"} {
		if _, ok := raw[field]; ok {
			t.Errorf("%s still stored", field)
		}
	}
	// Not processing anymore: nothing changes.
	if found, err := s.CompleteEntry(ctx, userA, read); err != nil || found {
		t.Errorf("ready entry: found %v, %v", found, err)
	}
	// Deleted: found false.
	gone := saveWithStatus(t, s, ctx, userA, "h-gone", core.EntryProcessing, 2)
	if _, err := s.DeleteEntry(ctx, userA, gone.ID); err != nil {
		t.Fatal(err)
	}
	read.ID = gone.ID
	if found, err := s.CompleteEntry(ctx, userA, read); err != nil || found {
		t.Errorf("deleted entry: found %v, %v", found, err)
	}
}

// FailEntry and RetryEntry: failed with the error and no lock, then back
// into the queue at its end with attempts 0; each only from the right
// status and for the owner.
func TestIntegrationBackground_FailAndRetry(t *testing.T) {
	s, ctx := testStore(t)
	p := saveWithStatus(t, s, ctx, userA, "h-p", core.EntryProcessing, 1)
	now := time.Date(2026, 12, 3, 10, 0, 0, 0, time.UTC)
	if _, _, found, err := s.ClaimNextEntry(ctx, now, now.Add(5*time.Minute)); err != nil || !found {
		t.Fatalf("claim: %v, %v", found, err)
	}
	if found, err := s.RetryEntry(ctx, userA, p.ID, now); err != nil || found {
		t.Errorf("retry of a processing entry: found %v, %v", found, err)
	}
	if found, err := s.FailEntry(ctx, userB, p.ID, core.EntryErrorUnreadable); err != nil || found {
		t.Errorf("fail as another user: found %v, %v", found, err)
	}
	if found, err := s.FailEntry(ctx, userA, p.ID, core.EntryErrorUnreadable); err != nil || !found {
		t.Fatalf("FailEntry: found %v, %v", found, err)
	}
	got, _, _ := s.GetEntry(ctx, userA, p.ID)
	if got.Status != core.EntryFailed || got.Error == nil || *got.Error != core.EntryErrorUnreadable {
		t.Errorf("after FailEntry: status %q, error %+v", got.Status, got.Error)
	}
	if found, err := s.FailEntry(ctx, userA, p.ID, core.EntryErrorInternal); err != nil || found {
		t.Errorf("fail of a failed entry: found %v, %v", found, err)
	}

	later := now.Add(time.Hour)
	if found, err := s.RetryEntry(ctx, userB, p.ID, later); err != nil || found {
		t.Errorf("retry as another user: found %v, %v", found, err)
	}
	if found, err := s.RetryEntry(ctx, userA, p.ID, later); err != nil || !found {
		t.Fatalf("RetryEntry: found %v, %v", found, err)
	}
	var raw struct {
		Status      string     `bson:"status"`
		Attempts    int        `bson:"attempts"`
		QueuedAt    time.Time  `bson:"queuedAt"`
		LockedUntil *time.Time `bson:"lockedUntil"`
		Error       any        `bson:"error"`
	}
	oid, _ := bson.ObjectIDFromHex(p.ID)
	if err := s.entries.FindOne(ctx, bson.D{{Key: "_id", Value: oid}}).Decode(&raw); err != nil {
		t.Fatal(err)
	}
	if raw.Status != "processing" || raw.Attempts != 0 || !raw.QueuedAt.Equal(later) || raw.LockedUntil != nil || raw.Error != nil {
		t.Errorf("after RetryEntry: %+v", raw)
	}
	// Claimable again at once, with attempts 1.
	e, attempts, found, err := s.ClaimNextEntry(ctx, later, later.Add(5*time.Minute))
	if err != nil || !found || e.ID != p.ID || attempts != 1 {
		t.Errorf("claim after retry = %s, %d, %v, %v", e.ID, attempts, found, err)
	}
}

// MarkReviewed sets reviewedAt once, only on the user's ready entry (also
// an old entry without status).
func TestIntegrationBackground_MarkReviewed(t *testing.T) {
	s, ctx := testStore(t)
	ready := saveWithStatus(t, s, ctx, userA, "h-ready", core.EntryReady, 1)
	processing := saveWithStatus(t, s, ctx, userA, "h-processing", core.EntryProcessing, 2)
	first := time.Date(2026, 12, 3, 10, 0, 0, 0, time.UTC)

	if _, found, err := s.MarkReviewed(ctx, userB, ready.ID, first); err != nil || found {
		t.Errorf("as another user: found %v, %v", found, err)
	}
	if _, found, err := s.MarkReviewed(ctx, userA, processing.ID, first); err != nil || found {
		t.Errorf("processing: found %v, %v", found, err)
	}
	if _, found, err := s.MarkReviewed(ctx, userA, ready.ID, first); err != nil || !found {
		t.Fatalf("MarkReviewed: found %v, %v", found, err)
	}
	if _, found, err := s.MarkReviewed(ctx, userA, ready.ID, first.Add(time.Hour)); err != nil || found {
		t.Errorf("second time: found %v, %v", found, err)
	}
	got, _, err := s.GetEntry(ctx, userA, ready.ID)
	if err != nil || got.ReviewedAt == nil || !got.ReviewedAt.Equal(first) || core.NeedsReview(got) {
		t.Errorf("reviewedAt = %v, needsReview %v, %v; want the first time", got.ReviewedAt, core.NeedsReview(got), err)
	}
	list, err := s.ListSummaries(ctx, userA, "health", core.ListReady)
	if err != nil || len(list) != 1 || list[0].ReviewedAt == nil || list[0].NeedsReview {
		t.Errorf("short form after the review: %+v, %v", list, err)
	}

	// An old entry without status counts as ready.
	old := testEntry(NewID(), NewID(), "h-old")
	if err := s.SaveEntry(ctx, userA, old); err != nil {
		t.Fatal(err)
	}
	oid, _ := bson.ObjectIDFromHex(old.ID)
	if _, err := s.entries.UpdateByID(ctx, oid, bson.D{{Key: "$unset", Value: bson.D{{Key: "status", Value: ""}}}}); err != nil {
		t.Fatal(err)
	}
	if _, found, err := s.MarkReviewed(ctx, userA, old.ID, first); err != nil || !found {
		t.Errorf("old entry: found %v, %v", found, err)
	}
}

// PostponeEntry (model waits): the entry stays processing, nobody claims
// it before the pause is over, attempts go back to 0 and modelWaits up by
// one; another user cannot postpone it, and a retry clears modelWaits.
func TestIntegrationBackground_PostponeEntry(t *testing.T) {
	s, ctx := testStore(t)
	p := saveWithStatus(t, s, ctx, userA, "h-w", core.EntryProcessing, 1)
	now := time.Date(2026, 12, 3, 10, 0, 0, 0, time.UTC)
	if _, _, found, err := s.ClaimNextEntry(ctx, now, now.Add(5*time.Minute)); err != nil || !found {
		t.Fatalf("claim: %v, %v", found, err)
	}
	if found, err := s.PostponeEntry(ctx, userB, p.ID, now.Add(2*time.Minute)); err != nil || found {
		t.Errorf("postpone as another user: found %v, %v", found, err)
	}
	if found, err := s.PostponeEntry(ctx, userA, p.ID, now.Add(2*time.Minute)); err != nil || !found {
		t.Fatalf("PostponeEntry: found %v, %v", found, err)
	}
	got, _, _ := s.GetEntry(ctx, userA, p.ID)
	if got.Status != core.EntryProcessing || got.Error != nil || got.ModelWaits != 1 {
		t.Errorf("after PostponeEntry: status %q, error %+v, waits %d", got.Status, got.Error, got.ModelWaits)
	}
	if _, _, found, err := s.ClaimNextEntry(ctx, now.Add(time.Minute), now.Add(6*time.Minute)); err != nil || found {
		t.Errorf("claimed before the pause was over: %v, %v", found, err)
	}
	e, attempts, found, err := s.ClaimNextEntry(ctx, now.Add(3*time.Minute), now.Add(8*time.Minute))
	if err != nil || !found || e.ID != p.ID || attempts != 1 || e.ModelWaits != 1 {
		t.Fatalf("claim after the pause = %s, attempts %d, waits %d, %v, %v", e.ID, attempts, e.ModelWaits, found, err)
	}
	if found, err := s.FailEntry(ctx, userA, p.ID, core.EntryErrorModelUnavailable); err != nil || !found {
		t.Fatalf("FailEntry: %v, %v", found, err)
	}
	if found, err := s.RetryEntry(ctx, userA, p.ID, now.Add(time.Hour)); err != nil || !found {
		t.Fatalf("RetryEntry: %v, %v", found, err)
	}
	if got, _, _ := s.GetEntry(ctx, userA, p.ID); got.ModelWaits != 0 {
		t.Errorf("after RetryEntry: waits %d, want 0", got.ModelWaits)
	}
}

// Reading a ready entry again: RereadEntry keeps the old reading and shows the
// processing form, RestoreEntry gives it back with the error, and ReplaceReading
// replaces the entry, its chunks and its words together or not at all.
func TestIntegrationBackground_Reread(t *testing.T) {
	s, ctx := testStore(t)
	e := saveWithStatus(t, s, ctx, userA, "h-r", core.EntryReady, 1)
	oid := mustOID(t, e.ID)
	chunk := func(text string) []core.Chunk {
		return []core.Chunk{{EntryID: e.ID, Module: "health", Position: 1, Text: text, Embedding: unitVector(0)}}
	}
	oldWords, newWords := reading("old", "14,2"), reading("new", "11,2")
	if err := s.SaveChunks(ctx, userA, chunk("old")); err != nil {
		t.Fatal(err)
	}
	if err := s.SaveOCR(ctx, userA, e.ID, oldWords); err != nil {
		t.Fatal(err)
	}
	get := func() core.Entry {
		t.Helper()
		got, found, err := s.GetEntry(ctx, userA, e.ID)
		if err != nil || !found {
			t.Fatalf("GetEntry: %v, %v", found, err)
		}
		return got
	}
	// parts returns the texts of the chunks and the engine of the words.
	parts := func() (texts []string, engine string) {
		t.Helper()
		cur, err := s.chunks.Find(ctx, bson.D{{Key: "entryId", Value: oid}})
		if err != nil {
			t.Fatal(err)
		}
		var docs []chunkDoc
		if err := cur.All(ctx, &docs); err != nil {
			t.Fatal(err)
		}
		for _, d := range docs {
			texts = append(texts, d.Text)
		}
		w, _, err := s.GetOCR(ctx, userA, e.ID)
		if err != nil {
			t.Fatal(err)
		}
		return texts, w.Engine
	}
	wantParts := func(when, text, engine string) {
		t.Helper()
		if texts, w := parts(); !slices.Equal(texts, []string{text}) || w != engine {
			t.Errorf("%s: chunks %q, words %q; want only %q and %q", when, texts, w, text, engine)
		}
	}
	reread := func() {
		t.Helper()
		if found, err := s.RereadEntry(ctx, userA, e.ID, get().Revision, time.Date(2026, 12, 3, 11, 0, 0, 0, time.UTC)); err != nil || !found {
			t.Fatalf("RereadEntry: %v, %v", found, err)
		}
	}
	reviewed := time.Date(2026, 12, 3, 10, 0, 0, 0, time.UTC)
	if _, found, err := s.MarkReviewed(ctx, userA, e.ID, reviewed); err != nil || !found {
		t.Fatalf("MarkReviewed: %v, %v", found, err)
	}
	before := get()

	// Only the owner, only at the revision seen.
	now := time.Date(2026, 12, 3, 11, 0, 0, 0, time.UTC)
	if found, err := s.RereadEntry(ctx, userB, e.ID, before.Revision, now); err != nil || found {
		t.Errorf("as another user: found %v, %v", found, err)
	}
	if found, err := s.RereadEntry(ctx, userA, e.ID, before.Revision+1, now); err != nil || found {
		t.Errorf("another revision: found %v, %v", found, err)
	}
	reread()
	if found, err := s.RereadEntry(ctx, userA, e.ID, before.Revision+1, now); err != nil || found {
		t.Errorf("a second time: found %v, %v", found, err)
	}

	// While it is read: the processing form everywhere, no source of a question,
	// no correction, and the worker knows that it is read again.
	if got := get(); got.Status != core.EntryProcessing || got.Type != "" || len(got.Facts) != 0 || got.FullText != "" ||
		got.ReviewedAt != nil || got.Revision != before.Revision+1 {
		t.Errorf("while it is read: %+v", got)
	}
	all, err := s.ListSummaries(ctx, userA, "health", core.ListAll)
	if err != nil || len(all) != 1 || all[0].Status != core.EntryProcessing || all[0].Type != "" || all[0].Issuer != nil || all[0].DocumentDate != nil {
		t.Errorf("short form while it is read: %+v, %v", all, err)
	}
	if sources, err := s.SummariesByIDs(ctx, userA, []string{e.ID}); err != nil || len(sources) != 0 {
		t.Errorf("source of a question while it is read: %v, %v", sources, err)
	}
	if series, err := s.SeriesEntries(ctx, userA, "health"); err != nil || len(series) != 0 {
		t.Errorf("values over time while it is read: %v, %v", series, err)
	}
	if _, found, err := s.SaveCorrection(ctx, userA, before); err != nil || found {
		t.Errorf("correction computed before: found %v, %v", found, err)
	}
	claimed, _, found, err := s.ClaimNextEntry(ctx, now, now.Add(5*time.Minute))
	if err != nil || !found || claimed.ID != e.ID || !claimed.Rereading || claimed.File != e.File {
		t.Errorf("claim: %+v, %v, %v", claimed, found, err)
	}
	wantParts("while it is read", "old", "old")

	// The new reading failed: ready as before, with the error.
	if found, err := s.RestoreEntry(ctx, userB, e.ID, core.EntryErrorUnreadable); err != nil || found {
		t.Errorf("restore as another user: found %v, %v", found, err)
	}
	if found, err := s.RestoreEntry(ctx, userA, e.ID, core.EntryErrorUnreadable); err != nil || !found {
		t.Fatalf("RestoreEntry: %v, %v", found, err)
	}
	got := get()
	if got.Error == nil || *got.Error != core.EntryErrorUnreadable {
		t.Errorf("error = %+v", got.Error)
	}
	want := before
	want.Error, want.Revision = got.Error, got.Revision
	if !reflect.DeepEqual(got, want) {
		t.Errorf("after RestoreEntry\n%+v\nwant\n%+v", got, want)
	}
	wantParts("after RestoreEntry", "old", "old")
	if found, err := s.RestoreEntry(ctx, userA, e.ID, core.EntryErrorInternal); err != nil || found {
		t.Errorf("restore of a ready entry: found %v, %v", found, err)
	}

	// An error in the last of the three writes: words of someone else with this
	// _id make it fail. Nothing of the first two stays.
	reread()
	if got := get(); got.Error != nil {
		t.Errorf("error %+v while it is read again", got.Error)
	}
	if err := s.DeleteOCR(ctx, userA, e.ID); err != nil {
		t.Fatal(err)
	}
	if err := s.SaveOCR(ctx, userB, e.ID, oldWords); err != nil {
		t.Fatal(err)
	}
	next := testEntry(e.ID, e.File.ID, e.File.Sha256)
	next.Type, next.FullText = "doctor_letter", "new"
	next.Reading = &core.Reading{Model: "model-2", Instruction: "0123456789ab", At: now}
	if found, err := s.ReplaceReading(ctx, userA, next, chunk("new"), &newWords); err == nil {
		t.Errorf("no error although the words could not be stored, found %v", found)
	}
	if texts, _ := parts(); !slices.Equal(texts, []string{"old"}) {
		t.Errorf("chunks after the error: %q, want the old one", texts)
	}
	if got := get(); got.Status != core.EntryProcessing || !got.Rereading {
		t.Errorf("after the error: %+v, want still being read", got)
	}
	if err := s.DeleteOCR(ctx, userB, e.ID); err != nil {
		t.Fatal(err)
	}
	if err := s.SaveOCR(ctx, userA, e.ID, oldWords); err != nil {
		t.Fatal(err)
	}

	// Complete: everything new, nobody has reviewed it.
	if found, err := s.ReplaceReading(ctx, userB, next, chunk("new"), &newWords); err != nil || found {
		t.Errorf("replace as another user: found %v, %v", found, err)
	}
	wantParts("before it is complete", "old", "old")
	if found, err := s.ReplaceReading(ctx, userA, next, chunk("new"), &newWords); err != nil || !found {
		t.Fatalf("ReplaceReading: %v, %v", found, err)
	}
	wantParts("complete", "new", "new")
	got = get()
	if got.Status != core.EntryReady || got.Rereading || got.Type != "doctor_letter" || got.FullText != "new" || got.ReviewedAt != nil ||
		got.Error != nil || !got.ImportedAt.Equal(e.ImportedAt) || got.File != e.File || !reflect.DeepEqual(got.Reading, next.Reading) {
		t.Errorf("complete: %+v", got)
	}
	// Not read again: nothing changes. Without words, the old ones go.
	if found, err := s.ReplaceReading(ctx, userA, next, chunk("other"), nil); err != nil || found {
		t.Errorf("replace of a ready entry: found %v, %v", found, err)
	}
	wantParts("still complete", "new", "new")
	reread()
	if found, err := s.ReplaceReading(ctx, userA, next, chunk("text"), nil); err != nil || !found {
		t.Fatalf("ReplaceReading without words: %v, %v", found, err)
	}
	wantParts("without words", "text", "")

	// Deleted in the meantime: nothing is stored.
	reread()
	for _, err := range []error{s.DeleteChunks(ctx, userA, e.ID), s.DeleteOCR(ctx, userA, e.ID)} {
		if err != nil {
			t.Fatal(err)
		}
	}
	if _, err := s.DeleteEntry(ctx, userA, e.ID); err != nil {
		t.Fatal(err)
	}
	if found, err := s.ReplaceReading(ctx, userA, next, chunk("new"), &newWords); err != nil || found {
		t.Errorf("deleted entry: found %v, %v", found, err)
	}
	if texts, words := parts(); len(texts) != 0 || words != "" {
		t.Errorf("deleted entry: chunks %q, words %q stored", texts, words)
	}
}

// A check is stored only on a ready entry, also on one without a status (stored
// before 2026-12-02). While an entry is read again, its check, the comparison of
// the two models and its words stay, so RestoreEntry gives them back.
func TestIntegrationBackground_SaveCheckWhileReadAgain(t *testing.T) {
	s, ctx := testStore(t)
	e := saveWithStatus(t, s, ctx, userA, "h-c", core.EntryReady, 1)
	if _, err := s.entries.UpdateByID(ctx, mustOID(t, e.ID), bson.D{{Key: "$unset", Value: bson.D{{Key: "status", Value: ""}}}}); err != nil {
		t.Fatal(err)
	}
	get := func() core.Entry {
		t.Helper()
		got, found, err := s.GetEntry(ctx, userA, e.ID)
		if err != nil || !found {
			t.Fatalf("GetEntry: %v, %v", found, err)
		}
		return got
	}
	checked := sampleVerification()
	checked.CrossCheck = &core.CrossCheck{Model: "second-model", Agreed: []string{"facts.f1"}}
	oldWords, newWords := reading("old", "14,2"), reading("new", "11,2")
	if found, err := s.SaveCheck(ctx, userA, e.ID, 0, checked, &oldWords); err != nil || !found {
		t.Fatalf("SaveCheck without a status: %v, %v", found, err)
	}
	before := get()
	if !reflect.DeepEqual(before.Verification, checked) {
		t.Fatalf("verification\n%+v\nwant\n%+v", before.Verification, checked)
	}

	now := time.Date(2026, 12, 3, 11, 0, 0, 0, time.UTC)
	if found, err := s.RereadEntry(ctx, userA, e.ID, before.Revision, now); err != nil || !found {
		t.Fatalf("RereadEntry: %v, %v", found, err)
	}
	// The check of an entry without values, at the revision it has now, and a
	// check that began before it was read again.
	empty := core.Verification{Status: core.VerificationChecked, Source: core.SourceOCR, Engine: "new", CheckedAt: &now, Fields: []core.FieldCheck{}}
	for _, words := range []*core.OCRResult{&newWords, nil} {
		for _, revision := range []int{get().Revision, before.Revision} {
			if found, err := s.SaveCheck(ctx, userA, e.ID, revision, empty, words); err != nil || found {
				t.Errorf("while it is read again, revision %d, with words %v: found %v, %v", revision, words != nil, found, err)
			}
		}
	}

	if found, err := s.RestoreEntry(ctx, userA, e.ID, core.EntryErrorUnreadable); err != nil || !found {
		t.Fatalf("RestoreEntry: %v, %v", found, err)
	}
	got, want := get(), before
	want.Error, want.Revision = &core.EntryErrorUnreadable, before.Revision+1 // raised only by RereadEntry
	if !reflect.DeepEqual(got, want) {
		t.Errorf("after RestoreEntry\n%+v\nwant\n%+v", got, want)
	}
	if w, _, err := s.GetOCR(ctx, userA, e.ID); err != nil || !reflect.DeepEqual(w, oldWords) {
		t.Errorf("words after RestoreEntry: %q, %v; want the old ones", w.Engine, err)
	}
}

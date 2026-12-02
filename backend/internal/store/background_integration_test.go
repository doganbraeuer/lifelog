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

package store

// Integration test for the values over time (docs/API.md 3.32). Only runs
// with LIFELOG_MONGO_TEST=1 (see integration_test.go):
//
//	LIFELOG_MONGO_TEST=1 go test ./internal/store/ -run IntegrationSeries -v
//
// All data is synthetic.

import (
	"slices"
	"testing"

	"lifelog/backend/internal/core"
)

// SeriesEntries: only the user's own ready entries of the module, with
// facts and verification, without the full text.
func TestIntegrationSeries_SeriesEntries(t *testing.T) {
	s, ctx := testStore(t)
	ready := saveWithStatus(t, s, ctx, userA, "s-ready", core.EntryReady, 1)
	saveWithStatus(t, s, ctx, userA, "s-processing", core.EntryProcessing, 2)
	saveWithStatus(t, s, ctx, userA, "s-failed", core.EntryFailed, 3)
	saveWithStatus(t, s, ctx, userB, "s-b", core.EntryReady, 4)

	list, err := s.SeriesEntries(ctx, userA, "health")
	if err != nil {
		t.Fatal(err)
	}
	var ids []string
	for _, e := range list {
		ids = append(ids, e.ID)
	}
	if !slices.Equal(ids, []string{ready.ID}) {
		t.Fatalf("entries %v, want only A's ready entry %s", ids, ready.ID)
	}
	e := list[0]
	if e.FullText != "" {
		t.Error("the full text is not needed and must not be read")
	}
	if len(e.Facts) != 1 || e.Facts[0].Value != "14,2" || len(e.Verification.Fields) == 0 ||
		e.DocumentDate == nil || e.Issuer == nil {
		t.Errorf("entry incomplete: %+v", e)
	}
	if other, err := s.SeriesEntries(ctx, userA, "sport"); err != nil || len(other) != 0 {
		t.Errorf("other module: %v, %v", other, err)
	}
}

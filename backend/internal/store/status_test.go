package store

import (
	"reflect"
	"slices"
	"strings"
	"testing"
	"time"

	"go.mongodb.org/mongo-driver/v2/bson"

	"lifelog/backend/internal/core"
)

// processingEntry is an entry as accepted with mode=background (docs/API.md
// 3.1): nothing read yet.
func processingEntry() core.Entry {
	e := sampleEntry()
	e.Type, e.DocumentDate, e.Issuer, e.FullText = "", nil, nil, ""
	e.Facts, e.Corrections = []core.Fact{}, []core.Correction{}
	e.Verification = core.Unchecked(core.ReasonNotRun)
	e.Status = core.EntryProcessing
	return e
}

func marshalEntry(t *testing.T, e core.Entry) bson.Raw {
	t.Helper()
	doc, err := toEntryDoc(e)
	if err != nil {
		t.Fatal(err)
	}
	raw, err := bson.Marshal(doc)
	if err != nil {
		t.Fatal(err)
	}
	return raw
}

// A processing entry has type null (like date and issuer), its status, and
// queuedAt = importedAt for the worker's queue. It reads back unchanged.
func TestEntryDoc_Processing(t *testing.T) {
	e := processingEntry()
	raw := marshalEntry(t, e)

	var m bson.M
	if err := bson.Unmarshal(raw, &m); err != nil {
		t.Fatal(err)
	}
	if v, ok := m["type"]; !ok || v != nil {
		t.Errorf("type = %v (present: %v), want null", v, ok)
	}
	if m["status"] != "processing" {
		t.Errorf("status = %v, want processing", m["status"])
	}
	q, ok := m["queuedAt"].(bson.DateTime)
	if !ok || !q.Time().Equal(e.ImportedAt) {
		t.Errorf("queuedAt = %v, want importedAt %v", m["queuedAt"], e.ImportedAt)
	}
	for _, field := range []string{"error", "reviewedAt"} {
		if _, ok := m[field]; ok {
			t.Errorf("%s stored although empty", field)
		}
	}

	var read entryDoc
	if err := bson.Unmarshal(raw, &read); err != nil {
		t.Fatal(err)
	}
	if got := read.toCore(); !reflect.DeepEqual(got, e) {
		t.Errorf("after BSON:\n%+v\nwant:\n%+v", got, e)
	}
}

// A ready or failed entry has no queuedAt; error and reviewedAt survive
// BSON.
func TestEntryDoc_StatusErrorReviewedAt(t *testing.T) {
	failed := processingEntry()
	failed.Status = core.EntryFailed
	failed.Error = &core.EntryErrorModelUnavailable
	raw := marshalEntry(t, failed)
	if _, err := raw.LookupErr("queuedAt"); err == nil {
		t.Error("queuedAt stored for a failed entry")
	}
	var read entryDoc
	if err := bson.Unmarshal(raw, &read); err != nil {
		t.Fatal(err)
	}
	if got := read.toCore(); got.Status != core.EntryFailed || got.Error == nil || *got.Error != core.EntryErrorModelUnavailable {
		t.Errorf("status %q, error %+v", got.Status, got.Error)
	}

	ready := sampleEntry()
	at := time.Date(2026, 12, 3, 10, 0, 0, 0, time.FixedZone("CET", 3600))
	ready.ReviewedAt = &at
	raw = marshalEntry(t, ready)
	if _, err := raw.LookupErr("queuedAt"); err == nil {
		t.Error("queuedAt stored for a ready entry")
	}
	read = entryDoc{}
	if err := bson.Unmarshal(raw, &read); err != nil {
		t.Fatal(err)
	}
	got := read.toCore()
	if got.ReviewedAt == nil || !got.ReviewedAt.Equal(at) || got.ReviewedAt.Location() != time.UTC {
		t.Errorf("reviewedAt = %v, want %v in UTC", got.ReviewedAt, at)
	}
}

// An entry stored before 2026-12-02 has no status: it reads as ready, in
// the full entry and the short form, without migration. A new entry without
// a status set is stored as ready.
func TestEntryDoc_MissingStatusIsReady(t *testing.T) {
	old, _ := bson.Marshal(bson.D{{Key: "_id", Value: bson.NewObjectID()}, {Key: "type", Value: "lab_report"}})
	var oldDoc entryDoc
	if err := bson.Unmarshal(old, &oldDoc); err != nil {
		t.Fatal(err)
	}
	if got := oldDoc.toCore(); got.Status != core.EntryReady || got.Type != "lab_report" {
		t.Errorf("old entry: status %q, type %q", got.Status, got.Type)
	}
	var oldSummary entrySummaryDoc
	if err := bson.Unmarshal(old, &oldSummary); err != nil {
		t.Fatal(err)
	}
	s := oldSummary.toCore()
	if s.Status != core.EntryReady || s.Type != "lab_report" {
		t.Errorf("old short form: status %q, type %q", s.Status, s.Type)
	}
	// No verification either (before 2026-11-11): unchecked, so it needs a
	// review (rule 1).
	if !s.NeedsReview {
		t.Error("old short form without verification: needsReview false, want true")
	}

	e := sampleEntry()
	e.Status = ""
	if v, _ := marshalEntry(t, e).LookupErr("status"); v.StringValue() != "ready" {
		t.Errorf("stored status %v, want ready", v)
	}
}

// The short form reads fileName, status, error and reviewedAt, and computes
// needsReview from the projected verification with core.NeedsReview.
func TestEntrySummaryDoc_StatusAndNeedsReview(t *testing.T) {
	decode := func(e core.Entry) core.EntrySummary {
		t.Helper()
		var d entrySummaryDoc
		if err := bson.Unmarshal(marshalEntry(t, e), &d); err != nil {
			t.Fatal(err)
		}
		return d.toCore()
	}

	// sampleEntry: source mixed with an unconfirmed field.
	if s := decode(sampleEntry()); s.FileName != "befund.pdf" || s.Status != core.EntryReady || !s.NeedsReview || s.Error != nil {
		t.Errorf("ready entry: %+v", s)
	}
	if p := decode(processingEntry()); p.Type != "" || p.Status != core.EntryProcessing || p.NeedsReview || p.FileName != "befund.pdf" {
		t.Errorf("processing entry: %+v", p)
	}
	failed := processingEntry()
	failed.Status, failed.Error = core.EntryFailed, &core.EntryErrorUnreadable
	if f := decode(failed); f.Status != core.EntryFailed || f.Error == nil || f.Error.Code != "UNREADABLE" || f.NeedsReview {
		t.Errorf("failed entry: %+v", f)
	}

	// Digital PDF, everything confirmed: needs a review until the name row
	// rule is set (plan item F), then not.
	pdf := sampleEntry()
	pdf.Verification = core.Verification{Status: core.VerificationChecked, Source: core.SourcePDFText, Confirmed: 1, Total: 1,
		Fields: []core.FieldCheck{{Field: "facts.f1", Status: core.FieldConfirmed, Locations: []core.Location{}}}}
	if !decode(pdf).NeedsReview {
		t.Error("pdf_text without NameRowRule: needsReview false, want true")
	}
	pdf.Verification.NameRowRule = true
	if decode(pdf).NeedsReview {
		t.Error("pdf_text with NameRowRule, all confirmed: needsReview true, want false")
	}

	at := time.Date(2026, 12, 3, 10, 0, 0, 0, time.UTC)
	reviewed := sampleEntry()
	reviewed.ReviewedAt = &at
	if r := decode(reviewed); r.NeedsReview || r.ReviewedAt == nil || !r.ReviewedAt.Equal(at) {
		t.Errorf("reviewed entry: %+v", r)
	}
}

// Only the projected fields arrive from MongoDB; needsReview must come out
// right from them. The document here holds exactly the paths of
// summaryProjection, the fields list only with their status.
func TestEntrySummaryDoc_ProjectionIsEnough(t *testing.T) {
	projected, _ := bson.Marshal(bson.D{
		{Key: "_id", Value: bson.NewObjectID()},
		{Key: "module", Value: "health"},
		{Key: "type", Value: "lab_report"},
		{Key: "importedAt", Value: time.Date(2026, 11, 3, 18, 42, 7, 0, time.UTC)},
		{Key: "file", Value: bson.D{{Key: "fileName", Value: "befund.pdf"}, {Key: "mimeType", Value: core.MimePDF}}},
		{Key: "status", Value: "ready"},
		{Key: "verification", Value: bson.D{
			{Key: "status", Value: core.VerificationChecked}, {Key: "source", Value: core.SourcePDFText},
			{Key: "total", Value: 2}, {Key: "nameRowRule", Value: true},
			{Key: "fields", Value: bson.A{
				bson.D{{Key: "status", Value: core.FieldConfirmed}},
				bson.D{{Key: "status", Value: core.FieldConfirmed}},
			}},
		}},
	})
	var d entrySummaryDoc
	if err := bson.Unmarshal(projected, &d); err != nil {
		t.Fatal(err)
	}
	if s := d.toCore(); s.NeedsReview || s.FileName != "befund.pdf" {
		t.Errorf("all confirmed with NameRowRule: %+v, want needsReview false", s)
	}

	// Every field NeedsReview reads is in the projection.
	var paths []string
	for _, e := range summaryProjection {
		paths = append(paths, e.Key)
	}
	for _, want := range []string{"status", "reviewedAt", "error", "rereading", "file.fileName", "file.mimeType", "verification.status",
		"verification.source", "verification.total", "verification.nameRowRule", "verification.fields.status",
		"verification.fields.field", "verification.crossCheck"} {
		if !slices.Contains(paths, want) {
			t.Errorf("summaryProjection misses %s", want)
		}
	}
}

// A photo whose values a second model read the same: the list needs the
// field names and the cross-check, or it would show "!" while the entry
// itself does not.
func TestEntrySummaryDoc_CrossCheckInProjection(t *testing.T) {
	projected, _ := bson.Marshal(bson.D{
		{Key: "_id", Value: bson.NewObjectID()},
		{Key: "module", Value: "health"},
		{Key: "type", Value: "lab_report"},
		{Key: "importedAt", Value: time.Date(2026, 12, 12, 18, 0, 0, 0, time.UTC)},
		{Key: "file", Value: bson.D{{Key: "fileName", Value: "foto.jpg"}, {Key: "mimeType", Value: "image/jpeg"}}},
		{Key: "status", Value: "ready"},
		{Key: "verification", Value: bson.D{
			{Key: "status", Value: core.VerificationChecked}, {Key: "source", Value: core.SourceOCR},
			{Key: "total", Value: 2},
			{Key: "fields", Value: bson.A{
				bson.D{{Key: "field", Value: "documentDate"}, {Key: "status", Value: core.FieldConfirmed}},
				bson.D{{Key: "field", Value: "facts.f1"}, {Key: "status", Value: core.FieldConfirmed}},
			}},
			{Key: "crossCheck", Value: bson.D{
				{Key: "model", Value: "claude-sonnet-5-5"},
				{Key: "agreed", Value: bson.A{"documentDate", "facts.f1"}},
				{Key: "extra", Value: 0},
			}},
		}},
	})
	var d entrySummaryDoc
	if err := bson.Unmarshal(projected, &d); err != nil {
		t.Fatal(err)
	}
	if s := d.toCore(); s.NeedsReview {
		t.Error("photo with every field agreed: needsReview true, want false")
	}
}

// The cross-check survives BSON.
func TestVerificationDoc_CrossCheck(t *testing.T) {
	v := sampleVerification()
	v.CrossCheck = &core.CrossCheck{Model: "claude-sonnet-5-5", Agreed: []string{"facts.f1"}, Extra: 1}
	raw, err := bson.Marshal(toVerificationDoc(v))
	if err != nil {
		t.Fatal(err)
	}
	var back verificationDoc
	if err := bson.Unmarshal(raw, &back); err != nil {
		t.Fatal(err)
	}
	got := back.toCore().CrossCheck
	if got == nil || got.Model != "claude-sonnet-5-5" || !slices.Equal(got.Agreed, []string{"facts.f1"}) || got.Extra != 1 {
		t.Errorf("crossCheck after BSON = %+v", got)
	}

	v.CrossCheck = nil
	raw, _ = bson.Marshal(toVerificationDoc(v))
	if strings.Contains(string(raw), "crossCheck") {
		t.Error("no cross-check: field must be left out")
	}
}

// The check of the recognized value, kept while a correction could not be
// checked (core.VerifyWithoutWords), survives BSON; without one the field
// is left out.
func TestVerificationDoc_Recognized(t *testing.T) {
	v := sampleVerification()
	raw, _ := bson.Marshal(toVerificationDoc(v))
	if strings.Contains(string(raw), "recognized") {
		t.Error("no kept check: field must be left out")
	}
	kept := v.Fields[0]
	kept.Status = core.FieldConfirmed
	v.Fields[0] = core.FieldCheck{Field: "facts.f1", Status: core.FieldCorrectedUnconfirmed, Locations: []core.Location{}, Recognized: &kept}
	raw, err := bson.Marshal(toVerificationDoc(v))
	if err != nil {
		t.Fatal(err)
	}
	var read verificationDoc
	if err := bson.Unmarshal(raw, &read); err != nil {
		t.Fatal(err)
	}
	if got := read.toCore(); !reflect.DeepEqual(got, v) {
		t.Errorf("got %+v, want %+v", got, v)
	}
}

// nameRowRule is stored only when true and survives BSON.
func TestVerificationDoc_NameRowRule(t *testing.T) {
	v := sampleVerification()
	raw, _ := bson.Marshal(toVerificationDoc(v))
	if _, err := bson.Raw(raw).LookupErr("nameRowRule"); err == nil {
		t.Error("nameRowRule stored although false")
	}
	v.NameRowRule = true
	raw, _ = bson.Marshal(toVerificationDoc(v))
	var read verificationDoc
	if err := bson.Unmarshal(raw, &read); err != nil {
		t.Fatal(err)
	}
	if got := read.toCore(); !reflect.DeepEqual(got, v) {
		t.Errorf("got %+v, want %+v", got, v)
	}
}

// The error of a failed entry is copied into BSON and read into a new
// value: changing the read error changes neither core's package variable
// nor the entry it was stored from.
func TestEntryDoc_ErrorIsCopied(t *testing.T) {
	want := core.EntryErrorUnreadable
	ee := core.EntryErrorUnreadable // a copy, as in the production code
	failed := processingEntry()
	failed.Status, failed.Error = core.EntryFailed, &ee
	raw := marshalEntry(t, failed)
	var read entryDoc
	if err := bson.Unmarshal(raw, &read); err != nil {
		t.Fatal(err)
	}
	got := read.toCore()
	if got.Error == nil || got.Error == failed.Error || got.Error == &core.EntryErrorUnreadable {
		t.Fatalf("read error %p shares a pointer (stored %p)", got.Error, failed.Error)
	}
	got.Error.Message = "geändert"
	if core.EntryErrorUnreadable != want || ee != want {
		t.Errorf("changing the read error changed the source: %+v, %+v", core.EntryErrorUnreadable, ee)
	}
}

// While a ready entry is read again, its document still holds the old reading.
// Nobody gets to see it, neither in the full entry nor in the short form.
func TestDocs_Rereading(t *testing.T) {
	e := sampleEntry()
	at := time.Date(2026, 12, 3, 10, 0, 0, 0, time.UTC)
	e.ReviewedAt = &at
	doc, err := toEntryDoc(e)
	if err != nil {
		t.Fatal(err)
	}
	doc.Status, doc.Rereading, doc.Revision, doc.ModelWaits = "processing", true, 4, 2
	want := core.Entry{
		ID: e.ID, UserID: e.UserID, Module: e.Module, ImportedAt: e.ImportedAt, File: e.File,
		DocumentDateSource: core.DateSourceDocument, Facts: []core.Fact{}, Corrections: []core.Correction{},
		Verification: core.Unchecked(core.ReasonNotRun), Status: core.EntryProcessing,
		Rereading: true, Revision: 4, ModelWaits: 2,
	}
	if got := doc.toCore(); got.ID != want.ID || !reflect.DeepEqual(got, want) {
		t.Errorf("entry =\n%+v\nwant\n%+v", got, want)
	}

	short := entrySummaryDoc{ID: doc.ID, Module: doc.Module, Type: doc.Type, DocumentDate: doc.DocumentDate,
		DocumentDateSource: core.DateSourceImport, ImportedAt: doc.ImportedAt, Issuer: doc.Issuer,
		Status: "processing", ReviewedAt: doc.ReviewedAt, Rereading: true}
	s := short.toCore()
	if s.ID != e.ID || s.Status != core.EntryProcessing || s.Type != "" || s.DocumentDate != nil ||
		s.DocumentDateSource != core.DateSourceDocument || s.Issuer != nil || s.ReviewedAt != nil || s.NeedsReview {
		t.Errorf("short form = %+v, want the processing form", s)
	}
}

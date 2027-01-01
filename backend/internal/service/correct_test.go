package service

import (
	"bytes"
	"context"
	"errors"
	"log/slog"
	"slices"
	"strings"
	"testing"
	"time"

	"lifelog/backend/internal/core"
)

// fakeCorrectionStore holds one entry in memory and remembers what was
// written. Like store.Store, SaveCorrection stores only the correctable
// fields and the verification, only if the entry still has the revision of
// the correction, then raises it and returns the stored entry.
type fakeCorrectionStore struct {
	entry    *core.Entry // nil: the entry does not exist
	readErr  error
	saveErr  error
	gone     bool // the entry disappears between reading and writing
	reads    int
	saves    int // SaveCorrection calls, stored or not
	saved    []core.Entry
	ocr      *core.OCRResult // stored words; nil: none
	ocrErr   error
	ocrReads int
	users    []string // user ID of every call; the data belongs to testUser
	// beforeSave runs at the start of every SaveCorrection: another write
	// between reading and storing.
	beforeSave func()
}

func (s *fakeCorrectionStore) GetOCR(_ context.Context, userID, id string) (core.OCRResult, bool, error) {
	s.ocrReads++
	s.users = append(s.users, userID)
	if s.ocrErr != nil {
		return core.OCRResult{}, false, s.ocrErr
	}
	if s.ocr == nil || userID != testUser {
		return core.OCRResult{}, false, nil
	}
	return *s.ocr, true, nil
}

func (s *fakeCorrectionStore) GetEntry(_ context.Context, userID, id string) (core.Entry, bool, error) {
	s.reads++
	s.users = append(s.users, userID)
	if s.readErr != nil {
		return core.Entry{}, false, s.readErr
	}
	if s.entry == nil || s.entry.ID != id || userID != testUser {
		return core.Entry{}, false, nil
	}
	return *s.entry, true, nil
}

func (s *fakeCorrectionStore) SaveCorrection(_ context.Context, userID string, e core.Entry) (core.Entry, bool, error) {
	s.saves++
	s.users = append(s.users, userID)
	if f := s.beforeSave; f != nil {
		f()
	}
	if s.saveErr != nil {
		return core.Entry{}, false, s.saveErr
	}
	if s.gone {
		s.entry = nil
	}
	if s.entry == nil || s.entry.ID != e.ID || userID != testUser || s.entry.Revision != e.Revision {
		return core.Entry{}, false, nil
	}
	stored := *s.entry
	stored.Type, stored.DocumentDate, stored.DocumentDateSource, stored.Issuer = e.Type, e.DocumentDate, e.DocumentDateSource, e.Issuer
	stored.Facts, stored.Corrections, stored.Verification = e.Facts, e.Corrections, e.Verification
	stored.Revision++
	s.entry = &stored
	s.saved = append(s.saved, e)
	return stored, true, nil
}

// MarkReviewed is not used by the correction tests (Review has its tests in
// review_test.go, against queueStore).
func (s *fakeCorrectionStore) MarkReviewed(_ context.Context, userID, _ string, _ time.Time) (core.Entry, bool, error) {
	s.users = append(s.users, userID)
	return core.Entry{}, false, nil
}

func correctionData() *fakeCorrectionStore {
	return &fakeCorrectionStore{entry: &core.Entry{
		ID: idLab, Module: "health", Type: "lab_report",
		DocumentDate: ptr("2026-10-14"), Issuer: ptr("Labor Muster GmbH"),
		Facts:       []core.Fact{{ID: "f2", Name: "Leukozyten", Value: "6,3", Unit: ptr("G/l")}},
		Corrections: []core.Correction{},
	}}
}

func newFixedCorrector(s CorrectionStore) *Corrector {
	c := NewCorrector(s)
	// With nanoseconds and in another time zone, to check the truncation to
	// milliseconds and the conversion to UTC.
	c.now = func() time.Time {
		return time.Date(2026, 11, 4, 20, 5, 31, 123_456_789, time.FixedZone("CET", 3600))
	}
	return c
}

func TestCorrect_Success(t *testing.T) {
	s := correctionData()
	e, err := newFixedCorrector(s).Correct(context.Background(), testUser, idLab,
		core.Change{Facts: []core.FactChange{{ID: "f2", Value: ptr("6,8")}}})
	if err != nil {
		t.Fatal(err)
	}
	if len(s.saved) != 1 {
		t.Fatalf("saved %d times", len(s.saved))
	}
	if e.Facts[0].Value != "6,8" || s.saved[0].Facts[0].Value != "6,8" {
		t.Errorf("response %q, saved %q", e.Facts[0].Value, s.saved[0].Facts[0].Value)
	}
	want := time.Date(2026, 11, 4, 19, 5, 31, 123_000_000, time.UTC)
	if c := e.Corrections; len(c) != 1 || !c[0].CorrectedAt.Equal(want) || c[0].CorrectedAt.Location() != time.UTC {
		t.Errorf("corrections = %+v, want CorrectedAt %v", c, want)
	}
}

// A text import with the import day: a PATCH of documentDate removes the
// mark, stores it and checks again (API.md 3.5).
func TestCorrect_ImportDateMarkRemoved(t *testing.T) {
	text := "Blutdruck gestern 130/85 mmHg"
	importDated := func() *fakeCorrectionStore {
		return &fakeCorrectionStore{entry: &core.Entry{
			ID: idLab, Module: "health", Type: "other",
			DocumentDate: ptr("2026-11-23"), DocumentDateSource: core.DateSourceImport,
			ImportedAt: time.Date(2026, 11, 23, 8, 46, 0, 0, time.UTC),
			FullText:   text, Corrections: []core.Correction{},
			Verification: core.Verification{Status: core.VerificationChecked, Source: core.SourceText,
				Fields: []core.FieldCheck{}},
		}}
	}

	// A new date: correction from null, mark gone, checked against the text
	// ("gestern" confirms 2026-11-22).
	s := importDated()
	e, err := newFixedCorrector(s).Correct(context.Background(), testUser, idLab,
		core.Change{DocumentDate: core.Nullable{Set: true, Value: ptr("2026-11-22")}})
	if err != nil {
		t.Fatal(err)
	}
	if len(s.saved) != 1 || s.saved[0].DocumentDateSource != core.DateSourceDocument {
		t.Fatalf("saved %+v, want one save with source document", s.saved)
	}
	if len(e.Corrections) != 1 || e.Corrections[0].Recognized != nil || deref(e.Corrections[0].Corrected) != "2026-11-22" {
		t.Errorf("corrections %+v", e.Corrections)
	}
	i := slices.IndexFunc(e.Verification.Fields, func(f core.FieldCheck) bool { return f.Field == "documentDate" })
	if i < 0 || e.Verification.Fields[i].Status != core.FieldCorrectedConfirmed {
		t.Errorf("verification %+v, want documentDate corrected_confirmed", e.Verification.Fields)
	}

	// null: no date, no correction, but stored.
	s = importDated()
	e, err = newFixedCorrector(s).Correct(context.Background(), testUser, idLab,
		core.Change{DocumentDate: core.Nullable{Set: true}})
	if err != nil {
		t.Fatal(err)
	}
	if len(s.saved) != 1 || e.DocumentDate != nil || e.DocumentDateSource != core.DateSourceDocument || len(e.Corrections) != 0 {
		t.Errorf("saved %d, date %v, source %q, corrections %+v", len(s.saved), deref(e.DocumentDate), e.DocumentDateSource, e.Corrections)
	}
}

func TestCorrect_NoChangeNoWrite(t *testing.T) {
	s := correctionData()
	e, err := newFixedCorrector(s).Correct(context.Background(), testUser, idLab,
		core.Change{Issuer: core.Nullable{Set: true, Value: ptr("Labor Muster GmbH")}})
	if err != nil {
		t.Fatal(err)
	}
	if len(s.saved) != 0 {
		t.Error("saved without a change")
	}
	if e.ID != idLab || len(e.Corrections) != 0 {
		t.Errorf("response = %+v, want the unchanged entry", e)
	}
}

func TestCorrect_Errors(t *testing.T) {
	internal := errors.New("database gone")
	valid := core.Change{Type: ptr("doctor_letter")}
	cases := []struct {
		name  string
		s     *fakeCorrectionStore
		id    string
		c     core.Change
		err   error
		reads int
	}{
		{"invalid ID", correctionData(), "abc", valid, core.ErrInvalidID, 0},
		{"not found", correctionData(), idLetter, valid, core.ErrEntryNotFound, 1},
		{"reading fails", &fakeCorrectionStore{readErr: internal}, idLab, valid, internal, 1},
		{"invalid correction", correctionData(), idLab, core.Change{Type: ptr("befund")}, core.ErrInvalidCorrection, 1},
		{"unknown fact", correctionData(), idLab,
			core.Change{Facts: []core.FactChange{{ID: "f9", Value: ptr("1")}}}, core.ErrFactNotFound, 1},
		{"saving fails", func() *fakeCorrectionStore { s := correctionData(); s.saveErr = internal; return s }(),
			idLab, valid, internal, 1},
		// Reading again after the failed save finds nothing.
		{"deleted in between", func() *fakeCorrectionStore { s := correctionData(); s.gone = true; return s }(),
			idLab, valid, core.ErrEntryNotFound, 2},
	}
	for _, c := range cases {
		t.Run(c.name, func(t *testing.T) {
			_, err := newFixedCorrector(c.s).Correct(context.Background(), testUser, c.id, c.c)
			if !errors.Is(err, c.err) {
				t.Errorf("err = %v, want %v", err, c.err)
			}
			if c.s.reads != c.reads {
				t.Errorf("read %d times, want %d", c.s.reads, c.reads)
			}
			if len(c.s.saved) != 0 {
				t.Error("saved despite an error")
			}
		})
	}
}

func TestCorrect_LogWithoutValues(t *testing.T) {
	var log bytes.Buffer
	old := slog.Default()
	slog.SetDefault(slog.New(slog.NewTextHandler(&log, nil)))
	t.Cleanup(func() { slog.SetDefault(old) })

	_, err := newFixedCorrector(correctionData()).Correct(context.Background(), testUser, idLab, core.Change{
		Issuer: core.Nullable{Set: true, Value: ptr("Dr. Geheim")},
		Facts:  []core.FactChange{{ID: "f2", Value: ptr("7,7")}},
	})
	if err != nil {
		t.Fatal(err)
	}
	if !strings.Contains(log.String(), "issuer") || !strings.Contains(log.String(), "facts.f2.value") {
		t.Errorf("field names missing in the log: %s", log.String())
	}
	for _, value := range []string{"Dr. Geheim", "7,7", "6,3", "Labor Muster"} {
		if strings.Contains(log.String(), value) {
			t.Errorf("value %q in the log: %s", value, log.String())
		}
	}
}

// Another user correcting testUser's entry: "not found", nothing is saved.
func TestCorrect_OtherUserIsNotFound(t *testing.T) {
	s := correctionData()
	_, err := newFixedCorrector(s).Correct(context.Background(), otherUser, idLab,
		core.Change{Issuer: core.Nullable{Set: true, Value: ptr("Fremd")}})
	if !errors.Is(err, core.ErrEntryNotFound) {
		t.Fatalf("err = %v, want ErrEntryNotFound", err)
	}
	if len(s.saved) != 0 || *s.entry.Issuer != "Labor Muster GmbH" {
		t.Error("testUser's entry was changed by another user")
	}
	onlyUser(t, "store", s.users, otherUser)
}

func TestCorrect_PassesTheUserToEveryCall(t *testing.T) {
	s := correctionData()
	if _, err := newFixedCorrector(s).Correct(context.Background(), testUser, idLab,
		core.Change{Issuer: core.Nullable{Set: true, Value: ptr("Labor Neu")}}); err != nil {
		t.Fatal(err)
	}
	onlyUser(t, "store", s.users, testUser)
}

// advancingClock gives a later time, one minute apart, on every call, so a
// test sees which request a correctedAt comes from.
func advancingClock() func() time.Time {
	at := time.Date(2026, 12, 17, 10, 0, 0, 0, time.UTC)
	return func() time.Time {
		at = at.Add(time.Minute)
		return at
	}
}

// Two corrections of one entry at the same time (API.md 4, concurrent
// corrections): B is stored between A's reading and A's storing. A does not
// overwrite it: it reads the entry again and applies its request to it, so
// both changes are kept, each with the time of its own request.
func TestCorrect_ConcurrentCorrectionsBothSurvive(t *testing.T) {
	ctx := context.Background()
	s := correctionData()
	c := NewCorrector(s)
	c.now = advancingClock()
	timeA := time.Date(2026, 12, 17, 10, 1, 0, 0, time.UTC) // A asks the clock first
	timeB := time.Date(2026, 12, 17, 10, 2, 0, 0, time.UTC)
	s.beforeSave = func() {
		s.beforeSave = nil // only once: B itself runs through
		if _, err := c.Correct(ctx, testUser, idLab, core.Change{Facts: []core.FactChange{{ID: "f2", Value: ptr("6,8")}}}); err != nil {
			t.Fatalf("B: %v", err)
		}
	}

	got, err := c.Correct(ctx, testUser, idLab, core.Change{Issuer: core.Nullable{Set: true, Value: ptr("Testlabor")}})
	if err != nil {
		t.Fatalf("A: %v", err)
	}
	stored := s.entry
	if stored.Facts[0].Value != "6,8" || deref(stored.Issuer) != "Testlabor" || stored.Revision != 2 {
		t.Fatalf("stored f2 %q, issuer %q, revision %d; want 6,8, Testlabor, 2", stored.Facts[0].Value, deref(stored.Issuer), stored.Revision)
	}
	want := []core.Correction{
		{Field: "facts.f2.value", Recognized: ptr("6,3"), Corrected: ptr("6,8"), CorrectedAt: timeB},
		{Field: "issuer", Recognized: ptr("Labor Muster GmbH"), Corrected: ptr("Testlabor"), CorrectedAt: timeA},
	}
	if len(stored.Corrections) != len(want) {
		t.Fatalf("corrections %+v, want %d", stored.Corrections, len(want))
	}
	for i, w := range want {
		g := stored.Corrections[i]
		if g.Field != w.Field || deref(g.Recognized) != deref(w.Recognized) || deref(g.Corrected) != deref(w.Corrected) || !g.CorrectedAt.Equal(w.CorrectedAt) {
			t.Errorf("correction %d = %s %q → %q at %v, want %s %q → %q at %v", i, g.Field, deref(g.Recognized),
				deref(g.Corrected), g.CorrectedAt, w.Field, deref(w.Recognized), deref(w.Corrected), w.CorrectedAt)
		}
	}
	// B stored, A's first try refused, A's second try stored; A read twice.
	if s.saves != 3 || len(s.saved) != 2 || s.reads != 3 {
		t.Errorf("saves %d, stored %d, reads %d; want 3, 2, 3", s.saves, len(s.saved), s.reads)
	}
	if got.Facts[0].Value != "6,8" || deref(got.Issuer) != "Testlabor" || len(got.Corrections) != 2 || got.Revision != 2 {
		t.Errorf("response f2 %q, issuer %q, %d corrections, revision %d; want the stored entry",
			got.Facts[0].Value, deref(got.Issuer), len(got.Corrections), got.Revision)
	}
}

// The other request already set the same value: after reading again
// nothing changes, nothing more is written, and the answer is the entry as
// stored (as for a request whose values already apply, API.md 3.5).
func TestCorrect_ConcurrentCorrectionWithTheSameValue(t *testing.T) {
	ctx := context.Background()
	s := correctionData()
	c := newFixedCorrector(s)
	change := core.Change{Facts: []core.FactChange{{ID: "f2", Value: ptr("6,8")}}}
	s.beforeSave = func() {
		s.beforeSave = nil
		if _, err := c.Correct(ctx, testUser, idLab, change); err != nil {
			t.Fatalf("other request: %v", err)
		}
	}
	got, err := c.Correct(ctx, testUser, idLab, change)
	if err != nil {
		t.Fatal(err)
	}
	if s.saves != 2 || len(s.saved) != 1 || s.entry.Revision != 1 {
		t.Errorf("saves %d, stored %d, revision %d; want 2, 1, 1", s.saves, len(s.saved), s.entry.Revision)
	}
	if got.Facts[0].Value != "6,8" || len(got.Corrections) != 1 || got.Revision != 1 {
		t.Errorf("response f2 %q, %d corrections, revision %d", got.Facts[0].Value, len(got.Corrections), got.Revision)
	}
}

// Another write lands before every attempt: after the last one the request
// gives up with ErrEntryChanged (500 INTERNAL_ERROR) and stores nothing.
// The log names the entry, never a value.
func TestCorrect_ChangedOnEveryAttempt(t *testing.T) {
	var log bytes.Buffer
	old := slog.Default()
	slog.SetDefault(slog.New(slog.NewTextHandler(&log, nil)))
	t.Cleanup(func() { slog.SetDefault(old) })

	s := correctionData()
	s.beforeSave = func() { s.entry.Revision++ }
	_, err := newFixedCorrector(s).Correct(context.Background(), testUser, idLab,
		core.Change{Issuer: core.Nullable{Set: true, Value: ptr("Testlabor")}})
	if !errors.Is(err, ErrEntryChanged) {
		t.Fatalf("err = %v, want ErrEntryChanged", err)
	}
	// One read per attempt and one more after the last: the entry is still
	// there, so the request did change, it was not deleted.
	if s.reads != correctAttempts+1 || s.saves != correctAttempts || len(s.saved) != 0 {
		t.Errorf("reads %d, saves %d, stored %d; want %d, %d, 0", s.reads, s.saves, len(s.saved), correctAttempts+1, correctAttempts)
	}
	if deref(s.entry.Issuer) != "Labor Muster GmbH" {
		t.Errorf("issuer %q stored", deref(s.entry.Issuer))
	}
	if n := strings.Count(log.String(), "applying the correction again"); n != correctAttempts-1 || !strings.Contains(log.String(), idLab) {
		t.Errorf("log has %d retries, want %d with the entry ID: %s", n, correctAttempts-1, log.String())
	}
	if strings.Contains(log.String(), "Testlabor") || strings.Contains(err.Error(), "Testlabor") {
		t.Errorf("value in the log or error: %s / %v", log.String(), err)
	}
}

// Another write lands before the first attempts, and the entry is deleted
// before the last one: the request answers as for a delete before the first
// attempt (core.ErrEntryNotFound, 404), not 500. It reads the entry once
// more to tell, and never writes a fourth time.
func TestCorrect_DeletedBeforeTheLastAttempt(t *testing.T) {
	s := correctionData()
	s.beforeSave = func() {
		if s.saves < correctAttempts {
			s.entry.Revision++
		} else {
			s.gone = true
		}
	}
	_, err := newFixedCorrector(s).Correct(context.Background(), testUser, idLab,
		core.Change{Issuer: core.Nullable{Set: true, Value: ptr("Testlabor")}})
	if !errors.Is(err, core.ErrEntryNotFound) {
		t.Fatalf("err = %v, want ErrEntryNotFound", err)
	}
	if s.saves != correctAttempts || len(s.saved) != 0 || s.reads != correctAttempts+1 {
		t.Errorf("saves %d, stored %d, reads %d; want %d, 0, %d", s.saves, len(s.saved), s.reads, correctAttempts, correctAttempts+1)
	}
}

func TestCorrect_WithoutUser(t *testing.T) {
	s := correctionData()
	if _, err := newFixedCorrector(s).Correct(context.Background(), "", idLab, core.Change{}); !errors.Is(err, core.ErrNoUser) {
		t.Errorf("err = %v, want ErrNoUser", err)
	}
	if s.reads != 0 {
		t.Error("store called without a user")
	}
}

// Adding, changing and removing facts through the service: the new values are
// searched in the words stored at upload, a retry of the same request writes
// nothing, and the log names fields only.
func TestCorrect_AddAndRemoveFacts(t *testing.T) {
	var log bytes.Buffer
	old := slog.Default()
	slog.SetDefault(slog.New(slog.NewTextHandler(&log, nil)))
	t.Cleanup(func() { slog.SetDefault(old) })

	s := correctionData()
	words := ocrResult("Leukozyten 6,3 G/l\nFerritin 18,25 µg/l\nKreatinin 98,25 mg/dl")
	s.ocr = &words
	s.entry.File.MimeType = core.MimePDF
	s.entry.Verification = core.Verify(*s.entry, words, time.Now())
	c := newFixedCorrector(s)
	status := func(e core.Entry) map[string]string {
		out := map[string]string{}
		for _, f := range e.Verification.Fields {
			out[f.Field] = f.Status
		}
		return out
	}
	unit := func(u string) core.Nullable { return core.Nullable{Set: true, Value: &u} }

	add := core.Change{Facts: []core.FactChange{
		{Name: ptr("Ferritin"), Value: ptr("18,25"), Unit: unit("µg/l")},
		{Name: ptr("Kreatinin"), Value: ptr("77,75"), Unit: unit("mg/dl")}, // not in the document
	}}
	e, err := c.Correct(context.Background(), testUser, idLab, add)
	if err != nil {
		t.Fatal(err)
	}
	if got := status(e); got["facts.f3"] != core.FieldCorrectedConfirmed || got["facts.f4"] != core.FieldCorrectedUnconfirmed {
		t.Errorf("added values: %v", got)
	}
	if _, err := c.Correct(context.Background(), testUser, idLab, add); err != nil || len(s.saved) != 1 {
		t.Errorf("the same request again: %v, stored %d times, want 1", err, len(s.saved))
	}

	// Right value and context now: found, and the label does not hide the name.
	e, err = c.Correct(context.Background(), testUser, idLab, core.Change{Facts: []core.FactChange{
		{ID: "f4", Value: ptr("98,25"), Context: unit("urine")}, {ID: "f3", Remove: true}}})
	if err != nil {
		t.Fatal(err)
	}
	got := status(e)
	if _, there := got["facts.f3"]; there || got["facts.f4"] != core.FieldCorrectedConfirmed || e.Facts[1].Name != "Kreatinin (Urin)" {
		t.Errorf("after the second request: %v, %+v", got, e.Facts)
	}
	if len(e.Corrections) != 1 || e.Verification.Corrected != 1 {
		t.Errorf("corrections %+v, corrected %d", e.Corrections, e.Verification.Corrected)
	}

	for _, field := range []string{"facts.f3.value", "facts.f4.context", "facts.f3 "} {
		if !strings.Contains(strings.ReplaceAll(log.String(), "]", " "), field) {
			t.Errorf("log misses %q: %s", field, log.String())
		}
	}
	for _, value := range []string{"Ferritin", "Kreatinin", "18,25", "77,75", "98,25", "urine"} {
		if strings.Contains(log.String(), value) {
			t.Errorf("value %q in the log: %s", value, log.String())
		}
	}
}

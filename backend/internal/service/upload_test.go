package service

import (
	"bytes"
	"context"
	"crypto/sha256"
	"encoding/hex"
	"errors"
	"fmt"
	"log/slog"
	"slices"
	"strings"
	"testing"
	"time"

	"lifelog/backend/internal/core"
	"lifelog/backend/internal/llm"
	"lifelog/backend/internal/llm/fake"
	ocrfake "lifelog/backend/internal/ocr/fake"
)

// fakeStore records all calls in order and can fail for single methods.
// Like the real store, the duplicate check only sees the user's own
// entries.
type fakeStore struct {
	hashes   map[string]string           // user ID + "/" + sha256 → entry ID (existing entries)
	statuses map[string]core.EntryStatus // same key → status of the existing entry; missing = ready
	errs     map[string]error            // method name → error
	log      []string
	users    []string // user ID of every call
	entries  []core.Entry
	chunks   []core.Chunk
	files    map[string][]byte
	ocr      map[string]core.OCRResult // entry ID → stored words
}

func newFakeStore() *fakeStore {
	return &fakeStore{hashes: map[string]string{}, statuses: map[string]core.EntryStatus{}, errs: map[string]error{},
		files: map[string][]byte{}, ocr: map[string]core.OCRResult{}}
}

func (s *fakeStore) call(name, userID string) {
	s.log = append(s.log, name)
	s.users = append(s.users, userID)
}

// addExisting stores an entry of the user with this hash.
func (s *fakeStore) addExisting(userID, sha, entryID string) {
	s.hashes[userID+"/"+sha] = entryID
}

func (s *fakeStore) SaveOCR(_ context.Context, userID, entryID string, r core.OCRResult) error {
	s.call("SaveOCR", userID)
	if err := s.errs["SaveOCR"]; err != nil {
		return err
	}
	s.ocr[entryID] = r
	return nil
}

func (s *fakeStore) DeleteOCR(_ context.Context, userID, entryID string) error {
	s.call("DeleteOCR", userID)
	delete(s.ocr, entryID)
	return nil
}

// addExistingWithStatus stores an entry of the user with this hash and
// status (e.g. still processing).
func (s *fakeStore) addExistingWithStatus(userID, sha, entryID string, status core.EntryStatus) {
	s.addExisting(userID, sha, entryID)
	s.statuses[userID+"/"+sha] = status
}

func (s *fakeStore) EntryByHash(_ context.Context, userID, sha string) (string, core.EntryStatus, bool, error) {
	s.call("EntryByHash", userID)
	if err := s.errs["EntryByHash"]; err != nil {
		return "", "", false, err
	}
	id, ok := s.hashes[userID+"/"+sha]
	if !ok {
		return "", "", false, nil
	}
	return id, core.StatusOrReady(s.statuses[userID+"/"+sha]), true, nil
}

func (s *fakeStore) SaveFile(_ context.Context, userID, id, _, _ string, data []byte) error {
	s.call("SaveFile", userID)
	if err := s.errs["SaveFile"]; err != nil {
		return err
	}
	s.files[id] = data
	return nil
}

func (s *fakeStore) DeleteFile(_ context.Context, userID, id string) error {
	s.call("DeleteFile", userID)
	delete(s.files, id)
	return nil
}

func (s *fakeStore) SaveChunks(_ context.Context, userID string, c []core.Chunk) error {
	s.call("SaveChunks", userID)
	if err := s.errs["SaveChunks"]; err != nil {
		return err
	}
	s.chunks = append(s.chunks, c...)
	return nil
}

func (s *fakeStore) DeleteChunks(_ context.Context, userID, entryID string) error {
	s.call("DeleteChunks", userID)
	s.chunks = slices.DeleteFunc(s.chunks, func(c core.Chunk) bool { return c.EntryID == entryID })
	return nil
}

func (s *fakeStore) SaveEntry(_ context.Context, userID string, e core.Entry) error {
	s.call("SaveEntry", userID)
	if err := s.errs["SaveEntry"]; err != nil {
		if errors.Is(err, core.ErrDuplicate) {
			// As with a simultaneous upload: now the other one exists.
			s.addExisting(userID, e.File.Sha256, "aaaaaaaaaaaaaaaaaaaaaaaa")
		}
		return err
	}
	s.entries = append(s.entries, e)
	return nil
}

// GetEntry finds a stored entry of the user (the upload tests only need it
// for Retry, which has tests of its own in worker_test.go).
func (s *fakeStore) GetEntry(_ context.Context, userID, id string) (core.Entry, bool, error) {
	s.call("GetEntry", userID)
	for _, e := range s.entries {
		if e.ID == id && e.UserID == userID {
			return e, true, nil
		}
	}
	return core.Entry{}, false, nil
}

func (s *fakeStore) RetryEntry(_ context.Context, userID, _ string, _ time.Time) (bool, error) {
	s.call("RetryEntry", userID)
	return false, nil
}

func (s *fakeStore) RereadEntry(_ context.Context, userID, _ string, _ int, _ time.Time) (bool, error) {
	s.call("RereadEntry", userID)
	return false, nil
}

// isEmpty: after a failed upload nothing may be left.
func (s *fakeStore) isEmpty() bool {
	return len(s.entries) == 0 && len(s.chunks) == 0 && len(s.files) == 0 && len(s.ocr) == 0
}

// ocrResult builds what the second reader could read from text: one line
// per text line, all on page 1, source OCR, confidence 90.
func ocrResult(text string) core.OCRResult {
	r := core.OCRResult{Engine: "tesseract 5.5.4 deu", Pages: []core.OCRPage{{Number: 1, Source: core.SourceOCR, Width: 2480, Height: 3508}}}
	for l, line := range strings.Split(text, "\n") {
		for i, w := range strings.Fields(line) {
			r.Words = append(r.Words, core.OCRWord{Text: w, Source: core.SourceOCR, Confidence: 90, Page: 1, Line: l,
				Box: core.Box{X: 0.1 * float64(i), Y: 0.03 * float64(l), W: 0.08, H: 0.02}})
		}
	}
	return r
}

func ptr(s string) *string { return &s }

const pdf = "%PDF-1.7\nsynthetischer Befund"

func extraction() core.Extraction {
	return core.Extraction{
		Readable:     true,
		DocumentDate: ptr("2026-10-14"),
		Issuer:       ptr("Labor Muster GmbH"),
		Type:         "lab_report",
		FullText:     "Labor Muster GmbH\n\nHämoglobin 14,2 g/dl\nCRP <0,5 mg/dl",
		Facts: []core.ExtractedFact{
			{Name: "Hämoglobin", Value: "14,2", Unit: ptr("g/dl")},
			{Name: "CRP", Value: "<0,5", Unit: ptr("mg/dl")},
		},
	}
}

type setup struct {
	store    *fakeStore
	reader   *fake.Reader
	embedder *fake.Embedder
	ocr      *ocrfake.Recognizer
	usage    *fakeUsage
	uploader *Uploader
}

func newSetup() setup {
	s := setup{
		store:    newFakeStore(),
		reader:   &fake.Reader{Extraction: extraction()},
		embedder: &fake.Embedder{},
		// The original says what the model read, except the CRP unit.
		ocr:   &ocrfake.Recognizer{Result: ocrResult("Labor Muster GmbH\nBefund vom 14.10.2026\nHämoglobin 14,2 g/dl\nCRP <0,5 mg/l")},
		usage: newFakeUsage(),
	}
	n := 0
	s.uploader = NewUploader(s.store, s.reader, s.embedder, s.ocr, s.usage, func() string {
		n++
		return fmt.Sprintf("%024d", n) // 000…001, 000…002: valid ObjectId form
	})
	s.uploader.now = func() time.Time { return time.Date(2026, 11, 4, 13, 0, 0, 123456789, time.UTC) }
	return s
}

func TestUpload_Success(t *testing.T) {
	s := newSetup()
	e, err := s.uploader.Upload(context.Background(), testUser, Upload{Data: []byte(pdf), FileName: "befund.pdf"})
	if err != nil {
		t.Fatal(err)
	}

	// Order: check first, then file → chunks → entry last.
	want := []string{"EntryByHash", "SaveFile", "SaveChunks", "SaveOCR", "SaveEntry"}
	if !slices.Equal(s.store.log, want) {
		t.Errorf("order = %v, want %v", s.store.log, want)
	}

	if e.ID == "" || e.File.ID == "" || e.ID == e.File.ID {
		t.Errorf("IDs: entry %q, file %q", e.ID, e.File.ID)
	}
	if e.Module != "health" || e.Type != "lab_report" {
		t.Errorf("module/type = %q/%q", e.Module, e.Type)
	}
	if !e.ImportedAt.Equal(time.Date(2026, 11, 4, 13, 0, 0, 123000000, time.UTC)) {
		t.Errorf("ImportedAt = %v, want truncated to milliseconds", e.ImportedAt)
	}
	f := e.File
	if f.MimeType != core.MimePDF || f.Size != int64(len(pdf)) || f.FileName != "befund.pdf" || len(f.Sha256) != 64 {
		t.Errorf("file = %+v", f)
	}
	if e.Corrections == nil || len(e.Corrections) != 0 {
		t.Errorf("corrections = %#v", e.Corrections)
	}
	if len(e.Facts) != 2 || e.Facts[0].ID != "f1" {
		t.Errorf("facts = %+v", e.Facts)
	}

	// Chunks belong to the entry, carry the module and are numbered.
	chunks := s.store.chunks
	if len(chunks) == 0 {
		t.Fatal("no chunks stored")
	}
	for i, c := range chunks {
		if c.EntryID != e.ID || c.Module != "health" || c.Position != i+1 || len(c.Embedding) != llm.EmbeddingDimensions {
			t.Errorf("chunk %d = %+v", i, c)
		}
	}
	if !bytes.Equal(s.store.files[f.ID], []byte(pdf)) {
		t.Error("file not stored unchanged")
	}
	if len(s.store.entries) != 1 {
		t.Errorf("%d entries stored", len(s.store.entries))
	}
}

func TestUpload_DuplicateBeforeModelCall(t *testing.T) {
	s := newSetup()
	if _, err := s.uploader.Upload(context.Background(), testUser, Upload{Data: []byte(pdf)}); err != nil {
		t.Fatal(err)
	}
	existing := s.store.entries[0]
	s.store.addExisting(testUser, existing.File.Sha256, existing.ID)
	readerBefore, embedderBefore := s.reader.Calls(), s.embedder.Calls()

	_, err := s.uploader.Upload(context.Background(), testUser, Upload{Data: []byte(pdf)})

	var de *DuplicateError
	if !errors.As(err, &de) || de.EntryID != existing.ID {
		t.Fatalf("want DuplicateError with %q, got %v", existing.ID, err)
	}
	if !errors.Is(err, core.ErrDuplicate) {
		t.Error("DuplicateError must also be core.ErrDuplicate")
	}
	if s.reader.Calls() != readerBefore || s.embedder.Calls() != embedderBefore {
		t.Error("no model may be called for a duplicate")
	}
	if len(s.store.entries) != 1 {
		t.Error("duplicate was stored")
	}
}

func TestUpload_ChecksBeforeAnyCall(t *testing.T) {
	cases := []struct {
		name   string
		upload Upload
		err    error
	}{
		{"empty file", Upload{Data: nil}, core.ErrFileEmpty},
		{"too large", Upload{Data: append([]byte("%PDF-"), make([]byte, core.MaxFileBytes)...)}, core.ErrFileTooLarge},
		{"wrong type", Upload{Data: []byte("nur Text")}, core.ErrUnsupportedFileType},
		{"unknown module", Upload{Data: []byte(pdf), Module: "sport"}, core.ErrUnknownModule},
	}
	for _, c := range cases {
		t.Run(c.name, func(t *testing.T) {
			s := newSetup()
			_, err := s.uploader.Upload(context.Background(), testUser, c.upload)
			if !errors.Is(err, c.err) {
				t.Errorf("want %v, got %v", c.err, err)
			}
			if len(s.store.log) != 0 || s.reader.Calls() != 0 {
				t.Errorf("nothing may be called before the checks pass: %v", s.store.log)
			}
		})
	}
}

func TestUpload_ErrorsBeforeSaving(t *testing.T) {
	unreadable := extraction()
	unreadable.Readable = false
	wrongType := extraction()
	wrongType.Type = "kochrezept"

	// refunded: only an unavailable model gives the upload back to the
	// daily limit; after any other error the model may have worked.
	cases := []struct {
		name     string
		reader   *fake.Reader
		embedder *fake.Embedder
		err      error
		refunded bool
	}{
		{"vision LLM unavailable", &fake.Reader{Err: llm.ErrUnavailable}, &fake.Embedder{}, llm.ErrUnavailable, true},
		{"invalid response", &fake.Reader{Err: llm.ErrInvalidResponse}, &fake.Embedder{}, llm.ErrInvalidResponse, false},
		{"unreadable", &fake.Reader{Extraction: unreadable}, &fake.Embedder{}, core.ErrUnreadable, false},
		{"invalid extraction", &fake.Reader{Extraction: wrongType}, &fake.Embedder{}, core.ErrInvalidExtraction, false},
		{"embedding unavailable", &fake.Reader{Extraction: extraction()}, &fake.Embedder{Err: llm.ErrUnavailable}, llm.ErrUnavailable, true},
	}
	for _, c := range cases {
		t.Run(c.name, func(t *testing.T) {
			s := newSetup()
			s.uploader.reader, s.uploader.embedder = c.reader, c.embedder

			_, err := s.uploader.Upload(context.Background(), testUser, Upload{Data: []byte(pdf)})

			if !errors.Is(err, c.err) {
				t.Errorf("want %v, got %v", c.err, err)
			}
			if !slices.Equal(s.store.log, []string{"EntryByHash"}) {
				t.Errorf("nothing may be stored after a model error: %v", s.store.log)
			}
			want := 0
			if c.refunded {
				want = 1
				onlyUser(t, "refund", s.usage.refundUsers, testUser)
			}
			if got := s.usage.refunds[core.LimitUploads]; got != want {
				t.Errorf("refunds = %d, want %d", got, want)
			}
		})
	}
}

func TestUpload_CleanupOnStoreErrors(t *testing.T) {
	dbErr := errors.New("connection lost")
	cases := []struct {
		name  string
		fails string
		log   []string
	}{
		{"file fails", "SaveFile",
			[]string{"EntryByHash", "SaveFile", "DeleteFile"}},
		{"chunks fail", "SaveChunks",
			[]string{"EntryByHash", "SaveFile", "SaveChunks", "DeleteChunks", "DeleteOCR", "DeleteFile"}},
		{"words fail", "SaveOCR",
			[]string{"EntryByHash", "SaveFile", "SaveChunks", "SaveOCR", "DeleteChunks", "DeleteOCR", "DeleteFile"}},
		{"entry fails", "SaveEntry",
			[]string{"EntryByHash", "SaveFile", "SaveChunks", "SaveOCR", "SaveEntry", "GetEntry", "DeleteChunks", "DeleteOCR", "DeleteFile"}},
	}
	for _, c := range cases {
		t.Run(c.name, func(t *testing.T) {
			s := newSetup()
			s.store.errs[c.fails] = dbErr

			_, err := s.uploader.Upload(context.Background(), testUser, Upload{Data: []byte(pdf)})

			if !errors.Is(err, dbErr) {
				t.Errorf("err = %v", err)
			}
			if !slices.Equal(s.store.log, c.log) {
				t.Errorf("log = %v\nwant  %v", s.store.log, c.log)
			}
			if !s.store.isEmpty() {
				t.Error("something is still stored after cleanup")
			}
		})
	}
}

func TestUpload_SimultaneousDuplicate(t *testing.T) {
	// Both uploads pass the check in step 2; only the unique index notices
	// when saving.
	s := newSetup()
	s.store.errs["SaveEntry"] = core.ErrDuplicate

	_, err := s.uploader.Upload(context.Background(), testUser, Upload{Data: []byte(pdf)})

	var de *DuplicateError
	if !errors.As(err, &de) || de.EntryID != "aaaaaaaaaaaaaaaaaaaaaaaa" {
		t.Fatalf("want DuplicateError with the existing ID, got %v", err)
	}
	if !s.store.isEmpty() {
		t.Error("own file and chunks must be removed again")
	}
}

func TestUpload_DroppedFactsOnlyAsFieldInLog(t *testing.T) {
	var log bytes.Buffer
	old := slog.Default()
	slog.SetDefault(slog.New(slog.NewTextHandler(&log, nil)))
	t.Cleanup(func() { slog.SetDefault(old) })

	x := extraction()
	x.Facts = append(x.Facts, core.ExtractedFact{Name: "", Value: "GEHEIMER-WERT-42"})
	s := newSetup()
	s.uploader.reader = &fake.Reader{Extraction: x}

	entry, err := s.uploader.Upload(context.Background(), testUser, Upload{Data: []byte(pdf)})
	if err != nil {
		t.Fatal(err)
	}
	if len(entry.Facts) != 2 {
		t.Errorf("facts = %+v, the incomplete one must be missing", entry.Facts)
	}
	if !strings.Contains(log.String(), "facts[2].name") {
		t.Errorf("field missing in the log: %s", log.String())
	}
	if strings.Contains(log.String(), "GEHEIMER-WERT-42") {
		t.Errorf("value in the log: %s", log.String())
	}
}

func TestSafeFileName(t *testing.T) {
	cases := map[string]string{
		"befund.pdf":              "befund.pdf",
		"  befund.pdf  ":          "befund.pdf",
		"../../etc/passwd":        "passwd",
		`C:\Users\x\Befund Ä.pdf`: "Befund Ä.pdf",
		"zeile\nzwei\x00.pdf":     "zeilezwei.pdf",
		"":                        "dokument",
		"   ":                     "dokument",
		strings.Repeat("ä", 250):  strings.Repeat("ä", 200),
	}
	for in, want := range cases {
		if got := safeFileName(in); got != want {
			t.Errorf("safeFileName(%q) = %q, want %q", in, got, want)
		}
	}
}

// Everything an upload stores carries the user, and the entry knows its owner.
func TestUpload_PassesTheUserToEveryCall(t *testing.T) {
	s := newSetup()
	e, err := s.uploader.Upload(context.Background(), testUser, Upload{Data: []byte(pdf), FileName: "befund.pdf"})
	if err != nil {
		t.Fatal(err)
	}
	if e.UserID != testUser {
		t.Errorf("entry owner = %q, want %q", e.UserID, testUser)
	}
	onlyUser(t, "store", s.store.users, testUser)
	onlyUser(t, "usage", s.usage.users, testUser)
}

// A duplicate only exists within the own account: another user uploading
// the same file gets a new entry, not 409.
func TestUpload_SameFileOtherUserIsNoDuplicate(t *testing.T) {
	s := newSetup()
	if _, err := s.uploader.Upload(context.Background(), testUser, Upload{Data: []byte(pdf)}); err != nil {
		t.Fatal(err)
	}
	sum := sha256.Sum256([]byte(pdf))
	s.store.addExisting(testUser, hex.EncodeToString(sum[:]), "aaaaaaaaaaaaaaaaaaaaaaaa")

	if _, err := s.uploader.Upload(context.Background(), testUser, Upload{Data: []byte(pdf)}); !errors.Is(err, core.ErrDuplicate) {
		t.Errorf("same user: err = %v, want duplicate", err)
	}
	e, err := s.uploader.Upload(context.Background(), otherUser, Upload{Data: []byte(pdf)})
	if err != nil {
		t.Fatalf("other user: %v, want a new entry", err)
	}
	if e.UserID != otherUser {
		t.Errorf("owner = %q, want %q", e.UserID, otherUser)
	}
}

// A duplicate costs no model call and therefore does not count.
func TestUpload_DuplicateDoesNotCount(t *testing.T) {
	s := newSetup()
	sum := sha256.Sum256([]byte(pdf))
	s.store.addExisting(testUser, hex.EncodeToString(sum[:]), "aaaaaaaaaaaaaaaaaaaaaaaa")
	_, _ = s.uploader.Upload(context.Background(), testUser, Upload{Data: []byte(pdf)})
	_, _ = s.uploader.UploadText(context.Background(), testUser, TextUpload{Text: "   "}) // invalid input
	if len(s.usage.users) != 0 {
		t.Errorf("counted %d uploads that cost nothing", len(s.usage.users))
	}
}

func TestUpload_DailyLimit(t *testing.T) {
	s := newSetup()
	s.usage.limit = 1
	if _, err := s.uploader.UploadText(context.Background(), testUser, TextUpload{Text: "erster Text"}); err != nil {
		t.Fatal(err)
	}
	_, err := s.uploader.UploadText(context.Background(), testUser, TextUpload{Text: "zweiter Text"})
	var le *core.LimitReachedError
	if !errors.As(err, &le) || le.Limit != core.LimitUploads {
		t.Fatalf("err = %v, want LimitReachedError uploads", err)
	}
	if calls, _ := s.reader.TextCalls(); calls != 1 {
		t.Errorf("model calls = %d, want 1: at the limit the model is not called", calls)
	}
	if len(s.store.entries) != 1 {
		t.Errorf("entries = %d, want 1", len(s.store.entries))
	}
}

// If counting fails (database down), the upload stops before the model.
func TestUpload_UsageErrorStopsBeforeTheModel(t *testing.T) {
	s := newSetup()
	s.usage.err = errDB
	if _, err := s.uploader.Upload(context.Background(), testUser, Upload{Data: []byte(pdf)}); !errors.Is(err, errDB) {
		t.Errorf("err = %v, want the database error", err)
	}
	if s.reader.Calls() != 0 {
		t.Error("model called without a counted request")
	}
}

func TestUpload_WithoutUser(t *testing.T) {
	s := newSetup()
	if _, err := s.uploader.Upload(context.Background(), "", Upload{Data: []byte(pdf)}); !errors.Is(err, core.ErrNoUser) {
		t.Errorf("file: err = %v, want ErrNoUser", err)
	}
	if _, err := s.uploader.UploadText(context.Background(), "", TextUpload{Text: "x"}); !errors.Is(err, core.ErrNoUser) {
		t.Errorf("text: err = %v, want ErrNoUser", err)
	}
	if len(s.store.log) != 0 {
		t.Errorf("store called without a user: %v", s.store.log)
	}
}

func TestNewUploader_RequiresUsage(t *testing.T) {
	defer func() {
		if recover() == nil {
			t.Error("NewUploader without a UsageCounter must panic: no upload without a limit")
		}
	}()
	NewUploader(newFakeStore(), &fake.Reader{}, &fake.Embedder{}, nil, nil, func() string { return "" })
}

// details.status (API.md 3.1): the duplicate names the status of the
// existing entry; a processing or failed entry counts as uploaded too.
func TestUpload_DuplicateNamesItsStatus(t *testing.T) {
	sum := sha256.Sum256([]byte(pdf))
	hash := hex.EncodeToString(sum[:])
	for _, status := range []core.EntryStatus{core.EntryProcessing, core.EntryFailed, core.EntryReady} {
		t.Run(string(status), func(t *testing.T) {
			s := newSetup()
			s.store.addExistingWithStatus(testUser, hash, "aaaaaaaaaaaaaaaaaaaaaaaa", status)
			_, err := s.uploader.Upload(context.Background(), testUser, Upload{Data: []byte(pdf)})
			var de *DuplicateError
			if !errors.As(err, &de) || de.EntryID != "aaaaaaaaaaaaaaaaaaaaaaaa" || de.Status != status {
				t.Fatalf("err = %+v, want DuplicateError with status %s", err, status)
			}
			if s.reader.Calls() != 0 || len(s.usage.users) != 0 {
				t.Error("a duplicate must not be read or counted")
			}
		})
	}
}

// A synchronous upload stores a ready entry (docs/API.md, section 2).
func TestUpload_SynchronousEntryIsReady(t *testing.T) {
	s := newSetup()
	e, err := s.uploader.Upload(context.Background(), testUser, Upload{Data: []byte(pdf), FileName: "befund.pdf"})
	if err != nil {
		t.Fatal(err)
	}
	if e.Status != core.EntryReady || e.Error != nil || e.ReviewedAt != nil {
		t.Errorf("status %q, error %v, reviewedAt %v; want ready, nil, nil", e.Status, e.Error, e.ReviewedAt)
	}
	if s.store.entries[0].Status != core.EntryReady {
		t.Errorf("stored status %q, want ready", s.store.entries[0].Status)
	}
}

// What a reading model says about the place of a value reaches the stored entry.
// A date that is no day costs only the date; the log names the field of the
// answer, never the value.
func TestUpload_FieldRowAndDateAreStored(t *testing.T) {
	var log bytes.Buffer
	old := slog.Default()
	slog.SetDefault(slog.New(slog.NewTextHandler(&log, nil)))
	t.Cleanup(func() { slog.SetDefault(old) })

	day, noDay := "2026-03-09", "GEHEIMER-TAG-42"
	x := extraction()
	x.Type = "doctor_letter"
	x.Facts = []core.ExtractedFact{
		{Value: "Kontrolle beim Hausarzt", Field: "next", Row: 1, Date: &day},
		{Value: "Ruhe", Field: "treatment", Row: 2, Date: &noDay},
	}
	s := newSetup()
	s.uploader.reader = &fake.Reader{Extraction: x}
	if _, err := s.uploader.Upload(context.Background(), testUser, Upload{Data: []byte(pdf)}); err != nil {
		t.Fatal(err)
	}
	facts := s.store.entries[0].Facts
	if len(facts) != 2 {
		t.Fatalf("facts %+v", facts)
	}
	if f := facts[0]; f.Name != "Nächster Termin" || f.Field != "next" || f.Row != 1 || f.Date == nil || *f.Date != day {
		t.Errorf("first value %+v", f)
	}
	if f := facts[1]; f.Name != "Behandlung" || f.Field != "treatment" || f.Row != 2 || f.Date != nil || f.Value != "Ruhe" {
		t.Errorf("second value %+v", f)
	}
	if !strings.Contains(log.String(), "facts[1].date") || strings.Contains(log.String(), noDay) {
		t.Errorf("log: %s", log.String())
	}
}

// The stored entry says which model read it and with which instruction, also if
// the second model stood in. An answer without a model (an older client) leaves
// it open.
func TestUpload_StoresHowItWasRead(t *testing.T) {
	x := extraction()
	x.Model, x.Instruction = "first-model", "0123456789ab"
	s := newSetup()
	s.reader.Extraction = x
	e, err := s.uploader.Upload(context.Background(), testUser, Upload{Data: []byte(pdf)})
	if err != nil {
		t.Fatal(err)
	}
	if r := s.store.entries[0].Reading; r == nil || r.Model != "first-model" || r.Instruction != "0123456789ab" || !r.At.Equal(e.ImportedAt) {
		t.Errorf("reading %+v, want the first model at %v", r, e.ImportedAt)
	}

	x.Model = "second-model"
	s = newSetup()
	s.reader.Err = llm.ErrUnavailable
	s = withSecond(s, &fake.Reader{Extraction: x})
	if _, err := s.uploader.Upload(context.Background(), testUser, Upload{Data: []byte(pdf)}); err != nil {
		t.Fatal(err)
	}
	if r := s.store.entries[0].Reading; r == nil || r.Model != "second-model" {
		t.Errorf("stand-in: reading %+v", r)
	}

	s = newSetup()
	if _, err := s.uploader.Upload(context.Background(), testUser, Upload{Data: []byte(pdf)}); err != nil || s.store.entries[0].Reading != nil {
		t.Errorf("%v, reading %+v, want none", err, s.store.entries[0].Reading)
	}
}

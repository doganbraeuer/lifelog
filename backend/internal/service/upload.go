// Package service contains the procedures of the backend (upload,
// questions, delete, correct). A service connects domain logic (core),
// models (llm) and storage, but knows neither HTTP nor MongoDB nor Gemini
// directly, only their interfaces. That is why it can be tested completely
// with fakes.
package service

import (
	"context"
	"crypto/sha256"
	"encoding/hex"
	"errors"
	"fmt"
	"log/slog"
	"strings"
	"time"

	"lifelog/backend/internal/core"
	"lifelog/backend/internal/llm"
	"lifelog/backend/internal/ocr"
)

// UploadStore is what the upload needs from the database. Implemented by
// store.Store. Every method takes the user: everything an upload stores
// carries the owner, and the duplicate check only looks at the user's own
// entries. GetEntry tells whether an entry was stored although SaveEntry
// failed (saveEntry); GetEntry, RetryEntry and RereadEntry are for reading an
// entry again (Retry).
type UploadStore interface {
	EntryByHash(ctx context.Context, userID, sha256 string) (id string, status core.EntryStatus, found bool, err error)
	SaveFile(ctx context.Context, userID, id, fileName, mimeType string, data []byte) error
	DeleteFile(ctx context.Context, userID, id string) error
	SaveChunks(ctx context.Context, userID string, chunks []core.Chunk) error
	DeleteChunks(ctx context.Context, userID, entryID string) error
	SaveOCR(ctx context.Context, userID, entryID string, r core.OCRResult) error
	DeleteOCR(ctx context.Context, userID, entryID string) error
	SaveEntry(ctx context.Context, userID string, e core.Entry) error
	GetEntry(ctx context.Context, userID, id string) (e core.Entry, found bool, err error)
	RetryEntry(ctx context.Context, userID, id string, now time.Time) (found bool, err error)
	RereadEntry(ctx context.Context, userID, id string, revision int, now time.Time) (found bool, err error)
}

// Upload is an uploaded file.
type Upload struct {
	Data     []byte
	FileName string
	Module   string // empty = default module
	// Background: mode=background (API.md 3.1, in the background). Accept
	// the file, store it with status processing and let the worker read it.
	Background bool
}

// TextUpload is an entered text (text import, API.md 3.1).
type TextUpload struct {
	Text       string // exactly as entered, not trimmed
	Module     string // empty = default module
	Background bool   // mode=background, as for Upload
}

// input is what file and text upload have in common after the input
// checks. read calls the matching model. text marks a text import: its
// values are checked against the entered text instead of OCR.
type input struct {
	userID   string
	module   string
	data     []byte // is stored and hashed
	fileName string
	mimeType string
	text     bool
	read     func(ctx context.Context) (core.Extraction, error)
	// second has the second reading model read the file (WithSecondReader);
	// nil for a text import, without a second model, or for a file it cannot
	// read (HEIC, an image over its size limit). secondValues reads only
	// the values for the cross-check (ValuesReader), or everything if the
	// model cannot.
	second       func(ctx context.Context) (core.Extraction, error)
	secondValues func(ctx context.Context) (core.Extraction, error)
	// secondLean: secondValues leaves out the full text (ValuesReader).
	secondLean bool
	// noRefund: an unavailable model does not give the upload back. The
	// worker sets it when it reads an entry again after a model wait: the
	// first failed attempt gave it back already, once is enough.
	noRefund bool
}

// DuplicateError: exactly this file already exists. EntryID names the
// existing entry, so the app can jump straight to it; Status is its status
// (details.status): a processing or failed entry counts as uploaded too.
type DuplicateError struct {
	EntryID string
	Status  core.EntryStatus
}

func (d *DuplicateError) Error() string { return "duplicate of entry " + d.EntryID }

// Is: errors.Is(err, core.ErrDuplicate) is also true for DuplicateError.
func (d *DuplicateError) Is(target error) bool { return target == core.ErrDuplicate }

// Uploader runs the upload (docs/API.md 3.1), synchronously or in the
// background. The steps that read a document (read) are the same for both;
// the UploadWorker calls them for the accepted entries.
type Uploader struct {
	store      UploadStore
	reader     llm.Reader
	embedder   llm.Embedder
	recognizer ocr.Recognizer // nil: OCR switched off, files stay unchecked
	usage      UsageCounter
	newID      func() string
	now        func() time.Time
	ocrTimeout time.Duration // of a synchronous upload: OCRTimeout; shorter in tests
	// storeTimeout is the constant of that name; shorter in tests.
	storeTimeout time.Duration
	// second is the second reading model (WithSecondReader); nil: none.
	second      DocumentReader
	secondModel string
	// consentOf returns the user's consent version; with it, the second
	// model only reads for users who agreed to minConsent or later
	// (RequireConsent). nil: no such check (tests).
	consentOf  func(ctx context.Context, userID string) (string, error)
	minConsent string
	// wake tells the worker that an entry was accepted or retried. Buffer
	// 1: one signal is enough however many arrive while it works; without
	// a worker (tests) the signal simply waits.
	wake chan struct{}
}

// NewUploader creates the service. newID assigns ObjectIds (store.NewID).
// rec reads the original for the verification; nil switches it off. usage
// counts the daily limit and is required: there is no upload without a
// limit (a limit of 0 is off, which Usage decides).
func NewUploader(s UploadStore, r llm.Reader, e llm.Embedder, rec ocr.Recognizer, usage UsageCounter, newID func() string) *Uploader {
	if usage == nil {
		panic("service: NewUploader needs a UsageCounter")
	}
	return &Uploader{store: s, reader: r, embedder: e, recognizer: rec, usage: usage, newID: newID, now: time.Now,
		ocrTimeout: OCRTimeout, storeTimeout: storeTimeout, wake: make(chan struct{}, 1)}
}

// WithSecondReader adds a second reading model from another provider (plan
// of 10.12., second AI), e.g. Claude next to Gemini. It does two things for
// files:
//
//   - Stand-in: if the first model is unavailable (overloaded), the second
//     reads the file, and the entry does not wait (ModelWaitDelays). Then
//     there is no cross-check, so a photo keeps its "!".
//   - Cross-check: for a photo or a scanned page, whose values OCR alone
//     does not confirm well enough, the second model reads the file too.
//     Values both read the same count as confirmed (core.CrossCheck,
//     core.ReviewReasons rule 3). A photo is read by both at the same time,
//     so the upload does not take longer, but only if OCR can read it; a
//     PDF only after its check showed a page without a text layer.
//
// model is the name stored with the cross-check. Call it before the worker
// starts.
func (u *Uploader) WithSecondReader(r DocumentReader, model string) {
	u.second, u.secondModel = r, model
}

// RequireConsent lets the second model read only for users whose consent
// version is the date minConsent ("2026-12-12") or a later date. The
// consent text names the provider of the second model; who has not agreed
// to it yet keeps Gemini alone. lookup returns the user's version, "" if
// none is recorded.
func (u *Uploader) RequireConsent(lookup func(ctx context.Context, userID string) (string, error), minConsent string) {
	u.consentOf, u.minConsent = lookup, minConsent
}

// secondAllowed: may the second model read this user's files? Without a
// consent check yes; if the lookup fails no (the entry then needs a
// review, nothing worse). The stored version must be a real date
// YYYY-MM-DD (core.CheckDate): PUT /me/consent accepts any text, and as
// text "v3" or "2026-12-32" would sort after "2026-12-12". Two valid dates
// in this form compare as strings in the order of the calendar.
func (u *Uploader) secondAllowed(ctx context.Context, userID string) bool {
	if u.consentOf == nil {
		return true
	}
	version, err := u.consentOf(ctx, userID)
	if err != nil {
		slog.Warn("consent version not read, no second model", "user", userID, "error", err)
		return false
	}
	if core.CheckDate(version) != nil || core.CheckDate(u.minConsent) != nil {
		return false
	}
	return version >= u.minConsent
}

// DocumentReader is the part of llm.Reader the second model needs: it
// only reads files, never texts.
type DocumentReader interface {
	ReadDocument(ctx context.Context, data []byte, mimeType string, rules core.ReadRules) (core.Extraction, error)
}

// ValuesReader can read only the values of a file, without its full text
// (claude.Claude.ReadValues): enough for the cross-check, and cheaper. If
// the second model has it, the cross-check uses it; standing in for the
// first model always reads everything.
type ValuesReader interface {
	ReadValues(ctx context.Context, data []byte, mimeType string, rules core.ReadRules) (core.Extraction, error)
}

// FileAccepter is a second model that cannot take every file the upload
// allows (claude.Claude.Accepts: an image over the Messages API's size
// limit). Such a file is not sent to it at all: no cross-check and no
// stand-in, as for HEIC.
type FileAccepter interface {
	Accepts(data []byte, mimeType string) bool
}

// secondReadable: the file types the second model can read. HEIC is not
// among them (OCR cannot read it either).
func secondReadable(mimeType string) bool {
	switch mimeType {
	case core.MimeJPEG, core.MimePNG, core.MimeWebP, core.MimePDF:
		return true
	}
	return false
}

// secondReads: may the second model read this file? Its type must be one
// it reads (secondReadable), and if it has limits of its own
// (FileAccepter), the file must be within them.
func (u *Uploader) secondReads(data []byte, mimeType string) bool {
	if !secondReadable(mimeType) {
		return false
	}
	if a, ok := u.second.(FileAccepter); ok {
		return a.Accepts(data, mimeType)
	}
	return true
}

// Reading the original (text layer or OCR) may take this long. It runs while
// the vision LLM reads, so usually it costs no extra time. If it takes longer,
// the entry is stored unchecked (ocr_failed); the upload never fails because
// of it.
//
//   - OCRTimeout: a synchronous upload, whose client waits.
//   - BackgroundOCRTimeout: where nobody waits, the worker and cmd/ocrcheck. A
//     scan of up to 10 pages (ocr.DefaultMaxPages) can need more than 30 s. It
//     is part of the sum in worker.go, entryTimeout.
const (
	OCRTimeout           = 30 * time.Second
	BackgroundOCRTimeout = 2 * time.Minute
)

// Limits of reading in a synchronous upload, from the start of the upload
// (API.md 3.1: a client waits at least 90 seconds). The models' own limits
// are longer (worker.go, entryTimeout) and would take the upload past 90 s,
// above all a second model that starts only after reading and embedding
// (the cross-check of a scanned PDF) or after a first model that gave up
// (stand-in).
//
//   - SyncReadLimit: the first model has its call canceled then, as if it
//     were unavailable. The embedding after it takes up to 20 s.
//   - SyncStandInLimit: a stand-in still reading has its call canceled
//     then, so the embedding still fits. The first model's error stays (503
//     MODEL_UNAVAILABLE, the upload is given back).
//   - SyncCrossCheckLimit: a cross-check still reading has its call
//     canceled then. The entry is stored without it and needs a review, as
//     when the second model fails.
//
// They end the model call, not the use of its answer: an answer that has
// arrived completely by then may still be decoded and kept. And they bound
// the reading, not the whole request: with them an upload normally
// ends within about 85 seconds of receiving the form if the database
// answers quickly.
//
// The worker (mode=background) has no client waiting and no such limit.
const (
	SyncReadLimit       = 50 * time.Second
	SyncStandInLimit    = 60 * time.Second
	SyncCrossCheckLimit = 80 * time.Second
)

// storeTimeout: time for storing an upload, from the original to the entry.
// It runs without the request's context (storing), so it needs a limit of
// its own. 30 s as for deleting (deleteTimeout): a file of 10 MB then needs
// about 3 Mbit/s to the database. A synchronous upload that has used all its
// time for reading (about 85 s, SyncCrossCheckLimit) still answers within
// the server's WriteTimeout (150 s, cmd/server), also if asking for the
// entry and cleaning up take all of cleanupTimeout each: 135 s.
const storeTimeout = 30 * time.Second

// cleanupTimeout: time for asking whether an entry was stored (saveEntry),
// and again for removing half-stored parts. Both run with a context of
// their own, because the time for storing may be over by then.
const cleanupTimeout = 10 * time.Second

// Upload uploads the user's file, has it read and stores everything.
//
//  1. Check module, size and type.
//  2. Compute the hash, check for a duplicate among the user's own entries,
//     BEFORE the model call.
//  3. Count the upload against the user's daily limit; from here on it
//     costs model calls. Given back if a model is then unavailable.
//  4. Have the vision LLM read it. At the same time, the second reader
//     reads the original (text layer or OCR, see verify).
//  5. Check the extraction (core.CheckExtraction).
//  6. Split the full text into chunks and embed them, then check the
//     values against what the second reader read (core.Verify).
//  7. Store file → chunks → words → entry, each with the owner. The entry
//     comes last; if a step fails, the parts already stored are removed
//     again. This way no half entry is left behind. Once begun, storing
//     runs to its end even if the app drops the connection (storing), and
//     nothing is removed before it is known that the entry is not stored
//     (saveEntry).
//
// With up.Background, steps 4 to 7 do not run in the request: after step 3
// the file and an entry with status processing are stored (accept), and the
// UploadWorker reads it later with the same steps.
//
// Errors: core.ErrNoUser, core.ErrUnknownModule, core.ErrFileEmpty,
// core.ErrFileTooLarge, core.ErrUnsupportedFileType, *DuplicateError,
// *core.LimitReachedError, core.ErrUnreadable, core.ErrInvalidExtraction,
// llm.ErrInvalidResponse, llm.ErrUnavailable or another (internal) error.
func (u *Uploader) Upload(ctx context.Context, userID string, up Upload) (core.Entry, error) {
	if userID == "" {
		return core.Entry{}, core.ErrNoUser
	}
	// 1. Check, without network and without database.
	module, err := core.CheckModule(up.Module)
	if err != nil {
		return core.Entry{}, err
	}
	mimeType, err := core.CheckFile(up.Data)
	if err != nil {
		return core.Entry{}, err
	}
	return u.process(ctx, u.fileInput(userID, module, up.Data, safeFileName(up.FileName), mimeType), up.Background, u.now())
}

// UploadText imports an entered text. The procedure is as in Upload, with
// three differences (API.md 3.1):
//
//   - Instead of size and type, core.CheckText checks the text (empty,
//     UTF-8, 100,000 characters).
//   - The UTF-8 bytes of the text are stored and hashed, as text.txt with
//     text/plain; charset=utf-8.
//   - The language model (Reader.ReadText) only returns date, issuer, type
//     and facts; it gets today's date for relative dates. The full text is
//     the entered text, unchanged, and a text always counts as readable.
//     Without a date the entry gets the day of its import
//     (core.ImportDate, documentDateSource "import").
//
// Errors: core.ErrNoUser, core.ErrUnknownModule, core.ErrFileEmpty,
// core.ErrTextNotUTF8, core.ErrTextTooLong, *DuplicateError,
// *core.LimitReachedError, core.ErrInvalidExtraction,
// llm.ErrInvalidResponse, llm.ErrUnavailable or an internal error.
func (u *Uploader) UploadText(ctx context.Context, userID string, up TextUpload) (core.Entry, error) {
	if userID == "" {
		return core.Entry{}, core.ErrNoUser
	}
	module, err := core.CheckModule(up.Module)
	if err != nil {
		return core.Entry{}, err
	}
	if err := core.CheckText(up.Text); err != nil {
		return core.Entry{}, err
	}
	// One time for the whole import: the model gets it as today, so
	// "gestern" in a note can be resolved (API.md 3.1), and the entry as its
	// import time. Read twice, the two could fall on either side of
	// midnight.
	now := u.now()
	return u.process(ctx, u.textInput(userID, module, up.Text, now), up.Background, now)
}

// fileInput is the input of a file: the vision LLM reads it.
func (u *Uploader) fileInput(userID, module string, data []byte, fileName, mimeType string) input {
	in := input{
		userID:   userID,
		module:   module,
		data:     data,
		fileName: fileName,
		mimeType: mimeType,
		read: func(ctx context.Context) (core.Extraction, error) {
			return u.reader.ReadDocument(ctx, data, mimeType, core.RulesFor(module))
		},
	}
	if u.second != nil && u.secondReads(data, mimeType) {
		in.second = func(ctx context.Context) (core.Extraction, error) {
			return u.second.ReadDocument(ctx, data, mimeType, core.RulesFor(module))
		}
		in.secondValues = in.second
		if vr, ok := u.second.(ValuesReader); ok {
			in.secondLean = true
			in.secondValues = func(ctx context.Context) (core.Extraction, error) {
				return vr.ReadValues(ctx, data, mimeType, core.RulesFor(module))
			}
		}
	}
	return in
}

// textInput is the input of a text import. now is the date the model
// resolves relative dates against: the time of the upload (the worker
// passes the import time of the accepted entry).
func (u *Uploader) textInput(userID, module, text string, now time.Time) input {
	return input{
		userID:   userID,
		module:   module,
		data:     []byte(text), // Go strings are UTF-8: exactly these bytes
		fileName: core.TextFileName,
		mimeType: core.MimeText,
		text:     true,
		read: func(ctx context.Context) (core.Extraction, error) {
			x, err := u.reader.ReadText(ctx, text, core.RulesFor(module), now)
			if err != nil {
				return core.Extraction{}, err
			}
			x.Readable = true
			x.FullText = text
			return x, nil
		},
	}
}

// inputOf rebuilds the input of an accepted entry from its stored original
// (the worker): a text import from text/plain, everything else as a file.
func (u *Uploader) inputOf(e core.Entry, data []byte) input {
	if e.File.MimeType == core.MimeText {
		return u.textInput(e.UserID, e.Module, string(data), e.ImportedAt)
	}
	return u.fileInput(e.UserID, e.Module, data, e.File.FileName, e.File.MimeType)
}

// process runs steps 2–7, the same for file and text; with background only
// steps 2 and 3, then accept. now is the time of the upload, read once by
// the caller: the import time of the entry.
func (u *Uploader) process(ctx context.Context, in input, background bool, now time.Time) (core.Entry, error) {
	// The real clock, not u.now: the limits become context deadlines.
	start := time.Now()
	hash, err := u.admit(ctx, in, now)
	if err != nil {
		return core.Entry{}, err
	}
	base := u.newEntry(in, hash, now)
	if background {
		return u.accept(ctx, base, in.data)
	}
	r, err := u.read(ctx, in, base, base.ImportedAt, u.syncLimits(start))
	if err != nil {
		return core.Entry{}, err
	}
	// 7. Store, entry last.
	if err := u.save(ctx, r.entry, r.chunks, r.words, in.data); err != nil {
		return core.Entry{}, err
	}
	return r.entry, nil
}

// admit runs steps 2 and 3 and returns the hash of the data. For a text the
// hash also covers the day of its import (core.LocalDay): the same short note
// on another day ("Blutdruck 130/85") is a new one.
func (u *Uploader) admit(ctx context.Context, in input, now time.Time) (hash string, err error) {
	// 2. Check for a duplicate before a model call costs anything. Only the
	// user's own entries count: another user's file is never a duplicate.
	data := in.data
	if in.text {
		data = append([]byte(core.LocalDay(now)+"\n"), data...)
	}
	sum := sha256.Sum256(data)
	hash = hex.EncodeToString(sum[:])
	if id, status, found, err := u.store.EntryByHash(ctx, in.userID, hash); err != nil {
		return "", err
	} else if found {
		return "", &DuplicateError{EntryID: id, Status: status}
	}

	// 3. Daily limit: the request is accepted, from here on it costs model
	// calls. Counted whether the upload succeeds or not, except when the
	// model is unavailable (refundIfUnavailable in read).
	if err := u.usage.Use(ctx, in.userID, core.LimitUploads); err != nil {
		return "", err
	}
	return hash, nil
}

// newEntry assigns the IDs (entry first, then file) and the metadata of a
// new entry: owner, module, import time and file. Milliseconds, because
// MongoDB stores times with that precision: the response and a later query
// then show the same.
func (u *Uploader) newEntry(in input, hash string, now time.Time) core.Entry {
	id := u.newID()
	fileID := u.newID()
	return core.Entry{
		ID:                 id,
		UserID:             in.userID,
		Module:             in.module,
		DocumentDateSource: core.DateSourceDocument,
		ImportedAt:         now.UTC().Truncate(time.Millisecond),
		Facts:              []core.Fact{},
		Corrections:        []core.Correction{},
		File: core.File{
			ID:       fileID,
			FileName: in.fileName,
			MimeType: in.mimeType,
			Size:     int64(len(in.data)),
			Sha256:   hash,
		},
	}
}

// accept stores the original and the entry with status processing, the
// fields as in docs/API.md, section 2: nothing read yet (type, date and
// issuer null, empty full text, no facts, unchecked/not_run). Then it wakes
// the worker. The entry comes after the file, so the worker always finds
// the original. If the entry cannot be stored, saveEntry decides what
// becomes of the file.
func (u *Uploader) accept(ctx context.Context, e core.Entry, data []byte) (core.Entry, error) {
	ctx, cancel, err := u.storing(ctx)
	if err != nil {
		return core.Entry{}, err
	}
	defer cancel()
	e.Status = core.EntryProcessing
	e.Verification = core.Unchecked(core.ReasonNotRun)
	if err := u.store.SaveFile(ctx, e.UserID, e.File.ID, e.File.FileName, e.File.MimeType, data); err != nil {
		u.cleanup(ctx, e, false)
		return core.Entry{}, err
	}
	if err := u.saveEntry(ctx, e, false); err != nil {
		return core.Entry{}, err
	}
	// Only IDs, never the file name or content.
	slog.Info("upload accepted", "entry", e.ID, "user", e.UserID)
	u.wakeWorker()
	return e, nil
}

// storing returns the context in which an upload is stored, from SaveFile to
// SaveEntry: from now on only storeTimeout ends it, no longer the client's
// connection (context.WithoutCancel, as in Deleter.Delete). Otherwise a
// client that goes away after the database stored the entry, but before it
// answered, would make SaveEntry fail, and the original of a stored entry
// would be removed.
//
// If the request is already over, storing returns its error and nothing is
// stored.
func (u *Uploader) storing(ctx context.Context) (context.Context, context.CancelFunc, error) {
	if err := ctx.Err(); err != nil {
		return nil, nil, err
	}
	ctx, cancel := context.WithTimeout(context.WithoutCancel(ctx), u.storeTimeout)
	return ctx, cancel, nil
}

// wakeWorker signals the worker without ever blocking.
func (u *Uploader) wakeWorker() {
	select {
	case u.wake <- struct{}{}:
	default: // a signal is already waiting
	}
}

// readResult is what steps 4–6 produce: the read entry, its chunks with
// embeddings, and the words to store for later checks (nil if none).
type readResult struct {
	entry  core.Entry
	chunks []core.Chunk
	words  *core.OCRResult
}

// readLimits: when a model call is canceled (SyncReadLimit; zero: never, the
// worker), and how long reading the original may take (OCRTimeout).
type readLimits struct {
	ocr        time.Duration
	first      time.Time
	standIn    time.Time
	crossCheck time.Time
	// allReadings: wait for the further readings of a scan (ocr.Rereader) up to
	// ocr. Otherwise they end when the models are done: a client waits.
	allReadings bool
}

// syncLimits: the limits of a synchronous upload that started at start.
func (u *Uploader) syncLimits(start time.Time) readLimits {
	return readLimits{ocr: u.ocrTimeout, first: start.Add(SyncReadLimit), standIn: start.Add(SyncStandInLimit), crossCheck: start.Add(SyncCrossCheckLimit)}
}

// until returns ctx ending at deadline, or ctx with only a cancel if
// deadline is zero.
func until(ctx context.Context, deadline time.Time) (context.Context, context.CancelFunc) {
	if deadline.IsZero() {
		return context.WithCancel(ctx)
	}
	return context.WithDeadline(ctx, deadline)
}

// refundUpload gives the upload back if the model was unavailable, unless
// in.noRefund (see input). It returns err unchanged.
func (u *Uploader) refundUpload(ctx context.Context, in input, err error) error {
	if in.noRefund {
		return err
	}
	return refundIfUnavailable(ctx, u.usage, in.userID, core.LimitUploads, err)
}

// read runs steps 4–6 for in and gives the result the ID, owner, import
// time and file of base. checkedAt is the time of the verification. The
// synchronous upload and the worker use exactly this function, with the
// same time limits for every model call; only the synchronous upload also
// cancels them earlier, at a time counted from its start (lim,
// SyncReadLimit), and has less time for reading the original (OCRTimeout).
// If the model is unavailable, the upload is given back to the daily limit
// (refundIfUnavailable). Nothing is stored here. A panic, here or in a
// goroutine whose result is needed here, is an error like any other.
func (u *Uploader) read(ctx context.Context, in input, base core.Entry, checkedAt time.Time, lim readLimits) (result readResult, err error) {
	defer func() {
		if perr := panicked(recover(), base.ID, "read"); perr != nil {
			result, err = readResult{}, perr
		}
	}()
	module := in.module
	if in.second != nil && !u.secondAllowed(ctx, in.userID) {
		// Not agreed to the consent that names the second provider.
		in.second, in.secondValues = nil, nil
	}

	// 4. Read. The second reader starts first and runs at the same time as
	// the vision LLM, so the upload does not take longer. If reading fails
	// before its result is needed, the deferred cancel stops it.
	ocrCtx, cancelOCR := context.WithTimeout(ctx, lim.ocr)
	defer cancelOCR()
	ocrDone, enough := u.startOCR(ocrCtx, in, base.ID)
	defer enough()
	// The second model reads a photo at the same time (WithSecondReader).
	secondCtx, cancelSecond := until(ctx, lim.crossCheck)
	defer cancelSecond()
	secondDone := u.startSecond(secondCtx, in, base.ID)

	firstCtx, cancelFirst := until(ctx, lim.first)
	defer cancelFirst()
	extraction, err := in.read(firstCtx)
	readBySecond := false
	if errors.Is(err, llm.ErrUnavailable) && in.second != nil {
		// Stand-in: the first model is overloaded, the second one reads
		// everything. A reading already running is used if it is complete;
		// one without the full text (secondLean) is stopped and the file
		// read again in full. If the second model fails too, the first
		// model's error stays, so the worker waits and tries again
		// (ModelWaitDelays). In a synchronous upload its call is canceled
		// at lim.standIn.
		standInCtx, cancelStandIn := until(ctx, lim.standIn)
		defer cancelStandIn()
		var out secondOutcome
		if secondDone != nil && !in.secondLean {
			select {
			case out = <-secondDone:
				raise(out.err)
			case <-standInCtx.Done():
				out = secondOutcome{err: standInCtx.Err()}
			}
		} else {
			cancelSecond()
			x, serr := in.second(standInCtx)
			out = secondOutcome{x, serr}
		}
		if out.err == nil {
			slog.Warn("first model unavailable, second model read the entry", "entry", base.ID, "model", u.secondModel)
			extraction, err, readBySecond = out.extraction, nil, true
		} else {
			slog.Warn("first and second model unavailable", "entry", base.ID, "error", out.err)
		}
	}
	if err != nil {
		return readResult{}, u.refundUpload(ctx, in, err)
	}

	// 5. Check. Only field names go into the log, never values (health data).
	entry, missing, err := core.CheckExtraction(extraction, module)
	if len(missing) > 0 {
		slog.Warn("fields missing in the extraction", "fields", missing)
	}
	if err != nil {
		var xe *core.ExtractionError
		if errors.As(err, &xe) {
			slog.Warn("invalid extraction", "field", xe.Field, "reason", xe.Reason)
		}
		return readResult{}, err
	}

	// 6. Chunks and embeddings.
	texts := core.SplitIntoChunks(entry.FullText, core.ChunkMaxChars)
	vectors, err := u.embedder.EmbedChunks(ctx, texts)
	if err != nil {
		return readResult{}, u.refundUpload(ctx, in, err)
	}
	if len(vectors) != len(texts) {
		return readResult{}, fmt.Errorf("%d embeddings for %d chunks: %w",
			len(vectors), len(texts), llm.ErrInvalidResponse)
	}

	entry.ID = base.ID
	entry.UserID = base.UserID
	entry.Status = core.EntryReady // read completely
	entry.ImportedAt = base.ImportedAt
	entry.File = base.File
	if extraction.Model != "" {
		entry.Reading = &core.Reading{Model: extraction.Model, Instruction: extraction.Instruction, At: checkedAt}
	}
	if in.text {
		// A text without a date (e.g. a voice note "Blutdruck 130 zu 85")
		// gets the day of its import, marked as such; a file keeps null
		// (API.md 3.1). Before the verification, which skips this date.
		core.ImportDate(&entry)
	}

	// Check the values. Only now wait for the second reader: it has had
	// all the time of the model calls.
	var words *core.OCRResult
	var more <-chan ocrOutcome
	entry.Verification, words, more = u.verify(entry, in, ocrDone, checkedAt)
	// checkAgain checks with the further readings of a scan, if there are any.
	checkAgain := func() {
		if more == nil {
			return
		}
		if !lim.allReadings {
			enough()
		}
		all := <-more
		raise(all.err)
		if len(all.result.More) > 0 {
			entry.Verification, words = verificationFrom(entry, all.result, nil, checkedAt)
		}
		more = nil
	}
	if words == nil {
		checkAgain() // the first reading found no text
	}
	compared := false
	var second core.Entry
	if !readBySecond && words != nil {
		checkCtx, cancelCheck := until(ctx, lim.crossCheck)
		defer cancelCheck()
		if second, compared = u.crossCheck(checkCtx, in, entry, secondDone); compared {
			// Check again with the cross-check: values OCR did not find but
			// both models read the same count as confirmed.
			entry.Verification = u.verifyCompared(entry, second, *words, checkedAt)
		}
	}
	checkAgain()
	if compared && words != nil {
		// Only now, with all readings: a name both models spell differently is the
		// one the original shows.
		if facts, n := core.PrintedNames(entry, second, *words, checkedAt); n > 0 {
			slog.Info("names as the original prints them", "entry", entry.ID, "names", n)
			entry.Facts = facts
			entry.Verification = u.verifyCompared(entry, second, *words, checkedAt)
		}
	}
	// Only IDs and counts, never values or the file name.
	slog.Info("verification", "entry", entry.ID, "user", in.userID,
		"status", entry.Verification.Status, "reason", entry.Verification.Reason,
		"source", entry.Verification.Source, "confirmed", entry.Verification.Confirmed,
		"total", entry.Verification.Total)
	chunks := make([]core.Chunk, len(texts))
	for i, t := range texts {
		chunks[i] = core.Chunk{
			EntryID: entry.ID, Module: module, Position: i + 1, Text: t, Embedding: vectors[i],
		}
	}
	return readResult{entry: entry, chunks: chunks, words: words}, nil
}

// secondOutcome is what the second reading model returned.
type secondOutcome struct {
	extraction core.Extraction
	err        error
}

// startSecond lets the second model read a photo while the first one
// reads (cross-check without extra time). nil for everything else: a PDF
// is only read by it if its check needs it (crossCheck), a text never, and
// a photo not if no OCR can read it (ocrCanRead): it then stays unchecked,
// and crossCheck never compares. Standing in for an overloaded first model
// does not need this reading; it calls in.second itself. Buffered, so the
// goroutine never blocks. Its panic arrives as the error of the outcome (raise).
func (u *Uploader) startSecond(ctx context.Context, in input, entryID string) <-chan secondOutcome {
	if in.second == nil || in.mimeType == core.MimePDF || !u.ocrCanRead(in.mimeType) {
		return nil
	}
	done := make(chan secondOutcome, 1)
	go func() {
		var out secondOutcome
		defer func() {
			if perr := panicked(recover(), entryID, "second model"); perr != nil {
				out.err = perr
			}
			done <- out
		}()
		out.extraction, out.err = in.secondValues(ctx)
	}()
	return done
}

// ocrCanRead: can the OCR read a file of this type? No without a recognizer
// (OCR_ENGINE=none). A recognizer that knows its programs says so itself
// (ocr.Pipeline.CanRead: false if Tesseract is missing); any other is
// assumed to read everything.
func (u *Uploader) ocrCanRead(mimeType string) bool {
	if u.recognizer == nil {
		return false
	}
	if r, ok := u.recognizer.(interface{ CanRead(mimeType string) bool }); ok {
		return r.CanRead(mimeType)
	}
	return true
}

// awaitValues returns the second model's reading of the values: the one
// already running (done), or a new call if none runs.
func (u *Uploader) awaitValues(ctx context.Context, in input, done <-chan secondOutcome) secondOutcome {
	if done != nil {
		out := <-done
		raise(out.err)
		return out
	}
	x, err := in.secondValues(ctx)
	return secondOutcome{x, err}
}

// verifyCompared checks the entry with its comparison to the second reading. Only
// counts go into the log, never values.
func (u *Uploader) verifyCompared(e, second core.Entry, words core.OCRResult, now time.Time) core.Verification {
	c := core.CompareReadings(e, second, u.secondModel)
	slog.Info("cross-check", "entry", e.ID, "model", c.Model, "agreed", len(c.Agreed), "extra", c.Extra)
	e.Verification.CrossCheck = &c
	return core.Verify(e, words, now)
}

// crossCheck returns the second model's reading to compare the entry with, if the
// entry needs it: a file whose values were found by OCR (photo, scanned
// page). A PDF with a text layer is exact enough on its own. ok is false if there
// is no second model or it failed: the entry then needs a review as
// before. Only field names go into the log, never values.
func (u *Uploader) crossCheck(ctx context.Context, in input, e core.Entry, done <-chan secondOutcome) (second core.Entry, ok bool) {
	v := e.Verification
	if in.second == nil || v.Status != core.VerificationChecked ||
		(v.Source != core.SourceOCR && v.Source != core.SourceMixed) {
		return core.Entry{}, false
	}
	out := u.awaitValues(ctx, in, done)
	if out.err != nil {
		slog.Warn("second model failed, no cross-check", "entry", e.ID, "error", out.err)
		return core.Entry{}, false
	}
	// Read without its full text (ValuesReader): CheckExtraction needs
	// one, also to see whether the document names a material
	// (core.Context.Named). The first model's: one text for both readings.
	if strings.TrimSpace(out.extraction.FullText) == "" {
		out.extraction.FullText = e.FullText
	}
	// The fields depend on the kind. If the second model sees another one, its
	// values are still compared as those of the kind the entry has.
	if core.TypeAllowed(in.module, out.extraction.Type) {
		out.extraction.Type = e.Type
	}
	second, _, err := core.CheckExtraction(out.extraction, in.module)
	if err != nil {
		var xe *core.ExtractionError
		if errors.As(err, &xe) {
			slog.Warn("second model: invalid extraction, no cross-check", "entry", e.ID, "field", xe.Field, "reason", xe.Reason)
		} else {
			slog.Warn("second model: no cross-check", "entry", e.ID, "error", err)
		}
		return core.Entry{}, false
	}
	return second, true
}

// ocrOutcome is the result of the second reader: its first reading, and where
// the outcome with all readings arrives (nil if there are no further ones). That
// one has an error only after a panic.
type ocrOutcome struct {
	result core.OCRResult
	err    error
	more   <-chan ocrOutcome
}

// startOCR starts reading the original in its own goroutine and returns
// the channel its result arrives on. nil for a text import or if OCR is
// switched off. The channels are buffered, so the goroutine never blocks,
// even if nobody waits for it anymore (failed upload). enough ends the further
// readings of a scan (ocr.Rereader); those done so far count. A panic arrives as the
// error of the outcome that was being read (raise).
func (u *Uploader) startOCR(ctx context.Context, in input, entryID string) (done <-chan ocrOutcome, enough context.CancelFunc) {
	if in.text || u.recognizer == nil {
		return nil, func() {}
	}
	moreCtx, enough := context.WithCancel(ctx)
	first := make(chan ocrOutcome, 1)
	go func() {
		var out ocrOutcome // what is being read, and next is where it goes
		next := first
		defer func() {
			if perr := panicked(recover(), entryID, "original"); perr != nil {
				out = ocrOutcome{err: perr}
			}
			next <- out
		}()
		rereader, ok := u.recognizer.(ocr.Rereader)
		if !ok {
			out.result, out.err = u.recognizer.Recognize(ctx, in.data, in.mimeType)
			return
		}
		r, again, err := rereader.First(ctx, in.data, in.mimeType)
		if err != nil {
			out.err = err
			return
		}
		more := make(chan ocrOutcome, 1)
		first <- ocrOutcome{result: r, more: more}
		next = more
		out.result = again(moreCtx)
	}()
	return first, enough
}

// verify checks the values (docs/API.md, verification). For a file it
// waits for the second reader; the time limit of its context ends the
// wait. If reading failed, the entry is unchecked with the matching reason;
// the upload goes on. words is what to store for later checks (PATCH), nil
// if there is nothing to store. more is where the result with the further
// readings arrives, nil if there are none. now is the time of the check.
func (u *Uploader) verify(e core.Entry, in input, ocrDone <-chan ocrOutcome, now time.Time) (v core.Verification, words *core.OCRResult, more <-chan ocrOutcome) {
	if in.text {
		return core.VerifyText(e, now), nil, nil
	}
	if ocrDone == nil {
		return core.Unchecked(core.ReasonOCRUnavailable), nil, nil
	}
	out := <-ocrDone
	raise(out.err)
	v, words = verificationFrom(e, out.result, out.err, now)
	return v, words, out.more
}

// verificationFrom turns what the second reader returned into the
// verification, for the upload and for filling in old entries (Verifier).
// If reading failed, the entry is unchecked with the matching reason; an
// entry checked before keeps its cross-check (core.UncheckedAfter). words
// is what to store for later checks; nil if nothing was read.
func verificationFrom(e core.Entry, r core.OCRResult, err error, now time.Time) (v core.Verification, words *core.OCRResult) {
	if err != nil {
		reason := ocr.Reason(err)
		// The errors of Poppler and Tesseract name the program and its
		// message, never document content.
		slog.Warn("reading the original failed, entry stays unchecked", "reason", reason, "error", err)
		return core.UncheckedAfter(e.Verification, reason), nil
	}
	v = core.Verify(e, r, now)
	if v.Status != core.VerificationChecked {
		return v, nil // no text: nothing worth storing
	}
	return v, &r
}

// save is step 7 of a synchronous upload: it stores the original, the
// chunks, the words (if any) and the entry, in this order.
func (u *Uploader) save(ctx context.Context, e core.Entry, chunks []core.Chunk, words *core.OCRResult, data []byte) error {
	ctx, cancel, err := u.storing(ctx)
	if err != nil {
		return err
	}
	defer cancel()
	if err := u.store.SaveFile(ctx, e.UserID, e.File.ID, e.File.FileName, e.File.MimeType, data); err != nil {
		u.cleanup(ctx, e, false)
		return err
	}
	if err := u.store.SaveChunks(ctx, e.UserID, chunks); err != nil {
		u.cleanup(ctx, e, true)
		return err
	}
	if words != nil {
		if err := u.store.SaveOCR(ctx, e.UserID, e.ID, *words); err != nil {
			u.cleanup(ctx, e, true)
			return err
		}
	}
	return u.saveEntry(ctx, e, true)
}

// saveEntry stores the entry, the last step of accept and save, and removes
// the parts stored before (cleanup) if it could not be stored. An error of
// the store does not prove that: the network can break, or storeTimeout end,
// after the database stored the entry and before it answered. So saveEntry
// first asks for the entry, with a context of its own:
//
//   - It is there (same ID and owner): the upload succeeded, nil.
//   - It is not there: cleanup, and the error stays.
//   - core.ErrDuplicate: the entry with this hash is asked for. Usually the
//     same user uploaded the same file at the same time and was faster:
//     cleanup, and a *DuplicateError names that entry, as in step 2. If it is
//     this very entry, the upload succeeded, nil.
//   - No answer: nothing is deleted, and the error stays. Parts without an
//     entry are the smaller harm: nobody sees them, and they are deleted
//     with the account.
//
// If the insert reaches the database only after the answer "not there", the
// entry stays without the parts cleanup removed, until the user deletes it
// and uploads the file again.
func (u *Uploader) saveEntry(ctx context.Context, e core.Entry, withChunks bool) error {
	err := u.store.SaveEntry(ctx, e.UserID, e)
	if err == nil {
		return nil
	}

	askCtx, cancel := context.WithTimeout(context.WithoutCancel(ctx), cleanupTimeout)
	defer cancel()
	var stored bool
	var askErr error
	if errors.Is(err, core.ErrDuplicate) {
		id, status, found, ferr := u.store.EntryByHash(askCtx, e.UserID, e.File.Sha256)
		stored, askErr = found && id == e.ID, ferr
		if found && !stored {
			err = &DuplicateError{EntryID: id, Status: status}
		}
	} else {
		_, stored, askErr = u.store.GetEntry(askCtx, e.UserID, e.ID)
	}

	switch {
	case askErr != nil:
		// Only IDs. The cause is in err, which the API logs.
		slog.Error("upload: not known whether the entry is stored, nothing deleted",
			"entry", e.ID, "file", e.File.ID, "user", e.UserID)
		return err
	case stored:
		slog.Warn("upload: the entry is stored, although storing it returned an error",
			"entry", e.ID, "user", e.UserID)
		return nil
	}
	u.cleanup(ctx, e, withChunks)
	return err
}

// cleanup removes the file and (if already stored) the chunks and words of
// a failed upload. The file is also deleted after an error in SaveFile: GridFS may
// already have written some pieces. If cleaning up fails, it is logged; the
// entry itself does not exist, so the app sees nothing half-done.
func (u *Uploader) cleanup(ctx context.Context, e core.Entry, withChunks bool) {
	ctx, cancel := context.WithTimeout(context.WithoutCancel(ctx), cleanupTimeout)
	defer cancel()

	if withChunks {
		if err := u.store.DeleteChunks(ctx, e.UserID, e.ID); err != nil {
			slog.Error("cleanup: chunks not deleted", "entry", e.ID, "error", err)
		}
		// Also if they were never stored: deleting nothing is no error.
		if err := u.store.DeleteOCR(ctx, e.UserID, e.ID); err != nil {
			slog.Error("cleanup: ocr words not deleted", "entry", e.ID, "error", err)
		}
	}
	if err := u.store.DeleteFile(ctx, e.UserID, e.File.ID); err != nil {
		slog.Error("cleanup: file not deleted", "file", e.File.ID, "error", err)
	}
}

// safeFileName turns the name at upload into a safe display name: without
// path and control characters, at most 200 characters, never empty. The
// fallback "dokument" is shown in the app, so it stays German.
func safeFileName(name string) string {
	if i := strings.LastIndexAny(name, `/\`); i >= 0 {
		name = name[i+1:]
	}
	name = strings.Map(func(r rune) rune {
		if r < 0x20 || r == 0x7f {
			return -1
		}
		return r
	}, name)
	name = strings.TrimSpace(name)
	if r := []rune(name); len(r) > 200 {
		name = string(r[:200])
	}
	if name == "" {
		return "dokument"
	}
	return name
}

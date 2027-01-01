package service

import (
	"context"
	"io"
	"time"

	"lifelog/backend/internal/core"
	"lifelog/backend/internal/ocr"
)

// VerifyStore is what filling in the verification needs from the database.
// Implemented by store.Store. Every method filters by the owner of the
// entry (core.Entry.UserID).
type VerifyStore interface {
	GetEntry(ctx context.Context, userID, id string) (e core.Entry, found bool, err error)
	OpenFile(ctx context.Context, userID, fileID string) (content io.ReadCloser, length int64, err error)
	// SaveCheck stores the verification and the words (if not nil)
	// together, or nothing, and only if the entry is ready and still has
	// revision; found is false if not, or if it no longer exists.
	SaveCheck(ctx context.Context, userID, entryID string, revision int, v core.Verification, words *core.OCRResult) (found bool, err error)
}

// Verifier checks entries that are already stored, e.g. those from before
// 2026-11-11 (cmd/ocrcheck). It uses the same rules as the upload, but reads
// the original from the database. No model is called.
type Verifier struct {
	store      VerifyStore
	recognizer ocr.Recognizer // nil: files become unchecked/ocr_unavailable
	now        func() time.Time
	timeout    time.Duration
}

func NewVerifier(s VerifyStore, rec ocr.Recognizer) *Verifier {
	return &Verifier{store: s, recognizer: rec, now: time.Now, timeout: BackgroundOCRTimeout}
}

// NeedsCheck: the entry was never checked (stored before verification
// existed, or a seed entry).
func NeedsCheck(e core.Entry) bool {
	return e.Verification.Status != core.VerificationChecked && e.Verification.Reason == core.ReasonNotRun
}

// Check reads the entry's original and checks its current values,
// including corrections. It writes nothing; Save does. The error is only
// for the database (e.g. the original file is missing); a failed OCR gives
// an unchecked verification, as on upload.
func (v *Verifier) Check(ctx context.Context, e core.Entry) (core.Verification, *core.OCRResult, error) {
	now := v.now().UTC().Truncate(time.Millisecond)
	data, err := readOriginal(ctx, v.store, e.UserID, e.File.ID)
	if err != nil {
		return core.Verification{}, nil, err
	}
	if e.File.MimeType == core.MimeText {
		// The stored text is the full text, unchanged (API.md 3.1).
		return core.VerifyText(e, now), nil, nil
	}
	if v.recognizer == nil {
		// The cross-check made at upload stays (core.UncheckedAfter).
		return core.UncheckedAfter(e.Verification, core.ReasonOCRUnavailable), nil, nil
	}
	ctx, cancel := context.WithTimeout(ctx, v.timeout)
	defer cancel()
	r, err := v.recognizer.Recognize(ctx, data, e.File.MimeType)
	ver, words := verificationFrom(e, r, err, now)
	return ver, words, nil
}

// Save stores the verification of the entry and the words (if any) it was
// computed from, together (store.SaveCheck): an entry that names a check
// has its words, and the words of a check that is not stored are not
// stored either. ver must have been computed from e as read: nothing is
// stored unless the entry is ready and still has e.Revision (API.md 4,
// concurrent corrections), so a check never overwrites a correction or a
// check made in the meantime, nor the check of an entry being read again.
//
// If nothing is stored, the entry is read again: deleted in the meantime
// gives core.ErrEntryNotFound, changed in the meantime (a correction,
// another check, being read again) ErrEntryChanged. Either way the stored
// words stay those of the check before, which the entry's verification and
// its next correction refer to; there is nothing to clean up.
func (v *Verifier) Save(ctx context.Context, e core.Entry, ver core.Verification, words *core.OCRResult) error {
	saved, err := v.store.SaveCheck(ctx, e.UserID, e.ID, e.Revision, ver, words)
	if err != nil || saved {
		return err
	}
	_, found, err := v.store.GetEntry(ctx, e.UserID, e.ID)
	if err != nil {
		return err
	}
	if found {
		return ErrEntryChanged
	}
	return core.ErrEntryNotFound
}

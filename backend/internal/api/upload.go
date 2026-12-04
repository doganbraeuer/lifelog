package api

import (
	"context"
	"errors"
	"io"
	"log/slog"
	"mime/multipart"
	"net/http"
	"strings"

	"lifelog/backend/internal/core"
	"lifelog/backend/internal/llm"
	"lifelog/backend/internal/service"
)

// Error codes for the upload (API.md 3.1).
const (
	CodeInvalidRequest      = "INVALID_REQUEST"
	CodeFileMissing         = "FILE_MISSING"
	CodeDuplicate           = "DUPLICATE"
	CodeFileTooLarge        = "FILE_TOO_LARGE"
	CodeUnsupportedFileType = "UNSUPPORTED_FILE_TYPE"
	CodeUnreadable          = "UNREADABLE"
	CodeExtractionFailed    = "EXTRACTION_FAILED"
	CodeModelUnavailable    = "MODEL_UNAVAILABLE"
)

// formOverhead: room for the form overhead (boundaries, headers, field
// module) in addition to the file. If the file itself is over 10 MB,
// core.CheckFile reports that precisely; anything beyond breaks off while
// reading.
const formOverhead = 1 << 20 // 1 MiB

// Uploader runs the upload or text import. Implemented by service.Uploader.
type Uploader interface {
	Upload(ctx context.Context, userID string, u service.Upload) (core.Entry, error)
	UploadText(ctx context.Context, userID string, u service.TextUpload) (core.Entry, error)
}

// uploadKind: file upload or text import. Only decides the error messages.
type uploadKind int

const (
	kindFile uploadKind = iota
	kindText
)

// uploadHandler answers POST /api/v1/entries (API.md 3.1). Everything is
// stored for the logged-in user.
func uploadHandler(u Uploader) http.HandlerFunc {
	return func(w http.ResponseWriter, r *http.Request) {
		user, ok := requireUser(w, r)
		if !ok {
			return
		}
		r.Body = http.MaxBytesReader(w, r.Body, core.MaxFileBytes+formOverhead)

		// maxMemory as large as the allowed request: the whole form stays in
		// memory. Otherwise Go stores large files as temporary files on disk,
		// and health documents should not lie around there.
		if err := r.ParseMultipartForm(core.MaxFileBytes + formOverhead); err != nil {
			var tooLarge *http.MaxBytesError
			switch {
			case errors.As(err, &tooLarge):
				writeError(w, http.StatusRequestEntityTooLarge, CodeFileTooLarge, "Die Datei ist größer als 10 MB.", nil)
			case errors.Is(err, http.ErrNotMultipart):
				writeError(w, http.StatusBadRequest, CodeInvalidRequest,
					"Bitte die Datei als multipart/form-data im Feld file schicken.", nil)
			default:
				writeError(w, http.StatusBadRequest, CodeInvalidRequest, "Das Formular ist nicht lesbar.", nil)
			}
			return
		}
		defer func() { _ = r.MultipartForm.RemoveAll() }()

		// mode (API.md 3.1): wait (default, synchronous) or background
		// (202, the worker reads it).
		var background bool
		switch firstValue(r.MultipartForm.Value["mode"]) {
		case "", modeWait:
		case modeBackground:
			background = true
		default:
			writeError(w, http.StatusBadRequest, CodeInvalidRequest,
				"Unbekannter Modus. Erlaubt sind wait und background.", map[string]any{"field": "mode", "reason": core.FieldReasonUnknownValue})
			return
		}

		files := r.MultipartForm.File["file"]
		texts := r.MultipartForm.Value["text"]
		// Empty or only whitespace counts as missing (API.md 3.1).
		hasText := len(texts) > 0 && strings.TrimSpace(texts[0]) != ""
		module := firstValue(r.MultipartForm.Value["module"])
		switch {
		case len(texts) > 1:
			writeError(w, http.StatusBadRequest, CodeInvalidRequest, "Bitte genau einen Text schicken.", nil)
			return
		case len(files) > 0 && hasText:
			writeError(w, http.StatusBadRequest, CodeInvalidRequest,
				"Bitte entweder eine Datei oder einen Text schicken, nicht beides.", nil)
			return
		case hasText:
			// The text goes on unchanged, not trimmed.
			entry, err := u.UploadText(r.Context(), user.ID, service.TextUpload{Text: texts[0], Module: module, Background: background})
			writeUploadResult(w, r, entry, err, kindText, module)
			return
		case len(files) == 0 && len(texts) == 1:
			writeError(w, http.StatusBadRequest, CodeFileMissing, "Bitte einen Text eingeben.", nil)
			return
		case len(files) == 0:
			writeError(w, http.StatusBadRequest, CodeFileMissing, "Bitte eine Datei auswählen.", nil)
			return
		case len(files) > 1:
			writeError(w, http.StatusBadRequest, CodeInvalidRequest, "Bitte genau eine Datei schicken.", nil)
			return
		}

		data, err := readFile(files[0])
		if err != nil {
			writeInternalError(w, r, err)
			return
		}
		entry, err := u.Upload(r.Context(), user.ID, service.Upload{
			Data: data, FileName: files[0].Filename, Module: module, Background: background,
		})
		writeUploadResult(w, r, entry, err, kindFile, module)
	}
}

// Values of the form field mode (API.md 3.1).
const (
	modeWait       = "wait"
	modeBackground = "background"
)

// writeUploadResult: 201 with Location and the read entry, 202 with
// Location and the entry in its processing form (mode=background), or the
// matching error.
func writeUploadResult(w http.ResponseWriter, r *http.Request, entry core.Entry, err error, kind uploadKind, module string) {
	if err != nil {
		writeUploadError(w, r, err, kind, module)
		return
	}
	status := http.StatusCreated
	if entry.Status == core.EntryProcessing {
		status = http.StatusAccepted
	}
	w.Header().Set("Location", "/api/v1/entries/"+entry.ID)
	writeJSON(w, status, entryToJSON(entry))
}

// writeUploadError maps every error of the service to the code from
// API.md 3.1.
func writeUploadError(w http.ResponseWriter, r *http.Request, err error, kind uploadKind, module string) {
	var duplicate *service.DuplicateError
	var limit *core.LimitReachedError
	switch {
	case errors.As(err, &limit):
		writeLimitReached(w, limit)
	case kind == kindText && errors.Is(err, core.ErrFileEmpty):
		writeError(w, http.StatusBadRequest, CodeFileMissing, "Bitte einen Text eingeben.", nil)
	case errors.Is(err, core.ErrTextNotUTF8):
		writeError(w, http.StatusBadRequest, CodeInvalidRequest,
			"Der Text ist kein gültiges UTF-8.", map[string]any{"field": "text", "reason": core.FieldReasonInvalidFormat})
	case errors.Is(err, core.ErrTextTooLong):
		writeError(w, http.StatusRequestEntityTooLarge, CodeFileTooLarge,
			"Der Text ist länger als 100 000 Zeichen.", map[string]any{"maxChars": core.MaxTextChars})
	case kind == kindText && errors.As(err, &duplicate):
		writeError(w, http.StatusConflict, CodeDuplicate, "Diesen Text hast du schon importiert.",
			duplicateDetails(duplicate))
	case errors.Is(err, core.ErrUnknownModule):
		writeError(w, http.StatusBadRequest, CodeInvalidRequest,
			"Unbekanntes Modul. Im Prototyp gibt es nur health.",
			map[string]any{"field": "module", "reason": core.FieldReasonUnknownValue, "value": module})
	case errors.Is(err, core.ErrFileEmpty):
		writeError(w, http.StatusBadRequest, CodeFileMissing, "Die Datei ist leer.", nil)
	case errors.Is(err, core.ErrFileTooLarge):
		writeError(w, http.StatusRequestEntityTooLarge, CodeFileTooLarge, "Die Datei ist größer als 10 MB.", nil)
	case errors.Is(err, core.ErrUnsupportedFileType):
		writeError(w, http.StatusUnsupportedMediaType, CodeUnsupportedFileType,
			"Dieser Dateityp wird nicht unterstützt. Erlaubt sind JPEG, PNG, HEIC, WebP und PDF.", nil)
	case errors.As(err, &duplicate):
		writeError(w, http.StatusConflict, CodeDuplicate, "Diese Datei hast du schon hochgeladen.",
			duplicateDetails(duplicate))
	// The texts of these three are those of a failed entry too (core.EntryError).
	case errors.Is(err, core.ErrUnreadable):
		writeEntryError(w, http.StatusUnprocessableEntity, core.EntryErrorUnreadable)
	case errors.Is(err, core.ErrInvalidExtraction), errors.Is(err, llm.ErrInvalidResponse):
		slog.Warn("extraction failed", "error", err)
		writeEntryError(w, http.StatusBadGateway, core.EntryErrorExtractionFailed)
	case errors.Is(err, llm.ErrUnavailable):
		slog.Warn("model unavailable", "error", err)
		writeEntryError(w, http.StatusServiceUnavailable, core.EntryErrorModelUnavailable)
	case errors.Is(err, context.Canceled):
		// The app dropped the connection; nobody reads the response anymore.
		slog.Info("upload canceled")
	default:
		writeInternalError(w, r, err)
	}
}

// duplicateDetails: the existing entry and its status (API.md 3.1). An
// entry that is still processing or failed counts as uploaded too.
func duplicateDetails(d *service.DuplicateError) map[string]any {
	return map[string]any{"entryId": d.EntryID, "status": string(core.StatusOrReady(d.Status))}
}

// writeEntryError answers with the code and message a failed entry would
// carry (core.EntryError), so a synchronous upload and the worker say the
// same.
func writeEntryError(w http.ResponseWriter, status int, e core.EntryError) {
	writeError(w, status, e.Code, e.Message, nil)
}

func readFile(fh *multipart.FileHeader) ([]byte, error) {
	f, err := fh.Open()
	if err != nil {
		return nil, err
	}
	defer f.Close()
	// Read one byte more than allowed, so core.CheckFile recognizes "too
	// large" instead of checking a truncated file.
	return io.ReadAll(io.LimitReader(f, core.MaxFileBytes+1))
}

func firstValue(values []string) string {
	if len(values) == 0 {
		return ""
	}
	return values[0]
}

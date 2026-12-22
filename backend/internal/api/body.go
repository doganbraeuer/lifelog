package api

import (
	"errors"
	"io"
	"log/slog"
	"net/http"
	"os"
	"time"

	"lifelog/backend/internal/core"
)

// CodeUploadTimeout: the form of an upload or a transcription did not
// arrive completely within UploadBodyTimeout (API.md 3.1, 3.9).
const CodeUploadTimeout = "UPLOAD_TIMEOUT"

const messageUploadTimeout = "Die Übertragung hat zu lange gedauert. Bitte noch einmal versuchen."

// UploadBodyTimeout: how long the form of POST /entries and POST
// /transcriptions may take to arrive. Every other request must arrive
// within the server's ReadTimeout. 10 MB in 5 minutes is about 0.3 Mbit/s.
const UploadBodyTimeout = 5 * time.Minute

// errBodyTimeout: the read deadline ended before the form was complete.
var errBodyTimeout = errors.New("form not received in time")

// parseForm reads the multipart form of an upload or a transcription. The
// read deadline of the connection is moved to timeout from now, so a slow
// connection gets more time than the server's ReadTimeout. When the form
// has been read (or reading failed), the write deadline starts again from
// the server's WriteTimeout: the time to read the document and answer
// begins after the body, not before it.
//
// If the form is incomplete because of the deadline, the error is
// errBodyTimeout, whatever the parser says: a deadline in the middle of a
// part header reaches it as a cut-off line, which it reports as malformed.
//
// maxMemory as large as the allowed request: the whole form stays in
// memory. Otherwise Go stores large files as temporary files on disk, and
// health documents should not lie around there.
func parseForm(w http.ResponseWriter, r *http.Request, timeout time.Duration) error {
	rc := http.NewResponseController(w)
	if err := rc.SetReadDeadline(time.Now().Add(timeout)); err != nil {
		// Only a writer without a connection (httptest.ResponseRecorder)
		// cannot; the server's own limit then stays.
		slog.Debug("read deadline not set", "error", err)
	}
	body := &deadlineBody{ReadCloser: r.Body}
	r.Body = http.MaxBytesReader(w, body, core.MaxFileBytes+formOverhead)
	err := r.ParseMultipartForm(core.MaxFileBytes + formOverhead)
	if srv, ok := r.Context().Value(http.ServerContextKey).(*http.Server); ok && srv.WriteTimeout > 0 {
		_ = rc.SetWriteDeadline(time.Now().Add(srv.WriteTimeout))
	}
	if err != nil && body.timedOut {
		return errBodyTimeout
	}
	return err
}

// deadlineBody is a request body that remembers whether a Read ended at the
// connection's read deadline.
type deadlineBody struct {
	io.ReadCloser
	timedOut bool
}

func (b *deadlineBody) Read(p []byte) (int, error) {
	n, err := b.ReadCloser.Read(p)
	if errors.Is(err, os.ErrDeadlineExceeded) {
		b.timedOut = true
	}
	return n, err
}

// writeUploadTimeout answers 503 UPLOAD_TIMEOUT. Nothing was stored or
// counted: both happen only after the whole form was read.
func writeUploadTimeout(w http.ResponseWriter, route string) {
	slog.Info("upload body timeout", "route", route)
	writeError(w, http.StatusServiceUnavailable, CodeUploadTimeout, messageUploadTimeout, nil)
}

// bodyTimeout: the deadline for the form, UploadBodyTimeout unless set.
func bodyTimeout(d time.Duration) time.Duration {
	if d <= 0 {
		return UploadBodyTimeout
	}
	return d
}

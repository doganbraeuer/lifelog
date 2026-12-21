package api

import (
	"bufio"
	"bytes"
	"encoding/json"
	"fmt"
	"io"
	"net"
	"net/http"
	"net/http/httptest"
	"os"
	"strings"
	"testing"
	"time"

	speechfake "lifelog/backend/internal/speech/fake"
)

// The body of an upload or a transcription may take longer than the
// server's ReadTimeout (BodyTimeout); every other route keeps that limit.
// Most of these tests run a real server, because the deadlines are those of
// the connection, and send the form in small pieces.

const (
	testReadTimeout = 200 * time.Millisecond
	testBodyTimeout = time.Second

	// testWriteTimeout has a wide margin, so that a slow machine still
	// sends its answer. shortWriteTimeout is only for the test that the
	// write deadline starts again after the form.
	testWriteTimeout  = 10 * time.Second
	shortWriteTimeout = 2 * testReadTimeout
)

// bodyServer starts the router behind a real server with the short
// testReadTimeout and the given WriteTimeout.
func bodyServer(t *testing.T, deps Dependencies, writeTimeout time.Duration) *httptest.Server {
	t.Helper()
	// Load the local time zone now. Otherwise the first log line does it,
	// between the end of the form and the answer: about 50 ms on Windows,
	// on a busy machine more than shortWriteTimeout.
	_ = time.Now().Local().Hour()
	deps.BodyTimeout = testBodyTimeout
	srv := httptest.NewUnstartedServer(NewRouter(withTestUser(deps)))
	srv.Config.ReadTimeout = testReadTimeout
	srv.Config.WriteTimeout = writeTimeout
	srv.Start()
	t.Cleanup(srv.Close)
	return srv
}

// pdfBytes: a synthetic PDF of a few kilobytes, so the form arrives in
// many pieces.
func pdfBytes() []byte {
	return append([]byte("%PDF-1.7\n"), make([]byte, 4096)...)
}

// sendSlowly sends r to srv: the header at once, the body in 20 pieces
// spread over d.
func sendSlowly(t *testing.T, srv *httptest.Server, r *http.Request, d time.Duration) (status int, code string) {
	t.Helper()
	return send(t, srv, r, func(conn net.Conn, body []byte) {
		const pieces = 20
		step := len(body)/pieces + 1
		for i := 0; i < len(body); i += step {
			time.Sleep(d / pieces)
			if _, err := conn.Write(body[i:min(i+step, len(body))]); err != nil {
				return // the server has answered and closed
			}
		}
	})
}

// send sends r to srv over its own connection: the header at once, the body
// with write. It reads the answer while the body is still being sent, as a
// client does that gets an early answer.
func send(t *testing.T, srv *httptest.Server, r *http.Request, write func(conn net.Conn, body []byte)) (status int, code string) {
	t.Helper()
	body, err := io.ReadAll(r.Body)
	if err != nil {
		t.Fatal(err)
	}
	addr := srv.Listener.Addr().String()
	conn, err := net.Dial("tcp", addr)
	if err != nil {
		t.Fatal(err)
	}
	defer conn.Close()
	if _, err := fmt.Fprintf(conn, "POST %s HTTP/1.1\r\nHost: %s\r\nAuthorization: Bearer %s\r\n"+
		"Content-Type: %s\r\nContent-Length: %d\r\n\r\n",
		r.URL.Path, addr, testToken, r.Header.Get("Content-Type"), len(body)); err != nil {
		t.Fatal(err)
	}
	go write(conn, body)
	resp, err := http.ReadResponse(bufio.NewReader(conn), nil)
	if err != nil {
		t.Fatalf("no response: %v", err)
	}
	defer resp.Body.Close()
	var e struct {
		Error struct {
			Code string `json:"code"`
		} `json:"error"`
	}
	_ = json.NewDecoder(resp.Body).Decode(&e)
	return resp.StatusCode, e.Error.Code
}

func TestUploadBody_PastDeadline(t *testing.T) {
	u := &fakeUploader{entry: fullEntry()}
	srv := bodyServer(t, Dependencies{DB: fakePinger{}, Uploader: u}, testWriteTimeout)
	r := form(t, map[string][]byte{"befund.pdf": pdfBytes()}, nil)

	status, code := sendSlowly(t, srv, r, 2*testBodyTimeout)
	if status != http.StatusServiceUnavailable || code != CodeUploadTimeout {
		t.Errorf("got %d %s, want 503 %s", status, code, CodeUploadTimeout)
	}
	if u.upload != nil {
		t.Error("the uploader was called with an incomplete form")
	}
}

func TestUploadBody_SlowButInTime(t *testing.T) {
	u := &fakeUploader{entry: fullEntry()}
	srv := bodyServer(t, Dependencies{DB: fakePinger{}, Uploader: u}, shortWriteTimeout)
	r := form(t, map[string][]byte{"befund.pdf": pdfBytes()}, nil)

	// Longer than ReadTimeout and WriteTimeout, shorter than BodyTimeout.
	status, code := sendSlowly(t, srv, r, testBodyTimeout/2)
	if status != http.StatusCreated {
		t.Errorf("got %d %s, want 201", status, code)
	}
}

func TestTranscribeBody_PastDeadline(t *testing.T) {
	f := &speechfake.Transcriber{}
	srv := bodyServer(t, Dependencies{DB: fakePinger{}, Transcriber: f}, testWriteTimeout)

	status, code := sendSlowly(t, srv, audioForm(t, "audio", m4a), 2*testBodyTimeout)
	if status != http.StatusServiceUnavailable || code != CodeUploadTimeout {
		t.Errorf("got %d %s, want 503 %s", status, code, CodeUploadTimeout)
	}
	if f.Calls() != 0 {
		t.Error("the transcriber was called with an incomplete form")
	}
}

// The form stops in the middle of its first part header. The multipart
// parser reports such a line as malformed and not as a timeout; the answer
// is 503 all the same, never 400.
func TestUploadBody_StopsInPartHeader(t *testing.T) {
	u := &fakeUploader{entry: fullEntry()}
	srv := bodyServer(t, Dependencies{DB: fakePinger{}, Uploader: u}, testWriteTimeout)
	r := form(t, map[string][]byte{"befund.pdf": pdfBytes()}, nil)

	status, code := send(t, srv, r, func(conn net.Conn, body []byte) {
		cut := bytes.Index(body, []byte("Content-Disposition")) + len("Content-")
		_, _ = conn.Write(body[:cut])
	})
	if status != http.StatusServiceUnavailable || code != CodeUploadTimeout {
		t.Errorf("got %d %s, want 503 %s", status, code, CodeUploadTimeout)
	}
	if u.upload != nil {
		t.Error("the uploader was called with an incomplete form")
	}
}

// deadlineReader fails as a connection does at its read deadline.
type deadlineReader struct{}

func (deadlineReader) Read([]byte) (int, error) {
	return 0, &net.OpError{Op: "read", Net: "tcp", Err: os.ErrDeadlineExceeded}
}

// Wherever in the form the deadline falls, the answer is 503.
func TestFormBody_DeadlineAfterEveryByte(t *testing.T) {
	for _, c := range []struct {
		name string
		form *http.Request
		ok   int // status of the complete form
	}{
		{"entries", form(t, map[string][]byte{"a.pdf": []byte("%PDF-1.7 kurz")}, map[string]string{"module": "health"}), http.StatusCreated},
		{"transcriptions", audioForm(t, "audio", m4a), http.StatusOK},
	} {
		t.Run(c.name, func(t *testing.T) {
			body, err := io.ReadAll(c.form.Body)
			if err != nil {
				t.Fatal(err)
			}
			answer := func(body io.Reader) (rec *httptest.ResponseRecorder, called bool) {
				u, f := &fakeUploader{entry: fullEntry()}, &speechfake.Transcriber{}
				r := httptest.NewRequest(http.MethodPost, c.form.URL.Path, body)
				r.Header.Set("Content-Type", c.form.Header.Get("Content-Type"))
				rec = httptest.NewRecorder()
				NewRouter(withTestUser(Dependencies{DB: fakePinger{}, Uploader: u, Transcriber: f})).ServeHTTP(rec, authorized(r))
				return rec, u.upload != nil || f.Calls() > 0
			}
			var wrong []int
			for n := range body {
				rec, called := answer(io.MultiReader(bytes.NewReader(body[:n]), deadlineReader{}))
				if rec.Code != http.StatusServiceUnavailable || !strings.Contains(rec.Body.String(), CodeUploadTimeout) || called {
					wrong = append(wrong, n)
				}
			}
			if len(wrong) > 0 {
				t.Errorf("not 503 %s at %d of %d cuts: %v", CodeUploadTimeout, len(wrong), len(body), wrong)
			}
			if rec, called := answer(bytes.NewReader(body)); rec.Code != c.ok || !called {
				t.Errorf("complete form: %d, want %d", rec.Code, c.ok)
			}
			// A form that is really broken, without a deadline, stays 400.
			broken := bytes.Replace(body, []byte("Content-Disposition:"), []byte("Content-Disposition"), 1)
			rec, _ := answer(bytes.NewReader(broken))
			checkError(t, rec, http.StatusBadRequest, CodeInvalidRequest)
			rec, _ = answer(bytes.NewReader(body[:len(body)/2]))
			checkError(t, rec, http.StatusBadRequest, CodeInvalidRequest)
		})
	}
}

// Every other route keeps the short limit: a login body that arrives after
// ReadTimeout is not read.
func TestOtherRouteBody_KeepsReadTimeout(t *testing.T) {
	srv := bodyServer(t, Dependencies{DB: fakePinger{}}, testWriteTimeout)
	r := httptest.NewRequest(http.MethodPost, "/api/v1/auth/login",
		strings.NewReader(`{"username":"tester01","password":"`+testPassword+`"}`))
	r.Header.Set("Content-Type", "application/json")

	status, _ := sendSlowly(t, srv, r, 2*testReadTimeout+testBodyTimeout/2)
	if status == http.StatusOK {
		t.Error("login body read after ReadTimeout")
	}
}

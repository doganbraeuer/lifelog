package api

import (
	"context"
	"encoding/json"
	"errors"
	"net/http"
	"net/http/httptest"
	"sync"
	"testing"
	"time"

	"go.mongodb.org/mongo-driver/v2/bson"

	"lifelog/backend/internal/core"
	"lifelog/backend/internal/llm/fake"
	"lifelog/backend/internal/service"
)

// goneStore is a memData whose SaveEntry (called once) keeps the entry and
// then waits until the client has ended the request. Like the MongoDB
// driver, it returns the error of its context if that is over by then.
type goneStore struct {
	*memData
	kept        chan struct{} // closed once the entry is stored
	requestOver chan struct{} // closed once the server knows that the client is gone
}

func (s *goneStore) SaveEntry(ctx context.Context, userID string, e core.Entry) error {
	if err := s.memData.SaveEntry(ctx, userID, e); err != nil {
		return err
	}
	close(s.kept)
	<-s.requestOver
	return ctx.Err()
}

// The client ends the request while the database stores the entry, over a
// real connection: the entry keeps its original, and sending the file again
// is a duplicate that names it (API.md 3.1).
func TestUpload_ClientEndsRequestWhileStoring(t *testing.T) {
	const wait = 10 * time.Second // only a guard, nothing here takes long
	for _, mode := range []string{modeBackground, modeWait} {
		t.Run(mode, func(t *testing.T) {
			store := &goneStore{memData: newMemData(), kept: make(chan struct{}), requestOver: make(chan struct{})}
			reader := &fake.Reader{Extraction: core.Extraction{
				Readable: true, Type: "lab_report", FullText: "Hämoglobin 14,2 g/dl",
				Facts: []core.ExtractedFact{{Name: "Hämoglobin", Value: "14,2", Unit: ptr("g/dl")}},
			}}
			uploader := service.NewUploader(store, reader, &fake.Embedder{}, nil, noLimits{},
				func() string { return bson.NewObjectID().Hex() })
			router := NewRouter(withTestUser(Dependencies{DB: fakePinger{}, Uploader: uploader}))
			answered := make(chan struct{}, 2)
			var watch sync.Once // only the first request
			srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
				watch.Do(func() {
					go func() {
						<-r.Context().Done()
						close(store.requestOver)
					}()
				})
				router.ServeHTTP(w, r)
				answered <- struct{}{}
			}))
			defer srv.Close()

			send := func(ctx context.Context) (*http.Response, error) {
				r := authorized(form(t, map[string][]byte{"befund.pdf": pdfBytes()}, map[string]string{"mode": mode}))
				req, err := http.NewRequestWithContext(ctx, http.MethodPost, srv.URL+"/api/v1/entries", r.Body)
				if err != nil {
					t.Fatal(err)
				}
				req.Header, req.ContentLength = r.Header, r.ContentLength
				return srv.Client().Do(req)
			}

			ctx, leave := context.WithTimeout(context.Background(), wait)
			defer leave()
			go func() {
				select {
				case <-store.kept:
					leave()
				case <-ctx.Done():
				}
			}()
			resp, err := send(ctx)
			if err == nil {
				resp.Body.Close()
				t.Fatalf("status %d, want no answer: the client should have ended the request", resp.StatusCode)
			}
			if !errors.Is(err, context.Canceled) {
				t.Fatalf("err = %v, want context.Canceled", err)
			}
			select {
			case <-answered:
			case <-time.After(wait):
				t.Fatal("the server did not finish the request")
			}

			store.mu.Lock()
			if len(store.entries) != 1 {
				t.Fatalf("%d entries stored, want 1", len(store.entries))
			}
			var e core.Entry
			for _, e = range store.entries {
			}
			if got := store.files[e.File.ID]; string(got.data) != string(pdfBytes()) || got.owner != e.UserID {
				t.Errorf("original of the entry: %d bytes, want %d (%d files stored)", len(got.data), len(pdfBytes()), len(store.files))
			}
			chunks := len(store.chunks)
			store.mu.Unlock()
			if want := mode == modeWait; (chunks > 0) != want {
				t.Errorf("%d chunks stored, want some: %v", chunks, want)
			}

			resp, err = send(context.Background())
			if err != nil {
				t.Fatal(err)
			}
			defer resp.Body.Close()
			var body struct {
				Error struct {
					Code    string         `json:"code"`
					Details map[string]any `json:"details"`
				} `json:"error"`
			}
			if err := json.NewDecoder(resp.Body).Decode(&body); err != nil {
				t.Fatal(err)
			}
			if resp.StatusCode != http.StatusConflict || body.Error.Code != CodeDuplicate || body.Error.Details["entryId"] != e.ID {
				t.Errorf("second request: %d %s %v, want 409 DUPLICATE with entryId %s", resp.StatusCode, body.Error.Code, body.Error.Details, e.ID)
			}
		})
	}
}

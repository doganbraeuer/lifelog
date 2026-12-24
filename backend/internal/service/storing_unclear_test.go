package service

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"log/slog"
	"maps"
	"testing"

	"lifelog/backend/internal/core"
)

// Storing an upload when SaveEntry returns an error: the entry may be there
// all the same, so the upload asks before it deletes anything. The four
// ways to upload and the store are those of storing_test.go.

// errNetwork is what the driver returns when a connection breaks. The text
// stands for something that must not get into the log.
var errNetwork = errors.New("connection reset while sending befund_2024_03.pdf")

// The database keeps the entry, but the caller gets an error: the network
// broke before the answer. The entry is there, so the upload succeeded.
func TestStoring_AnswerLost(t *testing.T) {
	for _, c := range uploadCases {
		t.Run(c.name, func(t *testing.T) {
			b, s := newStoring()
			s.lost["SaveEntry"] = errNetwork

			e, err := c.upload(context.Background(), b.uploader)
			if err != nil {
				t.Fatalf("err = %v, want the stored entry (entries %d, files %d)", err, len(b.store.entries), len(b.store.files))
			}
			c.wantStored(t, b, e)
			c.wantDuplicate(t, b, e.ID)
		})
	}
}

// The unique index reports a duplicate, and the entry it means is the one
// just stored (its first answer was lost, and the insert was sent again).
func TestStoring_DuplicateOfItself(t *testing.T) {
	for _, c := range uploadCases {
		t.Run(c.name, func(t *testing.T) {
			b, s := newStoring()
			s.lost["SaveEntry"] = core.ErrDuplicate

			e, err := c.upload(context.Background(), b.uploader)
			if err != nil {
				t.Fatalf("err = %v, want the stored entry (entries %d, files %d)", err, len(b.store.entries), len(b.store.files))
			}
			c.wantStored(t, b, e)
		})
	}
}

// The entry could not be stored, and the store says so when asked:
// everything stored before is removed, and the error stays.
func TestStoring_EntryNotThere(t *testing.T) {
	for _, c := range uploadCases {
		t.Run(c.name, func(t *testing.T) {
			b, _ := newStoring()
			b.store.setErr("SaveEntry", errNetwork)

			if _, err := c.upload(context.Background(), b.uploader); !errors.Is(err, errNetwork) {
				t.Errorf("err = %v, want the error of SaveEntry", err)
			}
			if !b.store.isEmpty() {
				t.Error("something is still stored")
			}
			if len(b.uploader.wake) != 0 {
				t.Error("the worker was woken for nothing")
			}
			if _, refunded := b.usage.counts(); refunded != 0 {
				t.Errorf("refunded %d, want 0", refunded)
			}
		})
	}
}

// Neither storing the entry nor asking for it gets an answer: nothing is
// deleted, because the entry may be there. The error of SaveEntry stays,
// and the log names only IDs.
func TestStoring_NotKnown(t *testing.T) {
	for _, tt := range []struct {
		name string
		// entry: did the database keep the entry?
		entry bool
		err   error
		// question is the store call that asks for the entry.
		question string
	}{
		{"the entry is there", true, errNetwork, "GetEntry"},
		{"the entry is not there", false, errNetwork, "GetEntry"},
		{"duplicate", true, core.ErrDuplicate, "EntryByHash"},
	} {
		for _, c := range uploadCases {
			t.Run(tt.name+", "+c.name, func(t *testing.T) {
				var log bytes.Buffer
				old := slog.Default()
				slog.SetDefault(slog.New(slog.NewJSONHandler(&log, nil)))
				t.Cleanup(func() { slog.SetDefault(old) })

				b, s := newStoring()
				if tt.entry {
					s.lost["SaveEntry"] = tt.err
				} else {
					b.store.setErr("SaveEntry", tt.err)
				}
				// Not earlier: the upload asks for the hash at its start too.
				s.after["SaveFile"] = func() { b.store.setErr(tt.question, errNetwork) }

				if _, err := c.upload(context.Background(), b.uploader); !errors.Is(err, tt.err) {
					t.Errorf("err = %v, want the error of SaveEntry", err)
				}
				// The IDs of the upload: the entry's first, then the file's.
				e := core.Entry{ID: "000000000000000000000001", File: core.File{ID: "000000000000000000000002"}}
				c.wantParts(t, b, e)
				if _, ok := b.store.snapshot(e.ID); ok != tt.entry {
					t.Errorf("entry stored: %v, want %v", ok, tt.entry)
				}
				wantOnlyIDs(t, &log, map[string]string{"entry": e.ID, "file": e.File.ID, "user": testUser})
			})
		}
	}
}

// wantOnlyIDs: the log has exactly one error, and besides time, level and
// message it carries exactly ids.
func wantOnlyIDs(t *testing.T, log *bytes.Buffer, ids map[string]string) {
	t.Helper()
	n := 0
	for line := range bytes.Lines(log.Bytes()) {
		var attrs map[string]string
		if err := json.Unmarshal(line, &attrs); err != nil || attrs["level"] != "ERROR" {
			continue // counts and numbers of the verification
		}
		n++
		if attrs["msg"] == "" {
			t.Error("log line without a message")
		}
		for _, k := range []string{"time", "level", "msg"} {
			delete(attrs, k)
		}
		if !maps.Equal(attrs, ids) {
			t.Errorf("log line has %v, want only %v", attrs, ids)
		}
	}
	if n != 1 {
		t.Errorf("%d errors in the log, want 1: %s", n, log)
	}
}

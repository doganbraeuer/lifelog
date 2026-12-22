package main

import (
	"bytes"
	"context"
	"errors"
	"slices"
	"strings"
	"testing"

	"go.mongodb.org/mongo-driver/v2/bson"

	"lifelog/backend/internal/core"
)

// fakeAccounts records the calls in their order and fails the ones named in
// fail. It is also the standard output, to record when a password is
// printed.
type fakeAccounts struct {
	bytes.Buffer
	calls []string
	fail  map[string]error
	audit []core.AuditEntry
}

func (f *fakeAccounts) call(name string) error {
	f.calls = append(f.calls, name)
	return f.fail[name]
}

func (f *fakeAccounts) Write(p []byte) (int, error) {
	if strings.Contains(string(p), "shown only this once") {
		f.calls = append(f.calls, "print password")
	}
	return f.Buffer.Write(p)
}

func (f *fakeAccounts) ResetPassword(_ context.Context, _, _ string, _ bool) (bool, error) {
	return true, f.call("reset")
}

func (f *fakeAccounts) DeleteOtherSessions(context.Context, string, string, int) (int64, error) {
	return 2, f.call("sessions")
}

func (f *fakeAccounts) WriteAudit(_ context.Context, e core.AuditEntry) error {
	f.audit = append(f.audit, e)
	return f.call("audit")
}

var testUser = core.User{ID: "6727a1f3c2b4e5d6f7a8b9c0", Username: "tester01", Role: core.RoleUser}

// testSession: a session with f as audit log and standard output. warn is
// standard error.
func testSession(f *fakeAccounts) (s *session, warn *bytes.Buffer) {
	warn = &bytes.Buffer{}
	return &session{auditLog: f, database: "test", operator: "tester@pc", ctx: context.Background(),
		out: f, warn: warn}, warn
}

// sessionAccounts also keeps the sessions, and deletes them like the store.
// afterReset runs between the new password and the clean-up.
type sessionAccounts struct {
	*fakeAccounts
	user       core.User
	sessions   []core.Session
	afterReset func()
}

func (a *sessionAccounts) ResetPassword(context.Context, string, string, bool) (bool, error) {
	a.user.PasswordVersion++
	a.user.PasswordSessionID = ""
	a.afterReset()
	return true, nil
}

func (a *sessionAccounts) DeleteSessionsOfUser(_ context.Context, userID string) (int64, error) {
	return a.deleteSessions(func(s core.Session) bool { return s.UserID == userID }), nil
}

func (a *sessionAccounts) DeleteOtherSessions(_ context.Context, userID, keepID string, version int) (int64, error) {
	if _, err := bson.ObjectIDFromHex(keepID); err != nil {
		return 0, err // the store refuses it too
	}
	return a.deleteSessions(func(s core.Session) bool {
		return s.UserID == userID && s.ID != keepID && s.PasswordVersion < version
	}), nil
}

func (a *sessionAccounts) deleteSessions(match func(core.Session) bool) int64 {
	before := len(a.sessions)
	a.sessions = slices.DeleteFunc(a.sessions, match)
	return int64(before - len(a.sessions))
}

// Somebody who knows the new password early (--password-stdin) can log in
// before the clean-up, and a second reset can come in between: only the
// sessions of older passwords are deleted.
func TestResetPassword_KeepsNewerSessions(t *testing.T) {
	a := &sessionAccounts{fakeAccounts: &fakeAccounts{}, user: testUser}
	a.user.PasswordVersion = 3
	a.user.PasswordSessionID = "made the last change"
	add := func(id, userID string, version int) {
		a.sessions = append(a.sessions, core.Session{ID: id, UserID: userID, PasswordVersion: version})
	}
	add("current password", testUser.ID, 3)
	add("made the last change", testUser.ID, 2)
	add("without a version", testUser.ID, 0)
	add("other account", "6727a1f3c2b4e5d6f7a8b9c1", 0)
	a.afterReset = func() {
		add("new password", testUser.ID, 4)
		add("later reset", testUser.ID, 5)
	}

	s, warn := testSession(a.fakeAccounts)
	if err := s.resetPassword(a, a.user, "hash", "h4Pq8sZt2kXw", true); err != nil {
		t.Fatal(err)
	}
	var left []string
	for _, s := range a.sessions {
		left = append(left, s.ID)
	}
	if want := []string{"other account", "new password", "later reset"}; !slices.Equal(left, want) {
		t.Errorf("sessions after the clean-up = %q, want %q", left, want)
	}
	if !strings.Contains(a.String(), "; 3 old session(s) deleted.") || warn.Len() > 0 {
		t.Errorf("output = %q, standard error = %q; want 3 deleted sessions, no warning", a.String(), warn)
	}
}

func TestResetPassword(t *testing.T) {
	const password = "h4Pq8sZt2kXw"
	// No word about who is logged in: a login with the new password may
	// already be.
	const warning = "Warning: the old sessions were not deleted (connection reset). They are refused all the same.\n"
	inOrder := []string{"reset", "sessions", "print password", "audit"}
	cases := map[string]struct {
		fail    map[string]error
		calls   []string
		printed bool
		err     string // "" = none
		warning string
	}{
		"all steps": {nil, inOrder, true, "", ""},
		// The old password no longer works, so the new one must be shown,
		// and the reset stands in the audit log.
		"sessions not deleted": {map[string]error{"sessions": errors.New("connection reset")},
			inOrder, true, "", warning},
		"sessions and audit log": {map[string]error{"sessions": errors.New("connection reset"), "audit": errors.New("timeout")},
			inOrder, true, "done, but the audit log entry failed: timeout", warning},
		"password not stored": {map[string]error{"reset": errors.New("timeout")},
			[]string{"reset"}, false, "timeout", ""},
	}
	for name, c := range cases {
		t.Run(name, func(t *testing.T) {
			f := &fakeAccounts{fail: c.fail}
			s, warn := testSession(f)
			err := s.resetPassword(f, testUser, "hash", password, true)
			if got := errText(err); got != c.err {
				t.Errorf("err = %q, want %q", got, c.err)
			}
			if !slices.Equal(f.calls, c.calls) {
				t.Errorf("steps = %v, want %v", f.calls, c.calls)
			}
			if strings.Contains(f.String(), password) != c.printed {
				t.Errorf("password printed = %v, want %v: %s", !c.printed, c.printed, f.String())
			}
			if warn.String() != c.warning {
				t.Errorf("standard error = %q\nwant             %q", warn, c.warning)
			}
			if len(f.audit) > 0 && (f.audit[0].Action != core.AuditResetPassword || f.audit[0].TargetUsername != "tester01") {
				t.Errorf("audit entry = %+v", f.audit[0])
			}
		})
	}
}

func errText(err error) string {
	if err == nil {
		return ""
	}
	return err.Error()
}

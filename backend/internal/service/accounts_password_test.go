package service

import (
	"bytes"
	"context"
	"errors"
	"log/slog"
	"strings"
	"testing"
	"time"

	"lifelog/backend/internal/auth"
	"lifelog/backend/internal/core"
)

// A new password ends every session of an older one, also when the change
// overlaps with a login, a second change or a reset, and when deleting the
// old sessions fails.

const (
	newPasswordA = "Sonnenblume am Mönchsberg"
	newPasswordB = "Kastanie am Kapuzinerberg"
)

// loginAs logs in and returns the token.
func (f *accountsFixture) loginAs(t *testing.T, password string) string {
	t.Helper()
	res, err := f.login(t, "tester01", password)
	if err != nil {
		t.Fatal(err)
	}
	return res.Token
}

// change changes the password as a request with this token would.
func (f *accountsFixture) change(t *testing.T, token, current, newPassword string) error {
	t.Helper()
	u, sessionID, err := f.accounts.Authenticate(context.Background(), token)
	if err != nil {
		t.Fatalf("before the change: %v", err)
	}
	return f.accounts.ChangePassword(context.Background(), u, sessionID, current, newPassword, clientIP)
}

func (f *accountsFixture) checkAccepted(t *testing.T, name, token string) {
	t.Helper()
	if _, _, err := f.accounts.Authenticate(context.Background(), token); err != nil {
		t.Errorf("%s: err = %v, want it to stay logged in", name, err)
	}
}

func (f *accountsFixture) checkRefused(t *testing.T, name, token string) {
	t.Helper()
	if _, _, err := f.accounts.Authenticate(context.Background(), token); !errors.Is(err, core.ErrUnauthorized) {
		t.Errorf("%s: err = %v, want ErrUnauthorized", name, err)
	}
}

// checkPassword compares the stored hash itself, without the counters of
// the login.
func (f *accountsFixture) checkPassword(t *testing.T, want string) {
	t.Helper()
	if !auth.ComparePassword(f.store.users[f.user.ID].PasswordHash, want) {
		t.Errorf("the stored password is not %q", want)
	}
}

// duringNext runs do once, inside the next password comparison: the
// password is already read from the database, nothing is written yet.
func (f *accountsFixture) duringNext(do func()) {
	compare := f.accounts.comparePassword
	f.accounts.comparePassword = func(hash, password string) bool {
		f.accounts.comparePassword = compare
		do()
		return compare(hash, password)
	}
}

func TestChangePassword_WhileALoginRuns(t *testing.T) {
	f := newAccountsFixture(t)
	phone := f.loginAs(t, startPassword)
	f.duringNext(func() {
		if err := f.change(t, phone, startPassword, newPasswordA); err != nil {
			t.Error(err)
		}
	})
	// This login checks the old password; its session is stored after the
	// change has deleted the old ones.
	late := f.loginAs(t, startPassword)

	f.checkRefused(t, "login with the old password", late)
	f.checkAccepted(t, "the changing device", phone)
	f.checkAccepted(t, "login with the new password", f.loginAs(t, newPasswordA))
}

func TestChangePassword_CleanupFails(t *testing.T) {
	var log bytes.Buffer
	old := slog.Default()
	slog.SetDefault(slog.New(slog.NewTextHandler(&log, nil)))
	t.Cleanup(func() { slog.SetDefault(old) })

	f := newAccountsFixture(t)
	phone, tablet := f.loginAs(t, startPassword), f.loginAs(t, startPassword)
	f.store.cleanupErr = errors.New("connection reset")
	if err := f.change(t, phone, startPassword, newPasswordA); err != nil {
		t.Errorf("err = %v; the password is changed, only the clean-up failed", err)
	}
	f.checkPassword(t, newPasswordA)
	f.checkAccepted(t, "the changing device", phone)
	f.checkRefused(t, "the other device", tablet)

	line := ""
	for l := range strings.Lines(log.String()) {
		if strings.Contains(l, "level=ERROR") {
			line = l
		}
	}
	if !strings.Contains(line, "user="+f.user.ID) || !strings.Contains(line, "connection reset") {
		t.Errorf("the failed clean-up is not logged with the user ID: %q", line)
	}
	for _, secret := range []string{"tester01", startPassword, newPasswordA, "Sonnenblume", phone, tablet,
		auth.HashToken(phone), f.user.PasswordHash, f.store.users[f.user.ID].PasswordHash} {
		if strings.Contains(log.String(), secret) {
			t.Errorf("the log contains %q", secret)
		}
	}
}

// Two devices change the password at the same time. One wins, the other one
// gets "wrong password" and overwrites nothing.
func TestChangePassword_TwoAtOnce(t *testing.T) {
	f := newAccountsFixture(t)
	first, second := f.loginAs(t, startPassword), f.loginAs(t, startPassword)
	f.duringNext(func() {
		if err := f.change(t, first, startPassword, newPasswordA); err != nil {
			t.Error(err)
		}
	})
	err := f.change(t, second, startPassword, newPasswordB)
	if !errors.Is(err, core.ErrWrongPassword) {
		t.Errorf("second change: err = %v, want ErrWrongPassword", err)
	}
	f.checkPassword(t, newPasswordA)
	f.checkAccepted(t, "the device that won", first)
	f.checkRefused(t, "the device that lost", second)
}

// One device sends the change twice, the second while the first is still
// running. One wins. The other one gets "wrong password", but the session
// made the change that won, so the device stays logged in.
func TestChangePassword_TwiceFromOneDevice(t *testing.T) {
	f := newAccountsFixture(t)
	phone := f.loginAs(t, startPassword)
	f.duringNext(func() {
		if err := f.change(t, phone, startPassword, newPasswordA); err != nil {
			t.Error(err)
		}
	})
	err := f.change(t, phone, startPassword, newPasswordB)
	if !errors.Is(err, core.ErrWrongPassword) {
		t.Errorf("the change that lost: err = %v, want ErrWrongPassword", err)
	}
	f.checkPassword(t, newPasswordA)
	f.checkAccepted(t, "the device of both changes", phone)
}

// The second of two changes had the right password when it was read, so it
// is no failed attempt: six of them do not lock the account.
func TestChangePassword_LosingIsNoFailedAttempt(t *testing.T) {
	f := newAccountsFixture(t)
	for range 6 {
		f.duringNext(func() { f.store.resetPassword(f.user.ID, fastHash(t, startPassword)) })
		err := f.accounts.ChangePassword(context.Background(), f.store.users[f.user.ID], "s1", startPassword, newPasswordA, clientIP)
		if !errors.Is(err, core.ErrWrongPassword) {
			t.Fatalf("err = %v, want ErrWrongPassword", err)
		}
	}
	f.loginAs(t, startPassword)
}

// The account disappears while the password is changed.
func TestChangePassword_DeletedMeanwhile(t *testing.T) {
	f := newAccountsFixture(t)
	phone := f.loginAs(t, startPassword)
	f.duringNext(func() { delete(f.store.users, f.user.ID) })
	if err := f.change(t, phone, startPassword, newPasswordA); !errors.Is(err, core.ErrUnauthorized) {
		t.Errorf("err = %v, want ErrUnauthorized", err)
	}
}

// The device that made the last change stays logged in, although its login
// checked an older password. The one that made the change before does not.
func TestChangePassword_TwiceWithoutCleanup(t *testing.T) {
	f := newAccountsFixture(t)
	f.store.cleanupErr = errors.New("connection reset")

	a := f.loginAs(t, startPassword)
	if err := f.change(t, a, startPassword, newPasswordA); err != nil {
		t.Error(err)
	}
	f.checkAccepted(t, "device A after its change", a)

	b := f.loginAs(t, newPasswordA)
	if err := f.change(t, b, newPasswordA, newPasswordB); err != nil {
		t.Error(err)
	}
	f.checkAccepted(t, "device B after its change", b)
	f.checkRefused(t, "device A after the change of B", a)
}

// Another device logs in with the new password before the old sessions are
// deleted. The clean-up must not log it out.
func TestChangePassword_LoginBeforeCleanup(t *testing.T) {
	f := newAccountsFixture(t)
	phone, tablet := f.loginAs(t, startPassword), f.loginAs(t, startPassword)
	early := ""
	f.store.beforeCleanup = func() { early = f.loginAs(t, newPasswordA) }
	if err := f.change(t, phone, startPassword, newPasswordA); err != nil {
		t.Fatal(err)
	}
	f.checkAccepted(t, "login with the new password", early)
	f.checkAccepted(t, "the changing device", phone)
	f.checkRefused(t, "the other device", tablet)
	if n := len(f.store.sessions); n != 2 {
		t.Errorf("%d sessions stored, want 2: the old one is deleted", n)
	}
}

func TestResetPassword_WhileALoginRuns(t *testing.T) {
	f := newAccountsFixture(t)
	f.duringNext(func() { f.store.resetPassword(f.user.ID, fastHash(t, newPasswordA)) })
	f.checkRefused(t, "login with the old password", f.loginAs(t, startPassword))
	f.checkAccepted(t, "login with the reset password", f.loginAs(t, newPasswordA))
}

// An administrator resets the password, e.g. of a stolen account, while the
// thief changes it. The reset stays.
func TestResetPassword_WhileAChangeRuns(t *testing.T) {
	f := newAccountsFixture(t)
	phone := f.loginAs(t, startPassword)
	f.duringNext(func() { f.store.resetPassword(f.user.ID, fastHash(t, newPasswordA)) })
	if err := f.change(t, phone, startPassword, newPasswordB); !errors.Is(err, core.ErrWrongPassword) {
		t.Errorf("err = %v, want ErrWrongPassword", err)
	}
	f.checkPassword(t, newPasswordA)
	if !f.store.users[f.user.ID].MustChangePassword {
		t.Error("mustChangePassword of the reset is gone")
	}
	f.checkRefused(t, "the device of the change", phone)
}

// The device that changed the password last is logged out by a reset too,
// also if its session document is still there.
func TestResetPassword_EndsTheChangingSession(t *testing.T) {
	f := newAccountsFixture(t)
	phone := f.loginAs(t, startPassword)
	if err := f.change(t, phone, startPassword, newPasswordA); err != nil {
		t.Fatal(err)
	}
	session := f.store.sessions[f.store.users[f.user.ID].PasswordSessionID]
	f.store.resetPassword(f.user.ID, fastHash(t, newPasswordB))
	f.store.sessions[session.ID] = session
	f.checkRefused(t, "the changing device after a reset", phone)
}

// Users and sessions from before the password version have none of the new
// fields. They stay logged in, and the first change works.
func TestAuthenticate_WithoutPasswordVersion(t *testing.T) {
	f := newAccountsFixture(t)
	tokens := map[string]string{"phone": auth.NewToken(), "tablet": auth.NewToken()}
	for id, token := range tokens {
		f.store.sessions[id] = core.Session{ID: id, TokenHash: auth.HashToken(token), UserID: f.user.ID,
			CreatedAt: *f.clock, ExpiresAt: f.clock.Add(time.Hour)}
	}
	f.checkAccepted(t, "phone", tokens["phone"])
	f.checkAccepted(t, "tablet", tokens["tablet"])
	if err := f.change(t, tokens["phone"], startPassword, newPasswordA); err != nil {
		t.Fatal(err)
	}
	f.checkAccepted(t, "phone after its change", tokens["phone"])
	f.checkRefused(t, "tablet after the change", tokens["tablet"])
}

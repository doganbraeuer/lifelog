package store

// Only runs with LIFELOG_MONGO_TEST=1 (see integration_test.go). All users
// are synthetic.

import (
	"context"
	"errors"
	"sync"
	"testing"
	"time"

	"go.mongodb.org/mongo-driver/v2/bson"
	"golang.org/x/crypto/bcrypt"

	"lifelog/backend/internal/auth"
	"lifelog/backend/internal/core"
	"lifelog/backend/internal/service"
)

// rawUser reads the document as it is stored.
func rawUser(t *testing.T, s *Store, ctx context.Context, id string) bson.M {
	t.Helper()
	oid, err := bson.ObjectIDFromHex(id)
	if err != nil {
		t.Fatal(err)
	}
	var doc bson.M
	if err := s.users.FindOne(ctx, bson.D{{Key: "_id", Value: oid}}).Decode(&doc); err != nil {
		t.Fatal(err)
	}
	return doc
}

// Users and sessions from before the password version, written as main
// stored them, with the real service on top: everyone stays logged in, the
// first change works and ends the other session.
func TestIntegrationAccounts_DocumentsWithoutPasswordVersion(t *testing.T) {
	s, ctx := testStore(t)
	const oldPassword, newPassword = "h4Pq8sZt2kXw", "Sonnenblume am Mönchsberg"
	hash, err := bcrypt.GenerateFromPassword([]byte(oldPassword), bcrypt.MinCost)
	if err != nil {
		t.Fatal(err)
	}
	now := time.Now().UTC()
	userID := bson.NewObjectID()
	if _, err := s.users.InsertOne(ctx, bson.D{{Key: "_id", Value: userID}, {Key: "username", Value: "tester01"},
		{Key: "displayName", Value: "tester01"}, {Key: "passwordHash", Value: string(hash)}, {Key: "role", Value: "user"},
		{Key: "mustChangePassword", Value: true}, {Key: "disabled", Value: false}, {Key: "createdAt", Value: now},
		{Key: "consentVersion", Value: nil}, {Key: "consentAt", Value: nil}}); err != nil {
		t.Fatal(err)
	}
	phone, tablet := auth.NewToken(), auth.NewToken()
	for _, token := range []string{phone, tablet} {
		if _, err := s.sessions.InsertOne(ctx, bson.D{{Key: "_id", Value: bson.NewObjectID()},
			{Key: "tokenHash", Value: auth.HashToken(token)}, {Key: "userId", Value: userID},
			{Key: "createdAt", Value: now}, {Key: "expiresAt", Value: now.Add(time.Hour)}}); err != nil {
			t.Fatal(err)
		}
	}

	accounts := service.NewAccounts(s, auth.NewLimiter(time.Now), NewID)
	if _, _, err := accounts.Authenticate(ctx, tablet); err != nil {
		t.Errorf("tablet before the change: %v", err)
	}
	u, sessionID, err := accounts.Authenticate(ctx, phone)
	if err != nil {
		t.Fatalf("phone before the change: %v", err)
	}
	if err := accounts.ChangePassword(ctx, u, sessionID, oldPassword, newPassword, "203.0.113.7"); err != nil {
		t.Fatal(err)
	}
	if u, _, err := accounts.Authenticate(ctx, phone); err != nil || u.MustChangePassword || u.PasswordVersion != 1 {
		t.Errorf("phone after its change: version %d, mustChangePassword %v, %v", u.PasswordVersion, u.MustChangePassword, err)
	}
	if _, _, err := accounts.Authenticate(ctx, tablet); !errors.Is(err, core.ErrUnauthorized) {
		t.Errorf("tablet after the change: err = %v, want ErrUnauthorized", err)
	}
	if n, err := s.sessions.CountDocuments(ctx, bson.D{}); err != nil || n != 1 {
		t.Errorf("sessions left = %d, %v; want 1 (a session without the field is an old one)", n, err)
	}

	res, err := accounts.Login(ctx, "tester01", newPassword, "203.0.113.7")
	if err != nil {
		t.Fatal(err)
	}
	if got, _, err := s.SessionByTokenHash(ctx, auth.HashToken(res.Token)); err != nil || got.PasswordVersion != 1 {
		t.Errorf("version of the new session = %d, %v; want 1", got.PasswordVersion, err)
	}
	if _, _, err := accounts.Authenticate(ctx, res.Token); err != nil {
		t.Errorf("login with the new password: %v", err)
	}
}

// The condition of ChangePassword: missing and 0 are the same version, any
// other version must be the stored one.
func TestIntegrationAccounts_ChangePasswordNeedsTheVersion(t *testing.T) {
	s, ctx := testStore(t)
	u := testUser("tester01")
	if err := s.CreateUser(ctx, u); err != nil {
		t.Fatal(err)
	}
	if _, ok := rawUser(t, s, ctx, u.ID)["passwordVersion"]; ok {
		t.Error("a new user has a password version")
	}
	session := NewID()
	change := func(version int, hash string, want bool) {
		t.Helper()
		changed, err := s.ChangePassword(ctx, u.ID, version, hash, session)
		if err != nil || changed != want {
			t.Errorf("ChangePassword(version %d) = %v, %v; want %v", version, changed, err, want)
		}
	}
	change(1, "early", false) // field missing: only 0 matches
	change(0, "first", true)
	change(0, "again", false) // now 1
	change(1, "second", true)
	got, _, err := s.UserByID(ctx, u.ID)
	if err != nil || got.PasswordHash != "second" || got.PasswordVersion != 2 || got.PasswordSessionID != session || got.MustChangePassword {
		t.Errorf("user = %+v, %v; want hash second, version 2, session %s", got, err, session)
	}

	// 0 stored as a number counts like a missing field.
	oid, _ := bson.ObjectIDFromHex(u.ID)
	if _, err := s.users.UpdateOne(ctx, bson.D{{Key: "_id", Value: oid}},
		bson.D{{Key: "$set", Value: bson.D{{Key: "passwordVersion", Value: 0}}}}); err != nil {
		t.Fatal(err)
	}
	change(0, "third", true)

	if changed, err := s.ChangePassword(ctx, NewID(), 0, "x", session); err != nil || changed {
		t.Errorf("unknown user: %v, %v; want false", changed, err)
	}

	// A reset takes any version, raises it and forgets the session.
	if found, err := s.ResetPassword(ctx, u.ID, "reset", true); err != nil || !found {
		t.Fatalf("ResetPassword = %v, %v", found, err)
	}
	raw := rawUser(t, s, ctx, u.ID)
	if _, ok := raw["passwordSessionId"]; ok || raw["passwordHash"] != "reset" || raw["mustChangePassword"] != true {
		t.Errorf("after the reset: %v", raw)
	}
	if got, _, _ := s.UserByID(ctx, u.ID); got.PasswordVersion != 2 {
		t.Errorf("version after the reset = %d, want 2", got.PasswordVersion)
	}
	if found, err := s.ResetPassword(ctx, NewID(), "x", true); err != nil || found {
		t.Errorf("reset of an unknown user: %v, %v; want false", found, err)
	}
}

// Two changes that read the same version at the same time: exactly one
// succeeds, and its hash and session are the ones stored.
func TestIntegrationAccounts_TwoChangesAtOnce(t *testing.T) {
	s, ctx := testStore(t)
	u := testUser("tester01")
	if err := s.CreateUser(ctx, u); err != nil {
		t.Fatal(err)
	}
	for version := range 5 {
		sessions := [2]string{NewID(), NewID()}
		hashes := [2]string{"hash-a", "hash-b"}
		var changed [2]bool
		var errs [2]error
		var wg sync.WaitGroup
		start := make(chan struct{})
		for i := range 2 {
			wg.Go(func() {
				<-start
				changed[i], errs[i] = s.ChangePassword(ctx, u.ID, version, hashes[i], sessions[i])
			})
		}
		close(start)
		wg.Wait()
		if errs[0] != nil || errs[1] != nil || changed[0] == changed[1] {
			t.Fatalf("version %d: changed = %v, errors %v; want exactly one", version, changed, errs)
		}
		winner := 0
		if changed[1] {
			winner = 1
		}
		got, _, err := s.UserByID(ctx, u.ID)
		if err != nil || got.PasswordHash != hashes[winner] || got.PasswordSessionID != sessions[winner] || got.PasswordVersion != version+1 {
			t.Errorf("version %d: user = %+v, %v; want hash and session of the winner", version, got, err)
		}
	}
}

// The clean-up deletes only sessions of an older password: missing, 0 and 1
// are older than 2. The changing session, the new ones and other users stay.
func TestIntegrationAccounts_CleanupKeepsNewSessions(t *testing.T) {
	s, ctx := testStore(t)
	u, other := testUser("tester01"), testUser("tester02")
	now := time.Now().UTC()
	add := func(userID, hash string, version int) string {
		t.Helper()
		sess := core.Session{ID: NewID(), TokenHash: hash, UserID: userID, CreatedAt: now,
			ExpiresAt: now.Add(time.Hour), PasswordVersion: version}
		if err := s.CreateSession(ctx, sess); err != nil {
			t.Fatal(err)
		}
		return sess.ID
	}
	keep := add(u.ID, "changing", 1)
	add(u.ID, "missing", 0) // omitempty: the field is not stored
	zero := add(u.ID, "zero", 0)
	add(u.ID, "one", 1)
	add(u.ID, "two", 2)
	add(u.ID, "three", 3)
	add(other.ID, "other user", 0)
	oid, _ := bson.ObjectIDFromHex(zero)
	if _, err := s.sessions.UpdateOne(ctx, bson.D{{Key: "_id", Value: oid}},
		bson.D{{Key: "$set", Value: bson.D{{Key: "passwordVersion", Value: 0}}}}); err != nil {
		t.Fatal(err)
	}

	if n, err := s.DeleteOtherSessions(ctx, u.ID, keep, 2); err != nil || n != 3 {
		t.Errorf("DeleteOtherSessions = %d, %v; want 3", n, err)
	}
	for hash, want := range map[string]bool{"changing": true, "missing": false, "zero": false, "one": false,
		"two": true, "three": true, "other user": true} {
		if _, found, err := s.SessionByTokenHash(ctx, hash); err != nil || found != want {
			t.Errorf("session %q found = %v, %v; want %v", hash, found, err, want)
		}
	}
}

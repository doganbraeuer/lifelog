package store

import (
	"testing"
	"time"

	"go.mongodb.org/mongo-driver/v2/bson"

	"lifelog/backend/internal/core"
)

// Documents from before the password version have none of its fields. They
// read as version 0 without a password session, and such a session belongs
// to such a user.
func TestAccountDocuments_WithoutPasswordVersion(t *testing.T) {
	userID, sessionID := bson.NewObjectID(), bson.NewObjectID()
	var ud userDoc
	decode(t, bson.D{{Key: "_id", Value: userID}, {Key: "username", Value: "tester01"},
		{Key: "passwordHash", Value: "hash"}, {Key: "mustChangePassword", Value: true},
		{Key: "consentVersion", Value: nil}, {Key: "consentAt", Value: nil}}, &ud)
	var sd sessionDoc
	decode(t, bson.D{{Key: "_id", Value: sessionID}, {Key: "tokenHash", Value: "hash"},
		{Key: "userId", Value: userID}, {Key: "expiresAt", Value: time.Now()}}, &sd)

	u, s := ud.toCore(), sd.toCore()
	if u.PasswordVersion != 0 || u.PasswordSessionID != "" || s.PasswordVersion != 0 {
		t.Errorf("user %d, %q, session %d; want 0, empty, 0", u.PasswordVersion, u.PasswordSessionID, s.PasswordVersion)
	}
	if !u.AcceptsSession(s) {
		t.Error("the session of such a user is refused")
	}
}

func TestAccountDocuments_WithPasswordVersion(t *testing.T) {
	userID, sessionID := bson.NewObjectID(), bson.NewObjectID()
	var ud userDoc
	decode(t, bson.D{{Key: "_id", Value: userID}, {Key: "passwordVersion", Value: 2},
		{Key: "passwordSessionId", Value: sessionID}}, &ud)
	var sd sessionDoc
	decode(t, bson.D{{Key: "_id", Value: sessionID}, {Key: "userId", Value: userID},
		{Key: "passwordVersion", Value: 1}}, &sd)
	u, s := ud.toCore(), sd.toCore()
	if u.PasswordVersion != 2 || u.PasswordSessionID != sessionID.Hex() || s.PasswordVersion != 1 {
		t.Errorf("user %d, %q, session %d; want 2, %s, 1", u.PasswordVersion, u.PasswordSessionID, s.PasswordVersion, sessionID.Hex())
	}
}

// A new account gets none of the fields: only a new password sets them.
func TestAccountDocuments_NewUserHasNoPasswordVersion(t *testing.T) {
	doc, err := toUserDoc(core.User{ID: NewID(), Username: "tester01"})
	if err != nil {
		t.Fatal(err)
	}
	raw, err := bson.Marshal(doc)
	if err != nil {
		t.Fatal(err)
	}
	for _, field := range []string{"passwordVersion", "passwordSessionId"} {
		if v, err := bson.Raw(raw).LookupErr(field); err == nil {
			t.Errorf("a new user has %s: %v", field, v)
		}
	}
	if _, err := bson.Raw(raw).LookupErr("username"); err != nil {
		t.Errorf("username not found, the test would prove nothing: %v", err)
	}
}

func decode(t *testing.T, doc bson.D, target any) {
	t.Helper()
	raw, err := bson.Marshal(doc)
	if err != nil {
		t.Fatal(err)
	}
	if err := bson.Unmarshal(raw, target); err != nil {
		t.Fatal(err)
	}
}

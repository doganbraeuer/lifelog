package store

import (
	"bytes"
	"errors"
	"os"
	"path/filepath"
	"runtime"
	"testing"

	"go.mongodb.org/mongo-driver/v2/bson"
)

// Unit tests without MongoDB: only the encrypted folder.

func testKey() []byte { return bytes.Repeat([]byte{7}, 32) }

func newTestDisk(t *testing.T) *DiskFiles {
	t.Helper()
	d, err := NewDiskFiles(t.TempDir(), testKey())
	if err != nil {
		t.Fatal(err)
	}
	return d
}

func TestDiskFiles_RoundTrip(t *testing.T) {
	d := newTestDisk(t)
	uid, fid := bson.NewObjectID(), bson.NewObjectID()
	data := []byte("%PDF-1.7 synthetic lab report")
	if err := d.save(uid, fid, data); err != nil {
		t.Fatal(err)
	}
	got, found, err := d.open(uid, fid)
	if err != nil || !found || !bytes.Equal(got, data) {
		t.Fatalf("open = %q, %v, %v", got, found, err)
	}
	raw, _ := os.ReadFile(d.path(uid, fid))
	if bytes.Contains(raw, []byte("lab report")) {
		t.Error("plain text on disk")
	}
	info, _ := os.Stat(d.path(uid, fid))
	if runtime.GOOS != "windows" && info.Mode().Perm() != 0o640 { // Windows has no Unix modes
		t.Errorf("mode = %v, want 640", info.Mode().Perm())
	}
}

func TestDiskFiles_Missing(t *testing.T) {
	d := newTestDisk(t)
	_, found, err := d.open(bson.NewObjectID(), bson.NewObjectID())
	if found || err != nil {
		t.Fatalf("found = %v, err = %v; want not found, no error", found, err)
	}
}

// The same content twice gives different files: a new nonce per write.
func TestDiskFiles_NewNonceEveryWrite(t *testing.T) {
	d := newTestDisk(t)
	uid, a, b := bson.NewObjectID(), bson.NewObjectID(), bson.NewObjectID()
	data := []byte("same content")
	_ = d.save(uid, a, data)
	_ = d.save(uid, b, data)
	ra, _ := os.ReadFile(d.path(uid, a))
	rb, _ := os.ReadFile(d.path(uid, b))
	n := d.aead.NonceSize()
	if bytes.Equal(ra[diskHeaderLen:diskHeaderLen+n], rb[diskHeaderLen:diskHeaderLen+n]) {
		t.Error("nonce used twice")
	}
}

func TestDiskFiles_TamperedFile(t *testing.T) {
	d := newTestDisk(t)
	uid, fid := bson.NewObjectID(), bson.NewObjectID()
	_ = d.save(uid, fid, []byte("value 14,2 g/dl"))
	raw, _ := os.ReadFile(d.path(uid, fid))
	raw[len(raw)-20] ^= 1
	_ = os.WriteFile(d.path(uid, fid), raw, 0o600)
	if _, _, err := d.open(uid, fid); !errors.Is(err, ErrFileDamaged) {
		t.Fatalf("err = %v, want ErrFileDamaged", err)
	}
}

// A file copied into another user's folder or under another ID does not
// decrypt (additional data).
func TestDiskFiles_BoundToOwnerAndID(t *testing.T) {
	d := newTestDisk(t)
	alice, bob, fid, other := bson.NewObjectID(), bson.NewObjectID(), bson.NewObjectID(), bson.NewObjectID()
	_ = d.save(alice, fid, []byte("alice's report"))
	raw, _ := os.ReadFile(d.path(alice, fid))

	_ = os.MkdirAll(d.userDir(bob), 0o750)
	_ = os.WriteFile(d.path(bob, fid), raw, 0o600)
	if _, _, err := d.open(bob, fid); !errors.Is(err, ErrFileDamaged) {
		t.Errorf("other owner: err = %v, want ErrFileDamaged", err)
	}
	_ = os.WriteFile(d.path(alice, other), raw, 0o600)
	if _, _, err := d.open(alice, other); !errors.Is(err, ErrFileDamaged) {
		t.Errorf("other ID: err = %v, want ErrFileDamaged", err)
	}
}

func TestDiskFiles_WrongKey(t *testing.T) {
	dir := t.TempDir()
	d, _ := NewDiskFiles(dir, testKey())
	uid, fid := bson.NewObjectID(), bson.NewObjectID()
	_ = d.save(uid, fid, []byte("report"))
	other, _ := NewDiskFiles(dir, bytes.Repeat([]byte{8}, 32))
	if _, _, err := other.open(uid, fid); !errors.Is(err, ErrFileDamaged) {
		t.Fatalf("err = %v, want ErrFileDamaged", err)
	}
}

func TestDiskFiles_RemoveAndCount(t *testing.T) {
	d := newTestDisk(t)
	uid, a, b := bson.NewObjectID(), bson.NewObjectID(), bson.NewObjectID()
	_ = d.save(uid, a, []byte("a"))
	_ = d.save(uid, b, []byte("b"))
	if n, _ := d.count(uid); n != 2 {
		t.Fatalf("count = %d, want 2", n)
	}
	if err := d.remove(uid, a); err != nil {
		t.Fatal(err)
	}
	if err := d.remove(uid, a); err != nil {
		t.Errorf("second remove must not fail: %v", err)
	}
	n, err := d.removeUser(uid)
	if err != nil || n != 1 {
		t.Fatalf("removeUser = %d, %v; want 1", n, err)
	}
	if _, err := os.Stat(d.userDir(uid)); !errors.Is(err, os.ErrNotExist) {
		t.Error("user folder still there")
	}
	if n, err := d.count(uid); n != 0 || err != nil {
		t.Errorf("count after removeUser = %d, %v", n, err)
	}
}

func TestNewDiskFiles_Checks(t *testing.T) {
	if _, err := NewDiskFiles("relative/files", testKey()); err == nil {
		t.Error("relative path accepted")
	}
	if _, err := NewDiskFiles(filepath.Join(t.TempDir(), "f"), []byte("short")); err == nil {
		t.Error("short key accepted")
	}
}

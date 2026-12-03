package store

import (
	"context"
	"crypto/aes"
	"crypto/cipher"
	"crypto/rand"
	"errors"
	"fmt"
	"io"
	"os"
	"path/filepath"
	"strings"

	"go.mongodb.org/mongo-driver/v2/bson"
	"go.mongodb.org/mongo-driver/v2/mongo"

	"lifelog/backend/internal/config"
)

// Original files on the server's disk instead of GridFS (plan of 30.11.,
// point K): the originals took 90 % of the free Atlas cluster (0.5 GB).
//
// Layout: FILES_DIR/<user ID>/<file ID>, one file per original, mode 640,
// folders 750: the group may read, so the nightly backup (user
// lifelog-backup in group lifelog) can copy the files; they are encrypted
// anyway. Both IDs are ObjectId hex strings, so a path never leaves
// FILES_DIR.
//
// Every file is encrypted with AES-256-GCM, so the disk (and every copy of
// it, e.g. a backup or a provider snapshot) is not worse off than Atlas:
//
//	"LLF1" | key ID (1 byte) | nonce (12 bytes) | ciphertext + tag (16 bytes)
//
//   - The nonce is random per write (crypto/rand). GCM breaks if a nonce is
//     ever used twice with the same key; 96 random bits make that
//     practically impossible for our number of files.
//   - Additional data: header, user ID and file ID. A file moved to another
//     user's folder or renamed to another ID does not decrypt.
//   - GCM detects any change: a damaged or altered file gives an error,
//     never wrong content.
//   - The key ID allows a later key change without making old files
//     unreadable. Today there is only key 1 (FILES_KEY).
//
// Not protected: someone who controls the running server has the key
// (like the Atlas password in the same lifelog.env). Losing the key loses
// every file: keep FILES_KEY in the password manager (docs/SERVER.md).

const (
	diskMagic = "LLF1"
	diskKeyID = 1
	// header: magic and key ID; then nonce, ciphertext and tag.
	diskHeaderLen = len(diskMagic) + 1
)

// ErrFileDamaged: a file on disk could not be decrypted (damaged, altered,
// in the wrong folder, or written with another key).
var ErrFileDamaged = errors.New("original file damaged or not readable with FILES_KEY")

// DiskFiles stores encrypted originals in a folder.
type DiskFiles struct {
	dir  string
	aead cipher.AEAD
}

// NewDiskFiles checks the settings and creates the folder if needed.
func NewDiskFiles(dir string, key []byte) (*DiskFiles, error) {
	if !filepath.IsAbs(dir) {
		return nil, errors.New("FILES_DIR must be an absolute path")
	}
	if len(key) != 32 {
		return nil, errors.New("FILES_KEY must be 32 bytes (base64)")
	}
	block, err := aes.NewCipher(key)
	if err != nil {
		return nil, fmt.Errorf("FILES_KEY: %w", err)
	}
	aead, err := cipher.NewGCM(block)
	if err != nil {
		return nil, fmt.Errorf("FILES_KEY: %w", err)
	}
	if err := os.MkdirAll(dir, 0o750); err != nil {
		return nil, fmt.Errorf("create FILES_DIR: %w", err)
	}
	return &DiskFiles{dir: dir, aead: aead}, nil
}

// ConnectConfig connects like Connect and keeps original files on disk if
// FILES_DIR is set; without it they stay in GridFS. Every program that
// writes, reads or deletes originals must connect this way, or it would
// miss the files on disk.
func ConnectConfig(ctx context.Context, c config.Config) (*Store, error) {
	s, err := Connect(ctx, c.MongoURI, c.MongoDB)
	if err != nil {
		return nil, err
	}
	if c.FilesDir == "" {
		return s, nil
	}
	d, err := NewDiskFiles(c.FilesDir, c.FilesKey)
	if err != nil {
		_ = s.Disconnect(context.Background())
		return nil, err
	}
	s.disk = d
	return s, nil
}

func (d *DiskFiles) userDir(uid bson.ObjectID) string { return filepath.Join(d.dir, uid.Hex()) }

func (d *DiskFiles) path(uid, fid bson.ObjectID) string {
	return filepath.Join(d.userDir(uid), fid.Hex())
}

// additionalData binds the ciphertext to its header, owner and file ID.
func additionalData(header []byte, uid, fid bson.ObjectID) []byte {
	return append(append([]byte{}, header...), "|"+uid.Hex()+"|"+fid.Hex()...)
}

// save encrypts data and writes it atomically: first into a temporary file
// in the same folder, then rename. A crash in between never leaves half a
// file under the real name.
func (d *DiskFiles) save(uid, fid bson.ObjectID, data []byte) error {
	header := append([]byte(diskMagic), diskKeyID)
	nonce := make([]byte, d.aead.NonceSize())
	if _, err := rand.Read(nonce); err != nil {
		return fmt.Errorf("nonce: %w", err)
	}
	out := make([]byte, 0, len(header)+len(nonce)+len(data)+d.aead.Overhead())
	out = append(out, header...)
	out = append(out, nonce...)
	out = d.aead.Seal(out, nonce, data, additionalData(header, uid, fid))

	dir := d.userDir(uid)
	if err := os.MkdirAll(dir, 0o750); err != nil {
		return fmt.Errorf("save file: %w", err)
	}
	tmp, err := os.CreateTemp(dir, ".tmp-*")
	if err != nil {
		return fmt.Errorf("save file: %w", err)
	}
	tmpName := tmp.Name()
	err = tmp.Chmod(0o640) // CreateTemp makes 600
	if err == nil {
		_, err = tmp.Write(out)
	}
	if err == nil {
		err = tmp.Sync()
	}
	if cerr := tmp.Close(); err == nil {
		err = cerr
	}
	if err == nil {
		err = os.Rename(tmpName, d.path(uid, fid))
	}
	if err != nil {
		_ = os.Remove(tmpName)
		return fmt.Errorf("save file: %w", err)
	}
	syncDir(dir)
	return nil
}

// syncDir makes the rename itself durable (the folder entry), not only the
// file content. Best effort: Windows cannot sync a folder.
func syncDir(dir string) {
	if f, err := os.Open(dir); err == nil {
		_ = f.Sync()
		_ = f.Close()
	}
}

// open reads and decrypts a file. found is false if it does not exist.
// Our files are at most 10 MB, so the whole file is read at once (GCM
// checks the tag only at the end anyway).
func (d *DiskFiles) open(uid, fid bson.ObjectID) (data []byte, found bool, err error) {
	raw, err := os.ReadFile(d.path(uid, fid))
	if errors.Is(err, os.ErrNotExist) {
		return nil, false, nil
	}
	if err != nil {
		return nil, false, fmt.Errorf("open file: %w", err)
	}
	ns := d.aead.NonceSize()
	if len(raw) < diskHeaderLen+ns+d.aead.Overhead() || string(raw[:len(diskMagic)]) != diskMagic {
		return nil, true, ErrFileDamaged
	}
	if raw[len(diskMagic)] != diskKeyID {
		return nil, true, fmt.Errorf("%w: unknown key ID %d", ErrFileDamaged, raw[len(diskMagic)])
	}
	header := raw[:diskHeaderLen]
	nonce := raw[diskHeaderLen : diskHeaderLen+ns]
	plain, err := d.aead.Open(nil, nonce, raw[diskHeaderLen+ns:], additionalData(header, uid, fid))
	if err != nil {
		return nil, true, ErrFileDamaged
	}
	return plain, true, nil
}

// remove deletes a file; a missing file is not an error (deleting can be
// repeated, like DeleteFile).
func (d *DiskFiles) remove(uid, fid bson.ObjectID) error {
	if err := os.Remove(d.path(uid, fid)); err != nil && !errors.Is(err, os.ErrNotExist) {
		return fmt.Errorf("delete file: %w", err)
	}
	return nil
}

// count returns the number of the user's files (without temporary ones).
func (d *DiskFiles) count(uid bson.ObjectID) (int64, error) {
	entries, err := os.ReadDir(d.userDir(uid))
	if errors.Is(err, os.ErrNotExist) {
		return 0, nil
	}
	if err != nil {
		return 0, fmt.Errorf("list files: %w", err)
	}
	var n int64
	for _, e := range entries {
		if e.Type().IsRegular() && !strings.HasPrefix(e.Name(), ".tmp-") {
			n++
		}
	}
	return n, nil
}

// removeUser deletes the user's folder with all files and returns how many
// originals it held.
func (d *DiskFiles) removeUser(uid bson.ObjectID) (int64, error) {
	n, err := d.count(uid)
	if err != nil {
		return 0, err
	}
	if err := os.RemoveAll(d.userDir(uid)); err != nil {
		return 0, fmt.Errorf("delete files: %w", err)
	}
	return n, nil
}

// MoveResult: one original that MoveFilesToDisk handled.
type MoveResult struct {
	FileID  string
	UserID  string // empty: the file has no owner and was skipped
	Size    int64
	Removed bool // deleted from GridFS after the copy was checked
	Gone    bool // deleted by the user during the move: no copy kept
}

// MoveFilesToDisk copies every original from GridFS to the disk and checks
// that it reads back byte for byte. With remove it then deletes the GridFS
// copy; without, GridFS keeps it (a dry run that can be repeated). Files
// without an owner are skipped (cmd/users assign-orphans first).
//
// Stop the server while moving (docs/SERVER.md): a user who deletes an
// entry in the middle could otherwise leave its copy on disk. The two
// windows that remain without a stop are handled: a file already gone
// from GridFS is skipped, and a file deleted between reading and writing
// is detected afterwards and its copy removed.
func (s *Store) MoveFilesToDisk(ctx context.Context, remove bool, each func(MoveResult)) error {
	if s.disk == nil {
		return errors.New("FILES_DIR is not set")
	}
	cur, err := s.fileDocs.Find(ctx, bson.D{})
	if err != nil {
		return fmt.Errorf("list files: %w", err)
	}
	var docs []struct {
		ID       bson.ObjectID `bson:"_id"`
		Metadata struct {
			UserID bson.ObjectID `bson:"userId"`
		} `bson:"metadata"`
	}
	if err := cur.All(ctx, &docs); err != nil {
		return fmt.Errorf("list files: %w", err)
	}
	for _, f := range docs {
		r := MoveResult{FileID: f.ID.Hex()}
		if f.Metadata.UserID.IsZero() {
			each(r)
			continue
		}
		r.UserID = f.Metadata.UserID.Hex()
		data, err := s.readGridFS(ctx, f.ID)
		if errors.Is(err, mongo.ErrFileNotFound) {
			r.Gone = true
			each(r)
			continue
		}
		if err != nil {
			return err
		}
		r.Size = int64(len(data))
		if err := s.disk.save(f.Metadata.UserID, f.ID, data); err != nil {
			return err
		}
		back, found, err := s.disk.open(f.Metadata.UserID, f.ID)
		if err != nil || !found || string(back) != string(data) {
			return fmt.Errorf("file %s: copy on disk does not match, GridFS kept", f.ID.Hex())
		}
		// Deleted while we copied? Then the copy must go too.
		still, err := s.ownsFile(ctx, f.Metadata.UserID, f.ID)
		if err != nil {
			return err
		}
		if !still {
			if err := s.disk.remove(f.Metadata.UserID, f.ID); err != nil {
				return err
			}
			r.Gone = true
			each(r)
			continue
		}
		if remove {
			if err := s.files.Delete(ctx, f.ID); err != nil && !errors.Is(err, mongo.ErrFileNotFound) {
				return fmt.Errorf("delete file %s from GridFS: %w", f.ID.Hex(), err)
			}
			r.Removed = true
		}
		each(r)
	}
	return nil
}

// readGridFS reads one GridFS file completely.
func (s *Store) readGridFS(ctx context.Context, id bson.ObjectID) ([]byte, error) {
	stream, err := s.files.OpenDownloadStream(ctx, id)
	if err != nil {
		return nil, fmt.Errorf("open file %s: %w", id.Hex(), err)
	}
	defer stream.Close()
	data, err := io.ReadAll(stream)
	if err != nil {
		return nil, fmt.Errorf("read file %s: %w", id.Hex(), err)
	}
	return data, nil
}

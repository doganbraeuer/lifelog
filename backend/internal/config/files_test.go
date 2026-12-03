package config

import (
	"path/filepath"
	"strings"
	"testing"
)

// 32 bytes, base64; a test value, never a real key.
const testFilesKey = "AAECAwQFBgcICQoLDA0ODxAREhMUFRYXGBkaGxwdHh8="

func TestLoad_FilesOff(t *testing.T) {
	c, err := Load(env(complete()))
	if err != nil || c.FilesDir != "" || c.FilesKey != nil {
		t.Fatalf("default: dir %q, key set %v, err %v; want off", c.FilesDir, c.FilesKey != nil, err)
	}
}

func TestLoad_FilesOn(t *testing.T) {
	dir := filepath.Join(t.TempDir(), "files") // absolute on every system
	e := complete()
	e["FILES_DIR"] = dir
	e["FILES_KEY"] = testFilesKey
	c, err := Load(env(e))
	if err != nil {
		t.Fatal(err)
	}
	if c.FilesDir != dir || len(c.FilesKey) != 32 {
		t.Errorf("dir %q, key %d bytes", c.FilesDir, len(c.FilesKey))
	}
}

func TestLoad_FilesInvalid(t *testing.T) {
	for name, values := range map[string][2]string{
		"key without dir": {"", testFilesKey},
		"dir without key": {"/var/lib/lifelog/files", ""},
		"relative dir":    {"files", testFilesKey},
		"not base64":      {"/var/lib/lifelog/files", "not-base64!!"},
		"16 bytes":        {"/var/lib/lifelog/files", "AAECAwQFBgcICQoLDA0ODw=="},
	} {
		e := complete()
		e["FILES_DIR"], e["FILES_KEY"] = values[0], values[1]
		_, err := Load(env(e))
		if err == nil {
			t.Errorf("%s: accepted", name)
			continue
		}
		if values[1] != "" && strings.Contains(err.Error(), values[1]) {
			t.Errorf("%s: error shows the key", name)
		}
	}
}

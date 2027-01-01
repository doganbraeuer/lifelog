// Package config reads the backend settings from environment variables.
//
// Secrets (MongoDB credentials, API key) live only in .env and are never
// logged. Error messages therefore name only variable names, never values.
package config

import (
	"encoding/base64"
	"errors"
	"fmt"
	"net"
	"net/netip"
	"net/url"
	"os"
	"path/filepath"
	"strconv"
	"strings"
	"time"

	"github.com/joho/godotenv"

	"lifelog/backend/internal/core"
)

// Defaults for optional variables.
const (
	DefaultAddress = "127.0.0.1"
	DefaultPort    = "8080"

	// Models, checked on 2026-11-04 with go run ./cmd/models and the pricing
	// page (aistudio.google.com/docs/pricing). Both can be used in the free
	// tier; there, inputs may be used to improve the products, so only
	// synthetic documents. The exact free-tier limits (requests per
	// minute/day) are only shown by AI Studio in the own project.
	//
	// gemini-3.8-flash: stable, image (including HEIC) and PDF as input,
	// JSON output following a schema. (gemini-2.5-flash is deprecated and
	// will be redirected from 2026-12-01.)
	DefaultGeminiModel = "gemini-3.8-flash"

	// gemini-embedding-2: up to 8192 tokens per text, 768 dimensions are
	// normalized automatically. CAUTION: embeddings of different models are
	// not comparable. Whoever switches the model must re-embed all chunks,
	// otherwise search finds nothing useful anymore.
	DefaultGeminiEmbeddingModel = "gemini-embedding-2"

	// DefaultSecondModel: the second reading model (Anthropic), used only
	// if ANTHROPIC_API_KEY is set. Sonnet, not Haiku: Haiku read no value
	// of the large lab report (docs/ocr/2026-12-11-claude.md).
	DefaultSecondModel = "claude-sonnet-5-5"

	// DefaultSecondModelConsent: the first consent version of the app that
	// names the second model's provider (app consent_text.dart). Users who
	// agreed only to an older one keep Gemini alone. It is also the earliest
	// value SECOND_MODEL_CONSENT may have: an earlier one would let users
	// whose consent does not name the provider reach it.
	DefaultSecondModelConsent = "2026-12-12"

	// DefaultFallbackReserveSeconds: this many seconds of the time limit are
	// reserved for the fallback model, when reading (110 s → main model
	// 90 s, in a synchronous upload 50 s → 30 s) and when answering (45 s →
	// main model 25 s). Allowed are 0 to 35
	// (checked by gemini.Neu). Without a fallback model there is no reserve.
	// Reason: if the main model hangs until the deadline, there would be no
	// time left for the fallback (observed on 2026-11-04).
	DefaultFallbackReserveSeconds = 20

	// OCR (docs/API.md, verification): "tesseract" reads PDF text layers
	// with Poppler and photos and scans with Tesseract; "none" switches the
	// check off (every file entry is then unchecked/ocr_unavailable).
	OCREngineTesseract   = "tesseract"
	OCREngineNone        = "none"
	DefaultOCREngine     = OCREngineTesseract
	DefaultTesseractLang = "deu"

	// Speech recognition (docs/API.md, 3.9): "whisper" converts recordings
	// with ffmpeg and asks the local whisper-server at WHISPER_URL;
	// "gemini" converts them with ffmpeg and sends them to GEMINI_MODEL
	// (for servers without a GPU, where whisper is too slow, see
	// docs/speech/README.md); "none" switches transcription off (/status
	// says "off").
	SpeechEngineWhisper = "whisper"
	SpeechEngineGemini  = "gemini"
	SpeechEngineNone    = "none"
	DefaultSpeechEngine = SpeechEngineWhisper
	DefaultWhisperURL   = "http://127.0.0.1:8178"

	// Daily limits per user (docs/API.md, daily limits). They protect the
	// model budget: the free tier allows only a few requests per day. 0
	// switches a limit off. Uploads are off by default since 2026-12-02
	// (background uploads: a user may upload all documents at once); the
	// duplicate check, the single worker and the spend cap of the Gemini
	// account protect the budget.
	DefaultLimitUploadsPerDay        = 0
	DefaultLimitQuestionsPerDay      = 60
	DefaultLimitTranscriptionsPerDay = 30
)

// renamedVariables maps the German variable names used until 2026-11-09 to
// their English replacements (docs/GLOSSARY.md). Most of them are optional:
// without this check, an old name left in .env would be ignored silently and
// the default would apply. Remove once nobody uses the old names anymore.
var renamedVariables = []struct{ old, new string }{
	{"ADRESSE", "ADDRESS"},
	{"GEMINI_MODELL", "GEMINI_MODEL"},
	{"GEMINI_EMBEDDING_MODELL", "GEMINI_EMBEDDING_MODEL"},
	{"GEMINI_MODELL_ERSATZ", "GEMINI_FALLBACK_MODEL"},
	{"GEMINI_ERSATZ_RESERVE_SEKUNDEN", "GEMINI_FALLBACK_RESERVE_SECONDS"},
}

// Config holds all settings the backend needs at startup.
type Config struct {
	MongoURI              string
	MongoDB               string
	GeminiKey             string
	GeminiModel           string
	GeminiFallbackModel   string        // optional, empty = no fallback model
	GeminiFallbackReserve time.Duration // part of the read time limit reserved for the fallback
	GeminiEmbeddingModel  string
	AnthropicKey          string // optional; set: SecondModel reads files too (service.Uploader.WithSecondReader)
	SecondModel           string // e.g. "claude-sonnet-5-5"
	SecondModelConsent    string // consent version needed for the second model
	Address               string
	Port                  string
	OCREngine             string // OCREngineTesseract or OCREngineNone
	TesseractLang         string // language pack, e.g. "deu" or "deu+eng"
	TesseractSecondLang   string // language of the second reading of a scan, e.g. "deu_best"; "": TesseractLang
	SpeechEngine          string // SpeechEngineWhisper, SpeechEngineGemini or SpeechEngineNone
	WhisperURL            string // base URL of the local whisper-server

	// FilesDir (FILES_DIR): folder for the original files, encrypted with
	// FilesKey (FILES_KEY, 32 bytes as base64). Empty = originals stay in
	// GridFS (Atlas). store.ConnectConfig uses both.
	FilesDir string
	FilesKey []byte

	// TrustedProxies (TRUSTED_PROXIES): reverse proxies whose
	// X-Forwarded-For header is believed for the client IP (failed-attempt
	// limits, docs/API.md 3.10). Empty = the address of the connection
	// counts. Behind Caddy on the same machine: 127.0.0.1,::1.
	TrustedProxies []netip.Prefix

	// Daily limits per user: LIMIT_UPLOADS_PER_DAY, LIMIT_QUESTIONS_PER_DAY,
	// LIMIT_TRANSCRIPTIONS_PER_DAY. 0 = off.
	LimitUploadsPerDay        int
	LimitQuestionsPerDay      int
	LimitTranscriptionsPerDay int
}

// ListenAddress returns e.g. "127.0.0.1:8080". net.JoinHostPort puts IPv6
// addresses in square brackets correctly.
func (c Config) ListenAddress() string {
	return net.JoinHostPort(c.Address, c.Port)
}

// LocalOnly is true if the server can only be reached from this machine.
func (c Config) LocalOnly() bool {
	switch c.Address {
	case "127.0.0.1", "localhost", "::1":
		return true
	}
	return false
}

// LoadDotenv loads .env files into the environment. It looks in backend/.env
// and in the repository root (../.env when the server is started from
// backend/). A missing file is not an error, because in operation the
// variables can also be set directly. Variables that are already set are not
// overwritten; they take precedence.
func LoadDotenv() error {
	for _, path := range []string{".env", "../.env"} {
		err := godotenv.Load(path)
		if err != nil && !errors.Is(err, os.ErrNotExist) {
			// Deliberately without the file content, only path and kind of error.
			return fmt.Errorf("could not read %s: %w", path, err)
		}
	}
	return nil
}

// FindDotenv loads the first .env found from the current directory upwards.
// For tests: go test runs in the package directory (e.g.
// backend/internal/store), the .env lives in the repository root. Not
// finding a .env is not an error.
func FindDotenv() error {
	dir, err := os.Getwd()
	if err != nil {
		return err
	}
	for {
		path := filepath.Join(dir, ".env")
		if _, err := os.Stat(path); err == nil {
			if err := godotenv.Load(path); err != nil {
				return fmt.Errorf("could not read %s: %w", path, err)
			}
			return nil
		}
		parent := filepath.Dir(dir)
		if parent == dir {
			return nil
		}
		dir = parent
	}
}

// Load reads the configuration via getenv (os.Getenv in the program, a
// custom function in tests). If required variables are missing, the error
// names all missing names at once.
func Load(getenv func(string) string) (Config, error) {
	if err := checkRenamed(getenv); err != nil {
		return Config{}, err
	}

	c := Config{
		MongoURI:    strings.TrimSpace(getenv("MONGODB_URI")),
		MongoDB:     strings.TrimSpace(getenv("MONGODB_DB")),
		GeminiKey:   strings.TrimSpace(getenv("GEMINI_API_KEY")),
		GeminiModel: withDefault(getenv("GEMINI_MODEL"), DefaultGeminiModel),
		// Fallback only for reading and answering. There is deliberately none
		// for embeddings: vectors of two models are not comparable.
		GeminiFallbackModel: strings.TrimSpace(getenv("GEMINI_FALLBACK_MODEL")),
		GeminiEmbeddingModel: withDefault(getenv("GEMINI_EMBEDDING_MODEL"),
			DefaultGeminiEmbeddingModel),
		AnthropicKey: strings.TrimSpace(getenv("ANTHROPIC_API_KEY")),
		SecondModel:  withDefault(getenv("SECOND_MODEL"), DefaultSecondModel),
		SecondModelConsent: withDefault(getenv("SECOND_MODEL_CONSENT"),
			DefaultSecondModelConsent),
		Address:             withDefault(getenv("ADDRESS"), DefaultAddress),
		Port:                withDefault(getenv("PORT"), DefaultPort),
		OCREngine:           withDefault(getenv("OCR_ENGINE"), DefaultOCREngine),
		TesseractLang:       withDefault(getenv("TESSERACT_LANG"), DefaultTesseractLang),
		TesseractSecondLang: strings.TrimSpace(getenv("TESSERACT_SECOND_LANG")),
		SpeechEngine:        withDefault(getenv("SPEECH_ENGINE"), DefaultSpeechEngine),
		WhisperURL:          withDefault(getenv("WHISPER_URL"), DefaultWhisperURL),
	}

	var missing []string
	if c.MongoURI == "" {
		missing = append(missing, "MONGODB_URI")
	}
	if c.MongoDB == "" {
		missing = append(missing, "MONGODB_DB")
	}
	if c.GeminiKey == "" {
		missing = append(missing, "GEMINI_API_KEY")
	}
	if len(missing) > 0 {
		return Config{}, fmt.Errorf("required variables missing: %s (see .env.example)",
			strings.Join(missing, ", "))
	}

	if p, err := strconv.Atoi(c.Port); err != nil || p < 1 || p > 65535 {
		return Config{}, errors.New("PORT must be a number between 1 and 65535")
	}
	if c.OCREngine != OCREngineTesseract && c.OCREngine != OCREngineNone {
		return Config{}, errors.New("OCR_ENGINE must be tesseract or none")
	}
	if c.SpeechEngine != SpeechEngineWhisper && c.SpeechEngine != SpeechEngineGemini && c.SpeechEngine != SpeechEngineNone {
		return Config{}, errors.New("SPEECH_ENGINE must be whisper, gemini or none")
	}
	if u, err := url.Parse(c.WhisperURL); err != nil || (u.Scheme != "http" && u.Scheme != "https") || u.Host == "" {
		return Config{}, errors.New("WHISPER_URL must be a URL like http://127.0.0.1:8178")
	}
	// The upload compares consent versions as dates (service.Uploader.
	// RequireConsent); two valid dates compare as strings by the calendar.
	if core.CheckDate(c.SecondModelConsent) != nil {
		return Config{}, errors.New("SECOND_MODEL_CONSENT must be a valid date YYYY-MM-DD, e.g. " + DefaultSecondModelConsent)
	}
	if c.SecondModelConsent < DefaultSecondModelConsent {
		return Config{}, errors.New("SECOND_MODEL_CONSENT must not be earlier than " + DefaultSecondModelConsent +
			", the first consent version that names the second model's provider")
	}

	// Whether the reserve fits the read time limit is checked by gemini.Neu
	// (the limit is known there). Here only: whole number, not negative.
	reserve := withDefault(getenv("GEMINI_FALLBACK_RESERVE_SECONDS"), strconv.Itoa(DefaultFallbackReserveSeconds))
	sec, err := strconv.Atoi(reserve)
	if err != nil || sec < 0 {
		return Config{}, errors.New("GEMINI_FALLBACK_RESERVE_SECONDS must be a whole number ≥ 0")
	}
	c.GeminiFallbackReserve = time.Duration(sec) * time.Second

	if err := loadFiles(getenv, &c); err != nil {
		return Config{}, err
	}

	proxies, err := parseTrustedProxies(getenv("TRUSTED_PROXIES"))
	if err != nil {
		return Config{}, err
	}
	c.TrustedProxies = proxies

	for _, l := range []struct {
		name   string
		def    int
		target *int
	}{
		{"LIMIT_UPLOADS_PER_DAY", DefaultLimitUploadsPerDay, &c.LimitUploadsPerDay},
		{"LIMIT_QUESTIONS_PER_DAY", DefaultLimitQuestionsPerDay, &c.LimitQuestionsPerDay},
		{"LIMIT_TRANSCRIPTIONS_PER_DAY", DefaultLimitTranscriptionsPerDay, &c.LimitTranscriptionsPerDay},
	} {
		n, err := strconv.Atoi(withDefault(getenv(l.name), strconv.Itoa(l.def)))
		if err != nil || n < 0 {
			return Config{}, fmt.Errorf("%s must be a whole number ≥ 0 (0 = off)", l.name)
		}
		*l.target = n
	}

	return c, nil
}

// loadFiles reads FILES_DIR and FILES_KEY. Either both or neither: a key
// without a folder is a typo, a folder without a key cannot encrypt. The
// error never contains the key.
func loadFiles(getenv func(string) string, c *Config) error {
	dir := strings.TrimSpace(getenv("FILES_DIR"))
	key := strings.TrimSpace(getenv("FILES_KEY"))
	switch {
	case dir == "" && key == "":
		return nil
	case dir == "":
		return errors.New("FILES_KEY is set but FILES_DIR is empty")
	case key == "":
		return errors.New("FILES_DIR is set but FILES_KEY is empty (create one with: openssl rand -base64 32)")
	case !filepath.IsAbs(dir):
		return errors.New("FILES_DIR must be an absolute path, e.g. /var/lib/lifelog/files")
	}
	raw, err := base64.StdEncoding.DecodeString(key)
	if err != nil || len(raw) != 32 {
		return errors.New("FILES_KEY must be 32 bytes as base64 (openssl rand -base64 32)")
	}
	c.FilesDir, c.FilesKey = dir, raw
	return nil
}

// parseTrustedProxies reads a comma-separated list of IP addresses
// ("127.0.0.1") and ranges ("10.0.0.0/8"). A single address becomes a range
// of exactly that address. Addresses are not secret, so the error may name
// the entry that is wrong.
func parseTrustedProxies(value string) ([]netip.Prefix, error) {
	var list []netip.Prefix
	for _, part := range strings.Split(value, ",") {
		part = strings.TrimSpace(part)
		if part == "" {
			continue
		}
		if strings.Contains(part, "/") {
			p, err := netip.ParsePrefix(part)
			if err != nil {
				return nil, fmt.Errorf("TRUSTED_PROXIES: %q is not an IP range like 10.0.0.0/8", part)
			}
			list = append(list, p.Masked())
			continue
		}
		addr, err := netip.ParseAddr(part)
		if err != nil || addr.Zone() != "" {
			return nil, fmt.Errorf("TRUSTED_PROXIES: %q is not an IP address like 127.0.0.1", part)
		}
		addr = addr.Unmap()
		list = append(list, netip.PrefixFrom(addr, addr.BitLen()))
	}
	return list, nil
}

// checkRenamed fails if a variable is still set under its old German name.
// The error names all of them at once, with their new names, but no values.
func checkRenamed(getenv func(string) string) error {
	var found []string
	for _, r := range renamedVariables {
		if strings.TrimSpace(getenv(r.old)) != "" {
			found = append(found, r.old+" → "+r.new)
		}
	}
	if len(found) > 0 {
		return fmt.Errorf("environment variables were renamed, please update .env (see .env.example): %s",
			strings.Join(found, ", "))
	}
	return nil
}

func withDefault(value, def string) string {
	if v := strings.TrimSpace(value); v != "" {
		return v
	}
	return def
}

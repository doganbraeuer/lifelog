// calibrate measures how well the threshold core.MinScore separates
// relevant from unrelated questions. It asks a fixed list of synthetic
// questions (questions.go), embeds each one as POST /questions does and prints
// the best score of the vector search per question. The language model
// (answerer) is NOT called; it only costs one embedding per question.
//
// Before, the seed data (go run ./cmd/seed, with chunks) and the synthetic
// demo data (lab reports, orthopedics, TBE, notes; uploaded) must be in the
// database (demo/upload.sh does both). The program finds the demo entries by
// the file name of the original (text imports by date); if one is missing or
// there twice, it stops before the first embedding. It only reads from the
// database.
//
//	go run ./cmd/calibrate --username admin2                    # with the threshold core.MinScore
//	go run ./cmd/calibrate --username admin2 -threshold 0.82    # compute another threshold
//
// Since 2026-11-18 every entry belongs to an account (docs/API.md, per-user
// data): --username names the account whose entries are measured, as
// POST /questions would search them. It searches the module health across
// all chunks of that account. The table names type and document date
// (MM-DD) of the best hit.
package main

import (
	"context"
	"errors"
	"flag"
	"fmt"
	"os"
	"os/signal"
	"strings"
	"time"

	"lifelog/backend/internal/config"
	"lifelog/backend/internal/core"
	"lifelog/backend/internal/llm"
	"lifelog/backend/internal/llm/gemini"
	"lifelog/backend/internal/store"
)

func main() {
	threshold := flag.Float64("threshold", core.MinScore, "threshold to evaluate with (Atlas score 0 … 1)")
	username := flag.String("username", "", "account whose entries are measured (required)")
	flag.Parse()

	if err := run(*threshold, *username); err != nil {
		fmt.Fprintln(os.Stderr, "Error:", err)
		os.Exit(1)
	}
}

func run(threshold float64, username string) error {
	if threshold <= 0 || threshold > 1 {
		return fmt.Errorf("-threshold must be between 0 and 1")
	}
	if strings.TrimSpace(username) == "" {
		return errors.New("--username is required: entries belong to an account since 2026-11-18, e.g. go run ./cmd/calibrate --username admin2")
	}
	if err := config.LoadDotenv(); err != nil {
		return err
	}
	c, err := config.Load(os.Getenv)
	if err != nil {
		return err
	}

	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt)
	defer stop()
	ctx, cancel := context.WithTimeout(ctx, 3*time.Minute)
	defer cancel()

	db, err := store.Connect(ctx, c.MongoURI, c.MongoDB)
	if err != nil {
		return err
	}
	defer db.Disconnect(context.Background())

	user, found, err := db.UserByUsername(ctx, core.NormalizeUsername(username))
	if err != nil {
		return err
	}
	if !found {
		return fmt.Errorf("no user %q in database %q", username, c.MongoDB)
	}

	status, found, err := db.VectorIndexStatus(ctx)
	if err != nil {
		return err
	}
	if !found || status != "READY" {
		return fmt.Errorf("vector index %q is not ready (status %q); start the server once or see backend/README.md, section vector index",
			store.VectorIndexName, status)
	}

	// Only the embedder is used; read and answer models stay untouched.
	g, err := gemini.New(ctx, gemini.Settings{
		APIKey:         c.GeminiKey,
		Model:          c.GeminiModel,
		EmbeddingModel: c.GeminiEmbeddingModel,
	})
	if err != nil {
		return err
	}

	// Read only: resolve targets (seed ID or file name) to IDs before the
	// first embedding costs quota. The short form has no file name, so each
	// entry is read once.
	list, err := db.ListSummaries(ctx, user.ID, "health", core.ListReady)
	if err != nil {
		return err
	}
	candidates := make([]candidate, 0, len(list))
	for _, s := range list {
		e, found, err := db.GetEntry(ctx, user.ID, s.ID)
		if err != nil {
			return err
		}
		if !found {
			continue // deleted in the meantime
		}
		date := ""
		if e.DocumentDate != nil {
			date = *e.DocumentDate
		}
		candidates = append(candidates, candidate{ID: e.ID, FileName: e.File.FileName, Date: date})
	}
	qs := questions()
	ids, err := resolve(qs, candidates)
	if err != nil {
		return fmt.Errorf("entries for the questions are missing or not unique (fill the database with demo/upload.sh):\n%w", err)
	}
	names := map[string]string{}
	for _, e := range list {
		names[e.ID] = shortName(e)
	}

	fmt.Printf("%d questions, %d entries of %s, embedding model %s, database %q, top %d\n\n",
		len(qs), len(list), user.Username, c.GeminiEmbeddingModel, c.MongoDB, core.MaxHits)
	fmt.Println(" No  Group      Best    Hit                 Right          Question")

	measurements := make([]measurement, 0, len(qs))
	for i, q := range qs {
		vector, err := g.EmbedQuestion(ctx, q.Text)
		if err != nil {
			if errors.Is(err, llm.ErrUnavailable) {
				return fmt.Errorf("question %d: embedding model unavailable, try again later: %w", i+1, err)
			}
			return fmt.Errorf("question %d: %w", i+1, err)
		}
		hits, err := db.SimilarChunks(ctx, user.ID, vector, "health", core.MaxHits)
		if err != nil {
			return fmt.Errorf("question %d: %w", i+1, err)
		}

		expected := make([]string, len(q.Expected))
		for j, t := range q.Expected {
			expected[j] = ids[t]
		}
		m := measure(q, expected, hits)
		measurements = append(measurements, m)
		fmt.Printf("%3d  %-9s  %s   %-19s %-14s %s\n",
			i+1, q.Group, score(m.Best), entryName(names, m.BestEntry), mark(m), q.Text)
	}

	fmt.Println()
	fmt.Print(evaluate(measurements, threshold).Summary())
	return nil
}

// shortName for the table, e.g. "lab_report 07-22".
func shortName(e core.EntrySummary) string {
	if e.DocumentDate == nil || len(*e.DocumentDate) != 10 {
		return e.Type + " no date"
	}
	return e.Type + " " + (*e.DocumentDate)[5:]
}

func entryName(names map[string]string, id string) string {
	if id == "" {
		return "–"
	}
	if n, ok := names[id]; ok {
		return n
	}
	return "unknown"
}

// mark (only for relevant): ✓ if an expected entry is on top, otherwise ✗;
// after it, with several expected entries their scores, with one the score
// if it is not on top (– = not among the hits).
func mark(m measurement) string {
	if m.Question.Group != relevant {
		return ""
	}
	sign := "✗"
	if m.RightOnTop() {
		sign = "✓"
	}
	if len(m.Expected) == 1 && m.RightOnTop() {
		return sign
	}
	values := make([]string, len(m.Expected))
	for i, s := range m.Expected {
		if s == 0 {
			values[i] = "–"
		} else {
			values[i] = score(s)
		}
	}
	return sign + " " + strings.Join(values, "/")
}

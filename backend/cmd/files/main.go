// files moves the original files from GridFS (Atlas) to the encrypted
// folder FILES_DIR on this machine (FILES_KEY; plan of 30.11., point K,
// docs/SERVER.md). Start from backend/ with the server's settings:
//
//	go run ./cmd/files            # copy and check every file, GridFS keeps it
//	go run ./cmd/files -remove    # copy, check, then delete it from GridFS
//
// Stop the server first (sudo systemctl stop lifelog). Every copy is read
// back and compared byte for byte before anything is deleted. Running it twice is harmless. Files without an owner are
// skipped (first: cmd/users assign-orphans).
package main

import (
	"context"
	"errors"
	"flag"
	"fmt"
	"os"
	"os/signal"

	"lifelog/backend/internal/config"
	"lifelog/backend/internal/store"
)

func main() {
	remove := flag.Bool("remove", false, "delete each file from GridFS after its copy on disk was checked")
	flag.Parse()
	if err := run(*remove); err != nil {
		fmt.Fprintln(os.Stderr, "Error:", err)
		os.Exit(1)
	}
}

func run(remove bool) error {
	if err := config.LoadDotenv(); err != nil {
		return err
	}
	c, err := config.Load(os.Getenv)
	if err != nil {
		return err
	}
	if c.FilesDir == "" {
		return errors.New("FILES_DIR and FILES_KEY are not set (see .env.example)")
	}
	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt)
	defer stop()

	db, err := store.ConnectConfig(ctx, c)
	if err != nil {
		return err
	}
	defer db.Disconnect(context.Background())

	var moved, removed, skipped, gone int
	var bytes int64
	err = db.MoveFilesToDisk(ctx, remove, func(r store.MoveResult) {
		if r.UserID == "" {
			skipped++
			fmt.Printf("skipped %s: no owner\n", r.FileID)
			return
		}
		if r.Gone {
			gone++
			fmt.Printf("gone %s: deleted by the user meanwhile, no copy kept\n", r.FileID)
			return
		}
		moved++
		bytes += r.Size
		if r.Removed {
			removed++
		}
		fmt.Printf("ok %s (%d KB)\n", r.FileID, r.Size/1024)
	})
	fmt.Printf("\nDatabase %q → %s: %d copied and checked (%.1f MB), %d deleted from GridFS, %d skipped, %d deleted meanwhile.\n",
		c.MongoDB, c.FilesDir, moved, float64(bytes)/1e6, removed, skipped, gone)
	if !remove && moved > 0 {
		fmt.Println("GridFS still has every file. Run with -remove to free the space in Atlas.")
	}
	return err
}

// kindcheck is the exam of the kinds of entries (internal/core/catalog). It costs
// nothing: no model is asked, and no key and no database are needed. It makes the
// documents of testdata/kinds/cases in memory, as a PDF, a scan, a photo or a note,
// reads them with the text recognition of the server, and takes their right answers
// as those of a perfect model. Per kind it counts what the check finds in the
// original and what it accepts that is wrong: the value of another row, one digit
// misread, the last digit lost, the right value with another unit or with
// the context of another value of the same name. Its last line says how many details are
// found if a model writes the date of the document to every one.
// How to write a case: testdata/kinds/README.md.
//
//	go run ./cmd/kindcheck
//	go run ./cmd/kindcheck -kind infusion -look scan -show
//	go run ./cmd/kindcheck -vary 3 -second deu_best
//
// -vary makes further documents of every case, with other digits, sizes and tilts:
// they find mistakes of the check that a single page does not show.
//
// -out writes the documents and their truth files into a folder instead, for
// cmd/readcheck, which lets a model read them and costs one call per document.
package main

import (
	"context"
	"errors"
	"flag"
	"fmt"
	"io"
	"io/fs"
	"os"
	"os/signal"
	"path/filepath"
	"runtime"
	"slices"
	"strings"

	"lifelog/backend/internal/core"
	"lifelog/backend/internal/kinddoc"
	"lifelog/backend/internal/ocr"
	"lifelog/backend/internal/ocr/local"
	"lifelog/backend/internal/ocr/tesseract"
)

type options struct {
	dir, kind, look string
	vary            int
	show            bool
	second, out     string
}

// kindOf finds the definition of a kind. The tests add one of another module.
var kindOf = core.KindOf

func main() {
	var o options
	flag.StringVar(&o.dir, "dir", "testdata/kinds/cases", "folder with the cases")
	flag.StringVar(&o.kind, "kind", "", "only this kind, e.g. infusion")
	flag.StringVar(&o.look, "look", "", "only this look: "+strings.Join(kinddoc.Looks, ", "))
	flag.IntVar(&o.vary, "vary", 0, "so many further documents of every case, with other digits, sizes and tilts")
	flag.BoolVar(&o.show, "show", false, "list the values that are not found and the wrong ones that are accepted")
	flag.StringVar(&o.second, "second", "", "language data of the second reading, as TESSERACT_SECOND_LANG of the server, e.g. deu_best")
	flag.StringVar(&o.out, "out", "", "write the documents and their truth files into this folder, without the exam")
	flag.Parse()

	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt)
	defer stop()
	if err := run(ctx, os.Stdout, o); err != nil {
		fmt.Fprintln(os.Stderr, "Error:", err)
		os.Exit(1)
	}
}

func run(ctx context.Context, w io.Writer, o options) error {
	documents, err := o.documents()
	if err != nil {
		return err
	}
	if o.out != "" {
		return write(w, documents, o.out)
	}
	p, missing := local.New(tesseract.DefaultLanguage, o.second)
	if err := errors.Join(missing.PDF, missing.Engine, missing.Second); err != nil {
		return fmt.Errorf("%w (see backend/README.md, verification)", err)
	}
	fmt.Fprintf(w, "%d documents, %d at once. Programs: %s. No model is called.\n\n", len(documents), runtime.NumCPU(), strings.Join(local.Names(p), ", "))
	oneThread()
	return exam(ctx, w, p, documents, o.show)
}

// documents parses the chosen cases.
func (o options) documents() ([]document, error) {
	if o.look != "" && !slices.Contains(kinddoc.Looks, o.look) {
		return nil, fmt.Errorf("-look %q, want one of %s", o.look, strings.Join(kinddoc.Looks, ", "))
	}
	if o.vary < 0 {
		return nil, errors.New("-vary cannot be negative")
	}
	return documentsOf(os.DirFS(o.dir), o.dir, o.vary, func(c kinddoc.Case, look string) bool {
		return (o.kind == "" || c.Kind == o.kind) && (o.look == "" || look == o.look)
	})
}

func documentsOf(cases fs.FS, dir string, vary int, want func(c kinddoc.Case, look string) bool) ([]document, error) {
	files, err := kinddoc.Files(cases)
	if err != nil {
		return nil, fmt.Errorf("%s: %w", dir, err)
	}
	var documents []document
	for _, f := range files {
		for variant := range vary + 1 {
			c, err := kinddoc.Parse(cases, f, variant, kindOf)
			if err != nil {
				return nil, fmt.Errorf("%s/%w", filepath.ToSlash(dir), err)
			}
			for _, look := range c.Looks {
				if want(c, look) {
					documents = append(documents, document{c, look})
				}
			}
		}
	}
	if len(documents) == 0 {
		return nil, errors.New("no case fits -kind and -look")
	}
	return documents, nil
}

// oneThread lets every Tesseract use one processor, so that as many documents as
// there are processors can be read at once. That takes less than half the time of
// one document after the other with four processors each, with the same result.
func oneThread() {
	if os.Getenv("OMP_THREAD_LIMIT") == "" {
		os.Setenv("OMP_THREAD_LIMIT", "1")
	}
}

// exam prints a line per kind and look, and per kind the share that was found in
// its printed documents. A note is no part of that share: it is compared with
// itself, nothing can be misread.
func exam(ctx context.Context, w io.Writer, p *ocr.Pipeline, documents []document, show bool) error {
	type key struct{ kind, look string }
	sums := map[key]*score{}
	var kinds []string
	var failed []error
	examine(ctx, p, documents, func(r result) {
		kind := r.Module + "/" + r.Kind
		if !slices.Contains(kinds, kind) {
			kinds = append(kinds, kind)
		}
		if r.err != nil {
			failed = append(failed, fmt.Errorf("%s %s %s: %w", kind, r.Name, r.look, r.err))
			return
		}
		keys := []key{{kind, r.look}, {"all", r.look}}
		if r.look != kinddoc.LookNote {
			keys = append(keys, key{kind, "printed"}, key{"all", "printed"})
		}
		for _, k := range keys {
			if sums[k] == nil {
				sums[k] = &score{}
			}
			sums[k].add(r.score)
		}
		if show {
			for _, m := range r.missing {
				fmt.Fprintf(w, "%s %s %d %s: not found: %s\n", kind, r.Name, r.Variant, r.look, m)
			}
			for _, u := range r.undated {
				fmt.Fprintf(w, "%s %s %d %s: not found with the date of the document: %s\n", kind, r.Name, r.Variant, r.look, u)
			}
			for _, a := range r.accepted {
				fmt.Fprintf(w, "%s %s %d %s: ACCEPTED: %s\n", kind, r.Name, r.Variant, r.look, a)
			}
			for _, u := range r.units {
				fmt.Fprintf(w, "%s %s %d %s: UNIT ACCEPTED: %s\n", kind, r.Name, r.Variant, r.look, u)
			}
		}
	})
	if show {
		fmt.Fprintln(w)
	}
	fmt.Fprintf(w, "%-24s %-8s %5s %14s %7s %16s %16s %14s\n", "kind", "look", "docs", "found", "", "wrong accepted", "wrong units", "time per doc")
	for _, kind := range append(kinds, "all") {
		for _, look := range append(slices.Clone(kinddoc.Looks), "printed") {
			if s := sums[key{kind, look}]; s != nil {
				fmt.Fprintf(w, "%-24s %-8s %5d %5d of %5d %5.0f %% %6d of %6d %6d of %6d %12.1f s\n", kind, look, s.docs, s.found, s.all, s.percent(),
					s.accepted, s.wrong, s.units, s.wrongUnits, s.took.Seconds()/float64(s.docs))
			}
		}
	}
	if s := sums[key{"all", "printed"}]; s != nil {
		fmt.Fprintf(w, "\nWith the date of the document at every detail without an own one: %d of %d found\n", s.dated, s.all)
	}
	return errors.Join(failed...)
}

// write puts the documents and their truth files into a folder.
func write(w io.Writer, documents []document, dir string) error {
	if err := os.MkdirAll(dir, 0o755); err != nil {
		return err
	}
	for _, d := range documents {
		if err := d.Write(dir, d.look); err != nil {
			return err
		}
	}
	fmt.Fprintf(w, "%d documents with their truth files in %s\n", len(documents), dir)
	return nil
}

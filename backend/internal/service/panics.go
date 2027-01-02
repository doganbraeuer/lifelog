package service

import (
	"fmt"
	"log/slog"
	"path/filepath"
	"runtime"
	"strings"
)

// One document must never stop the backend: a fault of the program that only one
// document shows (an index past the end of a page) ends the reading of that entry,
// not of all. Every goroutine that reads an entry recovers, because a panic in a
// goroutine nobody recovers in ends the whole process, whatever the HTTP middleware
// does.

// panicError is a panic while an entry was read. It is none of the errors with a code
// of their own, so the entry fails with INTERNAL_ERROR.
type panicError struct {
	kind  string // the type of what was raised, never its text: that can hold words of the document
	place string // where in the code (placeOfPanic)
}

func (p *panicError) Error() string { return "panic " + p.kind + " at " + p.place }

// panicked turns what recover returned into an error, nil if there was no panic, and
// logs it: entry ID, step and the place in the code, never content. Call it as
// panicked(recover(), …) in the deferred function itself.
func panicked(p any, entry, step string) error {
	if p == nil {
		return nil
	}
	if e, ok := p.(*panicError); ok { // raised again by the goroutine that waited, logged already
		return e
	}
	e := &panicError{kind: fmt.Sprintf("%T", p), place: placeOfPanic()}
	slog.Error("panic while an entry was read", "entry", entry, "step", step, "kind", e.kind, "place", e.place)
	return e
}

// raise passes the panic of another goroutine on to the one that reads the entry and
// waited for its result. Any other error is for the caller.
func raise(err error) {
	if e, ok := err.(*panicError); ok {
		panic(e)
	}
}

// maxPlaces: so many calls name the place of a panic.
const maxPlaces = 8

// placeOfPanic returns the calls that led to the panic, the innermost first, as
// "core.(*document).name (file.go:12) < …". Unlike debug.Stack it has no arguments.
func placeOfPanic() string {
	pcs := make([]uintptr, 64)
	frames := runtime.CallersFrames(pcs[:runtime.Callers(1, pcs)])
	var places []string
	raised := false
	for more := true; more && len(places) < maxPlaces; {
		var f runtime.Frame
		f, more = frames.Next()
		if strings.HasPrefix(f.Function, "runtime.") {
			raised = raised || f.Function == "runtime.gopanic"
			continue
		}
		if raised { // before it are the deferred functions
			places = append(places, fmt.Sprintf("%s (%s:%d)", f.Function[strings.LastIndex(f.Function, "/")+1:], filepath.Base(f.File), f.Line))
		}
	}
	return strings.Join(places, " < ")
}

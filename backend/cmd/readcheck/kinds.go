package main

import (
	"encoding/json"
	"fmt"
	"os"
	"regexp"
	"slices"
	"strings"

	"lifelog/backend/internal/core"
)

// Documents and texts of every kind (testdata/readcheck-kinds). Their truth
// files name the kind and the details instead of "facts": a letter prints no
// name beside a value as a lab report does, and every model names a detail in
// its own way. So a detail is looked for by its words.

// detail is something that stands in a document and has to be read.
type detail struct {
	// Field says what the detail is ("next"), for the list of the missing
	// ones; a reading is not compared with it.
	Field string `json:"field"`
	// Value and Unit as printed. " | " separates other right ways to write
	// the same; the printed one comes first.
	Value string `json:"value"`
	Unit  string `json:"unit"`
	// Date as printed, if the document gives the detail a date of its own
	// (a row of an infusion card); "" if not.
	Date string `json:"date"`
}

// countDetails holds the reading against the details of the truth file.
func (r *result) countDetails(details []detail) {
	r.total = len(details)
	r.found = slices.Repeat([]int{-1}, len(details))
	facts := make([][]string, len(r.entry.Facts))
	for i, f := range r.entry.Facts {
		// The name also stands at the end: "Meniskusriss: kein" reads
		// "Kein Meniskusriss" too.
		facts[i] = words(f.Name + " " + f.Value + " " + text(f.Unit) + " " + f.Name)
	}
	// Two equal details, such as 200 mg on two days, need two facts. A row
	// with its date comes first.
	type use struct {
		fact int
		of   detail // without its date
	}
	taken := map[use]bool{}
	for _, withDate := range []bool{true, false} {
		for i, d := range details {
			if r.found[i] >= 0 || withDate && d.Date == "" {
				continue
			}
			for k, fact := range facts {
				u := use{k, detail{Field: d.Field, Value: d.Value, Unit: d.Unit}}
				if taken[u] || !d.in(fact) || withDate && !hasDate(fact, d.Date) {
					continue
				}
				r.found[i], taken[u] = k, true
				if withDate {
					r.dated++
				}
				break
			}
		}
	}
	used := map[int]bool{}
	for i, d := range details {
		if d.Date != "" {
			r.datedTotal++
		}
		if r.found[i] < 0 {
			r.missing++
			r.examples = append(r.examples, "missing: "+d.String()) // all of them
			continue
		}
		r.correct++
		used[r.found[i]] = true
	}
	for k, f := range r.entry.Facts {
		if !used[k] {
			r.invented++
			r.note("additional: %s", label(f))
		}
	}
}

// printed is the detail as it stands in the document.
func (d detail) printed() detail {
	d.Value, _, _ = strings.Cut(d.Value, " | ")
	d.Unit, _, _ = strings.Cut(d.Unit, " | ")
	return d
}

func (d detail) String() string {
	d = d.printed()
	return strings.Join(strings.Fields(d.Field+" "+d.Value+" "+d.Unit+" "+d.Date), " ")
}

// in: does the fact hold the detail, in one of its ways to write it? The unit
// may stand anywhere ("EUR 155,00", "Puls (/min): 68").
func (d detail) in(fact []string) bool {
	holds := func(ways string) bool {
		return slices.ContainsFunc(strings.Split(ways, " | "), func(w string) bool { return inOrder(words(w), fact) })
	}
	return holds(d.Value) && holds(d.Unit)
}

// inOrder: do all words of want stand in got in this order? Others may stand
// between them: "Schmerzen Knie" is in "Schmerzen im rechten Knie".
func inOrder(want, got []string) bool {
	i := 0
	for _, g := range got {
		if i < len(want) && g == want[i] {
			i++
		}
	}
	return i == len(want)
}

// hasDate: "16.11." is in "16.11.2026" too.
func hasDate(fact []string, date string) bool {
	want := words(date)
	for _, w := range fact {
		if len(want) == 1 && strings.HasPrefix(w, want[0]) {
			return true
		}
	}
	return false
}

// A number keeps its comma or point ("7,5", "05.11.2026"); everything else
// that is no letter or digit separates words ("118/76", "1-0-1").
var (
	wordPattern = regexp.MustCompile(`\p{N}+(?:[.,]\p{N}+)*|\p{L}+`)
	isoDate     = regexp.MustCompile(`\b(\d{4})-(\d\d)-(\d\d)\b`)
)

func words(s string) []string {
	s = strings.ReplaceAll(strings.ToLower(s), "μ", "µ") // Greek mu, micro sign
	s = isoDate.ReplaceAllString(s, "$3.$2.$1")          // "2026-11-05" is 05.11.2026
	return wordPattern.FindAllString(s, -1)
}

func kindLine(r result) string {
	return fmt.Sprintf("%-24s %-40s %s read as %s · found %2d/%d · with its own date %d/%d · additional %d · date %s · %.0f s",
		r.model, r.file, r.kind, r.entry.Type, r.correct, r.total, r.dated, r.datedTotal, r.invented, dateOf(r), r.took.Seconds())
}

func kindTable(rs []result) string {
	var b strings.Builder
	b.WriteString("| Model | Document | Kind | read as | found | with its own date | additional | Date | Time |\n|---|---|---|---|---|---|---|---|---|\n")
	for _, r := range rs {
		if r.err != nil {
			fmt.Fprintf(&b, "| %s | %s | %s | Error: %v | | | | | %.0f s |\n", r.model, r.file, r.kind, r.err, r.took.Seconds())
			continue
		}
		own := "–"
		if r.datedTotal > 0 {
			own = fmt.Sprintf("%d/%d", r.dated, r.datedTotal)
		}
		fmt.Fprintf(&b, "| %s | %s | %s | %s | %d/%d | %s | %d | %s | %.0f s |\n",
			r.model, r.file, r.kind, r.entry.Type, r.correct, r.total, own, r.invented, dateOf(r), r.took.Seconds())
	}
	return b.String()
}

// dateOf: "–" if the document has no date of its own and none was read.
func dateOf(r result) string {
	if r.noDate && r.dateOK {
		return "–"
	}
	return yes(r.dateOK)
}

// writeReadings writes what the models read as JSON.
func writeReadings(path string, rs []result) error {
	type reading struct {
		Model, File string
		Error       string `json:",omitempty"`
		Entry       core.Entry
	}
	var all []reading
	for _, r := range rs {
		e := reading{Model: r.model, File: r.file, Entry: r.entry}
		if r.err != nil {
			e.Error = r.err.Error()
		}
		all = append(all, e)
	}
	raw, err := json.MarshalIndent(all, "", " ")
	if err != nil {
		return err
	}
	return os.WriteFile(path, append(raw, '\n'), 0o644)
}

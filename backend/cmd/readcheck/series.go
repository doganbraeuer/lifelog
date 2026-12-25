package main

import (
	"fmt"
	"slices"
	"strings"
	"time"

	"lifelog/backend/internal/core"
)

// buildSeries takes one model's readings. Treat every entry as reviewed
// so grouping is measured independently of OCR and cross-check results.
func buildSeries(rs []result) ([]core.Series, []string) {
	var entries []core.Entry
	var warnings []string
	now := time.Now()
	for _, r := range rs {
		if r.err != nil {
			warnings = append(warnings, fmt.Sprintf("%s excluded: %v", r.file, r.err))
			continue
		}
		e := r.entry
		if len(r.dropped) > 0 {
			warnings = append(warnings, fmt.Sprintf("%s missing fields: %v", r.file, r.dropped))
		}
		e.ID, e.Status, e.ReviewedAt = r.file, core.EntryReady, &now
		entries = append(entries, e)
	}
	return core.BuildSeries(entries), warnings
}

func seriesReport(rs []result) string {
	var b strings.Builder
	b.WriteString("\n## Series by model\n")
	// run finishes all files for one model before starting the next.
	for len(rs) > 0 {
		n := 1
		for n < len(rs) && rs[n].model == rs[0].model {
			n++
		}
		files := rs[:n]
		rs = rs[n:]
		fmt.Fprintf(&b, "\n### %s\n\nExtracted fact names [context]\n\n", files[0].model)
		for _, r := range files {
			var names []string
			for _, f := range r.entry.Facts {
				names = append(names, f.Name+" ["+f.Context+"]")
			}
			fmt.Fprintf(&b, "- %s: %s\n", r.file, strings.Join(names, ", "))
		}
		series, warnings := buildSeries(files)
		for _, w := range warnings {
			fmt.Fprintf(&b, "\nWarning: %s\n", w)
		}
		if len(series) == 0 {
			b.WriteString("\nNo series.\n")
		}
		for _, s := range series {
			mark := ""
			if slices.ContainsFunc(s.Points, func(p core.SeriesPoint) bool {
				return p.EntryID != s.Points[0].EntryID
			}) {
				mark = " (multiple files)"
			}
			fmt.Fprintf(&b, "\n**%s** · unit %s · key %s%s\n\n", s.Name, unitLabel(s.Unit), s.Key, mark)
			for _, p := range s.Points {
				fmt.Fprintf(&b, "- %s · %s · %s %s\n", p.EntryID, p.Date, p.Value, unitLabel(p.Unit))
			}
		}
	}
	return b.String()
}

func unitLabel(unit *string) string {
	if unit == nil {
		return "(no unit)"
	}
	return *unit
}

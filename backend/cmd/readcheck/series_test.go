package main

import (
	"strings"
	"testing"

	"lifelog/backend/internal/core"
)

func seriesReading(t *testing.T, file, date, name, value string) result {
	t.Helper()
	unit := "mg/dl"
	e, _, err := core.CheckExtraction(core.Extraction{
		Readable: true, DocumentDate: &date, Type: "lab_report", FullText: name + " " + value,
		Facts: []core.ExtractedFact{{Name: name, Value: value, Unit: &unit}},
	}, core.DefaultModule)
	if err != nil {
		t.Fatal(err)
	}
	return result{model: "fake", file: file, entry: e}
}

func TestBuildSeries(t *testing.T) {
	blood := seriesReading(t, "blood.pdf", "2026-10-20", "Kreatinin", "0,95")
	urine := seriesReading(t, "urine.pdf", "2026-11-17", "Kreatinin", "110")
	qualified := seriesReading(t, "urine.pdf", "2026-11-17", "Kreatinin (Harn)", "110")
	blood2 := seriesReading(t, "blood2.pdf", "2026-11-03", "Kreatinin", "0,92")
	urine2 := seriesReading(t, "urine2.pdf", "2026-11-03", "Kreatinin (Harn)", "98")

	for _, tc := range []struct {
		name  string
		files []result
		want  map[string][2]string
	}{
		{"bare names mix", []result{blood, urine}, map[string][2]string{"Kreatinin": {"0,95", "110"}}},
		{"singletons hidden", []result{blood, qualified}, nil},
		{"qualified names separate", []result{blood, blood2, qualified, urine2}, map[string][2]string{
			"Kreatinin": {"0,95", "0,92"}, "Kreatinin (Harn)": {"98", "110"},
		}},
	} {
		t.Run(tc.name, func(t *testing.T) {
			got, warnings := buildSeries(tc.files)
			if len(warnings) != 0 || len(got) != len(tc.want) {
				t.Fatalf("series = %+v, warnings = %v, want %v", got, warnings, tc.want)
			}
			for _, s := range got {
				p := s.Points
				if len(p) != 2 || p[0].EntryID == p[1].EntryID || [2]string{p[0].Value, p[1].Value} != tc.want[s.Name] {
					t.Errorf("unexpected series %+v", s)
				}
			}
		})
	}
}

func TestSeriesReportSeparatesModels(t *testing.T) {
	blood := seriesReading(t, "blood.pdf", "2026-10-20", "Kreatinin", "0,95")
	urine := seriesReading(t, "urine.pdf", "2026-11-17", "Kreatinin", "110")
	urine.model = "other"
	if got := seriesReport([]result{blood, urine}); strings.Contains(got, "multiple files") {
		t.Fatal(got)
	}
	urine.model = blood.model
	got := seriesReport([]result{blood, urine})
	for _, want := range []string{"multiple files", "blood.pdf", "2026-10-20", "0,95 mg/dl", "110 mg/dl"} {
		if !strings.Contains(got, want) {
			t.Errorf("missing %q in %s", want, got)
		}
	}
}

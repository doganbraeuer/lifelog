package kinddoc

import (
	"encoding/json"
	"os"
	"path/filepath"
	"slices"
	"strings"
)

// Truth returns the right answers as cmd/readcheck reads them: the FILE.truth.json
// beside a document, as in testdata/readcheck-kinds.
func (c Case) Truth(look string) ([]byte, error) {
	type detail struct {
		Field string `json:"field"`
		Value string `json:"value"`
		Unit  string `json:"unit"`
		Date  string `json:"date,omitempty"` // as printed
		Row   int    `json:"row,omitempty"`  // details with the same one belong together
	}
	t := struct {
		Kind         string   `json:"kind"`
		DocumentDate string   `json:"documentDate"`
		Issuer       string   `json:"issuer"`
		Now          string   `json:"now,omitempty"`
		Details      []detail `json:"details"`
	}{Kind: c.Kind, DocumentDate: c.Date, Issuer: c.Issuer, Details: []detail{}}
	if look == LookNote {
		t.Now = c.Now
	}
	for _, d := range c.Details {
		var values, units []string
		for _, w := range append([]Way{d.Way}, d.Other...) {
			value := strings.TrimSpace(d.Name + " " + w.Value) // a value alone does not say what it is
			if !slices.Contains(values, value) {
				values = append(values, value)
			}
			if !slices.Contains(units, w.Unit) {
				units = append(units, w.Unit)
			}
		}
		field := d.Field
		if field == "" {
			field = markValue
		}
		t.Details = append(t.Details, detail{field, strings.Join(values, " | "), strings.Join(units, " | "), d.PrintedDate, d.Row})
	}
	raw, err := json.MarshalIndent(t, "", " ")
	return append(raw, '\n'), err
}

// Write writes a document and its truth file into a folder.
func (c Case) Write(dir, look string) error {
	file, err := c.Make(look)
	if err != nil {
		return err
	}
	truth, err := c.Truth(look)
	if err != nil {
		return err
	}
	path := filepath.Join(dir, file.Name)
	if err := os.WriteFile(path, file.Data, 0o644); err != nil {
		return err
	}
	return os.WriteFile(strings.TrimSuffix(path, filepath.Ext(path))+".truth.json", truth, 0o644)
}

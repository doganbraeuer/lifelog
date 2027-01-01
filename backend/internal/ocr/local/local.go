// Package local builds the ocr.Pipeline of the programs installed on this
// machine: Poppler and Tesseract. In one place, so that cmd/ocrcheck measures
// what cmd/server uses.
package local

import (
	"slices"

	"lifelog/backend/internal/ocr"
	"lifelog/backend/internal/ocr/poppler"
	"lifelog/backend/internal/ocr/tesseract"
)

// Missing are the programs that are not installed; nil if they are.
type Missing struct {
	PDF    error // Poppler: PDFs cannot be read
	Engine error // Tesseract or its language: photos and scans cannot be read
	Second error // the second language; the first one is used instead
}

// New returns the pipeline with the programs that are installed. lang is the
// language of the first reading (tesseract.New), secondLang the one of the
// second reading, usually the more accurate model of the same language
// ("deu_best"). Empty or not installed: lang.
func New(lang, secondLang string) (*ocr.Pipeline, Missing) {
	var missing Missing
	p := &ocr.Pipeline{Image: ocr.DefaultImageOptions()}
	if pdf, err := poppler.New(); err != nil {
		missing.PDF = err
	} else {
		p.PDF = pdf
	}
	engine, err := tesseract.New(lang)
	if err != nil {
		missing.Engine = err
		return p, missing
	}
	p.Engine = engine
	second := engine
	if secondLang != "" {
		if e, err := tesseract.New(secondLang); err != nil {
			missing.Second = err
		} else {
			second = e
		}
	}
	// Measured on scans (docs/ocr/README.md): the two find different values.
	p.Again = []ocr.Reading{{Engine: second.Table(), Scale: 1, Upright: true}, {Engine: engine.Table(), Scale: 0.75, Upright: true}}
	return p, missing
}

// Names are the programs of all readings with version and language, each once.
func Names(p *ocr.Pipeline) []string {
	var names []string
	if p.PDF != nil {
		names = append(names, p.PDF.Name())
	}
	if p.Engine != nil {
		names = append(names, p.Engine.Name())
	}
	for _, way := range p.Again {
		if name := way.Engine.Name(); !slices.Contains(names, name) {
			names = append(names, name)
		}
	}
	return names
}

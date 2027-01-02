package main

import (
	"cmp"
	"context"
	"fmt"
	"maps"
	"runtime"
	"slices"
	"strings"
	"sync"
	"time"

	"lifelog/backend/internal/core"
	"lifelog/backend/internal/kinddoc"
	"lifelog/backend/internal/ocr"
)

// document is a case in one of its looks.
type document struct {
	kinddoc.Case
	look string
}

// score counts what the check did with the right and the wrong values.
type score struct {
	docs, found, all, accepted, wrong int
	dated                             int           // found with the date of the document as own date (withDocumentDate)
	units, wrongUnits                 int           // accepted and asked for: the right number with another unit
	took                              time.Duration // of the text recognition
}

func (s *score) add(o score) {
	s.docs += o.docs
	s.found += o.found
	s.all += o.all
	s.dated += o.dated
	s.accepted += o.accepted
	s.wrong += o.wrong
	s.units += o.units
	s.wrongUnits += o.wrongUnits
	s.took += o.took
}

func (s score) percent() float64 {
	if s.all == 0 {
		return 100
	}
	return 100 * float64(s.found) / float64(s.all)
}

// result of one document.
type result struct {
	document
	score
	missing  []string // right values that were not found
	accepted []string // wrong ones that were
	units    []string // right ones that were with another unit
	undated  []string // right ones that were found, but not with the date of the document
	err      error
}

// examine makes and checks the documents, several at once, and gives every result
// to done in the order of the documents.
func examine(ctx context.Context, p *ocr.Pipeline, documents []document, done func(result)) {
	results := make([]chan result, len(documents))
	for i := range results {
		results[i] = make(chan result, 1)
	}
	next := make(chan int)
	var workers sync.WaitGroup
	for range runtime.NumCPU() {
		workers.Go(func() {
			for i := range next {
				results[i] <- examineOne(ctx, p, documents[i])
			}
		})
	}
	go func() {
		for i := range documents {
			next <- i
		}
		close(next)
	}()
	for _, r := range results {
		done(<-r)
	}
	workers.Wait()
}

func examineOne(ctx context.Context, p *ocr.Pipeline, d document) result {
	file, err := d.Make(d.look)
	if err != nil {
		return result{document: d, err: err}
	}
	if file.MimeType == core.MimeText { // the server compares a text with itself
		return measure(d, func(e core.Entry) core.Verification {
			e.FullText = string(file.Data)
			return core.VerifyText(e, time.Now())
		})
	}
	start := time.Now()
	words, err := p.Recognize(ctx, file.Data, file.MimeType)
	if err != nil {
		return result{document: d, err: err}
	}
	took := time.Since(start)
	r := measure(d, func(e core.Entry) core.Verification { return core.Verify(e, words, time.Now()) })
	r.took = took
	return r
}

// measure takes the right answers as those of a perfect model and counts what the
// check finds. Then it counts what is accepted of wrong answers: another value or
// another own date at one detail, the context of another value with the same name, another
// date at all details of a row, two rows exchanged, a detail moved into the row below, and
// the right value with every other unit the check knows. The right answers are asked for
// once more with the date of the document at every detail without an own one, as many models
// write it: that may lose nothing.
func measure(d document, verify func(core.Entry) core.Verification) result {
	r := result{document: d, score: score{docs: 1}}
	e := entryOf(d.Case)
	found, dated := confirmed(verify(e)), confirmed(verify(withDocumentDate(e)))
	for i, detail := range d.Details {
		r.all++
		if id := e.Facts[i].ID; dated[id] {
			r.dated++
		} else if found[id] {
			r.undated = append(r.undated, label(detail))
		}
		if found[e.Facts[i].ID] {
			r.found++
		} else {
			r.missing = append(r.missing, label(detail))
		}
		for _, wrong := range wrongValues(d.Details, i) {
			facts := slices.Clone(e.Facts)
			facts[i].Value = wrong
			r.try(verify, e, facts, []int{i}, fmt.Sprintf("%q instead of", wrong))
		}
		for _, o := range d.Details { // the same name in another part of the document
			if o.Name == detail.Name && o.Context != detail.Context {
				facts := slices.Clone(e.Facts)
				setContext(&facts[i], d.Module, o.Name, o.Context)
				r.try(verify, e, facts, []int{i}, fmt.Sprintf("%q as the context of", o.Context))
			}
		}
	}
	for _, w := range wrongRows(d.Details) {
		facts := slices.Clone(e.Facts)
		for i, place := range w.places {
			facts[i].Row, facts[i].Date = place.row, &place.date
		}
		r.try(verify, e, facts, w.wrong, w.what)
	}
	// Every detail is checked for itself: all the other units fit into one entry.
	asked, labels := e, map[string]string{}
	asked.Facts = slices.Clone(e.Facts)
	for i, detail := range d.Details {
		for _, unit := range wrongUnits(unitsOf(d.Case), d.Details, i) {
			f := e.Facts[i]
			f.ID, f.Unit = fmt.Sprint("u", len(labels)), &unit
			asked.Facts = append(asked.Facts, f)
			labels[f.ID] = fmt.Sprintf("%q as the unit of %s", unit, label(detail))
		}
	}
	r.score.wrongUnits = len(labels)
	found = confirmed(verify(asked))
	for _, f := range asked.Facts[len(e.Facts):] {
		if found[f.ID] {
			r.score.units++
			r.units = append(r.units, labels[f.ID])
		}
	}
	return r
}

// try asks the check for wrong facts and counts which of the details at wrong it
// accepts.
func (r *result) try(verify func(core.Entry) core.Verification, e core.Entry, facts []core.Fact, wrong []int, what string) {
	e.Facts = facts
	found := confirmed(verify(e))
	r.wrong += len(wrong)
	for _, i := range wrong {
		if found[facts[i].ID] {
			r.score.accepted++
			r.accepted = append(r.accepted, what+" "+label(r.Details[i]))
		}
	}
}

// unitsOf returns the units the check of the kind knows: those of the module, and of
// the fields what it does not have.
func unitsOf(c kinddoc.Case) [][]string {
	units := core.UnitsOf(c.Module)
	kind, _ := kindOf(c.Module, c.Kind)
	for _, f := range kind.Fields {
		for _, u := range f.Units {
			if !slices.ContainsFunc(units, func(spellings []string) bool { return slices.Contains(spellings, u) }) {
				units = append(units, []string{u})
			}
		}
	}
	return units
}

// entryOf is the entry a perfect model would give. The name of a detail with a field
// is the German name of the field, as the server gives it.
func entryOf(c kinddoc.Case) core.Entry {
	kind, _ := kindOf(c.Module, c.Kind)
	e := core.Entry{Module: c.Module, Type: c.Kind}
	if c.Date != "" {
		e.DocumentDate = &c.Date
	}
	for i, d := range c.Details {
		f := core.Fact{ID: fmt.Sprint("f", i+1), Field: d.Field, Name: d.Name, Value: d.Value, Row: d.Row}
		setContext(&f, c.Module, d.Name, d.Context)
		if field, ok := kind.FieldOf(d.Field); ok {
			f.Name = field.Name[core.LanguageGerman]
		}
		if d.Unit != "" {
			f.Unit = &d.Unit
		}
		if d.Date != "" {
			f.Date = &d.Date
		}
		e.Facts = append(e.Facts, f)
	}
	return e
}

// setContext writes what a value refers to as the upload does: also behind its name.
func setContext(f *core.Fact, module, name, context string) {
	f.Name, f.Context = name, context
	for _, c := range core.Contexts(module) {
		if c.ID == context && c.Label != "" {
			f.Name += " (" + c.Label + ")"
		}
	}
}

// withDocumentDate gives every detail without an own date that of the document.
func withDocumentDate(e core.Entry) core.Entry {
	e.Facts = slices.Clone(e.Facts)
	for i := range e.Facts {
		if e.Facts[i].Date == nil {
			e.Facts[i].Date = e.DocumentDate
		}
	}
	return e
}

// confirmed: the IDs of the facts the check found.
func confirmed(v core.Verification) map[string]bool {
	ids := map[string]bool{}
	for _, f := range v.Fields {
		if id, ok := strings.CutPrefix(f.Field, "facts."); ok && f.Status == core.FieldConfirmed {
			ids[id] = true
		}
	}
	return ids
}

// misreadDigits: digits the text recognition takes for each other.
var misreadDigits = []string{"17", "38", "56", "08", "27", "49", "83", "65"}

// unitDigits: digits the text recognition takes a unit for, if it stands alone.
var unitDigits = map[string]string{"g": "9", "l": "1"}

// wrongValues returns the mistakes that are tried for a detail: the value of
// another row or place, one digit misread, the last digit lost, the unit read as one
// digit more.
func wrongValues(details []kinddoc.Detail, i int) []string {
	d := details[i]
	var values []string
	right := []string{d.Value}
	for _, w := range d.Other {
		right = append(right, w.Value)
	}
	for _, o := range details { // right as well, whoever says it
		if o.Field == d.Field && o.Name == d.Name && o.Row == d.Row {
			right = append(right, o.Value)
		}
	}
	try := func(v string) {
		if v != "" && !slices.Contains(right, v) && !slices.Contains(values, v) {
			values = append(values, v)
		}
	}
	for _, o := range details {
		if o.Field == d.Field {
			try(o.Value)
		}
	}
	// "Raum 3" without its last word is a shorter text, no misread number.
	if n := len(d.Value); n > 1 && d.Value[n-1] >= '0' && d.Value[n-1] <= '9' && d.Value[n-2] != ' ' {
		shorter := strings.TrimRight(d.Value[:n-1], ",./- ")
		if a, b := core.ParseNumber(shorter), core.ParseNumber(d.Value); a == nil || b == nil || *a != *b { // 12 is 12,0
			try(shorter)
		}
	}
	for _, c := range misreadDigits {
		try(strings.Replace(d.Value, c[:1], c[1:], 1))
	}
	if digit := unitDigits[d.Unit]; digit != "" {
		try(d.Value + digit)
	}
	return values
}

// wrongRow is an entry with right values at wrong places.
type wrongRow struct {
	what   string
	places map[int]rowPlace // by detail: its row and date in this entry
	wrong  []int            // the details that are wrong there
}

type rowPlace struct {
	row  int
	date string
}

// wrongRows returns the mistakes that are tried for the own dates and the rows: another
// date (that of another row, or one digit misread) for one detail and for its whole row,
// two rows exchanged, so that each keeps its date and has the details of the other, and
// one detail moved into the row below.
func wrongRows(details []kinddoc.Detail) []wrongRow {
	var all []wrongRow
	rows, days := map[rowPlace][]int{}, map[string]bool{}
	for i, d := range details {
		if d.Date == "" {
			continue
		}
		days[d.Date] = true
		if d.Row > 0 {
			rows[rowPlace{d.Row, d.Date}] = append(rows[rowPlace{d.Row, d.Date}], i)
		}
	}
	printed := slices.Sorted(maps.Keys(days))
	add := func(what string, places map[int]rowPlace) {
		w := wrongRow{what: what, places: places}
		for _, i := range slices.Sorted(maps.Keys(places)) {
			d := details[i]
			if !slices.ContainsFunc(details, func(o kinddoc.Detail) bool { // the document can say it for both dates
				return o.Date == places[i].date && o.Field == d.Field && o.Name == d.Name && o.Value == d.Value && o.Unit == d.Unit
			}) {
				w.wrong = append(w.wrong, i)
			}
		}
		if len(w.wrong) > 0 {
			all = append(all, w)
		}
	}
	moved := func(row []int, to rowPlace) map[int]rowPlace {
		places := map[int]rowPlace{}
		for _, i := range row {
			places[i] = to
		}
		return places
	}
	for i, d := range details {
		for _, date := range wrongDates(d.Date, printed) {
			add(date+" as the date of", moved([]int{i}, rowPlace{d.Row, date}))
		}
	}
	places := slices.SortedFunc(maps.Keys(rows), func(a, b rowPlace) int { return cmp.Or(a.row-b.row, strings.Compare(a.date, b.date)) })
	for n, a := range places {
		if n+1 < len(places) {
			below := places[n+1]
			for _, i := range rows[a] {
				d := details[i]
				// On the same day it is wrong only if the row above keeps something.
				if (a.date != below.date || len(rows[a]) > 1) && !slices.ContainsFunc(details, func(o kinddoc.Detail) bool {
					return o.Row != d.Row && o.Date == below.date && o.Field == d.Field && o.Name == d.Name && o.Value == d.Value && o.Unit == d.Unit
				}) {
					all = append(all, wrongRow{"moved into the row below:", moved([]int{i}, below), []int{i}})
				}
			}
		}
		for _, date := range wrongDates(a.date, printed) {
			add(date+" as the date of the whole row of", moved(rows[a], rowPlace{a.row, date}))
		}
		for _, b := range places[n+1:] {
			exchanged := moved(rows[a], b)
			maps.Copy(exchanged, moved(rows[b], a))
			add(fmt.Sprintf("rows %d and %d exchanged:", a.row, b.row), exchanged)
		}
	}
	return all
}

// wrongDates returns the other dates of the document and the date with one digit
// misread, of the year only the last one; none for a detail without a date.
func wrongDates(date string, printed []string) []string {
	var dates []string
	try := func(d string) {
		if _, err := time.Parse(time.DateOnly, d); err == nil && d != date && !slices.Contains(dates, d) {
			dates = append(dates, d)
		}
	}
	if date != "" {
		for _, d := range printed {
			try(d)
		}
	}
	for at := range date {
		for _, c := range misreadDigits {
			if at >= len("202") && date[at] == c[0] {
				try(date[:at] + c[1:] + date[at+1:])
			}
		}
	}
	return dates
}

// wrongUnits returns the units that are tried for a detail: one spelling of every
// known one that the document does not give for this value.
func wrongUnits(known [][]string, details []kinddoc.Detail, i int) []string {
	d := details[i]
	if d.Unit == "" {
		return nil
	}
	right := []string{d.Unit}
	for _, w := range d.Other {
		right = append(right, w.Unit)
	}
	for _, o := range details {
		if o.Field == d.Field && o.Name == d.Name && o.Value == d.Value {
			right = append(right, o.Unit)
		}
	}
	var units []string
	for _, spellings := range known {
		if !slices.ContainsFunc(spellings, func(u string) bool { return slices.Contains(right, u) }) {
			units = append(units, spellings[0])
		}
	}
	return units
}

func label(d kinddoc.Detail) string {
	name := d.Field
	if name == "" {
		name = d.Name
	}
	s := strings.TrimSpace(name + " " + d.Value + " " + d.Unit)
	if d.Row > 0 {
		s += fmt.Sprintf(" (row %d)", d.Row)
	}
	return s
}

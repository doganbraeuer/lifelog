package core

import (
	"errors"
	"fmt"
	"strings"
	"time"
	"unicode/utf8"
)

// Extraction is what a model has read from a document, not yet checked. The
// model interface (package modell) returns this type, whichever provider is
// behind it.
type Extraction struct {
	Readable     bool    // false: no document recognizable (e.g. blurry photo)
	DocumentDate *string // should be "YYYY-MM-DD"
	Issuer       *string
	Type         string
	FullText     string
	Facts        []ExtractedFact
	// Model is the one that answered, also if it stood in for another, and
	// Instruction names what it was told (reading.Version).
	Model, Instruction string
}

// ExtractedFact is a fact as the model returns it (still without an ID).
type ExtractedFact struct {
	Name      string
	Value     string
	Unit      *string
	Flag      *string
	Reference *string
	Context   string  // should be an ID from ReadRules.Contexts
	Field     string  // should be the ID of a field of the kind
	Row       int     // should count from 1; 0 if the model gave none
	Date      *string // should be "YYYY-MM-DD"
}

// ErrUnreadable: the model recognizes no document (→ 422 UNREADABLE).
var ErrUnreadable = errors.New("no document recognizable")

// ErrInvalidExtraction: the model's response does not follow the rules
// (→ 502 EXTRACTION_FAILED).
var ErrInvalidExtraction = errors.New("invalid extraction")

// ExtractionError says which field does not fit. It deliberately never
// contains the value itself, because it ends up in the log and values can be
// health data.
type ExtractionError struct {
	Field  string // "type" or "fullText"
	Reason string
}

func (e *ExtractionError) Error() string {
	return fmt.Sprintf("invalid extraction: %s: %s", e.Field, e.Reason)
}

// Is makes errors.Is(err, ErrInvalidExtraction) true.
func (e *ExtractionError) Is(target error) bool { return target == ErrInvalidExtraction }

// ErrInvalidDate: a date is not in the format YYYY-MM-DD or not a real
// calendar date.
var ErrInvalidDate = errors.New("date must be a valid calendar date in the format YYYY-MM-DD")

// ErrNoSuchDay: the format is right, but the day does not exist (e.g.
// 2026-02-31). A special case of ErrInvalidDate; PATCH reports it with its
// own message (API.md 3.5).
var ErrNoSuchDay = fmt.Errorf("%w: this day does not exist", ErrInvalidDate)

// CheckDate checks a document date: exactly "YYYY-MM-DD" with leading
// zeros, and the date must exist (no 31 February). A wrong format gives
// ErrInvalidDate, an impossible day ErrNoSuchDay.
func CheckDate(date string) error {
	if !isDateFormat(date) {
		return ErrInvalidDate
	}
	// time.Parse rejects months and days out of range, e.g. 2026-02-30 or
	// 2026-13-01.
	if _, err := time.Parse("2006-01-02", date); err != nil {
		return ErrNoSuchDay
	}
	return nil
}

// isDateFormat: exactly ten characters, digits with hyphens at positions 5
// and 8.
func isDateFormat(s string) bool {
	if len(s) != len("2006-01-02") {
		return false
	}
	for i, c := range []byte(s) {
		if i == 4 || i == 7 {
			if c != '-' {
				return false
			}
		} else if c < '0' || c > '9' {
			return false
		}
	}
	return true
}

// CheckExtraction checks the model's response and turns it into an entry for
// the module. It sets module, type, document date, issuer, full text, facts
// (with IDs i1, i2, …) and an empty list of corrections. The caller sets ID,
// import time and file afterwards.
//
// Rules:
//   - Readable=false gives ErrUnreadable.
//   - The type must be allowed in the module.
//   - The full text must not be empty. It is not changed.
//   - Document date: empty, or no valid day in the form YYYY-MM-DD
//     (CheckDate), means "not recognized" (nil). A document without its date
//     is better than none.
//   - Issuer and unit: empty means nil.
//   - A field that the kind does not have means no field. The value stays.
//   - A fact without a name gets the one of its field, always in German, so the
//     same document gives the same entry in every language. Without a field it
//     is dropped, not rejected (API.md 3.1, step 5).
//     One without a value stays, with the value "": it is never confirmed, so
//     the entry asks for a review and the user can enter the value. The facts
//     get IDs without gaps. Whitespace at the edges is removed; otherwise the
//     value stays exactly as on the document ("<0,5" stays "<0,5").
//   - A row below 1 means no row, and a date of a fact that is no valid day
//     means no date. The value stays.
//   - A fact without a field has no row: the rows belong to the fields of a
//     kind. One model numbers the lines of a lab report, another one does not,
//     and the number says nothing there.
//   - The name says what the value refers to, if the module has contexts
//     (inContext): "Kreatinin (Urin)".
//
// missing names the fields that are missing or, for a date, not usable, e.g.
// "facts[2].value", "facts[2].date" or "documentDate". The index refers to the
// model's list. The list never contains values, so the caller may log it. It is
// never nil.
func CheckExtraction(x Extraction, module string) (entry Entry, missing []string, err error) {
	missing = []string{}
	if !x.Readable {
		return Entry{}, missing, ErrUnreadable
	}
	if !TypeAllowed(module, x.Type) {
		return Entry{}, missing, &ExtractionError{Field: "type", Reason: "not allowed in module " + module}
	}
	if strings.TrimSpace(x.FullText) == "" {
		return Entry{}, missing, &ExtractionError{Field: "fullText", Reason: "empty"}
	}

	date, ok := dayOrNil(x.DocumentDate)
	if !ok {
		missing = append(missing, "documentDate")
	}

	kind := kindOf(module, x.Type) // never nil: the type is allowed
	facts := make([]Fact, 0, len(x.Facts))
	for i, xf := range x.Facts {
		name := strings.TrimSpace(xf.Name)
		value := strings.TrimSpace(xf.Value)
		field, hasField := kind.FieldOf(strings.TrimSpace(xf.Field))
		if name == "" && hasField {
			name = field.Name[LanguageGerman]
		}
		if name == "" {
			missing = append(missing, fmt.Sprintf("facts[%d].name", i))
		}
		if value == "" {
			missing = append(missing, fmt.Sprintf("facts[%d].value", i))
		}
		if name == "" {
			continue
		}
		own, ok := dayOrNil(xf.Date)
		if !ok {
			missing = append(missing, fmt.Sprintf("facts[%d].date", i))
		}
		row := 0
		if hasField {
			row = max(xf.Row, 0)
		}
		name, context := inContext(module, name, xf.Context, x.FullText)
		facts = append(facts, Fact{
			ID:    fmt.Sprintf("f%d", len(facts)+1), // without gaps, even after dropped facts
			Name:  name,
			Value: value,
			Unit:  trimmedOrNil(xf.Unit),
			// A flag is a short mark; anything longer is not one (e.g. a
			// comment the model put there) and is dropped.
			Flag:      shortOrNil(trimmedOrNil(xf.Flag), maxFlagChars),
			Reference: trimmedOrNil(xf.Reference),
			Context:   context,
			Field:     field.ID,
			Row:       row,
			Date:      own,
		})
	}

	return Entry{
		Module:             module,
		Type:               x.Type,
		DocumentDate:       date,
		DocumentDateSource: DateSourceDocument,
		Issuer:             trimmedOrNil(x.Issuer),
		FullText:           x.FullText,
		Facts:              facts,
		Corrections:        []Correction{},
	}, missing, nil
}

// dayOrNil returns a date the model read. Empty means none. ok is false if it
// is no valid day in the form YYYY-MM-DD; then there is none either.
func dayOrNil(s *string) (day *string, ok bool) {
	day = trimmedOrNil(s)
	if day != nil && CheckDate(*day) != nil {
		return nil, false
	}
	return day, true
}

// maxFlagChars: the longest lab mark we accept ("H", "LL", "+++", "↑↑").
const maxFlagChars = 3

// shortOrNil returns s if it has at most n characters, otherwise nil.
func shortOrNil(s *string, n int) *string {
	if s == nil || utf8.RuneCountInString(*s) > n {
		return nil
	}
	return s
}

// trimmedOrNil removes whitespace at the edges. If nothing remains, the
// result is nil.
func trimmedOrNil(s *string) *string {
	if s == nil {
		return nil
	}
	t := strings.TrimSpace(*s)
	if t == "" {
		return nil
	}
	return &t
}

package store

import (
	"reflect"
	"strings"
	"testing"
	"time"

	"go.mongodb.org/mongo-driver/v2/bson"

	"lifelog/backend/internal/core"
)

func ptr(s string) *string { return &s }

// sampleEntry is synthetic (see docs/API.md).
func sampleEntry() core.Entry {
	return core.Entry{
		ID:                 "6727a1f3c2b4e5d6f7a8b9c0",
		Module:             "health",
		Type:               "lab_report",
		DocumentDate:       ptr("2026-10-14"),
		DocumentDateSource: core.DateSourceDocument,
		ImportedAt:         time.Date(2026, 11, 3, 18, 42, 7, 0, time.UTC),
		Issuer:             ptr("Labor Muster GmbH, Salzburg"),
		FullText:           "Hämoglobin 14,2 g/dl",
		Facts: []core.Fact{
			{ID: "f1", Name: "Hämoglobin", Value: "14,2", Unit: ptr("g/dl")},
			{ID: "f2", Name: "Befundart", Value: "Blutbild klein"},
		},
		File: core.File{
			ID: "6727a1f3c2b4e5d6f7a8b9c1", FileName: "befund.pdf",
			MimeType: "application/pdf", Size: 184320, Sha256: strings.Repeat("ab", 32),
		},
		Corrections: []core.Correction{{
			Field: "facts.f1.value", Recognized: ptr("14,1"), Corrected: ptr("14,2"),
			CorrectedAt: time.Date(2026, 11, 3, 19, 5, 31, 0, time.UTC),
		}},
		Verification: sampleVerification(),
		Status:       core.EntryReady,
	}
}

func sampleVerification() core.Verification {
	at := time.Date(2026, 11, 3, 19, 5, 31, 0, time.UTC)
	ninety := 90
	return core.Verification{
		Status: core.VerificationChecked, Source: core.SourceMixed, Engine: "pdftotext 26.11.0, tesseract 5.5.4 deu",
		CheckedAt: &at, Confirmed: 1, Corrected: 1, Total: 2,
		Fields: []core.FieldCheck{
			{Field: "facts.f1", Status: core.FieldCorrectedConfirmed, Source: core.SourceOCR, Confidence: &ninety,
				Locations: []core.Location{{Page: 2, Box: core.Box{X: 0.1, Y: 0.2, W: 0.3, H: 0.04}}}},
			{Field: "facts.f2", Status: core.FieldUnconfirmed, Locations: []core.Location{}},
		},
	}
}

// An entry without verification (seed data, or stored before 2026-11-11)
// is left without the field and reads back as unchecked/not_run.
func TestEntryDoc_WithoutVerification(t *testing.T) {
	e := sampleEntry()
	e.Verification = core.Verification{}
	doc, err := toEntryDoc(e)
	if err != nil {
		t.Fatal(err)
	}
	raw, err := bson.Marshal(doc)
	if err != nil {
		t.Fatal(err)
	}
	if _, err := bson.Raw(raw).LookupErr("verification"); err == nil {
		t.Error("verification stored although empty")
	}
	var read entryDoc
	if err := bson.Unmarshal(raw, &read); err != nil {
		t.Fatal(err)
	}
	if got := read.toCore().Verification; !reflect.DeepEqual(got, core.Unchecked(core.ReasonNotRun)) {
		t.Errorf("got %+v, want unchecked/not_run", got)
	}
}

// Text import: a location is a range, stored with page 0.
func TestVerificationDoc_TextRange(t *testing.T) {
	v := core.Verification{Status: core.VerificationChecked, Source: core.SourceText, Total: 1, Confirmed: 1,
		Fields: []core.FieldCheck{{Field: "issuer", Status: core.FieldConfirmed, Source: core.SourceText,
			Locations: []core.Location{{Start: 3, End: 12}}}}}
	raw, err := bson.Marshal(toVerificationDoc(v))
	if err != nil {
		t.Fatal(err)
	}
	var read verificationDoc
	if err := bson.Unmarshal(raw, &read); err != nil {
		t.Fatal(err)
	}
	if got := read.toCore(); !reflect.DeepEqual(got, v) {
		t.Errorf("got %+v, want %+v", got, v)
	}
}

func TestOCRDoc_RoundTrip(t *testing.T) {
	r := core.OCRResult{
		Engine: "pdftotext 26.11.0, tesseract 5.5.4 deu",
		Pages: []core.OCRPage{
			{Number: 1, Source: core.SourcePDFText, Width: 595.2756, Height: 841.8898},
			{Number: 2, Source: core.SourceOCR, Width: 2480, Height: 3508},
		},
		Words: []core.OCRWord{
			{Text: "Hämoglobin", Source: core.SourcePDFText, Page: 1, Line: 0, Box: core.Box{X: 0.1, Y: 0.2, W: 0.15, H: 0.02}},
			{Text: "14,2", Source: core.SourceOCR, Confidence: 91.5, Page: 2, Line: 7, Box: core.Box{X: 0.3, Y: 0.2, W: 0.05, H: 0.02}},
		},
		More: [][]core.OCRWord{
			{{Text: "14,2", Source: core.SourceOCR, Confidence: 80, Page: 2, Line: 3, Box: core.Box{X: 0.31, Y: 0.2, W: 0.05, H: 0.02}}},
			{{Text: "142", Source: core.SourceOCR, Confidence: 40, Page: 2, Line: 0, Box: core.Box{X: 0.3, Y: 0.21, W: 0.05, H: 0.02}}},
		},
	}
	doc, err := toOCRDoc("6727a1f3c2b4e5d6f7a8b9c0", r)
	if err != nil {
		t.Fatal(err)
	}
	raw, err := bson.Marshal(doc)
	if err != nil {
		t.Fatal(err)
	}
	var read ocrDoc
	if err := bson.Unmarshal(raw, &read); err != nil {
		t.Fatal(err)
	}
	if read.EntryID.Hex() != "6727a1f3c2b4e5d6f7a8b9c0" {
		t.Errorf("_id %s", read.EntryID.Hex())
	}
	if got := read.toCore(); !reflect.DeepEqual(got, r) {
		t.Errorf("after BSON:\n%+v\nwant:\n%+v", got, r)
	}
	if _, err := toOCRDoc("nope", r); err == nil {
		t.Error("no error for an invalid entry ID")
	}
}

// Words stored before a page was read several times have no field "more".
func TestOCRDoc_WithoutFurtherReadings(t *testing.T) {
	raw, err := bson.Marshal(bson.D{{Key: "engine", Value: "tesseract"}, {Key: "words", Value: bson.A{bson.D{{Key: "text", Value: "14,2"}}}}})
	if err != nil {
		t.Fatal(err)
	}
	var d ocrDoc
	if err := bson.Unmarshal(raw, &d); err != nil {
		t.Fatal(err)
	}
	if r := d.toCore(); len(r.Words) != 1 || r.More != nil {
		t.Errorf("%+v", r)
	}
	// And a file that is read once gets none.
	doc, err := toOCRDoc("6727a1f3c2b4e5d6f7a8b9c0", core.OCRResult{Words: []core.OCRWord{{Text: "14,2"}}})
	if err != nil {
		t.Fatal(err)
	}
	if raw, err = bson.Marshal(doc); err != nil || bson.Raw(raw).Lookup("more").Type != 0 {
		t.Errorf("%v, field more written for a file that was read once", err)
	}
}

// The document must stay below the 16 MB of MongoDB: with too many words only
// the first reading is stored.
func TestOCRDoc_Size(t *testing.T) {
	page := make([]core.OCRWord, maxStoredWords/3)
	for i := range page {
		page[i] = core.OCRWord{Text: "Aufzeichnungen", Source: core.SourceOCR, Confidence: 91.5, Page: 10, Line: i, Box: core.Box{X: 0.1, Y: 0.2, W: 0.3, H: 0.4}}
	}
	for _, tt := range []struct {
		r    core.OCRResult
		more int
	}{
		{core.OCRResult{Words: page, More: [][]core.OCRWord{page, page}}, 2},
		{core.OCRResult{Words: page, More: [][]core.OCRWord{page, page, page[:1]}}, 0},
	} {
		doc, err := toOCRDoc("6727a1f3c2b4e5d6f7a8b9c0", tt.r)
		if err != nil {
			t.Fatal(err)
		}
		raw, err := bson.Marshal(doc)
		if err != nil || len(doc.Words) != len(page) || len(doc.More) != tt.more || len(raw) > 15_000_000 {
			t.Errorf("%v, %d words, %d further readings, %d bytes; want %d further readings", err, len(doc.Words), len(doc.More), len(raw), tt.more)
		}
	}
}

// There and back through real BSON, without database: nothing may be lost.
func TestEntryDoc_RoundTrip(t *testing.T) {
	original := sampleEntry()
	original.Facts = append(original.Facts, core.Fact{ID: "f3", Name: "Kreatinin (Urin)", Value: "98", Unit: ptr("mg/dl"), Context: "urine"},
		core.Fact{ID: "f4", Name: "Menge", Value: "500", Unit: ptr("mg"), Field: "amount", Row: 2, Date: ptr("2026-03-09")})

	doc, err := toEntryDoc(original)
	if err != nil {
		t.Fatal(err)
	}
	raw, err := bson.Marshal(doc)
	if err != nil {
		t.Fatal(err)
	}
	var read entryDoc
	if err := bson.Unmarshal(raw, &read); err != nil {
		t.Fatal(err)
	}

	if got := read.toCore(); !reflect.DeepEqual(got, original) {
		t.Errorf("after BSON:\n%+v\nwant:\n%+v", got, original)
	}
	// Stored as "context", and only with a value that has one.
	if v, err := bson.Raw(raw).LookupErr("facts", "2", "context"); err != nil || v.StringValue() != "urine" {
		t.Errorf("context of f3 = %v, %v; want urine", v, err)
	}
	if _, err := bson.Raw(raw).LookupErr("facts", "0", "context"); err == nil {
		t.Error("f1 has a context, but none was given")
	}
	// The same for field, row and date. An entry from before has none of these
	// keys, which reads back as none (f1 to f3 above).
	for _, key := range []string{"field", "row", "date"} {
		if _, err := bson.Raw(raw).LookupErr("facts", "3", key); err != nil {
			t.Errorf("%s of f4: %v", key, err)
		}
		if _, err := bson.Raw(raw).LookupErr("facts", "0", key); err == nil {
			t.Errorf("f1 has a %s, but none was given", key)
		}
	}
}

// The revision is read from BSON, but never written by toEntryDoc: an
// inserted entry starts without it (revision 0), and only the conditional
// writes raise it.
func TestEntryDoc_Revision(t *testing.T) {
	e := sampleEntry()
	e.Revision = 4
	doc, err := toEntryDoc(e)
	if err != nil {
		t.Fatal(err)
	}
	raw, err := bson.Marshal(doc)
	if err != nil {
		t.Fatal(err)
	}
	if _, err := bson.Raw(raw).LookupErr("revision"); err == nil {
		t.Error("toEntryDoc writes a revision")
	}

	doc.Revision = 4
	if raw, err = bson.Marshal(doc); err != nil {
		t.Fatal(err)
	}
	var read entryDoc
	if err := bson.Unmarshal(raw, &read); err != nil {
		t.Fatal(err)
	}
	if got := read.toCore().Revision; got != 4 {
		t.Errorf("revision read %d, want 4", got)
	}
}

// documentDateSource survives BSON; an entry stored before 2026-11-23
// without the field reads as "document", in the entry and the short form.
func TestEntryDoc_DocumentDateSource(t *testing.T) {
	e := sampleEntry()
	e.DocumentDateSource = core.DateSourceImport
	doc, err := toEntryDoc(e)
	if err != nil {
		t.Fatal(err)
	}
	raw, _ := bson.Marshal(doc)
	var read entryDoc
	if err := bson.Unmarshal(raw, &read); err != nil {
		t.Fatal(err)
	}
	if got := read.toCore().DocumentDateSource; got != core.DateSourceImport {
		t.Errorf("after BSON: %q, want import", got)
	}
	var summary entrySummaryDoc
	if err := bson.Unmarshal(raw, &summary); err != nil {
		t.Fatal(err)
	}
	if got := summary.toCore().DocumentDateSource; got != core.DateSourceImport {
		t.Errorf("short form: %q, want import", got)
	}

	// Old entry: the field is missing.
	old, _ := bson.Marshal(bson.D{{Key: "_id", Value: bson.NewObjectID()}, {Key: "documentDate", Value: "2026-10-14"}})
	var oldDoc entryDoc
	if err := bson.Unmarshal(old, &oldDoc); err != nil {
		t.Fatal(err)
	}
	if got := oldDoc.toCore().DocumentDateSource; got != core.DateSourceDocument {
		t.Errorf("old entry: %q, want document", got)
	}
	var oldSummary entrySummaryDoc
	if err := bson.Unmarshal(old, &oldSummary); err != nil {
		t.Fatal(err)
	}
	if got := oldSummary.toCore().DocumentDateSource; got != core.DateSourceDocument {
		t.Errorf("old short form: %q, want document", got)
	}
}

func TestEntryDoc_NullAndEmptyLists(t *testing.T) {
	e := sampleEntry()
	e.DocumentDate = nil
	e.Issuer = nil
	e.Facts = nil
	e.Corrections = nil

	doc, err := toEntryDoc(e)
	if err != nil {
		t.Fatal(err)
	}
	raw, _ := bson.Marshal(doc)
	var m bson.M
	if err := bson.Unmarshal(raw, &m); err != nil {
		t.Fatal(err)
	}

	// Date and issuer are stored as null in the database (field present).
	for _, field := range []string{"documentDate", "issuer"} {
		if v, ok := m[field]; !ok || v != nil {
			t.Errorf("%s = %v (present: %v), want null", field, v, ok)
		}
	}
	// Lists are empty arrays, not null.
	for _, field := range []string{"facts", "corrections"} {
		if _, ok := m[field].(bson.A); !ok {
			t.Errorf("%s is %T, want an array", field, m[field])
		}
	}

	// An old document with null lists becomes empty lists when read.
	doc.Facts, doc.Corrections = nil, nil
	c := doc.toCore()
	if c.Facts == nil || c.Corrections == nil {
		t.Error("toCore must return empty lists instead of nil")
	}
}

func TestEntryDoc_UnitMissingWhenNil(t *testing.T) {
	doc, _ := toEntryDoc(sampleEntry())
	raw, _ := bson.Marshal(doc.Facts[1])
	var m bson.M
	_ = bson.Unmarshal(raw, &m)
	if _, ok := m["unit"]; ok {
		t.Errorf("unit should be missing when nil: %v", m)
	}
}

func TestEntryDoc_InvalidIDs(t *testing.T) {
	e := sampleEntry()
	e.ID = "not-an-objectid"
	if _, err := toEntryDoc(e); err == nil {
		t.Error("invalid entry ID must give an error")
	}
	e = sampleEntry()
	e.File.ID = ""
	if _, err := toEntryDoc(e); err == nil {
		t.Error("invalid file ID must give an error")
	}
}

func TestChunkDoc_RoundTrip(t *testing.T) {
	original := core.Chunk{
		EntryID:  "6727a1f3c2b4e5d6f7a8b9c0",
		Module:   "health",
		Position: 2,
		Text:     "Hämoglobin 14,2 g/dl",
		// Values that are not exactly representable in decimal as float32.
		Embedding: []float32{0.1, -0.33333334, 1e-7, 0.99999994, -1},
	}
	doc, err := toChunkDoc(original)
	if err != nil {
		t.Fatal(err)
	}
	if doc.ID.IsZero() {
		t.Error("a chunk needs its own _id")
	}

	raw, err := bson.Marshal(doc)
	if err != nil {
		t.Fatal(err)
	}
	var m bson.M
	_ = bson.Unmarshal(raw, &m)
	if _, ok := m["entryId"].(bson.ObjectID); !ok {
		t.Errorf("entryId is %T, want ObjectID (otherwise DeleteChunks finds nothing)", m["entryId"])
	}
	if _, ok := m["embedding"].(bson.A); !ok {
		t.Errorf("embedding is %T, want array (Atlas Vector Search)", m["embedding"])
	}

	var read chunkDoc
	if err := bson.Unmarshal(raw, &read); err != nil {
		t.Fatal(err)
	}
	if got := read.toCore(); !reflect.DeepEqual(got, original) {
		t.Errorf("after BSON:\n%+v\nwant:\n%+v", got, original)
	}
}

func TestChunkDoc_Invalid(t *testing.T) {
	if _, err := toChunkDoc(core.Chunk{EntryID: "x", Embedding: []float32{1}}); err == nil {
		t.Error("invalid entry ID must give an error")
	}
	if _, err := toChunkDoc(core.Chunk{EntryID: "6727a1f3c2b4e5d6f7a8b9c0"}); err == nil {
		t.Error("chunk without embedding must give an error")
	}
}

func TestNewID(t *testing.T) {
	a, b := NewID(), NewID()
	if a == b {
		t.Error("two IDs are equal")
	}
	if _, err := bson.ObjectIDFromHex(a); err != nil || len(a) != 24 {
		t.Errorf("%q is not an ObjectId: %v", a, err)
	}
}

func TestImportedAtBecomesUTC(t *testing.T) {
	e := sampleEntry()
	vienna := time.FixedZone("CET", 3600)
	e.ImportedAt = time.Date(2026, 11, 3, 19, 42, 7, 0, vienna) // = 18:42:07 UTC
	doc, _ := toEntryDoc(e)
	if doc.ImportedAt.Location() != time.UTC || doc.ImportedAt.Hour() != 18 {
		t.Errorf("ImportedAt = %v, want 18:42:07 UTC", doc.ImportedAt)
	}
}

// How an entry was read comes back as it was stored, and an entry from before
// says nothing about it.
func TestEntryDoc_Reading(t *testing.T) {
	for _, want := range []*core.Reading{nil, {Model: "gemini-test", Instruction: "0123456789ab", At: time.Date(2027, 1, 1, 18, 0, 0, 0, time.UTC)}} {
		e := sampleEntry()
		e.Reading = want
		doc, err := toEntryDoc(e)
		if err != nil {
			t.Fatal(err)
		}
		raw, err := bson.Marshal(doc)
		if err != nil {
			t.Fatal(err)
		}
		if _, err := bson.Raw(raw).LookupErr("reading"); (err == nil) != (want != nil) {
			t.Errorf("%+v: reading stored: %v", want, err == nil)
		}
		var read entryDoc
		if err := bson.Unmarshal(raw, &read); err != nil {
			t.Fatal(err)
		}
		if got := read.toCore().Reading; !reflect.DeepEqual(got, want) {
			t.Errorf("got %+v, want %+v", got, want)
		}
	}
}

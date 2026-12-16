package core

// VerifyWithoutWords updates the verification of a corrected file entry
// whose words of the original are missing (must not happen: the upload
// stores them before the entry). changed are the field paths the correction
// changed (Correct). Nothing can be searched, so:
//
//   - A changed field that is now corrected is corrected_unconfirmed,
//     without source, confidence and locations: a confirmation of the
//     recognized value says nothing about the new one. Its check from
//     before is kept in Recognized (on a second correction the first kept
//     check stays).
//   - A changed field set back to the recognized value gets that check back
//     (Recognized). Without one it is unconfirmed, or confirmed by the model
//     if the cross-check agreed (as in Verify).
//   - A field set to null is no longer checked (as in Verify).
//   - Every other field keeps its check.
//
// The counts are computed again; status, source, engine, checkedAt,
// nameRowRule and crossCheck stay. e.Verification must be checked.
func VerifyWithoutWords(e Entry, changed []string) Verification {
	old := e.Verification
	before := make(map[string]FieldCheck, len(old.Fields))
	for _, fc := range old.Fields {
		before[fc.Field] = fc
	}
	touched := map[string]bool{}
	for _, path := range changed {
		touched[checkField(path)] = true
	}

	v := old
	v.Fields = []FieldCheck{}
	for _, field := range checkedFields(e) {
		fc, had := before[field]
		switch {
		case had && !touched[field]:
			// The value did not change, nor does its check.
		case corrected(e, field):
			next := FieldCheck{Field: field, Status: FieldCorrectedUnconfirmed, Locations: []Location{}}
			switch {
			case had && fc.Recognized != nil:
				next.Recognized = fc.Recognized
			case had && !isCorrectedStatus(fc.Status):
				kept := fc
				kept.Recognized = nil
				next.Recognized = &kept
			}
			fc = next
		case had && fc.Recognized != nil:
			fc = *fc.Recognized
		case had && !isCorrectedStatus(fc.Status):
			// Changed without a correction before or after: keep the check.
		default:
			fc = FieldCheck{Field: field, Status: FieldUnconfirmed, Locations: []Location{}}
			if old.CrossCheck.agreed(field) {
				fc.Status = FieldConfirmed
				fc.Source = SourceModel
			}
		}
		v.Fields = append(v.Fields, fc)
	}
	v.count()
	return v
}

// checkedFields are the fields Verify checks, in its order: the document
// date (not one set from the import day), the issuer, the facts.
func checkedFields(e Entry) []string {
	var fields []string
	if e.DocumentDate != nil && e.DocumentDateSource != DateSourceImport {
		fields = append(fields, "documentDate")
	}
	if e.Issuer != nil {
		fields = append(fields, "issuer")
	}
	for _, f := range e.Facts {
		fields = append(fields, "facts."+f.ID)
	}
	return fields
}

// checkField is the checked field a correction path belongs to:
// "facts.f2.value" and "facts.f2.unit" belong to "facts.f2".
func checkField(path string) string {
	switch path {
	case "type", "documentDate", "issuer":
		return path
	}
	id, _ := factPath(path)
	return "facts." + id
}

func isCorrectedStatus(status string) bool {
	return status == FieldCorrectedConfirmed || status == FieldCorrectedUnconfirmed
}

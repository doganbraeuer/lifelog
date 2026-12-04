package core

// FieldReason names the rule a field of a request breaks: details.reason
// of 400 INVALID_REQUEST and WEAK_PASSWORD (docs/API.md, "Reasons for
// field errors"). The app builds its own text, in its own language, from
// details.field and details.reason (and details.min, details.max); the
// German message stays for older apps. A reason only comes with a field.
type FieldReason string

// The closed list of docs/API.md, "Reasons for field errors".
const (
	FieldReasonRequired          FieldReason = "required"           // missing, null, or empty after trimming
	FieldReasonWrongType         FieldReason = "wrong_type"         // wrong JSON type, not a whole number
	FieldReasonTooShort          FieldReason = "too_short"          // text shorter than allowed (min)
	FieldReasonTooLong           FieldReason = "too_long"           // text longer than allowed (max)
	FieldReasonTooMany           FieldReason = "too_many"           // a list or form field too often (max)
	FieldReasonOutOfRange        FieldReason = "out_of_range"       // number or date outside the limits (min, max)
	FieldReasonInvalidFormat     FieldReason = "invalid_format"     // string in the wrong format, a day that does not exist
	FieldReasonUnknownValue      FieldReason = "unknown_value"      // none of the allowed values
	FieldReasonUnknownField      FieldReason = "unknown_field"      // the field does not exist
	FieldReasonNotAllowed        FieldReason = "not_allowed"        // the field exists, but not here
	FieldReasonDuplicate         FieldReason = "duplicate"          // a value twice in a list
	FieldReasonBeforeStart       FieldReason = "before_start"       // a range would end before it begins
	FieldReasonRequiresAmount    FieldReason = "requires_amount"    // a unit without an amount
	FieldReasonControlCharacters FieldReason = "control_characters" // line break, tab …
	FieldReasonNoChange          FieldReason = "no_change"          // nothing would change
	FieldReasonInFuture          FieldReason = "in_future"          // a point in time or day in the future
)

// TextReason checks a short text such as a display name or a consent
// version: whitespace at the edges removed, then 1 to maxChars characters
// of valid UTF-8 without control characters. It returns the reason of the
// first broken rule, or "" if the text is fine.
func TextReason(s string, maxChars int) FieldReason {
	t, reason := checkText(s, maxChars)
	if reason != "" {
		return reason
	}
	if t == "" {
		return FieldReasonRequired
	}
	return ""
}

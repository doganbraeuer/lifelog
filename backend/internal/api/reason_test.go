package api

import (
	"encoding/json"
	"fmt"
	"strings"
	"testing"

	"lifelog/backend/internal/core"
)

// details.reason of the account endpoints (API.md 3.13, 3.14, 3.15).
func TestTextFieldDetails(t *testing.T) {
	cases := []struct {
		raw  string // "" = field missing
		want string
	}{
		{"", "map[field:displayName reason:required]"},
		{`null`, "map[field:displayName reason:required]"},
		{`"   "`, "map[field:displayName reason:required]"},
		{`5`, "map[field:displayName reason:wrong_type]"},
		{`"` + strings.Repeat("x", 51) + `"`, "map[field:displayName max:50 reason:too_long]"},
		{`"a\tb"`, "map[field:displayName reason:control_characters]"},
	}
	for _, c := range cases {
		got := fmt.Sprint(textFieldDetails("displayName", json.RawMessage(c.raw), core.MaxDisplayNameChars))
		if got != c.want {
			t.Errorf("%s: %s, want %s", c.raw, got, c.want)
		}
	}
}

func TestTimeZoneReason(t *testing.T) {
	for raw, want := range map[string]core.FieldReason{
		`null`:        core.FieldReasonRequired,
		`""`:          core.FieldReasonRequired,
		`3`:           core.FieldReasonWrongType,
		`"Mars/Base"`: core.FieldReasonUnknownValue,
	} {
		if got := timeZoneReason(json.RawMessage(raw)); got != want {
			t.Errorf("%s: %s, want %s", raw, got, want)
		}
	}
}

func TestWeakPasswordDetails(t *testing.T) {
	for p, want := range map[core.PasswordProblem]string{
		core.PasswordTooShort:  "map[field:newPassword min:10 reason:too_short]",
		core.PasswordTooLong:   "map[field:newPassword max:72 reason:too_long]",
		core.PasswordUnchanged: "map[field:newPassword reason:no_change]",
	} {
		if got := fmt.Sprint(weakPasswordDetails(p)); got != want {
			t.Errorf("%s: %s, want %s", p, got, want)
		}
	}
}

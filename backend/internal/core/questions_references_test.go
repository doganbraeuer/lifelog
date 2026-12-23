package core

import (
	"math/rand"
	"regexp"
	"slices"
	"strconv"
	"strings"
	"testing"
)

var threeSources = []Source{{Number: 1}, {Number: 2}, {Number: 3}}

// References without a source leave the text where that is safe. All cases
// with three sources.
func TestBuildAnswer_RemovesMissingReferences(t *testing.T) {
	cases := []struct{ name, text, want string }{
		{"list keeps its valid number", "Hb 14,2 [1, 4].", "Hb 14,2 [1]."},
		{"list keeps several valid numbers", "Hb 14,2 [4,3, 1,0].", "Hb 14,2 [3, 1]."},
		{"list with the app's spaces", "Hb 14,2 [1,\u00A04].", "Hb 14,2 [1]."},
		{"number too large for an int", "Hb 14,2 [1, 99999999999999999999].", "Hb 14,2 [1]."},
		{"after a valid one, then the end", "Hb 14,2 [1] [4].", "Hb 14,2 [1]."},
		{"before a valid one", "Hb 14,2 [4] [1].", "Hb 14,2 [1]."},
		{"last characters of the text", "Hb 14,2 [1] [4]", "Hb 14,2 [1]"},
		{"spaces at the end of the text", "Hb 14,2 [1] [4]  ", "Hb 14,2 [1]"},
		{"end of a sentence", "14,2 [4]. Danach 13,9 [1]", "14,2. Danach 13,9 [1]"},
		{"several closing characters", "(Hb 14,2 [4]). Danach [1]", "(Hb 14,2). Danach [1]"},
		{"before a letter", "14,2 [4] mg [1]", "14,2 mg [1]"},
		{"before an umlaut", "14,2 [4] über [1]", "14,2 über [1]"},
		{"no spaces: the next bracket separates", "14,2[4][1]", "14,2[1]"},
		{"next bracket without a space: the space before stays", "14,2 [4][1]", "14,2 [1]"},
		{"in parentheses", "(14,2 [4]) x [1]", "(14,2) x [1]"},
		{"two in a row, from the last to the first", "x [4] [5]. [1]", "x. [1]"},
		{"two in a row at the end", "Hb [1] x [4] [5].", "Hb [1] x."},
		{"list item", "- [4] Hb [1]", "- Hb [1]"},
		{"start of the text: the spaces after it go", "[4] Hb [1]", "Hb [1]"},
		{"two at the start", "[4] [5] Hb [1]", "Hb [1]"},
		{"start of a line", "Hb [1]\n[4] CRP", "Hb [1]\nCRP"},
		{"before a line break", "Hb 14,2 [4]\nCRP 0,5 [1]", "Hb 14,2\nCRP 0,5 [1]"},
		{"before a Windows line break", "Hb 14,2 [4].\r\n5 mg [1]", "Hb 14,2.\r\n5 mg [1]"},
		{"alone on a line", "Hb [1]\n[4]\nCRP", "Hb [1]\n\nCRP"},
	}
	for _, c := range cases {
		if a := BuildAnswer(c.text, threeSources, "de"); !a.Found || a.Text != c.want {
			t.Errorf("%s: %+q → %+q, want %+q", c.name, c.text, a.Text, c.want)
		}
	}
}

// Where removing could change what the text says, it stays as the model
// wrote it. The valid [1] in front keeps the answer from being "nothing
// found".
func TestBuildAnswer_KeepsUnsafeReferences(t *testing.T) {
	cases := []struct{ name, text string }{
		{"digit: 1234", "12 [4]34 mg"},
		{"space and digit: 12 34", "12 [4] 34 mg"},
		{"comma, space, digit: 12, 5", "12 [4], 5 mg"},
		{"full stop, space, digit: 12. 5", "12 [4]. 5 Tabletten"},
		{"exponent: 12.e3", "12 [4].e3 mg"},
		{"decimal comma: 12,5", "12 [4],5 mg"},
		{"slash: 12/80", "12 [4]/80"},
		{"percent sign: 12%", "12 [4]%"},
		{"hyphen: 3-5", "3 [4]-5"},
		{"sign after a space: 3 -5", "3 [4] -5"},
		{"quote", "12 [4]\"34\""},
		{"letter without a space", "12 [4]mg"},
		{"Arabic digit", "12 [4]. \u0663"},
		{"fraction", "12 [4], \u00BD Tablette"},
		{"no-break space", "12 [4]\u00A034"},
		{"thin space", "12 [4]\u200934"},
		{"zero width space", "12 [4]\u200B34"},
		{"zero width no-break space", "12 [4]\uFEFF34"},
		{"no-break space before a letter", "12 [4]\u00A0mg"},
		{"invisible after a comma", "12 [4],\u200B5 mg"},
		{"invisible after comma and space", "12 [4], \u200B5 mg"},
		{"tab", "12 [4]\t34"},
		{"carriage return alone", "12 [4]\r34"},
		{"bracket", "x [4, [9]] y"},
		{"would form [4, 2]", "x [4, [9]2]"},
		{"would form [2, 3]", "x [2[9], 3]"},
		// Only the comparison of the references at the end catches these: a
		// line break is allowed after a reference and inside a list.
		{"would form [2,3] over a line break", "x [2[9]\n,3]"},
		{"would form [2,3] after the comma", "x [2 [9],\n3]"},
		{"would form [8,9], without a source", "x [8[9]\n,9]"},
		{"then nothing else is removed either", "y [4]. x [2[9]\n,3]"},
		{"only valid references", "x [01,\n3] [2,3] [1]"},
	}
	for _, c := range cases {
		text := "Hb [1]: " + c.text
		if a := BuildAnswer(text, threeSources, "de"); !a.Found || a.Text != text {
			t.Errorf("%s: %+q → %+q, want it unchanged", c.name, text, a.Text)
		}
	}
}

// "Nothing found" is decided on the model's text, and the sources are the
// same as before the clean-up.
func TestBuildAnswer_MissingReferencesAndSources(t *testing.T) {
	a := BuildAnswer("A [3, 4]. B [5]. C [1].", threeSources, "de")
	if a.Text != "A [3]. B. C [1]." || len(a.Sources) != 2 || a.Sources[0].Number != 1 || a.Sources[1].Number != 3 {
		t.Errorf("= %+v", a)
	}
	if a := BuildAnswer("Hb 14,2 [4].", threeSources, "de"); a.Found || a.Text != NotFoundText("de") {
		t.Errorf("only a missing reference: %+v, want NoHit", a)
	}
}

// Numbers as a reader sees them: digit groups with spaces or separators in
// between, or an exponent, are one number.
var numberSeen = regexp.MustCompile(`\d+(?:(?:[ \x{A0}\x{2009}]+|[ \x{A0}\x{2009}]*[.,:/%-][ \x{A0}\x{2009}]*|\.?[eE][+-]?)\d+)*`)

var invisible = strings.NewReplacer("\u200B", "", "\uFEFF", "", "\r", "")

// numbersSeen lists the numbers of a text, a reference separates them.
func numbersSeen(text string) []string {
	return numberSeen.FindAllString(invisible.Replace(citation.ReplaceAllString(text, "|")), -1)
}

// restOf is the text without references and ordinary spaces.
func restOf(text string) string {
	return strings.ReplaceAll(citation.ReplaceAllString(text, ""), " ", "")
}

// checkReferences compares the references before and after: each one stays
// as it is, is reduced to its valid numbers, or is gone without any.
func checkReferences(before, after string) bool {
	left := citation.FindAllString(after, -1)
	for _, ref := range citation.FindAllString(before, -1) {
		valid := []string{}
		numbers := regexp.MustCompile(`\d+`).FindAllString(ref, -1)
		for _, digits := range numbers {
			if n, err := strconv.Atoi(digits); err == nil && n >= 1 && n <= 3 {
				valid = append(valid, digits)
			}
		}
		switch {
		case len(left) > 0 && left[0] == ref:
			left = left[1:]
		case len(valid) == 0: // removed
		case len(left) > 0 && left[0] == "["+strings.Join(valid, ", ")+"]":
			left = left[1:]
		default:
			return false
		}
	}
	return len(left) == 0
}

// Random texts: no number joined, no new reference, nothing else lost.
func TestBuildAnswer_RandomReferences(t *testing.T) {
	const seed, texts = 20261222, 20000
	pieces := []string{
		"[4]", "[4]", "[5]", "[0]", "[4, 5]", "[1]", "[2]", "[1, 4]", "[4,\u00A03]", "[99999999999999999999]",
		" ", " ", " ", "  ", "\n", "\r\n", "\r", "\t", "\u00A0", "\u2009", "\u200B", "\uFEFF",
		"12", "3", "5", "14,2", "e3", "E-3", "mg", "Hb", "ü", "½",
		".", ",", ";", ":", "!", "?", ")", "(", "[", "]", "/", "%", "-", "+", "\"", "’",
	}
	// Mostly brackets and commas, so that removing one often forms another
	// reference and the comparison at the end has to catch it.
	nested := []string{"[", "[", "[2", "]", "3]", "2", "3", "9", ",", ",", "\n", " ", "[4]", "[4]", "[9]"}
	r := rand.New(rand.NewSource(seed))
	changed := 0
	for i := 0; i < texts; i++ {
		from := pieces
		if i%2 == 1 {
			from = nested
		}
		parts := make([]string, 2+r.Intn(12))
		for j := range parts {
			parts[j] = from[r.Intn(len(from))]
		}
		parts[r.Intn(len(parts))] = "[1]"
		before := strings.TrimSpace(strings.Join(parts, ""))
		if len(ParseCitations(before, 3)) == 0 {
			continue // "[" and "]" around it can make it something else
		}
		after := BuildAnswer(before, threeSources, "de").Text
		if after != before {
			changed++
		}
		if !slices.Equal(numbersSeen(before), numbersSeen(after)) {
			t.Fatalf("text %d: numbers changed: %+q → %+q", i, before, after)
		}
		if !checkReferences(before, after) {
			t.Fatalf("text %d: references changed: %+q → %+q", i, before, after)
		}
		if strings.TrimSpace(restOf(before)) != strings.TrimSpace(restOf(after)) {
			t.Fatalf("text %d: something else changed: %+q → %+q", i, before, after)
		}
	}
	if changed < texts/10 {
		t.Errorf("only %d of %d texts changed: the test checks too little", changed, texts)
	}
	t.Logf("seed %d: %d texts, %d changed", seed, texts, changed)
}

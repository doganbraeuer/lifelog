package core

import "testing"

// What the readings of one page show together at the place of a value with a field.
func TestVerify_ValuesWithAField_SeveralReadings(t *testing.T) {
	amount := func(value, unit string) []Fact { return list(fieldFact("amount", value, unit, 0, "")) }
	row := func(f Fact) []Fact {
		return list(f, fieldFact("medicine", "Beispielan", "", 2, ""), fieldFact("intake", "0-0-1", "", 2, ""),
			fieldFact("medicine", "Musterol", "", 1, ""), fieldFact("strength", "400", "mg", 1, ""), fieldFact("intake", "1-0-1", "", 1, ""))
	}
	const plan = "Musterol  400 mg  1-0-1\nBeispielan  20 mg  0-0-1"
	for _, c := range []valueCase{
		{"one reading shows a digit more", "infusion", amount("4", "mg"), false, []string{"Menge  4 mg", "Menge  41 mg", "Menge  4 mg"}},
		{"one reading shows decimals", "infusion", amount("3", "mg"), false, []string{"Menge  3 mg", "Menge  3,7 mg", "Menge  3 mg"}},
		{"one reading shows a decimal sign", "infusion", amount("75", "mg"), false, []string{"Menge  75 mg", "Menge  7,5 mg", "Menge  75 mg"}},
		{"the others lost the decimal sign", "infusion", amount("7,5", "mg"), true, []string{"Menge  75 mg", "Menge  7,5 mg", "Menge  75 mg"}},
		{"a decimal sign read twice", "infusion", amount("7,5", "mg"), true, []string{"Menge  7,'5 mg", "Menge  7,'5 mg"}},
		{"dots read into the number", "infusion", amount("31,4", "mg"), true, []string{"Menge  31,4 mg", "Menge  3.,1.4 mg", "Menge  3.,1.4 mg"}},
		{"one reading shows a digit more behind the sign", "infusion", amount("7,5", "mg"), true, []string{"Menge  7,5 mg", "Menge  7,51 mg", "Menge  7,5 mg"}},
		{"more readings show another number", "infusion", amount("500", "mg"), false, []string{"Menge  500 mg", "Menge  600 mg", "Menge  600 mg"}},
		{"one reading shows another number", "infusion", amount("500", "mg"), true, []string{"Menge  500 mg", "Menge  600 mg", "Menge  500 mg"}},
		{"as many show another number, the first one too", "infusion", amount("500", "mg"), false, []string{"Menge  600 mg", "Menge  500 mg"}},
		{"another word with the same number", "infusion", list(fieldFact("place", "Raum 3", "", 0, "")), true, []string{"Raum 3", "Raun 3", "Raun 3"}},
		{"another number in a text", "infusion", list(fieldFact("place", "Raum 3", "", 0, "")), false, []string{"Raum 3", "Raum 8", "Raum 8"}},
		{"only one reading shows the word", "infusion", list(fieldFact("preparation", "Ferromust", "", 0, "")), true, []string{"Fenomust", "Ferromust", "Fenomust"}},

		{"one reading puts the cell into the row above", "prescription", row(fieldFact("strength", "20", "mg", 1, "")), false,
			[]string{"Musterol  20 mg  1-0-1\nBeispielan  400 mg  0-0-1", plan, plan}},
		{"and the right row", "prescription", row(fieldFact("strength", "20", "mg", 2, "")), true,
			[]string{"Musterol  20 mg  1-0-1\nBeispielan  400 mg  0-0-1", plan, plan}},
		{"as many readings for another row", "prescription", row(fieldFact("strength", "20", "mg", 1, "")), false,
			[]string{"Musterol  20 mg  1-0-1\nBeispielan  400 mg  0-0-1", plan}},
		// The first reading has lost what says which row it is, the second one the value.
		{"another reading shows the rest of the line", "prescription", row(fieldFact("strength", "20", "mg", 2, "")), true,
			[]string{"Musterol  400 mg  1-0-1\nBsplan an  20 mg  0-0-7  täglich", "Musterol  400 mg  1-0-1\nBeispielan  2O mg  0-0-1  täglich"}},
	} {
		c.check(t, valueEntry(c.kind, c.facts...))
	}
}

// What only the OCR gets wrong is printed so in a text layer.
func TestVerify_ValuesWithAField_TextLayer(t *testing.T) {
	sign := valueEntry("infusion", fieldFact("amount", "7,5", "mg", 0, ""))
	if got := field(t, Verify(sign, columnsPage(SourcePDFText, "Menge  7,'5 mg"), checkTime), "facts.f1").Status; got != FieldUnconfirmed {
		t.Errorf("two signs: %s", got)
	}
	page := letterPage([]string{"7,59|4"}, []string{"7,59|4"})
	letter := valueEntry("infusion", fieldFact("amount", "7,5", "g", 2, ""), fieldFact("preparation", "Ferromust", "", 2, "2026-03-02"),
		fieldFact("preparation", "Ferromust", "", 1, "2026-03-01"), fieldFact("amount", "200", "mg", 1, ""))
	for _, words := range append([][]OCRWord{page.Words}, page.More...) {
		for i := range words {
			words[i].Source = SourcePDFText
		}
	}
	if got := field(t, Verify(letter, page, checkTime), "facts.f1").Status; got != FieldUnconfirmed {
		t.Errorf("a letter as a digit: %s", got)
	}
}

// A line that two other ones share shows neither of them.
func TestValueReading_SameLineIn(t *testing.T) {
	page := columnsPage(SourceOCR, "Musterol  400 mg  morgens", "Musterol  400 mg  morgens", "Musterol  400 mg  morgens")
	c := readingsOf(valueEntry("prescription"), newReadings(valueEntry("prescription"), page))
	c.readings[2].lineOf = []int{0, 0, 1, 1} // "mg" and "morgens" have slipped into the next line
	if line, ok := c.readings[0].sameLineIn(c.readings[1], 0); !ok || line != 0 {
		t.Errorf("the same line: %d, %t", line, ok)
	}
	if line, ok := c.readings[0].sameLineIn(c.readings[2], 0); ok {
		t.Errorf("half a line: %d", line)
	}
}

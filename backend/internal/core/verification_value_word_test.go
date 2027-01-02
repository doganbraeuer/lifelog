package core

import "testing"

// A word ends at a sign that is no letter, digit or single hyphen.
func TestVerify_WordsBetweenSigns(t *testing.T) {
	prep := func(name string) []Fact { return list(fieldFact("preparation", name, "", 0, "")) }
	const glued = "Inf: A)Ferromust B)Magnemust\nZinkomust+Oxymust--47"
	for _, c := range []valueCase{
		{"behind a bracket", "infusion", prep("Ferromust"), true, []string{glued}},
		{"behind a bracket, the second", "infusion", prep("Magnemust"), true, []string{glued}},
		{"before a plus", "infusion", prep("Zinkomust"), true, []string{glued}},
		{"between a plus and two dashes", "infusion", prep("Oxymust"), true, []string{glued}},
		{"behind two dashes", "infusion", prep("Oxymust"), true, []string{"47--Oxymust"}},
		{"two words, the first behind a bracket", "infusion", prep("Ferromust forte"), true, []string{"A)Ferromust forte"}},
		{"two words, a plus behind the second", "infusion", prep("Ferromust forte"), true, []string{"Ferromust forte+Magnemust"}},
		{"with a number", "infusion", prep("Vit. B12"), true, []string{"Inf: A)Vit. B12+Magnemust"}},
		{"a number that goes on", "infusion", prep("Vit. B12"), false, []string{"Inf: Vit. B12,5 mg"}},
		{"only a part of the word", "infusion", prep("Ferro"), false, []string{glued}},
		{"the end of the word", "infusion", prep("must"), false, []string{glued}},
		{"the letter of the list", "infusion", prep("A"), false, []string{glued}},
		{"behind a hyphen", "doctor_letter", list(fieldFact("result", "Mangel", "", 0, "")), false, []string{"Vitamin-D-Mangel, Eisenmangel"}},
		{"before a hyphen", "doctor_letter", list(fieldFact("result", "Vitamin", "", 0, "")), false, []string{"Vitamin-D-Mangel"}},
		{"before a hyphen at the end", "doctor_letter", list(fieldFact("result", "Eisen", "", 0, "")), false, []string{"Eisen- und Vitaminmangel"}},

		{"a count before the word", "infusion", prep("Ferromust"), true, []string{"A) 2xFerromust"}},
		{"a count before a word with a number", "infusion", prep("VitB12"), true, []string{"A) 2xVitB12"}},
		{"a count before another word", "infusion", prep("VitB"), false, []string{"A) 2xVitC"}},
		{"no count", "infusion", prep("orem"), false, []string{"A) Axorem 2Axorem B12xorem"}},
		{"a part of a number", "infusion", list(fieldFact("amount", "500", "ml", 0, "")), false, []string{"A) 2.500 ml"}},
	} {
		c.check(t, valueEntry(c.kind, c.facts...))
	}
}

// A capital I and a small l look the same in many prints.
func TestVerify_CapitalIAndSmallL(t *testing.T) {
	for _, c := range []struct {
		name, value, printed string
		ocr, pdf             bool
	}{
		{"I read as l", "UBIc", "UBlc", true, false},
		{"l read as I", "Kalmust", "KaImust", true, false},
		{"both right", "UBIc", "UBIc", true, true},
		{"capitals", "Ferritin", "FERRITIN", true, true},
		{"another letter", "UBIc", "UBtc", false, false},
		{"a digit", "UBIc", "UB1c", false, false},
		{"at the start", "Ironmust", "lronmust", false, false},
		{"at the end", "Vitamin CI", "Vitamin Cl", false, false},
		{"behind a sign", "lronmust", "A)Ironmust", false, false},
		{"before a sign", "VitaminCl", "VitaminCI+Magnemust", false, false},
	} {
		for source, want := range map[string]bool{SourceOCR: c.ocr, SourcePDFText: c.pdf} {
			valueCase{c.name, "infusion", nil, want, nil}.checkOn(t, valueEntry("infusion", fieldFact("preparation", c.value, "", 0, "")), func(s string, _ ...string) OCRResult {
				return columnsPage(source, "Inf: "+c.printed)
			})
		}
	}
}

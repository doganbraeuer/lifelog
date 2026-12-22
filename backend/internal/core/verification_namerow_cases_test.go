package core

import (
	"strings"
	"testing"
)

// Short synthetic rows as OCR reads them ("|" starts the next visual row,
// "~" the next page) and one fact as a model could return it. want: whether the strict rule
// may confirm the fact. No second model agrees, so only the rows count.
func TestNameRowRule_Probes(t *testing.T) {
	tests := []struct {
		name                    string
		rows                    string
		fact, value, unit, flag string
		want                    bool
	}{
		{"another word after the name", "Bilirubin direkt 1", "Bilirubin gesamt", "1", "", "", false},
		{"name only the start of a longer word", "Eisenbindungskapazität 4", "Eisen", "4", "", "", false},
		{"urine strip: reference after the ++ result", "Eiweiß ++ negativ", "Eiweiß", "negativ", "", "", false},
		{"urine strip: ++ is the result", "Eiweiß ++ negativ", "Eiweiß", "++", "", "", true},
		{"urine strip: reference after the - result", "Eiweiß - negativ", "Eiweiß", "negativ", "", "", false},
		{"bound after a urine result", "Eiweiß ++ <15 mg/dl", "Eiweiß", "<15", "mg/dl", "", false},
		{"bound after a word result", "Glukose negativ <50 mg/dl", "Glukose", "<50", "mg/dl", "", false},
		{"word value right after a shorter name", "Nitrit positiv", "Nitrit Urin", "positiv", "", "", true},
		{"shorter name: reference after the word result", "Nitrit positiv negativ", "Nitrit Urin", "negativ", "", "", false},
		{"two shorter rows with different word values, first", "Nitrit positiv|Nitrit negativ", "Nitrit Urin", "positiv", "", "", false},
		{"two shorter rows with different word values, second", "Nitrit positiv|Nitrit negativ", "Nitrit Urin", "negativ", "", "", false},
		{"two shorter rows, qualifiers on the rows above", "Urin|Nitrit negativ|Serum|Nitrit positiv", "Nitrit Urin", "positiv", "", "", false},
		{"complete row wins over a shorter one with a word value", "Nitrit Urin negativ|Nitrit positiv", "Nitrit Urin", "positiv", "", "", false},
		{"letter mark before a word value", "Nitrit H positiv negativ", "Nitrit Urin", "positiv", "", "H", true},
		{"two shorter rows with different values", "Glukose 94 mg/dl|Glukose 110 mg/dl", "Glukose nüchtern", "94", "mg/dl", "", false},
		{"two shorter rows with different values, reversed", "Glukose 110 mg/dl|Glukose 94 mg/dl", "Glukose nüchtern", "94", "mg/dl", "", false},
		{"two longer rows with different values", "Glukose nüchtern 94 mg/dl|Glukose postprandial 110 mg/dl", "Glukose", "94", "mg/dl", "", false},
		{"two complete rows with different values, first", "Glukose 94 mg/dl|Glukose 110 mg/dl", "Glukose", "94", "mg/dl", "", false},
		{"shorter row with more name words wins", "Glukose 94 mg/dl|Glukose Plasma 110 mg/dl", "Glukose Plasma nüchtern", "110", "mg/dl", "", true},
		{"shorter row with fewer name words loses", "Glukose 94 mg/dl|Glukose Plasma 110 mg/dl", "Glukose Plasma nüchtern", "94", "mg/dl", "", false},
		{"longer row with every name word wins", "Glukose 94 mg/dl|Glukose Plasma nüchtern 110 mg/dl", "Glukose Plasma", "110", "mg/dl", "", true},
		{"shorter row loses to a longer row with every name word", "Glukose 94 mg/dl|Glukose Plasma nüchtern 110 mg/dl", "Glukose Plasma", "94", "mg/dl", "", false},
		{"shorter name, unit before the value", "Kalium mmol/l 4,1", "Kalium Serum", "4,1", "mmol/l", "", true},
		{"shorter name, mark before the value", "Kalium H 5,4 mmol/l", "Kalium Serum", "5,4", "mmol/l", "H", true},
		{"shorter name, unit and mark before the value", "Kalium mmol/l H 5,4", "Kalium Serum", "5,4", "mmol/l", "H", true},
		{"shorter name, value written together with its unit", "Kalium 4,1mmol/l", "Kalium Serum", "4,1", "mmol/l", "", true},
		{"value written together with its unit", "Kalium 4,1mmol/l", "Kalium", "4,1", "mmol/l", "", true},
		{"name over a line break, value of the next name", "Bilirubin|gesamt 0,8 mg/dl|Bilirubin direkt 0,2 mg/dl", "Bilirubin gesamt", "0,2", "mg/dl", "", false},
		{"short name inside a longer word", "MCHC 33 g/dl", "MCH", "33", "g/dl", "", false},
		{"short name word inside a hyphenated word", "Vitamin-D3 18 ng/ml", "Vitamin D", "18", "ng/ml", "", false},
		{"two name words in one hyphenated word", "Gamma-GT 18 U/l", "Gamma GT", "18", "U/l", "", true},
		{"another word after a hyphen", "Bilirubin-direkt 0,2 mg/dl", "Bilirubin gesamt", "0,2", "mg/dl", "", false},
		{"dash before another word", "Bilirubin - direkt 0,2 mg/dl", "Bilirubin gesamt", "0,2", "mg/dl", "", false},
		{"dash rows: value of the neighbour row", "Bilirubin - gesamt 0,8 mg/dl|Bilirubin - direkt 0,2 mg/dl", "Bilirubin gesamt", "0,2", "mg/dl", "", false},
		{"mark before another word", "Bilirubin H direkt 0,2 mg/dl", "Bilirubin gesamt", "0,2", "mg/dl", "H", false},
		{"unit before another word", "Bilirubin mg/dl direkt 0,2", "Bilirubin gesamt", "0,2", "mg/dl", "", false},
		{"another time in the name", "Glukose 60 min 155 mg/dl", "Glukose 120 min", "60", "mg/dl", "", false},
		{"number with a time word is part of the name", "Glukose 60 min 155 mg/dl", "Glukose nüchtern", "60", "mg/dl", "", false},
		{"reference bound after the result", "Glukose 94 mg/dl 70 - 100", "Glukose", "70", "mg/dl", "", false},
		{"hyphenated name split into words", "LDL-Cholesterin 104 mg/dl", "LDL Cholesterin", "104", "mg/dl", "", true},
		{"urine strip: reference with ++ read as a mark", "Eiweiß ++ negativ", "Eiweiß", "negativ", "", "++", false},
		{"word result before the reference", "Nitrit positiv negativ", "Nitrit", "positiv", "", "", true},
		{"own row next to a neighbour row", "Bilirubin gesamt 0,8 mg/dl|Bilirubin direkt 0,2 mg/dl", "Bilirubin gesamt", "0,8", "mg/dl", "", true},
		{"two shorter rows with different letters", "Blutgruppe A|Blutgruppe B", "Blutgruppe Kind", "B", "", "", false},
		{"two hyphenated longer names with different values", "Glukose-Serum 94 mg/dl|Glukose-Urin 9 mg/dl", "Glukose", "9", "mg/dl", "", false},
		{"hyphenated name, dash before another word", "LDL-Cholesterin – direkt 104 mg/dl", "LDL Cholesterin berechnet", "104", "mg/dl", "", false},
		{"hyphenated name, another word", "LDL-Cholesterin direkt 104 mg/dl", "LDL Cholesterin berechnet", "104", "mg/dl", "", false},
		{"hyphenated name, dash between name words", "LDL-Cholesterin – direkt 104 mg/dl", "LDL Cholesterin direkt", "104", "mg/dl", "", true},
		{"two shorter rows, one value written with its unit", "LDL-Cholesterin 88mg/dl|LDL-Cholesterin 104 mg/dl", "LDL Cholesterin berechnet", "104", "mg/dl", "", false},
		{"two shorter rows, both units apart", "LDL-Cholesterin 88 mg/dl|LDL-Cholesterin 104 mg/dl", "LDL Cholesterin berechnet", "104", "mg/dl", "", false},
		{"bound after words instead of a result", "LDL-Cholesterin nicht bestimmbar <115 mg/dl", "LDL Cholesterin", "<115", "mg/dl", "", false},
		{"bound after a dash instead of a result", "LDL-Cholesterin – <115 mg/dl", "LDL Cholesterin", "<115", "mg/dl", "", false},
		{"result before a bound", "LDL-Cholesterin 104 mg/dl <115", "LDL Cholesterin", "104", "mg/dl", "", true},
		{"two shorter rows with word values, one marked", "Nitrit H positiv|Nitrit negativ", "Nitrit Urin", "negativ", "", "", false},
		{"two complete rows with different values, second", "Glukose 94 mg/dl|Glukose 110 mg/dl", "Glukose", "110", "mg/dl", "", false},
		{"two shorter rows, other value written with its unit", "Kalium 4,1mmol/l|Kalium 5,4 mmol/l", "Kalium Serum", "5,4", "mmol/l", "", false},
		{"bound after a reference label", "Glukose negativ Ref. <50 mg/dl", "Glukose", "<50", "mg/dl", "", false},
		{"bound after words and a reference label", "LDL-Cholesterin nicht bestimmbar Ref. <115 mg/dl", "LDL Cholesterin", "<115", "mg/dl", "", false},
		{"bound after the result and a reference label", "LDL-Cholesterin 104 mg/dl Ref. <115 mg/dl", "LDL Cholesterin", "<115", "mg/dl", "", false},
		{"two hyphenated shorter rows with different word values", "Probe A|HBs-Antigen negativ|Probe B|HBs-Antigen positiv", "HBs Antigen Probe A", "positiv", "", "", false},
		{"two hyphenated shorter rows with different word values, reversed", "Probe B|HBs-Antigen positiv|Probe A|HBs-Antigen negativ", "HBs Antigen Probe A", "positiv", "", "", false},
		{"hyphenated shorter row with a word value", "HBs-Antigen positiv", "HBs Antigen Serum", "positiv", "", "", true},
		{"complete row with another word value", "HBs-Antigen Probe A negativ|HBs-Antigen Probe B positiv", "HBs Antigen Probe A", "positiv", "", "", false},
		{"two shorter rows, labels on the rows above", "berechnet|LDL-Cholesterin 88mg/dl|direkt|LDL-Cholesterin 104 mg/dl", "LDL Cholesterin berechnet", "104", "mg/dl", "", false},
		{"dash between name and value", "LDL-Cholesterin - 104 mg/dl", "LDL Cholesterin", "104", "mg/dl", "", true},

		// Rows without units.
		{"value of the longer row, no units", "Glukose 94|Glukose nüchtern 110", "Glukose", "110", "", "", false},
		{"own complete row next to a longer row, no units", "Glukose 94|Glukose nüchtern 110", "Glukose", "94", "", "", true},
		{"two complete rows without units, first", "Glukose 94|Glukose 110", "Glukose", "94", "", "", false},
		{"two complete rows without units, second", "Glukose 94|Glukose 110", "Glukose", "110", "", "", false},
		{"dash before another word, no unit", "Bilirubin - direkt 0,2", "Bilirubin gesamt", "0,2", "", "", false},
		{"number with a time word, no unit", "Glukose 60 min 155", "Glukose nüchtern", "60", "", "", false},
		{"bound after a reference label, no unit", "Glukose negativ Ref. <50", "Glukose", "<50", "", "", false},
		{"shorter name before a colon, no unit", "Mittelwert Tag: 133/85", "Mittelwert Tag Blutdruck", "133/85", "", "", true},
		{"name in two longer rows, no units", "Bilirubin gesamt 0,8|Bilirubin direkt 0,2", "Bilirubin", "0,2", "", "", false},
		{"two hyphenated shorter rows with different word values, no labels", "HBs-Antigen negativ|HBs-Antigen positiv", "HBs Antigen Probe A", "positiv", "", "", false},
		{"hyphenated name word: bound after words, no unit", "LDL-Cholesterin nicht bestimmbar <115", "LDL-Cholesterin", "<115", "", "", false},
		{"hyphenated name, dash before another word, no unit", "LDL-Cholesterin – direkt 104", "LDL Cholesterin berechnet", "104", "", "", false},
		{"bound after a ++ result, no unit", "Eiweiß ++ <15", "Eiweiß", "<15", "", "", false},
		{"name goes on after a hyphen, no unit", "Glukose-nüchtern 94", "Glukose", "94", "", "", true},
		{"hyphenated name, dash between name words, no unit", "LDL-Cholesterin – direkt 104", "LDL Cholesterin direkt", "104", "", "", true},

		// Units.
		{"two units: the other unit is not next to the value", "HbA1c 5,4 % 36 mmol/mol", "HbA1c", "5,4", "mmol/mol", "", false},
		{"unit in another spelling", "Leukozyten 5 x10^9/l", "Leukozyten", "5", "G/l", "", true},
		{"micro unit in another spelling", "Vitamin 5 ng/ml", "Vitamin", "5", "µg/l", "", true},
		{"two units: the other unit written together with another value", "HbA1c 5,4 % 36mmol/mol", "HbA1c", "5,4", "mmol/mol", "", false},
		{"own unit only after a reference label, another unit next to the value", "Glukose 94 mmol/l Ref. 70 mg/dl", "Glukose", "94", "mg/dl", "", false},
		{"another unit next to the value, own unit after a reference label", "LDL-Cholesterin 3,5 g/100ml Ref. 70 mg/dl", "LDL Cholesterin", "3,5", "mg/dl", "", false},
		{"unit only after a reference label", "Glukose 94 Ref. 70 mg/dl", "Glukose", "94", "mg/dl", "", false},
		{"own unit only after Normbereich and a range", "Glukose 5,2 mmol/l Normbereich 70 - 100 mg/dl", "Glukose", "5,2", "mg/dl", "", false},
		{"own unit split before a reference label, other spelling after it", "Leukozyten 6,8 G / l Ref. 4 - 10 x10^9/l", "Leukozyten", "6,8", "G/l", "", true},

		// Blood pressure pairs.
		{"shorter name, pair written apart", "Mittelwert Tag: 133 / 85 mmHg", "Mittelwert Tag Blutdruck", "133/85", "mmHg", "", true},
		{"shorter name, first number of a pair written apart", "Mittelwert Tag: 133 / 85 mmHg", "Mittelwert Tag Blutdruck", "133", "mmHg", "", false},
		{"shorter name, pair with the slash on the second number", "Mittelwert Tag: 133 /85 mmHg", "Mittelwert Tag Blutdruck", "133/85", "mmHg", "", true},
		{"two rows with pairs differing in the second number", "Blutdruck 133 / 85 mmHg|Blutdruck 133/88 mmHg", "Blutdruck", "133/85", "mmHg", "", false},

		// Dashes and other marks.
		{"dash between name words before a word value", "HBs-Antigen – Serum negativ", "HBs Antigen Serum", "negativ", "", "", true},
		{"dash before another qualifier", "HBs-Antigen – Serum negativ", "HBs Antigen Urin", "negativ", "", "", false},
		{"dash before another qualifier is no result", "HBs-Antigen – Serum negativ", "HBs Antigen Urin", "-", "", "", false},
		{"dash before further name words is no result", "HBs-Antigen – Serum negativ", "HBs Antigen", "-", "", "", false},
		{"dash between name words is no result", "HBs-Antigen – Serum negativ", "HBs Antigen Serum", "-", "", "", false},
		{"urine strip: - is the result of a shorter name", "Nitrit - negativ", "Nitrit Urin", "-", "", "", true},
		{"urine strip: + is the result", "Nitrit + negativ", "Nitrit", "+", "", "", true},
		{"number after a ++ result", "Eiweiß ++ 0 mg/dl", "Eiweiß", "0", "mg/dl", "", false},
		{"++ between name words is a result, not a dash", "Eiweiß ++ Urin negativ", "Eiweiß Urin", "negativ", "", "", false},
		{"++ result between the words of another test", "Protein ++ Blut negativ", "Protein Blut", "negativ", "", "", false},
		{"comparison sign is no dash between name words", "Glukose < 60 mg/dl 70 - 100", "Glukose 60 min", "70", "mg/dl", "", false},
		{"split bound right after the name", "Glukose < 60 mg/dl 70 - 100", "Glukose", "<60", "mg/dl", "", true},
		{"two dashes before another word", "LDL-Cholesterin - - direkt 104", "LDL Cholesterin berechnet", "104", "", "", false},
		{"dash before a two-word result", "HIV-AK – nicht reaktiv", "HIV AK", "nicht reaktiv", "", "", true},
		{"dash result before a reference label", "Nitrit – Ref. negativ", "Nitrit", "–", "", "", true},
		{"dash before a signed value written with its unit", "Basenüberschuss – -2,5mmol/l", "Basenüberschuss", "-2,5", "mmol/l", "", true},

		// Word values.
		{"another name word proposed as the value", "Bilirubin direkt 1", "Bilirubin gesamt", "direkt", "", "", false},
		{"hyphenated shorter row with a negative word value", "HBs-Antigen negativ", "HBs Antigen Serum", "negativ", "", "", true},
		{"unit before a word value", "Nitrit mmol/l negativ", "Nitrit Urin", "negativ", "mmol/l", "", true},
		{"letter mark before a word value, complete name", "Nitrit H positiv", "Nitrit", "positiv", "", "H", true},
		{"row of another qualifier", "HBs-Antigen Serum negativ", "HBs Antigen Plasma", "negativ", "", "", false},
		{"two rows, word results differing in the second word", "HIV-AK nicht reaktiv|HIV-AK nicht auswertbar", "HIV AK", "nicht reaktiv", "", "", false},
		{"two-word result over a line break after a hyphenated name", "HIV-AK nicht|reaktiv", "HIV AK", "nicht reaktiv", "", "", true},

		// Ranges.
		{"range after a word result: its lower end", "TSH-basal nicht bestimmbar 0,27 - 4,20 mU/l", "TSH basal", "0,27", "mU/l", "", false},
		{"range after a word result and Ref.: its lower end", "TSH-basal nicht bestimmbar Ref. 0,27 - 4,20 mU/l", "TSH basal", "0,27", "mU/l", "", false},
		{"range written as one token after a word result: the word result", "TSH-basal nicht bestimmbar 0,27-4,20 mU/l", "TSH basal", "nicht bestimmbar", "", "", true},
		{"range without a result: its lower end", "Glukose 70 - 100 mg/dl", "Glukose", "70", "mg/dl", "", false},
		{"range written as one token is no result", "Erythrozyten 0-2 /GF", "Erythrozyten", "0-2", "/GF", "", false},
		{"range after a name that goes on with a time: its lower end", "Glukose 60 mg/dl 70 - 100", "Glukose 60 min", "70", "mg/dl", "", false},
		{"dash result before a range", "TSH-basal – 0,27 - 4,20 mU/l", "TSH basal", "–", "", "", true},
		{"date with dashes is no range", "Probeneingang 2026-12-17", "Probeneingang", "2026-12-17", "", "", true},

		// Reference labels.
		{"word after a reference label", "Nitrit Ref. negativ", "Nitrit", "negativ", "", "", false},
		{"reference label proposed as the value", "Nitrit Ref. negativ", "Nitrit", "Ref.", "", "", false},
		{"reference label and word proposed as the value", "HBs-Antigen Ref. negativ", "HBs Antigen Serum", "Ref. negativ", "", "", false},
		{"word after Normbereich, shorter name", "HBs-Antigen Normbereich negativ", "HBs Antigen Serum", "negativ", "", "", false},
		{"Norm proposed as the value", "HBs-Antigen Norm negativ", "HBs Antigen Serum", "Norm", "", "", false},
		{"row with only a reference next to the result row", "Nitrit Ref. negativ|Nitrit positiv", "Nitrit", "positiv", "", "", true},
		{"complete row with only a reference next to a shorter row", "LDL-Cholesterin direkt Ref. <115|LDL-Cholesterin 88 mg/dl", "LDL Cholesterin direkt", "88", "mg/dl", "", false},
		{"word after the result and a reference label", "Nitrit negativ Ref. positiv", "Nitrit", "positiv", "", "", false},
		{"number after Ref.:", "Glukose Ref.: 70 mg/dl", "Glukose", "70", "mg/dl", "", false},
		{"number after Referenz:", "Glukose Referenz: 70 mg/dl", "Glukose", "70", "mg/dl", "", false},
		{"number after Referenzbereich:", "Glukose Referenzbereich: 70 mg/dl", "Glukose", "70", "mg/dl", "", false},
		{"number after Norm:", "Glukose Norm: 70 mg/dl", "Glukose", "70", "mg/dl", "", false},
		{"number after Normbereich:", "Glukose Normbereich: 70 mg/dl", "Glukose", "70", "mg/dl", "", false},
		{"number after a dash and Ref.", "Glukose – Ref. 70 mg/dl", "Glukose", "70", "mg/dl", "", false},
		{"reference label proposed as the unit", "Glukose Norm 70", "Glukose", "70", "Norm", "", false},
		{"bound written with its unit after Ref.", "CRP Ref. <0,5mg/l", "CRP", "<0,5", "mg/l", "", false},

		// Word and number results of one name.
		{"word and number rows, word proposed", "HBs-Antigen negativ|HBs-Antigen 2 IU/l", "HBs Antigen", "negativ", "", "", false},
		{"word and number rows, number proposed", "HBs-Antigen negativ|HBs-Antigen 2 IU/l", "HBs Antigen", "2", "IU/l", "", false},
		{"strip result and number rows, number proposed", "Eiweiß ++|Eiweiß 30 mg/dl", "Eiweiß", "30", "mg/dl", "", false},
		{"complete row with a word result next to a longer number row", "Glukose negativ|Glukose nüchtern 110 mg/dl", "Glukose", "110", "mg/dl", "", false},
		{"complete word row wins over a shorter number row", "HBs-Antigen Serum negativ|HBs-Antigen 2 IU/l", "HBs Antigen Serum", "2", "IU/l", "", false},
		{"complete word row wins over a shorter number row, reversed", "HBs-Antigen 2 IU/l|HBs-Antigen Serum negativ", "HBs Antigen Serum", "2", "IU/l", "", false},
		{"complete word row next to a shorter number row: own value", "HBs-Antigen Serum negativ|HBs-Antigen 2 IU/l", "HBs Antigen Serum", "negativ", "", "", true},
		{"two complete rows, word and number, number proposed", "HBs-Antigen Serum negativ|HBs-Antigen Serum 2 IU/l", "HBs Antigen Serum", "2", "IU/l", "", false},
		{"two complete rows, word and number, word proposed", "HBs-Antigen Serum negativ|HBs-Antigen Serum 2 IU/l", "HBs Antigen Serum", "negativ", "", "", false},
		{"word row and number row without units, number proposed", "Glukose negativ|Glukose 94", "Glukose", "94", "", "", false},
		{"word row and number row without units, word proposed", "Glukose negativ|Glukose 94", "Glukose", "negativ", "", "", false},

		// Signed values.
		{"shorter name, negative value written together with its unit", "Basenüberschuss -2mmol/l", "Basenüberschuss Serum", "-2", "mmol/l", "", true},
		{"negative value written together with its unit", "BE-Wert -2mmol/l", "BE Wert", "-2", "mmol/l", "", true},
		{"two shorter rows, one negative value written with its unit", "BE-Wert -2mmol/l|BE-Wert 3 mmol/l", "BE Wert venös", "3", "mmol/l", "", false},
		{"two shorter rows, negative value apart from its unit", "BE-Wert -2 mmol/l|BE-Wert 3 mmol/l", "BE Wert venös", "3", "mmol/l", "", false},
		{"two shorter rows, one signed positive value written with its unit", "BE-Wert +2mmol/l|BE-Wert 3 mmol/l", "BE Wert venös", "3", "mmol/l", "", false},
		{"two shorter rows, same value written with and without its unit", "Kalium 4,1mmol/l|Kalium 4.1 mmol/l", "Kalium Serum", "4,1", "mmol/l", "", true},
		{"shorter name, bound written together with its unit", "CRP <0,5mg/l", "CRP Serum", "<0,5", "mg/l", "", true},

		// Times and durations.
		{"duration in minutes", "Dauer 35 min", "Dauer", "35", "min", "", true},
		{"duration in hours (Std.)", "Dauer 2 Std.", "Dauer", "2", "Std", "", true},
		{"duration in hours (Stunden)", "Dauer 2 Stunden", "Dauer", "2", "Stunden", "", true},
		{"shorter name, duration", "Dauer 35 min", "Dauer Belastung", "35", "min", "", true},
		{"shorter name, duration written together with its unit", "Dauer 35min", "Dauer Belastung", "35", "min", "", true},
		{"unit before a duration", "Dauer min 35", "Dauer", "35", "min", "", true},
		{"duration before its reference", "Gerinnungszeit 5 min 8 min", "Gerinnungszeit", "5", "min", "", true},
		{"maximum after a duration", "Dauer 5 min Max. 8 min", "Dauer", "8", "min", "", false},
		{"time in the name, its value", "Glukose 60 min 155 mg/dl", "Glukose 60 min", "155", "mg/dl", "", true},
		{"number with Std. belongs to a longer name", "Glukose 2 Std. 155 mg/dl", "Glukose nüchtern", "2", "mg/dl", "", false},
		{"number with Stunden belongs to the name", "Glukose 2 Stunden 155 mg/dl", "Glukose", "2", "mg/dl", "", false},
		{"Min. and Max. columns: the minimum is no result", "Kalium mmol/l 4,1 Min. 3,5 Max. 5,1", "Kalium", "3,5", "mmol/l", "", false},
		{"Min. and Max. columns: the result before them", "Kalium mmol/l 4,1 Min. 3,5 Max. 5,1", "Kalium", "4,1", "mmol/l", "", true},
		{"min and max after a value written with its unit: the minimum", "Kalium 4,1mmol/l min 3,5 mmol/l max 5,1", "Kalium", "3,5", "mmol/l", "", false},
		{"min and max after a value written with its unit: the result", "Kalium 4,1mmol/l min 3,5 mmol/l max 5,1", "Kalium", "4,1", "mmol/l", "", true},
		{"time in the name not printed", "Glukose 94 mg/dl", "Glukose 60 min", "94", "mg/dl", "", false},
		{"another time written together with its time word", "Glukose 60min 155 mg/dl", "Glukose 120 min", "155", "mg/dl", "", false},
		{"missing name word with a digit", "Vitamin 18 ng/ml", "Vitamin D3", "18", "ng/ml", "", false},
		{"missing name words with a digit", "Vitamin B12 500 pg/ml", "Vitamin B12 Probe 2", "500", "pg/ml", "", false},
		{"lone Min. column after a unit column: the minimum", "HDL-Cholesterin mg/dl 58 Min. 40", "HDL-Cholesterin", "40", "mg/dl", "", false},
		{"lone Min. column after a unit column: the result", "HDL-Cholesterin mg/dl 58 Min. 40", "HDL-Cholesterin", "58", "mg/dl", "", true},
		{"lone Min. column after a unit column, no unit read: the minimum", "HDL-Cholesterin mg/dl 58 Min. 40", "HDL-Cholesterin", "40", "", "", false},
		{"lone Min. column, unit at the end: the minimum", "HDL-Cholesterin 58 Min. 40 mg/dl", "HDL-Cholesterin", "40", "mg/dl", "", false},
		{"lone Min. column, unit at the end: the result", "HDL-Cholesterin 58 Min. 40 mg/dl", "HDL-Cholesterin", "58", "mg/dl", "", true},
		{"lone Min. column with a decimal result, unit at the end: the minimum", "Kalium 4,1 Min. 3,5 mmol/l", "Kalium", "3,5", "mmol/l", "", false},
		{"Min. and Max. columns after a unit column: the minimum", "HDL-Cholesterin mg/dl 58 Min. 40 Max. 90", "HDL-Cholesterin", "40", "mg/dl", "", false},
		{"Max. label wrapped into the next row: the minimum", "Kalium mmol/l 4,1 Min. 3,5|Max. 5,1", "Kalium", "3,5", "mmol/l", "", false},
		{"lone Min. column after a value written with its unit: the minimum", "Kalium 4,1mmol/l Min. 3,5 mmol/l", "Kalium", "3,5", "mmol/l", "", false},
		{"duration in minutes before a Max. column", "Belastungsdauer 12 min Max. 15 min", "Belastungsdauer", "12", "min", "", true},
		{"Max. label proposed as the unit", "Belastungsdauer 12 min Max. 15 min", "Belastungsdauer", "12", "Max", "", false},
		{"time between the name and the result, not in the name", "Glukose 60 min 155 mg/dl", "Glukose", "155", "mg/dl", "", true},
		{"time proposed as the value in a row with a Max. column", "Glukose 60 min 155 mg/dl Max. 180", "Glukose", "60", "mg/dl", "", false},
		{"time with nach and Std. before the result", "Glukose nach 2 Std. 128 mg/dl Ref. <140", "Glukose", "128", "mg/dl", "", true},

		// Bounds.
		{"bound right after a hyphenated name", "LDL-Cholesterin <115 mg/dl", "LDL Cholesterin", "<115", "mg/dl", "", true},
		{"split bound after the unit", "LDL-Cholesterin mg/dl < 115", "LDL Cholesterin", "<115", "mg/dl", "", true},
		{"bound after a letter mark", "LDL-Cholesterin H <115 mg/dl", "LDL Cholesterin", "<115", "mg/dl", "H", true},
		{"bound after a star mark", "CRP * <0,5 mg/l", "CRP", "<0,5", "mg/l", "*", true},
		{"bound after a colon", "LDL-Cholesterin : <115 mg/dl", "LDL Cholesterin", "<115", "mg/dl", "", true},
		{"bound after dots", "LDL-Cholesterin ... <115 mg/dl", "LDL Cholesterin", "<115", "mg/dl", "", false},
		{"bound after an ellipsis", "LDL-Cholesterin … <115 mg/dl", "LDL Cholesterin", "<115", "mg/dl", "", false},
		{"bound after a slash", "LDL-Cholesterin / <115 mg/dl", "LDL Cholesterin", "<115", "mg/dl", "", false},
		{"bound after a + result", "LDL-Cholesterin + <115 mg/dl", "LDL Cholesterin", "<115", "mg/dl", "", false},
		{"bound after empty brackets", "HBs-Antigen ( ) <0,5 IU/l", "HBs Antigen", "<0,5", "IU/l", "", false},
		{"bound after a question mark", "CRP ? <0,5 mg/l", "CRP", "<0,5", "mg/l", "", false},
		{"bound after a dash and the unit", "LDL-Cholesterin - mg/dl <115", "LDL Cholesterin", "<115", "mg/dl", "", false},
		{"split bound after a ++ result", "CRP ++ < 0,5 mg/l", "CRP", "<0,5", "mg/l", "", false},
		{"split ≤ bound after a word result", "CRP negativ ≤ 0,5 mg/l", "CRP", "≤0,5", "mg/l", "", false},
		{"split > bound after a word result", "CRP negativ > 5 mg/l", "CRP", ">5", "mg/l", "", false},
		{"same bound split and written together", "CRP < 0,5 mg/l|CRP <0,5mg/l", "CRP", "<0,5", "mg/l", "", true},
		{"two rows with different bounds", "CRP < 0,5 mg/l|CRP < 0,7 mg/l", "CRP", "<0,5", "mg/l", "", false},
		{"split bound after an ellipsis and the unit", "CRP … mg/l < 5", "CRP", "<5", "mg/l", "", false},
		{"split bound after a colon and the unit", "CRP : mg/l < 5", "CRP", "<5", "mg/l", "", true},
		{"bound after an exclamation mark", "CRP ! <0,5 mg/l", "CRP", "<0,5", "mg/l", "!", true},

		// Digits apart.
		{"result and reference bound joined", "Glukose 94 70 - 100 mg/dl", "Glukose", "9470", "mg/dl", "", false},
		{"rows with 9 and with 94: 94 proposed", "LDL-Cholesterin 9 4 - 15 mg/dl|LDL-Cholesterin 94 mg/dl", "LDL Cholesterin", "94", "mg/dl", "", false},
		{"rows with 9 and with 94: 9 proposed", "LDL-Cholesterin 9 4 - 15 mg/dl|LDL-Cholesterin 94 mg/dl", "LDL Cholesterin", "9", "mg/dl", "", false},
		{"result before a reference range starting with a digit", "LDL-Cholesterin 9 4 - 15 mg/dl", "LDL Cholesterin", "9", "mg/dl", "", true},

		// Line breaks.
		{"number in the next row", "Glukose|94 mg/dl", "Glukose", "94", "mg/dl", "", false},
		{"unit in the next row", "Glukose 94|mg/dl", "Glukose", "94", "mg/dl", "", false},
		{"word value over a line break", "Befund Blutbild|klein", "Befund", "Blutbild klein", "", "", true},
		{"comparison sign at the end of the row", "LDL-Cholesterin <|115 mg/dl", "LDL Cholesterin", "<115", "", "", false},
		{"name over a line break, value of a shorter row", "LDL-Cholesterin|berechnet 88 mg/dl|LDL-Cholesterin 104 mg/dl", "LDL Cholesterin berechnet", "104", "mg/dl", "", false},
		{"complete name, value in the next row, value of a shorter row", "LDL-Cholesterin berechnet|88 mg/dl|LDL-Cholesterin 104 mg/dl", "LDL Cholesterin berechnet", "104", "mg/dl", "", false},
		{"complete name, word value in the next row, value of a shorter row", "HBs-Antigen Serum|negativ|HBs-Antigen positiv", "HBs Antigen Serum", "positiv", "", "", false},
		{"name over a line break with two words, value of a shorter row", "LDL-Cholesterin|direkt gemessen 96 mg/dl|LDL-Cholesterin 88 mg/dl", "LDL Cholesterin direkt gemessen", "88", "mg/dl", "", false},
		{"name over a line break after a dash, value of a shorter row", "LDL-Cholesterin –|direkt 96 mg/dl|LDL-Cholesterin 88 mg/dl", "LDL Cholesterin direkt", "88", "mg/dl", "", false},

		// Pages ("~" starts the next page).
		{"two pages with different values", "Glukose 94 mg/dl~Glukose 110 mg/dl", "Glukose", "94", "mg/dl", "", false},
		{"two pages with the same value", "Glukose 94 mg/dl~Glukose 94mg/dl", "Glukose", "94", "mg/dl", "", true},
		{"two equal pages and a different third", "Glukose 94 mg/dl~Glukose 94mg/dl~Glukose 110 mg/dl", "Glukose", "94", "mg/dl", "", false},
		{"complete row on one page, shorter row on the next", "Glukose Plasma 94 mg/dl~Glukose 110 mg/dl", "Glukose Plasma", "94", "mg/dl", "", true},
		{"value of the shorter row on the next page", "Glukose Plasma 94 mg/dl~Glukose 110 mg/dl", "Glukose Plasma", "110", "mg/dl", "", false},
		{"name over a page break", "Glukose~Plasma 110 mg/dl", "Glukose Plasma", "110", "mg/dl", "", false},
		{"two pages with different word values", "HBs-Antigen positiv~HBs-Antigen negativ", "HBs Antigen Serum", "positiv", "", "", false},
		{"number split by a page break", "Glukose 9~4 mg/dl", "Glukose", "94", "", "", false},
		{"dash before a page break", "HBs-Antigen –~Serum negativ", "HBs Antigen Serum", "negativ", "", "", false},
		{"complete name without a value before a page break", "HBs-Antigen Serum~negativ|HBs-Antigen positiv", "HBs Antigen Serum", "positiv", "", "", false},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			f := Fact{ID: "f1", Name: tt.fact, Value: tt.value}
			if tt.unit != "" {
				f.Unit = ptr(tt.unit)
			}
			if tt.flag != "" {
				f.Flag = ptr(tt.flag)
			}
			v := Verify(Entry{Facts: []Fact{f}}, probePages(tt.rows), checkTime)
			if got := field(t, v, "facts.f1").Status == FieldConfirmed; got != tt.want {
				t.Errorf("{%s, %s} in %q: confirmed = %v, want %v", tt.fact, tt.value, tt.rows, got, tt.want)
			}
		})
	}
}

// probePages reads rows as ocrPage does; "~" starts the next page, whose
// rows are numbered from the top again.
func probePages(rows string) OCRResult {
	var r OCRResult
	for i, page := range strings.Split(rows, "~") {
		p := ocrPage(strings.Split(page, "|")...)
		r.Engine = p.Engine
		p.Pages[0].Number = i + 1
		r.Pages = append(r.Pages, p.Pages[0])
		for _, w := range p.Words {
			w.Page = i + 1
			r.Words = append(r.Words, w)
		}
	}
	return r
}

package main

import (
	"strings"

	"lifelog/backend/internal/sampledata"
)

// group says what search should do for a question.
type group int

const (
	// relevant: the answer is in one or more entries. Their chunks should
	// be above the threshold.
	relevant group = iota
	// near: a health topic, but in no entry. The threshold does not have to
	// catch these (second layer: the language model answers with the fixed
	// sentence); the numbers show how close such questions are.
	near
	// unrelated: has nothing to do with the documents. Should stay below the
	// threshold, so the language model is not asked at all.
	unrelated
)

func (g group) String() string {
	switch g {
	case relevant:
		return "relevant"
	case near:
		return "near"
	default:
		return "unrelated"
	}
}

// target names the entry that contains the answer: either by the fixed ID
// of a seed entry (cmd/seed) or by the file name of the uploaded original
// (demo data in demo/, whose IDs are new on every upload). Type, issuer and
// document date come from the read model and can change with the next
// upload; the file name does not. Text imports are all called text.txt, so
// for them the document date decides as well. Empty fields are not
// compared. resolve turns a target into an ID.
type target struct {
	ID       string
	FileName string // exactly as uploaded, e.g. "01_lab_report_2026-01-20.pdf"
	Date     string // "YYYY-MM-DD", only needed for text imports
}

func (t target) String() string {
	if t.ID != "" {
		return "ID " + t.ID
	}
	return strings.TrimSpace(t.FileName + " " + t.Date)
}

type question struct {
	Text     string
	Group    group
	Expected []target // entries with the answer, only for relevant; with several, all must arrive
}

// Demo data from demo/, uploaded with demo/upload.sh. The two notes are
// text imports (file name text.txt) and are found by their document date.
var (
	labJanuary    = target{FileName: "01_lab_report_2026-01-20.pdf"}
	labJuly       = target{FileName: "06_lab_report_followup_2026-07-22.pdf"}
	orthopedics   = target{FileName: "02_doctor_letter_orthopedics_2026-03-05_photo.png"}
	referral      = target{FileName: "03_referral_physiotherapy_2026-03-05.pdf"}
	tbe           = target{FileName: "05_vaccination_tbe_2026-06-10.pdf"}
	physioEnd     = target{FileName: "text.txt", Date: "2026-08-12"}
	bloodPressure = target{FileName: "text.txt", Date: "2026-09-23"}
	labOctober    = target{FileName: "L1_lab_report_2026-10-28.pdf"}
)

// questions is fixed, so measurements before and after a change (model,
// chunk size, prefixes, prompts) stay comparable. Append new questions at
// the end. German first. English questions were appended on 2026-12-16
// because the app is multilingual and English is its default (finding 6.4).
// The documents stay German.
func questions() []question {
	r := func(text string, targets ...target) question {
		return question{Text: text, Group: relevant, Expected: targets}
	}
	n := func(text string) question { return question{Text: text, Group: near} }
	u := func(text string) question { return question{Text: text, Group: unrelated} }
	id := func(id string) target { return target{ID: id} }

	return []question{
		// Seed data (2026-11-04)
		r("Welchen Hämoglobinwert hatte ich im Oktober?", id(sampledata.LabReport)),
		r("Wie hoch waren meine Leukozyten?", id(sampledata.LabReport)),
		r("Was stand beim CRP?", id(sampledata.LabReport)),
		r("Welches Labor hat mein Blutbild gemacht?", id(sampledata.LabReport)),
		r("Wie hoch war mein Blutdruck bei der Routinekontrolle?", id(sampledata.DoctorLetter)),
		r("Wann soll ich wieder zur Kontrolle bei Dr. Beispiel?", id(sampledata.DoctorLetter)),
		r("Welches Medikament wurde mir verschrieben?", id(sampledata.Prescription)),
		r("Wie oft am Tag soll ich Beispielin nehmen?", id(sampledata.Prescription)),
		r("Wie viele Tabletten stehen auf dem Rezept?", id(sampledata.Prescription)),
		r("Wo liegt mein Impfpass?", id(sampledata.Note)),

		// Near until 2026-11-07; since the lipid profiles the answer is in both lab reports.
		r("Wie hoch war mein Cholesterin?", labJanuary, labJuly),
		n("Wann hatte ich meine letzte Tetanus-Impfung?"),
		n("Welche Allergien habe ich?"),

		u("Wie wird das Wetter morgen in Salzburg?"),
		u("Wer hat die Fußball-WM 2014 gewonnen?"),
		u("Wie koche ich Spaghetti Carbonara?"),
		u("Was kostet eine Zugfahrt von Salzburg nach Wien?"),
		// Unrelated until 2026-11-07; since the physio note ("wieder 5 km
		// gelaufen") there is a connection, but the answer for "last week" is
		// not in it.
		n("Wie viele Kilometer bin ich letzte Woche gelaufen?"),

		// Demo data (2026-11-08): one document
		r("Wie hoch war mein LDL-Cholesterin im Januar?", labJanuary),
		r("Wie hoch war mein Nüchternblutzucker im Januar?", labJanuary),
		r("Wie hoch war mein HDL-Cholesterin bei der Kontrolle im Juli?", labJuly),
		r("Wie hoch waren meine Triglyceride im Juli?", labJuly),
		r("Warum war ich beim Orthopäden?", orthopedics),
		r("Was hat das Röntgen meines Knies ergeben?", orthopedics),
		r("Wie lange sollte ich mit dem Laufen pausieren?", orthopedics),
		r("An welche Physiotherapie-Praxis wurde ich überwiesen?", referral),
		r("Wie oft pro Woche soll ich zur Physiotherapie?", referral),
		r("Wann muss ich die FSME-Impfung auffrischen?", tbe),
		r("Welcher Impfstoff wurde bei der FSME-Impfung verwendet?", tbe),
		r("Wie hoch war mein Puls bei der Messung zu Hause?", bloodPressure),
		r("Wann habe ich die Physiotherapie abgeschlossen?", physioEnd),

		// Demo data: the answer needs two documents
		r("Wie hat sich mein LDL-Cholesterin verändert?", labJanuary, labJuly),
		r("Wie hat sich mein Gesamtcholesterin zwischen Januar und Juli entwickelt?", labJanuary, labJuly),
		r("Warum wurde mir Physiotherapie verordnet und wie oft pro Woche?", orthopedics, referral),
		r("Wie lange hat es von der Überweisung bis zum Abschluss der Physiotherapie gedauert?", referral, physioEnd),
		r("Wie hat sich mein Blutdruck seit der Routinekontrolle verändert?", id(sampledata.DoctorLetter), bloodPressure),

		n("Wurde bei mir schon ein MRT gemacht?"),
		n("Wie hoch war mein HbA1c-Wert?"),
		// Near until 2026-11-11; since the upload of L1 (2026-11-09) the
		// answer is in the lab report of 2026-10-28.
		r("Wie hoch war mein Vitamin-D-Wert?", labOctober),
		n("Wann hatte ich meine letzte Covid-Impfung?"),
		n("Welche Blutgruppe habe ich?"),

		u("Hast du ein Rezept für Apfelkuchen?"),
		u("Bis wann muss ich meine Steuererklärung abgeben?"),
		u("Was kostet ein Flug nach Rom?"),
		u("Wie wechsle ich einen Fahrradschlauch?"),

		// English questions on German documents (2026-12-16)
		r("What was my haemoglobin in October?", id(sampledata.LabReport)),
		r("Which medication was prescribed to me?", id(sampledata.Prescription)),
		r("How high was my LDL cholesterol in January?", labJanuary),
		r("What was my fasting blood sugar in January?", labJanuary),
		r("How high was my HDL cholesterol at the check-up in July?", labJuly),
		r("Why did I see the orthopaedist?", orthopedics),
		r("How often per week should I go to physiotherapy?", referral),
		r("When do I need the TBE booster?", tbe),
		r("What was my vitamin D level?", labOctober),
		r("How did my LDL cholesterol change?", labJanuary, labJuly),

		n("Which allergies do I have?"),
		n("What is my blood type?"),

		u("What will the weather be like in Salzburg tomorrow?"),
		u("How do I cook spaghetti carbonara?"),
		u("How much is a flight to Rome?"),
		u("Do you have a recipe for apple pie?"),
	}
}

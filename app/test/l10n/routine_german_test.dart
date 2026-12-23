// The German texts of the routines (list, detail, form, occurrence sheet,
// time dialog, reminders) are exactly the ones the code had before they moved to
// app_de.arb. Copied word for word from the removed strings, so that a typo
// in app_de.arb fails here even where no screen test looks. The sentences
// of routine_texts.dart: routine_texts_test.
import 'package:flutter_test/flutter_test.dart';
import 'package:lifelog/screens/routine_form_screen.dart';

import '../helpers.dart';

void main() {
  test('common words', () {
    expect(de.commonClose, 'Schließen');
    expect(de.commonOk, 'OK');
    expect(de.commonContinue, 'Weiter');
    expect(de.commonDelete, 'Löschen');
    expect(de.commonEdit, 'Bearbeiten');
    expect(de.commonLater, 'Später');
    expect(de.commonUndo, 'Rückgängig');
    expect(de.routineNew, 'Neue Routine');
    expect(de.routineYes, 'Ja');
    expect(de.routineNo, 'Nein');
    expect(de.routineOtherAmount, 'Andere Menge');
  });

  test('messages', () {
    expect(de.routineMessageDone('Vitamin D'), '„Vitamin D“ erledigt.');
    expect(de.routineMessageSkipped('Vitamin D'), '„Vitamin D“ ausgelassen.');
    expect(de.routineMessageCreated('Vitamin D'), '„Vitamin D“ angelegt.');
    expect(de.routineMessageDeleted('Vitamin D'), '„Vitamin D“ gelöscht.');
    expect(de.routineMessagePaused('Vitamin D'), '„Vitamin D“ pausiert.');
    expect(
      de.routineMessageResumed('Vitamin D'),
      '„Vitamin D“ ist nicht mehr pausiert.',
    );
    expect(de.routineMessageSaved, 'Änderungen gespeichert.');
    expect(de.routineMessageExtra('300 ml'), '300 ml eingetragen.');
  });

  test('progress: never singular', () {
    expect(de.routineProgressCount(0, 13), '0 von 13 Terminen erledigt');
    expect(de.routineProgressCount(1, 1), '1 von 1 Terminen erledigt');
    expect(
      de.routineProgressCountSkipped(9, 28, 1),
      '9 von 28 Terminen erledigt, 1 ausgelassen',
    );
  });

  test('list', () {
    expect(de.routinesGone, 'Diese Routine gibt es nicht mehr.');
    expect(de.routinesOccurrenceGone, 'Diesen Termin gibt es nicht mehr.');
    expect(de.routinesPermissionTitle, 'Erinnerungen');
    expect(
      de.routinesPermissionText,
      'Damit Lifelog dich an deine Routinen erinnern kann, braucht es die '
      'Erlaubnis für Mitteilungen.',
    );
    expect(
      de.routinesRemindersOff,
      'Erinnerungen sind ausgeschaltet. Du kannst '
      'Routinen trotzdem eintragen.',
    );
    expect(de.routinesTurnOn, 'Einschalten');
    expect(
      de.routinesAllowHint,
      'Bitte erlaube Mitteilungen unter Einstellungen › Apps › Lifelog › '
      'Benachrichtigungen.',
    );
    expect(de.routinesToday, 'Heute');
    expect(de.routinesOther, 'Weitere Routinen');
    expect(de.routinesEmptyTitle, 'Noch keine Routinen');
    expect(
      de.routinesEmptyText,
      'Eine Routine erinnert dich an etwas, das du regelmäßig tun '
      'möchtest, zum Beispiel Vitamin D jeden Morgen. Tippe unten '
      'auf „Neue Routine“.',
    );
    expect(de.routinesDoneToday, 'Für heute erledigt');
    expect(de.routinesOverdue('08:00'), 'Termin um 08:00 – noch offen');
    expect(de.routinesNext('20:00'), 'Nächster Termin: 20:00');
    expect(de.routinesPaused, 'pausiert');
    expect(de.routinesPausedUntil('10.11.2026'), 'pausiert bis 10.11.2026');
    expect(de.routinesStartsOn('20.11.2026'), 'beginnt am 20.11.2026');
    expect(de.routinesEndedOn('10.10.2026'), 'beendet am 10.10.2026');
    expect(de.routinesNothingSoon, 'kein Termin in den nächsten 7 Tagen');
  });

  test('amounts', () {
    expect(de.routineAmount, 'Menge');
    expect(de.routineAmountLine('250 ml'), 'Menge: 250 ml');
    expect(de.amountInvalid, 'Bitte eine Menge eingeben, z. B. 250 oder 0,5.');
    expect(
      de.errorFieldAmount,
      'Die Menge muss größer als 0 und höchstens 100.000 sein.',
    );
  });

  test('occurrence sheet', () {
    expect(de.occurrenceDue('morgen, 08:00'), 'Termin: morgen, 08:00');
    expect(de.occurrenceDueOpen('08:00'), 'Termin: 08:00 (noch offen)');
    expect(
      de.occurrenceAlreadyRecorded('erledigt'),
      'Schon eingetragen: erledigt.',
    );
    expect(de.occurrenceSaveAmount, 'Menge speichern');
    expect(de.occurrenceYesDone, 'Ja, erledigt');
    expect(de.occurrenceNoSkipped, 'Nein, ausgelassen');
  });

  test('time dialog', () {
    expect(de.timeTitle, 'Uhrzeit');
    expect(de.timeHour, 'Stunde');
    expect(de.timeMinute, 'Minute');
    expect(de.timeMissing, 'fehlt');
    expect(de.timeRange(23), '00 bis 23');
    expect(de.timeRange(59), '00 bis 59');
  });

  test('detail: plan, progress, scheduled times', () {
    expect(de.routineDetailTitle, 'Routine');
    expect(
      de.statusRoutinePausedUntil('10.11.2026'),
      'pausiert bis 10.11.2026',
    );
    expect(de.routineStartLine('30.10.2026'), 'Beginn: 30.10.2026');
    expect(de.routineEndLine('12.11.2026'), 'Ende: 12.11.2026');
    expect(de.routineEndNone, 'Ende: ohne');
    expect(de.routineProgressTitle, 'Fortschritt');
    expect(de.routineDueToday, 'Termine heute');
    expect(de.routineDueTodayNone, 'Heute gibt es keinen Termin.');
    expect(de.routineComingUp, 'Nächste Termine');
    expect(
      de.routineComingUpNone('10.11.2026'),
      'Bis 10.11.2026 gibt es keinen weiteren Termin.',
    );
    expect(de.routineStillToDo, 'noch offen');
    expect(de.routineRecord, 'Eintragen');
    expect(de.routineTakeBack, 'Zurücknehmen');
    expect(de.routineTakeBackTitle, 'Eintrag zurücknehmen?');
    expect(
      de.routineTakeBackText('08:00'),
      'Der Termin um 08:00 ist danach wieder offen.',
    );
    expect(de.routineAddExtra, 'Zusätzlich eintragen');
    expect(de.routineExtraHelper, 'Zählt für die Menge, nicht als Termin.');
  });

  test('detail: history', () {
    expect(de.routineHistory, 'Verlauf');
    expect(
      de.routineHistoryNone,
      'In den letzten 30 Tagen gibt es keinen Verlaufseintrag.',
    );
    expect(
      de.routineHistoryLine('04.11.2026, 08:05', 'ausgelassen'),
      '04.11.2026, 08:05 · ausgelassen',
    );
    expect(
      de.routineHistoryLineAmount('04.11.2026, 08:05', 'erledigt', '250 ml'),
      '04.11.2026, 08:05 · erledigt (250 ml)',
    );
    expect(de.routineHistoryDelete, 'Verlaufseintrag löschen');
    expect(de.routineHistoryDeleteTitle, 'Verlaufseintrag löschen?');
    expect(de.routineHistoryDeleteText, 'Der Eintrag wird gelöscht.');
    expect(
      de.routineHistoryDeleteReopens,
      'Der Eintrag wird gelöscht; sein Termin ist danach wieder offen.',
    );
    expect(de.routineSourceApp, 'in der App');
    expect(de.routineSourceExtra, 'zusätzlich, in der App');
    expect(de.routineSourceReminder, 'über die Erinnerung');
    expect(de.routineSourceDocument, 'aus einem Dokument');
  });

  test('detail: actions', () {
    expect(de.routineActions, 'Aktionen');
    expect(de.routinePause, 'Pausieren');
    expect(de.routineResume, 'Fortsetzen');
    expect(de.routinePauseTitle, 'Routine pausieren');
    expect(de.routinePauseOpen, 'Bis ich fortsetze');
    expect(de.routinePauseWeek, 'Für eine Woche');
    expect(de.routinePauseDate, 'Bis zu einem Datum …');
    expect(de.routinePauseDateHelp, 'Pausieren bis');
    expect(de.routineDeleteTitle, 'Routine löschen?');
    expect(
      de.routineDeleteText('Wasser'),
      '„Wasser“ und der ganze Verlauf werden gelöscht. Das lässt '
      'sich nicht rückgängig machen.',
    );
  });

  test('form', () {
    expect(de.routineNew, 'Neue Routine');
    expect(de.routineFormEditTitle, 'Routine bearbeiten');
    expect(de.routineFormName, 'Name');
    expect(de.routineFormNameHint, 'z. B. Vitamin D');
    expect(de.routineFormWithAmount, 'Mit Menge');
    expect(
      de.routineFormWithAmountHint,
      'z. B. 2 Stück oder 250 ml pro Termin',
    );
    expect(de.routineAmount, 'Menge');
    expect(de.routineUnit, 'Einheit');
    expect(de.routineUnitHint, 'z. B. Stück');
    expect(unitSuggestions(de), ['Stück', 'ml', 'g', 'mg', 'Tropfen']);
    expect(de.routineSchedule, 'Rhythmus');
    expect(de.routineFrequencyHourly, 'stündlich');
    expect(de.routineFrequencyDaily, 'täglich');
    expect(de.routineFrequencyWeekly, 'wöchentlich');
    expect(de.routineIntervalLess, 'Intervall kleiner');
    expect(de.routineIntervalMore, 'Intervall größer');
    expect(de.routineWindow, 'Zeitfenster');
    expect(de.routineWindowFrom('08:00'), 'von 08:00');
    expect(de.routineWindowTo('20:00'), 'bis 20:00');
    expect(de.routineDays, 'Wochentage');
    expect(de.routineTimes, 'Uhrzeiten');
    expect(de.routineTimeRemove('08:00'), '08:00 entfernen');
    expect(de.routineTimeAdd, 'Uhrzeit hinzufügen');
    expect(de.routinePeriod, 'Zeitraum');
    expect(de.routineNoEnd, 'Kein Ende');
    expect(de.commonSave, 'Speichern');
  });

  test('form: errors', () {
    expect(de.errorFieldName, 'Der Name muss 1 bis 60 Zeichen lang sein.');
    expect(
      de.errorFieldUnitLength,
      'Die Einheit darf höchstens 20 Zeichen lang sein.',
    );
    expect(
      de.errorFieldWeekdaysRequired,
      'Bitte mindestens einen Wochentag wählen.',
    );
    expect(
      de.errorFieldWindowOrder,
      'Das Ende des Zeitfensters muss nach dem Beginn liegen.',
    );
    expect(
      de.errorFieldEndBeforeStart,
      'Das Enddatum darf nicht vor dem Startdatum liegen.',
    );
  });

  test('reminders', () {
    expect(de.reminderText('08:00'), '08:00 – erledigt?');
    expect(
      de.reminderTextAmount('08:00', '2 Stück'),
      '08:00 · 2 Stück – erledigt?',
    );
    expect(de.reminderPrivateTitle, 'Lifelog: Erinnerung');
    expect(de.reminderPrivateText('08:00'), 'Zeit für deine Routine · 08:00');
    expect(de.reminderChannelName, 'Erinnerungen an Routinen');
    expect(
      de.reminderChannelDescription,
      'Erinnert an die Termine deiner Routinen.',
    );
  });
}

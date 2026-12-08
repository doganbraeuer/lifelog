// The German texts of the routines (list, detail, occurrence sheet, time
// dialog) are exactly the ones the code had before they moved to
// app_de.arb. Copied word for word from the removed strings, so that a typo
// in app_de.arb fails here even where no screen test looks. The sentences
// of routine_texts.dart: routine_texts_test.
import 'package:flutter_test/flutter_test.dart';

import '../helpers.dart';

void main() {
  test('common words', () {
    expect(de.commonContinue, 'Weiter');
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
  });

  test('progress: never singular', () {
    expect(de.routineProgressCount(0, 13), '0 von 13 Terminen erledigt');
    expect(de.routineProgressCount(1, 1), '1 von 1 Terminen erledigt');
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
}

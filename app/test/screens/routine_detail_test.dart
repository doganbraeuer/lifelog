// The routine's detail. The mock's clock is 2026-11-04 09:30 UTC (10:30 in
// Vienna, a Wednesday); sample routines: „Vitamin D“ (done today),
// „Blutdruck messen“ (30.10. to 12.11.) and „Wasser“ (hourly, 250 ml).
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifelog/api/mock_api_client.dart';
import 'package:lifelog/model/routine.dart';
import 'package:lifelog/screens/routine_detail_screen.dart';

import '../helpers.dart';
import 'routine_pause_test.dart' show OneRoutineMock, Pause, routineWith;
import 'routines_screen_test.dart' show card, idOf, inCard, openRoutines;

Future<void> openDetail(
  WidgetTester tester,
  MockApiClient mock,
  String name,
) async {
  await openRoutines(tester, mock);
  await tester.tap(find.text(name));
  await tester.pumpAndSettle();
  expect(find.byType(RoutineDetailScreen), findsOneWidget);
}

/// Scrolls the detail until [finder] is built (the list builds lazily),
/// then taps it.
Future<void> tapVisible(WidgetTester tester, Finder finder) async {
  if (finder.evaluate().isEmpty) {
    await tester.scrollUntilVisible(
      finder,
      300,
      scrollable: find
          .descendant(
            of: find.byType(RoutineDetailScreen),
            matching: find.byType(Scrollable),
          )
          .first,
    );
  }
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('plan, progress and the occurrences of the next days', (
    tester,
  ) async {
    await openDetail(tester, fastMock(), 'Blutdruck messen');
    expect(find.text('aktiv'), findsOneWidget);
    expect(find.text('Täglich um 08:00 und 20:00'), findsOneWidget);
    expect(find.text('Beginn: 30.10.2026'), findsOneWidget);
    expect(find.text('Ende: 12.11.2026'), findsOneWidget);
    expect(find.text('heute 0 von 2'), findsOneWidget);
    expect(find.text('Woche 0 von 14'), findsOneWidget);
    expect(find.text('Tag 6 von 14'), findsOneWidget);
    expect(find.text('0 von 28 Terminen erledigt'), findsOneWidget);
    // Today's two occurrences can be logged, later ones not yet.
    expect(find.text('Eintragen'), findsNWidgets(2));
    expect(find.text('morgen, 08:00'), findsOneWidget);
    expect(
      find.text('In den letzten 30 Tagen gibt es keinen Verlaufseintrag.'),
      findsOneWidget,
    );
  });

  testWidgets('log an occurrence, then delete it from the history', (
    tester,
  ) async {
    await openDetail(tester, fastMock(), 'Blutdruck messen');
    await tapVisible(tester, find.text('Eintragen').first);
    await tester.tap(find.text('Ja, erledigt'));
    await tester.pumpAndSettle();
    expect(find.text('heute 1 von 2'), findsOneWidget);
    expect(find.textContaining('· erledigt'), findsOneWidget);
    expect(find.text('in der App'), findsOneWidget);

    await tapVisible(tester, find.byTooltip('Verlaufseintrag löschen'));
    expect(find.text('Verlaufseintrag löschen?'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Löschen'));
    await tester.pumpAndSettle();
    expect(find.text('heute 0 von 2'), findsOneWidget);
    expect(
      find.text('In den letzten 30 Tagen gibt es keinen Verlaufseintrag.'),
      findsOneWidget,
    );
  });

  testWidgets('„Zurücknehmen“ opens a done occurrence again', (tester) async {
    await openDetail(tester, fastMock(), 'Vitamin D');
    expect(find.text('heute 2 von 2 Stück'), findsOneWidget);
    await tapVisible(tester, find.text('Zurücknehmen'));
    expect(find.text('Eintrag zurücknehmen?'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Zurücknehmen'));
    await tester.pumpAndSettle();
    expect(find.text('heute 0 von 2 Stück'), findsOneWidget);
    expect(find.text('Eintragen'), findsOneWidget);
  });

  testWidgets('ended routine hides an open pause covering today', (
    tester,
  ) async {
    final mock = fastMock(withSampleData: false);
    final routine = await mock.createRoutineFromJson({
      'name': 'Kurs',
      'schedule': {
        'frequency': 'daily',
        'interval': 1,
        'times': ['08:00'],
      },
      'startDate': '2026-10-01',
      'endDate': '2026-11-03',
    });
    await mock.pauseRoutine(routine.id);
    await openDetail(tester, mock, routine.name);
    expect(find.text('beendet'), findsOneWidget);
    expect(find.text('pausiert'), findsNothing);
    expect(find.text('Fortsetzen'), findsNothing);
    expect(find.text('Pausieren'), findsNothing);
  });

  for (final (choice, label) in [
    ('Bis ich fortsetze', 'pausiert'),
    ('Für eine Woche', 'pausiert bis 10.11.2026'),
  ]) {
    testWidgets('upcoming routine: $choice, then resume', (tester) async {
      final mock = fastMock(withSampleData: false);
      final routine = await mock.createRoutineFromJson({
        'name': 'Später',
        'schedule': {
          'frequency': 'daily',
          'interval': 1,
          'times': ['08:00'],
        },
        'startDate': '2026-11-20',
      });
      await openDetail(tester, mock, routine.name);
      expect(find.text('geplant'), findsOneWidget);
      await tapVisible(tester, find.text('Pausieren'));
      await tester.tap(find.text(choice));
      await tester.pumpAndSettle();
      expect(find.text(label), findsOneWidget);
      expect(find.text('Pausieren'), findsNothing);

      await tapVisible(tester, find.text('Fortsetzen'));
      expect((await mock.getRoutine(routine.id)).pauses, isEmpty);
      expect(find.text('„Später“ ist nicht mehr pausiert.'), findsOneWidget);
      expect(find.text('geplant'), findsOneWidget);
      expect(find.text('Pausieren'), findsOneWidget);
    });
  }

  testWidgets('record a paused time today but not tomorrow', (tester) async {
    final mock = fastMock();
    final id = await idOf(mock, 'Blutdruck messen');
    await mock.pauseRoutine(id);
    await openDetail(tester, mock, 'Blutdruck messen');
    expect(find.text('morgen, 08:00'), findsOneWidget);
    expect(find.text('Eintragen'), findsNWidgets(2));
    await tapVisible(tester, find.text('Eintragen').first);
    expect(
      find.text('An diesem Tag ist die Routine pausiert.'),
      findsOneWidget,
    );
    expect(find.textContaining('Schon eingetragen'), findsNothing);
    expect(find.text('Ja, erledigt'), findsOneWidget);
    await tester.tap(find.text('Nein, ausgelassen'));
    await tester.pumpAndSettle();
    expect(
      (await mock.listRoutineLogs(id)).single.dueAt,
      DateTime.utc(2026, 11, 4, 7),
    );
    expect(find.text('Zurücknehmen'), findsOneWidget);
    expect(find.text('Eintragen'), findsOneWidget);
  });

  testWidgets('pause for a week, then resume', (tester) async {
    await openDetail(tester, fastMock(), 'Vitamin D');
    await tapVisible(tester, find.text('Pausieren'));
    await tester.tap(find.text('Für eine Woche'));
    await tester.pumpAndSettle();
    expect(find.text('„Vitamin D“ pausiert.'), findsOneWidget);
    expect(find.text('pausiert bis 10.11.2026'), findsOneWidget);

    await tapVisible(tester, find.text('Fortsetzen'));
    expect(find.text('„Vitamin D“ ist nicht mehr pausiert.'), findsOneWidget);
    expect(find.text('aktiv'), findsOneWidget);
  });

  testWidgets('pause until a date; the list shows it', (tester) async {
    await openDetail(tester, fastMock(), 'Vitamin D');
    await tapVisible(tester, find.text('Pausieren'));
    await tester.tap(find.text('Bis zu einem Datum …'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('20'));
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(find.text('pausiert bis 20.11.2026'), findsOneWidget);

    await tapBack(tester);
    expect(find.text('Weitere Routinen'), findsOneWidget);
    expect(
      find.text('pausiert bis 20.11.2026\nTäglich um 08:00'),
      findsOneWidget,
    );
  });

  testWidgets('a start in exactly 7 days: the text names the last day that '
      'was looked at', (tester) async {
    final mock = fastMock(withSampleData: false);
    final routine = await mock.createRoutineFromJson({
      'name': 'Später',
      'schedule': {
        'frequency': 'daily',
        'interval': 1,
        'times': ['08:00'],
      },
      'startDate': '2026-11-11',
    });
    await openDetail(tester, mock, routine.name);
    expect(
      find.text('Bis 10.11.2026 gibt es keinen weiteren Termin.'),
      findsOneWidget,
    );
  });

  group('progress: a line without an occurrence and without anything done is '
      'left out', () {
    const none = ProgressCounts(done: 0, skipped: 0, due: 0);
    const noAmount = ProgressCounts(
      done: 0,
      skipped: 0,
      due: 0,
      amountDone: 0,
      amountTarget: 0,
    );

    /// The texts of the card below „Fortschritt“; `null` without the section.
    Future<List<String>?> progressTexts(
      WidgetTester tester,
      RoutineProgress progress, {
      RoutineStatus status = RoutineStatus.active,
      String? unit,
    }) async {
      final plain = routineWith(status, Pause.none);
      final routine = Routine(
        id: plain.id,
        module: plain.module,
        name: plain.name,
        amount: unit == null ? null : 250,
        unit: unit,
        schedule: plain.schedule,
        startDate: plain.startDate,
        endDate: plain.endDate,
        status: status,
        pauses: const [],
        createdAt: plain.createdAt,
        progress: progress,
      );
      await openDetail(tester, OneRoutineMock(routine), routine.name);
      if (find.text('Fortschritt').evaluate().isEmpty) return null;
      // The first card is the plan, the second one the progress.
      final texts = find.descendant(
        of: find.byType(Card).at(1),
        matching: find.byType(Text),
      );
      return [for (final t in tester.widgetList<Text>(texts)) t.data!];
    }

    /// The whole period is paused: nothing is due in it. The backend sends
    /// the day all the same, 0 before the start and 14 after the end.
    ProgressCounts pausedPeriod(int day) =>
        ProgressCounts(done: 0, skipped: 0, due: 0, day: day, days: 14);

    testWidgets('not begun, without an end: no section', (tester) async {
      expect(
        await progressTexts(
          tester,
          const RoutineProgress(today: none, week: none),
          status: RoutineStatus.upcoming,
        ),
        isNull,
      );
    });

    testWidgets('not begun and the whole period paused: no section with only '
        '„Tag 0 von 14“', (tester) async {
      expect(
        await progressTexts(
          tester,
          RoutineProgress(today: none, week: none, period: pausedPeriod(0)),
          status: RoutineStatus.upcoming,
        ),
        isNull,
      );
      expect(find.textContaining('0 von'), findsNothing);
    });

    for (final (status, day) in [
      (RoutineStatus.paused, 1),
      (RoutineStatus.ended, 14),
    ]) {
      testWidgets('${status.name}, the whole period paused: its day stays, '
          'without „0 von 0“', (tester) async {
        expect(
          await progressTexts(
            tester,
            RoutineProgress(today: none, week: none, period: pausedPeriod(day)),
            status: status,
          ),
          ['Tag $day von 14'],
        );
      });
    }

    testWidgets('not due today, but this week', (tester) async {
      expect(
        await progressTexts(
          tester,
          const RoutineProgress(
            today: none,
            week: ProgressCounts(done: 0, skipped: 1, due: 5),
          ),
        ),
        ['Woche 0 von 5'],
      );
    });

    testWidgets('not begun, not paused: only the period', (tester) async {
      expect(
        await progressTexts(
          tester,
          const RoutineProgress(
            today: none,
            week: none,
            period: ProgressCounts(
              done: 0,
              skipped: 0,
              due: 28,
              day: 0,
              days: 14,
            ),
          ),
          status: RoutineStatus.upcoming,
        ),
        ['Tag 0 von 14', '0 von 28 Terminen erledigt'],
      );
    });

    testWidgets('an extra amount without an occurrence is something done', (
      tester,
    ) async {
      expect(
        await progressTexts(
          tester,
          const RoutineProgress(
            today: noAmount,
            week: ProgressCounts(
              done: 0,
              skipped: 0,
              due: 0,
              amountDone: 250,
              amountTarget: 0,
            ),
          ),
          unit: 'ml',
        ),
        ['Woche 250 von 0 ml', '0 von 0 Terminen erledigt'],
      );
    });

    testWidgets('with an amount, nothing done: no section', (tester) async {
      expect(
        await progressTexts(
          tester,
          const RoutineProgress(today: noAmount, week: noAmount),
          unit: 'ml',
        ),
        isNull,
      );
    });
  });

  testWidgets('delete only after confirming', (tester) async {
    await openDetail(tester, fastMock(), 'Wasser');
    await tapVisible(tester, find.widgetWithText(OutlinedButton, 'Löschen'));
    expect(find.text('Routine löschen?'), findsOneWidget);
    await tester.tap(find.text('Abbrechen'));
    await tester.pumpAndSettle();
    expect(find.byType(RoutineDetailScreen), findsOneWidget);

    await tapVisible(tester, find.widgetWithText(OutlinedButton, 'Löschen'));
    await tester.tap(find.widgetWithText(FilledButton, 'Löschen'));
    await tester.pumpAndSettle();
    expect(find.byType(RoutineDetailScreen), findsNothing);
    expect(find.text('„Wasser“ gelöscht.'), findsOneWidget);
    expect(card('Blutdruck messen'), findsOne);
    expect(find.text('Wasser'), findsNothing);
  });

  testWidgets('an extra amount without an occurrence', (tester) async {
    await openDetail(tester, fastMock(), 'Wasser');
    await tapVisible(tester, find.text('Zusätzlich eintragen'));
    final field = find.byKey(const ValueKey('extra-amount'));
    expect(tester.widget<TextField>(field).controller!.text, '250');
    await tester.enterText(field, '300');
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.widgetWithText(FilledButton, 'Eintragen'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('300 ml eingetragen.'), findsOneWidget);
    expect(find.text('heute 300 von 3.250 ml'), findsOneWidget);
    expect(find.text('zusätzlich, in der App'), findsOneWidget);
  });

  testWidgets('edit from the detail', (tester) async {
    await openDetail(tester, fastMock(), 'Wasser');
    await tapVisible(tester, find.text('Bearbeiten'));
    await tester.enterText(
      find.byKey(const ValueKey('routine-name')),
      'Wasser trinken',
    );
    await tapVisible(tester, find.text('Speichern'));
    expect(find.text('Änderungen gespeichert.'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(AppBar),
        matching: find.text('Wasser trinken'),
      ),
      findsOneWidget,
    );

    await tapBack(tester);
    expect(inCard('Wasser trinken', find.text('Andere Menge')), findsOne);
  });
}

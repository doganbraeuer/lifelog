// What the list „Weitere Routinen“ and the detail say about the state of a
// routine: whenever the detail names a pause, the list names it too. Every
// status with no pause, a pause without an end and one with an end, in every
// language. „Today“ is 2026-11-04.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifelog/api/mock_api_client.dart';
import 'package:lifelog/l10n/app_localizations.dart';
import 'package:lifelog/model/plain_date.dart';
import 'package:lifelog/model/routine.dart';
import 'package:lifelog/screens/routine_detail_screen.dart';

import '../helpers.dart';
import 'routines_screen_test.dart' show navItem;

/// One routine, always as given. The backend computes the status; some of
/// the combinations below it never sends.
class OneRoutineMock extends MockApiClient {
  OneRoutineMock(this.routine)
    : super(
        withSampleData: false,
        delay: Duration.zero,
        uploadDelay: Duration.zero,
        clock: () => mockNow,
      ) {
    useToken(signInForTest('admin'));
  }

  final Routine routine;

  @override
  Future<List<Routine>> listRoutines({required String module}) async => [
    routine,
  ];

  @override
  Future<Routine> getRoutine(String id) async => routine;

  @override
  Future<OccurrenceList> listOccurrences({
    required String module,
    PlainDate? from,
    PlainDate? to,
  }) async => OccurrenceList(
    from: PlainDate(2026, 11, 4),
    to: PlainDate(2026, 11, 10),
    occurrences: const [],
  );

  @override
  Future<List<RoutineLog>> listRoutineLogs(
    String id, {
    PlainDate? from,
    PlainDate? to,
  }) async => const [];
}

enum Pause { none, open, until }

Routine routineWith(RoutineStatus status, Pause pause) => Routine(
  id: 'r1',
  module: 'health',
  name: 'Magnesium',
  amount: null,
  unit: null,
  schedule: const RoutineSchedule.daily(interval: 1, times: ['08:00']),
  startDate: status == RoutineStatus.upcoming
      ? PlainDate(2026, 12, 30)
      : PlainDate(2026, 10, 1),
  endDate: status == RoutineStatus.ended ? PlainDate(2026, 11, 3) : null,
  status: status,
  pauses: [
    if (pause != Pause.none)
      RoutinePause(
        from: PlainDate(2026, 11, 2),
        until: pause == Pause.until ? PlainDate(2027, 1, 5) : null,
      ),
  ],
  createdAt: DateTime.utc(2026, 10, 1),
  progress: const RoutineProgress(
    today: ProgressCounts(done: 0, skipped: 0, due: 0),
    week: ProgressCounts(done: 0, skipped: 0, due: 0),
  ),
);

/// Status and pause → the line in the list, the label in the detail.
const german = {
  (RoutineStatus.upcoming, Pause.none): ('beginnt am 30.12.2026', 'geplant'),
  (RoutineStatus.upcoming, Pause.open): (
    'beginnt am 30.12.2026, pausiert',
    'pausiert',
  ),
  (RoutineStatus.upcoming, Pause.until): (
    'beginnt am 30.12.2026, pausiert bis 05.01.2027',
    'pausiert bis 05.01.2027',
  ),
  (RoutineStatus.active, Pause.none): (
    'Bis 10.11.2026 gibt es keinen weiteren Termin.',
    'aktiv',
  ),
  (RoutineStatus.active, Pause.open): ('pausiert', 'pausiert'),
  (RoutineStatus.active, Pause.until): (
    'pausiert bis 05.01.2027',
    'pausiert bis 05.01.2027',
  ),
  (RoutineStatus.paused, Pause.none): ('pausiert', 'pausiert'),
  (RoutineStatus.paused, Pause.open): ('pausiert', 'pausiert'),
  (RoutineStatus.paused, Pause.until): (
    'pausiert bis 05.01.2027',
    'pausiert bis 05.01.2027',
  ),
  (RoutineStatus.ended, Pause.none): ('beendet am 03.11.2026', 'beendet'),
  (RoutineStatus.ended, Pause.open): ('beendet am 03.11.2026', 'beendet'),
  (RoutineStatus.ended, Pause.until): ('beendet am 03.11.2026', 'beendet'),
};

const english = {
  (RoutineStatus.upcoming, Pause.none): ('Starts on Dec 30, 2026', 'planned'),
  (RoutineStatus.upcoming, Pause.open): (
    'Starts on Dec 30, 2026, paused',
    'paused',
  ),
  (RoutineStatus.upcoming, Pause.until): (
    'Starts on Dec 30, 2026, paused until Jan 5, 2027',
    'paused until Jan 5, 2027',
  ),
  (RoutineStatus.active, Pause.none): (
    'Nothing else is due up to Nov 10, 2026.',
    'active',
  ),
  (RoutineStatus.active, Pause.open): ('Paused', 'paused'),
  (RoutineStatus.active, Pause.until): (
    'Paused until Jan 5, 2027',
    'paused until Jan 5, 2027',
  ),
  (RoutineStatus.paused, Pause.none): ('Paused', 'paused'),
  (RoutineStatus.paused, Pause.open): ('Paused', 'paused'),
  (RoutineStatus.paused, Pause.until): (
    'Paused until Jan 5, 2027',
    'paused until Jan 5, 2027',
  ),
  (RoutineStatus.ended, Pause.none): ('Ended on Nov 3, 2026', 'ended'),
  (RoutineStatus.ended, Pause.open): ('Ended on Nov 3, 2026', 'ended'),
  (RoutineStatus.ended, Pause.until): ('Ended on Nov 3, 2026', 'ended'),
};

void main() {
  for (final (l, expected, schedule) in [
    (de, german, 'Täglich um 08:00'),
    (en, english, 'Daily at 08:00'),
  ]) {
    group('${l.localeName}:', () {
      test('every status with every pause', () {
        expect(
          expected,
          hasLength(RoutineStatus.values.length * Pause.values.length),
        );
      });

      for (final MapEntry(key: (status, pause), value: (inList, inDetail))
          in expected.entries) {
        testWidgets('${status.name}, pause ${pause.name}', (tester) async {
          useLargeScreen(tester);
          await _openList(tester, l, routineWith(status, pause));
          expect(find.text('$inList\n$schedule'), findsOneWidget);

          await tester.tap(find.text('Magnesium'));
          await tester.pumpAndSettle();
          expect(find.byType(RoutineDetailScreen), findsOneWidget);
          final label = find.descendant(
            of: find.byType(Chip),
            matching: find.byType(Text),
          );
          expect(tester.widget<Text>(label).data, inDetail);

          // The rule itself, whatever the texts are.
          final paused = l.statusRoutinePaused;
          expect(
            inList.toLowerCase().contains(paused),
            inDetail.contains(paused),
          );
        });
      }
    });
  }
}

Future<void> _openList(
  WidgetTester tester,
  AppLocalizations l,
  Routine routine,
) async {
  await tester.pumpWidget(
    testApp(
      OneRoutineMock(routine),
      displaySettingsStore: MemoryDisplaySettingsStore(
        jsonEncode({'language': l.localeName}),
      ),
    ),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.text(l.moduleHealth));
  await tester.pumpAndSettle();
  await tester.tap(navItem(l.navRoutines));
  await tester.pumpAndSettle();
}

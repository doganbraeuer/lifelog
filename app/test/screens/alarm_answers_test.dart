// Answers to an alarm („Wecker“) in the app, with the whole app, the real
// `PluginReminders` and test/android_notifications.dart as Android: „Ja“,
// „Nein“ and „Rückgängig“ count wherever the user is when the server answers,
// and the silent reminder stays until there is nothing left to answer.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifelog/api/api_exception.dart';
import 'package:lifelog/api/mock_api_client.dart';
import 'package:lifelog/model/plain_date.dart';
import 'package:lifelog/model/routine.dart';
import 'package:lifelog/platform/reminders.dart';
import 'package:lifelog/reminders/reminder_action.dart';
import 'package:lifelog/reminders/reminder_plan.dart';
import 'package:lifelog/reminders/routine_sync.dart';
import 'package:lifelog/screens/modules_screen.dart';
import 'package:lifelog/screens/occurrence_sheet.dart';
import 'package:lifelog/screens/routines_screen.dart';

import '../android_notifications.dart';
import '../helpers.dart';
import 'routines_screen_test.dart' show inCard, navItem;

/// Changes wait for [gate], and the occurrences for [list], as on a slow
/// network. What the server knows when it is asked is what it answers.
class _SlowMock extends MockApiClient {
  _SlowMock(DateTime Function() clock)
    : super(withSampleData: false, delay: Duration.zero, clock: clock) {
    useToken(signInForTest('admin'));
  }

  Completer<void>? gate;
  Completer<void>? list;
  var listFails = false;

  @override
  Future<RoutineLog> addRoutineLog(String id, NewRoutineLog log) async {
    await gate?.future;
    return super.addRoutineLog(id, log);
  }

  @override
  Future<void> deleteRoutineLog(String id, String logId) async {
    await gate?.future;
    return super.deleteRoutineLog(id, logId);
  }

  @override
  Future<Routine> createRoutine(NewRoutine routine) async {
    await gate?.future;
    return super.createRoutine(routine);
  }

  @override
  Future<OccurrenceList> listOccurrences({
    required String module,
    PlainDate? from,
    PlainDate? to,
  }) async {
    if (listFails) {
      throw const ApiException(
        code: ErrorCode.networkError,
        message: 'offline',
      );
    }
    final wait = list;
    final answer = await super.listOccurrences(
      module: module,
      from: from,
      to: to,
    );
    await wait?.future;
    return answer;
  }
}

void main() {
  /// Vienna, on the day of the only appointment.
  DateTime at(int hour, [int minute = 0, int second = 0]) =>
      DateTime.utc(2090, 11, 22, hour - 1, minute, second);

  late DateTime now;
  late _SlowMock mock;
  late AndroidNotifications android;
  late Routine vitamin;

  PluginReminders create(l10n) => PluginReminders(
    texts: () => l10n,
    backgroundButtons: reminderButtonInBackground,
    answersInBackground: false,
  );

  Future<void> openRoutines(WidgetTester tester) async {
    await openHealth(tester);
    await tester.tap(navItem('Routinen'));
    await tester.pumpAndSettle();
  }

  /// „Vitamin D“ at 08:00 with an alarm; the app is open on „Routinen“.
  Future<void> start(WidgetTester tester) async {
    now = at(7);
    mock = _SlowMock(() => now);
    android = AndroidNotifications();
    android.inBackground = (response) => ringEnded(
      ReminderTap.fromPayload(response.payload, notificationId: response.id)!,
      createReminders: create,
      displayStore: MemoryDisplaySettingsStore(),
      deviceLocales: const [Locale('de')],
    );
    vitamin = await mock.createRoutine(
      NewRoutine(
        module: 'health',
        name: 'Vitamin D',
        schedule: const RoutineSchedule.daily(interval: 1, times: ['08:00']),
        startDate: PlainDate(2090, 11, 20),
        endDate: PlainDate(2090, 11, 22),
        alarm: true,
      ),
    );
    useLargeScreen(tester);
    await tester.pumpWidget(
      testApp(mock, reminders: create(de), clock: () => now),
    );
    await tester.pumpAndSettle();
    await openRoutines(tester);
    expect(android.pending, hasLength(4));
  }

  Future<void> passTo(WidgetTester tester, DateTime time) async {
    await android.passTo(now = time);
    await tester.pumpAndSettle();
  }

  /// „Übersicht“: the module closes, with the list of its routines.
  Future<void> leave(WidgetTester tester) async {
    await tester.tap(find.text('Übersicht'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(ModulesScreen), findsOneWidget);
  }

  RoutineSync sync(WidgetTester tester) =>
      RoutineSyncScope.maybeOf(tester.element(find.byType(Scaffold).first))!;

  Future<OccurrenceStatus> status() async =>
      (await mock.listOccurrences(module: 'health')).occurrences.single.status;

  List<DateTime> rings() => [
    for (final (at, what) in android.history)
      if (what == 'ring') at,
  ];

  final undo = find.text('Rückgängig');

  for (final (button, answered) in [
    ('Ja', OccurrenceStatus.done),
    ('Nein', OccurrenceStatus.skipped),
  ]) {
    for (final left in [false, true]) {
      testWidgets('„$button“ on the card between two rings, the module left '
          'before the answer: $left: nothing rings or stays', (tester) async {
        await start(tester);
        await passTo(tester, at(8, 3));
        final gate = mock.gate = Completer();
        await tester.tap(inCard('Vitamin D', find.text(button)));
        await tester.pump(const Duration(milliseconds: 100));
        if (left) await leave(tester);
        mock.gate = null;
        gate.complete();
        await tester.pumpAndSettle();
        expect(await status(), answered);
        expect(android.shown, isEmpty);
        await passTo(tester, at(20));
        expect(rings(), [at(8)]);
        expect(android.shown, isEmpty);
      });
    }
  }

  for (final (clock, time, expected) in [
    ('07:50', at(7, 50), [at(8), at(8, 10), at(8, 20)]),
    ('08:03', at(8, 3), [at(8), at(8, 10), at(8, 20)]),
  ]) {
    for (final left in ['stays', 'left while it runs', 'left before the tap']) {
      testWidgets('„Rückgängig“ at $clock, the '
          'module: $left: the alarm rings', (tester) async {
        await start(tester);
        await passTo(tester, time);
        await tester.tap(inCard('Vitamin D', find.text('Ja')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 700));
        expect(android.pending, isEmpty, reason: 'answered');
        if (left == 'left before the tap') await leave(tester);
        final gate = mock.gate = Completer();
        await tester.tap(undo);
        await tester.pump(const Duration(milliseconds: 100));
        if (left == 'left while it runs') await leave(tester);
        mock.gate = null;
        gate.complete();
        await tester.pumpAndSettle();
        expect(await status(), OccurrenceStatus.open);
        await passTo(tester, at(20));
        expect(rings(), expected);
        expect(android.shown, hasLength(1));
      });
    }
  }

  group('the module left and opened again before the answer: its list is '
      'up to date', () {
    testWidgets('„Ja“, then „Rückgängig“', (tester) async {
      await start(tester);
      var gate = mock.gate = Completer();
      await tester.tap(inCard('Vitamin D', find.text('Ja')));
      await tester.pump(const Duration(milliseconds: 100));
      await leave(tester);
      await openRoutines(tester);
      expect(find.text('Für heute erledigt'), findsNothing);
      mock.gate = null;
      gate.complete();
      await tester.pumpAndSettle();
      expect(find.text('Für heute erledigt'), findsOneWidget);

      await mock.deleteRoutineLog(
        vitamin.id,
        (await mock.listRoutineLogs(vitamin.id)).single.id,
      );
      sync(tester).changed();
      await tester.pumpAndSettle();
      await tester.tap(inCard('Vitamin D', find.text('Ja')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 700));
      gate = mock.gate = Completer();
      await tester.tap(undo);
      await tester.pump(const Duration(milliseconds: 100));
      await leave(tester);
      await openRoutines(tester);
      expect(find.text('Für heute erledigt'), findsOneWidget);
      mock.gate = null;
      gate.complete();
      await tester.pumpAndSettle();
      expect(find.text('Für heute erledigt'), findsNothing);
    });

    testWidgets('a new routine', (tester) async {
      await start(tester);
      await tester.tap(find.byType(FloatingActionButton));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('routine-name')),
        'Eisen',
      );
      final save = find.widgetWithText(FilledButton, 'Speichern');
      await tester.ensureVisible(save);
      await tester.pumpAndSettle();
      final gate = mock.gate = Completer();
      await tester.tap(save);
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.byTooltip('Zurück'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await leave(tester);
      await openRoutines(tester);
      expect(find.text('Eisen'), findsNothing);
      mock.gate = null;
      gate.complete();
      await tester.pumpAndSettle();
      expect(find.text('Eisen'), findsOneWidget);
    });

    testWidgets('„Ja, erledigt“ on the page of the routine', (tester) async {
      await start(tester);
      await tester.tap(find.text('Vitamin D'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Eintragen').first);
      await tester.pumpAndSettle();
      final gate = mock.gate = Completer();
      await tester.tap(find.text('Ja, erledigt'));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tapAt(const Offset(10, 10)); // closes the sheet
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(OccurrenceSheet), findsNothing);
      await tester.tap(find.byTooltip('Zurück'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await leave(tester);
      await openRoutines(tester);
      expect(find.text('Für heute erledigt'), findsNothing);
      mock.gate = null;
      gate.complete();
      await tester.pumpAndSettle();
      expect(find.text('Für heute erledigt'), findsOneWidget);
      expect(android.pending, isEmpty);
    });

    testWidgets('„Ja, erledigt“ in the sheet of the list', (tester) async {
      await start(tester);
      sync(tester).handleTap(
        ReminderTap(module: 'health', routineId: vitamin.id, dueAt: at(8)),
      );
      await tester.pumpAndSettle();
      final gate = mock.gate = Completer();
      await tester.tap(find.text('Ja, erledigt'));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tapAt(const Offset(10, 10)); // closes the sheet
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await leave(tester);
      await openRoutines(tester);
      expect(find.text('Für heute erledigt'), findsNothing);
      mock.gate = null;
      gate.complete();
      await tester.pumpAndSettle();
      expect(find.text('Für heute erledigt'), findsOneWidget);
      expect(android.pending, isEmpty);
    });
  });

  testWidgets('„Ja“ while a new plan is loading, and the network is gone '
      'afterwards: nothing rings', (tester) async {
    await start(tester);
    await passTo(tester, at(8, 3));
    final list = mock.list = Completer();
    unawaited(sync(tester).refresh());
    await tester.pump(const Duration(milliseconds: 100));
    mock.list = null;
    await tester.tap(inCard('Vitamin D', find.text('Ja')));
    await tester.pump(const Duration(milliseconds: 100));
    mock.listFails = true;
    list.complete();
    await tester.pumpAndSettle();
    await passTo(tester, at(20));
    expect(rings(), [at(8)]);
    expect(android.shown, isEmpty);
  });

  group('a tap on the silent reminder', () {
    /// All three rings are over; the last reminder is tapped.
    Future<void> tapReminder(WidgetTester tester) async {
      final response = android.tap(android.shown.single);
      sync(tester).handleTap(
        ReminderTap.fromPayload(response.payload, notificationId: response.id)!,
      );
      await tester.pumpAndSettle();
    }

    testWidgets('it stays until the occurrence is answered', (tester) async {
      await start(tester);
      await passTo(tester, at(9));
      for (var i = 0; i < 2; i++) {
        await tapReminder(tester);
        expect(find.byType(OccurrenceSheet), findsOneWidget);
        await tester.tapAt(const Offset(10, 10)); // closes the sheet
        await tester.pumpAndSettle();
        expect(find.byType(OccurrenceSheet), findsNothing);
        expect(android.shown, hasLength(1));
      }
      await tapReminder(tester);
      await tester.tap(find.text('Ja, erledigt'));
      await tester.pumpAndSettle();
      expect(await status(), OccurrenceStatus.done);
      expect(android.shown, isEmpty);
    });

    for (final (what, change, message)
        in <(String, Future<void> Function(), String)>[
          (
            'was answered on another phone',
            () => mock.addRoutineLog(
              vitamin.id,
              NewRoutineLog(
                status: LogStatus.done,
                source: LogSource.manual,
                dueAt: at(8),
              ),
            ),
            'Schon eingetragen',
          ),
          (
            'no longer exists',
            () => mock.updateRoutine(
              vitamin.id,
              const RoutinePatch(
                schedule: RoutineSchedule.daily(interval: 1, times: ['21:00']),
              ),
            ),
            'Diesen Termin gibt es nicht mehr.',
          ),
          (
            'belongs to a deleted routine',
            () => mock.deleteRoutine(vitamin.id),
            'Diese Routine gibt es nicht mehr.',
          ),
        ]) {
      testWidgets('the occurrence $what: the reminder goes', (tester) async {
        await start(tester);
        await passTo(tester, at(9));
        await change();
        // The list knows it, but no new plan has removed the reminder yet.
        await tester
            .state<RoutinesScreenState>(find.byType(RoutinesScreen))
            .reload();
        await tester.pumpAndSettle();
        expect(android.shown, hasLength(1));
        await tapReminder(tester);
        expect(find.textContaining(message), findsOneWidget);
        expect(android.shown, isEmpty);
      });
    }
  });
}

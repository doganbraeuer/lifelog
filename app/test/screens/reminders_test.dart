// Reminders in the app (docs/API.md 3.16, "Reminders in the app"), with a
// fake instead of the phone's notifications. The mock's clock is
// 2026-11-04 09:30 UTC (10:30 in Vienna); sample routines „Vitamin D“
// (done today), „Blutdruck messen“ (08:00, 20:00) and „Wasser“ (hourly).
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifelog/api/mock_api_client.dart';
import 'package:lifelog/model/routine.dart';
import 'package:lifelog/platform/reminders.dart';
import 'package:lifelog/reminders/reminder_plan.dart';
import 'package:lifelog/reminders/routine_sync.dart';
import 'package:lifelog/screens/occurrence_sheet.dart';
import 'package:lifelog/screens/routines_screen.dart';

import '../helpers.dart';
import 'routines_screen_test.dart' show inCard, navItem;

Future<void> startApp(
  WidgetTester tester,
  MockApiClient mock,
  FakeReminders reminders,
) async {
  useLargeScreen(tester);
  await tester.pumpWidget(testApp(mock, reminders: reminders));
  await tester.pumpAndSettle();
}

Future<String> idOf(MockApiClient mock, String name) async =>
    (await mock.listRoutines(module: 'health'))
        .firstWhere((r) => r.name == name)
        .id;

/// Reminders whose [apply] can be held, like the plugin that plans one
/// reminder after the other.
class _HeldReminders extends FakeReminders {
  Completer<void>? gate;

  /// An [apply] is waiting for [gate].
  var waiting = false;

  @override
  Future<bool> apply(
    List<PlannedReminder> plan, {
    required Set<int> cancel,
    required Set<int> remove,
  }) async {
    if (gate case final gate?) {
      waiting = true;
      await gate.future;
      waiting = false;
    }
    return super.apply(plan, cancel: cancel, remove: remove);
  }
}

/// Reports the tap that started the app twice, as the plugin does if Android
/// had ended the app but kept it in its list: through `onTap`, and a moment
/// later ([again]) as [launchTap].
class _TwiceReminders extends FakeReminders {
  final again = Completer<void>();

  @override
  Future<ReminderTap?> launchTap() async {
    onTap!(launchedBy!);
    await again.future;
    return launchedBy;
  }
}

void main() {
  testWidgets('the session start plans the open occurrences ahead', (
    tester,
  ) async {
    final reminders = FakeReminders();
    await startApp(tester, fastMock(), reminders);

    final plan = reminders.planned;
    expect(plan, hasLength(maxPlannedReminders));
    expect(plan.every((r) => r.dueAt.isAfter(mockNow)), isTrue);
    // The nearest: water at 11:00 in Vienna.
    expect(plan.first.dueAt, DateTime.utc(2026, 11, 4, 10));
    expect(plan.first.title, 'Wasser');
    expect(plan.first.body, '11:00 · 250 ml – erledigt?');
    final pressure = plan.firstWhere((r) => r.title == 'Blutdruck messen');
    expect(pressure.dueAt, DateTime.utc(2026, 11, 4, 19));
    expect(pressure.body, '20:00 – erledigt?');
    // Vitamin D is done today; its next reminder is tomorrow.
    final vitamin = plan.firstWhere((r) => r.title == 'Vitamin D');
    expect(vitamin.dueAt, DateTime.utc(2026, 11, 5, 7));
  });

  testWidgets('without the permission: a notice, no plan; „Einschalten“', (
    tester,
  ) async {
    final reminders = FakeReminders(permissionAnswer: ReminderPermission.denied)
      ..requestAnswer = ReminderPermission.granted;
    await startApp(tester, fastMock(), reminders);
    expect(reminders.plans, isEmpty);

    await openHealth(tester);
    await tester.tap(navItem('Routinen'));
    await tester.pumpAndSettle();
    expect(
      find.text(
        'Erinnerungen sind ausgeschaltet. Du kannst Routinen trotzdem '
        'eintragen.',
      ),
      findsOneWidget,
    );
    // Logging works anyway.
    expect(inCard('Blutdruck messen', find.text('Ja')), findsOne);

    await tester.tap(find.text('Einschalten'));
    await tester.pumpAndSettle();
    expect(reminders.requests, 1);
    expect(find.byKey(const ValueKey('reminders-off')), findsNothing);
    expect(reminders.planned, isNotEmpty);
  });

  testWidgets('Android asks no more: the settings open, with a hint', (
    tester,
  ) async {
    final reminders = FakeReminders(
      permissionAnswer: ReminderPermission.denied,
    );
    await startApp(tester, fastMock(), reminders);
    await openHealth(tester);
    await tester.tap(navItem('Routinen'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Einschalten'));
    await tester.pumpAndSettle();
    expect(reminders.settingsOpened, 1);
    expect(
      find.text(
        'Bitte erlaube Mitteilungen unter Einstellungen › Apps › Lifelog › '
        'Benachrichtigungen.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('the first routine asks for the permission, with a reason', (
    tester,
  ) async {
    final reminders = FakeReminders(permissionAnswer: ReminderPermission.denied)
      ..requestAnswer = ReminderPermission.granted;
    await startApp(tester, fastMock(withSampleData: false), reminders);
    await openHealth(tester);
    await tester.tap(navItem('Routinen'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Neue Routine').last);
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('routine-name')),
      'Vitamin D',
    );
    await tester.ensureVisible(find.text('Speichern'));
    await tester.tap(find.text('Speichern'));
    await tester.pumpAndSettle();

    expect(find.text('Erinnerungen'), findsOneWidget);
    expect(reminders.requests, 0, reason: 'only after „Weiter“');
    await tester.tap(find.text('Weiter'));
    await tester.pumpAndSettle();
    expect(reminders.requests, 1);
    expect(reminders.planned, isNotEmpty);
  });

  testWidgets('logout removes every reminder', (tester) async {
    final reminders = FakeReminders();
    await startApp(tester, fastMock(), reminders);
    expect(reminders.clears, 0);
    await tester.tap(find.byTooltip('Einstellungen'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Abmelden'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Abmelden'));
    await tester.pumpAndSettle();
    expect(reminders.clears, 1);
    expect(reminders.planned, isEmpty);
  });

  testWidgets('logout while a plan is applied: no reminder stays', (
    tester,
  ) async {
    final reminders = _HeldReminders();
    await startApp(tester, fastMock(), reminders);
    expect(reminders.planned, isNotEmpty);

    // A new plan is being applied ...
    reminders.gate = Completer<void>();
    unawaited(
      RoutineSyncScope.maybeOf(tester.element(find.byType(Scaffold).first))!
          .refresh(),
    );
    await tester.pumpAndSettle();
    expect(reminders.waiting, isTrue);

    // ... while the user logs out.
    await tester.tap(find.byTooltip('Einstellungen'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Abmelden'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Abmelden'));
    await tester.pumpAndSettle();

    reminders.gate!.complete();
    await tester.pumpAndSettle();
    expect(reminders.waiting, isFalse);
    expect(reminders.planned, isEmpty, reason: 'nothing of the old user');
    expect(reminders.clears, 1);
  });

  testWidgets('an ended session (401) removes them too', (tester) async {
    final reminders = FakeReminders();
    final mock = fastMock();
    await startApp(tester, mock, reminders);
    await openHealth(tester);
    mock.expireAllSessions();
    await tester.tap(navItem('Routinen'));
    await tester.pumpAndSettle();
    expect(find.text('Bitte melde dich erneut an.'), findsOneWidget);
    expect(reminders.clears, 1);
  });

  testWidgets('an app start without a session removes old reminders', (
    tester,
  ) async {
    final reminders = FakeReminders();
    await tester.pumpWidget(
      testApp(
        fastMock(signedIn: false),
        store: FakeSessionStore(),
        reminders: reminders,
      ),
    );
    await tester.pumpAndSettle();
    expect(reminders.clears, 1);
  });

  // The same instant is on two different dates. At least one account
  // therefore needs a different day from the phone, wherever the test runs.
  for (final (zone, time) in [
    ('America/New_York', '20:30'), // 31 October
    ('Europe/Vienna', '01:30'), // 1 November
  ]) {
    testWidgets('older reminder across a month boundary in $zone', (
      tester,
    ) async {
      final reminders = FakeReminders();
      final mock = fastMock(withSampleData: false);
      await mock.updateTimeZone(zone);
      final routine = await mock.createRoutineFromJson({
        'name': 'Abends',
        'schedule': {
          'frequency': 'daily',
          'interval': 1,
          'times': [time],
        },
        'startDate': '2026-10-30',
      });
      useLargeScreen(tester);
      await tester.pumpWidget(
        testApp(
          mock,
          reminders: reminders,
          deviceTimeZone: FakeDeviceTimeZone(null),
        ),
      );
      await tester.pumpAndSettle();
      final dueAt = DateTime.utc(2026, 11, 1, 0, 30);
      reminders.onTap!(
        ReminderTap(module: 'health', routineId: routine.id, dueAt: dueAt),
      );
      await tester.pumpAndSettle();
      expect(find.byType(OccurrenceSheet), findsOneWidget);
      await tester.tap(find.text('Ja, erledigt'));
      await tester.pumpAndSettle();
      expect((await mock.listRoutineLogs(routine.id)).single.dueAt, dueAt);
    });
  }

  testWidgets('a tap on a reminder opens its occurrence', (tester) async {
    final reminders = FakeReminders();
    final mock = fastMock();
    await startApp(tester, mock, reminders);
    final pressure = await idOf(mock, 'Blutdruck messen');

    reminders.onTap!(
      ReminderTap(
        module: 'health',
        routineId: pressure,
        dueAt: DateTime.utc(2026, 11, 4, 7),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(RoutinesScreen), findsOneWidget);
    expect(find.byType(OccurrenceSheet), findsOneWidget);
    await tester.tap(find.text('Ja, erledigt'));
    await tester.pumpAndSettle();

    final log = (await mock.listRoutineLogs(pressure)).single;
    expect(log.source, LogSource.notification);
    expect(log.dueAt, DateTime.utc(2026, 11, 4, 7));
  });

  testWidgets('„Ja“ on a reminder logs at once (path B)', (tester) async {
    final reminders = FakeReminders();
    final mock = fastMock();
    await startApp(tester, mock, reminders);
    final pressure = await idOf(mock, 'Blutdruck messen');
    final plansBefore = reminders.plans.length;

    reminders.onTap!(
      ReminderTap(
        module: 'health',
        routineId: pressure,
        dueAt: DateTime.utc(2026, 11, 4, 7),
        actionId: reminderActionDone,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('„Blutdruck messen“ erledigt.'), findsOneWidget);
    expect(find.byType(OccurrenceSheet), findsNothing);
    final log = (await mock.listRoutineLogs(pressure)).single;
    expect(log.source, LogSource.notification);
    expect(log.status, LogStatus.done);
    expect(
      reminders.cancelled,
      contains(
        reminderId(occurrenceKey(pressure, DateTime.utc(2026, 11, 4, 7))),
      ),
    );
    expect(reminders.plans.length, greaterThan(plansBefore));
  });

  testWidgets('„Ja“ on a reminder of an occurrence done elsewhere: no error', (
    tester,
  ) async {
    final reminders = FakeReminders();
    final mock = fastMock();
    await startApp(tester, mock, reminders);
    final vitamin = await idOf(mock, 'Vitamin D'); // done today at 08:00
    reminders.onTap!(
      ReminderTap(
        module: 'health',
        routineId: vitamin,
        dueAt: DateTime.utc(2026, 11, 4, 7),
        actionId: reminderActionDone,
      ),
    );
    await tester.pumpAndSettle();
    // Already done: the sheet says so instead of an error.
    expect(find.text('Schon eingetragen: erledigt.'), findsOneWidget);
    expect((await mock.listRoutineLogs(vitamin)), hasLength(1));
  });

  testWidgets('„Andere Menge“ on a reminder: the sheet with the amount', (
    tester,
  ) async {
    final reminders = FakeReminders();
    final mock = fastMock();
    await startApp(tester, mock, reminders);
    final water = await idOf(mock, 'Wasser');
    reminders.onTap!(
      ReminderTap(
        module: 'health',
        routineId: water,
        dueAt: DateTime.utc(2026, 11, 4, 8),
        actionId: reminderActionAmount,
      ),
    );
    await tester.pumpAndSettle();
    final field = find.byKey(const ValueKey('occurrence-amount'));
    expect(tester.widget<TextField>(field).autofocus, isTrue);
  });

  testWidgets('the reminder that started the app is shown', (tester) async {
    final mock = fastMock();
    final reminders = FakeReminders()
      ..launchedBy = ReminderTap(
        module: 'health',
        routineId: await idOf(mock, 'Blutdruck messen'),
        dueAt: DateTime.utc(2026, 11, 4, 7),
      );
    await startApp(tester, mock, reminders);
    expect(find.byType(OccurrenceSheet), findsOneWidget);
  });

  testWidgets('the reminder that started the app is shown once if the phone '
      'reports the tap twice', (tester) async {
    final mock = fastMock();
    final reminders = _TwiceReminders()
      ..launchedBy = ReminderTap(
        module: 'health',
        routineId: await idOf(mock, 'Blutdruck messen'),
        dueAt: DateTime.utc(2026, 11, 4, 7),
      );
    await startApp(tester, mock, reminders);
    expect(find.byType(OccurrenceSheet), findsOneWidget);

    reminders.again.complete();
    await tester.pumpAndSettle();
    expect(find.byType(OccurrenceSheet), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(OccurrenceSheet), findsNothing);
  });

  group('a tap on a ringing reminder', () {
    final due = DateTime.utc(2026, 11, 4, 7);

    /// „Blutdruck messen“ at 08:00 rang once and was tapped; the phone
    /// removed it. The next ring and the silent one are planned.
    Future<(MockApiClient, FakeReminders, List<int>)> tapRing(
      WidgetTester tester, {
      String? action,
    }) async {
      final mock = fastMock();
      final pressure = await idOf(mock, 'Blutdruck messen');
      final ids = reminderIdsOf(occurrenceKey(pressure, due));
      PendingReminder planned(int id, ReminderKind kind, int minutes) =>
          PendingReminder(
            id: id,
            title: 'Blutdruck messen',
            body: '08:00 – erledigt?',
            tap: ReminderTap(
              module: 'health',
              routineId: pressure,
              dueAt: due,
              kind: kind,
              at: due.add(Duration(minutes: minutes)),
            ),
          );
      final reminders = FakeReminders();
      await startApp(tester, mock, reminders);
      reminders
        ..cancelled.clear()
        ..pendingAnswer = [
          planned(ids[3], ReminderKind.silent, 22),
          planned(ids[2], ReminderKind.ring, 20),
        ]
        ..onTap!(
          ReminderTap(
            module: 'health',
            routineId: pressure,
            dueAt: due,
            kind: ReminderKind.ring,
            at: due.add(const Duration(minutes: 10)),
            actionId: action,
            notificationId: ids[1],
          ),
        );
      await tester.pumpAndSettle();
      return (mock, reminders, ids);
    }

    testWidgets('opens the occurrence, and a silent one stays until the '
        'answer', (tester) async {
      final (_, reminders, ids) = await tapRing(tester);
      expect(find.byType(OccurrenceSheet), findsOneWidget);
      final shown = reminders.shownNow.single;
      expect((shown.kind, shown.id), (ReminderKind.silent, ids[2]));
      expect(
        (shown.title, shown.body),
        ('Blutdruck messen', '08:00 – erledigt?'),
      );
      expect(shown.dueAt, due);
      expect(reminders.cancelled, isEmpty);

      await tester.tap(find.text('Ja, erledigt'));
      await tester.pumpAndSettle();
      expect(reminders.cancelled, ids, reason: 'also the rings to come');
    });

    testWidgets('its button „Ja“ (path B): logged, nothing is left', (
      tester,
    ) async {
      final (mock, reminders, ids) = await tapRing(
        tester,
        action: reminderActionDone,
      );
      final pressure = await idOf(mock, 'Blutdruck messen');
      expect((await mock.listRoutineLogs(pressure)).single.dueAt, due);
      expect(reminders.cancelled, ids);
    });
  });

  testWidgets('a module open on another tab switches to „Routinen“', (
    tester,
  ) async {
    final reminders = FakeReminders();
    final mock = fastMock();
    await startApp(tester, mock, reminders);
    await openHealth(tester);
    expect(find.text('Zeitleiste'), findsWidgets);
    reminders.onTap!(
      ReminderTap(
        module: 'health',
        routineId: await idOf(mock, 'Blutdruck messen'),
        dueAt: DateTime.utc(2026, 11, 4, 7),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(OccurrenceSheet), findsOneWidget);
    // Back from the sheet: still one module, on the routines tab.
    await tester.tap(find.text('Nein, ausgelassen'));
    await tester.pumpAndSettle();
    expect(find.byType(RoutinesScreen), findsOneWidget);
    expect(find.text('„Blutdruck messen“ ausgelassen.'), findsOneWidget);
  });

  group('found in the phone test', () {
    Future<(MockApiClient, String)> openTab(WidgetTester tester) async {
      final mock = fastMock();
      await startApp(tester, mock, FakeReminders());
      await openHealth(tester);
      await tester.tap(navItem('Routinen'));
      await tester.pumpAndSettle();
      expect(inCard('Blutdruck messen', find.text('heute 0 von 2')), findsOne);
      return (mock, await idOf(mock, 'Blutdruck messen'));
    }

    Future<void> logBehindTheBack(MockApiClient mock, String id) =>
        mock.addRoutineLog(
          id,
          NewRoutineLog(
            status: LogStatus.done,
            source: LogSource.notification,
            dueAt: DateTime.utc(2026, 11, 4, 7),
          ),
        );

    testWidgets('a reminder button logged in the background: the tab '
        'reloads', (tester) async {
      final (mock, id) = await openTab(tester);
      await logBehindTheBack(mock, id);
      RoutineSyncScope.maybeOf(tester.element(find.byType(RoutinesScreen)))!
          .changed();
      await tester.pumpAndSettle();
      expect(inCard('Blutdruck messen', find.text('heute 1 von 2')), findsOne);
    });

    testWidgets('back in the foreground: the tab reloads', (tester) async {
      final (mock, id) = await openTab(tester);
      await logBehindTheBack(mock, id);
      for (final state in [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
      await tester.pumpAndSettle();
      expect(inCard('Blutdruck messen', find.text('heute 1 von 2')), findsOne);
    });

    testWidgets('pausing removes the shown reminder of a paused occurrence', (
      tester,
    ) async {
      final reminders = FakeReminders();
      final mock = fastMock();
      await startApp(tester, mock, reminders);
      final pressure = await idOf(mock, 'Blutdruck messen');
      final tonight = reminderId(
        occurrenceKey(pressure, DateTime.utc(2026, 11, 4, 19)),
      );
      expect(reminders.removes.last, isNot(contains(tonight)));

      await openHealth(tester);
      await tester.tap(navItem('Routinen'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Blutdruck messen'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Pausieren'),
        300,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.tap(find.text('Pausieren'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Für eine Woche'));
      await tester.pumpAndSettle();

      expect(reminders.removes.last, contains(tonight));
      expect(reminders.planned.where((r) => r.routineId == pressure), isEmpty);
    });

    testWidgets('deleting a routine removes its shown reminders', (
      tester,
    ) async {
      final reminders = FakeReminders();
      final mock = fastMock();
      await startApp(tester, mock, reminders);
      final water = await idOf(mock, 'Wasser');
      final eleven = reminderId(
        occurrenceKey(water, DateTime.utc(2026, 11, 4, 10)),
      );
      await mock.deleteRoutine(water);
      await RoutineSyncScope.maybeOf(
        tester.element(find.byType(Scaffold).first),
      )!.refresh();
      await tester.pumpAndSettle();
      expect(reminders.removes.last, contains(eleven));
      expect(reminders.planned.where((r) => r.routineId == water), isEmpty);
    });

    testWidgets('a tap while the settings are open opens the module', (
      tester,
    ) async {
      final reminders = FakeReminders();
      final mock = fastMock();
      await startApp(tester, mock, reminders);
      await tester.tap(find.byTooltip('Einstellungen'));
      await tester.pumpAndSettle();
      reminders.onTap!(
        ReminderTap(
          module: 'health',
          routineId: await idOf(mock, 'Wasser'),
          dueAt: DateTime.utc(2026, 11, 4, 8),
          actionId: reminderActionAmount,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(OccurrenceSheet), findsOneWidget);
      expect(find.byType(RoutinesScreen), findsOneWidget);
    });
  });

  testWidgets('a reminder of a deleted routine: a short notice', (
    tester,
  ) async {
    final reminders = FakeReminders();
    await startApp(tester, fastMock(), reminders);
    reminders.onTap!(
      ReminderTap(
        module: 'health',
        routineId: '6742c0a1b2c3d4e5f6a7b8c9',
        dueAt: DateTime.utc(2026, 11, 4, 7),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Diese Routine gibt es nicht mehr.'), findsOneWidget);
  });

  group('debug: „Nächste Erinnerung jetzt zeigen“', () {
    Future<void> tapShowNow(WidgetTester tester) async {
      await tester.tap(find.byTooltip('Einstellungen'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Nächste Erinnerung jetzt zeigen'));
      await tester.pumpAndSettle();
    }

    testWidgets('the next one of today', (tester) async {
      final reminders = FakeReminders();
      await startApp(tester, fastMock(), reminders);
      await tapShowNow(tester);
      final shown = reminders.shownNow.single;
      expect(shown.title, 'Wasser');
      expect(shown.dueAt, DateTime.utc(2026, 11, 4, 10)); // 11:00 in Vienna
    });

    testWidgets('late in the evening: an overdue one of today, not '
        'tomorrow (a log for tomorrow gets 400)', (tester) async {
      // 23:30 in Vienna: the last occurrences of today were at 20:00.
      DateTime late() => DateTime.utc(2026, 11, 4, 22, 30);
      final reminders = FakeReminders();
      useLargeScreen(tester);
      await tester.pumpWidget(
        testApp(
          fastMock(clock: late),
          reminders: reminders,
          clock: late,
        ),
      );
      await tester.pumpAndSettle();
      await tapShowNow(tester);
      expect(reminders.shownNow.single.dueAt, DateTime.utc(2026, 11, 4, 19));
    });

    testWidgets('nothing open today: a notice', (tester) async {
      final reminders = FakeReminders();
      await startApp(tester, fastMock(withSampleData: false), reminders);
      await tapShowNow(tester);
      expect(reminders.shownNow, isEmpty);
      expect(find.text('Heute ist kein Termin mehr offen.'), findsOneWidget);
    });
  });
}

// „Zurück“ (or a tap beside a sheet or a dialog) is possible while something
// is being saved. The answer then arrives while the page is closing or after
// that. It must not close the page below.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifelog/api/api_exception.dart';
import 'package:lifelog/api/mock_api_client.dart';
import 'package:lifelog/model/entry.dart';
import 'package:lifelog/model/plain_date.dart';
import 'package:lifelog/model/routine.dart';
import 'package:lifelog/model/series.dart';
import 'package:lifelog/model/user.dart';
import 'package:lifelog/platform/reminders.dart';
import 'package:lifelog/reminders/reminder_plan.dart';
import 'package:lifelog/screens/change_password_screen.dart';
import 'package:lifelog/screens/module_shell.dart';
import 'package:lifelog/screens/modules_screen.dart';
import 'package:lifelog/screens/occurrence_sheet.dart';
import 'package:lifelog/screens/routine_detail_screen.dart';
import 'package:lifelog/screens/routine_form_screen.dart';
import 'package:lifelog/screens/routines_screen.dart';
import 'package:lifelog/screens/settings_screen.dart';
import 'package:lifelog/screens/timeline_screen.dart';

import '../helpers.dart';
import 'entry_screen_test.dart' show tapAndSettle;
import 'reminder_over_page_test.dart' show HeldMock;
import 'routines_screen_test.dart' show idOf, inCard, navItem;

/// Also holds what the routines and the settings save, and notes which lists
/// are loaded.
class LateMock extends HeldMock {
  /// `entries`, `series` or `routines` for every list that was asked for.
  final loaded = <String>[];

  @override
  Future<List<EntrySummary>> listEntriesWithParameters(
    Map<String, String> parameter,
  ) {
    loaded.add('entries');
    return super.listEntriesWithParameters(parameter);
  }

  @override
  Future<List<Series>> listSeries({required String module}) {
    loaded.add('series');
    return super.listSeries(module: module);
  }

  @override
  Future<List<Routine>> listRoutines({required String module}) {
    loaded.add('routines');
    return super.listRoutines(module: module);
  }

  @override
  Future<RoutineLog> addRoutineLog(String id, NewRoutineLog log) async {
    await answer();
    return super.addRoutineLog(id, log);
  }

  @override
  Future<void> deleteRoutineLog(String id, String logId) async {
    await answer();
    await super.deleteRoutineLog(id, logId);
  }

  @override
  Future<Routine> createRoutine(NewRoutine routine) async {
    await answer();
    return super.createRoutine(routine);
  }

  @override
  Future<Routine> updateRoutine(String id, RoutinePatch patch) async {
    await answer();
    return super.updateRoutine(id, patch);
  }

  @override
  Future<Routine> resumeRoutine(String id) async {
    await answer();
    return super.resumeRoutine(id);
  }

  @override
  Future<void> changePassword(
    String currentPassword,
    String newPassword,
  ) async {
    await answer();
    await super.changePassword(currentPassword, newPassword);
  }

  @override
  Future<User> updateDisplayName(String displayName) async {
    await answer();
    return super.updateDisplayName(displayName);
  }
}

const offline = ApiException(code: ErrorCode.networkError, message: 'offline');

/// The answer in the first frame after closing, in the middle of the
/// animation, and once the page is gone.
const delays = [0, 100, 200, 1000];

/// Long enough for every page to close, too short for a message to go.
Future<void> settleShort(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 200));
  }
}

/// Taps [save], closes the page with [close] and lets the answer arrive [ms]
/// milliseconds later. [before] runs right before the answer.
Future<void> answerAfterClosing(
  WidgetTester tester,
  LateMock api,
  Finder save, {
  required Future<void> Function() close,
  required int ms,
  void Function()? before,
}) async {
  final gate = api.gate = Completer();
  await tester.tap(save);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 500));
  await close();
  await tester.pump();
  // In steps, so that a page is gone as soon as its animation is over.
  for (var t = 0; t < ms; t += 100) {
    await tester.pump(const Duration(milliseconds: 100));
  }
  before?.call();
  api.gate = null;
  gate.complete();
  await settleShort(tester);
  expect(tester.takeException(), isNull);
}

void main() {
  late LateMock api;
  late FakeReminders reminders;

  Future<void> open(WidgetTester tester, {String? tab}) async {
    api = LateMock();
    reminders = FakeReminders();
    useLargeScreen(tester);
    await tester.pumpWidget(testApp(api, reminders: reminders));
    await tester.pumpAndSettle();
    await openHealth(tester);
    if (tab != null) await tapAndSettle(tester, navItem(tab));
  }

  /// The user taps the reminder of „Blutdruck messen“ at 08:00.
  Future<void> tapReminder() async => reminders.onTap!(
    ReminderTap(
      module: 'health',
      routineId: await idOf(api, 'Blutdruck messen'),
      dueAt: DateTime.utc(2026, 11, 4, 7),
    ),
  );

  Future<void> closeSheet(WidgetTester tester) =>
      tester.tapAt(const Offset(20, 20));

  Finder skip() => find.text('Nein, ausgelassen');

  Future<void> expectSkipped() async {
    final logs = await api.listRoutineLogs(
      await idOf(api, 'Blutdruck messen'),
      from: PlainDate(2026, 11, 4),
    );
    expect(logs.single.status, LogStatus.skipped);
    expect(logs.single.dueAt, DateTime.utc(2026, 11, 4, 7));
  }

  group('the answer to an occurrence after its sheet was closed', () {
    for (final ms in delays) {
      testWidgets('$ms ms, over „Routinen“: the tab stays and shows it', (
        tester,
      ) async {
        await open(tester, tab: 'Routinen');
        await tapReminder();
        await tester.pumpAndSettle();
        await answerAfterClosing(
          tester,
          api,
          skip(),
          close: () => closeSheet(tester),
          ms: ms,
        );
        expect(find.byType(OccurrenceSheet), findsNothing);
        expect(find.byType(ModuleShell), findsOneWidget);
        await expectSkipped();
        expect(find.text('„Blutdruck messen“ ausgelassen.'), findsOneWidget);
        // The next occurrence instead of the one at 08:00.
        expect(
          inCard('Blutdruck messen', find.textContaining('Termin um 20:00')),
          findsOneWidget,
        );
        await tapAndSettle(tester, navItem('Zeitleiste'));
        expect(find.byType(TimelineScreen), findsOneWidget);
      });

      testWidgets('$ms ms, over the detail of the routine: the detail stays '
          'and shows it', (tester) async {
        await open(tester, tab: 'Routinen');
        await tapAndSettle(tester, find.text('Blutdruck messen'));
        await tapAndSettle(tester, find.text('Eintragen').first);
        await answerAfterClosing(
          tester,
          api,
          skip(),
          close: () => closeSheet(tester),
          ms: ms,
        );
        expect(find.byType(OccurrenceSheet), findsNothing);
        expect(find.byType(RoutineDetailScreen), findsOneWidget);
        await expectSkipped();
        expect(find.text('Zurücknehmen'), findsOneWidget);
        await tapBack(tester);
        expect(find.byType(ModuleShell), findsOneWidget);
        expect(
          inCard('Blutdruck messen', find.textContaining('Termin um 20:00')),
          findsOneWidget,
        );
      });

      testWidgets('$ms ms, over „Bereiche“: it stays, the module shows it', (
        tester,
      ) async {
        await open(tester, tab: 'Routinen');
        // The module is closing when the reminder is tapped, so the sheet
        // lies directly on „Bereiche“.
        await tester.tap(find.text('Übersicht'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        await tapReminder();
        await tester.pumpAndSettle();
        expect(find.byType(ModuleShell, skipOffstage: false), findsNothing);
        await answerAfterClosing(
          tester,
          api,
          skip(),
          close: () => closeSheet(tester),
          ms: ms,
        );
        expect(find.byType(OccurrenceSheet), findsNothing);
        expect(find.byType(ModulesScreen), findsOneWidget);
        await expectSkipped();
        await openHealth(tester);
        await tapAndSettle(tester, navItem('Routinen'));
        expect(
          inCard('Blutdruck messen', find.textContaining('Termin um 20:00')),
          findsOneWidget,
        );
      });

      testWidgets('$ms ms, an error: its message, nothing is logged', (
        tester,
      ) async {
        await open(tester, tab: 'Routinen');
        await tapReminder();
        await tester.pumpAndSettle();
        api.error = offline;
        await answerAfterClosing(
          tester,
          api,
          skip(),
          close: () => closeSheet(tester),
          ms: ms,
        );
        expect(find.byType(ModuleShell), findsOneWidget);
        expect(find.byType(SnackBar), findsOneWidget);
        expect(find.text('offline'), findsOneWidget);
        expect(
          inCard('Blutdruck messen', find.textContaining('Termin um 08:00')),
          findsOneWidget,
        );
      });
    }
  });

  group('the answer to the form of a routine after it was closed', () {
    final save = find.widgetWithText(FilledButton, 'Speichern');
    final name = find.byKey(const ValueKey('routine-name'));

    Future<void> saveAndGoBack(
      WidgetTester tester,
      int ms, {
      void Function()? before,
    }) async {
      await tester.ensureVisible(save);
      await tester.pumpAndSettle();
      await answerAfterClosing(
        tester,
        api,
        save,
        close: () => tester.tap(find.byTooltip('Zurück')),
        ms: ms,
        before: before,
      );
      expect(find.byType(RoutineFormScreen), findsNothing);
    }

    for (final ms in delays) {
      testWidgets('$ms ms, a new routine: the list shows it, its reminders '
          'are planned', (tester) async {
        await open(tester, tab: 'Routinen');
        await tapAndSettle(tester, find.byType(FloatingActionButton));
        await tester.enterText(name, 'Spazieren');
        await saveAndGoBack(tester, ms);
        expect(find.byType(ModuleShell), findsOneWidget);
        expect(find.text('„Spazieren“ angelegt.'), findsOneWidget);
        await tester.scrollUntilVisible(
          find.text('Spazieren'),
          200,
          scrollable: find
              .descendant(
                of: find.byType(RoutinesScreen),
                matching: find.byType(Scrollable),
              )
              .first,
        );
        expect({
          for (final r in reminders.planned) r.title,
        }, contains('Spazieren'));
      });

      testWidgets('$ms ms, a changed routine: the detail shows it', (
        tester,
      ) async {
        await open(tester, tab: 'Routinen');
        await tapAndSettle(tester, find.text('Blutdruck messen'));
        await tapAndSettle(tester, find.text('Bearbeiten'));
        await tester.enterText(name, 'Blutdruck');
        await saveAndGoBack(tester, ms);
        expect(find.byType(RoutineDetailScreen), findsOneWidget);
        expect(find.text('Änderungen gespeichert.'), findsOneWidget);
        expect(find.text('Blutdruck'), findsOneWidget);
        expect({
          for (final r in reminders.planned) r.title,
        }, contains('Blutdruck'));
      });

      testWidgets('$ms ms, an error: its message on the page below', (
        tester,
      ) async {
        await open(tester, tab: 'Routinen');
        await tapAndSettle(tester, find.byType(FloatingActionButton));
        await tester.enterText(name, 'Spazieren');
        await saveAndGoBack(tester, ms, before: () => api.error = offline);
        expect(find.byType(ModuleShell), findsOneWidget);
        expect(find.text('offline'), findsOneWidget);
        expect(find.text('Spazieren'), findsNothing);
      });
    }

    testWidgets('the detail is closed too: the list shows the change', (
      tester,
    ) async {
      await open(tester, tab: 'Routinen');
      await tapAndSettle(tester, find.text('Blutdruck messen'));
      await tapAndSettle(tester, find.text('Bearbeiten'));
      await tester.enterText(name, 'Blutdruck');
      await tester.ensureVisible(save);
      await tester.pumpAndSettle();
      await answerAfterClosing(
        tester,
        api,
        save,
        close: () async {
          await tapBack(tester);
          await tapBack(tester);
        },
        ms: 0,
      );
      expect(find.byType(RoutineDetailScreen), findsNothing);
      expect(find.text('Änderungen gespeichert.'), findsOneWidget);
      expect(find.text('Blutdruck'), findsOneWidget);
    });

    testWidgets('the module is closed too: the reminders are planned', (
      tester,
    ) async {
      await open(tester, tab: 'Routinen');
      await tapAndSettle(tester, find.byType(FloatingActionButton));
      await tester.enterText(name, 'Spazieren');
      await tester.ensureVisible(save);
      await tester.pumpAndSettle();
      await answerAfterClosing(
        tester,
        api,
        save,
        close: () async {
          await tapBack(tester);
          await tapAndSettle(tester, find.text('Übersicht'));
        },
        ms: 0,
      );
      expect(find.byType(ModulesScreen), findsOneWidget);
      expect({
        for (final r in reminders.planned) r.title,
      }, contains('Spazieren'));
    });

    testWidgets('the first routine: the question about reminders comes', (
      tester,
    ) async {
      api = LateMock();
      for (final routine in await api.listRoutines(module: 'health')) {
        await api.deleteRoutine(routine.id);
      }
      useLargeScreen(tester);
      await tester.pumpWidget(
        testApp(
          api,
          reminders: FakeReminders(permissionAnswer: ReminderPermission.denied),
        ),
      );
      await tester.pumpAndSettle();
      await openHealth(tester);
      await tapAndSettle(tester, navItem('Routinen'));
      await tapAndSettle(tester, find.byType(FloatingActionButton));
      await tester.enterText(name, 'Spazieren');
      await saveAndGoBack(tester, 200);
      expect(find.text(de.routinesPermissionTitle), findsOneWidget);
    });
  });

  group('the answer in the settings after the page was closed', () {
    Future<void> openSettings(WidgetTester tester) async {
      await open(tester);
      await tapAndSettle(tester, find.text('Übersicht'));
      await tapAndSettle(tester, find.byKey(const ValueKey('settings-button')));
    }

    /// The settings are there and lead back to „Bereiche“.
    Future<void> expectSettings(WidgetTester tester) async {
      expect(find.byType(SettingsScreen), findsOneWidget);
      await tapAndSettle(tester, find.text('Hinweis zum Datenschutz'));
      await tapBack(tester);
      expect(find.byType(SettingsScreen), findsOneWidget);
      await tapBack(tester);
      expect(find.byType(ModulesScreen), findsOneWidget);
    }

    for (final ms in delays) {
      testWidgets('$ms ms, the name', (tester) async {
        await openSettings(tester);
        await tapAndSettle(tester, find.text('Anzeigename ändern'));
        await tester.enterText(find.byType(TextField), 'Erika');
        await answerAfterClosing(
          tester,
          api,
          find.widgetWithText(FilledButton, 'Speichern'),
          close: () => tester.tapAt(const Offset(20, 20)),
          ms: ms,
        );
        expect(find.byType(AlertDialog), findsNothing);
        expect(find.text('Angemeldet als Erika (admin)'), findsOneWidget);
        await expectSettings(tester);
      });

      testWidgets('$ms ms, the password', (tester) async {
        await openSettings(tester);
        await tapAndSettle(tester, find.text('Passwort ändern'));
        for (final (label, text) in [
          ('Bisheriges Passwort', MockApiClient.mockAdminPassword),
          ('Neues Passwort', 'Sonnenblume am Berg'),
          ('Neues Passwort wiederholen', 'Sonnenblume am Berg'),
        ]) {
          await tester.enterText(find.widgetWithText(TextField, label), text);
        }
        await answerAfterClosing(
          tester,
          api,
          find.widgetWithText(FilledButton, 'Passwort speichern'),
          close: () => tester.tap(find.byTooltip('Zurück')),
          ms: ms,
        );
        expect(find.byType(ChangePasswordScreen), findsNothing);
        expect(find.text(de.passwordChanged), findsOneWidget);
        await expectSettings(tester);
      });
    }
  });
}

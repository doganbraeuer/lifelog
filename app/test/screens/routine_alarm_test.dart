// The alarm („Wecker“) of a routine on the screens: the switch in the form
// with what it needs from the phone, and the „Probealarm“. How it rings is
// in test/reminders/alarm_rings_test.dart.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifelog/api/api_exception.dart';
import 'package:lifelog/api/mock_api_client.dart';
import 'package:lifelog/model/routine.dart';
import 'package:lifelog/platform/reminders.dart';
import 'package:lifelog/reminders/reminder_plan.dart';
import 'package:lifelog/screens/routines_screen.dart';

import '../helpers.dart';
import '../l10n/routine_language_test.dart' show createRoutine;
import 'frame_overflow_test.dart' show scrollToEnd, useSmallPhone;
import 'routines_screen_test.dart' show inCard, navItem;

/// A server from before the field: it refuses what it does not know.
class _OldServer extends MockApiClient {
  _OldServer()
    : super(withSampleData: false, delay: Duration.zero, clock: () => mockNow) {
    useToken(signInForTest('admin'));
  }

  @override
  Future<Routine> createRoutine(NewRoutine routine) {
    if (routine.toJson().containsKey('alarm')) {
      throw const ApiException(
        code: ErrorCode.invalidRequest,
        message: 'Unbekanntes Feld: alarm.',
        httpStatus: 400,
        details: {'field': 'alarm', 'reason': 'unknown_field'},
      );
    }
    return super.createRoutine(routine);
  }
}

void main() {
  late FakeReminders reminders;
  late MockApiClient mock;

  setUp(() {
    reminders = FakeReminders();
    mock = fastMock(withSampleData: false);
  });

  final alarmSwitch = find.byKey(const ValueKey('routine-alarm'));
  bool isOn(WidgetTester tester) =>
      tester.widget<SwitchListTile>(alarmSwitch).value;

  Future<void> openList(WidgetTester tester, {String language = 'de'}) async {
    await tester.pumpWidget(
      testApp(
        mock,
        reminders: reminders,
        displaySettingsStore: MemoryDisplaySettingsStore(
          jsonEncode({'language': language}),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text(language == 'de' ? 'Gesundheit' : 'Health'));
    await tester.pumpAndSettle();
    await tester.tap(navItem(language == 'de' ? 'Routinen' : 'Routines'));
    await tester.pumpAndSettle();
  }

  Future<void> openForm(WidgetTester tester, {String language = 'de'}) async {
    await openList(tester, language: language);
    await tester.tap(find.byType(FloatingActionButton));
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Future<void> name(WidgetTester tester, String name) =>
      tester.enterText(find.byKey(const ValueKey('routine-name')), name);

  group('the form', () {
    testWidgets('off by default; without it everything is as before', (
      tester,
    ) async {
      useLargeScreen(tester);
      await openForm(tester);
      expect(isOn(tester), isFalse);
      expect(
        find.text(
          'Klingelt zum Termin bis zu 1 Minute, auch wenn das Handy stumm '
          'ist. Ohne Antwort noch einmal nach 10 und 20 Minuten.',
        ),
        findsOneWidget,
      );
      expect(find.text('Probealarm'), findsNothing);
      expect(find.textContaining('Nicht stören'), findsNothing);
      await name(tester, 'Vitamin D');
      await tap(tester, find.text('Speichern'));
      final routine = (await mock.listRoutines(module: 'health')).single;
      expect(routine.alarm, isFalse);
      expect(
        {for (final r in reminders.planned) r.kind},
        {ReminderKind.normal},
      );
    });

    testWidgets('switched on, and the phone may ring: nothing is asked, the '
        'rings are planned', (tester) async {
      useLargeScreen(tester);
      await openForm(tester);
      await tap(tester, alarmSwitch);
      expect(isOn(tester), isTrue);
      expect(find.byType(AlertDialog), findsNothing);
      expect((reminders.requests, reminders.alarmRequests), (0, 0));
      expect(
        find.text(
          'Bei „Nicht stören“ klingelt er nur, wenn dort Wecker erlaubt sind.',
        ),
        findsOneWidget,
      );
      expect(
        find.text(
          'Klingelt der Probealarm nicht, erlaube Lifelog in den '
          'Akku-Einstellungen des Handys die Aktivität im Hintergrund.',
        ),
        findsOneWidget,
      );
      expect(find.textContaining('darf nicht klingeln'), findsNothing);
      await name(tester, 'Vitamin D');
      await tap(tester, find.text('Speichern'));
      final routine = (await mock.listRoutines(module: 'health')).single;
      expect(routine.alarm, isTrue);
      expect(
        {for (final r in reminders.planned) r.kind},
        {ReminderKind.ring, ReminderKind.silent},
      );
    });

    testWidgets('switched on without any permission: first notifications, '
        'then why, then the system page', (tester) async {
      useLargeScreen(tester);
      reminders
        ..permissionAnswer = ReminderPermission.denied
        ..requestAnswer = ReminderPermission.granted
        ..alarmAnswer = AlarmState.notAllowed
        ..alarmRequestAnswer = AlarmState.ready;
      await openForm(tester);
      await tap(tester, alarmSwitch);
      expect(reminders.requests, 1);
      expect(
        find.text(
          'Damit der Wecker pünktlich klingelt, erlaube Lifelog auf der '
          'nächsten Seite, Wecker zu stellen.',
        ),
        findsOneWidget,
      );
      expect(reminders.alarmRequests, 0, reason: 'only after „Weiter“');
      await tester.tap(find.text('Weiter'));
      await tester.pumpAndSettle();
      expect(reminders.alarmRequests, 1);
      expect(find.textContaining('darf nicht klingeln'), findsNothing);
      expect(isOn(tester), isTrue);
    });

    testWidgets('„Später“ leaves it on, with a notice; its button opens the '
        'page', (tester) async {
      useLargeScreen(tester);
      reminders
        ..alarmAnswer = AlarmState.notAllowed
        ..alarmRequestAnswer = AlarmState.ready;
      await openForm(tester);
      await tap(tester, alarmSwitch);
      await tester.tap(find.text('Später'));
      await tester.pumpAndSettle();
      expect(isOn(tester), isTrue);
      expect(reminders.alarmRequests, 0);
      expect(
        find.text(
          'Der Wecker darf nicht klingeln. Stattdessen kommt eine normale '
          'Erinnerung, oft etwas später.',
        ),
        findsOneWidget,
      );
      await tap(tester, find.text('Erlauben'));
      expect(reminders.alarmRequests, 1);
      expect(find.textContaining('darf nicht klingeln'), findsNothing);
    });

    testWidgets('saved without the permission: the alarm is stored, normal '
        'reminders are planned', (tester) async {
      useLargeScreen(tester);
      reminders.alarmAnswer = AlarmState.notAllowed;
      await openForm(tester);
      await tap(tester, alarmSwitch);
      await tester.tap(find.text('Später'));
      await tester.pumpAndSettle();
      await name(tester, 'Vitamin D');
      await tap(tester, find.text('Speichern'));
      expect((await mock.listRoutines(module: 'health')).single.alarm, isTrue);
      expect(
        {for (final r in reminders.planned) r.kind},
        {ReminderKind.normal},
      );
    });

    testWidgets('notifications refused: the notice for them, no question '
        'about alarms', (tester) async {
      useLargeScreen(tester);
      reminders
        ..permissionAnswer = ReminderPermission.denied
        ..alarmAnswer = AlarmState.notAllowed;
      await openForm(tester);
      await tap(tester, alarmSwitch);
      expect(reminders.requests, 1);
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.textContaining('Erinnerungen sind ausgeschaltet'), findsOne);
      expect(find.textContaining('darf nicht klingeln'), findsNothing);
      await tap(tester, find.text('Einschalten'));
      expect((reminders.requests, reminders.settingsOpened), (2, 1));
    });

    testWidgets('the first routine, notifications refused at the switch: '
        'saving does not ask for them again', (tester) async {
      useLargeScreen(tester);
      reminders.permissionAnswer = ReminderPermission.denied;
      await openForm(tester);
      await tap(tester, alarmSwitch);
      expect(reminders.requests, 1);
      await name(tester, 'Vitamin D');
      await tap(tester, find.text('Speichern'));
      expect((await mock.listRoutines(module: 'health')).single.alarm, isTrue);
      expect(find.byType(AlertDialog), findsNothing);
      expect(reminders.requests, 1);
    });

    testWidgets('the alarm is turned off in the phone\'s settings', (
      tester,
    ) async {
      useLargeScreen(tester);
      reminders.alarmAnswer = AlarmState.channelOff;
      await openForm(tester);
      await tap(tester, alarmSwitch);
      expect(find.byType(AlertDialog), findsNothing);
      expect(
        find.text(
          'Der Wecker ist in den Einstellungen des Handys ausgeschaltet. '
          'Stattdessen kommt eine normale Erinnerung.',
        ),
        findsOneWidget,
      );
      await tap(tester, find.text('Einstellungen öffnen'));
      expect(reminders.settingsOpened, 1);
      await tap(tester, find.text('Probealarm'));
      expect(reminders.alarmTests, 0, reason: 'it could not ring');
    });

    testWidgets('„Probealarm“ rings, and says when', (tester) async {
      useLargeScreen(tester);
      await openForm(tester);
      await tap(tester, alarmSwitch);
      await tap(tester, find.text('Probealarm'));
      expect(reminders.alarmTests, 1);
      expect(
        find.text(
          'Der Probealarm klingelt in etwa 10 Sekunden. Du kannst das Handy '
          'jetzt sperren.',
        ),
        findsOneWidget,
      );
      expect(await mock.listRoutines(module: 'health'), isEmpty);
    });

    testWidgets('„Probealarm“ asks for the permission first', (tester) async {
      useLargeScreen(tester);
      reminders.alarmAnswer = AlarmState.notAllowed;
      await openForm(tester);
      await tap(tester, alarmSwitch);
      await tester.tap(find.text('Später'));
      await tester.pumpAndSettle();
      await tap(tester, find.text('Probealarm'));
      await tester.tap(find.text('Weiter'));
      await tester.pumpAndSettle();
      expect(reminders.alarmRequests, 1);
      expect(reminders.alarmTests, 0, reason: 'still not allowed');

      reminders.alarmRequestAnswer = AlarmState.ready;
      await tap(tester, find.text('Probealarm'));
      await tester.tap(find.text('Weiter'));
      await tester.pumpAndSettle();
      expect(reminders.alarmTests, 1);
    });

    testWidgets('a server from before the alarm: its error stands at the '
        'switch', (tester) async {
      useLargeScreen(tester);
      mock = _OldServer();
      await openForm(tester);
      await name(tester, 'Vitamin D');
      await tap(tester, alarmSwitch);
      await tap(tester, find.text('Speichern'));
      final error = find.text('Unbekanntes Feld: alarm.');
      expect(error, findsOneWidget);
      expect(
        tester.getTopLeft(error).dy,
        inExclusiveRange(
          tester.getTopLeft(alarmSwitch).dy,
          tester.getTopLeft(find.text('Zeitraum')).dy,
        ),
      );
      await tap(tester, alarmSwitch);
      expect(error, findsNothing);
      await tap(tester, find.text('Speichern'));
      expect(await mock.listRoutines(module: 'health'), hasLength(1));
    });

    testWidgets('editing: starts with the routine\'s alarm, and turns only '
        'that off', (tester) async {
      useLargeScreen(tester);
      final routine = await mock.createRoutineFromJson({
        'name': 'Vitamin D',
        'schedule': {
          'frequency': 'daily',
          'interval': 1,
          'times': ['08:00'],
        },
        'startDate': '2026-11-04',
        'alarm': true,
      });
      await openList(tester);
      await tap(tester, find.text('Vitamin D'));
      await tap(tester, find.text('Bearbeiten'));
      expect(isOn(tester), isTrue);
      await tap(tester, alarmSwitch);
      expect(find.text('Probealarm'), findsNothing);
      await tap(tester, find.text('Speichern'));
      final saved = await mock.getRoutine(routine.id);
      expect(saved.alarm, isFalse);
      expect(saved.schedule, routine.schedule);
    });

    testWidgets('the iPhone has no switch, and editing keeps the alarm', (
      tester,
    ) async {
      useLargeScreen(tester);
      final routine = await mock.createRoutineFromJson({
        'name': 'Vitamin D',
        'schedule': {
          'frequency': 'daily',
          'interval': 1,
          'times': ['08:00'],
        },
        'startDate': '2026-11-04',
        'alarm': true,
      });
      await openList(tester);
      await tap(tester, find.text('Vitamin D'));
      await tap(tester, find.text('Bearbeiten'));
      expect(alarmSwitch, findsNothing);
      expect(find.text('Probealarm'), findsNothing);
      await name(tester, 'Vitamin D3');
      await tap(tester, find.text('Speichern'));
      final saved = await mock.getRoutine(routine.id);
      expect((saved.name, saved.alarm), ('Vitamin D3', true));
      expect(
        {for (final r in reminders.planned) r.kind},
        {ReminderKind.normal},
      );
    }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

    testWidgets('for the screen reader: one switch with its explanation', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      useLargeScreen(tester);
      await openForm(tester);
      expect(
        tester.getSemantics(alarmSwitch),
        isSemantics(
          label:
              'Wecker\nKlingelt zum Termin bis zu 1 Minute, auch wenn das '
              'Handy stumm ist. Ohne Antwort noch einmal nach 10 und 20 '
              'Minuten.',
          hasToggledState: true,
          isToggled: false,
          hasTapAction: true,
        ),
      );
      semantics.dispose();
    });

    for (final language in ['de', 'en']) {
      for (final state in [AlarmState.notAllowed, AlarmState.channelOff]) {
        testWidgets('$language, ${state.name}, a narrow phone with the '
            'largest text: no overflow', (tester) async {
          useSmallPhone(tester, 2, width: 320);
          reminders.alarmAnswer = state;
          await openForm(tester, language: language);
          final l = language == 'de' ? de : en;
          await tester.scrollUntilVisible(
            alarmSwitch,
            200,
            scrollable: find.byType(Scrollable).first,
          );
          await tap(tester, alarmSwitch);
          if (state == AlarmState.notAllowed) {
            expect(find.text(l.alarmPermissionText), findsOneWidget);
            expect(tester.takeException(), isNull);
            await tester.tap(find.text(l.commonLater));
            await tester.pumpAndSettle();
          }
          expect(tester.takeException(), isNull);
          await scrollToEnd(tester);
          expect(tester.takeException(), isNull);
        });
      }
    }
  });

  group('list and detail:', () {
    const alarm = {'alarm': true};
    const notToday = {'startDate': '2026-11-20'};
    const ended = {'startDate': '2026-10-01', 'endDate': '2026-10-10'};
    final notice = find.byKey(const ValueKey('alarm-off'));

    testWidgets('a routine with an alarm has the icon beside its name', (
      tester,
    ) async {
      useLargeScreen(tester);
      await createRoutine(mock, 'Vitamin D', alarm);
      await createRoutine(mock, 'Wasser');
      await createRoutine(mock, 'Tee', {...notToday, ...alarm});
      await createRoutine(mock, 'Kaffee', notToday);
      await openList(tester);
      final semantics = tester.ensureSemantics();
      await tester.pump();
      for (final name in ['Vitamin D', 'Tee']) {
        final text = tester.getRect(find.text(name));
        final mark = tester.getRect(inCard(name, find.byIcon(Icons.alarm)));
        expect(mark.left - text.right, inInclusiveRange(0, 12), reason: name);
        expect(mark.center.dy, closeTo(text.center.dy, 2), reason: name);
      }
      expect(inCard('Wasser', find.byIcon(Icons.alarm)), findsNothing);
      expect(inCard('Kaffee', find.byIcon(Icons.alarm)), findsNothing);
      // The screen reader reads it with the card.
      expect(find.bySemanticsLabel(RegExp('Mit Wecker')), findsNWidgets(2));
      semantics.dispose();
      expect(notice, findsNothing);
    });

    testWidgets('the alarm may not ring: one notice, whose button opens the '
        'page of the phone', (tester) async {
      useLargeScreen(tester);
      reminders
        ..alarmAnswer = AlarmState.notAllowed
        ..alarmRequestAnswer = AlarmState.ready;
      await createRoutine(mock, 'Vitamin D', alarm);
      await createRoutine(mock, 'Tee', alarm);
      await openList(tester);
      expect(notice, findsOneWidget);
      expect(find.text(de.alarmNotAllowed), findsOneWidget);
      await tester.tap(find.text('Erlauben'));
      await tester.pumpAndSettle();
      expect(reminders.alarmRequests, 1);
      expect(notice, findsNothing);
      expect({
        for (final r in reminders.planned) r.kind,
      }, contains(ReminderKind.ring));
    });

    testWidgets('the alarm is turned off in the settings: the notice opens '
        'them', (tester) async {
      useLargeScreen(tester);
      reminders.alarmAnswer = AlarmState.channelOff;
      await createRoutine(mock, 'Vitamin D', alarm);
      await openList(tester);
      expect(find.text(de.alarmChannelOff), findsOneWidget);
      await tester.tap(find.text('Einstellungen öffnen'));
      await tester.pumpAndSettle();
      expect(reminders.settingsOpened, 1);
    });

    testWidgets('the button of the notice stands out from its card', (
      tester,
    ) async {
      useLargeScreen(tester);
      reminders.alarmAnswer = AlarmState.notAllowed;
      await createRoutine(mock, 'Vitamin D', alarm);
      await openList(tester);
      final button = find.descendant(
        of: notice,
        matching: find.byType(FilledButton),
      );
      final material = tester.widget<Material>(
        find.descendant(of: button, matching: find.byType(Material)).first,
      );
      final card = tester.widget<Card>(
        find.descendant(of: notice, matching: find.byType(Card)),
      );
      expect(material.color, isNot(card.color));
    });

    testWidgets('no notice about the alarm without a routine that has one', (
      tester,
    ) async {
      useLargeScreen(tester);
      reminders.alarmAnswer = AlarmState.notAllowed;
      await createRoutine(mock, 'Vitamin D');
      await createRoutine(mock, 'Tee', {...ended, ...alarm});
      await openList(tester);
      expect(notice, findsNothing);
    });

    testWidgets('all reminders off: only the notice about them', (
      tester,
    ) async {
      useLargeScreen(tester);
      reminders
        ..permissionAnswer = ReminderPermission.denied
        ..alarmAnswer = AlarmState.notAllowed;
      await createRoutine(mock, 'Vitamin D', alarm);
      await openList(tester);
      expect(find.byKey(const ValueKey('reminders-off')), findsOneWidget);
      expect(notice, findsNothing);
    });

    testWidgets('the detail says that the alarm is on', (tester) async {
      useLargeScreen(tester);
      await createRoutine(mock, 'Vitamin D', alarm);
      await createRoutine(mock, 'Wasser');
      await openList(tester);
      await tap(tester, find.text('Vitamin D'));
      expect(find.text('Wecker: an'), findsOneWidget);
      await tester.tap(find.byTooltip('Zurück'));
      await tester.pumpAndSettle();
      await tap(tester, find.text('Wasser'));
      expect(find.textContaining('Wecker'), findsNothing);
    });

    testWidgets('the iPhone shows nothing of it', (tester) async {
      useLargeScreen(tester);
      reminders.alarmAnswer = AlarmState.notAllowed;
      await createRoutine(mock, 'Vitamin D', alarm);
      await openList(tester);
      expect(inCard('Vitamin D', find.byIcon(Icons.alarm)), findsNothing);
      expect(notice, findsNothing);
      await tap(tester, find.text('Vitamin D'));
      expect(find.text('Bearbeiten'), findsOneWidget);
      expect(find.text('Wecker: an'), findsNothing);
    }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

    for (final language in ['de', 'en']) {
      testWidgets('$language, a narrow phone with the largest text: the icon '
          'stays beside a long name, nothing overflows', (tester) async {
        useSmallPhone(tester, 2, width: 320);
        reminders.alarmAnswer = AlarmState.notAllowed;
        const long = 'Blutdruck messen und in das Heft schreiben';
        await createRoutine(mock, long, alarm);
        await openList(tester, language: language);
        final l = language == 'de' ? de : en;
        expect(find.text(l.alarmNotAllowed), findsOneWidget);
        await tester.scrollUntilVisible(
          find.text(long),
          200,
          scrollable: find
              .descendant(
                of: find.byType(RoutinesScreen),
                matching: find.byType(Scrollable),
              )
              .first,
        );
        final text = tester.getRect(find.text(long));
        final mark = tester.getRect(inCard(long, find.byIcon(Icons.alarm)));
        expect(text.height, greaterThan(100), reason: 'wrapped');
        expect(mark.left, greaterThanOrEqualTo(text.right));
        expect(mark.center.dy, inInclusiveRange(text.top, text.bottom));
        await scrollToEnd(tester);
        expect(tester.takeException(), isNull);
      });
    }
  });
}

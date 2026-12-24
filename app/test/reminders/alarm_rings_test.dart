// A routine with an alarm („Wecker“, docs/API.md 3.16, "Reminders in the
// app") from the plan to the answer: three rings of a minute, always exactly
// one reminder to answer, and nothing lost if the phone may not ring. With
// the real `PluginReminders`; test/android_notifications.dart plays Android.
import 'dart:ui';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifelog/api/mock_api_client.dart';
import 'package:lifelog/model/plain_date.dart';
import 'package:lifelog/model/routine.dart';
import 'package:lifelog/platform/reminders.dart';
import 'package:lifelog/reminders/reminder_action.dart';
import 'package:lifelog/reminders/reminder_plan.dart';
import 'package:lifelog/reminders/replan_reminders.dart';
import 'package:lifelog/session/session_store.dart';

import '../android_notifications.dart';
import '../helpers.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  /// Wednesday 2090-11-22, 07:00 in Vienna.
  final start = DateTime.utc(2090, 11, 22, 6);

  /// 08:00 in Vienna on that day, and [minutes] later.
  DateTime eight([int minutes = 0, int seconds = 0]) =>
      DateTime.utc(2090, 11, 22, 7, minutes, seconds);

  late DateTime now;
  late MockApiClient mock;
  late FakeSessionStore store;
  late AndroidNotifications android;
  late PluginReminders reminders;
  var known = <int, String>{};
  var language = const Locale('de');

  PluginReminders create(l10n) =>
      PluginReminders(texts: () => l10n, backgroundButtons: (_) {});

  setUp(() {
    now = start;
    known = {};
    language = const Locale('de');
    mock = fastMock(withSampleData: false, clock: () => now);
    store = FakeSessionStore(
      StoredSession(token: mock.signInForTest('admin'), expiresAt: farFuture),
    );
    mock.useToken(store.session!.token);
    android = AndroidNotifications();
    reminders = create(de);
    android.inBackground = (response) async {
      final tap = ReminderTap.fromPayload(
        response.payload,
        actionId: response.actionId,
        notificationId: response.id,
      )!;
      if (response.actionId == null) {
        return ringEnded(
          tap,
          createReminders: create,
          displayStore: MemoryDisplaySettingsStore(),
          deviceLocales: [language],
        );
      }
      if (response.actionId == reminderActionSnooze) {
        return snoozeInBackground(
          tap,
          createReminders: create,
          now: now,
          displayStore: MemoryDisplaySettingsStore(),
          deviceLocales: [language],
        );
      }
      await logFromReminderButton(
        tap,
        store: store,
        createApi: () => mock,
        reminders: create(de),
        l10n: de,
        modules: const ['health'],
        now: now,
        isIOS: false,
      );
      mock.useToken(store.session?.token);
    };
  });

  Future<Routine> routine({
    List<String> times = const ['08:00'],
    String name = 'Vitamin D',
    bool alarm = true,
    PlainDate? endDate,
  }) => mock.createRoutine(
    NewRoutine(
      module: 'health',
      name: name,
      amount: 2,
      unit: 'Stück',
      schedule: RoutineSchedule.daily(interval: 1, times: times),
      startDate: PlainDate(2090, 11, 20),
      endDate: endDate ?? PlainDate(2090, 11, 22),
      alarm: alarm,
    ),
  );

  Future<void> replan({bool isIOS = false}) async =>
      known = (await replanReminders(
        api: mock,
        modules: const ['health'],
        reminders: reminders,
        l10n: de,
        now: now,
        isIOS: isIOS,
        lastKnown: known,
      ))!;

  Future<void> passTo(DateTime time) async {
    await android.passTo(now = time);
  }

  List<int> idsOf(Routine routine, [DateTime? dueAt]) =>
      reminderIdsOf(occurrenceKey(routine.id, dueAt ?? eight()));

  Future<List<RoutineLog>> logs(Routine routine) =>
      mock.listRoutineLogs(routine.id);

  const text =
      'Vitamin D | 08:00 · 2 Stück – erledigt? | Ja | Nein | In 10 Minuten';

  test(
    'without an answer: three rings, then one silent reminder stays',
    () async {
      final vitamin = await routine();
      await replan();
      expect(android.pending, idsOf(vitamin).toSet());

      await passTo(eight(1).subtract(const Duration(milliseconds: 1)));
      expect(android.ringing, isTrue);
      expect(android.shownTexts, [text]);
      await passTo(eight(1));
      expect(android.ringing, isFalse, reason: 'after a minute');
      expect(android.shownTexts, [text], reason: 'the silent one');
      await passTo(eight(10));
      expect(android.ringing, isTrue);
      await passTo(DateTime.utc(2090, 11, 22, 20));
      expect(android.history, [
        (eight(), 'ring'),
        (eight(1), 'silent'),
        (eight(10), 'ring'),
        (eight(11), 'silent'),
        (eight(20), 'ring'),
        (eight(21), 'silent'),
        (eight(22), 'silent'), // the planned one, in the same place
      ]);
      expect(android.mostShown, 1);
      expect(android.shownTexts, [text]);
      expect(android.pending, isEmpty);
      expect(await logs(vitamin), isEmpty);
    },
  );

  test('the silent reminder comes in the app\'s language', () async {
    await routine();
    await replan();
    language = const Locale('en');
    await passTo(eight(1));
    expect(android.shownTexts.single, endsWith('| Yes | No | In 10 minutes'));
  });

  group('„Ja“', () {
    for (final (title, minutes) in [
      ('on the first ring', 0),
      ('on the silent reminder after it', 5),
      ('on the third ring', 20),
      ('on the silent reminder at the end', 60),
    ]) {
      test('$title: logged, nothing rings or stays', () async {
        final vitamin = await routine();
        await replan();
        await passTo(eight(minutes, 5));
        await android.tapButton(android.shown.single, reminderActionDone);
        expect(android.shown, isEmpty);
        expect(android.pending, isEmpty);
        expect((await logs(vitamin)).single.dueAt, eight());
        final before = android.history.length;
        await passTo(DateTime.utc(2090, 11, 22, 20));
        expect(android.history, hasLength(before));
      });

      test('$title, without network: quiet, one silent reminder stays until '
          'it works', () async {
        final vitamin = await routine();
        await replan();
        await passTo(eight(minutes, 5));
        mock.simulateError = true;
        await android.tapButton(android.shown.single, reminderActionDone);
        expect(android.ringing, isFalse);
        expect(android.shownTexts, [text]);
        await passTo(DateTime.utc(2090, 11, 22, 20));
        expect(
          android.history.where(
            (h) => h.$2 == 'ring' && h.$1.isAfter(eight(minutes)),
          ),
          isEmpty,
        );
        expect(android.shownTexts, [text]);
        mock.simulateError = false;
        expect(await logs(vitamin), isEmpty, reason: 'still open');

        await android.tapButton(android.shown.single, reminderActionDone);
        expect(android.shown, isEmpty);
        expect((await logs(vitamin)).single.dueAt, eight());
      });
    }

    test('without a login: quiet, the silent reminder stays', () async {
      final vitamin = await routine();
      await replan();
      await passTo(eight(0, 5));
      final session = store.session;
      store.session = null;
      await android.tapButton(android.shown.single, reminderActionDone);
      expect(android.ringing, isFalse);
      expect(android.shownTexts, [text]);
      store.session = session;
      mock.useToken(session!.token);
      expect(await logs(vitamin), isEmpty);
    });

    test('done on another phone meanwhile (409): nothing stays', () async {
      final vitamin = await routine();
      await replan();
      await passTo(eight(0, 5));
      await mock.addRoutineLog(
        vitamin.id,
        NewRoutineLog(
          status: LogStatus.done,
          source: LogSource.manual,
          dueAt: eight(),
        ),
      );
      await android.tapButton(android.shown.single, reminderActionDone);
      expect(android.shown, isEmpty);
      expect(android.pending, isEmpty);
    });
  });

  test(
    'swiped away while it rings: the silent one stays, it rings again',
    () async {
      await routine();
      await replan();
      await passTo(eight(0, 5));
      await android.swipe(android.shown.single);
      expect(android.ringing, isFalse);
      expect(android.shownTexts, [text]);
      // The silent one can be swiped away too; the next ring still comes.
      await android.swipe(android.shown.single);
      expect(android.shown, isEmpty);
      await passTo(eight(10));
      expect(android.ringing, isTrue);
    },
  );

  group('„In 10 Minuten“', () {
    Future<void> snooze() =>
        android.tapButton(android.shown.single, reminderActionSnooze);

    for (final (title, minutes) in [
      ('on the first ring', 0),
      ('on the silent reminder after it', 5),
      ('on the third ring', 20),
      ('on the silent reminder at the end', 60),
    ]) {
      test('$title: quiet for 10 minutes, then it starts again', () async {
        final vitamin = await routine();
        await replan();
        final from = eight(minutes, 5);
        await passTo(from);
        final before = android.history.length;
        // Neither the network nor a login is needed.
        mock.simulateError = true;
        final session = store.session;
        store.session = null;
        await snooze();
        expect(android.shown, isEmpty);
        expect(android.pending, idsOf(vitamin).toSet());
        await passTo(DateTime.utc(2090, 11, 22, 20));
        expect(
          [
            for (final (at, what) in android.history.skip(before))
              (at.difference(from), what),
          ],
          [
            (const Duration(minutes: 10), 'ring'),
            (const Duration(minutes: 11), 'silent'),
            (const Duration(minutes: 20), 'ring'),
            (const Duration(minutes: 21), 'silent'),
            (const Duration(minutes: 30), 'ring'),
            (const Duration(minutes: 31), 'silent'),
            (const Duration(minutes: 32), 'silent'),
          ],
        );
        expect(android.shownTexts, [text]);
        expect(android.mostShown, 1);

        // Still open, and an answer counts for 08:00.
        mock.simulateError = false;
        store.session = session;
        mock.useToken(session!.token);
        expect(await logs(vitamin), isEmpty);
        await android.tapButton(android.shown.single, reminderActionDone);
        expect((await logs(vitamin)).single.dueAt, eight());
        expect(android.shown, isEmpty);
      });
    }

    test('a new plan meanwhile changes nothing; an answer in the app ends '
        'it', () async {
      final vitamin = await routine();
      await replan();
      await passTo(eight(0, 5));
      await snooze();
      await passTo(eight(3));
      final calls = android.calls.length;
      await replan();
      expect(android.pending, idsOf(vitamin).toSet());
      expect([
        for (final call in android.calls.skip(calls)) call.method,
      ], isNot(contains('cancel')));
      await mock.addRoutineLog(
        vitamin.id,
        NewRoutineLog(
          status: LogStatus.done,
          source: LogSource.manual,
          dueAt: eight(),
        ),
      );
      await replan();
      expect(android.pending, isEmpty);
      expect(android.shown, isEmpty);
    });

    test('no ring once the next occurrence rings', () async {
      await routine(times: ['08:00', '08:25']);
      await replan();
      await passTo(eight(0, 5));
      await snooze();
      await passTo(eight(24));
      expect(
        [
          for (final (at, what) in android.history)
            if (what == 'ring') at,
        ],
        [eight(), eight(10, 5), eight(20, 5)],
      );
      await passTo(eight(34));
      expect(android.history.last, (eight(32, 5), 'silent'));
      expect(android.history.where((h) => h.$1 == eight(30, 5)), isEmpty);
      expect(android.shownTexts.toSet(), {
        text,
        text.replaceFirst('08:00', '08:25'),
      }, reason: 'one of each occurrence');
    });

    test('the next occurrence rings before: the silent one stays', () async {
      await routine(times: ['08:00', '08:08']);
      await replan();
      await passTo(eight(0, 5));
      await snooze();
      expect(android.ringing, isFalse);
      expect(android.shownTexts, [text]);
      await passTo(eight(8));
      expect(android.ringing, isTrue);
      expect(android.shownTexts, hasLength(2));
    });

    test('the phone may not ring any more: a normal reminder', () async {
      final vitamin = await routine();
      await replan();
      await passTo(eight(0, 5));
      android.takeExactAlarmsAway();
      await snooze();
      expect(android.shown, isEmpty);
      expect(android.pending, {idsOf(vitamin).first});
      await passTo(eight(60));
      expect(android.history, [(eight(), 'ring'), (eight(10, 5), 'normal')]);
    });

    test('answered in the app meanwhile: nothing comes back', () async {
      final vitamin = await routine();
      await replan();
      await passTo(eight(0, 5));
      final ring = android.shown.single;
      for (final id in idsOf(vitamin).skip(1)) {
        await reminders.cancel(id);
      }
      await android.tapButton(ring, reminderActionSnooze);
      expect(android.pending, isEmpty);
      expect(android.shown, isEmpty);
    });
  });

  group('a new plan between two rings', () {
    test('changes nothing', () async {
      final vitamin = await routine();
      await replan();
      await passTo(eight(5));
      final [_, second, third, last] = idsOf(vitamin);
      await replan();
      expect(android.pending, {second, third, last});
      expect(android.shown, {second});
      await passTo(eight(30));
      expect(
        [
          for (final (at, what) in android.history)
            if (what == 'ring') at,
        ],
        [eight(), eight(10), eight(20)],
      );
      expect(android.mostShown, 1);
    });

    test('after an answer in the app: nothing rings or stays', () async {
      final vitamin = await routine();
      await replan();
      await passTo(eight(5));
      await mock.addRoutineLog(
        vitamin.id,
        NewRoutineLog(
          status: LogStatus.skipped,
          source: LogSource.manual,
          dueAt: eight(),
        ),
      );
      await replan();
      expect(android.pending, isEmpty);
      expect(android.shown, isEmpty);
    });

    test('after a pause or deleting the routine: the same', () async {
      final vitamin = await routine();
      final iron = await routine(name: 'Eisen');
      await replan();
      await passTo(eight(5));
      expect(android.shown, hasLength(2));
      await mock.pauseRoutine(vitamin.id);
      await mock.deleteRoutine(iron.id);
      await replan();
      expect(android.pending, isEmpty);
      expect(android.shown, isEmpty);
    });

    test('with the alarm turned off: no ring, one silent reminder', () async {
      final vitamin = await routine();
      await replan();
      await passTo(eight(5));
      await mock.updateRoutine(vitamin.id, const RoutinePatch(alarm: false));
      await replan();
      expect(android.pending, {idsOf(vitamin).last});
      expect(android.shownTexts, [text]);
      await passTo(eight(60));
      expect(android.history.where((h) => h.$2 == 'ring'), hasLength(1));
      expect(android.shownTexts, [text]);
    });
  });

  group('the phone may not ring', () {
    test('a normal reminder comes instead, only one', () async {
      final vitamin = await routine();
      android.exactAllowed = false;
      await replan();
      expect(android.pending, {idsOf(vitamin).first});
      await passTo(eight(60));
      expect(android.history, [(eight(), 'normal')]);
      expect(android.shownTexts, [
        'Vitamin D | 08:00 · 2 Stück – erledigt? | Ja | Nein | Andere Menge',
      ]);
    });

    test('the channel is turned off: the same', () async {
      await routine();
      android.channelOff = 'routine_alarm';
      await replan();
      await passTo(eight(60));
      expect(android.history, [(eight(), 'normal')]);
    });

    test('Android refuses only when planning: the same', () async {
      final vitamin = await routine();
      android.planningFails[1] = PlatformException(
        code: 'exact_alarms_not_permitted',
      );
      await replan();
      expect(android.pending, {idsOf(vitamin).first});
      await passTo(eight(60));
      expect(android.history, [(eight(), 'normal')]);
    });

    test('on iOS a normal reminder', () async {
      final vitamin = await routine();
      await replan(isIOS: true);
      expect(android.pending, {idsOf(vitamin).first});
    });

    test('the permission is taken away before: the silent one still comes, '
        'and is there at once when the app opens', () async {
      final vitamin = await routine(endDate: PlainDate(2090, 11, 23));
      await replan();
      android.takeExactAlarmsAway();
      await passTo(eight(5));
      expect(android.shown, isEmpty);
      await replan(); // the app was opened
      expect(android.shownTexts, [text]);
      // The next day: a normal one.
      expect(android.pending, {
        idsOf(vitamin).last,
        idsOf(vitamin, eight().add(const Duration(days: 1))).first,
      });
      await passTo(eight(60));
      expect(android.history.map((h) => h.$2).toSet(), {'silent'});
      expect(android.mostShown, 1);
    });

    test('the permission is taken away between two rings: no ring, and an '
        'answer ends both silent reminders', () async {
      final vitamin = await routine();
      await replan();
      await passTo(eight(5));
      android.takeExactAlarmsAway();
      await passTo(eight(60));
      expect(android.history, [
        (eight(), 'ring'),
        (eight(1), 'silent'),
        (eight(22), 'silent'),
      ]);
      // The second ring never took the place of the first silent one, so
      // the planned one came beside it.
      expect(android.shownTexts, [text, text]);
      await android.tapButton(android.shown.first, reminderActionDone);
      expect(android.shown, isEmpty);
      expect(await logs(vitamin), hasLength(1));
    });
  });

  group('the phone was off', () {
    test('and on again before: everything as planned', () async {
      await routine();
      await replan();
      await android.restartedAt(now = DateTime.utc(2090, 11, 22, 6, 30));
      await passTo(eight(60));
      expect(android.history.where((h) => h.$2 == 'ring'), hasLength(3));
      expect(android.shownTexts, [text]);
    });

    test('and has lost the permission: the silent one comes', () async {
      await routine();
      await replan();
      android.takeExactAlarmsAway();
      await android.restartedAt(now = DateTime.utc(2090, 11, 22, 6, 30));
      await passTo(eight(60));
      expect(android.history, [(eight(22), 'silent')]);
    });

    test('until after the last ring: all come at once, one stays, an answer '
        'ends all of them', () async {
      // The package plans the past ones again too; only one is left after
      // their minute.
      final vitamin = await routine();
      await replan();
      await android.restartedAt(now = eight(40));
      expect(android.shown, hasLength(4));
      await passTo(eight(41));
      expect(android.shownTexts, [text]);
      expect(android.ringing, isFalse);

      android.showDue(now);
      await android.tapButton(android.shown.single, reminderActionDone);
      expect(android.shown, isEmpty);
      expect(await logs(vitamin), hasLength(1));
    });
  });

  test('after midnight the rings of the evening go on', () async {
    final late = await routine(times: ['23:55']);
    await replan();
    final due = DateTime.utc(2090, 11, 22, 22, 55);
    await passTo(DateTime.utc(2090, 11, 22, 23, 2)); // 00:02
    await replan();
    expect(android.pending, idsOf(late, due).skip(1).toSet());
    await passTo(DateTime.utc(2090, 11, 23, 5));
    expect(android.history.where((h) => h.$2 == 'ring'), hasLength(3));
    expect(android.mostShown, 1);
  });

  test('„Probealarm“: one ring without an answer, which no new plan '
      'touches', () async {
    await reminders.testAlarm();
    expect(android.pending, {testAlarmId});
    await routine();
    await replan();
    expect(android.pending, hasLength(5));
    expect(android.pending, contains(testAlarmId));
    // The package plans it with the real clock, so it is due here at once.
    await android.passTo(start);
    expect([for (final (_, what) in android.history) what], ['ring']);
    expect(android.shown, isEmpty, reason: 'over after a minute');
    expect(android.pending, hasLength(4));
  });

  test('the logout removes the rings still to come', () async {
    await routine();
    await replan();
    await passTo(eight(0, 5));
    await reminders.clear();
    await passTo(eight(60));
    expect(android.history, [(eight(), 'ring')]);
    expect(android.shown, isEmpty);
  });
}

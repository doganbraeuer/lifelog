// A routine with an alarm („Wecker“, docs/API.md 3.16, "Reminders in the
// app") from the plan to the answer: three rings of a minute, always exactly
// one reminder to answer, and nothing lost if the phone may not ring. With
// the real `PluginReminders`; test/android_notifications.dart plays Android.
import 'dart:async';
import 'dart:math';
import 'dart:ui';

import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifelog/api/mock_api_client.dart';
import 'package:lifelog/model/plain_date.dart';
import 'package:lifelog/model/routine.dart';
import 'package:lifelog/platform/reminders.dart';
import 'package:lifelog/reminders/reminder_action.dart';
import 'package:lifelog/reminders/reminder_plan.dart';
import 'package:lifelog/reminders/replan_reminders.dart';
import 'package:lifelog/reminders/routine_sync.dart';
import 'package:lifelog/session/session_controller.dart';
import 'package:lifelog/session/session_store.dart';

import '../android_notifications.dart';
import '../helpers.dart';

/// A log waits for [gate], and the occurrences for [list], as on a slow
/// network.
class _Backend extends MockApiClient {
  _Backend(DateTime Function() clock)
    : super(withSampleData: false, delay: Duration.zero, clock: clock);

  Completer<void>? gate;
  Completer<void>? list;

  @override
  Future<RoutineLog> addRoutineLog(String id, NewRoutineLog log) async {
    await gate?.future;
    return super.addRoutineLog(id, log);
  }

  @override
  Future<OccurrenceList> listOccurrences({
    required String module,
    PlainDate? from,
    PlainDate? to,
  }) async {
    await list?.future;
    return super.listOccurrences(module: module, from: from, to: to);
  }
}

/// The app's code runs on until it waits for something from outside.
Future<void> settle() async {
  for (var i = 0; i < 60; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  /// Wednesday 2090-11-22, 07:00 in Vienna.
  final start = DateTime.utc(2090, 11, 22, 6);

  /// 08:00 in Vienna on that day, and [minutes] later.
  DateTime eight([int minutes = 0, int seconds = 0]) =>
      DateTime.utc(2090, 11, 22, 7, minutes, seconds);

  late DateTime now;
  late _Backend mock;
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
    mock = _Backend(() => now);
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
        clock: () => now,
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
        clock: () => now,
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
      android.calls.clear();
      await replan();
      expect(android.pending, idsOf(vitamin).toSet());
      expect(android.methods, isNot(contains('cancel')));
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

  group('due and open: the alarm rings on, whatever happened', () {
    /// Things that happen while the alarm is under way, each with the new
    /// plans the app makes.
    late final happens = <String, Future<void> Function(Routine)>{
      'answered by mistake and taken back': (r) async {
        final log = await mock.addRoutineLog(
          r.id,
          NewRoutineLog(
            status: LogStatus.done,
            source: LogSource.manual,
            dueAt: eight(),
          ),
        );
        for (final id in idsOf(r)) {
          await reminders.cancel(id);
        }
        await replan();
        expect(android.pending, isEmpty);
        await mock.deleteRoutineLog(r.id, log.id);
        await replan();
      },
      'paused and resumed': (r) async {
        await mock.pauseRoutine(r.id);
        await replan();
        await mock.resumeRoutine(r.id);
        await replan();
      },
      'the alarm turned off and on': (r) async {
        await mock.updateRoutine(r.id, const RoutinePatch(alarm: false));
        await replan();
        await mock.updateRoutine(r.id, const RoutinePatch(alarm: true));
        await replan();
      },
      'a forced stop, Android 14 and older': (_) async {
        android
          ..bootAfterForcedStop = false
          ..forceStop();
        await android.openedAt(now);
        await replan();
      },
      'a forced stop, Android 15 and later': (_) async {
        android.forceStop();
        await android.openedAt(now);
        await replan();
      },
      'a restart': (_) async {
        await android.restartedAt(now);
        await replan();
      },
      'the permission away and back': (_) async {
        android.takeExactAlarmsAway();
        android.exactAllowed = true;
        await replan();
      },
      'the permission away and back, with a plan in between': (_) async {
        android.takeExactAlarmsAway();
        await replan();
        android.exactAllowed = true;
        await replan();
      },
      'the channel off and on, with a plan in between': (_) async {
        android.channelOff = 'routine_alarm';
        await replan();
        android.channelOff = null;
        await replan();
      },
      'nothing but a new plan': (_) => replan(),
    };

    /// An answer or a pause ends what the user had chosen for this alarm.
    const endsTheCourse = {
      'answered by mistake and taken back',
      'paused and resumed',
    };

    for (final MapEntry(key: what, value: happen) in happens.entries) {
      for (final (moment, time) in [
        ('while it rings', eight(0, 30)),
        ('after the first ring', eight(2)),
        ('after the second ring', eight(12)),
      ]) {
        test('$what, $moment', () async {
          final vitamin = await routine();
          await replan();
          await passTo(time);
          await happen(vitamin);
          expect(android.armed, android.pending);
          await passTo(DateTime.utc(2090, 11, 22, 20));
          expect(
            [
              for (final (at, what) in android.history)
                if (what == 'ring') at,
            ],
            [eight(), eight(10), eight(20)],
          );
          expect(android.shownTexts, [text]);
          expect(android.mostShown, 1);
        });
      }

      test('$what, after „In 10 Minuten“', () async {
        final vitamin = await routine();
        await replan();
        await passTo(eight(0, 5));
        await android.tapButton(android.shown.single, reminderActionSnooze);
        await passTo(eight(2));
        await happen(vitamin);
        expect(android.armed, android.pending);
        await passTo(DateTime.utc(2090, 11, 22, 20));
        expect(
          [
            for (final (at, what) in android.history)
              if (what == 'ring') at,
          ],
          endsTheCourse.contains(what)
              ? [eight(), eight(10), eight(20)]
              : [eight(), eight(10, 5), eight(20, 5), eight(30, 5)],
        );
        expect(android.shownTexts, [text]);
        expect(android.mostShown, 1);
      });

      test('$what, after „Ja“ without network', () async {
        final vitamin = await routine();
        await replan();
        await passTo(eight(0, 5));
        mock.simulateError = true;
        await android.tapButton(android.shown.single, reminderActionDone);
        mock.simulateError = false;
        await passTo(eight(2));
        await happen(vitamin);
        expect(android.armed, android.pending);
        await passTo(DateTime.utc(2090, 11, 22, 20));
        expect(
          [
            for (final (at, what) in android.history)
              if (what == 'ring') at,
          ],
          endsTheCourse.contains(what)
              ? [eight(), eight(10), eight(20)]
              : [eight()],
        );
        expect(android.shownTexts, [text]);
        expect(android.mostShown, 1);
      });
    }

    test('a new plan does not end a ring', () async {
      await routine();
      await replan();
      await passTo(eight(0, 30));
      await replan();
      expect(android.ringing, isTrue);
      expect(android.history, [(eight(), 'ring')]);
    });

    test('„In 10 Minuten“ while a new plan is loading: only the new start '
        'counts', () async {
      await routine();
      await replan();
      await passTo(DateTime.utc(2090, 11, 22, 6, 59, 58));
      final list = mock.list = Completer();
      final plan = replan();
      await passTo(eight(0, 5));
      await android.tapButton(android.shown.single, reminderActionSnooze);
      mock.list = null;
      list.complete();
      await plan;
      await passTo(DateTime.utc(2090, 11, 22, 20));
      expect(android.history.where((h) => h.$2 == 'ring').map((h) => h.$1), [
        eight(),
        eight(10, 5),
        eight(20, 5),
        eight(30, 5),
      ]);
      expect(android.shownTexts, [text]);
    });

    for (final (hour, minute) in [(13, 30), (14, 30)]) {
      test('„In 10 Minuten“ at $hour:$minute on the reminder of 08:00, while '
          '13:00 is open too: after a new plan every ring comes', () async {
        final vitamin = await routine(times: ['08:00', '13:00', '20:00']);
        await replan();
        final tapped = DateTime.utc(2090, 11, 22, hour - 1, minute);
        await passTo(tapped);
        await android.tapButton(idsOf(vitamin).last, reminderActionSnooze);
        final before = android.history.length;
        await replan();
        expect(android.shownTexts, [text.replaceFirst('08:00', '13:00')]);
        await passTo(tapped.add(const Duration(hours: 1)));
        expect(
          [
            for (final (at, what) in android.history.skip(before))
              (at.difference(tapped).inMinutes, what),
          ],
          [
            (10, 'ring'),
            (11, 'silent'),
            (20, 'ring'),
            (21, 'silent'),
            (30, 'ring'),
            (31, 'silent'),
            (32, 'silent'),
          ],
        );
        expect(android.shown, hasLength(2), reason: 'one of each');
      });
    }

    test('the same with an occurrence before the second ring: 08:00 rings '
        'only until then', () async {
      final vitamin = await routine(times: ['08:00', '13:00', '13:45']);
      await replan();
      DateTime one(int minutes) => DateTime.utc(2090, 11, 22, 12, minutes);
      await passTo(one(30));
      await android.tapButton(idsOf(vitamin).last, reminderActionSnooze);
      final before = android.history.length;
      await replan();
      await passTo(one(120));
      expect(
        [
          for (final (at, what) in android.history.skip(before))
            if (what == 'ring') at,
        ],
        [one(40), one(45), one(55), one(65)],
        reason: '13:40 is the ring of 08:00, the others are those of 13:45',
      );
      expect(android.shown, hasLength(3), reason: 'one of each');
    });

    test('„In 10 Minuten“, then „Ja“ without network when it rings again: '
        'the silent reminder stays, also after new plans', () async {
      await routine();
      await replan();
      await passTo(eight(0, 5));
      await android.tapButton(android.shown.single, reminderActionSnooze);
      await passTo(eight(20, 10));
      mock.simulateError = true;
      await android.tapButton(android.shown.single, reminderActionDone);
      mock.simulateError = false;
      for (final minutes in [25, 40]) {
        await passTo(eight(minutes));
        await replan();
        expect(android.shownTexts, [text], reason: '$minutes');
      }
      expect(android.history.where((h) => h.$2 == 'ring').map((h) => h.$1), [
        eight(),
        eight(10, 5),
        eight(20, 5),
      ]);
    });

    test('„In 10 Minuten“ when the phone may not ring any more: a new plan '
        'keeps the normal reminder', () async {
      await routine();
      await replan();
      await passTo(eight(0, 5));
      android.takeExactAlarmsAway();
      await android.tapButton(android.shown.single, reminderActionSnooze);
      await replan();
      await passTo(eight(60));
      expect(android.history, [(eight(), 'ring'), (eight(10, 5), 'normal')]);
      expect(android.shown, hasLength(1));
    });

    test('the alarm turned on for a reminder that is shown: one reminder, '
        'which rings on', () async {
      final vitamin = await routine(alarm: false);
      await replan();
      await passTo(eight(5));
      expect(android.history, [(eight(), 'normal')]);
      await mock.updateRoutine(vitamin.id, const RoutinePatch(alarm: true));
      await replan();
      expect(android.shownTexts, [text]);
      await passTo(eight(60));
      expect(android.history.where((h) => h.$2 == 'ring').map((h) => h.$1), [
        eight(10),
        eight(20),
      ]);
      expect(android.shownTexts, [text]);
      expect(android.mostShown, 1);
    });

    test('snoozed, and the phone may not ring any more: a normal reminder at '
        'that time; allowed again: it rings then', () async {
      for (final again in [false, true]) {
        android = AndroidNotifications()..inBackground = android.inBackground;
        now = start;
        final vitamin = await routine();
        await replan();
        await passTo(eight(0, 5));
        await android.tapButton(android.shown.single, reminderActionSnooze);
        await passTo(eight(2));
        android.takeExactAlarmsAway();
        await replan();
        expect(android.shown, isEmpty, reason: 'quiet for 10 minutes');
        expect(android.pending, {idsOf(vitamin).first});
        android.exactAllowed = again;
        await replan();
        await passTo(DateTime.utc(2090, 11, 22, 20));
        expect(android.history.skip(1).first, (
          eight(10, 5),
          again ? 'ring' : 'normal',
        ));
        expect(android.shown, hasLength(1));
        await mock.deleteRoutine(vitamin.id);
      }
    });

    test('just after midnight, after a forced stop', () async {
      await routine(times: ['23:55']);
      await replan();
      await passTo(DateTime.utc(2090, 11, 22, 23, 1)); // 00:01
      android
        ..bootAfterForcedStop = false
        ..forceStop();
      await android.openedAt(now = DateTime.utc(2090, 11, 22, 23, 2));
      await replan();
      await passTo(DateTime.utc(2090, 11, 23, 5));
      expect(
        [
          for (final (at, what) in android.history)
            if (what == 'ring') at,
        ],
        [
          DateTime.utc(2090, 11, 22, 22, 55),
          DateTime.utc(2090, 11, 22, 23, 5),
          DateTime.utc(2090, 11, 22, 23, 15),
        ],
      );
      expect(android.shown, hasLength(1));
    });

    test('stopped by force before the appointment, opened after it, Android '
        '14 and older: one reminder', () async {
      final vitamin = await routine();
      await replan();
      android
        ..bootAfterForcedStop = false
        ..forceStop();
      await passTo(eight(5));
      await android.openedAt(now);
      await replan();
      // The ring of 08:00 is still in the list, but will never come.
      expect(android.pending, idsOf(vitamin).toSet());
      expect(android.armed, idsOf(vitamin).skip(1).toSet());
      await passTo(DateTime.utc(2090, 11, 22, 20));
      expect(android.history.where((h) => h.$2 == 'ring').map((h) => h.$1), [
        eight(10),
        eight(20),
      ]);
      expect(android.shownTexts, [text]);
      expect(android.mostShown, 1);
    });

    test('no ring once the next occurrence rings, also if that is due '
        'too', () async {
      await routine(times: ['08:00', '08:08']);
      await replan();
      await passTo(eight(9, 30));
      android
        ..bootAfterForcedStop = false
        ..forceStop();
      await android.openedAt(now);
      await replan();
      final before = android.history.length;
      await passTo(eight(60));
      expect(
        [
          for (final (at, what) in android.history.skip(before))
            if (what == 'ring') at,
        ],
        [eight(18), eight(28)],
        reason: 'only those of 08:08',
      );
      expect(android.shown, hasLength(2), reason: 'one of each');
    });

    test('made at 08:05 for 08:00: like an alarm clock it starts '
        'tomorrow', () async {
      await passTo(eight(5));
      await routine(endDate: PlainDate(2090, 11, 23));
      await replan();
      await passTo(DateTime.utc(2090, 11, 23, 6, 59));
      expect(android.history, isEmpty);
      final tomorrow = DateTime.utc(2090, 11, 23, 7);
      await passTo(tomorrow);
      expect(android.history, [(tomorrow, 'ring')]);
    });

    test('made at 07:50 on another phone, this app is opened at 08:05: it '
        'rings on', () async {
      await passTo(eight(-10));
      await routine();
      await passTo(eight(5));
      await replan();
      await passTo(eight(60));
      expect(
        [
          for (final (at, what) in android.history)
            if (what == 'ring') at,
        ],
        [eight(10), eight(20)],
      );
      expect(android.shownTexts, [text]);
    });

    test('a routine without an alarm: nothing is added', () async {
      await routine(alarm: false);
      await replan();
      await passTo(eight(5));
      await replan();
      expect(android.pending, isEmpty);
      expect(android.shown, hasLength(1));
    });
  });

  group('at the same moment', () {
    NotificationResponse response(int id, String? payload, [String? action]) =>
        NotificationResponse(
          notificationResponseType: action == null
              ? NotificationResponseType.notificationDismissed
              : NotificationResponseType.selectedNotificationAction,
          id: id,
          actionId: action,
          payload: payload,
        );

    /// The ring of 08:00 ends in the moment in which [action] was tapped on
    /// it, in 40 orders of what happens on the phone.
    Future<void> eachOrder(
      String action,
      void Function(int seed) check, {
      bool online = false,
    }) async {
      final inBackground = android.inBackground;
      for (var seed = 0; seed < 40; seed++) {
        final random = Random(seed);
        android = AndroidNotifications()..inBackground = inBackground;
        now = start;
        final vitamin = await routine();
        await replan();
        await passTo(eight(0, 59));
        final id = android.shown.single;
        final payload = android.payloadOf(id);
        await reminders.cancel(id);
        mock.simulateError = !online;
        android.turns = () => random.nextInt(6);
        final both = [response(id, payload), response(id, payload, action)];
        if (seed.isOdd) both.insert(0, both.removeLast());
        await Future.wait([for (final r in both) inBackground!(r)]);
        android.turns = null;
        mock.simulateError = false;
        check(seed);
        await mock.deleteRoutine(vitamin.id);
      }
    }

    test('a ring ends and „Ja“ without network: one silent reminder', () async {
      await eachOrder(reminderActionDone, (seed) {
        expect(android.shownTexts, [text], reason: 'order $seed');
        expect(android.pending, hasLength(1), reason: 'the planned silent one');
      });
    });

    test('a ring ends and „Ja“: nothing stays', () async {
      await eachOrder(online: true, reminderActionDone, (seed) {
        expect(android.shown, isEmpty, reason: 'order $seed');
        expect(android.pending, isEmpty, reason: 'order $seed');
      });
    });

    test('a ring ends and „In 10 Minuten“: the alarm starts again', () async {
      await eachOrder(reminderActionSnooze, (seed) {
        expect(android.shown, isEmpty, reason: 'order $seed');
        expect(android.pending, hasLength(4), reason: 'order $seed');
      });
    });

    test('an answer that waits for the network holds nothing up', () async {
      await routine();
      final iron = await routine(name: 'Eisen');
      await replan();
      await passTo(eight(0, 30));
      expect(android.shown, hasLength(2));
      final gate = mock.gate = Completer();
      final answer = android.tapButton(idsOf(iron).first, reminderActionDone);
      await settle();
      await passTo(eight(1));
      expect(android.ringing, isFalse);
      expect(android.shown, hasLength(2), reason: 'both silent now');
      gate.complete();
      await answer;
      expect(android.shownTexts, [text]);
    });

    test('a ring ends and the logout in the app, which does not wait for the '
        'background: nothing stays', () async {
      final inBackground = android.inBackground;
      for (var seed = 0; seed < 60; seed++) {
        final random = Random(seed);
        android = AndroidNotifications()..inBackground = inBackground;
        now = start;
        final vitamin = await routine();
        await replan();
        await passTo(eight(0, 59));
        final id = android.shown.single;
        final payload = android.payloadOf(id);
        android.turns = () => random.nextInt(4);
        final ended = inBackground!(response(id, payload));
        for (var i = random.nextInt(12); i > 0; i--) {
          await Future<void>.delayed(Duration.zero);
        }
        await Future.wait([ended, reminders.clear()]);
        android.turns = null;
        expect(android.shown, isEmpty, reason: 'order $seed');
        expect(android.pending, isEmpty, reason: 'order $seed');
        await mock.deleteRoutine(vitamin.id);
      }
    });

    test(
      'a tap on a ring and the logout: nothing stays, in any order',
      () async {
        for (var seed = 0; seed < 60; seed++) {
          final random = Random(seed);
          android = AndroidNotifications()..inBackground = android.inBackground;
          now = start;
          final vitamin = await routine();
          await replan();
          await passTo(eight(0, 30));
          final sync = RoutineSync(
            session: SessionController(
              api: mock,
              store: FakeSessionStore(),
              localData: FakeLocalData(),
            ),
            deviceTimeZone: FakeDeviceTimeZone(),
            reminders: reminders,
            texts: () => de,
            modules: const ['health'],
          );
          final response = android.tap(android.shown.single);
          android.turns = () => random.nextInt(4);
          void tap() => sync.handleTap(
            ReminderTap.fromPayload(
              response.payload,
              notificationId: response.id,
            )!,
          );
          if (seed.isEven) tap();
          for (var i = random.nextInt(12); i > 0; i--) {
            await Future<void>.delayed(Duration.zero);
          }
          final logout = sync.clear();
          if (seed.isOdd) tap();
          await logout;
          final before = android.history.length;
          await settle();
          android.turns = null;
          expect(android.history, hasLength(before), reason: 'order $seed');
          expect(android.shown, isEmpty, reason: 'order $seed');
          expect(android.pending, isEmpty, reason: 'order $seed');
          await mock.deleteRoutine(vitamin.id);
          sync.dispose();
        }
      },
    );
  });
}

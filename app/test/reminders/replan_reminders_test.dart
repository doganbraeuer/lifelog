// A new plan against what the phone still has planned: a reminder that is
// due but still held back by Android survives it, and one reminder that
// cannot be planned does not stop the others. With the real
// `PluginReminders` and Android's side of the package replaced.
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifelog/api/mock_api_client.dart';
import 'package:lifelog/model/plain_date.dart';
import 'package:lifelog/model/routine.dart';
import 'package:lifelog/platform/reminders.dart';
import 'package:lifelog/reminders/reminder_plan.dart';
import 'package:lifelog/reminders/replan_reminders.dart';
import 'package:timezone/timezone.dart' as tz;

import '../android_notifications.dart';
import '../helpers.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  /// Wednesday 2090-11-22, 07:00 in Vienna.
  final start = DateTime.utc(2090, 11, 22, 6);
  late DateTime now;
  late MockApiClient mock;
  late AndroidNotifications android;
  late PluginReminders reminders;
  var known = <int, String>{};

  setUp(() {
    now = start;
    known = {};
    mock = fastMock(withSampleData: false, clock: () => now);
    android = AndroidNotifications();
    reminders = PluginReminders(texts: () => de);
  });

  Future<Routine> routine({
    List<String> times = const ['08:00'],
    String name = 'Vitamin D',
    PlainDate? endDate,
  }) => mock.createRoutine(
    NewRoutine(
      module: 'health',
      name: name,
      schedule: RoutineSchedule.daily(interval: 1, times: times),
      startDate: PlainDate(2090, 11, 20),
      endDate: endDate,
    ),
  );

  Future<void> replan() async {
    final loaded = await replanReminders(
      api: mock,
      modules: const ['health'],
      reminders: reminders,
      l10n: de,
      clock: () => now,
      isIOS: false,
      lastKnown: known,
    );
    known = loaded!;
  }

  int idAt(Routine routine, DateTime dueAt) =>
      reminderId(occurrenceKey(routine.id, dueAt));

  /// 08:00 in Vienna on the first day.
  final eight = DateTime.utc(2090, 11, 22, 7);
  final fiveMinutesLate = eight.add(const Duration(minutes: 5));

  group('a reminder due 5 minutes ago that Android still holds back', () {
    test('survives a new plan and is shown', () async {
      final vitamin = await routine();
      await replan();
      final id = idAt(vitamin, eight);
      expect(android.pending, contains(id));

      now = fiveMinutesLate;
      await replan();
      expect(android.pending, contains(id));
      expect(android.pending, hasLength(7), reason: 'and the next six days');
      android.showDue(now);
      expect(android.shown, {id});
    });

    test('goes when it was answered in the app', () async {
      final vitamin = await routine();
      await replan();
      now = fiveMinutesLate;
      await mock.addRoutineLog(
        vitamin.id,
        NewRoutineLog(
          status: LogStatus.done,
          source: LogSource.manual,
          dueAt: eight,
        ),
      );
      await replan();
      expect(android.pending, hasLength(6));
      expect(android.pending, isNot(contains(idAt(vitamin, eight))));
    });

    test('goes when its routine was paused', () async {
      final vitamin = await routine();
      await replan();
      now = fiveMinutesLate;
      await mock.pauseRoutine(vitamin.id);
      await replan();
      expect(android.pending, isEmpty);
    });

    test('goes when its routine was deleted', () async {
      final vitamin = await routine();
      await replan();
      now = fiveMinutesLate;
      await mock.deleteRoutine(vitamin.id);
      await replan();
      expect(android.pending, isEmpty);
    });

    test('goes when its routine has another time now', () async {
      final vitamin = await routine();
      await replan();
      now = fiveMinutesLate;
      await mock.updateRoutine(
        vitamin.id,
        const RoutinePatch(
          schedule: RoutineSchedule.daily(interval: 1, times: ['09:00']),
        ),
      );
      await replan();
      expect(android.pending, hasLength(7));
      expect(android.pending, isNot(contains(idAt(vitamin, eight))));
    });

    test('survives midnight, also after the last day', () async {
      final vitamin = await routine(
        times: ['23:58'],
        endDate: PlainDate(2090, 11, 22),
      );
      final water = await routine(name: 'Wasser');
      await replan();
      final id = idAt(vitamin, DateTime.utc(2090, 11, 22, 22, 58));

      now = DateTime.utc(2090, 11, 22, 23, 3); // 00:03 on the next day
      await replan();
      expect(android.pending, contains(id));
      expect(
        android.pending,
        contains(idAt(water, DateTime.utc(2090, 11, 23, 7))),
      );

      // Nothing else is planned any more.
      await mock.deleteRoutine(water.id);
      await replan();
      expect(android.pending, {id});

      await mock.deleteRoutine(vitamin.id);
      await replan();
      expect(android.pending, isEmpty);
    });
  });

  test('a reminder to come goes when nothing plans it any more', () async {
    final vitamin = await routine();
    final water = await routine(name: 'Wasser', times: ['12:00']);
    await replan();
    expect(android.pending, hasLength(14));
    await mock.pauseRoutine(water.id);
    await replan();
    expect(android.pending, hasLength(7));
    expect(android.pending, contains(idAt(vitamin, eight)));
  });

  test('a planned entry that is not a reminder of the app goes', () async {
    await routine();
    await FlutterLocalNotificationsPlugin().zonedSchedule(
      id: 1,
      scheduledDate: tz.TZDateTime.utc(2090, 11, 22, 12),
      notificationDetails: const NotificationDetails(
        android: AndroidNotificationDetails('other', 'other'),
      ),
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      payload: 'something else',
    );
    expect(android.pending, {1});
    await replan();
    expect(android.pending, hasLength(7));
    expect(android.pending, isNot(contains(1)));
  });

  test('the new plan is made before the old one is cancelled', () async {
    // If Android ends the app halfway, the old reminders are still there.
    final vitamin = await routine();
    await replan();
    await mock.deleteRoutine(vitamin.id);
    await routine(name: 'Wasser');
    android.calls.clear();
    await replan();
    final methods = android.methods;
    expect(
      methods.lastIndexOf('zonedSchedule'),
      lessThan(methods.indexOf('cancel')),
    );
    expect(methods, isNot(contains('cancelAllPendingNotifications')));
  });

  group('the reminder to open the app before the plan ends', () {
    /// Half past eight in Vienna, [days] days after the first day.
    DateTime halfPastEight(int days) =>
        DateTime.utc(2090, 11, 22 + days, 7, 30);

    test('comes on the sixth day after an appointment, and moves on with '
        'every plan', () async {
      await routine();
      await replan();
      expect(android.openAppAt, halfPastEight(5));
      now = eight.add(const Duration(minutes: 40));
      await replan();
      expect(android.openAppAt, halfPastEight(6));
      now = now.add(const Duration(days: 3));
      await replan();
      expect(android.openAppAt, halfPastEight(9));
    });

    test('says what will happen, why, and what to do, in a text that opens '
        'in full; no routine, no button', () async {
      await routine();
      await replan();
      final planned =
          android.calls
                  .singleWhere(
                    (call) =>
                        call.method == 'zonedSchedule' &&
                        (call.arguments as Map)['id'] == openAppReminderId,
                  )
                  .arguments
              as Map;
      expect(planned['title'], 'Deine Erinnerungen hören bald auf');
      const text =
          'Öffne Lifelog einmal, damit Erinnerungen und Wecker weiterlaufen. '
          'Die App plant höchstens 7 Tage voraus.';
      expect(planned['body'], text);
      expect(planned['payload'], anyOf(isNull, ''));
      final details = planned['platformSpecifics'] as Map;
      expect(details['channelId'], reminderChannelId);
      expect(details['style'], AndroidNotificationStyle.bigText.index);
      expect((details['styleInformation'] as Map)['bigText'], text);
      expect(details['actions'], isNull);
      expect(planned.toString(), isNot(contains('Vitamin')));
    });

    test('shown already: a new plan takes it away', () async {
      await routine();
      await replan();
      now = halfPastEight(5).add(const Duration(minutes: 10));
      android.showDue(now);
      expect(android.shown, contains(openAppReminderId));
      await replan();
      expect(android.shown, isNot(contains(openAppReminderId)));
      expect(android.openAppAt, halfPastEight(11));
    });

    test('comes before the last planned one if the plan holds less than '
        'seven days', () async {
      // Ten a day: 60 are six days, and three routines only two.
      final times = [for (var h = 8; h < 18; h++) '${h < 10 ? '0' : ''}$h:00'];
      for (final name in ['A', 'B', 'C']) {
        await routine(name: name, times: times);
      }
      await replan();
      expect(android.pending, hasLength(maxPlannedReminders));
      expect(android.openAppAt, halfPastEight(1));
    });

    test(
      'is not needed if no routine goes on after the planned days',
      () async {
        await routine(endDate: PlainDate(2090, 11, 28));
        final water = await routine(name: 'Wasser');
        await replan();
        expect(android.openAppAt, isNotNull);
        await mock.pauseRoutine(water.id); // until it is resumed
        await replan();
        expect(android.pending, hasLength(7));
        expect(android.openAppAt, isNull);
        await mock.resumeRoutine(water.id);
        await replan();
        expect(android.openAppAt, isNotNull);
        await mock.deleteRoutine(water.id);
        await replan();
        expect(android.openAppAt, isNull);
      },
    );

    test('one day longer than planned: needed', () async {
      await routine(endDate: PlainDate(2090, 11, 29));
      await replan();
      expect(android.openAppAt, isNotNull);
    });

    test('nothing planned, but a routine starts or goes on later: in six '
        'days', () async {
      final vitamin = await routine();
      await mock.pauseRoutine(vitamin.id, until: PlainDate(2090, 12, 10));
      await replan();
      expect(android.pending, isEmpty);
      expect(android.openAppAt, start.add(const Duration(days: 6)));
    });

    test('without a routine: none', () async {
      await replan();
      expect(android.openAppAt, isNull);
    });

    test('the next plan does not take it for a foreign one', () async {
      await routine();
      await replan();
      await replan();
      expect(android.openAppAt, halfPastEight(5));
    });
  });

  test(
    'an error at the third of five reminders: the other four come',
    () async {
      final vitamin = await routine(
        times: ['08:00', '10:00'],
        endDate: PlainDate(2090, 11, 24),
      );
      now = DateTime.utc(2090, 11, 22, 8); // 09:00, five are left
      android.planningFails[3] = PlatformException(code: 'error');
      await replan();
      expect(android.pending, {
        idAt(vitamin, DateTime.utc(2090, 11, 22, 9)),
        idAt(vitamin, DateTime.utc(2090, 11, 23, 7)),
        idAt(vitamin, DateTime.utc(2090, 11, 24, 7)),
        idAt(vitamin, DateTime.utc(2090, 11, 24, 9)),
      });
    },
  );
}

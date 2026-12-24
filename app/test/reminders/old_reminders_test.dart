// What comes late after a restart, an update of the app, a forced stop or a
// lost permission for alarms (docs/API.md 3.16, "Reminders in the app",
// point 3): a ring at most 1 hour after its time, any other reminder at most
// 12 hours, and what is older never, not even for a moment. Their text names
// only a time, so an older one would look like today's. With the real
// `PluginReminders`; test/android_notifications.dart plays Android.
import 'package:flutter_test/flutter_test.dart';
import 'package:lifelog/api/mock_api_client.dart';
import 'package:lifelog/model/plain_date.dart';
import 'package:lifelog/model/routine.dart';
import 'package:lifelog/platform/reminders.dart';
import 'package:lifelog/reminders/replan_reminders.dart';

import '../android_notifications.dart';
import '../helpers.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  /// Vienna, on the first day.
  DateTime at(int hour, [int minute = 0]) =>
      DateTime.utc(2090, 11, 22, hour - 1, minute);

  late DateTime now;
  late MockApiClient mock;
  late AndroidNotifications android;
  late PluginReminders reminders;

  setUp(() {
    now = at(7, 58);
    mock = fastMock(withSampleData: false, clock: () => now);
    android = AndroidNotifications();
    reminders = PluginReminders(texts: () => de, backgroundButtons: (_) {});
  });

  Future<void> routine(RoutineSchedule schedule, {required bool alarm}) =>
      mock.createRoutine(
        NewRoutine(
          module: 'health',
          name: 'Vitamin D',
          schedule: schedule,
          startDate: PlainDate(2090, 11, 20),
          alarm: alarm,
        ),
      );

  Future<void> replan() => replanReminders(
    api: mock,
    modules: const ['health'],
    reminders: reminders,
    l10n: de,
    clock: () => now,
    isIOS: false,
  );

  Duration limit(String kind) =>
      kind == 'ring' ? const Duration(hours: 1) : const Duration(hours: 12);

  /// Everything shown since the [from]-th reminder came in time.
  void expectNothingOld(int from) {
    for (var i = from; i < android.history.length; i++) {
      final (at, kind) = android.history[i];
      expect(
        android.delays[i],
        lessThanOrEqualTo(limit(kind)),
        reason: 'a $kind at $at',
      );
    }
  }

  const threeADay = RoutineSchedule.daily(
    interval: 1,
    times: ['08:00', '13:00', '20:00'],
  );
  for (final (title, schedule, alarm) in [
    (
      'an alarm every hour',
      const RoutineSchedule.hourly(
        interval: 1,
        windowStart: '08:00',
        windowEnd: '20:00',
      ),
      true,
    ),
    ('three alarms a day', threeADay, true),
    ('three reminders a day', threeADay, false),
  ]) {
    for (final (gap, after) in [
      ('5 minutes', const Duration(minutes: 5)),
      ('2 hours', const Duration(hours: 2)),
      ('13 hours', const Duration(hours: 13)),
      ('3 days', const Duration(days: 3)),
    ]) {
      group('$title, $gap later:', () {
        late DateTime later;
        setUp(() async {
          await routine(schedule, alarm: alarm);
          await replan();
          later = now.add(after);
        });

        test('the phone was off, or the app was updated: what is not too old '
            'comes, what lies ahead is planned', () async {
          final due = [
            for (final id in android.pending) (id, android.dueAtOf(id)),
          ];
          final ahead = {
            for (final (id, at) in due)
              if (at.isAfter(later)) id,
          };
          final kinds = {
            for (final (id, _) in due)
              id: (android.payloadOf(id)!).contains('"ring"') ? 'ring' : '',
          };
          await android.restartedAt(now = later);
          expectNothingOld(0);
          expect(android.history, hasLength(android.shown.length));
          expect(android.shown, {
            for (final (id, at) in due)
              if (!at.isAfter(later) &&
                  later.difference(at) <= limit(kinds[id]!))
                id,
          });
          expect(android.armed, ahead);
          await android.passTo(now = later.add(const Duration(days: 1)));
          expectNothingOld(0);
        });

        for (final boot in [true, false]) {
          test('a forced stop, then the app is opened, and updated a minute '
              'later (Android 15 and later: $boot)', () async {
            android
              ..bootAfterForcedStop = boot
              ..forceStop();
            await android.passTo(later);
            expect(android.history, isEmpty);
            await android.openedAt(now = later);
            expectNothingOld(0);
            await replan();
            final ahead = {
              for (final id in android.pending)
                if (android.dueAtOf(id).isAfter(now)) id,
            };
            expect(ahead, isNotEmpty);
            expect(android.armed.containsAll(ahead), isTrue);
            now = later.add(const Duration(minutes: 1));
            await android.passTo(now);
            await android.restartedAt(now);
            await android.passTo(now = now.add(const Duration(days: 1)));
            expectNothingOld(0);
          });
        }

        test('the permission away and back, the app is opened, then a '
            'restart', () async {
          android.takeExactAlarmsAway();
          await android.passTo(later);
          android.exactAllowed = true;
          await android.openedAt(now = later);
          await replan();
          now = later.add(const Duration(minutes: 1));
          await android.passTo(now);
          await android.restartedAt(now);
          await android.passTo(now = now.add(const Duration(days: 1)));
          expectNothingOld(0);
        });
      });
    }
  }

  group('a new plan after a forced stop on Android 14 and older keeps in the '
      'list', () {
    for (final (kind, alarm, wait, stays) in [
      ('a ring', true, const Duration(minutes: 60), true),
      ('a ring', true, const Duration(minutes: 61), false),
      ('the silent one', true, const Duration(hours: 12, minutes: 22), true),
      ('the silent one', true, const Duration(hours: 12, minutes: 23), false),
      ('a normal one', false, const Duration(hours: 12), true),
      ('a normal one', false, const Duration(hours: 12, minutes: 1), false),
    ]) {
      test(
        '$kind ${wait.inMinutes} minutes after the appointment: $stays',
        () async {
          await routine(
            const RoutineSchedule.daily(interval: 1, times: ['08:00']),
            alarm: alarm,
          );
          await replan();
          final id = switch (kind) {
            'the silent one' => android.pending.singleWhere(
              (id) => android.dueAtOf(id) == at(8, 22),
            ),
            _ => android.pending.singleWhere(
              (id) => android.dueAtOf(id) == at(8),
            ),
          };
          android
            ..bootAfterForcedStop = false
            ..forceStop();
          await android.openedAt(now = at(8).add(wait));
          await replan();
          expect(android.pending.contains(id), stays);
        },
      );
    }
  });
}

// "Occurrences → reminder plan" (docs/API.md 3.16, reminders).
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:lifelog/model/plain_date.dart';
import 'package:lifelog/model/routine.dart';
import 'package:lifelog/reminders/reminder_plan.dart';

import '../helpers.dart';
import '../model/routine_test.dart' show bloodPressureJson, waterJson;

Routine routine(String json, {String? id}) {
  final map = jsonDecode(json) as Map<String, dynamic>;
  if (id != null) map['id'] = id;
  return Routine.fromJson(map);
}

final water = routine(waterJson); // 250 ml, id …e4f5
final pressure = routine(bloodPressureJson); // no amount, id …b8c9

Occurrence occurrence(
  Routine r,
  DateTime dueAt,
  String time, {
  OccurrenceStatus status = OccurrenceStatus.open,
}) => Occurrence(
  routineId: r.id,
  dueAt: dueAt,
  date: PlainDate(dueAt.year, dueAt.month, dueAt.day),
  time: time,
  status: status,
  logId: status == OccurrenceStatus.done ? 'log' : null,
);

extension on Map<String, dynamic> {
  String get withAlarm => jsonEncode({...this, 'alarm': true});
}

final now = DateTime.utc(2026, 11, 23, 9, 30);

void main() {
  test('an ID that another reminder has already is not used twice', () {
    List<PlannedReminder> plan(Set<int> taken) => planReminders(
      l10n: de,
      occurrences: [
        occurrence(pressure, DateTime.utc(2026, 11, 23, 19), '20:00'),
      ],
      routines: [pressure],
      now: now,
      isIOS: false,
      taken: taken,
    );
    final id = plan(const {}).single.id;
    expect(plan({id, id + 1}).single.id, id + 2);
  });

  test('only open occurrences in the future, nearest first', () {
    final plan = planReminders(
      l10n: de,
      occurrences: [
        occurrence(pressure, DateTime.utc(2026, 11, 23, 19), '20:00'),
        occurrence(water, DateTime.utc(2026, 11, 23, 9), '10:00'), // past
        occurrence(water, DateTime.utc(2026, 11, 23, 10), '11:00'),
        occurrence(
          water,
          DateTime.utc(2026, 11, 23, 11),
          '12:00',
          status: OccurrenceStatus.done,
        ),
        occurrence(
          water,
          DateTime.utc(2026, 11, 23, 12),
          '13:00',
          status: OccurrenceStatus.skipped,
        ),
        occurrence(
          water,
          DateTime.utc(2026, 11, 23, 13),
          '14:00',
          status: OccurrenceStatus.paused,
        ),
      ],
      routines: [water, pressure],
      now: now,
      isIOS: false,
    );
    expect(
      [for (final r in plan) r.dueAt],
      [DateTime.utc(2026, 11, 23, 10), DateTime.utc(2026, 11, 23, 19)],
    );
  });

  test('same point in time: ordered by routine; unknown routines skipped', () {
    final at = DateTime.utc(2026, 11, 23, 19);
    final plan = planReminders(
      l10n: de,
      occurrences: [
        occurrence(water, at, '20:00'),
        occurrence(pressure, at, '20:00'),
        Occurrence(
          routineId: 'deleted',
          dueAt: at,
          date: PlainDate(2026, 11, 23),
          time: '20:00',
          status: OccurrenceStatus.open,
          logId: null,
        ),
      ],
      routines: [water, pressure],
      now: now,
      isIOS: false,
    );
    expect([for (final r in plan) r.routineId], [pressure.id, water.id]);
  });

  test('Android: name and amount in the text; buttons by amount', () {
    final plan = planReminders(
      l10n: de,
      occurrences: [
        occurrence(water, DateTime.utc(2026, 11, 23, 10), '11:00'),
        occurrence(pressure, DateTime.utc(2026, 11, 23, 19), '20:00'),
      ],
      routines: [water, pressure],
      now: now,
      isIOS: false,
    );
    expect(plan[0].title, 'Wasser');
    expect(plan[0].body, '11:00 · 250 ml – erledigt?');
    expect(plan[0].withAmountButton, isTrue);
    expect(plan[1].title, 'Blutdruck messen');
    expect(plan[1].body, '20:00 – erledigt?');
    expect(plan[1].withAmountButton, isFalse);
  });

  test('iOS: no name in title or text', () {
    final plan = planReminders(
      l10n: de,
      occurrences: [occurrence(water, DateTime.utc(2026, 11, 23, 10), '11:00')],
      routines: [water],
      now: now,
      isIOS: true,
    );
    expect(plan.single.title, 'Lifelog: Erinnerung');
    expect(plan.single.body, 'Zeit für deine Routine · 11:00');
    expect(
      '${plan.single.title} ${plan.single.body}',
      isNot(contains('Wasser')),
    );
  });

  test('the payload holds IDs and the time, never the name', () {
    final reminder = planReminders(
      l10n: de,
      occurrences: [occurrence(water, DateTime.utc(2026, 11, 23, 10), '11:00')],
      routines: [water],
      now: now,
      isIOS: false,
    ).single;
    expect(jsonDecode(reminder.payload), {
      'm': 'health',
      'r': water.id,
      'd': '2026-11-23T10:00:00Z',
    });
    expect(reminder.payload, isNot(contains('Wasser')));
    expect('$reminder', isNot(contains('Wasser')));

    final tap = ReminderTap.fromPayload(
      reminder.payload,
      actionId: reminderActionDone,
      notificationId: reminder.id,
    )!;
    expect(tap.routineId, water.id);
    expect(tap.dueAt, DateTime.utc(2026, 11, 23, 10));
    expect(tap.actionId, reminderActionDone);
    expect(tap.key, occurrenceKey(water.id, reminder.dueAt));
    expect(ReminderTap.fromPayload('kein json'), isNull);
    expect(ReminderTap.fromPayload('{"x":1}'), isNull);
    expect(
      ReminderTap.fromPayload(reminder.payload, actionId: '')!.actionId,
      isNull,
    );
  });

  test('at most 60, the nearest ones', () {
    // Hourly water for a week: 91 occurrences.
    final occurrences = [
      for (var day = 23; day <= 29; day++)
        for (var hour = 7; hour <= 19; hour++)
          occurrence(
            water,
            DateTime.utc(2026, 11, day, hour),
            '${(hour + 1).toString().padLeft(2, '0')}:00',
          ),
    ];
    final plan = planReminders(
      l10n: de,
      occurrences: occurrences,
      routines: [water],
      now: DateTime.utc(2026, 11, 23, 6),
      isIOS: false,
    );
    expect(plan, hasLength(maxPlannedReminders));
    expect(plan.first.dueAt, DateTime.utc(2026, 11, 23, 7));
    expect(plan.last.dueAt, occurrences[59].dueAt);
  });

  test('IDs are stable, positive and unique', () {
    final at = DateTime.utc(2026, 11, 23, 10);
    final key = occurrenceKey(water.id, at);
    expect(reminderId(key), reminderId(key));
    expect(reminderId(key), inInclusiveRange(0, 0x7fffffff));
    expect(reminderId(key), isNot(reminderId(occurrenceKey(pressure.id, at))));

    final plan = planReminders(
      l10n: de,
      occurrences: [
        for (var i = 0; i < 50; i++)
          occurrence(water, at.add(Duration(hours: i)), '00:00'),
      ],
      routines: [water],
      now: now,
      isIOS: false,
    );
    expect({for (final r in plan) r.id}, hasLength(plan.length));
    expect(plan.first.id, reminderId(key));
  });

  group('a routine with an alarm', () {
    final alarm = routine(
      (jsonDecode(bloodPressureJson) as Map<String, dynamic>).withAlarm,
    );
    final at = DateTime.utc(2026, 11, 23, 19);
    List<PlannedReminder> plan(
      List<Occurrence> occurrences, {
      List<Routine>? routines,
      bool canRing = true,
    }) => planReminders(
      l10n: de,
      occurrences: occurrences,
      routines: routines ?? [alarm],
      now: now,
      isIOS: false,
      canRing: canRing,
    );
    List<(ReminderKind, int)> times(List<PlannedReminder> plan) => [
      for (final r in plan) (r.kind, r.at.difference(r.dueAt).inMinutes),
    ];
    const ring = ReminderKind.ring;
    const silent = ReminderKind.silent;

    test('three rings and the silent reminder, each with its own ID', () {
      final reminders = plan([occurrence(alarm, at, '20:00')]);
      expect(times(reminders), [
        (ring, 0),
        (ring, 10),
        (ring, 20),
        (silent, 22),
      ]);
      final ids = reminderIdsOf(occurrenceKey(alarm.id, at));
      expect([for (final r in reminders) r.id], ids);
      expect(ids.toSet(), hasLength(4));
      expect(ids.first, reminderId(occurrenceKey(alarm.id, at)));
      for (final r in reminders) {
        expect(
          (r.dueAt, r.title, r.body),
          (at, 'Blutdruck messen', '20:00 – erledigt?'),
        );
        expect(r.withAmountButton, isFalse);
        final tap = ReminderTap.fromPayload(r.payload)!;
        expect((tap.key, tap.kind), (occurrenceKey(alarm.id, at), r.kind));
      }
    });

    test('if the phone may not ring: a normal one', () {
      final reminder = plan([
        occurrence(alarm, at, '20:00'),
      ], canRing: false).single;
      expect(reminder.kind, ReminderKind.normal);
      expect(reminder.id, reminderId(occurrenceKey(alarm.id, at)));
      expect(jsonDecode(reminder.payload), {
        'm': 'health',
        'r': alarm.id,
        'd': '2026-11-23T19:00:00Z',
      });
    });

    for (final (minutes, expected) in [
      (5, [(ring, 0), (silent, 22)]),
      (10, [(ring, 0), (silent, 22)]),
      (15, [(ring, 0), (ring, 10), (silent, 22)]),
      (20, [(ring, 0), (ring, 10), (silent, 22)]),
      (60, [(ring, 0), (ring, 10), (ring, 20), (silent, 22)]),
    ]) {
      test('no ring at or after the next occurrence, $minutes minutes '
          'later', () {
        final next = at.add(Duration(minutes: minutes));
        final first = occurrence(alarm, at, '20:00');
        expect(
          times(plan([first, occurrence(alarm, next, 'later')]))
              .take(expected.length),
          expected,
        );
        // One that is done already, or of another routine, does not count.
        for (final other in [
          occurrence(alarm, next, 'later', status: OccurrenceStatus.done),
          occurrence(water, next, 'later'),
        ]) {
          expect(
            times(plan([first, other], routines: [alarm, water])).take(4),
            [(ring, 0), (ring, 10), (ring, 20), (silent, 22)],
          );
        }
      });
    }

    /// Per day of a week from [now]: with an alarm at [alarms], without one
    /// at [normal] hours (UTC).
    List<PlannedReminder> week(List<int> alarms, List<int> normal) => plan(
      [
        for (var day = 24; day <= 30; day++) ...[
          for (final hour in alarms)
            occurrence(alarm, DateTime.utc(2026, 11, day, hour), 'a'),
          for (final hour in normal)
            occurrence(water, DateTime.utc(2026, 11, day, hour), 'n'),
        ],
      ],
      routines: [alarm, water],
    );

    for (final (title, alarms, normal, occurrences, reminders) in [
      ('one alarm and three without a day', [7], [8, 12, 18], 28, 49),
      ('three alarms and three without', [7, 13, 19], [8, 12, 18], 42, 105),
      (
        'an hourly alarm and three without',
        [for (var h = 7; h <= 19; h++) h],
        [7, 19, 21],
        60,
        152,
      ),
      (
        'only alarms, the most possible',
        [for (var h = 7; h <= 19; h++) h],
        <int>[],
        60,
        162,
      ),
    ]) {
      test('$title: $reminders planned reminders', () {
        final planned = week(alarms, normal);
        expect({
          for (final r in planned) (r.routineId, r.dueAt),
        }, hasLength(occurrences));
        expect(planned, hasLength(reminders));
        expect({for (final r in planned) r.id}, hasLength(reminders));
        // Every occurrence with an alarm rings and leaves a silent one.
        final withAlarm = {
          for (final r in planned)
            if (r.routineId == alarm.id) r.dueAt,
        };
        for (final kind in [ring, silent]) {
          expect({
            for (final r in planned)
              if (r.kind == kind) r.dueAt,
          }, withAlarm);
        }
        // Only the nearest 21 ring again.
        expect(
          planned.where((r) => r.kind == ring && r.at != r.dueAt).length,
          2 * (withAlarm.length < 21 ? withAlarm.length : 21),
        );
      });
    }
  });

  test('no occurrences, no reminders', () {
    expect(
      planReminders(
        l10n: de,
        occurrences: [],
        routines: [water],
        now: now,
        isIOS: false,
      ),
      isEmpty,
    );
  });

  group('reminderForToday (debug button)', () {
    final today = PlainDate(2026, 11, 23);
    final tomorrowWater = occurrence(
      water,
      DateTime.utc(2026, 11, 24, 7),
      '08:00',
    );

    test('the next one still to come today, as a planned one looks', () {
      final reminder = reminderForToday(
        l10n: de,
        occurrences: [
          occurrence(water, DateTime.utc(2026, 11, 23, 9), '10:00'), // overdue
          occurrence(
            water,
            DateTime.utc(2026, 11, 23, 10),
            '11:00',
            status: OccurrenceStatus.done,
          ),
          occurrence(pressure, DateTime.utc(2026, 11, 23, 19), '20:00'),
          occurrence(water, DateTime.utc(2026, 11, 23, 11), '12:00'),
          tomorrowWater,
        ],
        routines: [water, pressure],
        today: today,
        now: now,
        isIOS: false,
      )!;
      final dueAt = DateTime.utc(2026, 11, 23, 11);
      expect(reminder.dueAt, dueAt);
      expect(reminder.id, reminderId(occurrenceKey(water.id, dueAt)));
      expect(reminder.title, water.name);
      expect(reminder.body, '12:00 · 250 ml – erledigt?');
      expect(reminder.withAmountButton, isTrue);
    });

    test('none left to come today: the last overdue one, not tomorrow', () {
      final reminder = reminderForToday(
        l10n: de,
        occurrences: [
          occurrence(water, DateTime.utc(2026, 11, 23, 8), '09:00'),
          occurrence(pressure, DateTime.utc(2026, 11, 23, 9), '10:00'),
          occurrence(
            water,
            DateTime.utc(2026, 11, 23, 19),
            '20:00',
            status: OccurrenceStatus.paused,
          ),
          occurrence(
            pressure,
            DateTime.utc(2026, 11, 23, 19),
            '20:00',
            status: OccurrenceStatus.skipped,
          ),
          tomorrowWater,
        ],
        routines: [water, pressure],
        today: today,
        now: now,
        isIOS: true,
      )!;
      expect(reminder.dueAt, DateTime.utc(2026, 11, 23, 9));
      expect(reminder.routineId, pressure.id);
      expect(reminder.title, 'Lifelog: Erinnerung');
      expect(reminder.body, 'Zeit für deine Routine · 10:00');
    });

    test('nothing open today: none, even if tomorrow is open', () {
      expect(
        reminderForToday(
          l10n: de,
          occurrences: [
            occurrence(
              water,
              DateTime.utc(2026, 11, 23, 11),
              '12:00',
              status: OccurrenceStatus.done,
            ),
            occurrence(pressure, DateTime.utc(2026, 11, 23, 19), '20:00'),
            tomorrowWater,
          ],
          routines: [water], // the blood pressure routine is unknown
          today: today,
          now: now,
          isIOS: false,
        ),
        isNull,
      );
    });
  });
}

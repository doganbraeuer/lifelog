import 'package:flutter_test/flutter_test.dart';
import 'package:lifelog/l10n/app_language.dart';
import 'package:lifelog/l10n/formats.dart';
import 'package:lifelog/l10n/language_rules.dart';
import 'package:lifelog/l10n/routine_labels.dart';
import 'package:lifelog/l10n/routine_texts.dart';
import 'package:lifelog/model/plain_date.dart';
import 'package:lifelog/model/routine.dart';

import '../helpers.dart';

void main() {
  setUpAll(initializeFormats);

  group('formatLocalizedAmount', () {
    for (final (value, text) in [
      (1250.0, '1.250'),
      (3250.0, '3.250'),
      (100000.0, '100.000'),
      (2.0, '2'),
      (0.5, '0,5'),
      (0.3, '0,3'),
      (1234.5, '1.234,5'),
      (0.000001, '0,000001'),
      (12.0000001, '12'),
      (999.0, '999'),
      (1000.0, '1.000'),
      (0.0, '0'),
    ]) {
      test(
        '$value → $text',
        () => expect(formatLocalizedAmount(value, de.locale), text),
      );
    }

    test('with a unit', () {
      expect(amountWithUnit(de, 2, 'Stück'), '2 Stück');
      expect(amountWithUnit(de, 250, 'ml'), '250 ml');
      expect(amountWithUnit(de, 20, null), '20');
    });
  });

  group('unit in singular and plural', () {
    const pairs = [
      ('Tablette', 'Tabletten'),
      ('Kapsel', 'Kapseln'),
      ('Portion', 'Portionen'),
      ('Tasse', 'Tassen'),
      ('Glas', 'Gläser'),
      ('Flasche', 'Flaschen'),
      ('Dosis', 'Dosen'),
      ('Spritze', 'Spritzen'),
      ('Packung', 'Packungen'),
      ('Hub', 'Hübe'),
    ];

    for (final (singular, plural) in pairs) {
      test('$singular / $plural, whichever form was typed', () {
        expect(amountWithUnit(de, 1, singular), '1 $singular');
        expect(amountWithUnit(de, 1, plural), '1 $singular');
        expect(amountWithUnit(de, 2, singular), '2 $plural');
        expect(amountWithUnit(de, 2, plural), '2 $plural');
      });
    }

    test('only exactly 1 is singular', () {
      expect(amountWithUnit(de, 0, 'Tablette'), '0 Tabletten');
      expect(amountWithUnit(de, 0.5, 'Tablette'), '0,5 Tabletten');
      expect(amountWithUnit(de, 1.5, 'Tablette'), '1,5 Tabletten');
      expect(amountWithUnit(de, 1000, 'Tablette'), '1.000 Tabletten');
    });

    test('keeps the case as typed', () {
      expect(amountWithUnit(de, 1, 'tabletten'), '1 tablette');
      expect(amountWithUnit(de, 2, 'glas'), '2 gläser');
      expect(amountWithUnit(de, 2, 'GLAS'), '2 GLÄSER');
      expect(amountWithUnit(de, 1, 'HÜBE'), '1 HUB');
      expect(amountWithUnit(de, 2, 'Kapsel'), '2 Kapseln');
    });

    test('unknown units stay as typed', () {
      expect(amountWithUnit(de, 1, 'Stück'), '1 Stück');
      expect(amountWithUnit(de, 2, 'Tropfen'), '2 Tropfen');
      expect(amountWithUnit(de, 1, 'ml'), '1 ml');
      expect(amountWithUnit(de, 2, 'Becher'), '2 Becher');
      expect(amountWithUnit(de, 1, 'Tabl.'), '1 Tabl.');
    });

    test('in the progress the target decides', () {
      ProgressCounts counts(double done, double target) => ProgressCounts(
        done: 0,
        skipped: 0,
        due: 1,
        amountDone: done,
        amountTarget: target,
      );
      expect(
        amountToday(de, counts(6, 7), 'Tablette'),
        'heute 6 von 7 Tabletten',
      );
      expect(
        amountToday(de, counts(1, 1), 'Tabletten'),
        'heute 1 von 1 Tablette',
      );
      expect(
        amountToday(de, counts(0, 1), 'Tabletten'),
        'heute 0 von 1 Tablette',
      );
      expect(
        amountToday(de, counts(1, 2), 'Tablette'),
        'heute 1 von 2 Tabletten',
      );
      expect(amountToday(de, counts(1, 2), 'ml'), 'heute 1 von 2 ml');
    });
  });

  group('parseLocalizedAmount', () {
    for (final (text, value) in [
      ('2', 2.0),
      (' 250 ', 250.0),
      ('0,5', 0.5),
      ('0.5', 0.5),
      ('1.25', 1.25),
      ('1.250', 1250.0),
      ('12.500', 12500.0),
      ('1.250,5', 1250.5),
      ('0.500', 0.5),
      ('100000', 100000.0),
      ('1 000', 1000.0),
    ]) {
      test(
        '„$text“ → $value',
        () => expect(parseLocalizedAmount(text, de.locale), value),
      );
    }

    for (final text in [
      '',
      'zwei',
      '1,2,3',
      '1.2.3',
      ',5',
      '5,',
      '-1',
      '1e3',
    ]) {
      test(
        '„$text“ is no amount',
        () => expect(parseLocalizedAmount(text, de.locale), isNull),
      );
    }
  });

  group('describeSchedule', () {
    for (final (schedule, text) in [
      (
        const RoutineSchedule.daily(interval: 1, times: ['08:00']),
        'täglich um 08:00',
      ),
      (
        const RoutineSchedule.daily(interval: 1, times: ['08:00', '20:00']),
        'täglich um 08:00 und 20:00',
      ),
      (
        const RoutineSchedule.daily(
          interval: 1,
          times: ['07:00', '12:00', '19:00'],
        ),
        'täglich um 07:00, 12:00 und 19:00',
      ),
      (
        const RoutineSchedule.daily(interval: 2, times: ['08:00']),
        'jeden 2. Tag um 08:00',
      ),
      (
        const RoutineSchedule.hourly(
          interval: 1,
          windowStart: '08:00',
          windowEnd: '20:00',
        ),
        'stündlich von 08:00 bis 20:00',
      ),
      (
        const RoutineSchedule.hourly(
          interval: 3,
          windowStart: '08:00',
          windowEnd: '20:00',
        ),
        'alle 3 Stunden von 08:00 bis 20:00',
      ),
      (
        const RoutineSchedule.weekly(
          interval: 1,
          weekdays: [Weekday.tue, Weekday.fri],
          times: ['07:00'],
        ),
        'wöchentlich am Di und Fr um 07:00',
      ),
      (
        const RoutineSchedule.weekly(
          interval: 2,
          weekdays: [Weekday.mon, Weekday.wed, Weekday.sun],
          times: ['07:00', '19:30'],
        ),
        'jede 2. Woche am Mo, Mi und So um 07:00 und 19:30',
      ),
    ]) {
      test(text, () => expect(describeSchedule(de, schedule), text));
    }

    test('interval labels for the form', () {
      expect(intervalLabel(de, Frequency.hourly, 1), 'jede Stunde');
      expect(intervalLabel(de, Frequency.hourly, 2), 'alle 2 Stunden');
      expect(intervalLabel(de, Frequency.daily, 1), 'jeden Tag');
      expect(intervalLabel(de, Frequency.daily, 3), 'jeden 3. Tag');
      expect(intervalLabel(de, Frequency.weekly, 1), 'jede Woche');
      expect(intervalLabel(de, Frequency.weekly, 2), 'jede 2. Woche');
    });

    test('the preview with start and end', () {
      const schedule = RoutineSchedule.daily(
        interval: 1,
        times: ['08:00', '20:00'],
      );
      final today = PlainDate(2026, 11, 23);
      expect(
        describeRoutinePlan(
          de,
          schedule,
          today,
          PlainDate(2026, 12, 1),
          today: today,
        ),
        'Täglich um 08:00 und 20:00, bis 01.12.2026',
      );
      expect(
        describeRoutinePlan(
          de,
          schedule,
          PlainDate(2026, 11, 25),
          null,
          today: today,
        ),
        'Täglich um 08:00 und 20:00, ab 25.11.2026',
      );
    });
  });

  group('progress texts', () {
    test('counts, amounts and the period', () {
      const today = ProgressCounts(
        done: 5,
        skipped: 0,
        due: 13,
        amountDone: 1250,
        amountTarget: 3250,
      );
      expect(progressToday(de, today), 'heute 5 von 13');
      expect(amountToday(de, today, 'ml'), 'heute 1.250 von 3.250 ml');
      expect(amountToday(de, today, null), 'heute 1.250 von 3.250');
      const noAmount = ProgressCounts(done: 1, skipped: 0, due: 2);
      expect(amountToday(de, noAmount, 'ml'), isNull);
      expect(progressWeek(de, noAmount), 'Woche 1 von 2');
      const period = ProgressCounts(
        done: 9,
        skipped: 1,
        due: 28,
        day: 6,
        days: 14,
      );
      expect(periodDayText(de, period), 'Tag 6 von 14');
    });
  });

  group('labels and dates', () {
    test('status labels from the glossary', () {
      expect(
        [for (final s in RoutineStatus.values) s.label(de)],
        ['geplant', 'aktiv', 'pausiert', 'beendet'],
      );
      expect(
        [for (final s in OccurrenceStatus.values) s.label(de)],
        ['offen', 'erledigt', 'ausgelassen', 'pausiert'],
      );
    });

    test('a date with its weekday', () {
      expect(weekdayDate(de, PlainDate(2026, 11, 27)), 'Fr, 27.11.');
      expect(weekdayDate(de, PlainDate(2026, 11, 23)), 'Mo, 23.11.');
      expect(weekdayDate(de, PlainDate(2026, 11, 29)), 'So, 29.11.');
    });

    test('when an occurrence is, relative to today', () {
      Occurrence at(PlainDate date) => Occurrence(
        routineId: 'r',
        dueAt: DateTime.utc(2026),
        date: date,
        time: '07:00',
        status: OccurrenceStatus.open,
        logId: null,
      );
      final today = PlainDate(2026, 11, 30);
      expect(occurrenceWhen(de, at(today), today), '07:00');
      expect(
        occurrenceWhen(de, at(PlainDate(2026, 12, 1)), today),
        'morgen, 07:00',
      );
      expect(
        occurrenceWhen(de, at(PlainDate(2026, 12, 4)), today),
        'Fr, 04.12., 07:00',
      );
    });

    test('lists in German', () {
      expect(joinList(de, []), '');
      expect(joinList(de, ['a']), 'a');
      expect(joinList(de, ['a', 'b']), 'a und b');
      expect(joinList(de, ['a', 'b', 'c']), 'a, b und c');
    });
  });

  group('English', () {
    test('every schedule: each frequency, interval 1 and n', () {
      for (final (schedule, text) in [
        (
          const RoutineSchedule.hourly(
            interval: 1,
            windowStart: '08:00',
            windowEnd: '20:00',
          ),
          'hourly from 08:00 to 20:00',
        ),
        (
          const RoutineSchedule.hourly(
            interval: 3,
            windowStart: '08:00',
            windowEnd: '20:00',
          ),
          'every 3 hours from 08:00 to 20:00',
        ),
        (
          const RoutineSchedule.daily(interval: 1, times: ['08:00']),
          'daily at 08:00',
        ),
        (
          const RoutineSchedule.daily(interval: 1, times: ['08:00', '20:00']),
          'daily at 08:00 and 20:00',
        ),
        (
          const RoutineSchedule.daily(
            interval: 2,
            times: ['07:00', '12:00', '19:00'],
          ),
          'every 2 days at 07:00, 12:00, and 19:00',
        ),
        (
          const RoutineSchedule.weekly(
            interval: 1,
            weekdays: [Weekday.tue, Weekday.fri],
            times: ['07:00'],
          ),
          'weekly on Tue and Fri at 07:00',
        ),
        (
          const RoutineSchedule.weekly(
            interval: 2,
            weekdays: [Weekday.mon, Weekday.wed, Weekday.sun],
            times: ['07:00', '19:30'],
          ),
          'every 2 weeks on Mon, Wed, and Sun at 07:00 and 19:30',
        ),
      ]) {
        expect(describeSchedule(en, schedule), text);
      }
    });

    test('the preview with start and end, in both languages', () {
      const schedule = RoutineSchedule.daily(interval: 1, times: ['08:00']);
      final today = PlainDate(2026, 11, 23);
      final later = PlainDate(2026, 11, 25);
      final end = PlainDate(2026, 12, 1);
      for (final (start, end, german, english) in [
        (today, null, 'Täglich um 08:00', 'Daily at 08:00'),
        (
          later,
          null,
          'Täglich um 08:00, ab 25.11.2026',
          'Daily at 08:00, from Nov 25, 2026',
        ),
        (
          today,
          end,
          'Täglich um 08:00, bis 01.12.2026',
          'Daily at 08:00, until Dec 1, 2026',
        ),
        (
          later,
          end,
          'Täglich um 08:00, ab 25.11.2026, bis 01.12.2026',
          'Daily at 08:00, from Nov 25, 2026 until Dec 1, 2026',
        ),
      ]) {
        expect(
          describeRoutinePlan(de, schedule, start, end, today: today),
          german,
        );
        expect(
          describeRoutinePlan(en, schedule, start, end, today: today),
          english,
        );
      }
    });

    test('amounts with and without a unit, singular and plural', () {
      expect(amountWithUnit(en, 1250, 'ml'), '1,250 ml');
      expect(amountWithUnit(en, 0.5, 'ml'), '0.5 ml');
      expect(amountWithUnit(en, 20, null), '20');
      expect(amountWithUnit(en, 1, 'tablets'), '1 tablet');
      expect(amountWithUnit(en, 2, 'tablet'), '2 tablets');
      // What the user typed is not translated.
      expect(amountWithUnit(en, 2, 'Stück'), '2 Stück');
      expect(amountWithUnit(en, 2, 'Tablette'), '2 Tabletten');
    });

    test('progress: counts, amounts and the period', () {
      const counts = ProgressCounts(
        done: 5,
        skipped: 0,
        due: 13,
        amountDone: 1250,
        amountTarget: 3250,
        day: 6,
        days: 14,
      );
      expect(progressToday(en, counts), 'Today: 5 of 13');
      expect(progressWeek(en, counts), 'This week: 5 of 13');
      expect(amountToday(en, counts, 'ml'), 'Today: 1,250 of 3,250 ml');
      expect(amountToday(en, counts, null), 'Today: 1,250 of 3,250');
      expect(amountWeek(en, counts, 'ml'), 'This week: 1,250 of 3,250 ml');
      expect(amountWeek(de, counts, 'ml'), 'Woche 1.250 von 3.250 ml');
      expect(periodDayText(en, counts), 'Day 6 of 14');
      const noAmount = ProgressCounts(done: 1, skipped: 0, due: 2);
      expect(amountToday(en, noAmount, 'ml'), isNull);
      expect(amountWeek(en, noAmount, 'ml'), isNull);
    });

    test('in the progress the target decides', () {
      ProgressCounts counts(double done, double target) => ProgressCounts(
        done: 0,
        skipped: 0,
        due: 1,
        amountDone: done,
        amountTarget: target,
      );
      expect(amountToday(en, counts(6, 7), 'tablet'), 'Today: 6 of 7 tablets');
      expect(amountToday(en, counts(0, 1), 'tablets'), 'Today: 0 of 1 tablet');
      expect(
        amountWeek(en, counts(1, 2), 'tablet'),
        'This week: 1 of 2 tablets',
      );
    });

    test('dates and when an occurrence is', () {
      expect(weekdayDate(en, PlainDate(2026, 11, 27)), 'Fri, Nov 27');
      expect(weekdayDate(en, PlainDate(2026, 12, 4)), 'Fri, Dec 4');
      Occurrence at(PlainDate date) => Occurrence(
        routineId: 'r',
        dueAt: DateTime.utc(2026),
        date: date,
        time: '07:00',
        status: OccurrenceStatus.open,
        logId: null,
      );
      final today = PlainDate(2026, 11, 30);
      expect(occurrenceWhen(en, at(today), today), '07:00');
      expect(
        occurrenceWhen(en, at(PlainDate(2026, 12, 1)), today),
        'tomorrow, 07:00',
      );
      expect(
        occurrenceWhen(en, at(PlainDate(2026, 12, 4)), today),
        'Fri, Dec 4, 07:00',
      );
    });
  });

  test('German: every day of 2026 with its weekday, as before', () {
    for (
      var day = DateTime.utc(2026);
      day.year == 2026;
      day = day.add(const Duration(days: 1))
    ) {
      final weekday = ['Mo', 'Di', 'Mi', 'Do', 'Fr', 'Sa', 'So'];
      String two(int n) => n.toString().padLeft(2, '0');
      expect(
        weekdayDate(de, PlainDate.fromDateTime(day)),
        '${weekday[day.weekday - 1]}, ${two(day.day)}.${two(day.month)}.',
      );
    }
  });
}

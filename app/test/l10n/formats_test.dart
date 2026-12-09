// The formats of lib/l10n/formats.dart in German and English. For German
// every result must equal today's function, so that switching the screens
// to them changes nothing visible.
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:lifelog/l10n/formats.dart';
import 'package:lifelog/model/plain_date.dart';
import 'package:lifelog/model/routine.dart';

import 'german_reference.dart';

const de = Locale('de');
const en = Locale('en');

/// Every day from [from] to [to], both included.
Iterable<PlainDate> days(PlainDate from, PlainDate to) sync* {
  var day = DateTime.utc(from.year, from.month, from.day);
  final last = DateTime.utc(to.year, to.month, to.day);
  while (!day.isAfter(last)) {
    yield PlainDate.fromDateTime(day);
    day = day.add(const Duration(days: 1));
  }
}

/// Points in time around both clock changes of 2026 and a normal day, every
/// 37 minutes (so that every minute digit appears).
Iterable<DateTime> timestamps() sync* {
  for (final start in [
    DateTime.utc(2026, 3, 28, 12),
    DateTime.utc(2026, 10, 24, 12),
    DateTime.utc(2026, 11, 3),
  ]) {
    for (var minutes = 0; minutes < 48 * 60; minutes += 37) {
      yield start.add(Duration(minutes: minutes));
    }
  }
}

const sizes = [
  0, 1, 512, 1023, 1024, 1025, 1536, 348160, 1048063, 1048575, //
  1048576, 1153434, 2516582, 10485759, 10485760, 1073741824,
];

const amounts = [
  0.0, 0.5, 1.0, 2.0, 1.5, 0.25, 12.0, 250.0, 999.0, 1000.0, 1250.0, //
  3250.5, 12345.678, 100000.0, 1000000.0, 1234567.891, 0.000001, 0.0000004,
  1.1234567, -1.5, -1250.0, -0.0000004,
];

const inputs = [
  '2', '0,5', '0.5', '1.250', '1.250,5', '1,250', '1,5', '1.5', ' 12 ', //
  '1 250', '12.5', '0.25', '1.25', '1234', '1.2345', '01.250', '1.25,5',
  '10.000', '100.000,25', '1.000.000', '', 'abc', '1,2,3', '-1', '1e3',
  '1.', ',5', '1,250.5', '1.250.5',
];

void main() {
  setUpAll(initializeFormats);

  group('German: the same as today', () {
    test(
      'formatDate = PlainDate.display, every day 2024–2027 and the edges',
      () {
        for (final day in [
          ...days(PlainDate(2024, 1, 1), PlainDate(2027, 12, 31)),
          PlainDate(1, 1, 1),
          PlainDate(99, 7, 4),
          PlainDate(999, 12, 31),
          PlainDate(9999, 12, 31),
        ]) {
          expect(formatDate(day, de), day.display, reason: day.iso);
        }
      },
    );

    test('formatDateTime = formatLocalTimestamp, formatTime = '
        'formatLocalTime', () {
      for (final time in timestamps()) {
        expect(formatDateTime(time, de), formatLocalTimestamp(time));
        expect(formatTime(time, de), formatLocalTime(time));
      }
    });

    test('formatDateAndTime = PlainDate.display, a comma and '
        'formatLocalTime, as the timeline joined them', () {
      for (final day in [
        PlainDate(2026, 3, 29),
        PlainDate(2026, 10, 25),
        PlainDate(2026, 11, 3),
        PlainDate(1, 1, 1),
        PlainDate(9999, 12, 31),
      ]) {
        for (final time in timestamps()) {
          expect(
            formatDateAndTime(day, time, de),
            '${day.display}, ${formatLocalTime(time)}',
          );
        }
      }
    });

    test('formatMonthYear = monthNames and the year', () {
      for (final year in [2025, 2026]) {
        for (var month = 1; month <= 12; month++) {
          expect(
            formatMonthYear(year, month, de),
            '${monthNames[month - 1]} $year',
          );
        }
      }
    });

    test('formatWeekdayShort = weekdayLabels', () {
      for (final day in Weekday.values) {
        expect(formatWeekdayShort(day, de), weekdayLabels[day]);
      }
    });

    test('formatFileSize = formatSize', () {
      for (final bytes in sizes) {
        expect(formatFileSize(bytes, de), formatSize(bytes), reason: '$bytes');
      }
    });

    test('formatLocalizedAmount = formatAmount', () {
      for (final value in amounts) {
        expect(
          formatLocalizedAmount(value, de),
          formatAmount(value),
          reason: '$value',
        );
      }
    });

    test('parseLocalizedAmount = parseAmount', () {
      for (final text in inputs) {
        expect(
          parseLocalizedAmount(text, de),
          parseAmount(text),
          reason: '"$text"',
        );
      }
    });

    test('formatPercent = the former „83 %“ of the verification, with a '
        'no-break space', () {
      for (var percent = 0; percent <= 100; percent++) {
        expect(
          formatPercent(percent, de),
          '$percent %',
          reason: '$percent',
        );
      }
    });
  });

  group('examples', () {
    test('percentages', () {
      expect(formatPercent(83, en), '83%');
      expect(formatPercent(0, en), '0%');
      expect(formatPercent(100, en), '100%');
      expect(formatPercent(66, en), '66%');
    });

    test('dates', () {
      final october14 = PlainDate(2026, 10, 14);
      expect(formatDate(october14, de), '14.10.2026');
      expect(formatDate(october14, en), 'Oct 14, 2026');
      expect(formatDate(PlainDate(2026, 3, 1), de), '01.03.2026');
      expect(formatDate(PlainDate(2026, 3, 1), en), 'Mar 1, 2026');
    });

    test('date and time, time (local, 24 hours)', () {
      final evening = DateTime(2026, 11, 3, 19, 42);
      expect(formatDateTime(evening, de), '03.11.2026, 19:42');
      expect(formatDateTime(evening, en), 'Nov 3, 2026, 19:42');
      expect(formatTime(evening, de), '19:42');
      expect(formatTime(evening, en), '19:42');
      expect(formatTime(DateTime(2026, 11, 3, 8, 5), en), '08:05');
    });

    test('a plain date with a time, joined like formatDateTime', () {
      final october14 = PlainDate(2026, 10, 14);
      final evening = DateTime(2026, 11, 3, 19, 42);
      expect(formatDateAndTime(october14, evening, de), '14.10.2026, 19:42');
      expect(formatDateAndTime(october14, evening, en), 'Oct 14, 2026, 19:42');
      // The date stays as it is, also when the time is on another day in UTC.
      final earlyLocal = DateTime(2026, 11, 3, 0, 30);
      expect(
        formatDateAndTime(october14, earlyLocal, en),
        'Oct 14, 2026, 00:30',
      );
    });

    test('month and year', () {
      expect(formatMonthYear(2026, 10, de), 'Oktober 2026');
      expect(formatMonthYear(2026, 10, en), 'October 2026');
      expect(formatMonthYear(2026, 3, de), 'März 2026');
    });

    test('weekdays', () {
      expect(
        [for (final d in Weekday.values) formatWeekdayShort(d, de)],
        [
          'Mo', 'Di', 'Mi', 'Do', 'Fr', 'Sa', 'So', //
        ],
      );
      expect(
        [for (final d in Weekday.values) formatWeekdayShort(d, en)],
        [
          'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun', //
        ],
      );
    });

    test('file sizes', () {
      expect(formatFileSize(512, de), '512 Bytes');
      expect(formatFileSize(512, en), '512 bytes');
      expect(formatFileSize(348160, de), '340 KB');
      expect(formatFileSize(348160, en), '340 KB');
      expect(formatFileSize(2516582, de), '2,4 MB');
      expect(formatFileSize(2516582, en), '2.4 MB');
    });

    test('bytes from the ARB files: German always „Bytes“, English plural', () {
      expect(
        [
          for (final n in [0, 1, 512, 1023]) formatFileSize(n, de),
        ],
        [
          '0 Bytes', '1 Bytes', '512 Bytes', '1023 Bytes', //
        ],
      );
      expect(
        [
          for (final n in [0, 1, 512, 1023]) formatFileSize(n, en),
        ],
        [
          '0 bytes', '1 byte', '512 bytes', '1023 bytes', //
        ],
      );
    });

    test('amounts', () {
      expect(formatLocalizedAmount(1250, de), '1.250');
      expect(formatLocalizedAmount(1250, en), '1,250');
      expect(formatLocalizedAmount(0.5, de), '0,5');
      expect(formatLocalizedAmount(0.5, en), '0.5');
      expect(formatLocalizedAmount(2, en), '2');
      expect(formatLocalizedAmount(1234567.891, en), '1,234,567.891');
      expect(formatLocalizedAmount(-1.5, en), '-1.5');
    });

    test('amounts without a thousands separator', () {
      expect(formatPlainAmount(1500, de), '1500');
      expect(formatPlainAmount(1500, en), '1500');
      expect(formatPlainAmount(100000, de), '100000');
      expect(formatPlainAmount(1250.5, de), '1250,5');
      expect(formatPlainAmount(1250.5, en), '1250.5');
      expect(formatPlainAmount(0.5, de), '0,5');
      expect(formatPlainAmount(2, en), '2');
    });

    test('reading amounts: „1,5“ and „1.5“ in both languages', () {
      for (final locale in [de, en]) {
        expect(parseLocalizedAmount('1,5', locale), 1.5, reason: '$locale');
        expect(parseLocalizedAmount('1.5', locale), 1.5, reason: '$locale');
      }
    });

    test('reading amounts: thousands as the language writes them', () {
      expect(parseLocalizedAmount('1.250', de), 1250);
      expect(parseLocalizedAmount('1,250', en), 1250);
      expect(parseLocalizedAmount('1,250.5', en), 1250.5);
      expect(parseLocalizedAmount('1.250,5', de), 1250.5);
      // The other language's grouping reads as a decimal point.
      expect(parseLocalizedAmount('1,250', de), 1.25);
      expect(parseLocalizedAmount('1.250', en), 1.25);
      for (final text in ['', 'abc', '1,2,3', '-1', '1.', ',5']) {
        expect(parseLocalizedAmount(text, en), isNull, reason: '"$text"');
      }
    });
  });
}

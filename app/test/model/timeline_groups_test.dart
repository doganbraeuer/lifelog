import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:lifelog/api/api_client.dart';
import 'package:lifelog/l10n/formats.dart';
import 'package:lifelog/model/plain_date.dart';
import 'package:lifelog/model/entry.dart';
import 'package:lifelog/model/timeline_groups.dart';

/// Entry with document date and import time in **local** time.
EntrySummary e(String id, PlainDate? date, DateTime importedLocal) =>
    EntrySummary(
      id: id,
      module: 'health',
      type: 'other',
      documentDate: date,
      importedAt: importedLocal.toUtc(),
      issuer: null,
    );

/// Groups as text, e.g. „Oktober 2026: a, b“ (lists in records would be
/// compared by identity, not by content).
List<String> summary(List<TimelineGroup> groups) => [
  for (final g in groups)
    '${g.title}: ${g.entries.map((x) => x.id).join(', ')}',
];

const de = Locale('de');
const en = Locale('en');

void main() {
  // The month titles come from intl's date data (formatMonthYear).
  setUpAll(initializeFormats);

  final today = DateTime(2026, 11, 3, 12);

  group('by document date', () {
    test('months in the order of the backend, without date at the end', () {
      // This is how the backend returns descending: without date already last.
      final list = [
        e('a', PlainDate(2026, 10, 14), today),
        e('b', PlainDate(2026, 10, 2), today),
        e('c', PlainDate(2026, 9, 30), today),
        e('d', null, today),
      ];
      expect(summary(groupTimeline(list, Sort.documentDate, de)), [
        'Oktober 2026: a, b',
        'September 2026: c',
        'Ohne Datum: d',
      ]);
    });

    test('ascending and across the turn of the year', () {
      final list = [
        e('a', PlainDate(2025, 12, 31), today),
        e('b', PlainDate(2026, 1, 1), today),
        e('c', PlainDate(2026, 1, 20), today),
      ];
      expect(summary(groupTimeline(list, Sort.documentDate, de)), [
        'Dezember 2025: a',
        'Januar 2026: b, c',
      ]);
    });

    test('without date ends up last, even if it is in the middle', () {
      final list = [
        e('a', null, today),
        e('b', PlainDate(2026, 3, 1), today),
        e('c', null, today),
      ];
      expect(summary(groupTimeline(list, Sort.documentDate, de)), [
        'März 2026: b',
        'Ohne Datum: a, c',
      ]);
    });

    test('month from the plain date, no time zone', () {
      // 1 October stays October, no matter how late it was imported.
      final list = [e('a', PlainDate(2026, 10, 1), DateTime(2026, 9, 30, 23))];
      expect(
        groupTimeline(list, Sort.documentDate, de).single.title,
        'Oktober 2026',
      );
    });
  });

  group('by import date', () {
    test('month in local time, entries without document date as usual', () {
      final list = [
        e('a', null, DateTime(2026, 11, 1, 0, 30)),
        e('b', PlainDate(2026, 10, 14), DateTime(2026, 10, 31, 23, 30)),
        e('c', PlainDate(2026, 1, 1), DateTime(2026, 10, 2)),
      ];
      expect(summary(groupTimeline(list, Sort.importedAt, de)), [
        'November 2026: a',
        'Oktober 2026: b, c',
      ]);
    });
  });

  group('„Noch nicht fertig“', () {
    /// An entry with a known [status] that is not read yet: no type, no
    /// date, as the backend returns it.
    EntrySummary pending(String id, EntryStatus status) => EntrySummary(
      id: id,
      module: 'health',
      type: null,
      documentDate: null,
      importedAt: today.toUtc(),
      issuer: null,
      status: status,
      statusKnown: true,
    );

    EntrySummary read(String id, PlainDate date) => EntrySummary(
      id: id,
      module: 'health',
      type: 'other',
      documentDate: date,
      importedAt: today.toUtc(),
      issuer: null,
      statusKnown: true,
    );

    for (final sort in Sort.values) {
      test('processing and failed at the top, in the order of the backend '
          '(${sort.name})', () {
        // The backend puts them first; the app keeps that order.
        final list = [
          pending('p1', EntryStatus.processing),
          pending('f1', EntryStatus.failed),
          pending('p2', EntryStatus.processing),
          read('a', PlainDate(2026, 11, 2)),
          e('d', null, today),
        ];
        final groups = summary(groupTimeline(list, sort, de));
        expect(groups.first, 'Noch nicht fertig: p1, f1, p2');
        // Not again in a month group or in „Ohne Datum“.
        expect(groups.skip(1).join(), isNot(matches(RegExp('p1|f1|p2'))));
        expect(groups, hasLength(sort == Sort.documentDate ? 3 : 2));
      });
    }

    test('not first in the list: still in the group at the top', () {
      final list = [
        read('a', PlainDate(2026, 11, 2)),
        pending('p1', EntryStatus.processing),
      ];
      expect(summary(groupTimeline(list, Sort.documentDate, de)), [
        'Noch nicht fertig: p1',
        'November 2026: a',
      ]);
    });

    test('without a known status (older backend): no such group', () {
      final list = [e('a', PlainDate(2026, 11, 2), today), e('b', null, today)];
      final titles = groupTimeline(
        list,
        Sort.documentDate,
        de,
      ).map((g) => g.title);
      expect(titles, isNot(contains('Noch nicht fertig')));
    });

    test('only read entries: no such group', () {
      final list = [read('a', PlainDate(2026, 11, 2))];
      expect(groupTimeline(list, Sort.documentDate, de).map((g) => g.title), [
        'November 2026',
      ]);
    });
  });

  test('empty list', () {
    expect(groupTimeline([], Sort.documentDate, de), isEmpty);
    expect(groupTimeline([], Sort.importedAt, de), isEmpty);
  });

  test('all month names German', () {
    final list = [
      for (var month = 1; month <= 12; month++)
        e('m$month', PlainDate(2026, month, 1), today),
    ];
    expect(groupTimeline(list, Sort.documentDate, de).map((g) => g.title), [
      'Januar 2026', 'Februar 2026', 'März 2026', 'April 2026', //
      'Mai 2026', 'Juni 2026', 'Juli 2026', 'August 2026',
      'September 2026', 'Oktober 2026', 'November 2026', 'Dezember 2026',
    ]);
  });

  test('month titles in English', () {
    final list = [
      e('a', PlainDate(2026, 10, 14), today),
      e('b', PlainDate(2026, 3, 1), today),
    ];
    expect(summary(groupTimeline(list, Sort.documentDate, en)), [
      'October 2026: a',
      'March 2026: b',
    ]);
  });

  test('the groups at the top and at the end in English', () {
    final list = [
      EntrySummary(
        id: 'p',
        module: 'health',
        type: null,
        documentDate: null,
        importedAt: today.toUtc(),
        issuer: null,
        status: EntryStatus.processing,
        statusKnown: true,
      ),
      e('a', PlainDate(2026, 10, 14), today),
      e('d', null, today),
    ];
    expect(summary(groupTimeline(list, Sort.documentDate, en)), [
      'Not ready yet: p',
      'October 2026: a',
      'No date: d',
    ]);
  });
}

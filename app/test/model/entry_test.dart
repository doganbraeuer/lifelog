import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:lifelog/model/plain_date.dart';
import 'package:lifelog/model/entry.dart';

/// Full entry from docs/API.md, section 2.
const sampleJson = '''
{
  "id": "6727a1f3c2b4e5d6f7a8b9c0",
  "module": "health",
  "type": "lab_report",
  "documentDate": "2026-10-14",
  "importedAt": "2026-11-03T18:42:07Z",
  "issuer": "Labor Muster GmbH, Salzburg",
  "fullText": "Labor Muster GmbH\\nHämoglobin 14,2 g/dl",
  "facts": [
    { "id": "f1", "name": "Hämoglobin", "value": "14,2", "unit": "g/dl" },
    { "id": "f2", "name": "Leukozyten", "value": "6,8", "unit": "G/l" },
    { "id": "f3", "name": "CRP", "value": "<0,5", "unit": "mg/dl" },
    { "id": "f4", "name": "Befundart", "value": "Blutbild klein" }
  ],
  "file": {
    "id": "6727a1f3c2b4e5d6f7a8b9c1",
    "fileName": "befund_oktober.pdf",
    "mimeType": "application/pdf",
    "size": 184320,
    "sha256": "3f8a1c0e9b7d2f4a6c5e8b1d0a9f7e3c2b4d6a8f0e1c3b5d7a9f2e4c6b8d0a1f"
  },
  "corrections": [
    {
      "field": "facts.f2.value",
      "recognized": "6,3",
      "corrected": "6,8",
      "correctedAt": "2026-11-03T19:05:31Z"
    }
  ]
}
''';

Map<String, dynamic> sample() => jsonDecode(sampleJson) as Map<String, dynamic>;

void main() {
  test('reads the full entry', () {
    final entry = Entry.fromJson(sample());
    expect(entry.id, '6727a1f3c2b4e5d6f7a8b9c0');
    expect(entry.module, 'health');
    expect(entry.documentDate, PlainDate(2026, 10, 14));
    expect(entry.importedAt, DateTime.utc(2026, 11, 3, 18, 42, 7));
    expect(entry.importedAt.isUtc, isTrue);
    expect(entry.facts, hasLength(4));
    expect(entry.facts[2].value, '<0,5');
    expect(entry.facts[3].unit, isNull);
    expect(entry.file.isPdf, isTrue);
    expect(entry.file.size, 184320);
  });

  test('corrections can be looked up per field', () {
    final entry = Entry.fromJson(sample());
    expect(entry.correctionFor('facts.f2.value')?.recognized, '6,3');
    expect(entry.correctionFor('documentDate'), isNull);
    expect(entry.isFactCorrected('f2'), isTrue);
    expect(entry.isFactCorrected('f1'), isFalse);
  });

  test('null for documentDate and issuer', () {
    final json = sample()
      ..['documentDate'] = null
      ..['issuer'] = null;
    final summary = EntrySummary.fromJson(json);
    expect(summary.documentDate, isNull);
    expect(summary.issuer, isNull);
  });

  test('wrong data throws FormatException', () {
    expect(() => Entry.fromJson(sample()..remove('id')), throwsFormatException);
    expect(
      () => Entry.fromJson(sample()..['documentDate'] = '14.10.2026'),
      throwsFormatException,
    );
    expect(
      () => Entry.fromJson(sample()..['facts'] = 'keine Liste'),
      throwsFormatException,
    );
    expect(
      () => Entry.fromJson(sample()..['importedAt'] = 'gestern'),
      throwsFormatException,
    );
  });

  group('processing status and review (section 2)', () {
    test('a failed entry: status, error, type null, file name', () {
      final json = sample()
        ..['type'] = null
        ..['documentDate'] = null
        ..['issuer'] = null
        ..['fullText'] = ''
        ..['facts'] = <dynamic>[]
        ..['corrections'] = <dynamic>[]
        ..['status'] = 'failed'
        ..['error'] = {
          'code': 'UNREADABLE',
          'message': 'Darauf ist kein lesbares Dokument zu erkennen.',
        }
        ..['needsReview'] = false
        ..['reviewedAt'] = null;
      final entry = Entry.fromJson(json);
      expect(entry.statusKnown, isTrue);
      expect(entry.status, EntryStatus.failed);
      expect(entry.isFailed, isTrue);
      expect(entry.isProcessing, isFalse);
      expect(entry.type, isNull);
      expect(entry.error?.code, 'UNREADABLE');
      expect(entry.error?.message, startsWith('Darauf ist kein'));
      // The full entry takes the name from file.fileName.
      expect(entry.fileName, 'befund_oktober.pdf');
      expect(entry.needsOpenReview, isFalse);
    });

    test('the short form reads fileName and processing', () {
      final summary = EntrySummary.fromJson({
        'id': '6750a1b2c3d4e5f6a7b8c9d0',
        'module': 'health',
        'type': null,
        'documentDate': null,
        'documentDateSource': 'document',
        'importedAt': '2026-12-03T09:12:44Z',
        'issuer': null,
        'fileName': 'befund_2024_03.pdf',
        'status': 'processing',
        'error': null,
        'needsReview': false,
        'reviewedAt': null,
      });
      expect(summary.isProcessing, isTrue);
      expect(summary.fileName, 'befund_2024_03.pdf');
      expect(summary.error, isNull);
    });

    test('ready: needsReview and reviewedAt decide needsOpenReview', () {
      Entry read(bool needsReview, String? reviewedAt) => Entry.fromJson(
        sample()
          ..['status'] = 'ready'
          ..['error'] = null
          ..['needsReview'] = needsReview
          ..['reviewedAt'] = reviewedAt,
      );
      expect(read(true, null).needsOpenReview, isTrue);
      expect(read(false, null).needsOpenReview, isFalse);
      final reviewed = read(true, '2026-12-03T10:00:00Z');
      expect(reviewed.needsOpenReview, isFalse);
      expect(reviewed.reviewedAt, DateTime.utc(2026, 12, 3, 10));
    });

    test('reviewReasons: the reasons in the order of the backend', () {
      Entry read(Object? reasons) =>
          Entry.fromJson(sample()..['reviewReasons'] = reasons);
      final reasons = read([
        {'reason': 'not_found', 'field': 'documentDate'},
        {'reason': 'read_differently', 'field': 'facts.f2'},
        for (final code in [
          'more_values',
          'no_second_reading',
          'older_check',
          'nothing_recognized',
          'not_checked',
        ])
          {'reason': code, 'field': null},
      ]).reviewReasons!;
      expect(
        [for (final r in reasons) (r.kind, r.field)],
        [
          (ReviewReasonKind.notFound, 'documentDate'),
          (ReviewReasonKind.readDifferently, 'facts.f2'),
          (ReviewReasonKind.moreValues, null),
          (ReviewReasonKind.noSecondReading, null),
          (ReviewReasonKind.olderCheck, null),
          (ReviewReasonKind.nothingRecognized, null),
          (ReviewReasonKind.notChecked, null),
        ],
      );
      expect(read(<dynamic>[]).reviewReasons, isEmpty);

      // A reason a newer backend adds, also without the key `field`.
      final unknown = read([
        {'reason': 'blurry_photo'},
      ]).reviewReasons!.single;
      expect(unknown.kind, ReviewReasonKind.unknown);
      expect(unknown.field, isNull);
    });

    test('reviewReasons missing (older backend): null, not empty', () {
      expect(Entry.fromJson(sample()).reviewReasons, isNull);
    });

    test('missing status (older backend): ready, statusKnown false', () {
      final entry = Entry.fromJson(sample());
      expect(entry.statusKnown, isFalse);
      expect(entry.status, EntryStatus.ready);
      expect(entry.needsReview, isFalse);
      expect(entry.reviewedAt, isNull);
      expect(entry.error, isNull);
      // Even with needsReview, an unknown status asks for nothing.
      expect(
        Entry.fromJson(sample()..['needsReview'] = true).needsOpenReview,
        isFalse,
      );
    });

    test('unknown status (newer backend): like a missing one', () {
      final entry = Entry.fromJson(sample()..['status'] = 'queued');
      expect(entry.statusKnown, isFalse);
      expect(entry.status, EntryStatus.ready);
      expect(entry.isProcessing, isFalse);
      expect(entry.isFailed, isFalse);
    });

    test('wrong types still throw FormatException', () {
      expect(
        () => Entry.fromJson(sample()..['needsReview'] = 'ja'),
        throwsFormatException,
      );
      expect(
        () => Entry.fromJson(sample()..['error'] = 'kaputt'),
        throwsFormatException,
      );
      expect(
        () => Entry.fromJson(sample()..['reviewedAt'] = 'gestern'),
        throwsFormatException,
      );
      for (final wrong in <Object>[
        'not_checked',
        ['not_checked'],
        [
          {'field': 'issuer'},
        ],
        [
          {'reason': 'not_found', 'field': 1},
        ],
      ]) {
        expect(
          () => Entry.fromJson(sample()..['reviewReasons'] = wrong),
          throwsFormatException,
          reason: '$wrong',
        );
      }
    });
  });
}

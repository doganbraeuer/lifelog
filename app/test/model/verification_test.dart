import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:lifelog/model/entry.dart';
import 'package:lifelog/model/verification.dart';

import 'entry_test.dart' show sample;

/// `verification` of the full entry in docs/API.md, section 2.
const apiExample = '''
{
  "status": "checked",
  "reason": null,
  "source": "pdf_text",
  "engine": "pdftotext 26.11.0",
  "checkedAt": "2026-11-03T19:05:31Z",
  "confirmed": 5,
  "corrected": 1,
  "total": 6,
  "matchPercent": 83,
  "fields": [
    { "field": "documentDate", "status": "confirmed", "source": "pdf_text", "confidence": null,
      "locations": [{ "page": 1, "x": 0.2803, "y": 0.1821, "width": 0.1105, "height": 0.0142 }] },
    { "field": "issuer", "status": "confirmed", "source": "pdf_text", "confidence": null,
      "locations": [{ "page": 1, "x": 0.1210, "y": 0.0702, "width": 0.2104, "height": 0.0160 },
                    { "page": 1, "x": 0.3391, "y": 0.0911, "width": 0.0802, "height": 0.0139 }] },
    { "field": "facts.f1", "status": "confirmed", "source": "pdf_text", "confidence": null,
      "locations": [{ "page": 1, "x": 0.3012, "y": 0.2950, "width": 0.1120, "height": 0.0145 }] },
    { "field": "facts.f2", "status": "corrected_confirmed", "source": "pdf_text", "confidence": null,
      "locations": [{ "page": 1, "x": 0.3018, "y": 0.3157, "width": 0.0988, "height": 0.0143 }] },
    { "field": "facts.f3", "status": "unconfirmed", "source": null, "confidence": null, "locations": [] },
    { "field": "facts.f4", "status": "confirmed", "source": "pdf_text", "confidence": null,
      "locations": [{ "page": 1, "x": 0.2590, "y": 0.3571, "width": 0.1702, "height": 0.0151 }] }
  ]
}
''';

Map<String, dynamic> example() =>
    jsonDecode(apiExample) as Map<String, dynamic>;

Map<String, dynamic> unchecked(String reason) => {
  'status': 'unchecked',
  'reason': reason,
  'source': null,
  'engine': null,
  'checkedAt': null,
  'confirmed': 0,
  'corrected': 0,
  'total': 0,
  'matchPercent': null,
  'fields': <dynamic>[],
};

void main() {
  test('reads the example from docs/API.md completely', () {
    final v = Verification.fromJson(example());
    expect(v.status, VerificationStatus.checked);
    expect(v.isChecked, isTrue);
    expect(v.reason, isNull);
    expect(v.source, VerificationSource.pdfText);
    expect(v.engine, 'pdftotext 26.11.0');
    expect(v.checkedAt, DateTime.utc(2026, 11, 3, 19, 5, 31));
    expect(v.confirmed, 5);
    expect(v.corrected, 1);
    expect(v.total, 6);
    expect(v.matchPercent, 83);
    expect(v.fields.map((f) => f.field), [
      'documentDate',
      'issuer',
      'facts.f1',
      'facts.f2',
      'facts.f3',
      'facts.f4',
    ]);

    final issuer = v.checkFor('issuer')!;
    expect(issuer.status, FieldCheckStatus.confirmed);
    expect(issuer.source, VerificationSource.pdfText);
    expect(issuer.confidence, isNull);
    expect(issuer.locations, hasLength(2));
    final second = issuer.locations[1] as PageLocation;
    expect(second.page, 1);
    expect(second.x, 0.3391);
    expect(second.y, 0.0911);
    expect(second.width, 0.0802);
    expect(second.height, 0.0139);

    expect(v.checkFor('facts.f2')!.status, FieldCheckStatus.correctedConfirmed);
    final crp = v.checkFor('facts.f3')!;
    expect(crp.status, FieldCheckStatus.unconfirmed);
    expect(crp.source, isNull);
    expect(crp.locations, isEmpty);
    expect(v.checkFor('facts.f9'), isNull);
  });

  test('a field confirmed by OCR carries its confidence', () {
    final check = FieldCheck.fromJson(
      jsonDecode('''
        { "field": "facts.f1", "status": "confirmed", "source": "ocr", "confidence": 93,
          "locations": [{ "page": 1, "x": 0, "y": 1, "width": 0.5, "height": 0.1 }] }
      ''') as Map<String, dynamic>,
    );
    expect(check.source, VerificationSource.ocr);
    expect(check.confidence, 93.0);
    // Whole numbers are allowed for fractions too (0 and 1 are edges).
    final location = check.locations.single as PageLocation;
    expect(location.x, 0.0);
    expect(location.y, 1.0);
  });

  test('a text import has ranges in code points of fullText', () {
    const fullText = 'Größe 182 cm\nGewicht 81 kg';
    final check = FieldCheck.fromJson({
      'field': 'facts.f1',
      'status': 'confirmed',
      'source': 'text',
      'confidence': null,
      'locations': [
        {'start': 6, 'end': 12},
      ],
    });
    final location = check.locations.single as TextLocation;
    expect(location.start, 6);
    expect(location.end, 12);
    expect(location.textIn(fullText), '182 cm');
    // Code points, not UTF-16 units: an emoji counts as one.
    expect(const TextLocation(start: 2, end: 4).textIn('a🙂bc'), 'bc');
  });

  group('utf16Range: code points to Dart string indices', () {
    test('umlauts are one code unit each, so nothing shifts', () {
      const text = 'Hämoglobin 14,2 g/dl';
      const location = TextLocation(start: 11, end: 20);
      expect(location.utf16Range(text), (11, 20));
      final (start, end) = location.utf16Range(text);
      expect(text.substring(start, end), '14,2 g/dl');
    });

    test('an emoji before the range shifts it by one code unit', () {
      const text = 'Puls 🫀 64/min';
      // Code points: „Puls “ 0–4, 🫀 5, „ “ 6, „64/min“ 7–12.
      const location = TextLocation(start: 7, end: 13);
      expect(location.textIn(text), '64/min');
      final (start, end) = location.utf16Range(text);
      expect((start, end), (8, 14));
      expect(text.substring(start, end), '64/min');
    });

    test('an emoji inside the range counts twice', () {
      const text = 'Ä 🙂🙂 Ö';
      const location = TextLocation(start: 2, end: 4);
      expect(location.utf16Range(text), (2, 6));
      expect(location.textIn(text), '🙂🙂');
    });

    test('agrees with textIn for every range of a mixed text', () {
      const text = 'Größe 🙂 182 cm\n✅ Gewicht 81 kg 👍';
      final length = text.runes.length;
      for (var start = 0; start <= length; start++) {
        for (var end = start; end <= length; end++) {
          final location = TextLocation(start: start, end: end);
          final (from, to) = location.utf16Range(text);
          expect(text.substring(from, to), location.textIn(text));
        }
      }
    });

    test('offsets beyond the text are clamped to its end', () {
      expect(const TextLocation(start: 3, end: 99).utf16Range('a🙂b'), (4, 4));
      expect(const TextLocation(start: 1, end: 99).utf16Range('a🙂b'), (1, 4));
      expect(const TextLocation(start: 0, end: 0).utf16Range(''), (0, 0));
    });
  });

  test('every status of a field', () {
    for (final (code, status) in [
      ('confirmed', FieldCheckStatus.confirmed),
      ('unconfirmed', FieldCheckStatus.unconfirmed),
      ('corrected_confirmed', FieldCheckStatus.correctedConfirmed),
      ('corrected_unconfirmed', FieldCheckStatus.correctedUnconfirmed),
    ]) {
      expect(FieldCheckStatus.parse(code), status, reason: code);
    }
    expect(FieldCheckStatus.confirmed.isFound, isTrue);
    expect(FieldCheckStatus.correctedConfirmed.isFound, isTrue);
    expect(FieldCheckStatus.unconfirmed.isNotFound, isTrue);
    expect(FieldCheckStatus.correctedUnconfirmed.isNotFound, isTrue);
    expect(FieldCheckStatus.unknown.isFound, isFalse);
    expect(FieldCheckStatus.unknown.isNotFound, isFalse);
  });

  group('values only a second model confirmed (source: model)', () {
    Map<String, dynamic> field(String name, String status, String? source) => {
      'field': name,
      'status': status,
      'source': source,
      'confidence': null,
      'locations': <dynamic>[],
    };

    test('the source is read, and the field is not found in the original', () {
      expect(VerificationSource.parse('model'), VerificationSource.model);
      final check = FieldCheck.fromJson(
        field('facts.f1', 'confirmed', 'model'),
      );
      expect(check.source, VerificationSource.model);
      expect(check.isModelConfirmed, isTrue);
      expect(check.isFoundInOriginal, isFalse);
    });

    test('every other source is found in the original', () {
      for (final source in ['pdf_text', 'ocr', 'text']) {
        final check = FieldCheck.fromJson(
          field('facts.f1', 'confirmed', source),
        );
        expect(check.isModelConfirmed, isFalse, reason: source);
        expect(check.isFoundInOriginal, isTrue, reason: source);
      }
      final missing = FieldCheck.fromJson(
        field('facts.f1', 'unconfirmed', null),
      );
      expect(missing.isModelConfirmed, isFalse);
      expect(missing.isFoundInOriginal, isFalse);
    });

    test('a corrected field is neither of both (never sent)', () {
      final check = FieldCheck.fromJson(
        field('facts.f1', 'corrected_confirmed', 'model'),
      );
      expect(check.isModelConfirmed, isFalse);
      expect(check.isFoundInOriginal, isFalse);
    });

    test('the counters: confirmed includes them, foundInOriginal not', () {
      final v = Verification.fromJson(
        example()
          ..['source'] = 'ocr'
          ..['confirmed'] = 4
          ..['total'] = 5
          ..['matchPercent'] = 80
          ..['fields'] = [
            field('documentDate', 'confirmed', 'ocr'),
            field('issuer', 'confirmed', 'model'),
            field('facts.f1', 'confirmed', 'model'),
            field('facts.f2', 'corrected_confirmed', 'ocr'),
            field('facts.f3', 'unconfirmed', null),
          ],
      );
      expect(v.confirmed, 4);
      expect(v.modelConfirmed, 2);
      expect(v.foundInOriginal, 2);

      // Without such fields both counts are the backend's number.
      final lab = Verification.fromJson(example());
      expect(lab.modelConfirmed, 0);
      expect(lab.foundInOriginal, lab.confirmed);
    });
  });

  test('unchecked with every reason from docs/API.md', () {
    for (final reason in VerificationReason.values) {
      if (reason == VerificationReason.unknown) continue;
      final v = Verification.fromJson(unchecked(reason.code));
      expect(v.isChecked, isFalse);
      expect(v.reason, reason);
      expect(v.source, isNull);
      expect(v.checkedAt, isNull);
      expect(v.matchPercent, isNull);
      expect(v.fields, isEmpty);
    }
  });

  test('mixed source and engine of both programs', () {
    final json = example()
      ..['source'] = 'mixed'
      ..['engine'] = 'pdftotext 26.11.0, tesseract 5.5.4 deu';
    final v = Verification.fromJson(json);
    expect(v.source, VerificationSource.mixed);
    expect(v.engine, 'pdftotext 26.11.0, tesseract 5.5.4 deu');
  });

  test('unknown values from a newer backend do not break the entry', () {
    final v = Verification.fromJson(
      unchecked('disk_full')..['source'] = 'paddle',
    );
    expect(v.reason, VerificationReason.unknown);
    expect(v.source, VerificationSource.unknown);
    final field = FieldCheck.fromJson({
      'field': 'facts.f1',
      'status': 'value_confirmed_unit_uncertain',
      'source': null,
      'confidence': null,
      'locations': <dynamic>[],
    });
    expect(field.status, FieldCheckStatus.unknown);
    // An unknown status counts as not checked.
    expect(
      Verification.fromJson(example()..['status'] = 'pending').isChecked,
      isFalse,
    );
  });

  test('wrong types throw FormatException', () {
    expect(
      () => Verification.fromJson(example()..['total'] = '6'),
      throwsFormatException,
    );
    expect(
      () => Verification.fromJson(example()..['matchPercent'] = 83.4),
      throwsFormatException,
    );
    expect(
      () => Verification.fromJson(example()..['fields'] = null),
      throwsFormatException,
    );
    expect(
      () => Verification.fromJson(example()..['checkedAt'] = 'gestern'),
      throwsFormatException,
    );
    expect(
      () => Location.fromJson({
        'page': 1,
        'x': '0.1',
        'y': 0,
        'width': 0,
        'height': 0,
      }),
      throwsFormatException,
    );
    expect(
      () => Location.fromJson({'start': 1, 'end': null}),
      throwsFormatException,
    );
  });

  group('in the entry', () {
    test('is read with the full entry', () {
      final entry = Entry.fromJson(sample()..['verification'] = example());
      expect(entry.verification.isChecked, isTrue);
      expect(entry.verification.total, 6);
    });

    test('an entry without verification counts as not checked', () {
      final json = sample()..remove('verification');
      final entry = Entry.fromJson(json);
      expect(entry.verification.isChecked, isFalse);
      expect(entry.verification.reason, VerificationReason.notRun);
      expect(entry.verification.fields, isEmpty);

      final withNull = Entry.fromJson(sample()..['verification'] = null);
      expect(withNull.verification.reason, VerificationReason.notRun);
    });

    test('verification that is not an object throws', () {
      expect(
        () => Entry.fromJson(sample()..['verification'] = 'checked'),
        throwsFormatException,
      );
    });
  });
}

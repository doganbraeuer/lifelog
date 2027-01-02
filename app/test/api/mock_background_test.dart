import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:lifelog/api/api_client.dart';
import 'package:lifelog/api/api_exception.dart';
import 'package:lifelog/api/mock/mock_data.dart' show sampleCount;
import 'package:lifelog/api/mock/mock_status.dart';
import 'package:lifelog/api/mock/mock_verification.dart';
import 'package:lifelog/api/mock_api_client.dart';
import 'package:lifelog/model/entry.dart';
import 'package:lifelog/model/entry_patch.dart';
import 'package:lifelog/model/verification.dart';

import '../helpers.dart';

// Background uploads in the mock (docs/API.md 3.1 "In the background",
// 3.2 status=all, 3.30, 3.31, section 2 "Processing status and review").

Uint8List pdf(String content) =>
    Uint8List.fromList(utf8.encode('%PDF-1.4 $content'));

Uint8List jpeg(String content) =>
    Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0, ...utf8.encode(content)]);

/// The [ApiException] of [call]; fails if there is none.
Future<ApiException> errorOf(Future<Object?> call) async {
  try {
    await call;
  } on ApiException catch (e) {
    return e;
  }
  fail('expected an ApiException');
}

void main() {
  // The mock's clock; each test moves it on by hand.
  late DateTime now;
  late MockApiClient mock;
  const step = Duration(seconds: 5);

  setUp(() {
    now = mockNow;
    mock = fastMock(clock: () => now, backgroundDelay: step);
  });

  Future<Entry> background(String name, [Uint8List? bytes]) =>
      mock.upload(bytes ?? pdf(name), name, module: 'health', background: true);

  Future<List<EntrySummary>> all() =>
      mock.listEntries(module: 'health', status: ListStatus.all);

  group('upload with background', () {
    test('202: processing, nothing read, the file complete', () async {
      final entry = await background('befund_2024_03.pdf');
      expect(entry.status, EntryStatus.processing);
      expect(entry.statusKnown, isTrue);
      expect(entry.type, isNull);
      expect(entry.documentDate, isNull);
      expect(entry.issuer, isNull);
      expect(entry.fullText, isEmpty);
      expect(entry.facts, isEmpty);
      expect(entry.corrections, isEmpty);
      expect(entry.verification.status, VerificationStatus.unchecked);
      expect(entry.verification.reason, VerificationReason.notRun);
      expect(entry.needsReview, isFalse);
      expect(entry.error, isNull);
      expect(entry.file.fileName, 'befund_2024_03.pdf');
      expect(entry.fileName, 'befund_2024_03.pdf');
      // The original can be shown at once.
      expect((await mock.getFile(entry.id)).isPdf, isTrue);
    });

    test('the worker reads it when its time has come: ready', () async {
      final entry = await background('befund.pdf');
      now = now.add(const Duration(seconds: 4));
      expect((await mock.getEntry(entry.id)).isProcessing, isTrue);

      now = now.add(const Duration(seconds: 1));
      final read = await mock.getEntry(entry.id);
      expect(read.status, EntryStatus.ready);
      expect(read.type, 'doctor_letter');
      expect(read.issuer, 'Mock-Praxis Beispiel');
      expect(read.facts.single.name, 'Blutdruck');
      expect(read.verification.status, VerificationStatus.checked);
      // A digital PDF whose values are all in the rows of their names
      // (row rule, nameRowRule): no review needed.
      expect(read.verification.source, VerificationSource.pdfText);
      expect(read.verification.confirmed, read.verification.total);
      expect(read.needsReview, isFalse);
      expect(read.needsOpenReview, isFalse);
      // id and importedAt stay those of the upload.
      expect(read.id, entry.id);
      expect(read.importedAt, entry.importedAt);
    });

    test('one after another: each step after the one before', () async {
      final first = await background('a.pdf');
      final second = await background('b.pdf');
      now = now.add(step);
      expect((await mock.getEntry(first.id)).status, EntryStatus.ready);
      expect((await mock.getEntry(second.id)).isProcessing, isTrue);
      now = now.add(step);
      expect((await mock.getEntry(second.id)).status, EntryStatus.ready);
    });

    test('an idle worker starts at the upload, not before', () async {
      await background('a.pdf');
      now = now.add(const Duration(minutes: 1));
      final late = await background('b.pdf');
      now = now.add(const Duration(seconds: 4));
      expect((await mock.getEntry(late.id)).isProcessing, isTrue);
      now = now.add(const Duration(seconds: 1));
      expect((await mock.getEntry(late.id)).status, EntryStatus.ready);
    });

    for (final (name, code, start) in [
      ('foto_unreadable.jpg', ErrorCode.unreadable, 'Darauf ist kein'),
      ('x_extractionerror.pdf', ErrorCode.extractionFailed, 'Das Dokument'),
      ('x_modelerror.pdf', ErrorCode.modelUnavailable, 'Die Texterkennung'),
    ]) {
      test('$name: failed with $code, the file stays', () async {
        final bytes = name.endsWith('.jpg') ? jpeg(name) : pdf(name);
        final entry = await background(name, bytes);
        now = now.add(step);
        final failed = await mock.getEntry(entry.id);
        expect(failed.status, EntryStatus.failed);
        expect(failed.isFailed, isTrue);
        expect(failed.error?.code, code);
        expect(failed.error?.message, startsWith(start));
        expect(failed.type, isNull);
        expect(failed.fullText, isEmpty);
        expect(failed.needsReview, isFalse);
        expect((await mock.getFile(entry.id)).bytes, bytes);
      });
    }

    test('checks in the request as before: 413, 415, 429', () async {
      expect(
        (await errorOf(background('gross.pdf', Uint8List(maxFileSize + 1))))
            .httpStatus,
        413,
      );
      expect(
        (await errorOf(
          background('a.txt', Uint8List.fromList(utf8.encode('Text'))),
        )).code,
        ErrorCode.unsupportedFileType,
      );
      expect(
        (await errorOf(background('limitreached.pdf'))).code,
        ErrorCode.limitReached,
      );
      expect(await all(), hasLength(sampleCount));
    });

    test('DUPLICATE names the status of the existing entry', () async {
      final bytes = pdf('doppelt');
      final entry = await background('doppelt.pdf', bytes);
      var error = await errorOf(background('nochmal.pdf', bytes));
      expect(error.code, ErrorCode.duplicate);
      expect(error.details['entryId'], entry.id);
      expect(error.entryStatus, EntryStatus.processing);

      now = now.add(step);
      error = await errorOf(background('nochmal.pdf', bytes));
      expect(error.entryStatus, EntryStatus.ready);

      final broken = pdf('kaputt');
      await background('b_unreadable.pdf', broken);
      now = now.add(step);
      error = await errorOf(background('nochmal.pdf', broken));
      expect(error.entryStatus, EntryStatus.failed);

      // A sample entry without a stored status: ready.
      final sample = await mock.getFile(doctorLetterId);
      error = await errorOf(
        mock.upload(sample.bytes, 'brief.jpg', module: 'health'),
      );
      expect(error.entryStatus, EntryStatus.ready);
    });

    test('without background: synchronous and ready, as before', () async {
      final entry = await mock.upload(
        pdf('sofort'),
        'sofort.pdf',
        module: 'health',
      );
      expect(entry.status, EntryStatus.ready);
      expect(entry.statusKnown, isTrue);
      expect(entry.type, 'doctor_letter');
      // The synchronous model errors stay errors of the request.
      expect(
        (await errorOf(
          mock.upload(pdf('u'), 'unreadable.pdf', module: 'health'),
        )).httpStatus,
        422,
      );
    });
  });

  group('GET /entries with status', () {
    test('ready (default) lists only read entries', () async {
      final entry = await background('neu.pdf');
      final ready = await mock.listEntries(module: 'health');
      expect(ready, hasLength(sampleCount));
      expect(ready.map((e) => e.id), isNot(contains(entry.id)));
      expect(ready.every((e) => e.status == EntryStatus.ready), isTrue);
    });

    test('all: not ready first, newest first, then the timeline', () async {
      final a = await background('a.pdf');
      final b = await background('b_unreadable.pdf');
      // Same importedAt as b: the larger id first.
      final c = await background('c.pdf');
      now = now.add(step);
      final list = await all();
      expect(list, hasLength(sampleCount + 3));
      // a was read (ready), b failed, c still processing.
      final first = list.take(2).map((e) => e.id).toList();
      expect(first.toSet(), {b.id, c.id});
      expect(first, c.id.compareTo(b.id) > 0 ? [c.id, b.id] : [b.id, c.id]);
      expect(list[0].fileName, isNotNull);
      final rest = list.skip(2).map((e) => e.id).toList();
      final ready = (await mock.listEntries(module: 'health')).map((e) => e.id);
      expect(rest, ready);
      expect(rest, contains(a.id));
    });

    test('all: the newest import first among those not ready', () async {
      final older = await background('alt.pdf');
      now = now.add(const Duration(seconds: 1));
      final newer = await background('neu.pdf');
      for (final sort in Sort.values) {
        for (final order in SortOrder.values) {
          final list = await mock.listEntries(
            module: 'health',
            sort: sort,
            order: order,
            status: ListStatus.all,
          );
          expect(list.take(2).map((e) => e.id), [newer.id, older.id]);
        }
      }
    });

    test('an unknown status: 400 INVALID_PARAMETER', () async {
      final error = await errorOf(
        mock.listEntriesWithParameters({'module': 'health', 'status': 'x'}),
      );
      expect(error.httpStatus, 400);
      expect(error.code, ErrorCode.invalidParameter);
      expect(error.message, 'Unbekannter Status. Erlaubt sind ready und all.');
      expect(error.details, {'parameter': 'status', 'value': 'x'});
    });

    test('the short form carries status, needsReview and reviewedAt', () async {
      final list = await mock.listEntries(module: 'health');
      final lab = list.firstWhere((e) => e.id == labReportId);
      expect(lab.statusKnown, isTrue);
      expect(lab.reviewedAt, DateTime.utc(2026, 11, 3, 19, 10, 12));
      expect(lab.needsReview, isFalse);
      final letter = list.firstWhere((e) => e.id == doctorLetterId);
      expect(letter.needsOpenReview, isTrue);
      expect(letter.fileName, isNotNull);
    });
  });

  group('409 ENTRY_NOT_READY', () {
    test('correct and review a processing entry', () async {
      final entry = await background('a.pdf');
      for (final call in [
        mock.correct(entry.id, const EntryPatch(issuer: Value('X'))),
        mock.reviewEntry(entry.id),
      ]) {
        final error = await errorOf(call);
        expect(error.httpStatus, 409);
        expect(error.code, ErrorCode.entryNotReady);
        expect(error.message, 'Dieser Eintrag wird noch verarbeitet.');
        expect(error.entryStatus, EntryStatus.processing);
      }
    });

    test('correct and review a failed entry', () async {
      final entry = await background('a_unreadable.pdf');
      now = now.add(step);
      for (final call in [
        mock.correct(entry.id, const EntryPatch(issuer: Value('X'))),
        mock.reviewEntry(entry.id),
      ]) {
        final error = await errorOf(call);
        expect(error.code, ErrorCode.entryNotReady);
        expect(
          error.message,
          'Dieser Eintrag konnte nicht verarbeitet werden.',
        );
        expect(error.entryStatus, EntryStatus.failed);
      }
    });

    test('the status comes before the body', () async {
      final entry = await background('a.pdf');
      final error = await errorOf(mock.correctWithJson(entry.id, {}));
      expect(error.code, ErrorCode.entryNotReady);
    });
  });

  group('PUT /entries/{id}/review', () {
    test('sets reviewedAt once; needsReview becomes false', () async {
      final first = await mock.reviewEntry(doctorLetterId);
      expect(first.reviewedAt, mockNow);
      expect(first.needsReview, isFalse);
      expect(first.needsOpenReview, isFalse);

      now = now.add(const Duration(hours: 1));
      final again = await mock.reviewEntry(doctorLetterId);
      expect(again.reviewedAt, mockNow);
    });

    test('also for an entry with needsReview false', () async {
      final entry = await mock.reviewEntry(labReportId);
      expect(entry.reviewedAt, DateTime.utc(2026, 11, 3, 19, 10, 12));
    });

    test('a correction afterwards keeps the review', () async {
      await mock.reviewEntry(doctorLetterId);
      final corrected = await mock.correct(
        doctorLetterId,
        const EntryPatch(issuer: Value('Dr. Erika Beispiel')),
      );
      expect(corrected.reviewedAt, mockNow);
      expect(corrected.needsReview, isFalse);
    });

    test('404 and 400 as for every entry', () async {
      expect(
        (await errorOf(mock.reviewEntry('6750a1b2c3d4e5f6a7b8c9ff'))).code,
        ErrorCode.entryNotFound,
      );
      expect(
        (await errorOf(mock.reviewEntry('kaputt'))).code,
        ErrorCode.invalidId,
      );
    });
  });

  group('POST /entries/{id}/retry', () {
    test('modelerror: works on the second attempt', () async {
      final entry = await background('x_modelerror.pdf');
      now = now.add(step);
      expect((await mock.getEntry(entry.id)).isFailed, isTrue);

      final retried = await mock.retryEntry(entry.id);
      expect(retried.status, EntryStatus.processing);
      expect(retried.error, isNull);
      expect(retried.id, entry.id);
      expect(retried.importedAt, entry.importedAt);
      expect(retried.file.sha256, entry.file.sha256);

      now = now.add(step);
      final read = await mock.getEntry(entry.id);
      expect(read.status, EntryStatus.ready);
      expect(read.type, isNotNull);
    });

    test('unreadable: fails again', () async {
      final entry = await background('x_unreadable.pdf');
      now = now.add(step);
      await mock.retryEntry(entry.id);
      now = now.add(step);
      final again = await mock.getEntry(entry.id);
      expect(again.isFailed, isTrue);
      expect(again.error?.code, ErrorCode.unreadable);
    });

    test('back to the end of the queue', () async {
      final failing = await background('x_modelerror.pdf');
      final waiting = await background('b.pdf');
      now = now.add(step);
      await mock.retryEntry(failing.id);
      // b is done 5 s after the first; the retry 5 s after b.
      now = now.add(step);
      expect((await mock.getEntry(waiting.id)).status, EntryStatus.ready);
      expect((await mock.getEntry(failing.id)).isProcessing, isTrue);
      now = now.add(step);
      expect((await mock.getEntry(failing.id)).status, EntryStatus.ready);
    });

    test('409 ENTRY_NOT_FAILED for processing and ready', () async {
      final entry = await background('a.pdf');
      var error = await errorOf(mock.retryEntry(entry.id));
      expect(error.httpStatus, 409);
      expect(error.code, ErrorCode.entryNotFailed);
      expect(
        error.message,
        'Dieser Eintrag muss nicht erneut verarbeitet werden.',
      );
      expect(error.entryStatus, EntryStatus.processing);

      error = await errorOf(mock.retryEntry(labReportId));
      expect(error.entryStatus, EntryStatus.ready);
    });

    test('404 for an unknown entry', () async {
      final error = await errorOf(mock.retryEntry('6750a1b2c3d4e5f6a7b8c9ff'));
      expect(error.httpStatus, 404);
      expect(error.code, ErrorCode.entryNotFound);
    });
  });

  group('needsReview, rules 1–4', () {
    test('rule 3: a photo needs a review', () async {
      final entry = await mock.upload(
        jpeg('foto'),
        'foto.jpg',
        module: 'health',
      );
      expect(entry.verification.source, VerificationSource.ocr);
      expect(entry.needsReview, isTrue);
    });

    test('a text import whose values are all found: green', () async {
      final entry = await mock.importText('Notiz ohne Werte', module: 'health');
      expect(entry.verification.status, VerificationStatus.checked);
      expect(entry.verification.source, VerificationSource.text);
      expect(entry.needsReview, isFalse);
      expect(entry.needsOpenReview, isFalse);
    });

    // In the mock every text import has its first line as the issuer, so
    // total is never 0 there; rule 4 is checked on the JSON directly.
    Map<String, dynamic> checked(String mimeType, {int total = 0}) => {
      'status': 'ready',
      'reviewedAt': null,
      'file': {'mimeType': mimeType},
      'verification': {
        'status': 'checked',
        'source': mimeType.startsWith('text/') ? 'text' : null,
        'total': total,
        'fields': <dynamic>[],
      },
    };

    test(
      'rule 3: ocr and mixed need a review, pdf_text by the row rule not',
      () {
        Map<String, dynamic> from(String source) =>
            checked('application/pdf', total: 2)
              ..['verification']['source'] = source;
        expect(needsReviewFor(from('ocr')), isTrue);
        expect(needsReviewFor(from('mixed')), isTrue);
        expect(needsReviewFor(from('pdf_text')), isTrue);
        expect(
          needsReviewFor(
            from('pdf_text')..['verification']['nameRowRule'] = true,
          ),
          isFalse,
        );
      },
    );

    test('rule 3: a photo two models read the same needs none', () {
      Map<String, dynamic> photo(
        List<(String, String)> fields, {
        required List<String> agreed,
        int extra = 0,
      }) => checked('image/jpeg', total: fields.length)
        ..['verification'] = {
          'status': 'checked',
          'source': 'ocr',
          'total': fields.length,
          'fields': [
            for (final (field, status) in fields)
              {'field': field, 'status': status},
          ],
          'crossCheck': crossCheckJson(agreed, extra: extra),
        };
      const both = [('issuer', 'confirmed'), ('facts.f1', 'confirmed')];
      expect(
        needsReviewFor(photo(both, agreed: ['issuer', 'facts.f1'])),
        isFalse,
      );
      // Found by OCR, but the second model read something else.
      expect(needsReviewFor(photo(both, agreed: ['issuer'])), isTrue);
      // Another issuer is no reason if the original shows this one.
      expect(needsReviewFor(photo(both, agreed: ['facts.f1'])), isFalse);
      // The second model read a value the first one did not.
      expect(
        needsReviewFor(photo(both, agreed: ['issuer', 'facts.f1'], extra: 1)),
        isTrue,
      );
      // A corrected field: rule 2 decides.
      expect(
        needsReviewFor(
          photo(
            [('issuer', 'confirmed'), ('facts.f1', 'corrected_confirmed')],
            agreed: ['issuer'],
          ),
        ),
        isFalse,
      );
      // Nothing recognized (rule 4).
      expect(needsReviewFor(photo([], agreed: [])), isTrue);
    });

    test('the comparison of the models is not in the response', () {
      final json = checked('image/jpeg')
        ..['verification']['crossCheck'] = crossCheckJson(['issuer']);
      final response = entryView(json)['verification'] as Map;
      expect(response.containsKey('crossCheck'), isFalse);
      expect(response['status'], 'checked');
      // The stored entry keeps it, for the check after a correction.
      expect((json['verification'] as Map).containsKey('crossCheck'), isTrue);
    });

    test('a PDF upload is green, a photo upload orange', () async {
      final digital = await mock.upload(
        pdf('befund'),
        'befund.pdf',
        module: 'health',
      );
      expect(digital.verification.source, VerificationSource.pdfText);
      expect(digital.needsReview, isFalse);
      final photo = await mock.upload(
        jpeg('foto'),
        'foto.jpg',
        module: 'health',
      );
      expect(photo.needsReview, isTrue);
    });

    test('rule 4: total 0 — a file needs a review, a text import not', () {
      expect(needsReviewFor(checked('text/plain; charset=utf-8')), isFalse);
      expect(needsReviewFor(checked('application/pdf')), isTrue);
      expect(needsReviewFor(checked('application/pdf', total: 2)), isFalse);
    });

    test('never for processing, failed or reviewed', () {
      for (final status in ['processing', 'failed']) {
        expect(
          needsReviewFor(checked('image/jpeg')..['status'] = status),
          isFalse,
        );
      }
      expect(
        needsReviewFor(
          checked('image/jpeg')..['reviewedAt'] = '2026-12-03T10:00:00Z',
        ),
        isFalse,
      );
      // Without a stored status (sample data): ready.
      expect(needsReviewFor(checked('image/jpeg')..remove('status')), isTrue);
    });

    test('rule 2: a value not found in a text import', () async {
      final note = await mock.getEntry(noteId);
      expect(note.file.isText, isTrue);
      expect(note.needsReview, isTrue);
    });

    test('rule 1: unchecked', () async {
      final xRay = await mock.getEntry(xRayId);
      expect(xRay.verification.status, VerificationStatus.unchecked);
      expect(xRay.needsReview, isTrue);
    });

    test('reviewed: false', () async {
      expect((await mock.getEntry(labReportId)).needsReview, isFalse);
    });

    test('a correction changes it at once', () async {
      final note = await mock.correct(
        noteId,
        const EntryPatch(facts: [FactPatch('f3', value: '81')]),
      );
      expect(note.needsReview, isFalse);
    });
  });

  group('every status', () {
    test('ask only finds ready entries', () async {
      final entry = await background('Wartesaal.pdf');
      // The read text of a mock upload says „Dateiname: …“.
      var answer = await mock.ask('Wartesaal?', module: 'health');
      expect(answer.found, isFalse);
      now = now.add(step);
      answer = await mock.ask('Wartesaal?', module: 'health');
      expect(answer.found, isTrue);
      expect(answer.sources.single.entryId, entry.id);
    });

    test('delete works while processing; the worker skips it', () async {
      final entry = await background('weg.pdf');
      await mock.deleteEntry(entry.id);
      now = now.add(step);
      expect(await all(), hasLength(sampleCount));
      expect(
        (await errorOf(mock.getEntry(entry.id))).code,
        ErrorCode.entryNotFound,
      );
    });

    test('delete and getFile work when failed', () async {
      final entry = await background('x_unreadable.pdf');
      now = now.add(step);
      expect((await mock.getFile(entry.id)).isPdf, isTrue);
      await mock.deleteEntry(entry.id);
      expect(await all(), hasLength(sampleCount));
    });
  });
}

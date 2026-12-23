import 'package:flutter_test/flutter_test.dart';
import 'package:lifelog/api/api_exception.dart';
import 'package:lifelog/api/mock_api_client.dart';
import 'package:lifelog/model/answer.dart';
import 'package:lifelog/model/plain_date.dart';
import 'package:lifelog/model/entry_patch.dart';
import 'package:lifelog/model/source_marks.dart';

import '../helpers.dart';

void main() {
  test('question with a hit: answer with [1] and source', () async {
    final answer = await fastMock().ask(
      'Welchen Hämoglobinwert hatte ich im Oktober?',
      module: 'health',
    );

    expect(answer.found, isTrue);
    expect(answer.answer, contains('[1]'));
    expect(answer.sources, hasLength(1));
    final source = answer.sources.single;
    expect(source.number, 1);
    expect(source.entryId, labReportId);
    expect(source.type, 'lab_report');
    expect(source.issuer, 'Labor Muster GmbH, Salzburg');
    expect(source.documentDate, PlainDate(2026, 10, 14));
    expect(source.excerpt, 'Hämoglobin 14,2 g/dl (Ref. 13,5-17,5)');
  });

  test('sources show corrected values', () async {
    final mock = fastMock();
    await mock.correct(
      labReportId,
      EntryPatch(documentDate: Value(PlainDate(2026, 10, 15))),
    );
    final answer = await mock.ask('Hämoglobin', module: 'health');
    expect(answer.sources.single.documentDate, PlainDate(2026, 10, 15));
  });

  test('without a hit: fixed sentence, no sources', () async {
    final answer = await fastMock().ask(
      'Wie war das Wetter in Paris?',
      module: 'health',
    );
    expect(answer.found, isFalse);
    expect(answer.answer, 'Dazu finde ich nichts in deinen Dokumenten.');
    expect(answer.answer, notFoundAnswer);
    expect(answer.sources, isEmpty);
  });

  group('language of the app, as the backend reads Accept-Language', () {
    const german =
        'Im Dokument „Laborbefund“ von Labor Muster GmbH, Salzburg vom '
        '14.10.2026 steht: Hämoglobin 14,2 g/dl (Ref. 13,5-17,5) [1].';
    const english =
        'The document “Lab report” from Labor Muster GmbH, Salzburg, dated '
        'Oct 14, 2026, says: Hämoglobin 14,2 g/dl (Ref. 13,5-17,5) [1].';
    const notFoundEnglish =
        "I can't find anything about that in your documents.";

    // The question for the hit, the sentence for a hit and for none.
    final cases = <String?, (String, String)>{
      null: (german, notFoundAnswer),
      '': (german, notFoundAnswer),
      'de': (german, notFoundAnswer),
      'de-AT': (german, notFoundAnswer),
      'en': (english, notFoundEnglish),
      'en_GB': (english, notFoundEnglish),
      // Not supported: English.
      'fr': (english, notFoundEnglish),
      'pt-BR': (english, notFoundEnglish),
    };
    for (final MapEntry(key: tag, value: (hit, none)) in cases.entries) {
      test('$tag', () async {
        final mock = fastMock(language: tag == null ? null : () => tag);
        final answer = await mock.ask(
          'Welchen Hämoglobinwert hatte ich im Oktober?',
          module: 'health',
        );
        expect(answer.answer, hit);
        expect(
          answer.sources.single.excerpt,
          'Hämoglobin 14,2 g/dl (Ref. 13,5-17,5)',
        );
        final nothing = await mock.ask('Wetter in Paris', module: 'health');
        expect(nothing.found, isFalse);
        expect(nothing.answer, none);
      });
    }

    test('a new language counts from the next question on', () async {
      var tag = 'de';
      final mock = fastMock(language: () => tag);
      expect(
        (await mock.ask('Paris', module: 'health')).answer,
        notFoundAnswer,
      );
      tag = 'en';
      expect(
        (await mock.ask('Paris', module: 'health')).answer,
        notFoundEnglish,
      );
    });

    test('the language at the start of the question counts', () async {
      var tag = 'de';
      final mock = fastMock(language: () => tag);
      final pending = mock.ask('Paris', module: 'health');
      tag = 'en';
      expect((await pending).answer, notFoundAnswer);
    });

    test('an English answer marks only the line of the hit', () async {
      final mock = fastMock(language: () => 'en');
      final answer = await mock.ask('Hämoglobin', module: 'health');
      final source = answer.sources.first;
      final text = (await mock.getEntry(source.entryId)).fullText;
      final marks = markSources(
        fullText: text,
        source: Source(
          number: source.number,
          entryId: source.entryId,
          module: source.module,
          type: source.type,
          issuer: source.issuer,
          documentDate: source.documentDate,
          excerpt: text, // a short document is one passage
        ),
        sameEntry: answer.sources,
        answer: answer.answer,
        question: 'Hämoglobin',
      )!;
      expect([for (final l in marks.current) l.textIn(text)], [source.excerpt]);
    });

    test('the recording keeps its language', () async {
      final mock = fastMock(language: () => 'en');
      final transcript = await mock.transcribe(testM4a(), 'a.m4a');
      expect(transcript.language, 'de');
      expect(transcript.text, MockApiClient.sampleTranscript);
    });
  });

  test('empty question: 400 QUESTION_MISSING', () async {
    for (final question in ['', '   ', '\n\t']) {
      await expectLater(
        fastMock().ask(question, module: 'health'),
        throwsApiException(ErrorCode.questionMissing, status: 400),
      );
    }
  });

  test(
    'over 500 characters: 400 QUESTION_TOO_LONG, exactly 500 is allowed',
    () async {
      await expectLater(
        fastMock().ask('a' * 501, module: 'health'),
        throwsApiException(ErrorCode.questionTooLong, status: 400),
      );
      final answer = await fastMock().ask('a' * 500, module: 'health');
      expect(answer.found, isFalse);
    },
  );

  test('"modelerror": 503 MODEL_UNAVAILABLE', () async {
    await expectLater(
      fastMock().ask('Test modelerror', module: 'health'),
      throwsApiException(ErrorCode.modelUnavailable, status: 503),
    );
  });
}

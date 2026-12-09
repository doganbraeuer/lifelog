// The limits of uploads, recordings and questions are written as fixed
// numbers in the texts of every language (not through intl), e.g. „bis
// 10 MB“, „100 000 Zeichen“, „100,000 characters“. If a constant changes,
// every language must change with it.
import 'package:flutter_test/flutter_test.dart';
import 'package:lifelog/api/api_client.dart';
import 'package:lifelog/l10n/app_language.dart';
import 'package:lifelog/l10n/app_localizations.dart';
import 'package:lifelog/screens/question_screen.dart' show maxQuestionLength;

import '../helpers.dart';

const _megabyte = 1024 * 1024;

/// A separator of thousands between a digit and exactly three more: a
/// space, a no-break or narrow no-break space, a point, a comma or an
/// apostrophe.
final _thousands = RegExp(r"(?<=\d)[ \u00A0\u202F.,'](?=\d{3}(?!\d))");

/// The whole numbers in [text], with thousands separators removed:
/// „100 000 Zeichen“ and „100,000 characters“ both give 100000.
Set<int> numbersIn(String text) => {
  for (final match in RegExp(
    r'\d+',
  ).allMatches(text.replaceAll(_thousands, '')))
    int.parse(match[0]!),
};

void main() {
  test('numbersIn reads grouped numbers in every notation', () {
    expect(numbersIn('bis 10 MB oder Text bis 100 000 Zeichen.'), {10, 100000});
    expect(numbersIn('up to 10 MB, or text up to 100,000 characters.'), {
      10,
      100000,
    });
    expect(numbersIn('100.000 und 100\u202F000'), {100000});
    expect(numbersIn('(bis 5 Minuten)'), {5});
  });

  test('the limits are whole megabytes and minutes', () {
    expect(maxFileSize % _megabyte, 0);
    expect(maxRecordingSeconds % 60, 0);
  });

  group('fixed numbers in the texts of every language', () {
    final fileLimit = maxFileSize ~/ _megabyte;
    final minutes = maxRecordingSeconds ~/ 60;

    for (final locale in AppLocalizations.supportedLocales) {
      test(locale.toLanguageTag(), () {
        final l = appLocalizationsFor(locale);
        expect(
          numbersIn(l.uploadAllowed),
          containsAll([fileLimit, maxTextLength]),
        );
        expect(
          numbersIn(l.uploadAllowedWithDictation),
          containsAll([fileLimit, maxTextLength, minutes]),
        );
        expect(
          numbersIn(l.errorFilesTooLarge(1, 'a.pdf')),
          contains(fileLimit),
        );
        expect(
          numbersIn(l.errorFilesTooLarge(2, 'a.pdf, b.pdf')),
          contains(fileLimit),
        );
        expect(numbersIn(l.uploadReasonTooLarge), contains(fileLimit));
        expect(numbersIn(l.errorFileTooLarge), contains(fileLimit));
        expect(numbersIn(l.errorTextTooLong), contains(maxTextLength));
        expect(numbersIn(l.errorAudioTooLong), contains(minutes));
        expect(numbersIn(l.voiceRecordingLimit), contains(minutes));
        expect(numbersIn(l.errorQuestionTooLong), contains(maxQuestionLength));
      });
    }
  });

  group('the hint about dictation names the button', () {
    for (final locale in AppLocalizations.supportedLocales) {
      test(locale.toLanguageTag(), () {
        final l = appLocalizationsFor(locale);
        expect(l.uploadAllowedWithDictation, contains(l.uploadTypeText));
      });
    }
  });

  test('German writes 100 000 with a plain space, as before', () {
    expect(de.uploadAllowed, contains('100 000 Zeichen'));
    expect(de.uploadAllowedWithDictation, contains('100 000 Zeichen'));
  });
}

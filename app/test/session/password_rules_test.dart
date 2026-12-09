import 'package:flutter_test/flutter_test.dart';
import 'package:lifelog/l10n/app_language.dart';
import 'package:lifelog/l10n/app_localizations.dart';
import 'package:lifelog/l10n/error_texts.dart';
import 'package:lifelog/screens/settings_screen.dart';
import 'package:lifelog/session/password_rules.dart';

import '../helpers.dart';

NewPasswordProblem? check(
  String next, {
  String current = 'dummy-start-1',
  String? repeat,
}) => checkNewPassword(current: current, next: next, repeat: repeat ?? next);

void main() {
  group('checkNewPassword', () {
    test('a valid password passes', () {
      expect(check('Sonnenblume am Berg'), isNull);
    });

    test('current password missing', () {
      expect(
        check('Sonnenblume am Berg', current: ''),
        NewPasswordProblem.currentMissing,
      );
    });

    test('9 characters are too short, 10 are enough', () {
      expect(check('abcdefghi'), NewPasswordProblem.tooShort);
      expect(check('abcdefghij'), isNull);
    });

    test('characters, not bytes: 10 umlauts are 10 characters', () {
      expect(check('ääääääääää'), isNull);
    });

    test('umlauts over 72 bytes, though fewer than 72 characters', () {
      // 37 × „ä“ = 37 characters, but 74 bytes in UTF-8.
      final umlauts = 'ä' * 37;
      expect(umlauts.length, lessThan(72));
      expect(check(umlauts), NewPasswordProblem.tooLong);
      // 36 × „ä“ = 72 bytes: still allowed.
      expect(check('ä' * 36), isNull);
    });

    test('an emoji counts as one character, four bytes', () {
      expect(check('😀' * 10), isNull);
      expect(check('😀' * 19), NewPasswordProblem.tooLong);
    });

    test('equal to the current one', () {
      expect(
        check('dummy-start-1', current: 'dummy-start-1'),
        NewPasswordProblem.sameAsCurrent,
      );
    });

    test('repetition differs', () {
      expect(
        check('Sonnenblume am Berg', repeat: 'Sonnenblume am Berk'),
        NewPasswordProblem.mismatch,
      );
    });
  });

  group('newPasswordProblemText', () {
    test('German: exactly the sentences of the app before the ARB files', () {
      expect(
        {
          for (final problem in NewPasswordProblem.values)
            problem: newPasswordProblemText(de, problem),
        },
        {
          NewPasswordProblem.currentMissing:
              'Bitte gib dein bisheriges Passwort ein.',
          NewPasswordProblem.tooShort:
              'Das neue Passwort muss mindestens 10 Zeichen lang sein.',
          NewPasswordProblem.tooLong:
              'Das neue Passwort ist zu lang. Erlaubt sind höchstens 72 Byte, '
              'Umlaute zählen doppelt.',
          NewPasswordProblem.sameAsCurrent:
              'Das neue Passwort muss sich vom bisherigen unterscheiden.',
          NewPasswordProblem.mismatch:
              'Die beiden neuen Passwörter stimmen nicht überein.',
        },
      );
    });

    test('English', () {
      expect(
        [
          for (final problem in NewPasswordProblem.values)
            newPasswordProblemText(en, problem),
        ],
        [
          'Please enter your current password.',
          'The new password must have at least 10 characters.',
          'The new password is too long. It can have at most 72 bytes; '
              'letters like ä count twice.',
          'The new password must be different from the current one.',
          'The two new passwords do not match.',
        ],
      );
    });
  });

  // These texts write the limits as fixed numbers. If a constant changes,
  // every language must change with it.
  group('fixed numbers in the texts of every language', () {
    for (final locale in AppLocalizations.supportedLocales) {
      test(locale.toLanguageTag(), () {
        final l = appLocalizationsFor(locale);
        expect(l.errorFieldPasswordTooShort, contains('$minPasswordLength'));
        expect(l.errorFieldPasswordTooLong, contains('$maxPasswordBytes'));
        expect(l.errorFieldDisplayName, contains('$maxDisplayNameLength'));
      });
    }
  });

  group('waitHint', () {
    test('singular for one minute, plural otherwise, rounded up', () {
      expect(waitHint(de, 1), 'Bitte warte etwa 1 Minute.');
      expect(waitHint(de, 60), 'Bitte warte etwa 1 Minute.');
      expect(waitHint(de, 61), 'Bitte warte etwa 2 Minuten.');
      expect(waitHint(de, 180), 'Bitte warte etwa 3 Minuten.');
      expect(waitHint(de, 900), 'Bitte warte etwa 15 Minuten.');
    });

    test('0 seconds still says one minute', () {
      expect(waitHint(de, 0), 'Bitte warte etwa 1 Minute.');
    });
  });
}

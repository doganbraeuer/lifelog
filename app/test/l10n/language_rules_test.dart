// The rules of lib/l10n/language_rules.dart: lists, singular and plural of
// a typed unit, a capital first letter.
import 'package:flutter_test/flutter_test.dart';
import 'package:lifelog/l10n/app_language.dart';
import 'package:lifelog/l10n/app_localizations.dart';
import 'package:lifelog/l10n/language_rules.dart';

import '../helpers.dart';

void main() {
  test('the language of the texts', () {
    for (final locale in AppLocalizations.supportedLocales) {
      expect(appLocalizationsFor(locale).locale, locale);
    }
  });

  group('joinList', () {
    for (final (items, german, english) in [
      (<String>[], '', ''),
      (['a'], 'a', 'a'),
      (['a', 'b'], 'a und b', 'a and b'),
      (['a', 'b', 'c'], 'a, b und c', 'a, b, and c'),
      (['a', 'b', 'c', 'd'], 'a, b, c und d', 'a, b, c, and d'),
      (['a', 'b', 'c', 'd', 'e'], 'a, b, c, d und e', 'a, b, c, d, and e'),
    ]) {
      test('${items.length} parts', () {
        expect(joinList(de, items), german);
        expect(joinList(en, items), english);
      });
    }
  });

  group('unitFor', () {
    String german(double amount, String unit) =>
        unitFor(amount, unit, de.locale);
    String english(double amount, String unit) =>
        unitFor(amount, unit, en.locale);

    for (final (singular, plural) in [
      ('tablet', 'tablets'),
      ('capsule', 'capsules'),
      ('portion', 'portions'),
      ('cup', 'cups'),
      ('glass', 'glasses'),
      ('bottle', 'bottles'),
      ('dose', 'doses'),
      ('syringe', 'syringes'),
      ('pack', 'packs'),
      ('puff', 'puffs'),
      ('piece', 'pieces'),
      ('drop', 'drops'),
    ]) {
      test('English: $singular / $plural, whichever form was typed', () {
        expect(english(1, singular), singular);
        expect(english(1, plural), singular);
        expect(english(2, singular), plural);
        expect(english(2, plural), plural);
      });
    }

    test('only exactly 1 is singular, as displayed', () {
      for (final amount in [0.0, 0.5, 1.5, 2.0, 1000.0]) {
        expect(english(amount, 'tablet'), 'tablets', reason: '$amount');
        expect(german(amount, 'Tablette'), 'Tabletten', reason: '$amount');
      }
      expect(english(0.1 + 0.9, 'tablets'), 'tablet');
      expect(english(1.0000001, 'tablets'), 'tablet');
    });

    test('the case stays as typed', () {
      expect(english(2, 'Tablet'), 'Tablets');
      expect(english(1, 'Tablets'), 'Tablet');
      expect(english(2, 'TABLET'), 'TABLETS');
      expect(english(1, 'tablets'), 'tablet');
    });

    test('a German unit keeps its German plural in an English app', () {
      expect(english(1, 'Tabletten'), 'Tablette');
      expect(english(2, 'Tablette'), 'Tabletten');
      expect(english(2, 'glas'), 'gläser');
      expect(english(2, 'HUB'), 'HÜBE');
    });

    test('an English unit keeps its English plural in a German app', () {
      expect(german(1, 'tablets'), 'tablet');
      expect(german(2, 'tablet'), 'tablets');
      expect(german(2, 'Glass'), 'Glasses');
      expect(german(1, 'drops'), 'drop');
    });

    test('a word of both tables: the language of the app decides', () {
      expect(german(2, 'Portion'), 'Portionen');
      expect(english(2, 'Portion'), 'Portions');
      expect(german(1, 'Portionen'), 'Portion');
      expect(english(1, 'Portionen'), 'Portion');
      expect(german(1, 'Portions'), 'Portion');
    });

    test('„Dose“ and „Pack“ are German too: unchanged in a German app', () {
      expect(german(2, 'Dose'), 'Dose');
      expect(german(1, 'Dose'), 'Dose');
      expect(german(2, 'Pack'), 'Pack');
      expect(german(2, 'dose'), 'dose');
      // „Dosen“ is the plural of „Dosis“, as before.
      expect(german(1, 'Dosen'), 'Dosis');
      expect(english(2, 'Dose'), 'Doses');
      expect(english(2, 'pack'), 'packs');
    });

    test('unknown units stay as typed', () {
      for (final unit in ['Stück', 'Tropfen', 'ml', 'mg', 'Tabl.', 'IE']) {
        for (final amount in [1.0, 2.0]) {
          expect(german(amount, unit), unit);
          expect(english(amount, unit), unit);
        }
      }
    });

    test('the suggestions of the English form: never “1 pieces”', () {
      expect(english(1, 'pieces'), 'piece');
      expect(english(3, 'pieces'), 'pieces');
      expect(english(1, 'drops'), 'drop');
      expect(english(20, 'drops'), 'drops');
    });
  });

  group('capitalize', () {
    for (final (text, expected) in [
      ('', ''),
      ('täglich', 'Täglich'),
      ('über', 'Über'),
      ('Daily', 'Daily'),
      ('every 2 days', 'Every 2 days'),
      ('2 tablets', '2 tablets'),
      ('يوميًا', 'يوميًا'),
      ('每天', '每天'),
      ('ყოველდღე', 'ყოველდღე'),
      ('🙂 ok', '🙂 ok'),
    ]) {
      test('„$text“', () => expect(capitalize(text), expected));
    }
  });
}

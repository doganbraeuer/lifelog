import 'dart:convert';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:lifelog/l10n/app_language.dart';

import '../helpers.dart';

const de = Locale('de');
const en = Locale('en');
const deAT = Locale('de', 'AT');
const enUS = Locale('en', 'US');
const frFR = Locale('fr', 'FR');

String stored(String? language) =>
    jsonEncode({'iconSize': 'normal', 'language': ?language});

void main() {
  group('resolveAppLocale', () {
    test('a chosen language wins over the phone', () {
      expect(resolveAppLocale('de', const [enUS]), de);
      expect(resolveAppLocale('en', const [deAT]), en);
    });

    test('„Wie am Handy“: the base language of the phone', () {
      expect(resolveAppLocale(null, const [deAT]), de);
      expect(resolveAppLocale(null, const [enUS]), en);
    });

    test('a language the app does not ship: English', () {
      expect(resolveAppLocale(null, const [frFR]), en);
      expect(resolveAppLocale(null, const []), en);
    });

    test('the whole list of the phone, in its order', () {
      expect(resolveAppLocale(null, const [frFR, deAT]), de);
      expect(resolveAppLocale(null, const [frFR, enUS, deAT]), en);
    });

    test('a stored tag of a removed language counts as „Wie am Handy“', () {
      expect(resolveAppLocale('xx', const [deAT]), de);
      expect(resolveAppLocale('xx', const [frFR]), en);
    });

    test('an exact match before the base language', () {
      const supported = [de, en, Locale('pt'), Locale('pt', 'BR')];
      expect(
        resolveAppLocale(null, const [
          Locale('pt', 'BR'),
        ], supported: supported),
        const Locale('pt', 'BR'),
      );
      expect(
        resolveAppLocale(null, const [
          Locale('pt', 'PT'),
        ], supported: supported),
        const Locale('pt'),
      );
      expect(
        resolveAppLocale('pt_BR', const [deAT], supported: supported),
        const Locale('pt', 'BR'),
      );
    });

    test('an earlier language of the phone wins over an exact match of a '
        'later one', () {
      const supported = [de, en, Locale('pt', 'BR'), Locale('pt')];
      expect(
        resolveAppLocale(null, const [
          deAT,
          Locale('pt', 'BR'),
        ], supported: supported),
        de,
      );
    });
  });

  group('shippedLocale', () {
    test('tags of shipped languages, otherwise null', () {
      expect(shippedLocale('de'), de);
      expect(shippedLocale('en'), en);
      expect(shippedLocale(' EN '), en);
      expect(shippedLocale(null), isNull);
      expect(shippedLocale('fr'), isNull);
      expect(shippedLocale('de-AT'), isNull);
    });
  });

  test('appLocalizationsFor gives the texts of a language', () {
    expect(appLocalizationsFor(de).languageNativeName, 'Deutsch');
    expect(appLocalizationsFor(en).languageNativeName, 'English');
  });

  group('loadAppLocale (background, without widgets)', () {
    test('the stored language', () async {
      expect(
        await loadAppLocale(
          store: MemoryDisplaySettingsStore(stored('en')),
          deviceLocales: const [deAT],
        ),
        en,
      );
    });

    test('nothing stored: the phone', () async {
      expect(
        await loadAppLocale(
          store: MemoryDisplaySettingsStore(),
          deviceLocales: const [deAT],
        ),
        de,
      );
      expect(
        await loadAppLocale(
          store: MemoryDisplaySettingsStore(stored(null)),
          deviceLocales: const [enUS],
        ),
        en,
      );
    });

    test('a broken file: the phone', () async {
      expect(
        await loadAppLocale(
          store: MemoryDisplaySettingsStore('{kaputt'),
          deviceLocales: const [deAT],
        ),
        de,
      );
    });
  });
}

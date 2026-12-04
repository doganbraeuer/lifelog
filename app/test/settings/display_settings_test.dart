import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:lifelog/settings/display_settings.dart';

import '../helpers.dart';

/// A store whose folder cannot be read (e.g. no support folder yet).
class _FailingStore implements DisplaySettingsStore {
  @override
  Future<String?> read() async => throw Exception('no folder');

  @override
  Future<void> write(String json) async => throw Exception('no folder');
}

Future<DisplaySettings> loadedFrom(String? json) async {
  final settings = DisplaySettings(MemoryDisplaySettingsStore(json));
  await settings.load();
  return settings;
}

void main() {
  group('language', () {
    test('null („Wie am Handy“) without a file', () async {
      final settings = await loadedFrom(null);
      expect(settings.language, isNull);
      expect(settings.iconSize, IconSize.normal);
    });

    test('is stored next to the icon size and read again', () async {
      final store = MemoryDisplaySettingsStore();
      final settings = DisplaySettings(store);
      await settings.setIconSize(IconSize.large);
      await settings.setLanguage('en');
      expect(jsonDecode(store.json!), {'iconSize': 'large', 'language': 'en'});

      final again = DisplaySettings(store);
      await again.load();
      expect(again.language, 'en');
      expect(again.iconSize, IconSize.large);
    });

    test('back to „Wie am Handy“: the key disappears, the file is as before '
        'the setting existed', () async {
      final store = MemoryDisplaySettingsStore();
      final settings = DisplaySettings(store);
      await settings.setLanguage('en');
      await settings.setLanguage(null);
      expect(store.json, jsonEncode({'iconSize': 'normal'}));
      expect(settings.language, isNull);
    });

    test(
      'an older file with only the icon size: language null, size kept',
      () async {
        final settings = await loadedFrom(
          jsonEncode({'iconSize': 'extraLarge'}),
        );
        expect(settings.language, isNull);
        expect(settings.iconSize, IconSize.extraLarge);
      },
    );

    test('a broken file: the defaults', () async {
      final settings = await loadedFrom('{kaputt');
      expect(settings.language, isNull);
      expect(settings.iconSize, IconSize.normal);
    });

    test('values that are not a language tag: null', () async {
      for (final value in [42, '', '  ', true, <String>[]]) {
        final settings = await loadedFrom(
          jsonEncode({'iconSize': 'large', 'language': value}),
        );
        expect(settings.language, isNull, reason: '$value');
        expect(settings.iconSize, IconSize.large, reason: '$value');
      }
    });

    test('a folder that cannot be read: the defaults, and a change still '
        'applies', () async {
      final settings = DisplaySettings(_FailingStore());
      await settings.load();
      expect(settings.language, isNull);
      await settings.setLanguage('en');
      expect(settings.language, 'en');
    });

    test(
      'a change is reported once; the same value again changes nothing',
      () async {
        final store = MemoryDisplaySettingsStore();
        final settings = DisplaySettings(store);
        var notified = 0;
        settings.addListener(() => notified++);

        await settings.setLanguage('en');
        expect(notified, 1);
        store.json = null;
        await settings.setLanguage('en');
        expect(notified, 1);
        expect(store.json, isNull, reason: 'not written again');
      },
    );
  });

  group('DisplaySettings.loaded', () {
    test('the same values as load(), without waiting', () async {
      for (final json in [
        null,
        '{kaputt',
        jsonEncode({'iconSize': 'large'}),
        jsonEncode({'iconSize': 'extraLarge', 'language': 'en'}),
        jsonEncode({'language': 'de'}),
      ]) {
        final loaded = DisplaySettings.loaded(
          MemoryDisplaySettingsStore(json),
          json,
        );
        final read = await loadedFrom(json);
        expect(loaded.language, read.language, reason: json);
        expect(loaded.iconSize, read.iconSize, reason: json);
      }
    });

    test('a later change is saved in its store', () async {
      final store = MemoryDisplaySettingsStore(jsonEncode({'language': 'en'}));
      final settings = DisplaySettings.loaded(store, store.json);
      await settings.setIconSize(IconSize.large);
      expect(jsonDecode(store.json!), {'iconSize': 'large', 'language': 'en'});
    });
  });
}

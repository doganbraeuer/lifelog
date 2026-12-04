import 'dart:convert';
import 'dart:io';

import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifelog/l10n/app_language.dart';
import 'package:lifelog/l10n/app_localizations.dart';

// Checks the .arb files in lib/l10n, so that a new language is only a new
// file: if it misses a key, a placeholder or its own name, this test fails
// (README, „Texts and languages“).

const _arbDir = 'lib/l10n';
const _template = 'app_en.arb';

/// Every .arb file by its language tag (`app_pt_BR.arb` → `pt-BR`).
Map<String, Map<String, dynamic>> _readArbFiles() {
  final files = <String, Map<String, dynamic>>{};
  for (final file in Directory(_arbDir).listSync().whereType<File>()) {
    final name = file.uri.pathSegments.last;
    final match = RegExp(r'^app_(.+)\.arb$').firstMatch(name);
    if (match == null) continue;
    files[match[1]!.replaceAll('_', '-')] =
        jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
  }
  return files;
}

/// The messages of a file, without `@` entries.
Map<String, dynamic> _messages(Map<String, dynamic> arb) => {
  for (final MapEntry(:key, :value) in arb.entries)
    if (!key.startsWith('@')) key: value,
};

/// The arguments of an ICU message: `{name}` and `{name, plural, …}` or
/// `{name, select, …}`, also inside their branches. The branches are
/// messages of their own; their selectors (`=1`, `other`) and their text
/// (`other{items}`) are not arguments.
Set<String> placeholdersOf(String message) {
  final names = <String>{};
  var i = 0;

  late void Function() readArgument;

  // Text up to the closing brace of the current level (or the end).
  void readMessage() {
    while (i < message.length && message[i] != '}') {
      if (message[i] == '{') {
        i++;
        readArgument();
      } else {
        i++;
      }
    }
  }

  readArgument = () {
    final start = i;
    while (i < message.length && !',}'.contains(message[i])) {
      i++;
    }
    names.add(message.substring(start, i).trim());
    if (i < message.length && message[i] == ',') {
      i++;
      // The type (plural, select, date, …).
      while (i < message.length && !',}'.contains(message[i])) {
        i++;
      }
      if (i < message.length && message[i] == ',') {
        i++;
        // Selectors and branches up to the end of the argument.
        while (i < message.length && message[i] != '}') {
          if (message[i] == '{') {
            i++;
            readMessage();
          }
          i++;
        }
      }
    }
    i++; // the closing brace of the argument
  };

  readMessage();
  return names;
}

void main() {
  final files = _readArbFiles();
  final template = files['en']!;
  final templateMessages = _messages(template);

  test('placeholdersOf reads simple and plural arguments', () {
    expect(placeholdersOf('Same as phone ({language})'), {'language'});
    expect(placeholdersOf('No placeholder'), isEmpty);
    expect(
      placeholdersOf('{count, plural, =1{one item} other{{count} items}}'),
      {'count'},
    );
    expect(placeholdersOf('{n, plural, =0{none} other{{name}: {n}}} left'), {
      'n',
      'name',
    });
  });

  test('the template is app_en.arb and every message has a description', () {
    expect(File('$_arbDir/$_template').existsSync(), isTrue);
    expect(template['@@locale'], 'en');
    for (final key in templateMessages.keys) {
      final attributes = template['@$key'];
      expect(attributes, isA<Map<String, dynamic>>(), reason: key);
      final description = (attributes as Map)['description'];
      expect(description, isA<String>(), reason: key);
      expect((description as String).trim(), isNotEmpty, reason: key);
    }
  });

  test('the placeholders of the template are declared', () {
    for (final MapEntry(:key, :value) in templateMessages.entries) {
      final declared =
          ((template['@$key'] as Map)['placeholders'] as Map?)?.keys.toSet() ??
          <String>{};
      expect(placeholdersOf(value as String), declared, reason: key);
    }
  });

  for (final MapEntry(key: tag, value: arb) in files.entries) {
    group('app_${tag.replaceAll('-', '_')}.arb', () {
      final messages = _messages(arb);

      test('@@locale matches the file name', () {
        expect((arb['@@locale'] as String).replaceAll('_', '-'), tag);
      });

      test('exactly the keys of the template', () {
        expect(messages.keys.toSet(), templateMessages.keys.toSet());
      });

      test('every message is a text that is not empty', () {
        for (final MapEntry(:key, :value) in messages.entries) {
          expect(value, isA<String>(), reason: key);
          expect((value as String).trim(), isNotEmpty, reason: key);
        }
      });

      test('the same placeholders as the template for every key', () {
        for (final key in templateMessages.keys) {
          final message = messages[key];
          if (message is! String) continue; // reported above
          expect(
            placeholdersOf(message),
            placeholdersOf(templateMessages[key] as String),
            reason: key,
          );
        }
      });

      test('names itself (languageNativeName)', () {
        expect(messages['languageNativeName'], isA<String>());
        if (tag != 'en') {
          expect(
            messages['languageNativeName'],
            isNot(templateMessages['languageNativeName']),
            reason: 'the name of the language in the language itself',
          );
        }
      });

      test('the language has Material texts (date picker, buttons)', () {
        expect(kMaterialSupportedLanguages, contains(tag.split('-').first));
      });
    });
  }

  test('AppLocalizations.supportedLocales and the .arb files match', () {
    expect(
      AppLocalizations.supportedLocales.map((l) => l.toLanguageTag()).toSet(),
      files.keys.toSet(),
    );
  });

  test('every reviewed language is shipped', () {
    expect(files.keys.toSet().containsAll(reviewedLanguages), isTrue);
  });
}

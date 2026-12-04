// Names and labels from the ARB files: German exactly as before, English
// as in docs/GLOSSARY.md, section "UI terms".
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifelog/l10n/app_localizations.dart';
import 'package:lifelog/model/entry.dart';
import 'package:lifelog/module/module_catalog.dart';

import '../helpers.dart';

void main() {
  final catalog = ModuleCatalog.defaults();

  group('modules and types', () {
    test('module names and descriptions', () {
      String names(AppLocalizations l) => [
        for (final m in catalog.modules) '${m.label(l)}: ${m.description(l)}',
      ].join(' | ');
      expect(
        names(de),
        'Gesundheit: Befunde, Arztbriefe, Laborwerte | '
        'Ernährung: Mahlzeiten und Nährwerte | '
        'Rezepte: Kochrezepte sammeln | '
        'Sport: Training und Wettkämpfe',
      );
      expect(
        names(en),
        'Health: Reports, letters, lab results | '
        'Nutrition: Meals and nutrients | '
        'Recipes: Collect cooking recipes | '
        'Sport: Training and competitions',
      );
    });

    test('type names of health', () {
      final types = catalog.types('health');
      expect(
        [for (final t in types) t.label(de)],
        [
          'Arztbrief', 'Laborbefund', 'Rezept', 'Sonstiges', //
        ],
      );
      expect(
        [for (final t in types) t.label(en)],
        [
          "Doctor's letter", 'Lab report', 'Prescription', 'Other', //
        ],
      );
    });

    test('an unknown type shows its code in every language', () {
      expect(catalog.typeName(de, 'health', 'x_ray'), 'x_ray');
      expect(catalog.typeName(en, 'health', 'x_ray'), 'x_ray');
    });

    test('an entry without type and file name: „Dokument“, „Document“', () {
      final entry = EntrySummary(
        id: '6750a1b2c3d4e5f6a7b8c9d0',
        module: 'health',
        type: null,
        documentDate: null,
        importedAt: DateTime.utc(2026, 12, 3),
        issuer: null,
      );
      expect(entryTitle(de, catalog, entry), 'Dokument');
      expect(entryTitle(en, catalog, entry), 'Document');
    });
  });

  testWidgets('module overview with the phone in English', (tester) async {
    tester.platformDispatcher.localesTestValue = const [Locale('en', 'US')];
    useLargeScreen(tester);
    await tester.pumpWidget(testApp(fastMock()));
    await tester.pumpAndSettle();

    expect(find.text('Health'), findsOneWidget);
    expect(find.text('Reports, letters, lab results'), findsOneWidget);
    expect(find.text('Nutrition'), findsOneWidget);
    expect(find.text('Gesundheit'), findsNothing);
  });
}

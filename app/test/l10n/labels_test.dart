// Names and labels from the ARB files: German exactly as before, English
// as in docs/GLOSSARY.md, section "UI terms".
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifelog/l10n/app_localizations.dart';
import 'package:lifelog/l10n/routine_labels.dart';
import 'package:lifelog/model/entry.dart';
import 'package:lifelog/model/routine.dart';
import 'package:lifelog/module/module_catalog.dart';
import 'package:lifelog/screens/verification_view.dart';
import 'package:lifelog/settings/display_settings.dart';
import 'package:lifelog/widgets/status_icon.dart';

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

  group('status labels', () {
    test('icon sizes', () {
      expect(
        [for (final s in IconSize.values) s.label(de)],
        ['Normal', 'Groß', 'Sehr groß'],
      );
      expect(
        [for (final s in IconSize.values) s.label(en)],
        ['Normal', 'Large', 'Extra large'],
      );
    });

    test('entry status', () {
      expect(
        [for (final k in EntryStatusKind.values) k.label(de)],
        ['Wird verarbeitet', 'Fehlgeschlagen', 'Bitte prüfen', 'In Ordnung'],
      );
      expect(
        [for (final k in EntryStatusKind.values) k.label(en)],
        ['Processing', 'Failed', 'Please check', 'OK'],
      );
    });

    test('routine status', () {
      expect(
        [for (final s in RoutineStatus.values) s.label(de)],
        ['geplant', 'aktiv', 'pausiert', 'beendet'],
      );
      expect(
        [for (final s in RoutineStatus.values) s.label(en)],
        ['planned', 'active', 'paused', 'ended'],
      );
    });

    test('occurrence status', () {
      expect(
        [for (final s in OccurrenceStatus.values) s.label(de)],
        ['offen', 'erledigt', 'ausgelassen', 'pausiert'],
      );
      expect(
        [for (final s in OccurrenceStatus.values) s.label(en)],
        ['to do', 'done', 'skipped', 'paused'],
      );
    });

    test('not found in the original', () {
      expect(notFoundLabel(de), 'Bitte prüfen: nicht im Original gefunden');
      expect(notFoundLabel(en), 'Please check: not found in original');
    });

    for (final (frequency, german, english) in [
      (
        Frequency.hourly,
        ['jede Stunde', 'alle 2 Stunden', 'alle 21 Stunden'],
        ['every hour', 'every 2 hours', 'every 21 hours'],
      ),
      (
        Frequency.daily,
        ['jeden Tag', 'jeden 2. Tag', 'jeden 21. Tag'],
        ['every day', 'every 2 days', 'every 21 days'],
      ),
      (
        Frequency.weekly,
        ['jede Woche', 'jede 2. Woche', 'jede 21. Woche'],
        ['every week', 'every 2 weeks', 'every 21 weeks'],
      ),
    ]) {
      test('interval ${frequency.name}: 1, 2, 21', () {
        expect([
          for (final n in [1, 2, 21]) intervalLabel(de, frequency, n),
        ], german);
        expect([
          for (final n in [1, 2, 21]) intervalLabel(en, frequency, n),
        ], english);
      });
    }
  });

  testWidgets('icon size and status in the settings with the phone in '
      'English', (tester) async {
    tester.platformDispatcher.localesTestValue = const [Locale('en', 'US')];
    useLargeScreen(tester);
    await tester.pumpWidget(testApp(fastMock()));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Einstellungen'));
    await tester.pumpAndSettle();

    for (final text in [
      'Large',
      'Extra large',
      'Processing',
      'Failed',
      'Please check',
      'OK',
    ]) {
      expect(find.text(text), findsOneWidget, reason: text);
    }
    expect(find.text('Sehr groß'), findsNothing);
    expect(find.text('Wird verarbeitet'), findsNothing);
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

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifelog/module/module_definition.dart';
import 'package:lifelog/module/module_catalog.dart';
import 'package:lifelog/screens/entry_screen.dart';
import 'package:lifelog/screens/original_file_screen.dart';
import 'package:lifelog/screens/timeline_screen.dart';
import 'package:lifelog/widgets/navigation.dart';

import '../helpers.dart';

/// Primary color derived from a base color (as in the module theme).
Color primaryFrom(Color color) =>
    ColorScheme.fromSeed(seedColor: color).primary;

/// Primary color that applies at the place of the found widget.
Color primaryAt(WidgetTester tester, Finder finder) =>
    Theme.of(tester.element(finder)).colorScheme.primary;

/// Copy of a module with another color or another active state.
ModuleDefinition modified(ModuleDefinition m, {Color? color, bool? active}) =>
    ModuleDefinition(
      id: m.id,
      label: m.label,
      description: m.description,
      icon: m.icon,
      color: color ?? m.color,
      types: m.types,
      active: active ?? m.active,
    );

Future<void> startApp(WidgetTester tester, {ModuleCatalog? catalog}) async {
  useLargeScreen(tester);
  await tester.pumpWidget(testApp(fastMock(), catalog: catalog));
  await tester.pumpAndSettle();
}

void main() {
  group('tiles', () {
    testWidgets('one tile per module, three „Bald verfügbar“', (tester) async {
      await startApp(tester);

      expect(find.text('Lifelog'), findsOneWidget);
      expect(find.text('Mock'), findsOneWidget);
      for (final name in ['Gesundheit', 'Ernährung', 'Rezepte', 'Sport']) {
        expect(find.text(name), findsOneWidget, reason: name);
      }
      expect(find.text('Bald verfügbar'), findsNWidgets(3));
      // The modules screen itself loads nothing and shows no timeline.
      expect(find.byType(TimelineScreen), findsNothing);
    });

    for (final scale in [1.0, 1.5, 2.0]) {
      testWidgets('360 dp wide, font size $scale: the tiles grow, nothing '
          'overflows', (tester) async {
        // Tall: with one column every tile has to be built.
        tester.view.physicalSize = const Size(360, 2000);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await tester.pumpWidget(testApp(fastMock()));
        await tester.pumpAndSettle();

        // An overflow would have failed the test already; the texts are
        // inside their tile, „Bald verfügbar“ too.
        expect(tester.takeException(), isNull);
        for (final name in ['Gesundheit', 'Sport']) {
          final tile = find.ancestor(
            of: find.text(name),
            matching: find.byType(Card),
          );
          final tileRect = tester.getRect(tile);
          final texts = find.descendant(of: tile, matching: find.byType(Text));
          for (final text in texts.evaluate()) {
            final rect = tester.getRect(find.byWidget(text.widget));
            expect(
              tileRect.contains(rect.bottomRight - const Offset(1, 1)),
              isTrue,
              reason: '$name: ${(text.widget as Text).data}',
            );
          }
        }
        expect(
          tester.getSize(find.byType(Card).first).height,
          greaterThanOrEqualTo(200 * (scale == 1.0 ? 1 : 1.1)),
        );
        // Wider tiles with larger text, so that names like „Gesundheit“ are
        // not cut off: on 360 dp two columns at 1.0, one from 1.5 on.
        final columns = {
          for (final element in find.byType(Card).evaluate())
            tester.getTopLeft(find.byWidget(element.widget)).dx,
        };
        expect(columns, hasLength(scale == 1.0 ? 2 : 1));
      });
    }

    testWidgets('inactive tile does not react', (tester) async {
      await startApp(tester);

      await tester.tap(find.text('Ernährung'));
      await tester.pumpAndSettle();

      expect(find.byType(TimelineScreen), findsNothing);
      expect(find.text('Lifelog'), findsOneWidget);
    });

    testWidgets('screen reader: inactive tile is disabled', (tester) async {
      final semantics = tester.ensureSemantics();
      await startApp(tester);

      expect(
        tester.getSemantics(find.bySemanticsLabel('Sport, bald verfügbar')),
        isSemantics(isButton: true, isEnabled: false, hasTapAction: false),
      );
      expect(
        tester.getSemantics(find.bySemanticsLabel('Gesundheit')),
        isSemantics(isButton: true, isEnabled: true, hasTapAction: true),
      );
      semantics.dispose();
    });

    testWidgets('screen reader: the tap action opens the module', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await startApp(tester);

      tester.semantics.tap(find.semantics.byLabel('Gesundheit'));
      await tester.pumpAndSettle();
      expect(find.byType(TimelineScreen), findsOneWidget);
      semantics.dispose();
    });
  });

  group('navigation', () {
    testWidgets('health opens the shell, „Übersicht“ leads back', (
      tester,
    ) async {
      await startApp(tester);
      await openHealth(tester);

      expect(find.byType(TimelineScreen), findsOneWidget);
      expect(find.text('Labor Muster GmbH, Salzburg'), findsOneWidget);

      await tester.tap(find.text('Übersicht'));
      await tester.pumpAndSettle();

      expect(find.byType(TimelineScreen), findsNothing);
      expect(find.text('Bald verfügbar'), findsNWidgets(3));
    });

    testWidgets('„Übersicht“ is an arrow with text, as large as the '
        'settings button', (tester) async {
      await startApp(tester);
      final settingsButton = tester.getSize(
        find.byKey(const ValueKey('settings-button')),
      );
      final settingsIcon = tester.getSize(find.byIcon(Icons.settings_outlined));
      await openHealth(tester);

      final back = find.byType(ModulesButton);
      expect(
        find.descendant(of: back, matching: find.text('Übersicht')),
        findsOneWidget,
      );
      final arrow = find.descendant(
        of: back,
        matching: find.byIcon(Icons.arrow_back),
      );
      expect(arrow, findsOneWidget);
      expect(tester.getSize(arrow), settingsIcon);
      expect(
        tester
            .getSize(
              find.descendant(of: back, matching: find.byType(FilledButton)),
            )
            .height,
        settingsButton.height,
      );
      // The old symbol is gone.
      expect(find.byIcon(Icons.apps), findsNothing);
    });
    testWidgets('„Übersicht“ also exists in upload and questions', (
      tester,
    ) async {
      await startApp(tester);
      for (final tab in ['Upload', 'Fragen']) {
        await openHealth(tester);
        await tester.tap(
          find.descendant(
            of: find.byType(NavigationBar),
            matching: find.text(tab),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Übersicht'));
        await tester.pumpAndSettle();
        expect(find.text('Bald verfügbar'), findsNWidgets(3), reason: tab);
      }
    });

    testWidgets('the system back button leads to the modules screen', (
      tester,
    ) async {
      await startApp(tester);
      await openHealth(tester);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();

      expect(find.byType(TimelineScreen), findsNothing);
      expect(find.text('Bald verfügbar'), findsNWidgets(3));
    });
  });

  group('color scheme', () {
    testWidgets('module in its color, modules screen neutral', (tester) async {
      await startApp(tester);
      final modulesPrimary = primaryAt(tester, find.text('Lifelog'));

      await openHealth(tester);
      final timelinePrimary = primaryAt(tester, find.byType(TimelineScreen));

      expect(timelinePrimary, primaryFrom(Colors.teal));
      expect(modulesPrimary, isNot(timelinePrimary));
    });

    testWidgets('color comes from the catalog', (tester) async {
      final violetCatalog = ModuleCatalog([
        modified(defaultModules.first, color: Colors.purple),
      ]);
      await startApp(tester, catalog: violetCatalog);
      await openHealth(tester);

      expect(
        primaryAt(tester, find.byType(TimelineScreen)),
        primaryFrom(Colors.purple),
      );
    });

    testWidgets('is kept in the entry, dialog and original file', (
      tester,
    ) async {
      final teal = primaryFrom(Colors.teal);
      await startApp(tester);
      await openHealth(tester);

      // Entry view (opened via Navigator.push)
      await tester.tap(find.text('Dr. Erika Beispiel, Allgemeinmedizin'));
      await tester.pumpAndSettle();
      expect(primaryAt(tester, find.byType(EntryScreen)), teal);

      // Dialog
      await tester.tap(find.byTooltip('Quelle korrigieren'));
      await tester.pumpAndSettle();
      expect(primaryAt(tester, find.byType(AlertDialog)), teal);
      await tester.tap(find.text('Abbrechen'));
      await tester.pumpAndSettle();

      // Original file (opened from the entry view)
      await tester.tap(find.text('Originaldatei öffnen'));
      await tester.pumpAndSettle();
      expect(primaryAt(tester, find.byType(OriginalFileScreen)), teal);
    });

    testWidgets('tiles show the color of their module', (tester) async {
      await startApp(tester);

      // Active tiles: gradient from the module's container colors.
      for (final module in defaultModules.where((m) => m.active)) {
        final ink = tester.widget<Ink>(
          find.ancestor(
            of: find.text(module.label(de)),
            matching: find.byType(Ink),
          ),
        );
        final gradient =
            (ink.decoration! as BoxDecoration).gradient! as LinearGradient;
        final scheme = ColorScheme.fromSeed(seedColor: module.color);
        expect(gradient.colors, [
          scheme.primaryContainer,
          scheme.secondaryContainer,
        ], reason: module.id);
      }
    });
  });

  testWidgets('timeline only shows entries of its own module', (tester) async {
    // Sport is active here; all mock entries belong to health.
    final catalog = ModuleCatalog([
      defaultModules.first,
      modified(defaultModules.last, active: true),
    ]);
    await startApp(tester, catalog: catalog);

    await tester.tap(find.text('Sport'));
    await tester.pumpAndSettle();
    expect(find.byType(TimelineScreen), findsOneWidget);
    expect(find.textContaining('Noch keine Dokumente'), findsOneWidget);

    await tester.tap(find.text('Übersicht'));
    await tester.pumpAndSettle();
    await openHealth(tester);
    expect(find.text('Labor Muster GmbH, Salzburg'), findsOneWidget);
  });
}

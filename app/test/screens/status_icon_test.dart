// The status icon of an entry (background uploads): four states with their
// own icon, color and screen-reader text; empty for an older backend.
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifelog/model/entry.dart';
import 'package:lifelog/module/module_catalog.dart';
import 'package:lifelog/widgets/status_icon.dart';

import '../helpers.dart';

/// Contrast ratio as in WCAG 2.
double contrast(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  return (max(la, lb) + 0.05) / (min(la, lb) + 0.05);
}

EntrySummary entryWith({
  EntryStatus status = EntryStatus.ready,
  bool statusKnown = true,
  bool needsReview = false,
  DateTime? reviewedAt,
}) => EntrySummary(
  id: 'e1',
  module: 'health',
  type: null,
  documentDate: null,
  importedAt: DateTime.utc(2026, 12, 3, 9, 12),
  issuer: null,
  status: status,
  statusKnown: statusKnown,
  needsReview: needsReview,
  reviewedAt: reviewedAt,
);

Future<void> show(
  WidgetTester tester,
  EntrySummary entry, {
  bool noAnimations = false,
}) async {
  if (noAnimations) {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
  }
  await tester.pumpWidget(
    localizedApp(
      Scaffold(
        body: Center(child: EntryStatusIcon(entry: entry)),
      ),
    ),
  );
}

/// The color of the filled circle in the icon.
Color badgeColor(WidgetTester tester) {
  final box = tester.widget<DecoratedBox>(
    find.descendant(
      of: find.byType(EntryStatusIcon),
      matching: find.byType(DecoratedBox),
    ),
  );
  return (box.decoration as BoxDecoration).color!;
}

void main() {
  final cases = [
    (
      'failed',
      entryWith(status: EntryStatus.failed),
      Icons.close,
      statusFailedColor,
      'Fehlgeschlagen',
    ),
    (
      'ready, needs a review',
      entryWith(needsReview: true),
      Icons.priority_high,
      statusReviewColor,
      'Bitte prüfen',
    ),
  ];

  for (final (name, entry, icon, color, label) in cases) {
    testWidgets('$name: its icon, color and text', (tester) async {
      final semantics = tester.ensureSemantics();
      await show(tester, entry);

      expect(find.byIcon(icon), findsOneWidget);
      expect(badgeColor(tester), color);
      expect(tester.widget<Icon>(find.byIcon(icon)).color, Colors.white);
      expect(find.bySemanticsLabel(label), findsOneWidget);
      expect(tester.getSize(find.byType(EntryStatusIcon)), const Size(24, 24));
      semantics.dispose();
    });
  }

  final okCases = [
    ('ready', entryWith()),
    (
      'ready, reviewed',
      entryWith(needsReview: true, reviewedAt: DateTime.utc(2026, 12, 3)),
    ),
  ];

  for (final (name, entry) in okCases) {
    testWidgets('$name: a small muted check, no circle, centered in the same '
        'space; „In Ordnung“', (tester) async {
      final semantics = tester.ensureSemantics();
      await show(tester, entry);

      final check = tester.widget<Icon>(find.byIcon(Icons.check));
      expect(check.color, statusOkColor);
      expect(check.size, 16);
      expect(
        find.descendant(
          of: find.byType(EntryStatusIcon),
          matching: find.byType(DecoratedBox),
        ),
        findsNothing,
      );
      expect(
        tester.getCenter(find.byIcon(Icons.check)),
        tester.getCenter(find.byType(EntryStatusIcon)),
      );
      expect(tester.getSize(find.byType(EntryStatusIcon)), const Size(24, 24));
      expect(find.bySemanticsLabel('In Ordnung'), findsOneWidget);
      semantics.dispose();
    });
  }

  testWidgets('processing: a spinner and „Wird verarbeitet“', (tester) async {
    final semantics = tester.ensureSemantics();
    await show(tester, entryWith(status: EntryStatus.processing));

    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.bySemanticsLabel('Wird verarbeitet'), findsOneWidget);
    expect(tester.binding.hasScheduledFrame, isTrue);
    semantics.dispose();
  });

  testWidgets('processing with „Animationen entfernen“: a still hourglass', (
    tester,
  ) async {
    await show(
      tester,
      entryWith(status: EntryStatus.processing),
      noAnimations: true,
    );
    await tester.pump();

    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.byIcon(Icons.hourglass_empty), findsOneWidget);
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  testWidgets('no known status (older backend): empty', (tester) async {
    await show(tester, entryWith(statusKnown: false));

    expect(find.byType(Icon), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(tester.getSize(find.byType(EntryStatusIcon)), const Size(24, 24));
  });

  test('the four states have four different looks', () {
    expect({statusFailedColor, statusReviewColor, statusOkColor}, hasLength(3));
    expect(
      EntryStatusKind.values.map((k) => k.label(de)).toSet(),
      hasLength(4),
    );
  });

  test('red and orange keep a contrast of at least 3:1 to white and to '
      'the surface', () {
    final surface = ThemeData().colorScheme.surface;
    for (final color in [statusFailedColor, statusReviewColor]) {
      expect(contrast(color, Colors.white), greaterThanOrEqualTo(3));
      expect(contrast(color, surface), greaterThanOrEqualTo(3));
    }
  });

  test('the green check keeps at least 3:1 (graphics) on every surface of '
      'every module, as its comment says (3.75:1)', () {
    final seeds = [
      Colors.blueGrey,
      for (final module in ModuleCatalog.defaults().modules) module.color,
    ];
    var lowest = double.infinity;
    for (final seed in seeds) {
      final colors = ThemeData(colorSchemeSeed: seed).colorScheme;
      for (final surface in [
        colors.surface,
        colors.surfaceContainerLow,
        colors.surfaceContainer,
        colors.surfaceContainerHigh,
        colors.surfaceContainerHighest,
      ]) {
        lowest = min(lowest, contrast(statusOkColor, surface));
      }
    }
    expect(lowest, greaterThanOrEqualTo(3.75));
  });
}

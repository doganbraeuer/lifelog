// The status icon of an entry (background uploads): four states with their
// own icon, color and screen-reader text; empty for an older backend.
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifelog/model/entry.dart';
import 'package:lifelog/widgets/status_icon.dart';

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
    MaterialApp(
      home: Scaffold(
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
    ('ready', entryWith(), Icons.check, statusOkColor, 'In Ordnung'),
    (
      'ready, reviewed',
      entryWith(needsReview: true, reviewedAt: DateTime.utc(2026, 12, 3)),
      Icons.check,
      statusOkColor,
      'In Ordnung',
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
    expect(EntryStatusKind.values.map((k) => k.label).toSet(), hasLength(4));
  });

  test('the fixed colors keep a contrast of at least 3:1 to white and to '
      'the surface', () {
    final surface = ThemeData().colorScheme.surface;
    for (final color in [statusFailedColor, statusReviewColor, statusOkColor]) {
      expect(contrast(color, Colors.white), greaterThanOrEqualTo(3));
      expect(contrast(color, surface), greaterThanOrEqualTo(3));
    }
  });
}

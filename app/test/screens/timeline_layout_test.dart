// Timeline row and module app bars after the meeting of 30 November: the
// date sits larger on the line of the title, below it there is room for a
// status icon; the app bars of a module's pages have the light module color
// with a contrast of at least 4.5:1.

import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifelog/module/module_catalog.dart';
import 'package:lifelog/screens/question_screen.dart';
import 'package:lifelog/screens/routines_screen.dart';
import 'package:lifelog/screens/timeline_screen.dart';
import 'package:lifelog/screens/upload_screen.dart';
import 'package:lifelog/widgets/navigation.dart';

import '../helpers.dart';

const labIssuer = 'Labor Muster GmbH, Salzburg';
const unknown = 'Quelle unbekannt';

/// Contrast ratio as in WCAG 2: (lighter + 0.05) / (darker + 0.05).
double contrast(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  return (max(la, lb) + 0.05) / (min(la, lb) + 0.05);
}

/// The row (ListTile) that shows [issuer].
Finder rowOf(String issuer) =>
    find.ancestor(of: find.text(issuer), matching: find.byType(ListTile));

/// The empty place for the status icon in [row].
Finder statusSlotIn(Finder row) => find.descendant(
  of: row,
  matching: find.byWidgetPredicate(
    (widget) =>
        widget.key is ValueKey<String> &&
        (widget.key! as ValueKey<String>).value.startsWith('status-'),
  ),
);

Future<void> goToTimeline(WidgetTester tester) async {
  useLargeScreen(tester);
  await tester.pumpWidget(testApp(fastMock()));
  await tester.pumpAndSettle();
  await openHealth(tester);
}

void main() {
  group('timeline row, right column', () {
    testWidgets('the date is in titleMedium on the line of the title, '
        'below it an empty place for the status icon', (tester) async {
      await goToTimeline(tester);
      final row = rowOf(labIssuer);
      final title = find.descendant(
        of: row,
        matching: find.text('Laborbefund'),
      );
      final date = find.descendant(of: row, matching: find.text('14.10.2026'));

      final titleMedium = Theme.of(tester.element(date))
          .textTheme
          .titleMedium!
          .fontSize;
      expect(tester.widget<Text>(date).style?.fontSize, titleMedium);
      // Same line: the date starts at the height of the title.
      expect(
        tester.getTopLeft(date).dy,
        moreOrLessEquals(tester.getTopLeft(title).dy, epsilon: 1),
      );

      final slot = statusSlotIn(row);
      expect(slot, findsOneWidget);
      expect(tester.getSize(slot), const Size.square(24));
      // Below the date, flush right with it, still empty.
      expect(
        tester.getTopLeft(slot).dy,
        greaterThanOrEqualTo(tester.getBottomLeft(date).dy),
      );
      expect(
        tester.getTopRight(slot).dx,
        moreOrLessEquals(tester.getTopRight(date).dx, epsilon: 1),
      );
      expect(
        find.descendant(of: slot, matching: find.byType(Icon)),
        findsNothing,
      );
    });

    testWidgets('„ohne Datum“ stays in italics at the place of the date', (
      tester,
    ) async {
      await goToTimeline(tester);
      final row = rowOf(unknown);
      final title = find.descendant(of: row, matching: find.text('Sonstiges'));
      final noDate = find.descendant(
        of: row,
        matching: find.text('ohne Datum'),
      );

      expect(tester.widget<Text>(noDate).style?.fontStyle, FontStyle.italic);
      expect(
        tester.getTopLeft(noDate).dy,
        moreOrLessEquals(tester.getTopLeft(title).dy, epsilon: 1),
      );
      expect(statusSlotIn(row), findsOneWidget);
    });
  });

  group('app bar of the module pages', () {
    testWidgets('light module color on all four pages, title and subtitle '
        'with a contrast of at least 4.5:1', (tester) async {
      await goToTimeline(tester);
      final scheme = Theme.of(tester.element(find.byType(TimelineScreen)))
          .colorScheme;

      for (final (tab, page) in [
        ('Zeitleiste', TimelineScreen),
        ('Routinen', RoutinesScreen),
        ('Hochladen', UploadScreen),
        ('Fragen', QuestionScreen),
      ]) {
        await tester.tap(
          find.descendant(
            of: find.byType(NavigationBar),
            matching: find.text(tab),
          ),
        );
        await tester.pumpAndSettle();
        final bar = find.descendant(
          of: find.byType(page),
          matching: find.byType(AppBar),
        );
        expect(
          tester.widget<AppBar>(bar).backgroundColor,
          scheme.primaryContainer,
          reason: tab,
        );
        final title = tester.renderObject<RenderParagraph>(
          find.descendant(of: bar, matching: find.text(tab)),
        );
        final color = title.text.style!.color!;
        expect(color, scheme.onPrimaryContainer, reason: tab);
        expect(
          contrast(color, scheme.primaryContainer),
          greaterThanOrEqualTo(4.5),
          reason: tab,
        );
      }

      // The line below the title of the timeline.
      await tester.tap(
        find.descendant(
          of: find.byType(NavigationBar),
          matching: find.text('Zeitleiste'),
        ),
      );
      await tester.pumpAndSettle();
      final subtitle = tester.renderObject<RenderParagraph>(
        find.text('Dokumentdatum · neueste zuerst'),
      );
      expect(
        contrast(subtitle.text.style!.color!, scheme.primaryContainer),
        greaterThanOrEqualTo(4.5),
      );
    });

    test('every module color keeps a contrast of at least 4.5:1', () {
      for (final module in ModuleCatalog.defaults().modules) {
        final scheme = moduleTheme(module).colorScheme;
        expect(
          contrast(scheme.onPrimaryContainer, scheme.primaryContainer),
          greaterThanOrEqualTo(4.5),
          reason: module.id,
        );
      }
    });
  });
}

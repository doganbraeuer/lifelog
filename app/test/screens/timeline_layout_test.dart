// Timeline row and module app bars after the meeting of 30 November: the
// date sits larger on the line of the title, below it the status icon; the
// dot on the axis is on the middle of the title line; the app bars of a
// module's pages have the light module color with a contrast of at least
// 4.5:1.

import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifelog/api/mock_api_client.dart';
import 'package:lifelog/module/module_catalog.dart';
import 'package:lifelog/screens/question_screen.dart';
import 'package:lifelog/screens/series_screen.dart';
import 'package:lifelog/screens/routines_screen.dart';
import 'package:lifelog/screens/timeline_screen.dart';
import 'package:lifelog/screens/upload_screen.dart';
import 'package:lifelog/widgets/navigation.dart';
import 'package:lifelog/widgets/status_icon.dart';

import '../helpers.dart';
import 'frame_overflow_test.dart' show useSmallPhone;
import 'routine_overflow_test.dart' show loadRoboto;

const labIssuer = 'Labor Muster GmbH, Salzburg';
const unknown = 'Quelle unbekannt';

/// Contrast ratio as in WCAG 2: (lighter + 0.05) / (darker + 0.05).
double contrast(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  return (max(la, lb) + 0.05) / (min(la, lb) + 0.05);
}

/// Whether [widget] has a string key starting with [prefix].
bool hasKeyPrefix(Widget widget, String prefix) =>
    widget.key is ValueKey<String> &&
    (widget.key! as ValueKey<String>).value.startsWith(prefix);

/// The row (key `entry-<id>`) that shows [issuer].
Finder rowOf(String issuer) => find.ancestor(
  of: find.text(issuer),
  matching: find.byWidgetPredicate((w) => hasKeyPrefix(w, 'entry-')),
);

/// The place of the status icon in [row].
Finder statusSlotIn(Finder row) => find.descendant(
  of: row,
  matching: find.byWidgetPredicate((w) => hasKeyPrefix(w, 'status-')),
);

/// The dot on the axis in [row].
Finder dotIn(Finder row) => find.descendant(
  of: row,
  matching: find.byWidgetPredicate((w) => hasKeyPrefix(w, 'dot-')),
);

/// The title line (title and date) in [row].
Finder titleLineIn(Finder row) => find.descendant(
  of: row,
  matching: find.byWidgetPredicate((w) => hasKeyPrefix(w, 'titleLine-')),
);

Future<void> goToTimeline(WidgetTester tester, [MockApiClient? mock]) async {
  useLargeScreen(tester);
  await tester.pumpWidget(testApp(mock ?? fastMock()));
  await tester.pumpAndSettle();
  await openHealth(tester);
}

void main() {
  group('timeline row, right column', () {
    testWidgets('the date is in titleMedium on the line of the title, '
        'below it the status icon', (tester) async {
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
      // Same line: title and date share the baseline.
      expect(
        tester.getBottomLeft(date).dy,
        moreOrLessEquals(tester.getBottomLeft(title).dy, epsilon: 2),
      );

      final slot = statusSlotIn(row);
      expect(slot, findsOneWidget);
      expect(tester.getSize(slot), const Size.square(24));
      // Below the date, flush right with it; the lab report was checked.
      expect(
        tester.getTopLeft(slot).dy,
        greaterThanOrEqualTo(tester.getBottomLeft(date).dy),
      );
      expect(
        tester.getTopRight(slot).dx,
        moreOrLessEquals(tester.getTopRight(date).dx, epsilon: 1),
      );
      expect(
        find.descendant(of: slot, matching: find.byIcon(Icons.check)),
        findsOneWidget,
      );
    });

    testWidgets('an older backend without status: the place stays empty', (
      tester,
    ) async {
      await goToTimeline(tester, LegacyMock());
      final slot = statusSlotIn(rowOf(labIssuer));
      expect(slot, findsOneWidget);
      expect(
        find.descendant(of: slot, matching: find.byType(Icon)),
        findsNothing,
      );
      expect(find.byType(EntryStatusIcon), findsWidgets);
      expect(find.bySemanticsLabel('In Ordnung'), findsNothing);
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
        tester.getBottomLeft(noDate).dy,
        moreOrLessEquals(tester.getBottomLeft(title).dy, epsilon: 2),
      );
      expect(statusSlotIn(row), findsOneWidget);
    });

    for (final scale in [1.0, 1.5, 2.0]) {
      testWidgets('the middle of the dot is on the middle of the title line '
          '(text × $scale)', (tester) async {
        // From the start: the „Bereiche“ grid grows with the font size.
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await goToTimeline(tester);

        for (final issuer in [labIssuer, unknown]) {
          final row = rowOf(issuer);
          await tester.ensureVisible(row);
          await tester.pumpAndSettle();
          final dot = tester.getCenter(dotIn(row)).dy;
          final line = tester.getCenter(titleLineIn(row)).dy;
          final date = tester.getCenter(
            find.descendant(
              of: row,
              matching: find.textContaining(RegExp(r'\d\d\.\d\d\.|ohne Datum')),
            ),
          );
          expect(dot, moreOrLessEquals(line, epsilon: 1), reason: issuer);
          // The date sits on that line too, even if the title wraps.
          expect(date.dy, moreOrLessEquals(dot, epsilon: 1), reason: issuer);
        }
      });
    }
  });

  group('line below the app bar of the timeline', () {
    const line = 'Dokumentdatum · neueste zuerst';

    // Android's font: in the square letters of flutter_test the line would
    // wrap on a phone of 360 dp even at normal font size.
    setUpAll(loadRoboto);

    /// The timeline on a phone of 360 dp with the font size [scale].
    Future<void> showOnSmallPhone(WidgetTester tester, double scale) async {
      useSmallPhone(tester, scale);
      await tester.pumpWidget(testApp(fastMock()));
      await tester.pumpAndSettle();
      await openHealth(tester);
    }

    double lineHeight(WidgetTester tester) => tester
        .widget<AppBar>(
          find.ancestor(of: find.text(line), matching: find.byType(AppBar)),
        )
        .bottom!
        .preferredSize
        .height;

    testWidgets('normal font size: 28 dp as before', (tester) async {
      await showOnSmallPhone(tester, 1);
      expect(lineHeight(tester), 28);
      expect(tester.takeException(), isNull);
    });

    for (final scale in [1.5, 2.0]) {
      testWidgets('font size $scale: as high as its text, which may wrap', (
        tester,
      ) async {
        await showOnSmallPhone(tester, scale);
        final text = tester.getSize(find.text(line)).height;
        // The text, 6 dp below it, the progress bar of 4 dp and 2 dp above.
        expect(lineHeight(tester), moreOrLessEquals(text + 12));
        expect(lineHeight(tester), greaterThan(28));
        // The whole text is inside the app bar, above the progress bar.
        final appBar = tester.getRect(
          find.ancestor(of: find.text(line), matching: find.byType(AppBar)),
        );
        expect(
          tester.getRect(find.text(line)).bottom,
          lessThanOrEqualTo(appBar.bottom - 10),
        );
        expect(tester.takeException(), isNull);
      });
    }
  });

  group('app bar of the module pages', () {
    testWidgets('light module color on all five pages, title and subtitle '
        'with a contrast of at least 4.5:1', (tester) async {
      await goToTimeline(tester);
      final scheme = Theme.of(tester.element(find.byType(TimelineScreen)))
          .colorScheme;

      // (tab in the bar, title of the page, page)
      for (final (tab, pageTitle, page) in [
        ('Zeitleiste', 'Zeitleiste', TimelineScreen),
        ('Routinen', 'Routinen', RoutinesScreen),
        ('Upload', 'Hochladen', UploadScreen),
        ('Fragen', 'Fragen', QuestionScreen),
        ('Werte', 'Werte im Verlauf', SeriesScreen),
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
          find.descendant(of: bar, matching: find.text(pageTitle)),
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

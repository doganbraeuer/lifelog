// The five tabs of a module on a small phone with large text, in every
// language: every label fits on one line, nothing is cut off (Dylan's
// review of #67: „Zeitleiste“ and „Hochladen“ with font size 1.5).
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifelog/l10n/app_localizations.dart';

import '../helpers.dart';
import 'frame_overflow_test.dart' show useSmallPhone;
import 'routine_overflow_test.dart' show loadRoboto;

void main() {
  // The real width of the texts needs a real font: the test font draws
  // every letter as a square.
  setUpAll(loadRoboto);

  for (final locale in AppLocalizations.supportedLocales) {
    for (final scale in [1.0, 1.5, 2.0]) {
      testWidgets('${locale.languageCode}, font $scale: five labels fit', (
        tester,
      ) async {
        useSmallPhone(tester, scale);
        tester.platformDispatcher.localesTestValue = [locale];
        addTearDown(tester.platformDispatcher.clearLocalesTestValue);
        final l = lookupAppLocalizations(locale);

        await tester.pumpWidget(testApp(fastMock()));
        await tester.pumpAndSettle();
        await tester.tap(find.text(l.moduleHealth));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        for (final label in [
          l.navTimeline,
          l.navRoutines,
          l.navUploadTab,
          l.navAsk,
          l.navSeries,
        ]) {
          final text = find.descendant(
            of: find.byType(NavigationBar),
            matching: find.text(label),
          );
          expect(text, findsOneWidget, reason: label);
          final paragraph = tester.renderObject<RenderParagraph>(text);
          // The text needs no more width than it has: not wrapped, not
          // cut off, no ellipsis.
          expect(
            paragraph.getMaxIntrinsicWidth(double.infinity),
            lessThanOrEqualTo(paragraph.size.width + 0.5),
            reason:
                '„$label“ does not fit (text scaler ${paragraph.textScaler}, '
                'MediaQuery ${MediaQuery.textScalerOf(tester.element(text))})',
          );
          expect(paragraph.didExceedMaxLines, isFalse, reason: label);
        }
      });
    }
  }
}

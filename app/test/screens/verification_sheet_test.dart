// The explanation of the comparison on a small phone with a status bar and a
// navigation bar: short or long, at normal and large text, the sheet stays
// below the one and its text above the other. With Android's font, see
// timeline_overflow_test.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifelog/l10n/app_language.dart';
import 'package:lifelog/l10n/app_localizations.dart';
import 'package:lifelog/model/entry.dart';

import '../helpers.dart';
import 'frame_overflow_test.dart' show scrollToEnd, useSmallPhone;
import 'routine_overflow_test.dart' show loadRoboto, tap;
import 'timeline_overflow_test.dart' show showEntry;

/// Heights in dp, as on a phone with a camera hole and three buttons.
const statusBar = 40.0;
const navigationBar = 48.0;
const screenHeight = 800.0;

void main() {
  setUpAll(loadRoboto);

  for (final locale in AppLocalizations.supportedLocales) {
    final l = appLocalizationsFor(locale);
    for (final scale in [1.0, 2.0]) {
      for (final (name, id, reasons) in [
        ('short', labReportId, null),
        (
          'long',
          photoLabId,
          const [
            ReviewReason(ReviewReasonKind.readDifferently, field: 'facts.f1'),
          ],
        ),
      ]) {
        testWidgets('${l.localeName}, font size $scale, $name: the '
            'explanation stays out of the system areas', (tester) async {
          useSmallPhone(tester, scale);
          final padding = FakeViewPadding(
            top: statusBar * tester.view.devicePixelRatio,
            bottom: navigationBar * tester.view.devicePixelRatio,
          );
          tester.view.padding = padding;
          tester.view.viewPadding = padding;
          await showEntry(
            tester,
            l,
            id,
            mock: reasons == null ? null : ReasonsMock(id, reasons),
          );
          await tap(tester, find.byTooltip(l.verificationExplanationTooltip));

          final sheet = find.byType(BottomSheet);
          expect(
            tester.getTopLeft(sheet).dy,
            greaterThanOrEqualTo(statusBar),
            reason: 'The sheet reaches under the status bar',
          );
          final title = find.text(l.verificationExplanationTitle);
          expect(title.hitTestable(), findsOneWidget);

          // The end is within reach, above the navigation bar.
          await scrollToEnd(tester);
          final last = find
              .descendant(of: sheet, matching: find.byType(Text))
              .last;
          expect(last.hitTestable(), findsOneWidget);
          expect(
            tester.getBottomLeft(last).dy,
            lessThanOrEqualTo(screenHeight - navigationBar),
          );
        });
      }
    }
  }
}

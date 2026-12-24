// The fixed titles in the app bars, in every language, on a phone 360 and
// 320 dp wide, up to font size 2.0 (Flutter enlarges a title by at most
// 1.34): in full, smaller instead of cut off with „…“. Titles with a name in
// them (entry, series, routine) may be shortened. With Android's font, see
// timeline_overflow_test.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifelog/api/mock_api_client.dart';
import 'package:lifelog/l10n/app_language.dart';
import 'package:lifelog/l10n/app_localizations.dart';

import '../helpers.dart';
import 'frame_overflow_test.dart' show useSmallPhone;
import 'routine_overflow_test.dart' show loadRoboto, tap;
import 'routines_screen_test.dart' show navItem;

/// Without the badge „MOCK“, which only the mock build has next to a title.
class _LikeBackend extends MockApiClient {
  _LikeBackend({bool signedIn = true})
    : super(delay: Duration.zero, clock: () => mockNow) {
    if (signedIn) useToken(signInForTest('admin'));
  }

  @override
  bool get isMock => false;
}

void main() {
  setUpAll(loadRoboto);

  /// What is wrong with the title [title] of the page on top, or `null`.
  String? cutOff(WidgetTester tester, String title) {
    final text = find.descendant(
      of: find.byType(AppBar),
      matching: find.text(title),
    );
    expect(text, findsOneWidget, reason: title);
    final box = tester.renderObject<RenderParagraph>(text);
    final needed = box.getMaxIntrinsicWidth(double.infinity);
    if (box.size.width < needed) {
      return '$title: ${box.size.width.round()} of ${needed.round()} dp';
    }
    final rect = MatrixUtils.transformRect(
      box.getTransformTo(null),
      Offset.zero & box.size,
    );
    final width = tester.view.physicalSize.width;
    return rect.left < 0 || rect.right > width ? '$title: $rect' : null;
  }

  Future<void> start(
    WidgetTester tester,
    AppLocalizations l,
    MockApiClient mock, {
    FakeSessionStore? store,
  }) async {
    turnOffAnimations(tester);
    await tester.pumpWidget(
      testApp(
        mock,
        store: store,
        displaySettingsStore: MemoryDisplaySettingsStore(
          jsonEncode({'iconSize': 'normal', 'language': l.localeName}),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  for (final locale in AppLocalizations.supportedLocales) {
    final l = appLocalizationsFor(locale);
    for (final width in [360.0, 320.0]) {
      for (final scale in [1.0, 1.3, 2.0]) {
        group('${l.localeName}, $width dp, font size $scale:', () {
          testWidgets('before „Bereiche“', (tester) async {
            useSmallPhone(tester, scale, width: width);
            final cut = <String?>[];

            final signedOut = _LikeBackend(signedIn: false);
            await start(tester, l, signedOut, store: FakeSessionStore());
            cut.add(cutOff(tester, l.loginLogIn));

            await tester.pumpWidget(const SizedBox());
            final newPassword = _LikeBackend();
            final store = signedInStore(newPassword);
            newPassword.requirePasswordChange('admin');
            await start(tester, l, newPassword, store: store);
            cut.add(cutOff(tester, l.passwordChooseTitle));

            await tester.pumpWidget(const SizedBox());
            final mock = _LikeBackend();
            await start(
              tester,
              l,
              mock,
              store: signedInStore(mock, consent: false),
            );
            cut.add(cutOff(tester, l.consentTitle));

            expect(cut.nonNulls, isEmpty);
          });

          testWidgets('„Bereiche“, the settings and a module', (tester) async {
            useSmallPhone(tester, scale, width: width);
            final cut = <String?>[];
            Future<void> back() async {
              await tester.binding.handlePopRoute();
              await tester.pumpAndSettle();
            }

            await start(tester, l, _LikeBackend());
            cut.add(cutOff(tester, 'Lifelog'));

            await tap(tester, find.byTooltip(l.settingsTitle));
            cut.add(cutOff(tester, l.settingsTitle));
            await tap(tester, find.text(l.passwordChangeTitle));
            cut.add(cutOff(tester, l.passwordChangeTitle));
            await back();
            await tap(tester, find.text(l.consentPrivacyNotice));
            cut.add(cutOff(tester, l.consentPrivacyNotice));
            await back();
            await back();

            await tap(tester, find.text(l.moduleHealth));
            cut.add(cutOff(tester, l.navTimeline));
            for (final (tab, title) in [
              (l.navUploadTab, l.navUpload),
              (l.navAsk, l.navAsk),
              (l.navSeries, l.seriesTitle),
              (l.navRoutines, l.navRoutines),
            ]) {
              await tester.tap(navItem(tab));
              await tester.pumpAndSettle();
              cut.add(cutOff(tester, title));
            }

            await tester.tap(find.text(l.routineNew));
            await tester.pumpAndSettle();
            cut.add(cutOff(tester, l.routineNew));
            await back();
            await tap(tester, find.text('Vitamin D'));
            final edit = find.text(l.commonEdit);
            await tester.scrollUntilVisible(
              edit,
              300,
              scrollable: find.byType(Scrollable).last,
            );
            await tap(tester, edit);
            cut.add(cutOff(tester, l.routineFormEditTitle));

            expect(cut.nonNulls, isEmpty);
          });
        });
      }
    }
  }
}

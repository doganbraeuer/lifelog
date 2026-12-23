// The app frame on a small phone with large text, in every language: nothing
// overflows. Flutter reports an overflow as an exception while laying out,
// but only for what is built, so every page is scrolled to its end.
import 'dart:convert';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifelog/l10n/app_language.dart';
import 'package:lifelog/l10n/app_localizations.dart';
import 'package:lifelog/screens/change_password_screen.dart';
import 'package:lifelog/screens/consent_screen.dart';
import 'package:lifelog/screens/login_screen.dart';
import 'package:lifelog/screens/module_shell.dart';
import 'package:lifelog/screens/modules_screen.dart';
import 'package:lifelog/screens/settings_screen.dart';

import '../helpers.dart';

/// 360 × 800 dp like the OnePlus 8T, or another [width], font size [scale].
void useSmallPhone(WidgetTester tester, double scale, {double width = 360}) {
  tester.view.physicalSize = Size(width * 3, 2400);
  tester.view.devicePixelRatio = 3.0;
  addTearDown(tester.view.reset);
  tester.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
}

/// Scrolls every vertical list of the page to its end, half a screen at a
/// time, so that everything is laid out once.
Future<void> scrollToEnd(WidgetTester tester) async {
  final states = tester.stateList<ScrollableState>(find.byType(Scrollable));
  for (final state in states.toList()) {
    final position = state.position;
    if (position.axis != Axis.vertical) continue;
    while (position.pixels < position.maxScrollExtent) {
      position.jumpTo(
        min(
          position.pixels + position.viewportDimension / 2,
          position.maxScrollExtent,
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }
  }
}

/// A screen of the app frame and how to get there.
class FrameScreen {
  const FrameScreen(
    this.name,
    this.screen, {
    this.signedIn = true,
    this.passwordChange = false,
    this.consent = true,
    this.tap,
  });

  final String name;

  /// What shows that it is open.
  final Type screen;

  /// The state the app starts in.
  final bool signedIn;
  final bool passwordChange;
  final bool consent;

  /// What to tap after the start, if anything.
  final Finder Function(AppLocalizations l)? tap;
}

final screens = [
  const FrameScreen('login', LoginScreen, signedIn: false),
  const FrameScreen(
    'password after a start password',
    ChangePasswordScreen,
    passwordChange: true,
  ),
  const FrameScreen('consent', ConsentScreen, consent: false),
  const FrameScreen('modules screen', ModulesScreen),
  FrameScreen(
    'settings',
    SettingsScreen,
    tap: (l) => find.byTooltip(l.settingsTitle),
  ),
  FrameScreen(
    'health with the tab bar',
    ModuleShell,
    tap: (l) => find.text(l.moduleHealth),
  ),
];

void main() {
  for (final locale in AppLocalizations.supportedLocales) {
    final language = locale.toLanguageTag();
    for (final scale in [1.5, 2.0]) {
      group('$language, font size $scale:', () {
        for (final screen in screens) {
          testWidgets('${screen.name} does not overflow', (tester) async {
            useSmallPhone(tester, scale);
            final mock = fastMock(signedIn: screen.signedIn);
            final store = screen.signedIn
                ? signedInStore(mock, consent: screen.consent)
                : FakeSessionStore();
            if (screen.passwordChange) mock.requirePasswordChange('admin');
            await tester.pumpWidget(
              testApp(
                mock,
                store: store,
                displaySettingsStore: MemoryDisplaySettingsStore(
                  jsonEncode({'iconSize': 'normal', 'language': language}),
                ),
              ),
            );
            await tester.pumpAndSettle();
            expect(tester.takeException(), isNull);
            if (screen.tap case final tap?) {
              await tester.tap(tap(appLocalizationsFor(locale)));
              await tester.pumpAndSettle();
            }

            expect(find.byType(screen.screen), findsOneWidget);
            expect(
              Localizations.localeOf(
                tester.element(find.byType(screen.screen)),
              ),
              locale,
            );
            expect(tester.takeException(), isNull);
            await scrollToEnd(tester);
          });
        }
      });
    }
  }
}

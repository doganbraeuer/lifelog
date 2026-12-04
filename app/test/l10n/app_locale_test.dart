import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifelog/screens/settings_screen.dart';
import 'package:lifelog/settings/display_settings.dart';

import '../helpers.dart';

// Which language the whole app uses: the one chosen under „Sprache“,
// otherwise the phone's (test/flutter_test_config.dart: de-AT). No screen
// shows texts from the .arb yet, so these tests ask the Localizations.

String storedLanguage(String language) =>
    jsonEncode({'iconSize': 'normal', 'language': language});

/// The language of the app as the widgets below the MaterialApp see it.
Locale appLocale(WidgetTester tester) =>
    Localizations.localeOf(tester.element(find.byType(Scaffold).last));

DisplaySettings displayOf(WidgetTester tester) =>
    DisplaySettingsScope.maybeOf(tester.element(find.byType(Scaffold).last))!;

void main() {
  testWidgets('a German phone: German from the first frame', (tester) async {
    await tester.pumpWidget(testApp(fastMock()));
    expect(appLocale(tester), const Locale('de'));
    await tester.pumpAndSettle();
    expect(appLocale(tester), const Locale('de'));
    expect(find.text('Gesundheit'), findsOneWidget);
  });

  testWidgets('a stored language applies from the first frame, before the '
      'session is loaded', (tester) async {
    await tester.pumpWidget(
      testApp(
        fastMock(),
        displaySettingsStore: MemoryDisplaySettingsStore(storedLanguage('en')),
      ),
    );
    // The first frame: the session is still loading (a spinner).
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(appLocale(tester), const Locale('en'));
    await tester.pumpAndSettle();
    expect(appLocale(tester), const Locale('en'));
  });

  testWidgets('„Wie am Handy“: an English phone, an unsupported one, a list', (
    tester,
  ) async {
    tester.platformDispatcher.localesTestValue = const [Locale('en', 'US')];
    await tester.pumpWidget(testApp(fastMock()));
    expect(appLocale(tester), const Locale('en'));

    tester.platformDispatcher.localesTestValue = const [Locale('fr', 'FR')];
    await tester.pumpAndSettle();
    expect(appLocale(tester), const Locale('en'));

    tester.platformDispatcher.localesTestValue = const [
      Locale('fr', 'FR'),
      Locale('de', 'AT'),
    ];
    await tester.pumpAndSettle();
    expect(appLocale(tester), const Locale('de'));
  });

  testWidgets('a stored tag of a removed language: the phone', (tester) async {
    await tester.pumpWidget(
      testApp(
        fastMock(),
        displaySettingsStore: MemoryDisplaySettingsStore(storedLanguage('xx')),
      ),
    );
    expect(appLocale(tester), const Locale('de'));
  });

  testWidgets('a change applies at once, the open page stays open; back to '
      '„Wie am Handy“ gives the phone again', (tester) async {
    final store = MemoryDisplaySettingsStore();
    await tester.pumpWidget(testApp(fastMock(), displaySettingsStore: store));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Einstellungen'));
    await tester.pumpAndSettle();
    expect(find.byType(SettingsScreen), findsOneWidget);

    await displayOf(tester).setLanguage('en');
    await tester.pumpAndSettle();
    expect(appLocale(tester), const Locale('en'));
    expect(find.byType(SettingsScreen), findsOneWidget);
    expect(jsonDecode(store.json!)['language'], 'en');

    await displayOf(tester).setLanguage(null);
    await tester.pumpAndSettle();
    expect(appLocale(tester), const Locale('de'));
    expect(find.byType(SettingsScreen), findsOneWidget);
  });

  testWidgets('started with English, then „Wie am Handy“ on a German phone: '
      'German', (tester) async {
    await tester.pumpWidget(
      testApp(
        fastMock(),
        displaySettingsStore: MemoryDisplaySettingsStore(storedLanguage('en')),
      ),
    );
    await tester.pumpAndSettle();
    expect(appLocale(tester), const Locale('en'));

    await displayOf(tester).setLanguage(null);
    await tester.pumpAndSettle();
    expect(appLocale(tester), const Locale('de'));
  });

  testWidgets('a new start with the same store keeps the language', (
    tester,
  ) async {
    final store = MemoryDisplaySettingsStore();
    await tester.pumpWidget(testApp(fastMock(), displaySettingsStore: store));
    await tester.pumpAndSettle();
    await displayOf(tester).setLanguage('en');
    await tester.pumpAndSettle();

    // A new app: a new State, display settings read from the store again.
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(testApp(fastMock(), displaySettingsStore: store));
    expect(appLocale(tester), const Locale('en'));
  });
}

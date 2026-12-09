// „Sprache“ under „Einstellungen“: „Wie am Handy“ and every shipped language
// in its own name. The other texts of the screen: settings_test (German) and
// frame_language_test (English).
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifelog/screens/login_screen.dart';
import 'package:lifelog/screens/settings_screen.dart';

import '../helpers.dart';

/// Starts the app (logged in) with [store] and opens „Einstellungen“;
/// [tooltip] is the name of its button in the language the app starts in.
Future<void> openSettings(
  WidgetTester tester,
  MemoryDisplaySettingsStore store, {
  String tooltip = 'Einstellungen',
}) async {
  useLargeScreen(tester);
  await tester.pumpWidget(testApp(fastMock(), displaySettingsStore: store));
  await tester.pumpAndSettle();
  await tester.tap(find.byTooltip(tooltip));
  await tester.pumpAndSettle();
}

Future<void> choose(WidgetTester tester, String key) async {
  await tester.ensureVisible(find.byKey(ValueKey(key)));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(ValueKey(key)));
  await tester.pumpAndSettle();
}

/// The value marked in the language list.
String? chosenValue(WidgetTester tester) => tester
    .widget<RadioGroup<String>>(find.byType(RadioGroup<String>))
    .groupValue;

/// The titles of the language list, top to bottom.
List<String> languageTitles(WidgetTester tester) => [
  for (final tile in tester.widgetList<RadioListTile<String>>(
    find.byType(RadioListTile<String>),
  ))
    (tile.title! as Text).data!,
];

Locale appLocale(WidgetTester tester) =>
    Localizations.localeOf(tester.element(find.byType(Scaffold).last));

void main() {
  testWidgets('a German phone: „Sprache“, „Wie am Handy (Deutsch)“ chosen, '
      'Deutsch, English (Entwurf)', (tester) async {
    await openSettings(tester, MemoryDisplaySettingsStore());

    expect(find.text('Sprache'), findsOneWidget);
    expect(
      find.text(
        'Für alle Texte der App. Deine Dokumente werden nie übersetzt.',
      ),
      findsOneWidget,
    );
    expect(languageTitles(tester), [
      'Wie am Handy (Deutsch)',
      'Deutsch',
      'English (Entwurf)',
    ]);
    expect(chosenValue(tester), 'system');
    expect(find.byKey(const ValueKey('language-system')), findsOneWidget);
    expect(find.byKey(const ValueKey('language-de')), findsOneWidget);
    expect(find.byKey(const ValueKey('language-en')), findsOneWidget);
    // Below „Symbolgröße“; the rest of the screen stays as it was.
    expect(
      tester.getTopLeft(find.text('Sprache')).dy,
      greaterThan(tester.getTopLeft(find.text('Symbolgröße')).dy),
    );
    expect(find.text('Abmelden'), findsOneWidget);
  });

  testWidgets('English: applies at once and is stored; the page stays open', (
    tester,
  ) async {
    final store = MemoryDisplaySettingsStore();
    await openSettings(tester, store);

    await choose(tester, 'language-en');

    expect(find.byType(SettingsScreen), findsOneWidget);
    expect(find.text('Language'), findsOneWidget);
    expect(
      find.text(
        'For all texts in the app. Your documents are never translated.',
      ),
      findsOneWidget,
    );
    expect(languageTitles(tester), [
      'Same as phone (Deutsch)',
      'Deutsch',
      'English (draft)',
    ]);
    expect(chosenValue(tester), 'en');
    expect(jsonDecode(store.json!)['language'], 'en');
    // The rest of the screen too.
    expect(find.text('Settings'), findsOneWidget);
    expect(find.text('Icon size'), findsOneWidget);
    expect(find.text('Symbolgröße'), findsNothing);
  });

  testWidgets('kept after logout, and a new start is English from the first '
      'frame', (tester) async {
    final store = MemoryDisplaySettingsStore();
    await openSettings(tester, store);
    await choose(tester, 'language-en');

    await tester.tap(find.text('Log out'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Log out'));
    await tester.pumpAndSettle();
    expect(find.byType(LoginScreen), findsOneWidget);
    expect(appLocale(tester), const Locale('en'));
    expect(jsonDecode(store.json!)['language'], 'en');

    // A new start of the app with the same file.
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(testApp(fastMock(), displaySettingsStore: store));
    expect(appLocale(tester), const Locale('en'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    expect(find.text('Language'), findsOneWidget);
    expect(chosenValue(tester), 'en');
  });

  testWidgets('„Wie am Handy“ on an English phone: English, „Same as phone '
      '(English)“', (tester) async {
    tester.platformDispatcher.localesTestValue = const [Locale('en', 'US')];
    addTearDown(tester.platformDispatcher.clearLocalesTestValue);
    await openSettings(
      tester,
      MemoryDisplaySettingsStore(),
      tooltip: 'Settings',
    );

    expect(find.text('Language'), findsOneWidget);
    expect(languageTitles(tester), [
      'Same as phone (English)',
      'Deutsch',
      'English (draft)',
    ]);
    expect(chosenValue(tester), 'system');
  });

  testWidgets('German chosen on an English phone: „Wie am Handy (English)“', (
    tester,
  ) async {
    tester.platformDispatcher.localesTestValue = const [Locale('en', 'US')];
    addTearDown(tester.platformDispatcher.clearLocalesTestValue);
    final store = MemoryDisplaySettingsStore();
    await openSettings(tester, store, tooltip: 'Settings');

    await choose(tester, 'language-de');

    expect(find.text('Sprache'), findsOneWidget);
    expect(languageTitles(tester), [
      'Wie am Handy (English)',
      'Deutsch',
      'English (Entwurf)',
    ]);
    expect(jsonDecode(store.json!)['language'], 'de');
  });

  testWidgets('back to „Wie am Handy“: German again, no language in the file', (
    tester,
  ) async {
    final store = MemoryDisplaySettingsStore(
      jsonEncode({'iconSize': 'normal', 'language': 'en'}),
    );
    await openSettings(tester, store, tooltip: 'Settings');
    expect(find.text('Language'), findsOneWidget);

    await choose(tester, 'language-system');

    expect(find.text('Sprache'), findsOneWidget);
    expect(chosenValue(tester), 'system');
    expect(jsonDecode(store.json!), {'iconSize': 'normal'});
  });

  testWidgets('a stored language the app no longer ships: „Wie am Handy“ is '
      'marked', (tester) async {
    await openSettings(
      tester,
      MemoryDisplaySettingsStore(
        jsonEncode({'iconSize': 'normal', 'language': 'xx'}),
      ),
    );
    expect(find.text('Sprache'), findsOneWidget);
    expect(chosenValue(tester), 'system');
  });
}

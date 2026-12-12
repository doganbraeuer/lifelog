// Settings with the large icon on the „Bereiche“ screen.
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifelog/api/mock_api_client.dart';
import 'package:lifelog/screens/settings_screen.dart';

import '../helpers.dart';

Future<FakeSessionStore> openSettings(
  WidgetTester tester,
  MockApiClient mock, {
  FakeLocalData? localData,
  MemoryQueueStorage? queueStorage,
}) async {
  // Tall enough for every entry, also „Symbolgröße“ and „Abmelden“.
  useLargeScreen(tester);
  final store = signedInStore(mock);
  await tester.pumpWidget(
    testApp(
      mock,
      store: store,
      localData: localData,
      queueStorage: queueStorage,
    ),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.byTooltip('Einstellungen'));
  await tester.pumpAndSettle();
  return store;
}

void main() {
  group('isValidDisplayName', () {
    test('1 to 50 characters after trimming', () {
      expect(isValidDisplayName(''), isFalse);
      expect(isValidDisplayName('   '), isFalse);
      expect(isValidDisplayName(' E '), isTrue);
      expect(isValidDisplayName('x' * 50), isTrue);
      expect(isValidDisplayName('  ${'x' * 50}  '), isTrue);
      expect(isValidDisplayName('x' * 51), isFalse);
    });

    test('an emoji counts as one character', () {
      expect(isValidDisplayName('😀' * 50), isTrue);
      expect(isValidDisplayName('😀' * 51), isFalse);
    });

    test('no control characters inside', () {
      expect(isValidDisplayName('Erika\tMuster'), isFalse);
      expect(isValidDisplayName('Erika\nMuster'), isFalse);
      expect(isValidDisplayName('Erika Muster\n'), isTrue);
    });
  });

  testWidgets('large, visible settings icon on the „Bereiche“ screen', (
    tester,
  ) async {
    await tester.pumpWidget(testApp(fastMock()));
    await tester.pumpAndSettle();

    final button = find.byTooltip('Einstellungen');
    expect(button, findsOneWidget);
    final icon = find.descendant(of: button, matching: find.byType(Icon));
    // Normal icons are 24 px; this one is clearly larger.
    expect(tester.getSize(icon).width, greaterThanOrEqualTo(32));
    expect(tester.getSize(button).width, greaterThanOrEqualTo(48));
  });

  testWidgets('shows who is logged in and every entry', (tester) async {
    await openSettings(tester, fastMock());

    expect(find.text('Angemeldet als admin (admin)'), findsOneWidget);
    for (final title in [
      'Anzeigename ändern',
      'Passwort ändern',
      'Hinweis zum Datenschutz',
      'Symbolgröße',
      'Abmelden',
    ]) {
      expect(find.text(title), findsOneWidget, reason: title);
    }
  });

  testWidgets('change the display name', (tester) async {
    final mock = fastMock();
    await openSettings(tester, mock);

    await tester.tap(find.text('Anzeigename ändern'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '   ');
    await tester.tap(find.widgetWithText(FilledButton, 'Speichern'));
    await tester.pump();
    expect(
      find.text('Der Anzeigename muss 1 bis 50 Zeichen lang sein.'),
      findsOne,
    );

    await tester.enterText(find.byType(TextField), '  Erika ');
    await tester.tap(find.widgetWithText(FilledButton, 'Speichern'));
    await tester.pumpAndSettle();

    expect(find.text('Angemeldet als Erika (admin)'), findsOneWidget);
    expect(find.text('Anzeigename geändert.'), findsOneWidget);
    expect(mock.userForTest('admin').displayName, 'Erika');
  });

  testWidgets('change the password from the settings', (tester) async {
    final mock = fastMock();
    await openSettings(tester, mock);

    await tester.tap(find.text('Passwort ändern'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, 'Bisheriges Passwort'),
      MockApiClient.mockAdminPassword,
    );
    await tester.enterText(
      find.widgetWithText(TextField, 'Neues Passwort'),
      'Sonnenblume am Berg',
    );
    await tester.enterText(
      find.widgetWithText(TextField, 'Neues Passwort wiederholen'),
      'Sonnenblume am Berg',
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Passwort speichern'));
    await tester.pumpAndSettle();

    expect(
      find.text('Passwort geändert. Andere Geräte wurden abgemeldet.'),
      findsOneWidget,
    );
    // Back in the settings, still logged in.
    expect(find.byType(SettingsScreen), findsOneWidget);
    expect(find.text('Angemeldet als admin (admin)'), findsOneWidget);
  });

  testWidgets('privacy notice opens read-only', (tester) async {
    await openSettings(tester, fastMock());
    await tester.tap(find.text('Hinweis zum Datenschutz'));
    await tester.pumpAndSettle();

    expect(find.text('Bevor du startest'), findsOneWidget);
    expect(find.text('Zustimmen'), findsNothing);
    expect(find.text('Nicht jetzt'), findsNothing);
  });

  testWidgets('privacy notice shows the text of version 2026-12-12', (
    tester,
  ) async {
    await openSettings(tester, fastMock());
    await tester.tap(find.text('Hinweis zum Datenschutz'));
    await tester.pumpAndSettle();

    for (final part in [
      'beim Anbieter netcup in Deutschland',
      'Die Originaldateien (Fotos, PDFs) speichern wir dort verschlüsselt',
      'in einer Datenbank bei MongoDB Atlas in Frankfurt',
      'bei Sprachnotizen auch die Tonaufnahme selbst',
      'die Aufnahme speichern wir nicht',
      'zusätzlich mit Claude von Anthropic aus',
      'ist Google Gemini überlastet, liest Claude ein Dokument stattdessen',
      'Sie gehen nicht an Google Gemini',
      'der Name einer Routine in der Mitteilung',
      'Deine Dokumente und Routinen sind nur für dich sichtbar',
      'sichern wir die Datenbank und die Originaldateien jede Nacht',
      'spätestens nach 14 Tagen auch aus den Sicherungen',
    ]) {
      expect(find.textContaining(part), findsOneWidget, reason: part);
    }
    await tester.scrollUntilVisible(find.text('Version 2026-12-12'), 200);
  });

  testWidgets('logout: token and local data deleted, back at the login', (
    tester,
  ) async {
    final localData = FakeLocalData();
    final store = await openSettings(tester, fastMock(), localData: localData);

    await tester.tap(find.text('Abmelden'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Abmelden'));
    await tester.pumpAndSettle();

    expect(store.session, isNull);
    expect(localData.clears, 1);
    expect(usernameField(), findsOneWidget);
    // Every page is closed, no way back.
    expect(find.byType(SettingsScreen), findsNothing);
    expect(find.byTooltip('Zurück'), findsNothing);
  });

  testWidgets('logout: the upload queue and its copies are deleted', (
    tester,
  ) async {
    final queueStorage = MemoryQueueStorage()
      ..files['waiting'] = Uint8List.fromList([1, 2, 3]);
    await openSettings(tester, fastMock(), queueStorage: queueStorage);
    expect(queueStorage.clears, 0);

    await tester.tap(find.text('Abmelden'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Abmelden'));
    await tester.pumpAndSettle();

    expect(queueStorage.clears, 1);
    expect(queueStorage.files, isEmpty);
  });

  testWidgets('logout can be cancelled', (tester) async {
    final store = await openSettings(tester, fastMock());

    await tester.tap(find.text('Abmelden'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'Abbrechen'));
    await tester.pumpAndSettle();

    expect(store.session, isNotNull);
    expect(find.byType(SettingsScreen), findsOneWidget);
  });
}

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifelog/api/api_client.dart' show maxTextLength;
import 'package:lifelog/api/api_exception.dart';
import 'package:lifelog/api/mock/mock_data.dart' show sampleCount;
import 'package:lifelog/api/mock_api_client.dart';
import 'package:lifelog/model/entry.dart';
import 'package:lifelog/screens/entry_screen.dart';
import 'package:lifelog/screens/original_file_screen.dart';
import 'package:lifelog/screens/timeline_screen.dart';

import '../helpers.dart';

const text =
    'Hausarztpraxis Beispiel\n'
    'Überweisung vom 21.10.2026\n'
    'zur Physiotherapie';

Finder textField() => find.widgetWithText(TextField, 'Dokumentinhalt');
Finder importButton() => find.widgetWithText(FilledButton, 'Importieren');

/// Starts the app, opens the upload page and the text field.
Future<void> openTextField(WidgetTester tester, MockApiClient mock) async {
  useLargeScreen(tester);
  await tester.pumpWidget(testApp(mock));
  await tester.pumpAndSettle();
  await openHealth(tester);
  await tester.tap(
    find.descendant(
      of: find.byType(NavigationBar),
      matching: find.text('Upload'),
    ),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.text('Text eingeben'));
  await tester.pumpAndSettle();
}

FilledButton button(WidgetTester tester, Finder finder) =>
    tester.widget<FilledButton>(finder);

/// The text does not reach the server in time.
class _SlowConnectionMock extends MockApiClient {
  _SlowConnectionMock() : super(delay: Duration.zero);

  @override
  Future<Entry> importText(String text, {required String module}) async =>
      throw const ApiException(
        httpStatus: 503,
        code: ErrorCode.uploadTimeout,
        message:
            'Die Übertragung hat zu lange gedauert. Bitte noch einmal '
            'versuchen.',
      );
}

void main() {
  testWidgets('import is only possible with text', (tester) async {
    await openTextField(tester, fastMock());

    expect(textField(), findsOneWidget);
    expect(button(tester, importButton()).onPressed, isNull);

    await tester.enterText(textField(), '   \n ');
    await tester.pump();
    expect(button(tester, importButton()).onPressed, isNull);

    await tester.enterText(textField(), text);
    await tester.pump();
    expect(button(tester, importButton()).onPressed, isNotNull);
  });

  testWidgets('the counter shows only from 90 % of the limit on', (
    tester,
  ) async {
    await openTextField(tester, fastMock());
    // Any counter text ends with the limit.
    final counter = find.textContaining(RegExp(r'100\.?000$'));
    expect(counter, findsNothing, reason: 'empty field');

    // Short lines, so laying out the long text stays fast.
    String lines(int length) =>
        ('abcdefghi\n' * (length ~/ 10 + 1)).substring(0, length);

    await tester.enterText(textField(), text);
    await tester.pump();
    expect(counter, findsNothing, reason: 'short text');

    await tester.enterText(textField(), lines(89999));
    await tester.pump();
    expect(counter, findsNothing, reason: 'just below 90 %');

    await tester.enterText(textField(), lines(90000));
    await tester.pump();
    expect(find.text('90.000 / 100.000'), findsOneWidget);

    await tester.enterText(textField(), lines(95000));
    await tester.pump();
    expect(find.text('95.000 / 100.000'), findsOneWidget);
  });

  for (final extra in ['', 'x']) {
    final length = maxTextLength + extra.length;
    testWidgets('text import counts code points in a paste of $length', (
      tester,
    ) async {
      await openTextField(tester, fastMock());
      // Keep lines short. The final accent and skin tone each count too.
      const end = 'e\u0301👍🏽';
      final prefix = ('abcdefghi\n' * (maxTextLength ~/ 10 + 1)).substring(
        0,
        maxTextLength - end.runes.length,
      );
      await tester.enterText(textField(), '$prefix$end$extra');
      await tester.pump();

      final value = tester.widget<TextField>(textField()).controller!.text;
      expect(value.runes.length, maxTextLength);
      expect(value.endsWith(end), isTrue);
      final counter = find.textContaining(RegExp(r'^[\d.]+ / 100\.000$'));
      expect(tester.widget<Text>(counter).data, '100.000 / 100.000');
    });
  }

  testWidgets('an overlong transcript stays editable but cannot be sent', (
    tester,
  ) async {
    await openTextField(tester, fastMock());
    // Dictation updates the controller directly, bypassing input formatters.
    final controller = tester.widget<TextField>(textField()).controller!;
    final long = 'abcdefghi\n' * (maxTextLength ~/ 10) + 'ab';
    controller.text = long;
    await tester.pump();
    expect(controller.text.length, maxTextLength + 2);
    expect(button(tester, importButton()).onPressed, isNull);
    expect(find.text(de.errorTextTooLong), findsOne);

    await tester.enterText(textField(), long.substring(1));
    await tester.pump();
    expect(controller.text.length, maxTextLength + 1);
    expect(controller.text.endsWith('ab'), isTrue);
    await tester.enterText(textField(), long.substring(2));
    await tester.pump();
    expect(button(tester, importButton()).onPressed, isNotNull);
    expect(find.text(de.errorTextTooLong), findsNothing);
  });

  testWidgets('importing text: the entry opens, the original file is the '
      'text', (tester) async {
    final mock = fastMock();
    await openTextField(tester, mock);
    await tester.enterText(textField(), text);
    await tester.pump();
    await tester.tap(importButton());
    await tester.pumpAndSettle();

    expect(find.byType(EntryScreen), findsOneWidget);
    // Opens for review: „Speichern“ / „Verwerfen“ (no message yet).
    expect(find.byKey(const Key('reviewSave')), findsOneWidget);
    expect(find.byKey(const Key('reviewDiscard')), findsOneWidget);
    expect(find.text('Hausarztpraxis Beispiel'), findsOneWidget); // issuer
    expect(find.text('21.10.2026'), findsOneWidget);
    expect(find.textContaining('· Text'), findsOneWidget);
    expect(
      await mock.listEntries(module: 'health'),
      hasLength(sampleCount + 1),
    );

    await tester.tap(find.text('Originaldatei öffnen'));
    await tester.pumpAndSettle();
    expect(find.byType(OriginalFileScreen), findsOneWidget);
    expect(find.textContaining('zur Physiotherapie'), findsWidgets);

    // Back to the timeline; the new entry is there.
    await tapBack(tester);
    await tapBack(tester);
    expect(find.byType(TimelineScreen), findsOneWidget);
    expect(find.text('Hausarztpraxis Beispiel'), findsOneWidget);
  });

  testWidgets('loading indicator, text field locked', (tester) async {
    final mock = MockApiClient(
      delay: Duration.zero,
      uploadDelay: const Duration(seconds: 2),
    );
    await openTextField(tester, mock);
    await tester.enterText(textField(), text);
    await tester.pump();
    await tester.tap(importButton());
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.textContaining('bis zu einer Minute'), findsOneWidget);
    expect(tester.widget<TextField>(textField()).enabled, isFalse);

    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(find.byType(EntryScreen), findsOneWidget);
  });

  testWidgets('cancel closes the field and discards the text', (tester) async {
    await openTextField(tester, fastMock());
    await tester.enterText(textField(), text);
    await tester.tap(find.text('Abbrechen'));
    await tester.pumpAndSettle();

    expect(textField(), findsNothing);
    expect(find.text('Foto aufnehmen'), findsOneWidget);

    await tester.tap(find.text('Text eingeben'));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(textField()).controller!.text, isEmpty);
  });

  testWidgets('duplicate: message, jump possible, text stays', (tester) async {
    final mock = fastMock();
    final preloaded = await mock.importText(text, module: 'health');
    await openTextField(tester, mock);
    await tester.enterText(textField(), text);
    await tester.pump();
    await tester.tap(importButton());
    await tester.pumpAndSettle();

    expect(find.text('Diesen Text hast du schon importiert.'), findsOneWidget);
    expect(tester.widget<TextField>(textField()).controller!.text, text);
    // No point in retrying: the button is still called „Importieren“.
    expect(importButton(), findsOneWidget);

    await tester.tap(find.text('Vorhandenen Eintrag öffnen'));
    await tester.pumpAndSettle();
    expect(find.byType(EntryScreen), findsOneWidget);
    expect(findFileName(preloaded.file.fileName), findsWidgets);
  });

  testWidgets('phone size, keyboard open, long text: buttons reachable', (
    tester,
  ) async {
    final mock = fastMock();
    await tester.pumpWidget(testApp(mock));
    await tester.pumpAndSettle();
    await openHealth(tester);

    // Like the OnePlus 8T: 1080 × 2400 px at factor 3, i.e. 360 × 800.
    // Gboard is 897 px high there (measured by screenshot), i.e. 299.
    // Only switch after „Bereiche“: the tiles there overflow in the test
    // font at 360 px width (a separate topic).
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpAndSettle();

    await tester.tap(
      find.descendant(
        of: find.byType(NavigationBar),
        matching: find.text('Upload'),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Text eingeben'));
    await tester.pumpAndSettle();

    // Tap the field, the keyboard opens, a long text is entered.
    await tester.tap(textField());
    tester.view.viewInsets = const FakeViewPadding(bottom: 897);
    await tester.enterText(
      textField(),
      [for (var i = 1; i <= 20; i++) 'Zeile $i Laborwert Beispiel'].join('\n'),
    );
    await tester.pumpAndSettle();

    // Only the area between the app bar and the keyboard is visible.
    final top = tester.getRect(find.widgetWithText(AppBar, 'Hochladen')).bottom;
    const bottom = (2400 - 897) / 3;
    for (final button in [importButton(), find.text('Abbrechen')]) {
      final rect = tester.getRect(button);
      expect(rect.top, greaterThanOrEqualTo(top), reason: '$button top');
      expect(rect.bottom, lessThanOrEqualTo(bottom), reason: '$button bottom');
    }

    // And the button does what it should.
    await tester.tap(importButton());
    await tester.pumpAndSettle();
    expect(find.byType(EntryScreen), findsOneWidget);
  });

  testWidgets('sending took too long (UPLOAD_TIMEOUT): „Erneut versuchen“, '
      'text stays', (tester) async {
    await openTextField(tester, _SlowConnectionMock());
    await tester.enterText(textField(), 'Notiz vom Arzt');
    await tester.pump();
    await tester.tap(importButton());
    await tester.pumpAndSettle();

    expect(
      find.text(
        'Die Übertragung hat zu lange gedauert. Bitte noch einmal versuchen.',
      ),
      findsOneWidget,
    );
    expect(
      find.widgetWithText(FilledButton, 'Erneut versuchen'),
      findsOneWidget,
    );
    expect(
      tester.widget<TextField>(textField()).controller!.text,
      'Notiz vom Arzt',
    );
  });

  testWidgets('retryable error: „Erneut versuchen“, text stays', (
    tester,
  ) async {
    await openTextField(tester, fastMock());
    await tester.enterText(textField(), 'Test modelerror');
    await tester.pump();
    await tester.tap(importButton());
    await tester.pumpAndSettle();

    expect(find.textContaining('nicht erreichbar'), findsOneWidget);
    expect(
      find.widgetWithText(FilledButton, 'Erneut versuchen'),
      findsOneWidget,
    );
    expect(
      tester.widget<TextField>(textField()).controller!.text,
      'Test modelerror',
    );
  });
}

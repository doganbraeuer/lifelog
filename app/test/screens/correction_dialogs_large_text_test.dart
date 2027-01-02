// The correction dialogs on a phone of 360 x 640 dp with large text, in
// every language: nothing overflows, also with the keyboard open, and every
// button can be reached. Once with the wide font of the tests, which stands
// for long words, and once with Android's font.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifelog/l10n/app_language.dart';
import 'package:lifelog/l10n/app_localizations.dart';
import 'package:lifelog/model/entry.dart';
import 'package:lifelog/model/plain_date.dart';
import 'package:lifelog/screens/correction_dialogs.dart';

import '../helpers.dart';
import 'routine_overflow_test.dart' show loadRoboto;

const _keyboard = 260.0;

Correction _correction(String field, String recognized) => Correction(
  field: field,
  recognized: recognized,
  corrected: 'Test',
  correctedAt: DateTime.utc(2026, 11, 3),
);

void main() {
  group('wide font', _dialogs);

  group('font of Android', () {
    setUpAll(loadRoboto);
    _dialogs();
  });
}

void _dialogs() {
  for (final locale in AppLocalizations.supportedLocales) {
    final l = appLocalizationsFor(locale);

    Future<void> open(
      WidgetTester tester,
      void Function(BuildContext context) show,
    ) async {
      tester.view
        ..physicalSize = const Size(360, 640)
        ..devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpWidget(
        localizedApp(
          Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => show(context),
                child: const Text('open'),
              ),
            ),
          ),
          locale: locale,
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
    }

    /// The keyboard opens for the last field; both buttons stay above it.
    Future<void> typeAndSave(WidgetTester tester) async {
      tester.view.viewInsets = const FakeViewPadding(bottom: _keyboard);
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byType(TextField).last);
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).last, 'neu');
      for (final button in [l.commonCancel, l.commonSave]) {
        final bottom = tester.getBottomLeft(find.text(button)).dy;
        expect(bottom, lessThan(640 - _keyboard), reason: button);
      }
      await tester.tap(find.text(l.commonSave));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
    }

    testWidgets('${l.localeName}: issuer', (tester) async {
      await open(
        tester,
        (context) => showIssuerDialog(
          context,
          current: 'Test',
          correction: _correction('issuer', 'Labor Beispiel Mitte'),
        ),
      );
      await typeAndSave(tester);
    });

    testWidgets('${l.localeName}: value and unit', (tester) async {
      await open(
        tester,
        (context) => showFactDialog(
          context,
          fact: const Fact(
            id: 'f1',
            name: 'Erythrozytensedimentationsrate',
            value: '12',
            unit: 'mm',
          ),
          valueCorrection: _correction('facts.f1.value', '21'),
          unitCorrection: _correction('facts.f1.unit', 'mm/h'),
        ),
      );
      await typeAndSave(tester);
    });

    testWidgets('${l.localeName}: document date', (tester) async {
      await open(
        tester,
        (context) => showDocumentDateDialog(
          context,
          current: PlainDate(2026, 3, 1),
          correction: _correction('documentDate', '2026-03-09'),
        ),
      );
      final restore = find.byIcon(Icons.undo);
      await tester.ensureVisible(restore);
      await tester.pumpAndSettle();
      await tester.tap(restore);
      await tester.pumpAndSettle();
      expect(find.byType(BottomSheet), findsNothing);
    });
  }
}

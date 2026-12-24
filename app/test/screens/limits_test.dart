// Daily limit (429 LIMIT_REACHED) and an overloaded model (503): the
// error displays show the server's message (docs/API.md section 1
// "Daily limits").
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers.dart';

const limitMessage = 'Du hast dein Tageslimit erreicht. Morgen geht es weiter.';

Future<void> goTo(
  WidgetTester tester,
  String page, {
  FakeFileChooser? chooser,
  FakeVoiceRecorder? recorder,
}) async {
  useLargeScreen(tester);
  await tester.pumpWidget(
    testApp(fastMock(), chooser: chooser, recorder: recorder),
  );
  await tester.pumpAndSettle();
  await openHealth(tester);
  await tester.tap(
    find.descendant(of: find.byType(NavigationBar), matching: find.text(page)),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('upload: the limit pauses the queue with „Erneut versuchen“', (
    tester,
  ) async {
    final chooser = FakeFileChooser()
      ..pdfs = [testPdf('limitreached.pdf'), testPdf('b.pdf')];
    await goTo(tester, 'Upload', chooser: chooser);
    await uploadPdfs(tester, 2);

    final card = find.byKey(const Key('queueCard'));
    expect(
      find.descendant(of: card, matching: find.text(limitMessage)),
      findsOneWidget,
    );
    // The rest waits; „Erneut versuchen“ sends it once the limit is over.
    expect(find.text('0 von 2 gesendet'), findsOneWidget);
    expect(
      find.descendant(of: card, matching: find.text('Erneut versuchen')),
      findsOneWidget,
    );
  });

  testWidgets('upload: a 503 of the model comes later, on the entry', (
    tester,
  ) async {
    // In the background the server accepts the file; reading it fails
    // later and shows up in the timeline (failed), not here.
    final chooser = FakeFileChooser()..pdfs = [testPdf('modelerror.pdf')];
    await goTo(tester, 'Upload', chooser: chooser);
    await uploadPdfs(tester, 1);

    expect(find.textContaining('1 Datei gesendet.'), findsOneWidget);
    expect(find.text('Erneut versuchen'), findsNothing);
  });

  testWidgets('question: the limit message', (tester) async {
    await goTo(tester, 'Fragen');
    await tester.enterText(find.byType(TextField), 'Wert limitreached?');
    await tester.pump();
    await tester.tap(find.byTooltip('Frage senden'));
    await tester.pumpAndSettle();

    expect(find.text(limitMessage), findsOneWidget);
  });

  testWidgets('voice note: the limit message, the recording waits', (
    tester,
  ) async {
    final recorder = FakeVoiceRecorder()..fileName = 'limitreached.m4a';
    await goTo(tester, 'Upload', recorder: recorder);
    await tester.tap(find.text('Text eingeben'));
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithIcon(IconButton, Icons.mic_none));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(find.widgetWithText(FilledButton, 'Stopp'));
    await tester.pumpAndSettle();

    expect(find.text(limitMessage), findsOneWidget);
    expect(recorder.hasFile, isTrue);
    expect(find.text('Erneut versuchen'), findsOneWidget);
  });
}

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifelog/api/mock_api_client.dart';
import 'package:lifelog/l10n/app_language.dart';
import 'package:lifelog/l10n/app_localizations.dart';
import 'package:lifelog/model/answer.dart';
import 'package:lifelog/screens/original_location_screen.dart';
import 'package:lifelog/screens/question_screen.dart' show maxQuestionLength;

import '../helpers.dart';
import 'frame_overflow_test.dart' show useSmallPhone;
import 'routine_overflow_test.dart' show loadRoboto;
import 'upload_overflow_test.dart' show showTab;

const hit = 'Welchen Hämoglobinwert hatte ich im Oktober?';

/// The full text of an expanded source card.
Finder sourceText() => find.byType(TextLocationView);

/// Matches a line in the lab report and in the doctor's letter, so the mock
/// answers with two sources.
const twoSources = 'Welcher Patient ist Max Mustermann?';

/// Starts the app and switches to the „Fragen“ page.
Future<void> goToQuestions(WidgetTester tester, MockApiClient mock) async {
  useLargeScreen(tester);
  await tester.pumpWidget(testApp(mock));
  await tester.pumpAndSettle();
  await openHealth(tester);
  await tester.tap(
    find.descendant(
      of: find.byType(NavigationBar),
      matching: find.text('Fragen'),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> askQuestion(WidgetTester tester, String question) async {
  await tester.enterText(find.byType(TextField), question);
  await tester.pump();
  await tester.tap(find.byTooltip('Frage senden'));
  await tester.pumpAndSettle();
}

IconButton sendButton(WidgetTester tester) => tester.widget<IconButton>(
  find.ancestor(of: find.byIcon(Icons.send), matching: find.byType(IconButton)),
);

void main() {
  testWidgets('sending is only possible with text', (tester) async {
    await goToQuestions(tester, fastMock());

    expect(find.text('0/500'), findsOneWidget);
    expect(sendButton(tester).onPressed, isNull);

    await tester.enterText(find.byType(TextField), '   ');
    await tester.pump();
    expect(sendButton(tester).onPressed, isNull);

    await tester.enterText(find.byType(TextField), 'Hämoglobin');
    await tester.pump();
    expect(sendButton(tester).onPressed, isNotNull);
  });

  testWidgets('more than 500 characters cannot be entered', (tester) async {
    await goToQuestions(tester, fastMock());

    await tester.enterText(find.byType(TextField), 'a' * 600);
    await tester.pump();

    expect(find.text('500/500'), findsOneWidget);
  });

  for (final extra in ['', 'x']) {
    final length = maxQuestionLength + extra.length;
    testWidgets('question counts code points in a paste of $length', (
      tester,
    ) async {
      await goToQuestions(tester, fastMock());
      // Two visible characters, four code points and six UTF-16 units.
      const end = 'e\u0301👍🏽';
      final prefix = 'a' * (maxQuestionLength - end.runes.length);
      final field = find.byType(TextField);
      await tester.enterText(field, '$prefix$end$extra');
      await tester.pump();

      final value = tester.widget<TextField>(field).controller!.text;
      expect(value.runes.length, maxQuestionLength);
      expect(value, '$prefix$end');
      final counter = find.textContaining(RegExp(r'^\d+/\d+$'));
      expect(
        tester.widget<Text>(counter).data,
        '$maxQuestionLength/$maxQuestionLength',
      );
    });
  }

  testWidgets('a question over the limit after composing says why it cannot '
      'be sent', (tester) async {
    final mock = fastMock();
    await goToQuestions(tester, mock);
    final field = find.byType(TextField);
    await tester.enterText(field, 'a' * maxQuestionLength);
    await tester.pump();
    expect(find.text(de.errorQuestionTooLong), findsNothing);

    // The keyboard is still composing the last word: nothing is cut yet.
    const text = maxQuestionLength + 3;
    tester.testTextInput.updateEditingValue(
      TextEditingValue(
        text: 'a' * text,
        selection: const TextSelection.collapsed(offset: text),
        composing: const TextRange(start: maxQuestionLength, end: text),
      ),
    );
    await tester.pump();
    expect(find.text('$text/$maxQuestionLength'), findsOneWidget);
    expect(sendButton(tester).onPressed, isNull);
    expect(find.text(de.errorQuestionTooLong), findsOneWidget);

    // „Senden“ on the keyboard: still not sent, and the reason stays.
    await tester.testTextInput.receiveAction(TextInputAction.send);
    await tester.pumpAndSettle();
    expect(find.text(de.questionIntro), findsOneWidget, reason: 'not asked');
    expect(find.text(de.errorQuestionTooLong), findsOneWidget);

    await tester.enterText(field, 'Hämoglobin');
    await tester.pump();
    expect(find.text(de.errorQuestionTooLong), findsNothing);
    expect(sendButton(tester).onPressed, isNotNull);
  });

  testWidgets('the question counter ignores surrounding whitespace', (
    tester,
  ) async {
    await goToQuestions(tester, fastMock());
    final field = find.byType(TextField);
    final question = 'a' * maxQuestionLength;
    await tester.enterText(field, '  $question  ');
    await tester.pump();
    expect(tester.widget<TextField>(field).controller!.text.trim(), question);
    expect(find.text('$maxQuestionLength/$maxQuestionLength'), findsOne);
  });

  testWidgets('answer with a collapsed source, tapping opens the entry', (
    tester,
  ) async {
    await goToQuestions(tester, fastMock());
    await askQuestion(tester, hit);

    expect(find.text('„$hit“'), findsOneWidget);
    // The reference stays in the text (the screen reader label is not).
    expect(
      find.byWidgetPredicate(
        (w) =>
            w is Text &&
            (w.textSpan?.toPlainText(includeSemanticsLabels: false) ?? '')
                .contains('[1]'),
      ),
      findsOneWidget,
    );
    expect(find.text('Quellen'), findsOneWidget);
    expect(find.text('Laborbefund · 14.10.2026'), findsOneWidget);
    expect(find.text('Labor Muster GmbH, Salzburg'), findsOneWidget);
    // Collapsed: the text is hidden, only the arrow is there.
    expect(sourceText(), findsNothing);
    expect(find.byTooltip('Textstelle anzeigen'), findsOneWidget);

    await tester.tap(find.text('Laborbefund · 14.10.2026'));
    await tester.pumpAndSettle();
    expect(find.text('Erkannte Angaben'), findsOneWidget);

    // „Zurück“ leads back to the answer, not into the timeline.
    await tapBack(tester);
    expect(find.text('Quellen'), findsOneWidget);
    expect(find.text('„$hit“'), findsOneWidget);
  });

  testWidgets('the arrow shows and hides the full text, it does not open', (
    tester,
  ) async {
    await goToQuestions(tester, fastMock());
    await askQuestion(tester, hit);

    await tester.tap(find.byTooltip('Textstelle anzeigen'));
    await tester.pumpAndSettle();
    // The whole lab report, not only the excerpt.
    final view = tester.widget<TextLocationView>(sourceText());
    expect(view.fullText, contains('Hämoglobin 14,2 g/dl (Ref. 13,5-17,5)'));
    expect(view.fullText, contains('Max Mustermann'));
    expect(
      view.current.textIn(view.fullText),
      'Hämoglobin 14,2 g/dl (Ref. 13,5-17,5)',
    );
    expect(find.byTooltip('Textstelle ausblenden'), findsOneWidget);
    // Still on the answer: expanding did not open the entry.
    expect(find.text('Erkannte Angaben'), findsNothing);
    expect(find.text('„$hit“'), findsOneWidget);

    await tester.tap(find.byTooltip('Textstelle ausblenden'));
    await tester.pumpAndSettle();
    expect(sourceText(), findsNothing);
    expect(find.byTooltip('Textstelle anzeigen'), findsOneWidget);
  });

  testWidgets('several sources expand independently', (tester) async {
    await goToQuestions(tester, fastMock());
    await askQuestion(tester, twoSources);

    expect(find.byTooltip('Textstelle anzeigen'), findsNWidgets(2));
    expect(find.text('Laborbefund · 14.10.2026'), findsOneWidget);
    expect(find.text('Arztbrief · 02.09.2026'), findsOneWidget);
    expect(sourceText(), findsNothing);

    await tester.tap(find.byTooltip('Textstelle anzeigen').first);
    await tester.pumpAndSettle();
    expect(sourceText(), findsOneWidget);
    final view = tester.widget<TextLocationView>(sourceText());
    expect(view.current.textIn(view.fullText), contains('Max Mustermann'));
    expect(find.byTooltip('Textstelle anzeigen'), findsOneWidget);
    expect(find.byTooltip('Textstelle ausblenden'), findsOneWidget);
  });

  testWidgets('a new answer starts collapsed again', (tester) async {
    await goToQuestions(tester, fastMock());
    await askQuestion(tester, hit);
    await tester.tap(find.byTooltip('Textstelle anzeigen'));
    await tester.pumpAndSettle();
    expect(sourceText(), findsOneWidget);

    await askQuestion(tester, 'Hämoglobin');
    expect(sourceText(), findsNothing);
    expect(find.byTooltip('Textstelle anzeigen'), findsOneWidget);
  });

  testWidgets('the mock loads the entry; a load error shows the excerpt', (
    tester,
  ) async {
    final mock = fastMock();
    await goToQuestions(tester, mock);
    await askQuestion(tester, hit);

    mock.simulateError = true;
    await tester.tap(find.byTooltip('Textstelle anzeigen'));
    await tester.pumpAndSettle();
    expect(sourceText(), findsNothing);
    expect(
      find.text('Der ganze Text kann gerade nicht geladen werden.'),
      findsOneWidget,
    );
    expect(
      find.text('„Hämoglobin 14,2 g/dl (Ref. 13,5-17,5)“'),
      findsOneWidget,
    );

    mock.simulateError = false;
    await tester.tap(find.text('Erneut versuchen'));
    await tester.pumpAndSettle();
    expect(sourceText(), findsOneWidget);
    expect(
      find.text('Der ganze Text kann gerade nicht geladen werden.'),
      findsNothing,
    );
  });

  testWidgets('without a hit: only the fixed sentence, no sources', (
    tester,
  ) async {
    await goToQuestions(tester, fastMock());
    await askQuestion(tester, 'Wie war das Wetter in Paris?');

    expect(
      find.text('Dazu finde ich nichts in deinen Dokumenten.'),
      findsOneWidget,
    );
    expect(find.text('Quellen'), findsNothing);
  });

  testWidgets('without a hit the app says its own sentence, whatever the '
      'server wrote, and shows no sources', (tester) async {
    await goToQuestions(tester, _OwnWordsNotFound());
    await askQuestion(tester, hit);

    expect(
      find.text('Dazu finde ich nichts in deinen Dokumenten.'),
      findsOneWidget,
    );
    expect(find.text(_OwnWordsNotFound.text), findsNothing);
    expect(find.text('Quellen'), findsNothing);
    expect(find.byTooltip('Textstelle anzeigen'), findsNothing);
  });

  testWidgets('loading indicator during the search', (tester) async {
    final mock = MockApiClient(
      delay: const Duration(seconds: 1),
      uploadDelay: Duration.zero,
    );
    await goToQuestions(tester, mock);
    await tester.enterText(find.byType(TextField), hit);
    await tester.pump();
    await tester.tap(find.byTooltip('Frage senden'));
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('Suche in deinen Dokumenten …'), findsOneWidget);
    // During the search the question cannot be sent again.
    expect(sendButton(tester).onPressed, isNull);

    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(find.text('Quellen'), findsOneWidget);
  });

  testWidgets('error: message and retry', (tester) async {
    final mock = fastMock();
    await goToQuestions(tester, mock);
    mock.simulateError = true;
    await askQuestion(tester, hit);

    expect(find.textContaining('etwas schiefgegangen'), findsOneWidget);

    mock.simulateError = false;
    await tester.tap(find.text('Erneut versuchen'));
    await tester.pumpAndSettle();

    expect(find.textContaining('etwas schiefgegangen'), findsNothing);
    expect(find.text('Quellen'), findsOneWidget);
  });

  testWidgets('model unavailable: message of the backend', (tester) async {
    await goToQuestions(tester, fastMock());
    await askQuestion(tester, 'Test modelerror');

    expect(find.textContaining('nicht erreichbar'), findsOneWidget);
  });

  testWidgets('a new question replaces the old answer', (tester) async {
    await goToQuestions(tester, fastMock());
    await askQuestion(tester, hit);
    await askQuestion(tester, 'Wie war das Wetter in Paris?');

    expect(find.text('Quellen'), findsNothing);
    expect(find.text('„$hit“'), findsNothing);
  });

  group('why a question is too long, in full', () {
    setUpAll(loadRoboto);

    for (final locale in AppLocalizations.supportedLocales) {
      final l = appLocalizationsFor(locale);
      for (final width in [360.0, 320.0]) {
        for (final scale in [1.0, 2.0, 3.0]) {
          testWidgets('${l.localeName}, $width dp, font size $scale', (
            tester,
          ) async {
            useSmallPhone(tester, scale, width: width);
            await showTab(tester, l, l.navAsk);
            // As dictation does it: past the limiter of the field.
            tester.widget<TextField>(find.byType(TextField)).controller!.text =
                'a' * (maxQuestionLength + 1);
            await tester.pumpAndSettle();
            final reason = tester.renderObject<RenderParagraph>(
              find.text(l.errorQuestionTooLong),
            );
            expect(reason.didExceedMaxLines, isFalse);
            expect(
              reason.size.height,
              reason.getMaxIntrinsicHeight(reason.size.width),
            );
            expect(tester.takeException(), isNull);
          });
        }
      }
    }
  });
}

/// A server that says „nothing found“ in its own words and still sends the
/// sources of a hit along.
class _OwnWordsNotFound extends MockApiClient {
  _OwnWordsNotFound() : super(delay: Duration.zero, uploadDelay: Duration.zero);

  static const text = 'Keine passenden Abschnitte.';

  @override
  Future<Answer> ask(String question, {required String module}) async {
    final hitAnswer = await super.ask(hit, module: module);
    expect(hitAnswer.sources, isNotEmpty);
    return Answer(answer: text, found: false, sources: hitAnswer.sources);
  }
}

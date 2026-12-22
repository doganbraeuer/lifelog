import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifelog/api/api_client.dart' show maxTextLength;
import 'package:lifelog/screens/question_screen.dart' show maxQuestionLength;

import '../helpers.dart';
import 'question_screen_test.dart' show goToQuestions, sendButton;
import 'text_import_screen_test.dart'
    show button, importButton, openTextField, textField;

void main() {
  testWidgets('a new transcript supersedes unfinished composition', (
    tester,
  ) async {
    await openTextField(tester, fastMock());
    await tester.showKeyboard(textField());
    final controller = tester.widget<TextField>(textField()).controller!;
    const marked = TextEditingValue(
      text: 'one',
      selection: TextSelection.collapsed(offset: 3),
      composing: TextRange(start: 0, end: 3),
    );
    tester.testTextInput.updateEditingValue(marked);
    await tester.pump();

    final transcript = 'one\n${'abcdefghi\n' * (maxTextLength ~/ 10)}';
    controller.text = transcript;
    await tester.pump();
    final next = marked.copyWith(text: transcript);
    tester.testTextInput.updateEditingValue(next);
    await tester.pump();
    tester.testTextInput.updateEditingValue(
      next.copyWith(composing: TextRange.empty),
    );
    await tester.pump();
    expect(controller.text.length, transcript.length);
    expect(controller.text, transcript);
  });

  for (final question in [false, true]) {
    final fieldName = question ? 'question' : 'transcript';
    for (final (action, word, expected) in [
      ('mark and release', 'spoken', 'spoken'),
      ('replace a word', 'stated', 'stated'),
      ('delete one letter', 'spoke', 'spoke'),
      ('try to extend a word', 'spokenx', 'spoken'),
    ]) {
      testWidgets('overlong $fieldName: $action while composing', (
        tester,
      ) async {
        await (question ? goToQuestions : openTextField)(tester, fastMock());
        final field = question ? find.byType(TextField) : textField();
        await tester.showKeyboard(field);
        final controller = tester.widget<TextField>(field).controller!;
        // A transcript can bypass the formatter. Keep the edit in the
        // middle so the exact text on both sides matters.
        final prefix = question
            ? '  ${'a' * maxQuestionLength} '
            : 'abcdefghi\n' * (maxTextLength ~/ 10);
        final suffix = question
            ? ' words  '
            : ' words ${'spoken words ' * 199}';
        controller.text = '${prefix}spoken$suffix';
        await tester.pump();

        Future<void> update(String replacement, {bool composing = true}) async {
          final end = prefix.length + replacement.length;
          tester.testTextInput.updateEditingValue(
            TextEditingValue(
              text: '$prefix$replacement$suffix',
              selection: TextSelection.collapsed(offset: end),
              composing: composing
                  ? TextRange(start: prefix.length, end: end)
                  : TextRange.empty,
            ),
          );
          await tester.pump();
        }

        await update('spoken');
        if (word == 'stated') await update('sta');
        if (word != 'spoken') await update(word);
        await update(word, composing: false);
        final result = '$prefix$expected$suffix';
        expect(controller.text.length, result.length);
        expect(controller.text, result);
        expect(controller.value.composing.isCollapsed, isTrue);
        if (question) {
          expect(sendButton(tester).onPressed, isNull);
        } else {
          expect(button(tester, importButton()).onPressed, isNull);
        }
      });
    }
  }
}

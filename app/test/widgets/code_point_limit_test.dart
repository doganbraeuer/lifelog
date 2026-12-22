import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifelog/widgets/code_point_limit.dart';

TextEditingValue edit(String text, {int? caret}) => TextEditingValue(
  text: text,
  selection: TextSelection.collapsed(offset: caret ?? text.length),
);

void main() {
  late CodePointLimit limit;
  setUp(() => limit = CodePointLimit(3));

  test('a cut keeps whole graphemes and adjusts the caret in UTF-16', () {
    for (final end in ['e\u0301', '👍🏽', '👨‍👩‍👧']) {
      final result = limit.formatEditUpdate(edit(''), edit('ab$end'));
      expect(result, edit('ab'));
    }
    expect(limit.formatEditUpdate(edit(''), edit('a👍🏽x')), edit('a👍🏽'));
  });

  test('a paste in the middle preserves the text after the caret', () {
    final result = limit.formatEditUpdate(
      edit('ab', caret: 1),
      edit('a🙂xyb', caret: 5),
    );
    expect(result, edit('a🙂b', caret: 3));
  });

  test('the keyboard can finish composing before the limit applies', () {
    final composing = edit('ab👍🏽')
        .copyWith(composing: const TextRange(start: 2, end: 6));
    expect(limit.formatEditUpdate(edit('ab'), composing), composing);
    expect(limit.formatEditUpdate(composing, edit('ab👍🏽')), edit('ab'));
  });

  test('only questions ignore whitespace around the submitted text', () {
    final question = CodePointLimit(3, trim: true);
    expect(question.count('  a👍🏽  '), 3);
    expect(limit.count('  a👍🏽  '), 7);
    expect(
      question.formatEditUpdate(edit(''), edit(' a👍🏽x ')).text,
      ' a👍🏽 ',
    );
  });

  test('typing at the limit leaves the existing text intact', () {
    final old = edit('abc', caret: 1);
    expect(limit.formatEditUpdate(old, edit('axbc', caret: 2)), old);
  });
}

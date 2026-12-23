// The fields with a CodePointLimit tell a screen reader their maximum
// length. Flutter does that for `maxLength`, which counts visible characters
// and brings a limiter of its own; here the limiter is ours alone.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifelog/widgets/code_point_limit.dart';

import '../helpers.dart';
import 'question_screen_test.dart' show goToQuestions;
import 'routine_form_test.dart' show openForm;
import 'text_import_screen_test.dart' show openTextField;

void main() {
  for (final (name, open, field, limit) in [
    ('question', goToQuestions, find.byType(TextField), 500),
    ('text import', openTextField, find.byType(TextField), 100000),
    (
      'name of a routine',
      openForm,
      find.byKey(const ValueKey('routine-name')),
      60,
    ),
  ]) {
    testWidgets('$name: at most $limit', (tester) async {
      final semantics = tester.ensureSemantics();
      await open(tester, fastMock());
      await tester.enterText(field, 'abc');
      await tester.pump();

      // On the node of the field itself, not on one around it.
      final node = tester.getSemantics(
        find.descendant(of: field, matching: find.byType(EditableText)),
      );
      expect(node, isSemantics(isTextField: true, value: 'abc'));
      expect(node.maxValueLength, limit);
      expect(node.currentValueLength, 3);

      expect(tester.widget<TextField>(field).inputFormatters, [
        isA<CodePointLimit>(),
      ]);
      expect(tester.widget<TextField>(field).maxLength, isNull);
      semantics.dispose();
    });
  }
}

// PasswordField: „Next“ on the keyboard goes to the next field, not to the
// eye icon (the icon is out of the focus order, but can still be tapped).
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifelog/widgets/password_field.dart';

import '../helpers.dart';

void main() {
  testWidgets('„Next“ moves to the next field, not to the eye', (tester) async {
    final first = TextEditingController();
    final second = TextEditingController();
    addTearDown(first.dispose);
    addTearDown(second.dispose);
    await tester.pumpWidget(
      localizedApp(
        Scaffold(
          body: Column(
            children: [
              PasswordField(controller: first, label: 'Erstes'),
              PasswordField(
                controller: second,
                label: 'Zweites',
                textInputAction: TextInputAction.done,
              ),
            ],
          ),
        ),
      ),
    );

    await tester.tap(find.byType(TextField).first);
    await tester.pump();
    await tester.testTextInput.receiveAction(TextInputAction.next);
    await tester.pump();

    expect(_hasFocus(tester, 0), isFalse);
    expect(_hasFocus(tester, 1), isTrue);
  });

  testWidgets('the eye still shows and hides the password', (tester) async {
    final controller = TextEditingController(text: 'geheim');
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      localizedApp(
        Scaffold(
          body: PasswordField(controller: controller, label: 'Passwort'),
        ),
      ),
    );

    bool obscured() =>
        tester.widget<TextField>(find.byType(TextField)).obscureText;
    expect(obscured(), isTrue);
    await tester.tap(find.byType(IconButton));
    await tester.pump();
    expect(obscured(), isFalse);
  });
}

/// Whether the [index]th EditableText has the focus.
bool _hasFocus(WidgetTester tester, int index) => tester
    .widget<EditableText>(find.byType(EditableText).at(index))
    .focusNode
    .hasFocus;

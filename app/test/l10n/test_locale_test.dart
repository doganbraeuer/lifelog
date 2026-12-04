import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers.dart';

// Shows that test/flutter_test_config.dart applies: without it the phone of
// a test reports en-US, and the app would be English.

void main() {
  testWidgets('the phone of every test speaks Austrian German', (tester) async {
    expect(tester.platformDispatcher.locales, const [Locale('de', 'AT')]);
  });

  testWidgets('a test that changes the phone language does not pass it on', (
    tester,
  ) async {
    tester.platformDispatcher.localesTestValue = const [Locale('en', 'US')];
    expect(tester.platformDispatcher.locales, const [Locale('en', 'US')]);
  });

  testWidgets('… the next test has Austrian German again', (tester) async {
    expect(tester.platformDispatcher.locales, const [Locale('de', 'AT')]);
  });

  testWidgets('localizedApp is German by default', (tester) async {
    late BuildContext context;
    await tester.pumpWidget(
      localizedApp(
        Builder(
          builder: (c) {
            context = c;
            return const SizedBox.shrink();
          },
        ),
      ),
    );
    expect(Localizations.localeOf(context), const Locale('de'));
    expect(MaterialLocalizations.of(context).backButtonTooltip, 'Zurück');
  });
}

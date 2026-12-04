// The app frame in English (login, password, consent, settings, modules
// screen, tab bar): the English texts are there, the German ones are not.
// German stays as before (login_test, change_password_test, consent_test,
// settings_test, modules_screen_test).
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifelog/api/api_exception.dart';
import 'package:lifelog/api/mock_api_client.dart';
import 'package:lifelog/session/session_store.dart';
import 'package:lifelog/widgets/error_view.dart';

import '../helpers.dart';

/// The phone in English for the rest of the test.
void usePhoneInEnglish(WidgetTester tester) {
  tester.platformDispatcher.localesTestValue = const [Locale('en', 'US')];
  addTearDown(tester.platformDispatcher.clearLocalesTestValue);
  useLargeScreen(tester);
}

Finder englishUsernameField() => find.widgetWithText(TextField, 'Username');
Finder englishPasswordField() => find.widgetWithText(TextField, 'Password');

void main() {
  group('login', () {
    testWidgets('after an expired session: notice, fields, hint and mock '
        'accounts', (tester) async {
      usePhoneInEnglish(tester);
      final mock = fastMock(signedIn: false);
      final store = FakeSessionStore(
        StoredSession(
          token: mock.signInForTest('admin'),
          expiresAt: DateTime.utc(2000),
        ),
      );
      await tester.pumpWidget(testApp(mock, store: store));
      await tester.pumpAndSettle();

      for (final text in [
        'Please log in again.',
        'Welcome to Lifelog',
        'Forgot your password? Get in touch with us.',
        'Mock accounts: tester01 / ${MockApiClient.mockStartPassword} or '
            'admin / ${MockApiClient.mockAdminPassword}',
      ]) {
        expect(find.text(text), findsOneWidget, reason: text);
      }
      expect(englishUsernameField(), findsOneWidget);
      expect(englishPasswordField(), findsOneWidget);
      // App bar and button.
      expect(find.text('Log in'), findsNWidgets(2));
      expect(
        find.byTooltip('The app shows sample data, no backend connected.'),
        findsOneWidget,
      );

      for (final text in [
        'Bitte melde dich erneut an.',
        'Willkommen bei Lifelog',
        'Anmelden',
        'Benutzername',
        'Passwort',
        'Passwort vergessen? Melde dich bei uns.',
      ]) {
        expect(find.text(text), findsNothing, reason: text);
      }
      expect(find.textContaining('Mock-Zugänge'), findsNothing);
    });

    testWidgets('empty fields', (tester) async {
      usePhoneInEnglish(tester);
      await startSignedOut(tester, fastMock(signedIn: false));

      await tester.tap(find.widgetWithText(FilledButton, 'Log in'));
      await tester.pump();

      expect(
        find.text('Please enter your username and password.'),
        findsOneWidget,
      );
      expect(
        find.text('Bitte Benutzername und Passwort eingeben.'),
        findsNothing,
      );
    });
  });

  testWidgets('ErrorView: „Try again“', (tester) async {
    await tester.pumpWidget(
      localizedApp(
        Scaffold(
          body: ErrorView(
            error: const ApiException(
              code: ErrorCode.internalError,
              message: 'Im Backend ist ein Fehler aufgetreten.',
            ),
            onRetry: () {},
          ),
        ),
        locale: const Locale('en'),
      ),
    );

    expect(find.widgetWithText(FilledButton, 'Try again'), findsOneWidget);
    expect(find.text('Erneut versuchen'), findsNothing);
    expect(
      find.text('Something went wrong on the server. Please try again later.'),
      findsOneWidget,
    );
  });
}

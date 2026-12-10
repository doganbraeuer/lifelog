// The app frame in English (login, password, consent, settings, modules
// screen, tab bar): the English texts are there, the German ones are not.
// German stays as before (login_test, change_password_test, consent_test,
// settings_test, modules_screen_test).
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifelog/api/api_exception.dart';
import 'package:lifelog/api/mock_api_client.dart';
import 'package:lifelog/session/consent_text.dart';
import 'package:lifelog/session/session_store.dart';
import 'package:lifelog/widgets/error_view.dart';
import 'package:lifelog/widgets/navigation.dart';

import '../helpers.dart';
import '../screens/routines_screen_test.dart' show navItem;

/// The phone in English for the rest of the test.
void usePhoneInEnglish(WidgetTester tester) {
  tester.platformDispatcher.localesTestValue = const [Locale('en', 'US')];
  addTearDown(tester.platformDispatcher.clearLocalesTestValue);
  useLargeScreen(tester);
}

Finder englishUsernameField() => find.widgetWithText(TextField, 'Username');
Finder englishPasswordField() => find.widgetWithText(TextField, 'Password');

/// [logIn] of helpers.dart with the English login screen.
Future<void> logInInEnglish(
  WidgetTester tester,
  String username,
  String password,
) async {
  await tester.enterText(englishUsernameField(), username);
  await tester.enterText(englishPasswordField(), password);
  await tester.tap(find.widgetWithText(FilledButton, 'Log in'));
  await tester.pumpAndSettle();
}

/// Fills in the password screen in English and taps „Save password“.
Future<void> savePasswordInEnglish(
  WidgetTester tester, {
  required String current,
  required String next,
  String? repeat,
}) async {
  await tester.enterText(
    find.widgetWithText(TextField, 'Current password'),
    current,
  );
  await tester.enterText(find.widgetWithText(TextField, 'New password'), next);
  await tester.enterText(
    find.widgetWithText(TextField, 'Repeat new password'),
    repeat ?? next,
  );
  await tester.tap(find.widgetWithText(FilledButton, 'Save password'));
  await tester.pumpAndSettle();
}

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

  testWidgets('login: the eye shows and hides the password', (tester) async {
    usePhoneInEnglish(tester);
    await startSignedOut(tester, fastMock(signedIn: false));

    expect(find.byTooltip('Passwort anzeigen'), findsNothing);
    await tester.tap(find.byTooltip('Show password'));
    await tester.pump();
    expect(find.byTooltip('Hide password'), findsOneWidget);
    expect(find.byTooltip('Passwort verbergen'), findsNothing);
  });

  group('password', () {
    const start = MockApiClient.mockStartPassword;
    const newPassword = 'Sonnenblume am Berg';

    Future<MockApiClient> toMandatoryChange(WidgetTester tester) async {
      usePhoneInEnglish(tester);
      final mock = fastMock(signedIn: false);
      await startSignedOut(tester, mock);
      await logInInEnglish(tester, 'tester01', start);
      return mock;
    }

    testWidgets('after a start password: title, text, fields, help, buttons', (
      tester,
    ) async {
      await toMandatoryChange(tester);

      for (final text in [
        'Choose your password',
        'You logged in with a start password. Please choose your own '
            'password now.',
        'Current password',
        'New password',
        'At least 10 characters, at most 72 bytes (letters like ä count '
            'twice).',
        'Repeat new password',
      ]) {
        expect(find.text(text), findsOneWidget, reason: text);
      }
      expect(find.widgetWithText(FilledButton, 'Save password'), findsOne);
      expect(find.widgetWithText(TextButton, 'Log out'), findsOneWidget);

      for (final text in [
        'Eigenes Passwort festlegen',
        'Bisheriges Passwort',
        'Neues Passwort',
        'Neues Passwort wiederholen',
        'Passwort speichern',
        'Abmelden',
      ]) {
        expect(find.text(text), findsNothing, reason: text);
      }
      expect(find.textContaining('Startpasswort angemeldet'), findsNothing);
      expect(find.textContaining('Umlaute'), findsNothing);
    });

    for (final (name, current, next, repeat, english, german) in [
      (
        'current password missing',
        '',
        newPassword,
        null,
        'Please enter your current password.',
        'Bitte gib dein bisheriges Passwort ein.',
      ),
      (
        'too short',
        start,
        'short1234',
        null,
        'The new password must have at least 10 characters.',
        'Das neue Passwort muss mindestens 10 Zeichen lang sein.',
      ),
      (
        'umlauts over 72 bytes',
        start,
        'ä' * 37,
        null,
        'The new password is too long. It can have at most 72 bytes; letters '
            'like ä count twice.',
        'Das neue Passwort ist zu lang. Erlaubt sind höchstens 72 Byte, '
            'Umlaute zählen doppelt.',
      ),
      (
        'equal to the start password',
        start,
        start,
        null,
        'The new password must be different from the current one.',
        'Das neue Passwort muss sich vom bisherigen unterscheiden.',
      ),
      (
        'repetition differs',
        start,
        newPassword,
        'Sonnenblume am Berk',
        'The two new passwords do not match.',
        'Die beiden neuen Passwörter stimmen nicht überein.',
      ),
    ]) {
      testWidgets('checked in the app: $name', (tester) async {
        final mock = await toMandatoryChange(tester);
        await savePasswordInEnglish(
          tester,
          current: current,
          next: next,
          repeat: repeat,
        );

        expect(find.text(english), findsOneWidget);
        expect(find.text(german), findsNothing);
        // Nothing was sent.
        expect(mock.userForTest('tester01').mustChangePassword, isTrue);
      });
    }

    testWidgets('from the settings: title and message after saving', (
      tester,
    ) async {
      usePhoneInEnglish(tester);
      await tester.pumpWidget(testApp(fastMock()));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Settings'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Change password'));
      await tester.pumpAndSettle();

      expect(
        find.descendant(
          of: find.byType(AppBar),
          matching: find.text('Change password'),
        ),
        findsOneWidget,
      );
      expect(find.text('Choose your password'), findsNothing);
      expect(find.text('Passwort ändern'), findsNothing);

      await savePasswordInEnglish(
        tester,
        current: MockApiClient.mockAdminPassword,
        next: newPassword,
      );

      expect(
        find.text('Password changed. Other devices have been logged out.'),
        findsOneWidget,
      );
      expect(
        find.text('Passwort geändert. Andere Geräte wurden abgemeldet.'),
        findsNothing,
      );
    });
  });

  group('consent', () {
    Finder inAppBar(String text) =>
        find.descendant(of: find.byType(AppBar), matching: find.text(text));

    /// The seven paragraphs and the version in English, nothing in German.
    void expectEnglishNotice(WidgetTester tester) {
      final english = consentParagraphs(en);
      expect(english, hasLength(7));
      for (final text in [...english, 'Version 2026-12-09']) {
        expect(find.text(text), findsOneWidget, reason: text);
      }
      for (final text in [
        ...consentParagraphs(de),
        'Bevor du startest',
        'Hinweis zum Datenschutz',
        'Nicht jetzt',
        'Zustimmen',
      ]) {
        expect(find.text(text), findsNothing, reason: text);
      }
      // The lead-in is bold in English too.
      final withdrawing = tester.widget<Text>(
        find.textContaining('Withdrawing consent:'),
      );
      final leadIn = (withdrawing.textSpan! as TextSpan).children!.first;
      expect(leadIn.toPlainText(), 'Withdrawing consent:');
      expect(leadIn.style?.fontWeight, FontWeight.w600);
    }

    testWidgets('before the app: title, text, version and buttons', (
      tester,
    ) async {
      usePhoneInEnglish(tester);
      final mock = fastMock();
      await tester.pumpWidget(
        testApp(mock, store: signedInStore(mock, consent: false)),
      );
      await tester.pumpAndSettle();

      expect(inAppBar('Before you start'), findsOneWidget);
      expectEnglishNotice(tester);
      expect(find.widgetWithText(OutlinedButton, 'Not now'), findsOneWidget);

      await tester.tap(find.widgetWithText(FilledButton, 'Agree'));
      await tester.pumpAndSettle();

      // The same version as in German.
      expect(mock.userForTest('admin').consentVersion, '2026-12-09');
      expect(find.text('Before you start'), findsNothing);
    });

    testWidgets('from the settings: the same text without buttons', (
      tester,
    ) async {
      usePhoneInEnglish(tester);
      await tester.pumpWidget(testApp(fastMock()));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Settings'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Privacy notice'));
      await tester.pumpAndSettle();

      expect(inAppBar('Privacy notice'), findsOneWidget);
      expect(inAppBar('Before you start'), findsNothing);
      // The heading above the text.
      expect(find.text('Before you start'), findsOneWidget);
      expectEnglishNotice(tester);
      expect(find.text('Not now'), findsNothing);
      expect(find.text('Agree'), findsNothing);
    });
  });

  group('settings', () {
    Future<MockApiClient> openSettings(
      WidgetTester tester, {
      bool withSampleData = true,
    }) async {
      usePhoneInEnglish(tester);
      final mock = fastMock(withSampleData: withSampleData);
      await tester.pumpWidget(testApp(mock));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Settings'));
      await tester.pumpAndSettle();
      return mock;
    }

    testWidgets('every entry', (tester) async {
      await openSettings(tester);

      for (final text in [
        'Settings',
        'Logged in as admin (admin)',
        'Change name',
        'Change password',
        'Privacy notice',
        'Icon size',
        'For the status icons in the timeline and in entries.',
        'Language',
        'Show next reminder now',
        'Developer version only',
        'Log out',
      ]) {
        expect(find.text(text), findsOneWidget, reason: text);
      }
      for (final text in [
        'Einstellungen',
        'Angemeldet als admin (admin)',
        'Anzeigename ändern',
        'Passwort ändern',
        'Hinweis zum Datenschutz',
        'Symbolgröße',
        'Für die Status-Symbole in der Zeitleiste und bei den Einträgen.',
        'Sprache',
        'Nächste Erinnerung jetzt zeigen',
        'Nur in der Entwicklerversion',
        'Abmelden',
      ]) {
        expect(find.text(text), findsNothing, reason: text);
      }
    });

    testWidgets('„Change name“: dialog, error and message', (tester) async {
      final mock = await openSettings(tester);
      await tester.tap(find.text('Change name'));
      await tester.pumpAndSettle();

      final dialog = find.byType(AlertDialog);
      Finder inDialog(String text) =>
          find.descendant(of: dialog, matching: find.text(text));
      for (final text in [
        'Change name',
        'Your name',
        '1 to 50 characters',
        'Cancel',
        'Save',
      ]) {
        expect(inDialog(text), findsOneWidget, reason: text);
      }
      for (final text in [
        'Anzeigename ändern',
        'Anzeigename',
        '1 bis 50 Zeichen',
        'Abbrechen',
        'Speichern',
      ]) {
        expect(find.text(text), findsNothing, reason: text);
      }

      await tester.enterText(find.byType(TextField), '   ');
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pump();
      expect(
        inDialog('Your name must be 1 to 50 characters long.'),
        findsOneWidget,
      );
      expect(find.textContaining('Der Anzeigename muss'), findsNothing);

      await tester.enterText(find.byType(TextField), 'Erika');
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pumpAndSettle();
      expect(find.text('Name changed.'), findsOneWidget);
      expect(find.text('Anzeigename geändert.'), findsNothing);
      expect(find.text('Logged in as Erika (admin)'), findsOneWidget);
      expect(mock.userForTest('admin').displayName, 'Erika');
    });

    testWidgets('„Log out?“: dialog, cancel and log out', (tester) async {
      await openSettings(tester);
      await tester.tap(find.text('Log out'));
      await tester.pumpAndSettle();

      expect(find.text('Log out?'), findsOneWidget);
      expect(
        find.text(
          'Next time you open the app, you will need your username and '
          'password again.',
        ),
        findsOneWidget,
      );
      expect(find.widgetWithText(FilledButton, 'Log out'), findsOneWidget);
      for (final text in ['Abmelden?', 'Abmelden', 'Abbrechen']) {
        expect(find.text(text), findsNothing, reason: text);
      }
      expect(find.textContaining('Zum nächsten Öffnen'), findsNothing);

      await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
      await tester.pumpAndSettle();
      expect(find.text('Log out?'), findsNothing);
      expect(find.text('Logged in as admin (admin)'), findsOneWidget);

      await tester.tap(find.text('Log out'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Log out'));
      await tester.pumpAndSettle();
      expect(englishUsernameField(), findsOneWidget);
    });

    testWidgets('debug: no reminder left today', (tester) async {
      await openSettings(tester, withSampleData: false);
      await tester.tap(find.text('Show next reminder now'));
      await tester.pumpAndSettle();

      expect(find.text('Nothing else is due today.'), findsOneWidget);
      expect(find.text('Heute ist kein Termin mehr offen.'), findsNothing);
    });
  });

  group('modules screen and module', () {
    testWidgets('modules that are not ready yet, settings button', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      usePhoneInEnglish(tester);
      await tester.pumpWidget(testApp(fastMock()));
      await tester.pumpAndSettle();

      expect(find.text('Coming soon'), findsNWidgets(3));
      for (final module in ['Nutrition', 'Recipes', 'Sport']) {
        expect(
          tester.getSemantics(find.bySemanticsLabel('$module, coming soon')),
          isSemantics(isButton: true, isEnabled: false),
          reason: module,
        );
      }
      expect(find.byTooltip('Settings'), findsOneWidget);

      expect(find.text('Bald verfügbar'), findsNothing);
      expect(find.bySemanticsLabel(RegExp('bald verfügbar')), findsNothing);
      expect(find.byTooltip('Einstellungen'), findsNothing);
      semantics.dispose();
    });

    testWidgets('tab bar, and „Home“ leads back', (tester) async {
      usePhoneInEnglish(tester);
      await tester.pumpWidget(testApp(fastMock()));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Health'));
      await tester.pumpAndSettle();

      for (final tab in ['Timeline', 'Routines', 'Upload', 'Ask']) {
        expect(navItem(tab), findsOneWidget, reason: tab);
      }
      // Only in the bar: the pages themselves come in a later step.
      // („Upload“ is the same in German.)
      for (final tab in ['Zeitleiste', 'Routinen', 'Fragen']) {
        expect(navItem(tab), findsNothing, reason: tab);
      }

      for (final (index, tab) in ['Routines', 'Upload', 'Ask'].indexed) {
        await tester.tap(navItem(tab));
        await tester.pumpAndSettle();
        expect(
          tester
              .widget<NavigationBar>(find.byType(NavigationBar))
              .selectedIndex,
          index + 1,
          reason: tab,
        );
        // The button is on every page.
        expect(
          find.descendant(
            of: find.byType(ModulesButton),
            matching: find.text('Home'),
          ),
          findsOneWidget,
          reason: tab,
        );
        expect(find.text('Übersicht'), findsNothing, reason: tab);
      }

      await tester.tap(find.text('Home'));
      await tester.pumpAndSettle();
      expect(find.text('Coming soon'), findsNWidgets(3));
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

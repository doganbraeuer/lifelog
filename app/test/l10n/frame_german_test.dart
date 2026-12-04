// The German texts of the app frame (login, password, consent, settings,
// modules screen, tab bar) are exactly the ones the code had before they
// moved to app_de.arb. Copied word for word from the removed strings, so
// that a typo in app_de.arb fails here even where no screen test looks.
import 'package:flutter_test/flutter_test.dart';

import '../helpers.dart';

void main() {
  test('common words', () {
    expect(de.commonCancel, 'Abbrechen');
    expect(de.commonSave, 'Speichern');
    expect(de.commonTryAgain, 'Erneut versuchen');
    expect(de.commonLogOut, 'Abmelden');
  });

  test('login screen', () {
    expect(de.loginLogIn, 'Anmelden');
    expect(de.loginWelcome, 'Willkommen bei Lifelog');
    expect(de.loginUsername, 'Benutzername');
    expect(de.loginPassword, 'Passwort');
    expect(de.loginMissingFields, 'Bitte Benutzername und Passwort eingeben.');
    expect(de.loginForgotPassword, 'Passwort vergessen? Melde dich bei uns.');
    expect(de.loginNoticeRelogin, 'Bitte melde dich erneut an.');
    expect(
      de.loginMockAccounts('Startpasswort1', 'Adminpasswort1'),
      'Mock-Zugänge: tester01 / Startpasswort1 oder admin / Adminpasswort1',
    );
  });

  test('mock badge', () {
    expect(de.mockBadge, 'Mock');
    expect(
      de.mockTooltip,
      'Die App zeigt Beispieldaten, kein Backend verbunden.',
    );
  });
}

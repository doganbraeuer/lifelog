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

  test('password field and password screen', () {
    expect(de.passwordShow, 'Passwort anzeigen');
    expect(de.passwordHide, 'Passwort verbergen');
    expect(de.passwordChooseTitle, 'Eigenes Passwort festlegen');
    expect(de.passwordChangeTitle, 'Passwort ändern');
    expect(
      de.passwordMandatoryIntro,
      'Du hast dich mit einem Startpasswort angemeldet. '
      'Bitte lege jetzt ein eigenes Passwort fest.',
    );
    expect(de.passwordCurrent, 'Bisheriges Passwort');
    expect(de.passwordNew, 'Neues Passwort');
    expect(
      de.passwordNewHelper(10, 72),
      'Mindestens 10 Zeichen, höchstens 72 Byte (Umlaute zählen doppelt).',
    );
    expect(de.passwordRepeat, 'Neues Passwort wiederholen');
    expect(de.passwordSave, 'Passwort speichern');
    expect(
      de.passwordChanged,
      'Passwort geändert. Andere Geräte wurden abgemeldet.',
    );
    // The errors of the app's own check: password_rules_test.
  });

  test('consent screen', () {
    expect(de.consentTitle, 'Bevor du startest');
    expect(de.consentPrivacyNotice, 'Hinweis zum Datenschutz');
    expect(de.consentNotNow, 'Nicht jetzt');
    expect(de.consentAgree, 'Zustimmen');
    expect(de.consentVersionLabel('2026-11-26'), 'Version 2026-11-26');
    // The seven paragraphs: consent_text_test.
  });

  test('settings', () {
    expect(de.settingsTitle, 'Einstellungen');
    expect(
      de.settingsLoggedInAs('Erika', 'tester01'),
      'Angemeldet als Erika (tester01)',
    );
    expect(de.settingsChangeName, 'Anzeigename ändern');
    expect(de.settingsNameLabel, 'Anzeigename');
    expect(de.settingsNameHelper(50), '1 bis 50 Zeichen');
    expect(de.settingsNameChanged, 'Anzeigename geändert.');
    expect(
      de.errorFieldDisplayName,
      'Der Anzeigename muss 1 bis 50 Zeichen lang sein.',
    );
    expect(de.settingsIconSizeTitle, 'Symbolgröße');
    expect(
      de.settingsIconSizeSubtitle,
      'Für die Status-Symbole in der Zeitleiste und bei den Einträgen.',
    );
    expect(de.settingsShowNextReminder, 'Nächste Erinnerung jetzt zeigen');
    expect(de.settingsDebugOnly, 'Nur in der Entwicklerversion');
    expect(de.settingsNoReminderLeft, 'Heute ist kein Termin mehr offen.');
    expect(de.settingsLogoutTitle, 'Abmelden?');
    expect(
      de.settingsLogoutMessage,
      'Zum nächsten Öffnen brauchst du wieder Benutzername und Passwort.',
    );
  });

  test('modules screen and navigation', () {
    expect(de.modulesComingSoon, 'Bald verfügbar');
    expect(de.modulesComingSoonLabel('Sport'), 'Sport, bald verfügbar');
    expect(de.navHome, 'Übersicht');
    expect(de.navTimeline, 'Zeitleiste');
    expect(de.navRoutines, 'Routinen');
    expect(de.navUpload, 'Hochladen');
    expect(de.navAsk, 'Fragen');
  });

  test('mock badge', () {
    expect(de.mockBadge, 'Mock');
    expect(
      de.mockTooltip,
      'Die App zeigt Beispieldaten, kein Backend verbunden.',
    );
  });
}

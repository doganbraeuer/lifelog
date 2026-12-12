import 'package:flutter_test/flutter_test.dart';
import 'package:lifelog/l10n/app_language.dart';
import 'package:lifelog/l10n/app_localizations.dart';
import 'package:lifelog/session/consent_text.dart';

import '../helpers.dart';

/// The German notice as the users agree to it as version 2026-12-12:
/// version 2026-11-26 (as it was in the code before it moved to app_de.arb)
/// with the original files on our server (paragraph 2) and the backup
/// (paragraph 5), since 2026-12-12 with Claude from Anthropic as the second
/// reading model (paragraph 2).
const _version20261212 = [
  'Lifelog ist eine Testversion aus einem Softwarepraktikum an der '
      'Universität Salzburg (Dylan Müller und Dogan Bräuer, betreut von '
      'Prof. Pree). Es kann Fehler geben. Die Antworten der KI können falsch '
      'sein und sind kein ärztlicher Rat.',
  'Was mit deinen Dokumenten passiert: Was du hochlädst, eintippst oder '
      'einsprichst, wird auf unserem Server beim Anbieter netcup in '
      'Deutschland verarbeitet. Die Originaldateien (Fotos, PDFs) speichern '
      'wir dort verschlüsselt, alles andere (erkannter Text, Werte, Routinen) '
      'in einer Datenbank bei MongoDB Atlas in Frankfurt. Zum Auslesen und '
      'für Antworten schicken wir den Inhalt an Google Gemini, bei Sprachnotizen auch die Tonaufnahme '
      'selbst, damit sie in Text umgewandelt wird; die Aufnahme speichern wir '
      'nicht. Fotos und eingescannte Seiten lesen wir zur Kontrolle '
      'zusätzlich mit Claude von Anthropic aus; ist Google Gemini '
      'überlastet, liest Claude ein Dokument stattdessen. Wir nutzen bei '
      'beiden die bezahlte Version: Google und Anthropic verwenden die '
      'Inhalte dort nicht zum Verbessern ihrer Produkte, speichern sie aber '
      'für begrenzte Zeit.',
  'Routinen und Erinnerungen: Deine Routinen und was du dazu einträgst '
      '(erledigt, ausgelassen, Mengen) speichern wir ebenfalls bei MongoDB '
      'Atlas in Frankfurt. Sie gehen nicht an Google Gemini. Erinnerungen '
      'plant die App nur auf deinem Handy; dort kann der Name einer Routine in '
      'der Mitteilung stehen.',
  'Wer deine Daten sehen kann: Deine Dokumente und Routinen sind nur für '
      'dich sichtbar, andere Nutzer haben keinen Zugriff. Auf Server und '
      'Datenbank haben nur '
      'die für den Betrieb Verantwortlichen und die genannten Dienstleister '
      'Zugriff. Deine Inhalte sehen wir uns nur an, wenn es zur Fehlerbehebung '
      'nötig ist und du vorher zugestimmt hast.',
  'Wie lange: Nach der Testphase löschen wir alles, außer du möchtest dein '
      'Konto behalten. Damit bei einem technischen Fehler nichts verloren '
      'geht, sichern wir die Datenbank und die Originaldateien jede Nacht '
      'verschlüsselt auf unserem Server in Deutschland. Jede Sicherung wird '
      'nach 14 Tagen gelöscht. Was du löschst, ist also spätestens nach 14 Tagen auch aus den Sicherungen '
      'verschwunden.',
  'Widerruf: Du kannst jederzeit widerrufen. Schreib an '
      'dylan.mueller@stud.plus.ac.at, dann löschen wir dein Konto mit allen '
      'Daten.',
  'Gesundheitsdaten sind besonders geschützt. Mit „Zustimmen“ willigst du '
      'ausdrücklich ein, dass wir sie für diesen Test so verarbeiten.',
];

void main() {
  group('consentParagraphs', () {
    test('German: exactly the text of version 2026-12-12', () {
      expect(consentVersion, '2026-12-12');
      expect(consentParagraphs(de), _version20261212);
    });

    // A translation must keep the structure of the notice. The bold
    // lead-ins depend on it, and P7 refers to the button.
    for (final locale in AppLocalizations.supportedLocales) {
      group(locale.toLanguageTag(), () {
        final l = appLocalizationsFor(locale);
        final paragraphs = consentParagraphs(l);

        test('paragraphs 2 to 6 have a lead-in, 1 and 7 do not', () {
          expect(
            [for (final p in paragraphs) consentLeadIn(p) != null],
            [false, true, true, true, true, true, false],
          );
        });

        test('paragraph 6 names the address to write to', () {
          expect(paragraphs[5], contains(consentContactEmail));
        });

        test('paragraph 7 quotes the button', () {
          expect(paragraphs[6], contains(l.consentAgree));
        });
      });
    }
  });

  group('consentLeadIn', () {
    test('up to and with the first colon before a space', () {
      expect(consentLeadIn('Widerruf: Du kannst: ja.'), 'Widerruf:');
    });

    test('no colon, or none before a space', () {
      expect(consentLeadIn('Es kann Fehler geben.'), isNull);
      expect(consentLeadIn('Um 10:30 geht es los.'), isNull);
    });

    test('at most 40 characters before the colon', () {
      expect(consentLeadIn('${'x' * 40}: Text'), '${'x' * 40}:');
      expect(consentLeadIn('${'x' * 41}: Text'), isNull);
    });
  });
}

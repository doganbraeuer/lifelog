// error_texts.dart: every error code in German and English. The German
// expectations are copied character for character from the backend on
// main (7284bcb, backend/internal/api and backend/internal/core) and from
// the mock, so German stays as it was before the texts moved.
import 'dart:async';
import 'dart:convert';
import 'dart:io' as io;

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:lifelog/api/api_exception.dart';
import 'package:lifelog/api/http_api_client.dart';
import 'package:lifelog/l10n/app_localizations.dart';
import 'package:lifelog/l10n/error_texts.dart';
import 'package:lifelog/model/entry.dart';

import '../helpers.dart';

ApiException error(
  String code, [
  String message = '',
  Map<String, dynamic> details = const {},
  int? httpStatus,
]) => ApiException(
  httpStatus: httpStatus,
  code: code,
  message: message,
  details: details,
);

ApiException fieldError(
  String field,
  String? reason,
  String message, {
  Map<String, dynamic> extra = const {},
  String code = ErrorCode.invalidRequest,
}) => error(code, message, {'field': field, 'reason': ?reason, ...extra}, 400);

/// A message the server might send in other words: a fixed text must not
/// show it.
const otherWords = 'Ein anderer Text.';

void main() {
  group('fixed: the same text from the ARB files whatever the message', () {
    // (code, details, German as backend and mock send it, English)
    for (final (code, details, german, english) in [
      (
        ErrorCode.questionMissing,
        <String, dynamic>{},
        'Bitte stelle eine Frage.',
        'Please type a question.',
      ),
      (
        ErrorCode.questionTooLong,
        <String, dynamic>{},
        'Die Frage ist zu lang. Erlaubt sind höchstens 500 Zeichen.',
        'The question is too long. It can have at most 500 characters.',
      ),
      (
        ErrorCode.internalError,
        <String, dynamic>{},
        'Da ist im Backend etwas schiefgegangen. Bitte versuche es später '
            'noch einmal.',
        'Something went wrong on the server. Please try again later.',
      ),
      (
        ErrorCode.extractionFailed,
        <String, dynamic>{},
        'Das Dokument konnte nicht ausgelesen werden. Bitte versuche es noch '
            'einmal.',
        "The document couldn't be read. Please try again.",
      ),
      (
        ErrorCode.fieldNotCorrectable,
        {'field': 'importedAt'},
        'Das Feld importedAt kann nicht korrigiert werden.',
        "The field importedAt can't be corrected.",
      ),
      (
        ErrorCode.entryNotFound,
        <String, dynamic>{},
        'Diesen Eintrag gibt es nicht.',
        "This entry doesn't exist.",
      ),
      (
        ErrorCode.factNotFound,
        <String, dynamic>{},
        'Diese Info gibt es in dem Eintrag nicht.',
        "This detail isn't in the entry.",
      ),
      (
        ErrorCode.fileTooLarge,
        {'maxChars': 100000},
        'Der Text ist länger als 100 000 Zeichen.',
        'The text is longer than 100,000 characters.',
      ),
      (
        ErrorCode.entryNotReady,
        {'status': 'processing'},
        'Dieser Eintrag wird noch verarbeitet.',
        'This entry is still being processed.',
      ),
      (
        ErrorCode.entryNotReady,
        <String, dynamic>{},
        'Dieser Eintrag wird noch verarbeitet.',
        'This entry is still being processed.',
      ),
      (
        ErrorCode.entryNotReady,
        {'status': 'failed'},
        'Dieser Eintrag konnte nicht verarbeitet werden.',
        'This entry could not be processed.',
      ),
      (
        ErrorCode.entryNotFailed,
        {'status': 'ready'},
        'Dieser Eintrag muss nicht erneut verarbeitet werden.',
        "This entry doesn't need to be processed again.",
      ),
      (
        ErrorCode.audioTooLong,
        {'maxSeconds': 300},
        'Die Aufnahme ist länger als 5 Minuten. Bitte kürzer sprechen oder '
            'aufteilen.',
        'The recording is longer than 5 minutes. Please speak for less time '
            'or split it up.',
      ),
      (
        ErrorCode.noSpeech,
        <String, dynamic>{},
        'In der Aufnahme ist keine Sprache zu hören.',
        'No speech can be heard in the recording.',
      ),
      (
        ErrorCode.uploadTimeout,
        <String, dynamic>{},
        'Die Übertragung hat zu lange gedauert. Bitte noch einmal versuchen.',
        'Sending took too long. Please try again.',
      ),
      (
        ErrorCode.unauthorized,
        <String, dynamic>{},
        'Bitte melde dich an.',
        'Please log in.',
      ),
      (
        ErrorCode.passwordChangeRequired,
        <String, dynamic>{},
        'Bitte ändere zuerst dein Startpasswort.',
        'Please change your start password first.',
      ),
      (
        ErrorCode.invalidCredentials,
        <String, dynamic>{},
        'Benutzername oder Passwort stimmt nicht.',
        'Username or password is wrong.',
      ),
      (
        ErrorCode.wrongPassword,
        <String, dynamic>{},
        'Das bisherige Passwort stimmt nicht.',
        'Your current password is wrong.',
      ),
      (
        ErrorCode.tooManyAttempts,
        <String, dynamic>{},
        'Zu viele Fehlversuche. Bitte versuche es in einigen Minuten erneut.',
        'Too many failed tries. Please try again in a few minutes.',
      ),
      (
        ErrorCode.limitReached,
        {'limit': 'uploads', 'max': 20},
        'Du hast dein Tageslimit erreicht. Morgen geht es weiter.',
        "You've reached your daily limit. You can continue tomorrow.",
      ),
      (
        ErrorCode.routineNotFound,
        <String, dynamic>{},
        'Diese Routine gibt es nicht.',
        "This routine doesn't exist.",
      ),
      (
        ErrorCode.routineLogNotFound,
        <String, dynamic>{},
        'Diesen Verlaufseintrag gibt es nicht.',
        "This history entry doesn't exist.",
      ),
      (
        ErrorCode.routineLogExists,
        {'logId': '6750a1b2c3d4e5f6a7b8c9d0'},
        'Dieser Termin ist schon eingetragen.',
        'This scheduled time is already recorded.',
      ),
      (
        ErrorCode.routineNameTaken,
        {'routineId': '6750a1b2c3d4e5f6a7b8c9d0'},
        'Eine Routine mit diesem Namen gibt es schon.',
        'You already have a routine with this name.',
      ),
      (
        ErrorCode.routineLimitReached,
        {'limit': 'routines', 'max': 50},
        'Du hast schon 50 Routinen. Lösche eine, bevor du eine neue anlegst.',
        'You already have 50 routines. Delete one before you add a new one.',
      ),
      (
        ErrorCode.routineLimitReached,
        {'limit': 'pauses', 'max': 20},
        'Diese Routine wurde schon zu oft pausiert.',
        'This routine has been paused too often.',
      ),
      (
        ErrorCode.routineLimitReached,
        {'limit': 'logs', 'max': 100},
        'Für heute sind bei dieser Routine keine weiteren Einträge möglich.',
        'No more history entries are possible for this routine today.',
      ),
    ]) {
      test('$code $details', () {
        expect(errorText(de, error(code, german, details)), german);
        expect(errorText(de, error(code, otherWords, details)), german);
        expect(errorText(de, error(code, '', details)), german);
        expect(errorText(en, error(code, german, details)), english);
      });
    }

    test('TOO_MANY_ATTEMPTS with the wait', () {
      final locked = error(
        ErrorCode.tooManyAttempts,
        'Zu viele Fehlversuche. Bitte versuche es in einigen Minuten erneut.',
        {'retryAfterSeconds': 180},
        429,
      );
      expect(
        errorText(de, locked),
        'Zu viele Fehlversuche. Bitte warte etwa 3 Minuten.',
      );
      expect(
        errorText(en, locked),
        'Too many failed tries. Please wait about 3 minutes.',
      );
    });

    test('FIELD_NOT_CORRECTABLE without a field: like an unknown code', () {
      final e = error(ErrorCode.fieldNotCorrectable, 'Das geht nicht.');
      expect(errorText(de, e), 'Das geht nicht.');
      expect(
        errorText(en, e),
        'Something went wrong (FIELD_NOT_CORRECTABLE). Please try again.',
      );
    });
  });

  group('server wording: German shows the message, English its own', () {
    // (code, details, every German text of backend and mock, German text
    // for an empty message, English)
    for (final (code, details, germanTexts, emptyGerman, english) in [
      (
        ErrorCode.invalidId,
        <String, dynamic>{},
        [
          'Diese Eintrag-ID ist ungültig.',
          'Diese Routinen-ID ist ungültig.',
          'Diese Verlaufseintrag-ID ist ungültig.',
        ],
        'Diese ID ist ungültig.',
        'This ID is not valid.',
      ),
      (
        ErrorCode.fileMissing,
        <String, dynamic>{},
        [
          'Bitte einen Text eingeben.',
          'Bitte eine Datei auswählen.',
          'Die Datei ist leer.',
          'Bitte eine Aufnahme mitschicken.',
        ],
        'Es wurde nichts mitgeschickt. Bitte versuche es noch einmal.',
        'Nothing was sent. Please try again.',
      ),
      (
        ErrorCode.duplicate,
        {'entryId': '6750a1b2c3d4e5f6a7b8c9d0', 'status': 'ready'},
        [
          'Diese Datei hast du schon hochgeladen.',
          'Diesen Text hast du schon importiert.',
        ],
        'Das ist schon vorhanden.',
        "You've already added this.",
      ),
      (
        ErrorCode.fileTooLarge,
        <String, dynamic>{},
        [
          'Die Datei ist größer als 10 MB.',
          'Die Aufnahme ist größer als 10 MB.',
        ],
        'Die Datei ist größer als 10 MB.',
        'The file is larger than 10 MB.',
      ),
      (
        ErrorCode.unsupportedFileType,
        <String, dynamic>{},
        [
          'Dieser Dateityp wird nicht unterstützt. Erlaubt sind JPEG, PNG, '
              'HEIC, WebP und PDF.',
          'Dieses Audioformat wird nicht unterstützt. Erlaubt sind M4A, 3GP, '
              'AMR, WAV, OGG, WebM, MP3 und FLAC.',
        ],
        'Dieser Dateityp wird nicht unterstützt.',
        "This file type isn't supported.",
      ),
      (
        ErrorCode.unreadable,
        <String, dynamic>{},
        [
          'Darauf ist kein lesbares Dokument zu erkennen. Versuche es mit '
              'einem schärferen Foto.',
          'Die Aufnahme lässt sich nicht abspielen.',
        ],
        'Das lässt sich nicht lesen. Bitte versuche es mit einem anderen '
            'Foto oder einer anderen Datei.',
        "This can't be read. Please try another photo or file.",
      ),
      (
        ErrorCode.modelUnavailable,
        <String, dynamic>{},
        [
          'Die Texterkennung ist gerade nicht erreichbar. Bitte versuche es '
              'später noch einmal.',
          'Die Suche ist gerade nicht erreichbar. Bitte versuche es später '
              'noch einmal.',
          'Die Suche wird gerade aktualisiert. Bitte versuche es in ein paar '
              'Minuten erneut.',
          'Die Spracherkennung ist gerade nicht erreichbar. Bitte später noch '
              'einmal versuchen.',
        ],
        'Der Dienst ist gerade nicht erreichbar. Bitte versuche es später '
            'noch einmal.',
        "This service isn't available right now. Please try again later.",
      ),
      (
        ErrorCode.routineLimitReached,
        {'limit': 'notes', 'max': 5},
        ['Das Limit für Routinen ist erreicht.'],
        'Das Limit für Routinen ist erreicht.',
        'The limit for routines is reached.',
      ),
    ]) {
      test(code, () {
        for (final german in germanTexts) {
          expect(errorText(de, error(code, german, details)), german);
          expect(errorText(en, error(code, german, details)), english);
        }
        expect(errorText(de, error(code, '', details)), emptyGerman);
        expect(errorText(de, error(code, '  ', details)), emptyGerman);
      });
    }
  });

  group('generic: German the message, English the code', () {
    for (final (code, details, german) in [
      (
        ErrorCode.invalidParameter,
        {'parameter': 'sort', 'value': 'name'},
        'Unbekannte Sortierung. Erlaubt sind documentDate und importedAt.',
      ),
      (
        ErrorCode.invalidRequest,
        <String, dynamic>{},
        'Die Anfrage ist zu groß oder unvollständig.',
      ),
      ('SOMETHING_NEW', <String, dynamic>{}, 'Etwas ganz Neues.'),
    ]) {
      test(code, () {
        expect(errorText(de, error(code, german, details)), german);
        expect(
          errorText(en, error(code, german, details)),
          'Something went wrong ($code). Please try again.',
        );
        expect(
          errorText(de, error(code, '', details)),
          'Da ist etwas schiefgegangen ($code). Bitte versuche es noch '
          'einmal.',
        );
      });
    }
  });

  group('app-only codes by details.cause', () {
    // The messages exactly as the app builds them.
    for (final (code, cause, german, english) in [
      (
        ErrorCode.networkError,
        ErrorCause.timeout,
        'Der Server antwortet nicht. Bitte später noch einmal versuchen.',
        'The server is not answering. Please try again later.',
      ),
      (
        ErrorCode.networkError,
        ErrorCause.offline,
        'Keine Verbindung zum Server. Bitte prüfe die Internetverbindung.',
        'No connection to the server. Please check your internet connection.',
      ),
      (
        ErrorCode.pickFailed,
        ErrorCause.accessDenied,
        'Kein Zugriff auf Kamera oder Fotos. Bitte in den Einstellungen des '
            'Geräts erlauben.',
        "No access to the camera or photos. Please allow it in the phone's "
            'settings.',
      ),
      (
        ErrorCode.pickFailed,
        ErrorCause.failed,
        'Die Auswahl hat nicht geklappt. Bitte noch einmal versuchen.',
        "Choosing didn't work. Please try again.",
      ),
      (
        ErrorCode.recordingFailed,
        ErrorCause.microphoneDenied,
        'Kein Zugriff auf das Mikrofon. Bitte in den Einstellungen des '
            'Geräts erlauben.',
        "No access to the microphone. Please allow it in the phone's "
            'settings.',
      ),
      (
        ErrorCode.recordingFailed,
        ErrorCause.start,
        'Die Aufnahme konnte nicht gestartet werden. Bitte noch einmal '
            'versuchen.',
        "The recording couldn't start. Please try again.",
      ),
      (
        ErrorCode.recordingFailed,
        ErrorCause.save,
        'Die Aufnahme konnte nicht gespeichert werden. Bitte noch einmal '
            'aufnehmen.',
        "The recording couldn't be saved. Please record again.",
      ),
    ]) {
      test('$code $cause', () {
        final e = error(code, german, {'cause': cause});
        expect(errorText(de, e), german);
        expect(errorText(de, error(code, '', {'cause': cause})), german);
        expect(errorText(en, e), english);
      });
    }

    test('without a cause (test fakes): German the message, English the '
        "code's usual text", () {
      for (final (code, english) in [
        (
          ErrorCode.networkError,
          'No connection to the server. Please check your internet '
              'connection.',
        ),
        (ErrorCode.pickFailed, "Choosing didn't work. Please try again."),
        (
          ErrorCode.recordingFailed,
          "The recording couldn't start. Please try again.",
        ),
        (ErrorCode.unexpectedResponse, 'Unexpected answer from the server.'),
      ]) {
        final e = error(code, 'Keine Verbindung zum Server.');
        expect(errorText(de, e), 'Keine Verbindung zum Server.');
        expect(errorText(en, e), english);
      }
    });

    // The real exceptions of HttpApiClient: German exactly their message.
    Future<ApiException> errorOf(MockClientHandler handler) async {
      final api = HttpApiClient(
        baseUrl: 'http://test.local:8080',
        client: MockClient(handler),
      );
      try {
        await api.getEntry(labReportId);
      } on ApiException catch (e) {
        return e;
      }
      fail('ApiException expected');
    }

    test('HttpApiClient: offline, timeout, incomplete, error page', () async {
      final cases = [
        (
          await errorOf((_) async => throw http.ClientException('offline')),
          'No connection to the server. Please check your internet '
              'connection.',
        ),
        (
          await errorOf((_) async => throw TimeoutException('slow')),
          'The server is not answering. Please try again later.',
        ),
        (
          await errorOf((_) async => http.Response('{"foo": 1}', 200)),
          "The server's answer is incomplete.",
        ),
        (
          await errorOf((_) async => http.Response('<html>Bad</html>', 502)),
          'Unexpected answer from the server (status 502).',
        ),
      ];
      for (final (e, english) in cases) {
        expect(errorText(de, e), e.message);
        expect(errorText(en, e), english);
      }
      expect(cases[2].$1.message, 'Die Antwort des Servers ist unvollständig.');
      expect(
        cases[3].$1.message,
        'Unerwartete Antwort vom Server (Status 502).',
      );
    });

    test('UNEXPECTED_RESPONSE of the question screen', () {
      final e = error(
        ErrorCode.unexpectedResponse,
        'Unerwartete Antwort des Servers.',
      );
      expect(errorText(de, e), 'Unerwartete Antwort des Servers.');
      expect(errorText(en, e), 'Unexpected answer from the server.');
    });

    // The upload page's own check of the chosen files: FILE_TOO_LARGE with
    // details.fileNames. The names go into the text in every language.
    test('FILE_TOO_LARGE with details.fileNames: one file, several', () {
      final one = error(
        ErrorCode.fileTooLarge,
        'riesig.pdf ist größer als 10 MB und wurde nicht übernommen.',
        {
          'fileNames': ['riesig.pdf'],
        },
      );
      expect(
        errorText(de, one),
        'riesig.pdf ist größer als 10 MB und wurde nicht übernommen.',
      );
      expect(
        errorText(en, one),
        'riesig.pdf is larger than 10 MB and was not added.',
      );
      final two = error(
        ErrorCode.fileTooLarge,
        '2 Dateien sind größer als 10 MB und wurden nicht übernommen: '
        'a.pdf, b.jpg.',
        {
          'fileNames': ['a.pdf', 'b.jpg'],
        },
      );
      expect(
        errorText(de, two),
        '2 Dateien sind größer als 10 MB und wurden nicht übernommen: '
        'a.pdf, b.jpg.',
      );
      expect(
        errorText(en, two),
        '2 files are larger than 10 MB and were not added: a.pdf, b.jpg.',
      );
    });

    test('FILE_TOO_LARGE with an empty details.fileNames: like the '
        "server's 413", () {
      final e = error(
        ErrorCode.fileTooLarge,
        'Die Datei ist größer als 10 MB.',
        {'fileNames': <String>[]},
      );
      expect(errorText(de, e), 'Die Datei ist größer als 10 MB.');
      expect(errorText(en, e), 'The file is larger than 10 MB.');
    });
  });

  group('field errors with reason, one backend text: the ARB text', () {
    // (field, reason, more details, German message of the backend on main,
    // English). WEAK_PASSWORD for newPassword, INVALID_REQUEST otherwise.
    const textRules = [
      'required',
      'wrong_type',
      'too_long',
      'control_characters',
      'invalid_format',
    ];
    const timeFormat = (
      'Uhrzeiten bitte im Format HH:MM angeben, z. B. 08:00.',
      'Please enter times as HH:MM, e.g. 08:00.',
    );
    const dateFormat = (
      'Das Datum muss im Format JJJJ-MM-TT angegeben werden.',
      'Please enter the date as YYYY-MM-DD.',
    );
    final rows = <(String, String, Map<String, dynamic>, String, String)>[
      (
        'schedule.colour',
        'unknown_field',
        {},
        'Unbekanntes Feld: schedule.colour.',
        'Unknown field: schedule.colour.',
      ),
      (
        'colour',
        'unknown_field',
        {},
        'Unbekanntes Feld: colour.',
        'Unknown field: colour.',
      ),
      (
        'createdAt',
        'not_allowed',
        {},
        'Das Feld createdAt kann nicht geändert werden.',
        "The field createdAt can't be changed.",
      ),
      (
        'status',
        'not_allowed',
        {},
        'Das Feld status kann nicht geändert werden.',
        "The field status can't be changed.",
      ),
      (
        'mode',
        'unknown_value',
        {},
        'Unbekannter Modus. Erlaubt sind wait und background.',
        'Unknown mode. Allowed are wait and background.',
      ),
      (
        'text',
        'invalid_format',
        {},
        'Der Text ist kein gültiges UTF-8.',
        'The text is not valid UTF-8.',
      ),
      for (final reason in ['unknown_value', 'wrong_type'])
        (
          'module',
          reason,
          {'value': 'garden'},
          'Unbekanntes Modul. Im Prototyp gibt es nur health.',
          'Unknown module. So far there is only health.',
        ),
      (
        'audio',
        'too_many',
        {'max': 1},
        'Bitte genau eine Aufnahme mitschicken.',
        'Please send exactly one recording.',
      ),
      for (final reason in ['required', 'wrong_type'])
        (
          'type',
          reason,
          {},
          'Der Typ muss ein Text sein.',
          'The type must be a text.',
        ),
      (
        'documentDate',
        'wrong_type',
        {'value': 20261014},
        'Das Dokumentdatum muss im Format JJJJ-MM-TT angegeben werden.',
        'Please enter the document date as YYYY-MM-DD.',
      ),
      (
        'issuer',
        'wrong_type',
        {'value': 5},
        'Die Quelle muss ein Text oder null sein.',
        'The issuer must be a text or empty.',
      ),
      (
        'facts',
        'required',
        {},
        'Jede Info braucht eine id.',
        'Each detail needs an id.',
      ),
      (
        'facts',
        'duplicate',
        {'factId': 'f2'},
        'Die Info f2 kommt mehrfach vor.',
        'The detail f2 appears more than once.',
      ),
      (
        'facts',
        'no_change',
        {'factId': 'f2'},
        'Die Info f2 enthält keine Änderung.',
        'The detail f2 has no change.',
      ),
      (
        'facts.f1.value',
        'wrong_type',
        {'value': 5},
        'Der Wert muss ein Text sein.',
        'The value must be a text.',
      ),
      (
        'facts.f1.unit',
        'wrong_type',
        {'value': 5},
        'Die Einheit muss ein Text oder null sein.',
        'The unit must be a text or empty.',
      ),
      for (final reason in textRules)
        (
          'displayName',
          reason,
          {if (reason == 'too_long') 'max': 50},
          'Der Anzeigename muss 1 bis 50 Zeichen lang sein.',
          'Your name must be 1 to 50 characters long.',
        ),
      for (final reason in ['required', 'wrong_type', 'unknown_value'])
        (
          'timeZone',
          reason,
          {if (reason == 'unknown_value') 'value': 'Mars/Olympus'},
          'Unbekannte Zeitzone.',
          'Unknown time zone.',
        ),
      for (final reason in textRules)
        (
          'version',
          reason,
          {if (reason == 'too_long') 'max': 100},
          'Bitte die Version des Hinweises schicken.',
          'Please send the version of the notice.',
        ),
      (
        'newPassword',
        'too_short',
        {'min': 10},
        'Das neue Passwort muss mindestens 10 Zeichen lang sein.',
        'The new password must have at least 10 characters.',
      ),
      (
        'newPassword',
        'too_long',
        {'max': 72},
        'Das neue Passwort ist zu lang. Erlaubt sind höchstens 72 Byte, '
            'Umlaute zählen doppelt.',
        'The new password is too long. It can have at most 72 bytes; '
            'letters like ä count twice.',
      ),
      (
        'newPassword',
        'no_change',
        {},
        'Das neue Passwort muss sich vom bisherigen unterscheiden.',
        'The new password must be different from the current one.',
      ),
      for (final reason in textRules)
        (
          'name',
          reason,
          {if (reason == 'too_long') 'max': 60},
          'Der Name muss 1 bis 60 Zeichen lang sein.',
          'The name must be 1 to 60 characters long.',
        ),
      for (final reason in ['wrong_type', 'out_of_range'])
        (
          'amount',
          reason,
          {if (reason == 'out_of_range') 'max': 100000, 'value': 0},
          'Die Menge muss größer als 0 und höchstens 100.000 sein.',
          'The amount must be more than 0 and at most 100,000.',
        ),
      (
        'amount',
        'not_allowed',
        {'value': 2},
        'Ausgelassene Termine haben keine Menge.',
        'Skipped times have no amount.',
      ),
      (
        'unit',
        'wrong_type',
        {'value': 5},
        'Die Einheit muss ein Text sein.',
        'The unit must be a text.',
      ),
      for (final reason in ['too_long', 'control_characters', 'invalid_format'])
        (
          'unit',
          reason,
          {if (reason == 'too_long') 'max': 20},
          'Die Einheit darf höchstens 20 Zeichen lang sein.',
          'The unit can have at most 20 characters.',
        ),
      (
        'unit',
        'requires_amount',
        {'value': 'ml'},
        'Eine Einheit braucht eine Menge.',
        'A unit needs an amount.',
      ),
      for (final reason in ['required', 'wrong_type'])
        (
          'schedule',
          reason,
          {},
          'Bitte einen Rhythmus angeben.',
          'Please choose a schedule.',
        ),
      for (final reason in ['required', 'wrong_type', 'unknown_value'])
        (
          'schedule.frequency',
          reason,
          {},
          'Unbekannter Rhythmus.',
          'Unknown schedule.',
        ),
      (
        'schedule.weekdays',
        'not_allowed',
        {},
        'Dieses Feld passt nicht zum gewählten Rhythmus.',
        "This field doesn't fit the chosen schedule.",
      ),
      for (final max in [23, 365, 52])
        (
          'schedule.interval',
          'out_of_range',
          {'min': 1, 'max': max, 'value': max + 1},
          'Das Intervall muss zwischen 1 und $max liegen.',
          'The interval must be between 1 and $max.',
        ),
      for (final field in ['schedule.windowStart', 'schedule.windowEnd'])
        for (final reason in ['required', 'wrong_type', 'invalid_format'])
          (field, reason, {}, timeFormat.$1, timeFormat.$2),
      (
        'schedule.windowEnd',
        'before_start',
        {'value': '07:00'},
        'Das Ende des Zeitfensters muss nach dem Beginn liegen.',
        'The time window must end after it starts.',
      ),
      for (final reason in ['wrong_type', 'invalid_format'])
        ('schedule.times', reason, {}, timeFormat.$1, timeFormat.$2),
      (
        'schedule.times',
        'required',
        {},
        'Bitte mindestens eine Uhrzeit angeben.',
        'Please add at least one time.',
      ),
      (
        'schedule.times',
        'too_many',
        {'max': 24},
        'Höchstens 24 Uhrzeiten pro Tag.',
        'At most 24 times per day.',
      ),
      (
        'schedule.times',
        'duplicate',
        {'value': '08:00'},
        'Jede Uhrzeit nur einmal.',
        'Each time only once.',
      ),
      (
        'schedule.weekdays',
        'required',
        {},
        'Bitte mindestens einen Wochentag wählen.',
        'Please choose at least one day.',
      ),
      (
        'schedule.weekdays',
        'unknown_value',
        {'value': 'monday'},
        'Unbekannter Wochentag.',
        'Unknown day.',
      ),
      (
        'schedule.weekdays',
        'duplicate',
        {'value': 'mon'},
        'Jeden Wochentag nur einmal.',
        'Each day only once.',
      ),
      for (final field in ['startDate', 'endDate', 'until'])
        for (final reason in ['required', 'wrong_type', 'invalid_format'])
          (field, reason, {}, dateFormat.$1, dateFormat.$2),
      for (final field in ['startDate', 'endDate', 'until'])
        (
          field,
          'out_of_range',
          {'min': 2000, 'max': 2099, 'value': '2100-01-01'},
          'Das Datum muss zwischen 2000 und 2099 liegen.',
          'The date must be between 2000 and 2099.',
        ),
      (
        'endDate',
        'before_start',
        {'value': '2026-01-01'},
        'Das Enddatum darf nicht vor dem Startdatum liegen.',
        "The end date can't be before the start date.",
      ),
      (
        'startDate',
        'before_start',
        {'value': '2027-01-01'},
        'Das Startdatum darf nicht nach dem Enddatum liegen.',
        "The start date can't be after the end date.",
      ),
      for (final reason in ['required', 'wrong_type'])
        (
          'alarm',
          reason,
          {},
          'Der Wecker muss an oder aus sein.',
          'The alarm must be on or off.',
        ),
      (
        'until',
        'before_start',
        {'value': '2026-01-01'},
        'Das Ende der Pause darf nicht vor heute liegen.',
        "The pause can't end before today.",
      ),
      for (final reason in ['required', 'wrong_type', 'unknown_value'])
        ('status', reason, {}, 'Unbekannter Status.', 'Unknown status.'),
      for (final reason in ['required', 'wrong_type', 'unknown_value'])
        ('source', reason, {}, 'Unbekannte Herkunft.', 'Unknown source.'),
      for (final field in ['dueAt', 'takenAt'])
        for (final reason in ['wrong_type', 'invalid_format'])
          (
            field,
            reason,
            {},
            'Bitte einen gültigen Zeitpunkt angeben.',
            'Please enter a valid time.',
          ),
      (
        'dueAt',
        'unknown_value',
        {'value': '2026-12-01T09:00:00Z'},
        'Zu diesem Zeitpunkt ist kein Termin der Routine geplant.',
        'Nothing is scheduled for this routine at this time.',
      ),
      (
        'dueAt',
        'in_future',
        {'value': '2099-12-01T09:00:00Z'},
        'Termine in der Zukunft können noch nicht eingetragen werden.',
        "Future times can't be recorded yet.",
      ),
      (
        'takenAt',
        'in_future',
        {'value': '2099-12-01T09:00:00Z'},
        'Der Zeitpunkt darf nicht in der Zukunft liegen.',
        "The time can't be in the future.",
      ),
    ];

    for (final (field, reason, extra, german, english) in rows) {
      test('$field $reason ${extra.isEmpty ? '' : extra}', () {
        final code = field == 'newPassword'
            ? ErrorCode.weakPassword
            : ErrorCode.invalidRequest;
        ApiException e(String message) =>
            fieldError(field, reason, message, extra: extra, code: code);
        expect(errorText(de, e(german)), german);
        // From the ARB file, not the message.
        expect(errorText(de, e(otherWords)), german);
        expect(errorText(en, e(german)), english);
      });
    }
  });

  group('field errors with reason, several backend texts: German the '
      'message', () {
    // (field, reason, details and German message as the backend sends
    // them, English text of the field)
    for (final (field, reason, extra, german, english) in [
      (
        'type',
        'unknown_value',
        <String, dynamic>{'value': 'x_ray'},
        'Unbekannter Typ. Erlaubt sind doctor_letter, lab_report, '
            'prescription, other.',
        'Unknown type.',
      ),
      (
        'documentDate',
        'invalid_format',
        {'value': '14.10.2026'},
        'Das Dokumentdatum muss im Format JJJJ-MM-TT angegeben werden.',
        'Please check the document date.',
      ),
      (
        'documentDate',
        'invalid_format',
        {'value': '2026-02-30'},
        'Das Dokumentdatum ist kein gültiges Kalenderdatum.',
        'Please check the document date.',
      ),
      (
        'facts',
        'wrong_type',
        <String, dynamic>{},
        '"facts" muss eine Liste sein.',
        'Please check the details.',
      ),
      (
        'facts',
        'wrong_type',
        <String, dynamic>{},
        'Jede Info muss ein Objekt sein.',
        'Please check the details.',
      ),
      // null: without the value; empty: with it.
      (
        'facts.f1.value',
        'required',
        <String, dynamic>{},
        'Der Wert muss ein Text sein.',
        'The value must be a text.',
      ),
      (
        'facts.f1.value',
        'required',
        {'value': ' '},
        'Der Wert darf nicht leer sein.',
        "The value can't be empty.",
      ),
      (
        'schedule.weekdays',
        'wrong_type',
        {'value': 'mon'},
        'Bitte mindestens einen Wochentag wählen.',
        'Please check the schedule.',
      ),
      (
        'schedule.weekdays',
        'wrong_type',
        {'value': 1},
        'Unbekannter Wochentag.',
        'Please check the schedule.',
      ),
      // Without min and max, although the message names the limit.
      (
        'schedule.interval',
        'required',
        <String, dynamic>{},
        'Das Intervall muss zwischen 1 und 23 liegen.',
        'Please check the schedule.',
      ),
      (
        'schedule.interval',
        'wrong_type',
        {'value': 1.5},
        'Das Intervall muss zwischen 1 und 365 liegen.',
        'Please check the schedule.',
      ),
    ]) {
      test('$field $reason: $german', () {
        final e = fieldError(field, reason, german, extra: extra);
        expect(errorText(de, e), german);
        expect(errorText(en, e), english);
      });
    }

    test('WEAK_PASSWORD with another problem: no reason', () {
      final e = fieldError(
        'newPassword',
        null,
        'Das neue Passwort ist nicht sicher genug.',
        code: ErrorCode.weakPassword,
      );
      expect(errorText(de, e), 'Das neue Passwort ist nicht sicher genug.');
      expect(errorText(en, e), 'Please choose a different new password.');
      expect(
        errorText(de, fieldError('newPassword', null, '')),
        'Das neue Passwort ist nicht sicher genug.',
      );
    });
  });

  group('field errors without reason (mock, older backend)', () {
    // (field, details, German message, English text of the field)
    for (final (field, extra, german, english) in [
      (
        'mode',
        <String, dynamic>{},
        'Unbekannter Modus.',
        'Unknown mode. '
            'Allowed are wait and background.',
      ),
      (
        'text',
        <String, dynamic>{},
        'Der Text ist kein gültiges UTF-8.',
        'The text is not valid UTF-8.',
      ),
      (
        'module',
        {'value': 'garden'},
        'Unbekanntes Modul.',
        'Unknown module. So far there is only health.',
      ),
      (
        'audio',
        <String, dynamic>{},
        'Bitte genau eine Aufnahme mitschicken.',
        'Please send exactly one recording.',
      ),
      (
        'type',
        <String, dynamic>{},
        'Der Typ muss ein Text sein.',
        'Unknown '
            'type.',
      ),
      (
        'documentDate',
        {'value': '2026-02-30'},
        'Das Dokumentdatum ist kein gültiges Kalenderdatum.',
        'Please check the document date.',
      ),
      (
        'issuer',
        {'value': 5},
        'Die Quelle muss ein Text oder null sein.',
        'The issuer must be a text or empty.',
      ),
      (
        'facts',
        <String, dynamic>{},
        'Jede Info braucht eine id.',
        'Please check the details.',
      ),
      (
        'facts.f1.value',
        <String, dynamic>{},
        'Der Wert muss ein Text sein.',
        'The value must be a text.',
      ),
      (
        'facts.f1.value',
        {'value': ''},
        'Der Wert darf nicht leer sein.',
        "The value can't be empty.",
      ),
      (
        'facts.f1.unit',
        {'value': 5},
        'Die Einheit muss ein Text oder null sein.',
        'The unit must be a text or empty.',
      ),
      (
        'displayName',
        <String, dynamic>{},
        'Der Anzeigename muss 1 bis 50 Zeichen lang sein.',
        'Your name must be 1 to 50 characters long.',
      ),
      (
        'timeZone',
        {'value': 'Mars/Olympus'},
        'Unbekannte Zeitzone.',
        'Unknown time zone.',
      ),
      (
        'version',
        <String, dynamic>{},
        'Bitte die Version des Hinweises schicken.',
        'Please send the version of the notice.',
      ),
      (
        'name',
        <String, dynamic>{},
        'Der Name muss 1 bis 60 Zeichen lang sein.',
        'The name must be 1 to 60 characters long.',
      ),
      (
        'amount',
        {'value': 0},
        'Die Menge muss größer als 0 und höchstens 100.000 sein.',
        'The amount must be more than 0 and at most 100,000.',
      ),
      (
        'unit',
        <String, dynamic>{},
        'Die Einheit darf höchstens 20 Zeichen lang sein.',
        'Please check the unit.',
      ),
      (
        'schedule',
        <String, dynamic>{},
        'Bitte einen Rhythmus angeben.',
        'Please check the schedule.',
      ),
      (
        'schedule.times',
        <String, dynamic>{},
        'Jede Uhrzeit nur einmal.',
        'Please check the schedule.',
      ),
      (
        'schedule.interval',
        <String, dynamic>{},
        'Das Intervall muss zwischen 1 und 23 liegen.',
        'Please check the schedule.',
      ),
      for (final field in ['startDate', 'endDate', 'until'])
        (
          field,
          <String, dynamic>{},
          'Das Datum muss im Format JJJJ-MM-TT angegeben werden.',
          'Please check the date.',
        ),
      (
        'status',
        <String, dynamic>{},
        'Unbekannter Status.',
        'Unknown '
            'status.',
      ),
      (
        'source',
        <String, dynamic>{},
        'Unbekannte Herkunft.',
        'Unknown '
            'source.',
      ),
      for (final field in ['dueAt', 'takenAt'])
        (
          field,
          <String, dynamic>{},
          'Bitte einen gültigen Zeitpunkt angeben.',
          'Please enter a valid time.',
        ),
    ]) {
      test('$field: $german', () {
        final e = fieldError(field, null, german, extra: extra);
        expect(errorText(de, e), german);
        expect(errorText(en, e), english);
      });
    }

    test('WEAK_PASSWORD of an older backend: no details at all', () {
      final e = error(
        ErrorCode.weakPassword,
        'Das neue Passwort muss mindestens 10 Zeichen lang sein.',
        {},
        400,
      );
      expect(
        errorText(de, e),
        'Das neue Passwort muss mindestens 10 Zeichen lang sein.',
      );
      expect(errorText(en, e), 'Please choose a different new password.');
    });

    test('a reason the app does not know: like without reason', () {
      final e = fieldError(
        'name',
        'too_colourful',
        'Der Name ist zu bunt.',
        extra: {'max': 3},
      );
      expect(errorText(de, e), 'Der Name ist zu bunt.');
      expect(errorText(en, e), 'The name must be 1 to 60 characters long.');
    });

    test('a field the app does not know: like an unknown code', () {
      final e = fieldError('colour', null, 'Unbekanntes Feld: colour.');
      expect(errorText(de, e), 'Unbekanntes Feld: colour.');
      expect(
        errorText(en, e),
        'Something went wrong (INVALID_REQUEST). Please try again.',
      );
      final withReason = fieldError(
        'colour',
        'too_long',
        'Die Farbe ist zu lang.',
      );
      expect(errorText(de, withReason), 'Die Farbe ist zu lang.');
      expect(
        fieldErrorText(en, 'colour', 'too_long', const {}, message: 'x'),
        isNull,
      );
    });

    test('an empty message: the German text of the field', () {
      expect(
        errorText(de, fieldError('name', null, '')),
        'Der Name muss 1 bis 60 Zeichen lang sein.',
      );
      expect(
        errorText(de, fieldError('schedule.interval', 'required', '')),
        'Bitte den Rhythmus prüfen.',
      );
    });
  });

  group('entryErrorText: one fixed text per code, whatever the message', () {
    // (code, German as backend and mock send it, English)
    for (final (code, german, english) in [
      (
        ErrorCode.unreadable,
        'Darauf ist kein lesbares Dokument zu erkennen. Versuche es mit '
            'einem schärferen Foto.',
        'No readable document found. Try a sharper photo.',
      ),
      (
        ErrorCode.extractionFailed,
        'Das Dokument konnte nicht ausgelesen werden. Bitte versuche es noch '
            'einmal.',
        "The document couldn't be read. Please try again.",
      ),
      (
        ErrorCode.modelUnavailable,
        'Die Texterkennung ist gerade nicht erreichbar. Bitte versuche es '
            'später noch einmal.',
        "Text recognition isn't available right now. Please try again later.",
      ),
      (
        ErrorCode.internalError,
        'Da ist im Backend etwas schiefgegangen. Bitte versuche es später '
            'noch einmal.',
        'Something went wrong on the server. Please try again later.',
      ),
    ]) {
      test(code, () {
        for (final message in [german, otherWords, '']) {
          final e = EntryError(code: code, message: message);
          expect(entryErrorText(de, e), german);
          expect(entryErrorText(en, e), english);
        }
      });
    }

    test('an unknown code: German the message, English the code', () {
      const e = EntryError(code: 'SOMETHING_NEW', message: 'Etwas ganz Neues.');
      expect(entryErrorText(de, e), 'Etwas ganz Neues.');
      expect(
        entryErrorText(en, e),
        'Something went wrong (SOMETHING_NEW). Please try again.',
      );
    });
  });

  group('TOO_MANY_ATTEMPTS is one message', () {
    test('the whole text with the wait stands in one entry of each ARB', () {
      for (final (file, start, wait) in [
        ('app_de.arb', 'Zu viele Fehlversuche.', '{minutes} Minuten.'),
        ('app_en.arb', 'Too many failed tries.', '{minutes} minutes.'),
      ]) {
        final arb = jsonDecode(
          io.File('lib/l10n/$file').readAsStringSync(),
        ) as Map<String, dynamic>;
        expect(
          arb.values.whereType<String>().where(
            (text) => text.contains(start) && text.contains(wait),
          ),
          hasLength(1),
          reason: file,
        );
      }
    });

    String textFor(AppLocalizations l, int? seconds) => errorText(
      l,
      ApiException(
        code: ErrorCode.tooManyAttempts,
        message: 'Servertext',
        details: {'retryAfterSeconds': ?seconds},
      ),
    );

    // With the wait, „in einigen Minuten“ would say it twice, and wrongly for
    // one minute.
    test('German', () {
      const start = 'Zu viele Fehlversuche.';
      expect(
        textFor(de, null),
        '$start Bitte versuche es in einigen Minuten erneut.',
      );
      expect(textFor(de, 0), '$start Bitte warte etwa 1 Minute.');
      expect(textFor(de, 1), '$start Bitte warte etwa 1 Minute.');
      expect(textFor(de, 59), '$start Bitte warte etwa 1 Minute.');
      expect(textFor(de, 60), '$start Bitte warte etwa 1 Minute.');
      expect(textFor(de, 61), '$start Bitte warte etwa 2 Minuten.');
      expect(textFor(de, 900), '$start Bitte warte etwa 15 Minuten.');
    });

    test('English', () {
      const start = 'Too many failed tries.';
      expect(textFor(en, null), '$start Please try again in a few minutes.');
      expect(textFor(en, 0), '$start Please wait about 1 minute.');
      expect(textFor(en, 1), '$start Please wait about 1 minute.');
      expect(textFor(en, 59), '$start Please wait about 1 minute.');
      expect(textFor(en, 60), '$start Please wait about 1 minute.');
      expect(textFor(en, 61), '$start Please wait about 2 minutes.');
      expect(textFor(en, 900), '$start Please wait about 15 minutes.');
    });
  });
}

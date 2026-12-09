// The field errors of the mock outside the routines (those are in
// mock_routines_test): details.reason as in docs/API.md, "Reasons for field
// errors", and the German text on the screen is the message as before the
// mock had reasons. Where the backend's text differs from the mock's, the
// mock sends no reason.
import 'package:flutter_test/flutter_test.dart';
import 'package:lifelog/api/api_exception.dart';
import 'package:lifelog/api/mock_api_client.dart';
import 'package:lifelog/l10n/error_texts.dart';

import '../helpers.dart';

typedef Call = Future<Object?> Function(MockApiClient mock);

Future<ApiException> errorOf(Future<Object?> call) async {
  try {
    await call;
  } on ApiException catch (e) {
    return e;
  }
  throw StateError('no error');
}

/// A correction of the lab report.
Call correction(Map<String, dynamic> body) =>
    (mock) => mock.correctWithJson(labReportId, body);

/// A correction of its facts.
Call facts(Object? list) => correction({'facts': list});

void check(
  String title,
  Call call,
  String message,
  Map<String, Object?> details, {
  String code = ErrorCode.invalidRequest,
}) => test(title, () async {
  final error = await errorOf(call(fastMock()));
  expect(error.httpStatus, 400);
  expect(error.code, code);
  expect(error.message, message);
  expect(error.details, details);
  expect(errorText(de, error), message, reason: 'shown in German');
  expect(errorText(en, error), isNot(message), reason: 'shown in English');
});

void main() {
  group('corrections (3.5)', () {
    check(
      'unknown field',
      correction({'color': 'rot'}),
      'Unbekanntes Feld: color.',
      {'field': 'color', 'reason': 'unknown_field'},
    );
    check(
      'unknown type',
      correction({'type': 'recipe'}),
      'Unbekannter Typ. Erlaubt sind doctor_letter, lab_report, '
          'prescription, other.',
      {'field': 'type', 'reason': 'unknown_value', 'value': 'recipe'},
    );
    check(
      'document date in the wrong format',
      correction({'documentDate': '15.10.2026'}),
      'Das Dokumentdatum muss im Format JJJJ-MM-TT angegeben werden.',
      {
        'field': 'documentDate',
        'reason': 'invalid_format',
        'value': '15.10.2026',
      },
    );
    check(
      'document date not in the calendar',
      correction({'documentDate': '2026-02-30'}),
      'Das Dokumentdatum ist kein gültiges Kalenderdatum.',
      {
        'field': 'documentDate',
        'reason': 'invalid_format',
        'value': '2026-02-30',
      },
    );
    check(
      'document date not a text',
      correction({'documentDate': 2026}),
      'Das Dokumentdatum muss im Format JJJJ-MM-TT angegeben werden.',
      {'field': 'documentDate', 'reason': 'wrong_type', 'value': 2026},
    );
    check(
      'issuer not a text',
      correction({'issuer': 5}),
      'Die Quelle muss ein Text oder null sein.',
      {'field': 'issuer', 'reason': 'wrong_type', 'value': 5},
    );
    check('facts not a list', facts('f1'), '"facts" muss eine Liste sein.', {
      'field': 'facts',
      'reason': 'wrong_type',
    });
    check(
      'fact not an object',
      facts(['f1']),
      'Jede Info muss ein Objekt '
          'sein.',
      {'field': 'facts', 'reason': 'wrong_type'},
    );
    check(
      'fact without id',
      facts([
        {'value': '1'},
      ]),
      'Jede Info braucht eine id.',
      {'field': 'facts', 'reason': 'required'},
    );
    check(
      'fact twice',
      facts([
        {'id': 'f1', 'value': '1'},
        {'id': 'f1', 'value': '2'},
      ]),
      'Die Info f1 kommt mehrfach vor.',
      {'field': 'facts', 'reason': 'duplicate', 'factId': 'f1'},
    );
    check(
      'fact without a change',
      facts([
        {'id': 'f1'},
      ]),
      'Die Info f1 enthält keine Änderung.',
      {'field': 'facts', 'reason': 'no_change', 'factId': 'f1'},
    );
    check(
      'unknown field of a fact',
      facts([
        {'id': 'f1', 'color': 'rot'},
      ]),
      'Unbekanntes Feld: facts.f1.color.',
      {'field': 'facts.f1.color', 'reason': 'unknown_field'},
    );
    check(
      'value null',
      facts([
        {'id': 'f1', 'value': null},
      ]),
      'Der Wert muss ein Text sein.',
      {'field': 'facts.f1.value', 'reason': 'required'},
    );
    check(
      'value not a text',
      facts([
        {'id': 'f1', 'value': 14},
      ]),
      'Der Wert muss ein Text sein.',
      {'field': 'facts.f1.value', 'reason': 'wrong_type', 'value': 14},
    );
    check(
      'value empty',
      facts([
        {'id': 'f1', 'value': ' '},
      ]),
      'Der Wert darf nicht leer sein.',
      {'field': 'facts.f1.value', 'reason': 'required', 'value': ' '},
    );
    check(
      'unit not a text',
      facts([
        {'id': 'f1', 'unit': 5},
      ]),
      'Die Einheit muss ein Text oder null sein.',
      {'field': 'facts.f1.unit', 'reason': 'wrong_type', 'value': 5},
    );
  });

  group('account (3.13–3.15)', () {
    const name = 'Der Anzeigename muss 1 bis 50 Zeichen lang sein.';
    check('display name empty', (mock) => mock.updateDisplayName(' '), name, {
      'field': 'displayName',
      'reason': 'required',
    });
    check(
      'display name too long',
      (mock) => mock.updateDisplayName('x' * 51),
      name,
      {'field': 'displayName', 'reason': 'too_long', 'max': 50},
    );
    check(
      'display name with a line break',
      (mock) => mock.updateDisplayName('Max\nMuster'),
      name,
      {'field': 'displayName', 'reason': 'control_characters'},
    );

    check(
      'unknown time zone',
      (mock) => mock.updateTimeZone('Europe/Atlantis'),
      'Unbekannte Zeitzone.',
      {
        'field': 'timeZone',
        'reason': 'unknown_value',
        'value': 'Europe/Atlantis',
      },
    );

    const version = 'Bitte die Version des Hinweises schicken.';
    check('consent empty', (mock) => mock.recordConsent(''), version, {
      'field': 'version',
      'reason': 'required',
    });
    check(
      'consent too long',
      (mock) => mock.recordConsent('1' * 101),
      version,
      {'field': 'version', 'reason': 'too_long', 'max': 100},
    );

    for (final (title, password, message, rule) in [
      (
        'too short',
        'kurz',
        'Das neue Passwort muss mindestens 10 Zeichen lang sein.',
        {'reason': 'too_short', 'min': 10},
      ),
      (
        'too long',
        'ä' * 37,
        'Das neue Passwort ist zu lang. Erlaubt sind höchstens 72 Byte, '
            'Umlaute zählen doppelt.',
        {'reason': 'too_long', 'max': 72},
      ),
      (
        'unchanged',
        MockApiClient.mockAdminPassword,
        'Das neue Passwort muss sich vom bisherigen unterscheiden.',
        {'reason': 'no_change'},
      ),
    ]) {
      check(
        'new password $title',
        (mock) =>
            mock.changePassword(MockApiClient.mockAdminPassword, password),
        message,
        {'field': 'newPassword', ...rule},
        code: ErrorCode.weakPassword,
      );
    }
  });

  group('no reason where it would change the German text', () {
    for (final (title, call) in <(String, Call)>[
      (
        'upload',
        (mock) =>
            mock.upload(testPdf('a.pdf').bytes, 'a.pdf', module: 'garden'),
      ),
      ('text', (mock) => mock.importText('Text', module: 'garden')),
      ('question', (mock) => mock.ask('Hämoglobin', module: 'garden')),
    ]) {
      check('unknown module: $title', call, 'Unbekanntes Modul.', {
        'field': 'module',
        'value': 'garden',
      });
    }
    check(
      'a module without types',
      (mock) => mock.importText('Text', module: 'sport'),
      'In diesem Modul ist noch kein Import möglich.',
      {'field': 'module', 'value': 'sport'},
    );
    const types =
        'Unbekannter Typ. Erlaubt sind doctor_letter, lab_report, '
        'prescription, other.';
    check('type null', correction({'type': null}), types, {'field': 'type'});
    check('type not a text', correction({'type': 5}), types, {
      'field': 'type',
      'value': 5,
    });
  });
}

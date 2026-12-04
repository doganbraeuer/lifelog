// Accept-Language: the app sends its language with every request
// (docs/API.md, "Language of a request"), also from the background isolate
// of the reminder buttons. All tokens here are dummies.
import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:lifelog/api/http_api_client.dart';
import 'package:lifelog/reminders/reminder_action.dart';
import 'package:lifelog/reminders/reminder_plan.dart';
import 'package:lifelog/session/session_store.dart';

import '../helpers.dart';
import 'http_api_client_test.dart' show testBase;
import 'http_auth_test.dart' show anyEndpoint, dummyToken, protectedCalls;

/// Records every request and answers like the backend.
class _Recorder {
  final requests = <http.BaseRequest>[];

  late final client = MockClient((request) {
    requests.add(request);
    return anyEndpoint(request);
  });

  /// `Accept-Language` of every request so far.
  List<String?> get languages => [
    for (final request in requests) request.headers['Accept-Language'],
  ];
}

void main() {
  group('HttpApiClient', () {
    late _Recorder recorder;
    late String language;
    late HttpApiClient api;

    setUp(() {
      recorder = _Recorder();
      language = 'de';
      api = HttpApiClient(
        baseUrl: testBase,
        client: recorder.client,
        language: () => language,
      )..useToken(dummyToken);
    });

    test('GET, JSON POST, multipart and the original file', () async {
      await api.listEntries(module: 'health');
      await api.ask('Wie war der Wert?', module: 'health');
      await api.upload(testPdf('a.pdf').bytes, 'a.pdf', module: 'health');
      await api.getFile(labReportId);

      expect(recorder.requests.map((r) => r.method), [
        'GET',
        'POST',
        'POST',
        'GET',
      ]);
      expect(recorder.languages, ['de', 'de', 'de', 'de']);
      // The multipart request still has its own content type.
      expect(
        recorder.requests[2].headers['content-type'],
        startsWith('multipart/form-data'),
      );
      // A JSON request has its content type and the token as before.
      expect(
        recorder.requests[1].headers['Content-Type'],
        'application/json; charset=utf-8',
      );
      expect(
        recorder.requests[1].headers['Authorization'],
        'Bearer $dummyToken',
      );
    });

    test(
      'every endpoint, also /status and the login without a token',
      () async {
        for (final MapEntry(key: name, value: call) in protectedCalls.entries) {
          recorder.requests.clear();
          await call(api);
          expect(recorder.languages, isNotEmpty, reason: name);
          expect(recorder.languages, everyElement('de'), reason: name);
        }

        recorder.requests.clear();
        api.useToken(null);
        await api.getStatus();
        await api.login('tester01', 'dummy-password-1');
        expect(recorder.languages, ['de', 'de']);
        expect(recorder.requests.first.headers['Authorization'], isNull);
      },
    );

    test('a new language applies from the next request on', () async {
      await api.listEntries(module: 'health');
      language = 'en';
      await api.listEntries(module: 'health');
      await api.transcribe(testM4a(), 'note.m4a');
      expect(recorder.languages, ['de', 'en', 'en']);
    });

    test('without a language function: no header (as before)', () async {
      final plain = HttpApiClient(baseUrl: testBase, client: recorder.client)
        ..useToken(dummyToken);
      await plain.listEntries(module: 'health');
      await plain.upload(testPdf('a.pdf').bytes, 'a.pdf', module: 'health');
      expect(recorder.languages, [null, null]);
    });
  });

  group('the reminder buttons in the background', () {
    final tap = ReminderTap(
      module: 'health',
      routineId: '6740f1a2b3c4d5e6f7a8b9c0',
      dueAt: DateTime.utc(2026, 11, 4, 7),
      actionId: reminderActionDone,
      notificationId: 4711,
    );

    Future<_Recorder> press({
      required MemoryDisplaySettingsStore displayStore,
      required List<Locale> deviceLocales,
    }) async {
      final recorder = _Recorder();
      final createApi = await backgroundApiFactory(
        baseUrl: testBase,
        store: displayStore,
        deviceLocales: deviceLocales,
        client: recorder.client,
      );
      final logged = await logFromReminderButton(
        tap,
        store: FakeSessionStore(
          StoredSession(token: dummyToken, expiresAt: farFuture),
        ),
        createApi: createApi,
        reminders: FakeReminders(),
        modules: const ['health'],
        now: mockNow,
        isIOS: false,
      );
      expect(logged, isTrue);
      return recorder;
    }

    test('the stored language, not the phone\'s', () async {
      final recorder = await press(
        displayStore: MemoryDisplaySettingsStore(
          jsonEncode({'iconSize': 'normal', 'language': 'en'}),
        ),
        deviceLocales: const [Locale('de', 'AT')],
      );
      // The log, then planning anew (routines and occurrences).
      expect(recorder.requests.first.url.path, endsWith('/logs'));
      expect(recorder.requests.length, greaterThan(1));
      expect(recorder.languages, everyElement('en'));
    });

    test('nothing stored: the phone\'s language', () async {
      final recorder = await press(
        displayStore: MemoryDisplaySettingsStore(),
        deviceLocales: const [Locale('de', 'AT')],
      );
      expect(recorder.languages, isNotEmpty);
      expect(recorder.languages, everyElement('de'));
    });

    test('a phone language the app does not ship: English', () async {
      final recorder = await press(
        displayStore: MemoryDisplaySettingsStore(),
        deviceLocales: const [Locale('fr', 'FR')],
      );
      expect(recorder.languages, everyElement('en'));
    });
  });
}

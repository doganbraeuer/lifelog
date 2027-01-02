// The complete examples of docs/examples/, read by the client the app uses
// for the real backend. The same files are read by a test of the backend, so
// the two cannot drift apart.
import 'dart:convert';
import 'dart:io' show Directory, File;

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:lifelog/api/api_exception.dart';
import 'package:lifelog/api/http_api_client.dart';
import 'package:lifelog/api/mock/mock_data.dart';
import 'package:lifelog/api/mock/mock_examples.dart';
import 'package:lifelog/model/entry.dart' hide File;
import 'package:lifelog/model/entry_patch.dart';
import 'package:lifelog/model/json_helpers.dart';
import 'package:lifelog/model/verification.dart';

import '../helpers.dart';

const _folder = '../docs/examples';

/// Every example with its copy in the mock; `null`: the mock has none.
const _examples = {
  'kinds_health_de.json': kindsExampleDe,
  'kinds_health_en.json': kindsExampleEn,
  'entry_infusion_card.json': infusionCardExample,
  'series_infusion_card.json': infusionSeriesExample,
  'patch_infusion_card.json': null,
};

String _example(String name) => File('$_folder/$name').readAsStringSync();

/// The real client with a server that answers [body] to every request;
/// [requests] collects them.
HttpApiClient _client(
  String body, {
  String language = 'de',
  List<http.Request>? requests,
}) => HttpApiClient(
  baseUrl: 'http://127.0.0.1:8080',
  language: () => language,
  client: MockClient((request) async {
    requests?.add(request);
    return http.Response.bytes(
      utf8.encode(body),
      200,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );
  }),
);

/// What the app reads of a fact, as in the JSON.
Map<String, dynamic> _factJson(Fact fact) => {
  'id': fact.id,
  'name': fact.name,
  'value': fact.value,
  'unit': ?fact.unit,
  'field': ?fact.field,
  'row': ?fact.row,
  'date': ?fact.date?.iso,
  'context': ?fact.context,
};

/// Compares everything of [entry] that the app shows with [json].
void _expectEntry(Entry entry, Map<String, dynamic> json) {
  expect(entry.id, json['id']);
  expect(entry.type, 'infusion');
  expect(entry.documentDate, isNull);
  expect(entry.issuer, json['issuer']);
  expect(entry.fullText, json['fullText']);
  expect(
    [for (final fact in entry.facts) _factJson(fact)],
    [
      for (final fact in json['facts'] as List)
        {...fact as Map<String, dynamic>}
          ..remove('flag')
          ..remove('reference'),
    ],
  );
  expect(
    [for (final c in entry.corrections) (c.field, c.recognized, c.corrected)],
    [
      for (final c in json['corrections'] as List)
        (c['field'], c['recognized'], c['corrected']),
    ],
  );
  final verification = json['verification'] as Map<String, dynamic>;
  expect(entry.verification.confirmed, verification['confirmed']);
  expect(
    [for (final f in entry.verification.fields) (f.field, f.locations.length)],
    [
      for (final f in verification['fields'] as List)
        (f['field'], (f['locations'] as List).length),
    ],
  );
  expect(entry.needsReview, json['needsReview']);
  expect(
    [for (final r in entry.reviewReasons!) (r.kind.code, r.field)],
    [for (final r in json['reviewReasons'] as List) (r['reason'], r['field'])],
  );
}

void main() {
  test('every example has a test, and the copies of the mock are current', () {
    final files = [
      for (final file in Directory(_folder).listSync())
        if (file.path.endsWith('.json')) file.uri.pathSegments.last,
    ];
    expect(files, unorderedEquals(_examples.keys));
    for (final MapEntry(:key, :value) in _examples.entries) {
      if (value != null) {
        expect(jsonDecode(value), jsonDecode(_example(key)), reason: key);
      }
    }
  });

  for (final language in ['de', 'en']) {
    test('kinds_health_$language.json', () async {
      final text = _example('kinds_health_$language.json');
      final requests = <http.Request>[];
      final kinds = await _client(
        text,
        language: language,
        requests: requests,
      ).listKinds(module: 'health');

      expect(requests.single.method, 'GET');
      expect(requests.single.url.path, '/api/v1/kinds');
      expect(requests.single.url.queryParameters, {'module': 'health'});
      expect(requests.single.headers['Accept-Language'], language);

      // Nothing the app reads is lost or changed on the way.
      final json = jsonDecode(text) as Map<String, dynamic>;
      expect(
        [for (final kind in kinds) kind.toJson()],
        [
          for (final kind in json['kinds'] as List)
            {
              'id': kind['id'],
              'name': kind['name'],
              'icon': kind['icon'],
              'fields': [
                for (final field in kind['fields'] as List)
                  {'id': field['id'], 'name': field['name']},
              ],
            },
        ],
      );
      expect(kinds, hasLength(10));
    });
  }

  test('entry_infusion_card.json', () async {
    final text = _example('entry_infusion_card.json');
    final entry = await _client(text).getEntry(infusionCardId);
    _expectEntry(entry, jsonDecode(text) as Map<String, dynamic>);
    expect(
      entry.verification.checkFor('facts.f8')?.status,
      FieldCheckStatus.unconfirmed,
    );
  });

  // The app does not send what the request of this example changes (an own
  // date, an empty field, removing a value), so only the answer is read.
  test('patch_infusion_card.json: the answer', () async {
    final json = jsonDecode(
      _example('patch_infusion_card.json'),
    ) as Map<String, dynamic>;
    final response = asObject(json['response'], 'response');
    final entry = await _client(jsonEncode(response))
        .correct(infusionCardId, const EntryPatch(issuer: Value('x')));
    _expectEntry(entry, response);
  });

  test('series_infusion_card.json', () async {
    final text = _example('series_infusion_card.json');
    final series = (await _client(text).listSeries(module: 'health')).single;
    expect(series.name, 'Ferromust');
    expect(
      [for (final p in series.points) (p.factId, p.date.iso, p.value)],
      [('f3', '2026-01-12', '500'), ('f6', '2026-03-10', '1')],
    );
  });

  group('the mock with kinds', () {
    test('answers with the examples', () async {
      var language = 'de';
      final mock = fastMock(withKinds: true, language: () => language);
      expect(
        (await mock.listKinds(module: 'health'))[4].fields[0].name,
        'Präparat',
      );
      language = 'en';
      expect(
        (await mock.listKinds(module: 'health'))[4].fields[0].name,
        'Preparation',
      );
      _expectEntry(
        await mock.getEntry(infusionCardId),
        jsonDecode(infusionCardExample) as Map<String, dynamic>,
      );
      final series = await mock.listSeries(module: 'health');
      expect(series.map((s) => s.name), contains('Ferromust'));
    });

    test('takes the new kinds; a letter with fields needs no review', () async {
      final mock = fastMock(withKinds: true);
      final changed = await mock.correct(
        labReportId,
        const EntryPatch(type: 'examination'),
      );
      expect(changed.type, 'examination');
      final entries = await mock.listEntries(module: 'health');
      final letter = entries.firstWhere(
        (e) => e.fileName == 'arztbrief_september.pdf',
      );
      expect(letter.needsReview, isFalse);
    });

    test('without the card its series is gone', () async {
      final mock = fastMock(withKinds: true);
      await mock.deleteEntry(infusionCardId);
      final series = await mock.listSeries(module: 'health');
      expect(series.map((s) => s.name), isNot(contains('Ferromust')));
    });
  });

  test('the mock without kinds answers 404', () async {
    await expectLater(
      fastMock().listKinds(module: 'health'),
      throwsApiException(ErrorCode.notFound, status: 404),
    );
  });
}

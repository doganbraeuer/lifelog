// The complete examples of docs/examples/, read by the client the app uses
// for the real backend. The same files are read by a test of the backend, so
// the two cannot drift apart.
import 'dart:convert';
import 'dart:io' show File;

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:lifelog/api/http_api_client.dart';

const _folder = '../docs/examples';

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

void main() {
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
}

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:lifelog/api/api_client_factory.dart';
import 'package:lifelog/api/http_api_client.dart';
import 'package:lifelog/api/mock_api_client.dart';

void main() {
  test('without API_BASE_URL: mock', () {
    expect(createApiClient(baseUrl: ''), isA<MockApiClient>());
    expect(createApiClient(baseUrl: '   '), isA<MockApiClient>());
  });

  test('with API_BASE_URL: HTTP', () {
    final api = createApiClient(baseUrl: 'http://10.0.2.2:8080');
    expect(api, isA<HttpApiClient>());
    expect(api.isMock, isFalse);
    api.close();
  });

  test('with API_BASE_URL: the language goes to Accept-Language', () async {
    String? sent;
    final api = createApiClient(
      baseUrl: 'http://10.0.2.2:8080',
      language: () => 'en',
      client: MockClient((request) async {
        sent = request.headers['Accept-Language'];
        return http.Response(
          '{"status":"ok","database":"ok","speech":"ok"}',
          200,
        );
      }),
    );
    await api.getStatus();
    expect(sent, 'en');
  });

  test('without API_BASE_URL the language is not needed: mock', () {
    expect(
      createApiClient(baseUrl: '', language: () => 'en'),
      isA<MockApiClient>(),
    );
  });

  test('API_BASE_URL is not set in the tests', () {
    expect(apiBaseUrl, isEmpty);
  });
}

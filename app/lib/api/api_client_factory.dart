import 'package:http/http.dart' as http;

import 'api_client.dart';
import 'http_api_client.dart';
import 'mock_api_client.dart';

/// Value of `--dart-define=API_BASE_URL=...` when building the app.
/// Empty if nothing was given.
const apiBaseUrl = String.fromEnvironment('API_BASE_URL');

/// Without `API_BASE_URL` the app uses the mock, otherwise the real backend.
/// [baseUrl] and [client] only exist for tests.
///
/// [language] returns the tag of the app's language for the header
/// `Accept-Language` of the real backend; the mock answers in it too. The
/// mock knows all ten kinds, so that the app shows them without a server.
ApiClient createApiClient({
  String baseUrl = apiBaseUrl,
  String Function()? language,
  http.Client? client,
}) {
  final url = baseUrl.trim();
  return url.isEmpty
      ? MockApiClient(language: language, withKinds: true)
      : HttpApiClient(baseUrl: url, client: client, language: language);
}

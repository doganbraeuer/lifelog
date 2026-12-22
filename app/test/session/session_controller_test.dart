import 'dart:io' show HandshakeException;

import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:lifelog/api/api_exception.dart';
import 'package:lifelog/api/http_api_client.dart';
import 'package:lifelog/api/mock_api_client.dart';
import 'package:lifelog/session/session_controller.dart';
import 'package:lifelog/session/session_store.dart';

import '../helpers.dart';

class _FailingLogout extends MockApiClient {
  _FailingLogout() : super(delay: Duration.zero, withSampleData: false);

  @override
  Future<void> logout() async => throw Exception('logout failed');
}

void main() {
  test('start goes offline and keeps the session when /me fails TLS', () async {
    final stored = StoredSession(token: 'synthetic', expiresAt: farFuture);
    final store = FakeSessionStore(stored);
    final api = HttpApiClient(
      baseUrl: 'https://test.local',
      client: MockClient((request) async {
        expect(request.url.path, '/api/v1/me');
        throw HandshakeException('TLS handshake failed');
      }),
    );
    final session = SessionController(
      api: api,
      store: store,
      localData: FakeLocalData(),
    );
    addTearDown(session.dispose);

    await session.start();

    expect(session.phase, SessionPhase.offline);
    expect(session.error?.code, ErrorCode.networkError);
    expect(session.error?.cause, ErrorCause.offline);
    expect(store.session, same(stored));
  });

  test('logout clears the session even for a non-API exception', () async {
    final api = _FailingLogout();
    final store = signedInStore(api);
    final localData = FakeLocalData();
    final session = SessionController(
      api: api,
      store: store,
      localData: localData,
    );
    addTearDown(session.dispose);
    await session.start();
    expect(session.phase, SessionPhase.ready);

    await session.logout();

    expect(store.session, isNull);
    expect(localData.clears, 1);
    expect(session.user, isNull);
    expect(session.phase, SessionPhase.signedOut);
  });
}

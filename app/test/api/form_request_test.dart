import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';
import 'package:http_parser/http_parser.dart';
import 'package:lifelog/api/api_exception.dart';
import 'package:lifelog/api/http_api_client.dart';

import '../model/entry_test.dart' show sample;

/// Uploads and transcriptions over a real connection on this machine: how
/// long the app waits, and that it ends what it gives up.

/// Small, fixed socket buffers. Otherwise the system decides how much of a
/// form disappears in them, and a test would measure the system.
const _bufferSize = 32 * 1024;

void _limitBuffer(Socket socket, {required bool receive}) {
  final linux = Platform.isLinux || Platform.isAndroid;
  final option = switch ((linux, receive)) {
    (true, true) => 8, // SO_RCVBUF
    (true, false) => 7, // SO_SNDBUF
    (false, true) => 0x1002,
    (false, false) => 0x1001,
  };
  socket.setRawOption(
    RawSocketOption.fromInt(RawSocketOption.levelSocket, option, _bufferSize),
  );
}

/// What happened on one connection.
class _Connection {
  _Connection(this.socket);

  final Socket socket;
  final received = BytesBuilder(copy: false);
  final _closed = Completer<void>();
  late final StreamSubscription<Uint8List> reading;

  /// The app closed the connection, orderly or not.
  Future<void> get closed => _closed.future;
  bool get isClosed => _closed.isCompleted;

  int get length => received.length;

  /// The whole request has arrived.
  bool get isComplete {
    final bytes = received.toBytes();
    final headers = _headerEnd(bytes);
    if (headers < 0) return false;
    final length = RegExp(r'content-length: (\d+)')
        .firstMatch(latin1.decode(bytes.sublist(0, headers)));
    return bytes.length >= headers + int.parse(length![1]!);
  }

  void answer(int status, Object json, {bool close = false}) {
    final body = utf8.encode(jsonEncode(json));
    socket
      ..write(
        'HTTP/1.1 $status Test\r\n'
        'content-type: application/json\r\n'
        'content-length: ${body.length}\r\n'
        '${close ? 'connection: close\r\n' : ''}\r\n',
      )
      ..add(body);
  }
}

int _headerEnd(List<int> bytes) {
  for (var i = 0; i + 3 < min(bytes.length, 8192); i++) {
    if (bytes[i] == 13 &&
        bytes[i + 1] == 10 &&
        bytes[i + 2] == 13 &&
        bytes[i + 3] == 10) {
      return i + 4;
    }
  }
  return -1;
}

/// Listens on this machine and calls [onData] for everything that arrives.
class _Server {
  _Server._(this._socket, this._onData) {
    _socket.listen((socket) {
      _limitBuffer(socket, receive: true);
      final connection = _Connection(socket);
      connections.add(connection);
      // An app that gives up can reset the connection.
      socket.done.catchError((Object _) {});
      void closed() {
        if (!connection.isClosed) connection._closed.complete();
      }

      connection.reading = socket.listen(
        (data) {
          connection.received.add(data);
          _onData(connection, data.length);
        },
        onDone: closed,
        onError: (Object _) => closed(),
      );
    });
  }

  static Future<_Server> start(
    void Function(_Connection connection, int length) onData,
  ) async {
    final server = _Server._(
      await ServerSocket.bind(InternetAddress.loopbackIPv4, 0),
      onData,
    );
    addTearDown(() async {
      for (final connection in server.connections) {
        connection.socket.destroy();
      }
      await server._socket.close();
    });
    return server;
  }

  final ServerSocket _socket;
  final void Function(_Connection, int) _onData;
  final connections = <_Connection>[];

  String get url => 'http://127.0.0.1:${_socket.port}';
}

/// The real client of the app, with a small send buffer. [connecting] holds
/// a new connection back until it completes.
http.Client _client({Future<void>? connecting}) {
  final inner = HttpClient()
    ..connectionFactory = (uri, _, _) async {
      final task = await Socket.startConnect(uri.host, uri.port);
      return ConnectionTask.fromSocket(
        task.socket.then((socket) async {
          _limitBuffer(socket, receive: false);
          await connecting;
          return socket;
        }),
        task.cancel,
      );
    };
  return IOClient(inner);
}

HttpApiClient _api(
  _Server server,
  FormTimeouts timeouts, {
  Future<void>? connecting,
}) {
  final api = HttpApiClient(
    baseUrl: server.url,
    client: _client(connecting: connecting),
    language: () => 'de',
    formTimeouts: timeouts,
  )..useToken('synthetic-token');
  addTearDown(api.close);
  return api;
}

/// A JPEG by its first bytes, the rest random but always the same.
Uint8List _photo(int size) {
  final random = Random(1);
  final bytes = Uint8List(size);
  for (var i = 0; i < size; i++) {
    bytes[i] = random.nextInt(256);
  }
  return bytes..setAll(0, [0xFF, 0xD8, 0xFF, 0xE0]);
}

final _isTimeout = isA<ApiException>()
    .having((e) => e.code, 'code', ErrorCode.networkError)
    .having((e) => e.cause, 'cause', ErrorCause.timeout);

const _never = Duration(minutes: 1);

void main() {
  // The test binding answers every request with 400 otherwise.
  late HttpOverrides? overrides;
  setUpAll(() {
    overrides = HttpOverrides.current;
    HttpOverrides.global = null;
  });
  tearDownAll(() => HttpOverrides.global = overrides);

  test('slow but steady: the form arrives complete, although it takes '
      'several times the limit without progress', () async {
    // Between two pieces up to half a second passes, on a busy machine
    // sometimes more.
    const limit = Duration(seconds: 3);
    // About 512 KB per second: 10 s for the form.
    final server = await _Server.start((connection, length) {
      connection.reading.pause(
        Future<void>.delayed(
          Duration(microseconds: length * 1000000 ~/ (512 * 1024)),
        ),
      );
      if (connection.isComplete) connection.answer(202, sample());
    });
    final api = _api(
      server,
      const FormTimeouts(noProgress: limit, uploadAnswer: limit),
    );
    final watch = Stopwatch()..start();

    final entry = await api.upload(
      _photo(5 * 1024 * 1024),
      'befund.jpg',
      module: 'health',
      background: true,
    );

    expect(entry.id, sample()['id']);
    expect(watch.elapsed, greaterThan(limit * 3));
    expect(server.connections, hasLength(1));
  }, timeout: const Timeout(Duration(minutes: 1)));

  test('a server that stops reading: given up after the limit without '
      'progress, and the connection is closed', () async {
    const limit = Duration(milliseconds: 700);
    var stopped = false;
    final server = await _Server.start((connection, _) {
      if (stopped || connection.length <= 200 * 1024) return;
      stopped = true;
      connection.reading.pause();
    });
    final api = _api(
      server,
      const FormTimeouts(noProgress: limit, uploadAnswer: _never),
    );
    final watch = Stopwatch()..start();
    final photo = _photo(3 * 1024 * 1024);

    await expectLater(
      api.upload(photo, 'befund.jpg', module: 'health'),
      throwsA(_isTimeout),
    );

    expect(watch.elapsed, greaterThanOrEqualTo(limit));
    expect(watch.elapsed, lessThan(const Duration(seconds: 10)));
    // Read again: only then the server notices the end.
    final connection = server.connections.single..reading.resume();
    await connection.closed.timeout(const Duration(seconds: 5));
    expect(connection.isComplete, isFalse);
  });

  for (final (name, timeouts, send) in [
    (
      'an upload',
      const FormTimeouts(
        noProgress: _never,
        uploadAnswer: Duration(milliseconds: 500),
        transcriptionAnswer: _never,
      ),
      (HttpApiClient api) =>
          api.upload(_photo(300 * 1024), 'befund.jpg', module: 'health'),
    ),
    (
      'a transcription',
      const FormTimeouts(
        noProgress: _never,
        uploadAnswer: _never,
        transcriptionAnswer: Duration(milliseconds: 500),
      ),
      (HttpApiClient api) => api.transcribe(_photo(300 * 1024), 'notiz.m4a'),
    ),
  ]) {
    test('a server that reads everything and never answers $name: given up '
        'after its answer time, and the connection is closed', () async {
      final server = await _Server.start((_, _) {});
      final watch = Stopwatch()..start();

      await expectLater(send(_api(server, timeouts)), throwsA(_isTimeout));

      expect(
        watch.elapsed,
        greaterThanOrEqualTo(const Duration(milliseconds: 500)),
      );
      // What was sent arrives before the end of the connection.
      final connection = server.connections.single;
      await connection.closed.timeout(const Duration(seconds: 5));
      expect(connection.isComplete, isTrue);
    });
  }

  test('an answer that stops halfway: given up after the answer time, and '
      'the connection is closed', () async {
    final server = await _Server.start((connection, _) {
      if (!connection.isComplete) return;
      connection.socket.write(
        'HTTP/1.1 202 Accepted\r\ncontent-length: 1000\r\n\r\n{"id":',
      );
    });
    final api = _api(
      server,
      const FormTimeouts(
        noProgress: _never,
        uploadAnswer: Duration(milliseconds: 500),
      ),
    );

    await expectLater(
      api.upload(_photo(50 * 1024), 'befund.jpg', module: 'health'),
      throwsA(_isTimeout),
    );

    final connection = server.connections.single;
    await connection.closed.timeout(const Duration(seconds: 5));
  });

  test('steady but endless: given up after the time for sending plus the '
      'answer time', () async {
    // About 64 KB per second: the form would need 48 s.
    final server = await _Server.start((connection, length) {
      connection.reading.pause(
        Future<void>.delayed(
          Duration(microseconds: length * 1000000 ~/ (64 * 1024)),
        ),
      );
    });
    final api = _api(
      server,
      const FormTimeouts(
        noProgress: _never,
        sending: Duration(seconds: 1),
        uploadAnswer: Duration(milliseconds: 500),
      ),
    );
    final watch = Stopwatch()..start();

    await expectLater(
      api.upload(_photo(3 * 1024 * 1024), 'befund.jpg', module: 'health'),
      throwsA(_isTimeout),
    );

    expect(
      watch.elapsed,
      greaterThanOrEqualTo(const Duration(milliseconds: 1500)),
    );
    expect(watch.elapsed, lessThan(const Duration(seconds: 10)));
  });

  test('given up while still connecting: nothing of the form goes out '
      'later', () async {
    final server = await _Server.start((_, _) {});
    final connecting = Completer<void>();
    final api = _api(
      server,
      // Enough for the server to see the connection.
      const FormTimeouts(noProgress: Duration(seconds: 1)),
      connecting: connecting.future,
    );

    await expectLater(
      api.upload(_photo(300 * 1024), 'befund.jpg', module: 'health'),
      throwsA(_isTimeout),
    );
    connecting.complete();

    final connection = server.connections.single;
    await connection.closed.timeout(const Duration(seconds: 5));
    expect(connection.length, 0);
  });

  group('byte for byte the form of package http', () {
    /// Method, headers and body with the random boundary replaced.
    String normalized(_Connection connection) {
      final text = latin1.decode(connection.received.toBytes());
      final boundary = RegExp(r'boundary=(\S+)').firstMatch(text)![1]!;
      expect(boundary, hasLength(70));
      return text.replaceAll(boundary, 'BOUNDARY');
    }

    Future<List<_Connection>> both(
      Future<Object> Function(HttpApiClient api) send,
      http.MultipartRequest Function(String url) reference,
      Object answer,
    ) async {
      final server = await _Server.start((connection, _) {
        if (connection.isComplete) connection.answer(202, answer);
      });
      final api = _api(server, const FormTimeouts());
      await send(api);
      api.close(); // so that the reference gets its own connection
      final plain = _client();
      addTearDown(plain.close);
      await plain.send(
        reference(server.url)
          ..headers['Accept'] = 'application/json'
          ..headers['Authorization'] = 'Bearer synthetic-token'
          ..headers['Accept-Language'] = 'de',
      );
      return server.connections;
    }

    test('upload', () async {
      final photo = _photo(200 * 1024 + 17);
      final connections = await both(
        (api) => api.upload(
          photo,
          'Befund für März.jpg',
          module: 'health',
          background: true,
        ),
        (url) => http.MultipartRequest('POST', Uri.parse('$url/api/v1/entries'))
          ..fields['module'] = 'health'
          ..fields['mode'] = 'background'
          ..files.add(
            http.MultipartFile.fromBytes(
              'file',
              photo,
              filename: 'Befund für März.jpg',
              contentType: MediaType('image', 'jpeg'),
            ),
          ),
        sample(),
      );

      final [sent, reference] = connections;
      final text = normalized(sent);
      expect(text == normalized(reference), isTrue);
      // The length is right: nothing missing, nothing after it.
      final length = RegExp(r'content-length: (\d+)').firstMatch(text)![1]!;
      final bytes = sent.received.toBytes();
      expect(bytes.length - _headerEnd(bytes), int.parse(length));
      expect(
        text,
        contains(
          'filename="${latin1.decode(utf8.encode('Befund für März.jpg'))}"',
        ),
      );
      expect(text, contains('content-type: image/jpeg'));
      expect(text, contains(latin1.decode(photo)));
    });

    test('transcription', () async {
      final audio = Uint8List.fromList([
        ...[0, 0, 0, 24],
        ...ascii.encode('ftypM4A '),
        ..._photo(90 * 1024),
      ]);
      final connections = await both(
        (api) => api.transcribe(audio, 'notiz.m4a'),
        (url) =>
            http.MultipartRequest(
                'POST',
                Uri.parse('$url/api/v1/transcriptions'),
              )
              ..files.add(
                http.MultipartFile.fromBytes(
                  'audio',
                  audio,
                  filename: 'notiz.m4a',
                  contentType: MediaType('audio', 'mp4'),
                ),
              ),
        {
          'text': 'Ibuprofen 400 Milligramm.',
          'durationSeconds': 2.0,
          'language': 'de',
          'engine': 'test',
        },
      );

      final [sent, reference] = connections;
      expect(normalized(sent) == normalized(reference), isTrue);
    });
  });

  group('an answer before everything is sent', () {
    for (final (status, code) in [
      (401, ErrorCode.unauthorized),
      (413, ErrorCode.fileTooLarge),
      (503, ErrorCode.uploadTimeout),
    ]) {
      final json = {
        'error': {'code': code, 'message': 'Test', 'details': {}},
      };
      final isAnswer = isA<ApiException>()
          .having((e) => e.httpStatus, 'httpStatus', status)
          .having((e) => e.code, 'code', code);

      test('$status from a server that reads on', () async {
        final server = await _Server.start((connection, length) {
          // Only with the first piece.
          if (connection.length == length) connection.answer(status, json);
        });
        await expectLater(
          _api(
            server,
            const FormTimeouts(),
          ).upload(_photo(1024 * 1024), 'befund.jpg', module: 'health'),
          throwsA(isAnswer),
        );
      });

      test('$status from a server that closes a moment later', () async {
        final server = await _Server.start((connection, length) async {
          if (connection.length != length) return;
          connection.reading.pause();
          connection.answer(status, json, close: true);
          await connection.socket.flush();
          await Future<void>.delayed(const Duration(milliseconds: 500));
          connection.socket.destroy();
        });
        await expectLater(
          _api(
            server,
            const FormTimeouts(),
          ).upload(_photo(30 * 1024), 'befund.jpg', module: 'health'),
          throwsA(isAnswer),
        );
      });
    }
  });

  group('the times of the app', () {
    /// Takes the whole form at once and never answers.
    final silent = _SilentClient();
    final api = HttpApiClient(baseUrl: 'http://test.local', client: silent);

    for (final (name, seconds, send)
        in <(String, int, Future<Object> Function())>[
          (
            'upload: 150 s for the answer',
            150,
            () => api.upload(Uint8List(100), 'a.jpg', module: 'health'),
          ),
          (
            'transcription: 190 s for the answer',
            190,
            () => api.transcribe(Uint8List(100), 'a.m4a'),
          ),
          (
            'text import: 90 s for everything',
            90,
            () => api.importText('Notiz', module: 'health'),
          ),
        ]) {
      testWidgets(name, (tester) async {
        ApiException? error;
        unawaited(
          send().then((_) {}, onError: (Object e) => error = e as ApiException),
        );
        await tester.pump(Duration(seconds: seconds - 1));
        expect(error, isNull);
        await tester.pump(const Duration(seconds: 1));
        expect(error, _isTimeout);
      });
    }

    test('90 s without progress, 5 minutes for sending', () {
      const timeouts = FormTimeouts();
      expect(timeouts.noProgress, const Duration(seconds: 90));
      expect(timeouts.sending, const Duration(minutes: 5));
    });
  });
}

class _SilentClient extends http.BaseClient {
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    await request.finalize().drain<void>();
    return Completer<http.StreamedResponse>().future;
  }
}

import 'dart:async';
import 'dart:math';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

/// How long the app waits for the upload of a file and for a transcription
/// (docs/FEATURES.md, "Time limits"). Shorter ones only in tests.
class FormTimeouts {
  const FormTimeouts({
    this.noProgress = const Duration(seconds: 90),
    this.sending = const Duration(minutes: 5),
    this.uploadAnswer = const Duration(seconds: 150),
    this.transcriptionAnswer = const Duration(seconds: 190),
  });

  /// While sending: since the last piece that went out.
  final Duration noProgress;

  /// For sending all pieces. The backend waits as long for a form (3.1).
  final Duration sending;

  /// After the last piece: what the API asks for (90 s, 3.1) and 60 s for
  /// what the phone has taken but not sent yet (its send buffer).
  final Duration uploadAnswer;

  /// The same for a transcription: 130 s (3.9) and 60 s.
  final Duration transcriptionAnswer;
}

/// A form that goes out in small pieces, so that a slow connection can be
/// told from a dead one, and that ends its connection when the app gives
/// up. The bytes are those of [http.MultipartRequest].
class FormRequest extends http.MultipartRequest with http.Abortable {
  FormRequest(super.method, super.url);

  /// The connection asks for the next piece once it has taken the last one.
  static const _pieceSize = 16 * 1024;

  final _givenUp = Completer<void>();
  void Function() _onPiece = () {};
  void Function() _onSent = () {};

  @override
  Future<void> get abortTrigger => _givenUp.future;

  @override
  http.ByteStream finalize() => http.ByteStream(_pieces(super.finalize()));

  Stream<List<int>> _pieces(Stream<List<int>> form) async* {
    await for (final part in form) {
      final bytes = part is Uint8List ? part : Uint8List.fromList(part);
      for (var start = 0; start < bytes.length; start += _pieceSize) {
        yield Uint8List.sublistView(
          bytes,
          start,
          min(start + _pieceSize, bytes.length),
        );
        _onPiece();
      }
    }
    _onSent();
  }

  /// Sends the form with [client] and reads the answer, for which the
  /// server has [answer] after the last piece. Ends the request and throws
  /// a [TimeoutException] when one of the times is over; together they are
  /// never more than [FormTimeouts.sending] plus [answer].
  Future<http.Response> sendWith(
    http.Client client,
    FormTimeouts timeouts, {
    required Duration answer,
  }) {
    final result = Completer<http.Response>();

    void giveUp() {
      if (result.isCompleted) return;
      // First the error of the app: ending the request brings its own.
      result.completeError(TimeoutException('The form was given up.'));
      _givenUp.complete();
    }

    var waiting = Timer(timeouts.noProgress, giveUp);
    final total = Timer(timeouts.sending + answer, giveUp);
    void waitFor(Duration time) {
      waiting.cancel();
      if (!result.isCompleted) waiting = Timer(time, giveUp);
    }

    _onPiece = () => waitFor(timeouts.noProgress);
    _onSent = () => waitFor(answer);
    // Not awaited: the client itself may go on waiting after the end, e.g.
    // for a connection.
    client
        .send(this)
        .then(http.Response.fromStream)
        .then(
          (response) {
            if (!result.isCompleted) result.complete(response);
          },
          onError: (Object error, StackTrace stackTrace) {
            if (!result.isCompleted) result.completeError(error, stackTrace);
          },
        );
    return result.future.whenComplete(() {
      waiting.cancel();
      total.cancel();
    });
  }
}

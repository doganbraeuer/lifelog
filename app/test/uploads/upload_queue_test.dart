// The upload queue on the phone (plan item E, part 2): one file per POST,
// the error cases of the table, restart, another user and logout.
import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifelog/api/api_client.dart';
import 'package:lifelog/api/api_exception.dart';
import 'package:lifelog/api/mock_api_client.dart';
import 'package:lifelog/model/entry.dart';
import 'package:lifelog/platform/file_chooser.dart';
import 'package:lifelog/uploads/queue_storage.dart';
import 'package:lifelog/uploads/upload_queue.dart';

import '../helpers.dart';

const user = 'user-1';

/// Lets the queue send everything it can, then waits for the writes.
Future<void> idle(UploadQueue queue) async {
  for (var i = 0; i < 50; i++) {
    await Future<void>.delayed(Duration.zero);
  }
  await queue.saved;
}

/// [fastMock] that records the file names it was sent and can fail some
/// of them with [failures] (by file name), or every call with [failAll].
class RecordingMock extends MockApiClient {
  RecordingMock({this.failAll, Duration backgroundDelay = Duration.zero})
    : super(
        delay: Duration.zero,
        uploadDelay: Duration.zero,
        backgroundDelay: backgroundDelay,
        clock: () => mockNow,
      ) {
    useToken(signInForTest('admin'));
  }

  final sentNames = <String>[];
  final backgroundFlags = <bool>[];
  final failures = <String, ApiException>{};

  /// Thrown for every upload while set.
  ApiException? failAll;

  @override
  Future<Entry> upload(
    Uint8List bytes,
    String fileName, {
    required String module,
    bool background = false,
  }) async {
    sentNames.add(fileName);
    backgroundFlags.add(background);
    if (failAll case final error?) throw error;
    if (failures[fileName] case final error?) throw error;
    return super.upload(
      bytes,
      fileName,
      module: module,
      background: background,
    );
  }
}

/// [LegacyMock] (201 without status), signed in.
LegacyMock signedInLegacy() {
  final mock = LegacyMock();
  mock.useToken(mock.signInForTest('admin'));
  return mock;
}

const networkError = ApiException(
  code: ErrorCode.networkError,
  message: 'Keine Verbindung zum Server.',
);

void main() {
  late MemoryQueueStorage storage;

  setUp(() => storage = MemoryQueueStorage());

  Future<UploadQueue> startedQueue(ApiClient api) async {
    final queue = UploadQueue(storage: storage, api: api);
    addTearDown(queue.dispose);
    await queue.start(user);
    return queue;
  }

  group('sending', () {
    test('in order, one file per POST, in the background; the copy is '
        'deleted after 202', () async {
      final mock = RecordingMock(backgroundDelay: const Duration(hours: 1));
      final queue = await startedQueue(mock);

      await queue.add([
        testPdf('a.pdf'),
        testPdf('b.pdf'),
        testPdf('c.pdf'),
      ], module: 'health');
      await idle(queue);

      expect(mock.sentNames, ['a.pdf', 'b.pdf', 'c.pdf']);
      expect(mock.backgroundFlags, everyElement(isTrue));
      expect(queue.items, isEmpty);
      expect((queue.total, queue.finished, queue.sent), (3, 3, 3));
      expect(queue.isDone, isTrue);
      expect(queue.notices, isEmpty);
      expect(storage.files, isEmpty);
      // Nothing waits any more.
      expect(jsonDecode(storage.index!)['items'], isEmpty);
      final all = await mock.listEntries(
        module: 'health',
        status: ListStatus.all,
      );
      expect(all.where((e) => e.isProcessing), hasLength(3));
    });

    test('a new batch after a finished one starts at zero', () async {
      final queue = await startedQueue(RecordingMock());
      await queue.add([testPdf('a.pdf'), testPdf('b.pdf')], module: 'health');
      await idle(queue);
      await queue.add([testPdf('c.pdf')], module: 'health');
      await idle(queue);

      expect((queue.total, queue.sent), (1, 1));
    });

    test('a file over 10 MB is not copied: „nicht möglich“', () async {
      final mock = RecordingMock();
      final queue = await startedQueue(mock);

      await queue.add([
        SizedFile('riesig.pdf', maxFileSize + 1),
        testPdf('ok.pdf'),
      ], module: 'health');
      await idle(queue);

      expect(mock.sentNames, ['ok.pdf']);
      expect(queue.total, 1);
      expect(queue.notices.single.kind, QueueNoticeKind.notPossible);
      expect(queue.notices.single.reason, QueueNoticeReason.tooLarge);
      expect(
        queue.notices.single.textIn(de),
        'nicht möglich: riesig.pdf – größer als 10 MB',
      );
    });
  });

  group('duplicates (D)', () {
    Future<QueueNotice> duplicateOf(
      MockApiClient mock,
      ChosenFileFactory make, {
      bool background = false,
    }) async {
      final file = make();
      await mock.upload(
        file.bytes,
        file.name,
        module: 'health',
        background: background,
      );
      final queue = await startedQueue(mock);
      await queue.add([make()], module: 'health');
      await idle(queue);
      expect(queue.sent, 0);
      expect(queue.duplicates, 1);
      expect(queue.items, isEmpty);
      return queue.notices.single;
    }

    test('ready: „schon hochgeladen“ with the existing entry', () async {
      final notice = await duplicateOf(
        RecordingMock(),
        () => testPdf('doppelt.pdf'),
      );
      expect(notice.kind, QueueNoticeKind.duplicate);
      expect(notice.reason, QueueNoticeReason.duplicate);
      expect(notice.textIn(de), 'doppelt.pdf: schon hochgeladen');
      expect(notice.entryId, isNotNull);
    });

    test('processing: „wird noch verarbeitet“, no jump', () async {
      final notice = await duplicateOf(
        RecordingMock(backgroundDelay: const Duration(hours: 1)),
        () => testPdf('laeuft.pdf'),
        background: true,
      );
      expect(notice.kind, QueueNoticeKind.duplicate);
      expect(notice.reason, QueueNoticeReason.duplicateProcessing);
      expect(
        notice.textIn(de),
        'laeuft.pdf: schon hochgeladen, wird noch verarbeitet',
      );
      expect(notice.entryId, isNull);
    });

    test(
      'failed: „fehlgeschlagen – in der Zeitleiste erneut versuchen“',
      () async {
        final notice = await duplicateOf(
          RecordingMock(),
          () => testPdf('unreadable.pdf'),
          background: true,
        );
        expect(notice.kind, QueueNoticeKind.duplicate);
        expect(notice.reason, QueueNoticeReason.duplicateFailed);
        expect(
          notice.textIn(de),
          'unreadable.pdf: schon hochgeladen, fehlgeschlagen – in der '
          'Zeitleiste erneut versuchen',
        );
        expect(notice.entryId, isNull);
      },
    );

    test('without details.status (older backend): like ready', () async {
      final mock = RecordingMock();
      mock.failures['alt.pdf'] = const ApiException(
        httpStatus: 409,
        code: ErrorCode.duplicate,
        message: 'Diese Datei hast du schon hochgeladen.',
        details: {'entryId': 'e-1'},
      );
      final queue = await startedQueue(mock);
      await queue.add([testPdf('alt.pdf')], module: 'health');
      await idle(queue);

      expect(queue.notices.single.reason, QueueNoticeReason.duplicate);
      expect(queue.notices.single.textIn(de), 'alt.pdf: schon hochgeladen');
      expect(queue.notices.single.entryId, 'e-1');
    });
  });

  group('not possible', () {
    test('415: the reason, and the next file is sent', () async {
      final mock = RecordingMock();
      final queue = await startedQueue(mock);
      await queue.add([
        ChosenFile(bytes: Uint8List.fromList([1, 2, 3]), name: 'x.pdf'),
        testPdf('ok.pdf'),
      ], module: 'health');
      await idle(queue);

      expect(mock.sentNames, ['x.pdf', 'ok.pdf']);
      expect(queue.sent, 1);
      expect(queue.notices.single.reason, QueueNoticeReason.rejected);
      expect(
        queue.notices.single.textIn(de),
        startsWith('nicht möglich: x.pdf – Dieser Dateityp'),
      );
      expect(storage.files, isEmpty);
    });

    test('413 from the server: not sent again', () async {
      final mock = RecordingMock();
      mock.failures['gross.pdf'] = const ApiException(
        httpStatus: 413,
        code: ErrorCode.fileTooLarge,
        message: 'Die Datei ist größer als 10 MB.',
      );
      final queue = await startedQueue(mock);
      await queue.add([testPdf('gross.pdf')], module: 'health');
      await idle(queue);

      expect(mock.sentNames, ['gross.pdf']);
      expect(
        queue.notices.single.textIn(de),
        'nicht möglich: gross.pdf – Die Datei ist größer als 10 MB.',
      );
      // The whole line follows the app's language, the server's reason too.
      expect(
        queue.notices.single.textIn(en),
        'Not possible: gross.pdf – The file is larger than 10 MB.',
      );
      expect(queue.isDone, isTrue);
    });

    test('(B) a copy deleted meanwhile: „Datei nicht mehr vorhanden“, the '
        'next one is sent, nothing is thrown', () async {
      final mock = RecordingMock();
      final queue = await startedQueue(mock);
      queue.suspend();
      await queue.add([
        testPdf('weg.pdf'),
        testPdf('da.pdf'),
      ], module: 'health');
      await idle(queue);
      // iOS emptied the cache folder.
      storage.files.remove(queue.items.first.file);

      await queue.start(user);
      await idle(queue);

      expect(mock.sentNames, ['da.pdf']);
      expect(queue.notices.single.reason, QueueNoticeReason.fileMissing);
      expect(
        queue.notices.single.textIn(de),
        'nicht möglich: weg.pdf – Datei nicht mehr vorhanden',
      );
      expect(queue.isDone, isTrue);
    });

    test('a chosen file that cannot be read any more', () async {
      final mock = RecordingMock();
      final queue = await startedQueue(mock);
      await queue.add([
        SizedFile('geloescht.jpg', 100, gone: true),
        testPdf('ok.pdf'),
      ], module: 'health');
      await idle(queue);

      expect(mock.sentNames, ['ok.pdf']);
      expect(queue.notices.single.reason, QueueNoticeReason.fileMissing);
      expect(
        queue.notices.single.textIn(de),
        'nicht möglich: geloescht.jpg – Datei nicht mehr vorhanden',
      );
    });
  });

  group('pauses', () {
    test('429 stops and keeps the rest; „Erneut versuchen“ tries the same '
        'file again', () async {
      final mock = RecordingMock();
      final queue = await startedQueue(mock);
      await queue.add([
        testPdf('limitreached.pdf'),
        testPdf('b.pdf'),
      ], module: 'health');
      await idle(queue);

      expect(mock.sentNames, ['limitreached.pdf']);
      expect(queue.pause?.reason, QueuePauseReason.limit);
      expect(
        queue.pause?.textIn(de),
        'Du hast dein Tageslimit erreicht. Morgen geht es weiter.',
      );
      expect(
        queue.pause?.textIn(en),
        "You've reached your daily limit. You can continue tomorrow.",
      );
      expect(queue.items.map((i) => i.fileName), ['limitreached.pdf', 'b.pdf']);
      expect(storage.files, hasLength(2));

      queue.resume();
      await idle(queue);
      expect(mock.sentNames, ['limitreached.pdf', 'limitreached.pdf']);
      expect(queue.pause, isNotNull);
    });

    testWidgets('no connection: pauses of 5, 15 and 45 s, then it stops; '
        'no endless loop', (tester) async {
      final mock = RecordingMock(failAll: networkError);
      final queue = UploadQueue(storage: storage, api: mock);
      addTearDown(queue.dispose);
      await queue.start(user);
      await queue.add([testPdf('a.pdf'), testPdf('b.pdf')], module: 'health');
      await tester.pump();
      expect(mock.sentNames, ['a.pdf']);
      expect(queue.items.first.attempts, 1);

      await tester.pump(const Duration(seconds: 4));
      expect(mock.sentNames, hasLength(1));
      await tester.pump(const Duration(seconds: 1));
      expect(mock.sentNames, hasLength(2));
      await tester.pump(const Duration(seconds: 15));
      expect(mock.sentNames, hasLength(3));
      expect(queue.pause, isNull);
      await tester.pump(const Duration(seconds: 45));
      expect(mock.sentNames, hasLength(4));
      expect(queue.pause?.reason, QueuePauseReason.connection);
      expect(
        queue.pause?.textIn(de),
        'Keine Verbindung zum Server. Die übrigen Dateien warten, bis du es '
        'erneut versuchst.',
      );
      expect(
        queue.pause?.textIn(en),
        'No connection to the server. The other files wait until you try '
        'again.',
      );

      // Stopped for good: no more attempts by itself.
      await tester.pump(const Duration(minutes: 10));
      expect(mock.sentNames, hasLength(4));
      expect(queue.items, hasLength(2));

      // The connection is back: „Erneut versuchen“ sends everything.
      mock.failAll = null;
      queue.resume();
      await tester.pump();
      await tester.pump();
      expect(mock.sentNames, [
        'a.pdf',
        'a.pdf',
        'a.pdf',
        'a.pdf',
        'a.pdf',
        'b.pdf',
      ]);
      expect(queue.isDone, isTrue);
      expect(queue.pause, isNull);
    });

    testWidgets('one failure, then the connection is back: goes on', (
      tester,
    ) async {
      final mock = RecordingMock(failAll: networkError);
      final queue = UploadQueue(storage: storage, api: mock);
      addTearDown(queue.dispose);
      await queue.start(user);
      await queue.add([testPdf('a.pdf')], module: 'health');
      await tester.pump();
      mock.failAll = null;

      await tester.pump(const Duration(seconds: 5));
      await tester.pump();
      expect(mock.sentNames, ['a.pdf', 'a.pdf']);
      expect(queue.sent, 1);
      expect(queue.pause, isNull);
    });

    testWidgets('a StateError from the storage: like no connection, then '
        '„Erneut versuchen“; nothing is thrown', (tester) async {
      final broken = BrokenStorage();
      final mock = RecordingMock();
      final queue = UploadQueue(storage: broken, api: mock);
      addTearDown(queue.dispose);
      await queue.start(user);
      await queue.add([testPdf('a.pdf'), testPdf('b.pdf')], module: 'health');
      await tester.pump();
      expect(broken.reads, 1);
      expect(queue.items.first.attempts, 1);
      expect(queue.pause, isNull);

      await tester.pump(const Duration(seconds: 5));
      await tester.pump(const Duration(seconds: 15));
      await tester.pump(const Duration(seconds: 45));
      expect(broken.reads, 4);
      expect(queue.pause?.reason, QueuePauseReason.connection);
      expect(queue.items, hasLength(2));
      expect(mock.sentNames, isEmpty);
      expect(tester.takeException(), isNull);

      // The storage works again: „Erneut versuchen“ sends everything.
      broken.failReads = false;
      queue.resume();
      await tester.pump();
      await tester.pump();
      expect(mock.sentNames, ['a.pdf', 'b.pdf']);
      expect(queue.isDone, isTrue);
    });

    test('a StateError while copying: „nicht möglich“, the next file is '
        'sent', () async {
      final broken = BrokenStorage()
        ..failReads = false
        ..failFirstWrite = true;
      final mock = RecordingMock();
      final queue = UploadQueue(storage: broken, api: mock);
      addTearDown(queue.dispose);
      await queue.start(user);
      await queue.add([
        testPdf('kaputt.pdf'),
        testPdf('ok.pdf'),
      ], module: 'health');
      await idle(queue);

      expect(mock.sentNames, ['ok.pdf']);
      expect(queue.notices.single.reason, QueueNoticeReason.notStored);
      expect(
        queue.notices.single.textIn(de),
        'nicht möglich: kaputt.pdf – konnte nicht zwischengespeichert werden',
      );
    });

    test('401: stops without losing a file', () async {
      final mock = RecordingMock()
        ..failAll = const ApiException(
          httpStatus: 401,
          code: ErrorCode.unauthorized,
          message: 'Bitte melde dich an.',
        );
      final queue = await startedQueue(mock);
      await queue.add([testPdf('a.pdf'), testPdf('b.pdf')], module: 'health');
      await idle(queue);

      expect(mock.sentNames, ['a.pdf']);
      expect(queue.items, hasLength(2));
      expect(queue.notices, isEmpty);
    });
  });

  group('queue storage', () {
    for (final (outcome, error, notice) in [
      ('accepted', null, null),
      (
        'duplicate',
        const ApiException(
          httpStatus: 409,
          code: ErrorCode.duplicate,
          message: '',
        ),
        QueueNoticeReason.duplicate,
      ),
      (
        'rejected',
        const ApiException(
          httpStatus: 413,
          code: ErrorCode.fileTooLarge,
          message: '',
        ),
        QueueNoticeReason.rejected,
      ),
    ]) {
      test(
        '$outcome: save the updated index before deleting the copy',
        () async {
          final observed = _ObservedStorage();
          storage = observed;
          final queue = await startedQueue(RecordingMock(failAll: error));
          await queue.add([testPdf('a.pdf')], module: 'health');
          await idle(queue);

          expect(queue.sent, error == null ? 1 : 0);
          expect(queue.notices.map((n) => n.reason), [?notice]);
          expect(observed.events, ['saved 1', 'saved 0', 'deleted']);
        },
      );
    }

    test('a failed index update keeps the copy for the saved item', () async {
      storage = _ObservedStorage()..failRemoval = true;
      final queue = await startedQueue(RecordingMock());
      await queue.add([testPdf('a.pdf')], module: 'health');
      await idle(queue);

      expect(queue.sent, 1);
      final saved = jsonDecode(storage.index!)['items'] as List;
      expect(storage.files, contains(saved.single['file']));
    });

    test('restart removes an orphan but keeps a pending copy', () async {
      final first = await startedQueue(RecordingMock());
      first.suspend();
      await first.add([testPdf('limitreached.pdf')], module: 'health');
      await first.saved;
      final pending = first.items.single.file;
      // Stopped after saving the shorter index, before deleting a copy.
      await storage.writeFile('123456789_0', testPdf('done.pdf').bytes);

      final queue = await startedQueue(RecordingMock());
      await idle(queue);

      expect(queue.pause?.reason, QueuePauseReason.limit);
      expect(queue.items.single.file, pending);
      expect(storage.files.keys, [pending]);
    });

    test('restart removes a copy left behind by a finished batch', () async {
      storage.index = jsonEncode({'userId': user, 'items': []});
      await storage.writeFile('123456789_0', testPdf('done.pdf').bytes);
      final queue = await startedQueue(RecordingMock());
      await idle(queue);

      expect(queue.hasBatch, isFalse);
      expect(storage.files.keys, isEmpty);
    });

    test(
      'restart clears an orphan left before the first index write',
      () async {
        await storage.writeFile('123456789_0', testPdf('pending.pdf').bytes);
        final queue = await startedQueue(RecordingMock());
        await idle(queue);

        expect(queue.hasBatch, isFalse);
        expect(storage.files.keys, isEmpty);
      },
    );

    test('an index read failure leaves the copies alone', () async {
      storage = _ObservedStorage()..failRead = true;
      await storage.writeFile('123456789_0', testPdf('pending.pdf').bytes);
      final mock = RecordingMock();
      final queue = await startedQueue(mock);
      await idle(queue);

      expect(mock.sentNames, isEmpty);
      expect(storage.files.keys, ['123456789_0']);
    });

    group('the list cannot be read at the start', () {
      late _ObservedStorage observed;

      /// Two files wait from an earlier start; now reading the list fails.
      Future<(UploadQueue, RecordingMock)> startUnread() async {
        storage = observed = _ObservedStorage();
        final first = await startedQueue(RecordingMock());
        first.suspend();
        await first.add([
          testPdf('alt1.pdf'),
          testPdf('alt2.pdf'),
        ], module: 'health');
        await first.saved;
        observed.failRead = true;
        final mock = RecordingMock();
        final queue = await startedQueue(mock);
        await idle(queue);
        expect(queue.hasBatch, isFalse);
        return (queue, mock);
      }

      test('the next start goes on: nothing was written meanwhile', () async {
        await startUnread();
        observed.failRead = false;

        final mock = RecordingMock();
        final queue = await startedQueue(mock);
        await idle(queue);
        expect(mock.sentNames, ['alt1.pdf', 'alt2.pdf']);
        expect(queue.notices, isEmpty);
      });

      test('a new file, and the list can be read again: the old files are '
          'sent too', () async {
        final (queue, mock) = await startUnread();
        observed.failRead = false;

        await queue.add([testPdf('neu.pdf')], module: 'health');
        await idle(queue);

        expect(mock.sentNames, ['alt1.pdf', 'alt2.pdf', 'neu.pdf']);
        expect((queue.total, queue.sent), (3, 3));
        expect(queue.notices, isEmpty);
        expect(storage.files, isEmpty);
      });

      test('a new file, and an old copy is gone: its line stays', () async {
        final (queue, mock) = await startUnread();
        observed.failRead = false;
        storage.files.clear();

        await queue.add([testPdf('neu.pdf')], module: 'health');
        await idle(queue);

        expect(mock.sentNames, ['neu.pdf']);
        expect(
          queue.notices.map((n) => n.reason),
          everyElement(QueueNoticeReason.fileMissing),
        );
        expect(queue.notices, hasLength(2));
        expect((queue.total, queue.finished, queue.sent), (3, 3, 1));
      });

      test('a new file, and the list still cannot be read: the copies are '
          'deleted, a line says so, the new file is sent', () async {
        final (queue, mock) = await startUnread();

        await queue.add([testPdf('neu.pdf')], module: 'health');
        await idle(queue);

        expect(mock.sentNames, ['neu.pdf']);
        expect((queue.total, queue.sent), (1, 1));
        expect(
          queue.notices.single.textIn(de),
          'Die Liste der wartenden Dateien war beschädigt. 2 Dateien wurden '
          'nicht gesendet. Bitte noch einmal auswählen.',
        );
        expect(storage.files, isEmpty);
        // The list is a valid one again.
        observed.failRead = false;
        final next = RecordingMock();
        await idle(await startedQueue(next));
        expect(next.sentNames, isEmpty);
      });

      test('two choices at once: the list is read once more, nothing is '
          'sent twice', () async {
        final (queue, mock) = await startUnread();
        observed
          ..failRead = false
          ..reads = 0;

        await Future.wait([
          queue.add([testPdf('neu1.pdf')], module: 'health'),
          queue.add([testPdf('neu2.pdf')], module: 'health'),
        ]);
        await idle(queue);

        expect(observed.reads, 1);
        expect(mock.sentNames, hasLength(4));
        expect(mock.sentNames.take(2), ['alt1.pdf', 'alt2.pdf']);
        expect(mock.sentNames.skip(2), {'neu1.pdf', 'neu2.pdf'});
        expect((queue.total, queue.sent), (4, 4));
      });

      for (final fails in [false, true]) {
        test('logout while the list is read again '
            '(${fails ? 'fails' : 'works'}): nothing comes back', () async {
          final (queue, mock) = await startUnread();
          final reading = Completer<void>();
          observed
            ..failRead = fails
            ..beforeRead = reading.future;

          final adding = queue.add([testPdf('neu.pdf')], module: 'health');
          await Future<void>.delayed(Duration.zero);
          await queue.clear();
          expect(storage.files, isEmpty);
          // The next user has a file waiting before the old answer comes.
          observed
            ..failRead = false
            ..beforeRead = null;
          await queue.start('someone-else');
          queue.suspend();
          await queue.add([testPdf('fremd.pdf')], module: 'health');
          reading.complete();
          await adding;
          await idle(queue);

          expect(mock.sentNames, isEmpty);
          expect(queue.notices, isEmpty);
          expect(queue.total, 1);
          expect(queue.items.single.fileName, 'fremd.pdf');
          expect(storage.files.keys, [queue.items.single.file]);
          expect(jsonDecode(storage.index!)['userId'], 'someone-else');
        });
      }
    });

    test('a failed listing keeps the saved upload and its copy', () async {
      final observed = _ObservedStorage();
      storage = observed;
      final first = await startedQueue(RecordingMock());
      first.suspend();
      await first.add([testPdf('limitreached.pdf')], module: 'health');
      await first.saved;
      observed.failListing = true;

      final queue = await startedQueue(RecordingMock());
      await idle(queue);

      expect(queue.pause?.reason, QueuePauseReason.limit);
      expect(queue.items.single.file, first.items.single.file);
      expect(storage.files.keys, [queue.items.single.file]);
    });

    test('a new copy waits for startup cleanup', () async {
      final listing = Completer<void>();
      storage = _ObservedStorage()..beforeListing = listing.future;
      final queue = UploadQueue(storage: storage, api: RecordingMock());
      addTearDown(queue.dispose);
      final starting = queue.start(user);
      queue.suspend();
      final adding = queue.add([testPdf('new.pdf')], module: 'health');
      await Future<void>.delayed(Duration.zero);
      expect(storage.files, isEmpty);

      listing.complete();
      await starting;
      await adding;
      await queue.saved;
      expect(storage.files.keys, [queue.items.single.file]);
    });

    test('restart drops a missing copy even behind a paused upload', () async {
      final first = await startedQueue(RecordingMock());
      first.suspend();
      await first.add([
        testPdf('limitreached.pdf'),
        testPdf('missing.pdf'),
      ], module: 'health');
      await first.saved;
      await storage.deleteFile(first.items.last.file);

      final mock = RecordingMock();
      final queue = await startedQueue(mock);
      await idle(queue);

      expect(mock.sentNames, ['limitreached.pdf']);
      expect(queue.items.map((item) => item.fileName), ['limitreached.pdf']);
      expect(queue.notices.single.reason, QueueNoticeReason.fileMissing);
      expect((queue.total, queue.finished, queue.sent), (2, 1, 0));
      final saved = jsonDecode(storage.index!)['items'] as List;
      expect(saved.single['file'], queue.items.single.file);
    });

    test('a copy lost during the session also leaves the index', () async {
      final queue = await startedQueue(RecordingMock());
      queue.suspend();
      await queue.add([testPdf('missing.pdf')], module: 'health');
      await queue.saved;
      await storage.deleteFile(queue.items.single.file);
      await queue.start(user);
      await idle(queue);

      expect(queue.notices.single.reason, QueueNoticeReason.fileMissing);
      expect(jsonDecode(storage.index!)['items'], isEmpty);
    });
  });

  group('restart, another user, logout', () {
    test('a new queue with the same storage goes on', () async {
      final first = UploadQueue(storage: storage, api: RecordingMock());
      await first.start(user);
      first.suspend(); // the app is closed before anything is sent
      await first.add([testPdf('a.pdf'), testPdf('b.pdf')], module: 'health');
      await idle(first);
      first.dispose();
      expect(storage.files, hasLength(2));

      final mock = RecordingMock();
      final second = await startedQueue(mock);
      expect(second.total, 2);
      await idle(second);

      expect(mock.sentNames, ['a.pdf', 'b.pdf']);
      expect((second.total, second.sent), (2, 2));
      expect(storage.files, isEmpty);
    });

    test('the list of another user is deleted, not sent', () async {
      final first = UploadQueue(storage: storage, api: RecordingMock());
      await first.start('someone-else');
      first.suspend();
      await first.add([testPdf('fremd.pdf')], module: 'health');
      await idle(first);
      first.dispose();

      final mock = RecordingMock();
      final queue = await startedQueue(mock);
      await idle(queue);

      expect(mock.sentNames, isEmpty);
      expect(queue.hasBatch, isFalse);
      expect(storage.files, isEmpty);
      expect(storage.index, isNull);
    });

    test('clear() deletes every copy and the list', () async {
      final queue = await startedQueue(RecordingMock());
      queue.suspend();
      await queue.add([testPdf('a.pdf'), testPdf('b.pdf')], module: 'health');
      await idle(queue);

      await queue.clear();

      expect(queue.items, isEmpty);
      expect(queue.hasBatch, isFalse);
      expect(storage.files, isEmpty);
      expect(storage.index, isNull);
    });

    test('a broken queue.json is deleted; without copies nothing is lost '
        'and nothing is said', () async {
      storage.index = '{not json';
      final mock = RecordingMock();
      final queue = await startedQueue(mock);
      await idle(queue);

      expect(queue.hasBatch, isFalse);
      expect(storage.clears, 1);
    });

    test('a broken queue.json with copies: they are deleted, a line says how '
        'many files were not sent', () async {
      storage.index = '{not json';
      await storage.writeFile('1_0', testPdf('a.pdf').bytes);
      await storage.writeFile('2_0', testPdf('b.pdf').bytes);
      final mock = RecordingMock();
      final queue = await startedQueue(mock);
      await idle(queue);

      expect(storage.files, isEmpty);
      expect(mock.sentNames, isEmpty);
      expect(queue.hasBatch, isTrue);
      final notice = queue.notices.single;
      expect(
        notice.textIn(de),
        'Die Liste der wartenden Dateien war beschädigt. 2 Dateien wurden '
        'nicht gesendet. Bitte noch einmal auswählen.',
      );
      expect(
        notice.textIn(en),
        "The list of waiting files was damaged. 2 files weren't sent. "
        'Please choose them again.',
      );
      // Not files of a batch, neither sent nor „nicht möglich“.
      expect((queue.total, queue.finished, queue.sent), (0, 0, 0));
      expect(queue.duplicates, 0);
      expect(
        queue.notices.where((n) => n.kind == QueueNoticeKind.notPossible),
        isEmpty,
      );

      // The files are chosen again: a new batch, the line has done its work.
      await queue.add([testPdf('a.pdf')], module: 'health');
      await idle(queue);
      expect(mock.sentNames, ['a.pdf']);
      expect(queue.notices, isEmpty);
      expect((queue.total, queue.sent), (1, 1));
    });

    test('a list without a user counts as broken, not as the list of another '
        'user', () async {
      storage.index = jsonEncode({'items': []});
      await storage.writeFile('1_0', testPdf('a.pdf').bytes);
      final queue = await startedQueue(RecordingMock());
      await idle(queue);

      expect(storage.files, isEmpty);
      expect(
        queue.notices.single.textIn(de),
        startsWith('Die Liste der wartenden Dateien war beschädigt.'),
      );
    });

    for (final (problem, fields) in [
      (
        'missing fileName',
        {
          'items': [
            {'id': '1_0', 'module': 'health', 'file': '1_0'},
          ],
        },
      ),
      ('items is not a list', {'items': {}}),
      (
        'total is a string',
        {
          'total': '1',
          'items': [
            {
              'id': '1_0',
              'module': 'health',
              'file': '1_0',
              'fileName': 'old.pdf',
            },
          ],
        },
      ),
    ]) {
      test(
        'invalid queue index ($problem): the next upload succeeds',
        () async {
          storage.index = jsonEncode({'userId': user, ...fields});
          await storage.writeFile('1_0', testPdf('old.pdf').bytes);
          final mock = RecordingMock();
          final queue = await startedQueue(mock);
          expect(storage.clears, 1);
          expect(storage.files, isEmpty);
          expect(
            queue.notices.single.textIn(de),
            'Die Liste der wartenden Dateien war beschädigt. 1 Datei wurde '
            'nicht gesendet. Bitte noch einmal auswählen.',
          );
          expect(
            queue.notices.single.textIn(en),
            "The list of waiting files was damaged. 1 file wasn't sent. "
            'Please choose it again.',
          );

          await queue.add([testPdf('new.pdf')], module: 'health');
          await idle(queue);
          expect(mock.sentNames, ['new.pdf']);
          final saved = jsonDecode(storage.index!);
          expect(saved['userId'], user);
          expect(saved['items'], isEmpty);
          expect(saved['total'], 1);
          expect(saved['sent'], 1);
        },
      );
    }

    test(
      'an unexpected startup failure does not block later uploads',
      () async {
        final mock = RecordingMock();
        final queue = UploadQueue(storage: _BrokenListing(), api: mock);
        addTearDown(queue.dispose);
        await expectLater(queue.start(user), throwsStateError);

        await queue.add([testPdf('new.pdf')], module: 'health');
        await idle(queue);
        expect(mock.sentNames, ['new.pdf']);
        expect(queue.sent, 1);
      },
    );
  });

  group('fallback A: backend without background uploads', () {
    test('one file and 201 without status: counted as sent, the callback '
        'opens it for review', () async {
      final mock = signedInLegacy();
      final queue = await startedQueue(mock);
      final opened = <(String, String)>[];
      queue.onLegacySingleUpload = (id, module) => opened.add((id, module));

      await queue.add([testPdf('a.pdf')], module: 'health');
      await idle(queue);

      expect(queue.sent, 1);
      expect(queue.legacy, isTrue);
      expect(opened, hasLength(1));
      expect(opened.single.$2, 'health');
      expect((await mock.getEntry(opened.single.$1)).file.fileName, 'a.pdf');
    });

    test('202 (backend E): no callback', () async {
      final queue = await startedQueue(RecordingMock());
      var called = false;
      queue.onLegacySingleUpload = (_, _) => called = true;

      await queue.add([testPdf('a.pdf')], module: 'health');
      await idle(queue);

      expect(queue.legacy, isFalse);
      expect(called, isFalse);
    });

    test('several files: legacy, but no callback', () async {
      final queue = await startedQueue(signedInLegacy());
      var called = false;
      queue.onLegacySingleUpload = (_, _) => called = true;

      await queue.add([testPdf('a.pdf'), testPdf('b.pdf')], module: 'health');
      await idle(queue);

      expect(queue.sent, 2);
      expect(queue.legacy, isTrue);
      expect(called, isFalse);
    });
  });

  group('where the copies are (B)', () {
    test('iOS: the cache folder, which iCloud does not back up', () {
      expect(
        queueBaseDirectory(TargetPlatform.iOS),
        QueueBase.applicationCache,
      );
    });

    test('Android: application support', () {
      expect(
        queueBaseDirectory(TargetPlatform.android),
        QueueBase.applicationSupport,
      );
    });
  });
}

typedef ChosenFileFactory = ChosenFile Function();

class _BrokenListing extends MemoryQueueStorage {
  @override
  Future<Set<String>> listCopies() async => _BrokenCopies();
}

class _BrokenCopies extends Fake implements Set<String> {
  @override
  Set<String> difference(Set<Object?> other) => throw StateError('bad listing');
}

/// Record the order in which the index and file operations finish.
class _ObservedStorage extends MemoryQueueStorage {
  final events = <String>[];
  var failRemoval = false;
  var failRead = false;
  var failListing = false;
  Future<void>? beforeListing;
  Future<void>? beforeRead;
  var reads = 0;

  @override
  Future<Set<String>> listCopies() async {
    await beforeListing;
    if (failListing) throw StateError('listing failed');
    return super.listCopies();
  }

  @override
  Future<String?> readIndex() async {
    reads++;
    final fails = failRead;
    await beforeRead;
    if (fails) throw StateError('read failed');
    return super.readIndex();
  }

  @override
  Future<void> writeIndex(String json) async {
    final items = jsonDecode(json)['items'] as List;
    if (failRemoval && items.isEmpty) throw StateError('write failed');
    await super.writeIndex(json);
    events.add('saved ${items.length}');
  }

  @override
  Future<void> deleteFile(String name) async {
    await super.deleteFile(name);
    events.add('deleted');
  }
}

/// [MemoryQueueStorage] whose [readFile] throws a [StateError] (not an
/// [Exception]) while [failReads] is set, and whose first [writeFile]
/// throws one if [failFirstWrite] is set.
class BrokenStorage extends MemoryQueueStorage {
  var failReads = true;
  var failFirstWrite = false;
  var reads = 0;

  @override
  Future<Uint8List?> readFile(String name) async {
    reads++;
    if (failReads) throw StateError('storage not available');
    return super.readFile(name);
  }

  @override
  Future<void> writeFile(String name, Uint8List bytes) async {
    if (failFirstWrite) {
      failFirstWrite = false;
      throw StateError('storage not available');
    }
    return super.writeFile(name, bytes);
  }
}

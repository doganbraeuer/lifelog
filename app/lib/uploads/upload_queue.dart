import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../api/api_client.dart';
import '../api/api_exception.dart';
import '../l10n/app_localizations.dart';
import '../l10n/error_texts.dart';
import '../model/entry.dart';
import '../platform/file_chooser.dart';
import 'queue_storage.dart';

/// A file waiting to be sent, as kept in `queue.json`.
@immutable
class QueueItem {
  const QueueItem({
    required this.id,
    required this.module,
    required this.fileName,
    required this.file,
    this.attempts = 0,
  });

  factory QueueItem.fromJson(Map<String, dynamic> json) => QueueItem(
    id: json['id'] as String,
    module: json['module'] as String,
    fileName: json['fileName'] as String,
    file: json['file'] as String,
    attempts: json['attempts'] as int? ?? 0,
  );

  final String id;
  final String module;

  /// The name sent to the backend, e.g. `befund.pdf`.
  final String fileName;

  /// Name of the copy in the queue's folder (relative, see [QueueStorage]).
  final String file;

  /// Failed attempts without an answer (no connection, server error).
  final int attempts;

  QueueItem withAttempts(int attempts) => QueueItem(
    id: id,
    module: module,
    fileName: fileName,
    file: file,
    attempts: attempts,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'module': module,
    'fileName': fileName,
    'file': file,
    'attempts': attempts,
  };
}

/// What happened to a file that was not simply sent.
enum QueueNoticeKind {
  /// `409 DUPLICATE`: already uploaded, not an error.
  duplicate,

  /// Rejected or unreadable; it is out of the queue.
  notPossible,

  /// Files of a list that cannot be read ([QueueNotice.listLost]).
  listLost,
}

/// Why a file got a line under the queue card instead of simply being sent.
enum QueueNoticeReason {
  /// The chosen file, or the queue's copy of it, is gone.
  fileMissing,

  /// Over 10 MB; the app does not copy it.
  tooLarge,

  /// The copy for the queue could not be written.
  notStored,

  /// The server refused the file; [QueueNotice.error] says why.
  rejected,

  /// `409 DUPLICATE`, the existing entry is read (or an older backend did
  /// not say its status).
  duplicate,

  /// `409 DUPLICATE`, the existing entry is still being read.
  duplicateProcessing,

  /// `409 DUPLICATE`, reading the existing entry failed.
  duplicateFailed,

  /// The list of waiting files is damaged, its copies are deleted.
  listLost;

  QueueNoticeKind get kind => switch (this) {
    duplicate ||
    duplicateProcessing ||
    duplicateFailed => QueueNoticeKind.duplicate,
    fileMissing ||
    tooLarge ||
    notStored ||
    rejected => QueueNoticeKind.notPossible,
    listLost => QueueNoticeKind.listLost,
  };
}

/// One line under the queue card: „befund.pdf: schon hochgeladen“ or
/// „nicht möglich: befund.pdf – Grund“. It keeps the [reason], not the
/// sentence; [textIn] words it in the app's language when it is shown.
@immutable
class QueueNotice {
  const QueueNotice({
    required this.reason,
    required this.fileName,
    this.error,
    this.entryId,
  }) : assert((reason == QueueNoticeReason.rejected) == (error != null)),
       assert(reason != QueueNoticeReason.listLost),
       count = 1;

  /// The list was damaged and [count] files were waiting. Nobody knows
  /// their names any more, and they do not count as files of the batch.
  const QueueNotice.listLost(this.count)
    : reason = QueueNoticeReason.listLost,
      fileName = '',
      error = null,
      entryId = null;

  final QueueNoticeReason reason;

  /// Empty for [QueueNoticeReason.listLost].
  final String fileName;

  /// How many files the line is about.
  final int count;

  /// The server's error for [QueueNoticeReason.rejected]; its text comes
  /// from error_texts.dart when the line is shown.
  final ApiException? error;

  /// The existing entry for a duplicate that is read („Vorhandenen Eintrag
  /// öffnen“).
  final String? entryId;

  QueueNoticeKind get kind => reason.kind;

  /// The line in the language of [l].
  String textIn(AppLocalizations l) => switch (reason) {
    QueueNoticeReason.fileMissing => l.uploadNoticeNotPossible(
      fileName,
      l.uploadReasonFileMissing,
    ),
    QueueNoticeReason.tooLarge => l.uploadNoticeNotPossible(
      fileName,
      l.uploadReasonTooLarge,
    ),
    QueueNoticeReason.notStored => l.uploadNoticeNotPossible(
      fileName,
      l.uploadReasonNotStored,
    ),
    QueueNoticeReason.rejected => l.uploadNoticeNotPossible(
      fileName,
      errorText(l, error!),
    ),
    QueueNoticeReason.duplicate => l.uploadNoticeDuplicate(fileName),
    QueueNoticeReason.duplicateProcessing => l.uploadNoticeDuplicateProcessing(
      fileName,
    ),
    QueueNoticeReason.duplicateFailed => l.uploadNoticeDuplicateFailed(
      fileName,
    ),
    QueueNoticeReason.listLost => l.uploadNoticeListLost(count),
  };
}

/// Why sending stopped before the queue was empty.
enum QueuePauseReason {
  /// `429 LIMIT_REACHED`: the daily limit.
  limit,

  /// No connection or a server error, three times in a row.
  connection,
}

@immutable
class QueuePause {
  const QueuePause(this.reason, {this.error});

  final QueuePauseReason reason;

  /// The error that stopped the queue (`429 LIMIT_REACHED`); `null` for
  /// [QueuePauseReason.connection].
  final ApiException? error;

  /// The text under the queue card in the language of [l].
  String textIn(AppLocalizations l) => switch (error) {
    final error? => errorText(l, error),
    null => l.errorUploadPausedConnection,
  };
}

/// The files the user chose for uploading, sent one after another in the
/// background (docs/API.md 3.1 "In the background").
///
/// Each file is copied first (see [QueueStorage]) and listed in
/// `queue.json`, so the queue survives a restart. Then one POST per file
/// with `mode=background`; only while the session is ready ([start]).
/// There is no background service: files are sent while the app process
/// lives. Reading on the server goes on without the app.
///
/// A batch lasts until the queue is empty; files added meanwhile join it.
class UploadQueue extends ChangeNotifier {
  UploadQueue({
    required this._storage,
    required this._api,
    this._retryPauses = defaultRetryPauses,
  });

  final QueueStorage _storage;
  final ApiClient _api;
  final List<Duration> _retryPauses;

  /// Pauses after a failed attempt without an answer; after the last one
  /// the queue stops with „Erneut versuchen“. No endless loop.
  static const defaultRetryPauses = [
    Duration(seconds: 5),
    Duration(seconds: 15),
    Duration(seconds: 45),
  ];

  /// Called once a batch of exactly one file is sent and the backend
  /// answered without `status` (an older backend without background
  /// uploads, fallback A): the app then opens the entry for review as
  /// before. Arguments: the entry and its module.
  void Function(String entryId, String module)? onLegacySingleUpload;

  String? _userId;
  final _items = <QueueItem>[];
  var _total = 0;
  var _sent = 0;
  var _legacy = false;
  String? _lastEntryId;
  final _notices = <QueueNotice>[];
  QueuePause? _pause;

  /// Sending is allowed (the session is ready).
  var _active = false;
  var _sending = false;
  Timer? _retryTimer;

  /// Changes with [clear]: an answer that arrives afterwards is ignored.
  var _generation = 0;
  var _counter = 0;

  /// Writes of `queue.json` one after another, never two at once.
  Future<void> _saving = Future.value();
  Future<void>? _loading;

  /// `queue.json` could not be read. It may still name every copy, so it is
  /// not written before [add] has tried to read it again.
  var _listUnread = false;

  /// Files still waiting, the next one first.
  List<QueueItem> get items => List.unmodifiable(_items);

  /// Files in this batch that went into the queue.
  int get total => _total;

  /// Files of this batch that are done, whatever the outcome.
  int get finished => _total - _items.length;

  /// Files of this batch the backend accepted.
  int get sent => _sent;

  /// At least one answer of this batch came from an older backend without
  /// `status`: the entries are read already but nobody asks to check them.
  bool get legacy => _legacy;

  List<QueueNotice> get notices => List.unmodifiable(_notices);

  int get duplicates =>
      _notices.where((n) => n.kind == QueueNoticeKind.duplicate).length;

  /// Why sending stopped; `null` while it runs or when all is sent.
  QueuePause? get pause => _pause;

  /// There is a batch to show.
  bool get hasBatch => _total > 0 || _notices.isNotEmpty;

  /// The batch is completely sent.
  bool get isDone => hasBatch && _items.isEmpty;

  /// The session is ready for [userId]: load the list kept on the phone and
  /// go on sending. A list of another user is deleted.
  Future<void> start(String userId) async {
    final generation = _generation;
    _active = true;
    if (_userId != userId) {
      _userId = userId;
      _startLoading(userId, generation);
    }
    if (_loading case final loading?) {
      await loading;
      if (generation != _generation || _userId != userId) return;
    }
    _send();
  }

  /// [_loading] is set until the list is loaded.
  Future<void> _startLoading(
    String userId,
    int generation, {
    bool again = false,
  }) {
    late final Future<void> loading;
    loading = _load(userId, generation, again: again).whenComplete(() {
      if (identical(_loading, loading)) _loading = null;
    });
    return _loading = loading;
  }

  /// The session is not ready (e.g. a new password is demanded): stop
  /// sending, keep the list.
  void suspend() {
    _active = false;
    _retryTimer?.cancel();
    _retryTimer = null;
  }

  /// „Erneut versuchen“ after a pause, or the app is back in the
  /// foreground.
  void resume() {
    if (_pause == null) return;
    _pause = null;
    if (_items.isNotEmpty) _items[0] = _items[0].withAttempts(0);
    notifyListeners();
    _send();
  }

  /// Logout or an ended session: stop, delete every copy and the list.
  Future<void> clear() async {
    _generation++;
    suspend();
    _userId = null;
    _loading = null;
    _listUnread = false;
    _items.clear();
    _resetBatch();
    _sending = false;
    notifyListeners();
    await _clearStorage();
  }

  Future<void> _clearStorage() {
    final storage = _storage;
    _saving = _saving.then((_) => storage.clear()).catchError((_) {});
    return _saving;
  }

  @override
  void dispose() {
    _retryTimer?.cancel();
    super.dispose();
  }

  void _resetBatch() {
    _total = 0;
    _sent = 0;
    _legacy = false;
    _lastEntryId = null;
    _notices.clear();
    _pause = null;
  }

  /// Copies [files] into the queue for [module], one after another, then
  /// starts sending. A file over 10 MB or one that cannot be read is not
  /// copied; a line says so.
  Future<void> add(List<PickedFile> files, {required String module}) async {
    final generation = _generation;
    // A finished batch makes room for a new one; what the list still being
    // loaded brings along stays, nobody has seen it yet.
    if (_loading == null && _items.isEmpty) _resetBatch();
    // The list has to be known before it is written again, and a copy
    // written during startup could look like an orphan.
    while (_loading != null || _listUnread) {
      await (_loading ?? _startLoading(_userId!, generation, again: true));
      if (generation != _generation) return;
    }
    for (final file in files) {
      Uint8List bytes;
      try {
        bytes = await file.readAsBytes();
      } catch (_) {
        if (generation != _generation) return;
        _notPossible(file.name, QueueNoticeReason.fileMissing);
        continue;
      }
      if (generation != _generation) return;
      if (bytes.length > maxFileSize) {
        _notPossible(file.name, QueueNoticeReason.tooLarge);
        continue;
      }
      final id = '${DateTime.now().microsecondsSinceEpoch}_${_counter++}';
      try {
        await _storage.writeFile(id, bytes);
      } catch (_) {
        if (generation != _generation) return;
        _notPossible(file.name, QueueNoticeReason.notStored);
        continue;
      }
      if (generation != _generation) return;
      _items.add(
        QueueItem(id: id, module: module, fileName: file.name, file: id),
      );
      _total++;
      _persist();
      notifyListeners();
    }
    // Only now, so the card never shows a batch as done while files are
    // still being copied.
    _send();
  }

  /// A file the app itself cannot send, for [reason]. Errors from the
  /// server go to [_failed].
  void _notPossible(String fileName, QueueNoticeReason reason) {
    _notices.add(QueueNotice(reason: reason, fileName: fileName));
    notifyListeners();
  }

  /// Sends the next file, then the one after, until the queue is empty or
  /// stops. Only one runs at a time.
  Future<void> _send() async {
    if (_sending) return;
    _sending = true;
    final generation = _generation;
    try {
      while (_active && _pause == null && _retryTimer == null) {
        if (_items.isEmpty) break;
        final item = _items.first;
        try {
          final bytes = await _storage.readFile(item.file);
          if (generation != _generation) return;
          if (bytes == null) {
            // The copy is gone (iOS emptied the cache): no crash, next file.
            _items.remove(item);
            _persist();
            _notPossible(item.fileName, QueueNoticeReason.fileMissing);
            continue;
          }
          final entry = await _api.upload(
            bytes,
            item.fileName,
            module: item.module,
            background: true,
          );
          if (generation != _generation) return;
          _accepted(item, entry);
        } on ApiException catch (error) {
          if (generation != _generation) return;
          if (!_failed(item, error)) break;
        } catch (_) {
          // Anything else (e.g. the phone's storage): like no connection,
          // so the queue never stops without „Erneut versuchen“.
          if (generation != _generation) return;
          _retryLater(item);
          break;
        }
      }
    } finally {
      if (generation == _generation) _sending = false;
    }
  }

  void _accepted(QueueItem item, Entry entry) {
    _items.remove(item);
    _sent++;
    // 201 without status: an older backend read it at once (fallback A).
    if (!entry.statusKnown) _legacy = true;
    _lastEntryId = entry.id;
    _persist(deleteAfterSave: item.file);
    notifyListeners();
    if (_items.isEmpty && _legacy && _total == 1 && _sent == 1) {
      onLegacySingleUpload?.call(entry.id, item.module);
    }
  }

  /// Handles a failed upload. Returns whether sending goes on with the next
  /// file now.
  bool _failed(QueueItem item, ApiException error) {
    switch (error.code) {
      case ErrorCode.duplicate:
        _items.remove(item);
        _notices.add(_duplicateNotice(item.fileName, error));
        _persist(deleteAfterSave: item.file);
        notifyListeners();
        return true;
      case ErrorCode.limitReached:
        _pause = QueuePause(QueuePauseReason.limit, error: error);
        notifyListeners();
        return false;
      case ErrorCode.unauthorized || ErrorCode.passwordChangeRequired:
        // The GuardedApiClient reports it to the session, which ends or
        // suspends the queue.
        _active = false;
        return false;
    }
    if (_isRetryable(error)) {
      _retryLater(item);
      return false;
    }
    // 400, 413, 415, and from an older backend 422 UNREADABLE and 502: the
    // same file would fail again.
    _items.remove(item);
    _notices.add(
      QueueNotice(
        reason: QueueNoticeReason.rejected,
        fileName: item.fileName,
        error: error,
      ),
    );
    notifyListeners();
    _persist(deleteAfterSave: item.file);
    return true;
  }

  /// The first file stays: try again after a pause of 5, 15 and 45 s, then
  /// stop with „Keine Verbindung …“ and „Erneut versuchen“.
  void _retryLater(QueueItem item) {
    final attempts = item.attempts + 1;
    _items[0] = item.withAttempts(attempts);
    _persist();
    if (attempts > _retryPauses.length) {
      _pause = const QueuePause(QueuePauseReason.connection);
      notifyListeners();
      return;
    }
    _retryTimer = Timer(_retryPauses[attempts - 1], () {
      _retryTimer = null;
      _send();
    });
  }

  static bool _isRetryable(ApiException error) =>
      error.code == ErrorCode.networkError ||
      error.code == ErrorCode.unexpectedResponse ||
      error.httpStatus == 500 ||
      error.httpStatus == 503;

  /// The line for `409 DUPLICATE`, by the status of the existing entry
  /// (`details.status`; missing from an older backend: read).
  static QueueNotice _duplicateNotice(String fileName, ApiException error) {
    final status = error.entryStatus;
    final entryId = error.details['entryId'];
    return QueueNotice(
      reason: switch (status) {
        EntryStatus.failed => QueueNoticeReason.duplicateFailed,
        EntryStatus.processing => QueueNoticeReason.duplicateProcessing,
        _ => QueueNoticeReason.duplicate,
      },
      fileName: fileName,
      entryId:
          (status == null || status == EntryStatus.ready) && entryId is String
          ? entryId
          : null,
    );
  }

  /// Writes `queue.json`: the user, the batch and the waiting files.
  /// If the write fails, the previous index still needs its copy.
  void _persist({String? deleteAfterSave}) {
    final userId = _userId;
    if (userId == null) return;
    final json = jsonEncode({
      'userId': userId,
      'total': _total,
      'sent': _sent,
      'legacy': _legacy,
      'lastEntryId': _lastEntryId,
      'items': [for (final item in _items) item.toJson()],
    });
    final storage = _storage;
    _saving = _saving
        .then((_) async {
          await storage.writeIndex(json);
          if (deleteAfterSave != null) {
            await storage.deleteFile(deleteAfterSave);
          }
        })
        .catchError((_) {});
  }

  /// Waits until every write to the phone is done (for tests).
  @visibleForTesting
  Future<void> get saved => _saving;

  /// Reads the list and adds its files to the queue. If it cannot be read,
  /// it stays as it is, unless this was tried [again] before a new file.
  Future<void> _load(
    String userId,
    int generation, {
    required bool again,
  }) async {
    bool isCurrent() => generation == _generation && _userId == userId;

    _listUnread = false;
    _items.clear();
    _resetBatch();
    await _saving;
    if (!isCurrent()) return;
    String? text;
    try {
      text = await _storage.readIndex();
    } catch (_) {
      if (!isCurrent()) return;
      if (again) return _dropList(isCurrent);
      _listUnread = true;
      return;
    }
    if (!isCurrent()) return;
    // Validate the entire index before deleting or sending any copies.
    final List<QueueItem> items;
    final int total, sent;
    final bool legacy;
    final String? lastEntryId;
    try {
      final json = text == null
          ? {'userId': userId}
          : jsonDecode(text) as Map<String, dynamic>;
      if (json['userId'] as String != userId) {
        await _clearStorage();
        return;
      }
      items = [
        for (final item in json['items'] as List? ?? const [])
          QueueItem.fromJson(item as Map<String, dynamic>),
      ];
      total = json['total'] as int? ?? items.length;
      sent = json['sent'] as int? ?? 0;
      legacy = json['legacy'] as bool? ?? false;
      lastEntryId = json['lastEntryId'] as String?;
    } on FormatException {
      return _dropList(isCurrent);
    } on TypeError {
      return _dropList(isCurrent);
    }
    Set<String>? copies;
    try {
      copies = await _storage.listCopies();
    } catch (_) {
      // Keep the saved list. Sending checks each copy again.
    }
    if (!isCurrent()) return;
    if (copies != null) {
      final referenced = {for (final item in items) item.file};
      for (final name in copies.difference(referenced)) {
        try {
          await _storage.deleteFile(name);
        } catch (_) {
          // A later start can try again.
        }
        if (!isCurrent()) return;
      }
    }
    if (items.isEmpty) return; // the last batch was finished
    for (final item in items) {
      if (copies == null || copies.contains(item.file)) {
        _items.add(item);
      } else {
        _notices.add(
          QueueNotice(
            reason: QueueNoticeReason.fileMissing,
            fileName: item.fileName,
          ),
        );
      }
    }
    _total = total;
    _sent = sent;
    _legacy = legacy;
    _lastEntryId = lastEntryId;
    if (_items.length != items.length) _persist();
    notifyListeners();
  }

  /// The list is damaged. Without it nobody knows the name and the module of
  /// a copy and, above all, whose it is, and a health document must not get
  /// into another account: every copy is deleted, and a line says how many.
  Future<void> _dropList(bool Function() isCurrent) async {
    var count = 0;
    try {
      count = (await _storage.listCopies()).length;
    } catch (_) {
      // Then the number is unknown, and there is no line.
    }
    if (!isCurrent()) return;
    if (count > 0) {
      _notices.add(QueueNotice.listLost(count));
      notifyListeners();
    }
    await _clearStorage();
  }
}

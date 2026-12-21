import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

/// Where the upload queue keeps its copies and `queue.json` on the phone.
///
/// Each file waiting to be sent is copied, so the queue survives a restart
/// of the app and does not depend on the picker's temporary files. The
/// copies and the list are deleted when they are sent and on logout.
abstract interface class QueueStorage {
  /// The content of `queue.json`; `null` if there is none.
  Future<String?> readIndex();

  Future<void> writeIndex(String json);

  /// Stores the copy of a file under [name] (only a file name, no folder).
  Future<void> writeFile(String name, Uint8List bytes);

  /// The copy stored under [name]; `null` if it is gone (iOS may empty its
  /// cache folder).
  Future<Uint8List?> readFile(String name);

  /// The names of the stored copies, excluding the index and temporary files.
  Future<Set<String>> listCopies();

  Future<void> deleteFile(String name);

  /// Deletes every copy and `queue.json`.
  Future<void> clear();
}

/// The base folder of the queue, per platform.
enum QueueBase {
  /// `getApplicationSupportDirectory()`.
  applicationSupport,

  /// `getApplicationCacheDirectory()` (`Library/Caches` on iOS).
  applicationCache,
}

/// Which base folder the queue uses on [platform].
///
/// - **Android:** Application Support. Backups are off for the app
///   (`allowBackup="false"` and `data_extraction_rules` in
///   AndroidManifest.xml). Not the temporary folder: logging out empties it
///   (`LocalData.clear`), and the system may empty it too.
/// - **iOS:** Caches. Application Support goes into the iCloud or computer
///   backup there, and copies of health documents must not end up in a
///   backup. Caches is never backed up, but the system may empty it; a
///   missing copy then counts as „nicht möglich“ in the queue.
QueueBase queueBaseDirectory(TargetPlatform platform) => switch (platform) {
  TargetPlatform.iOS || TargetPlatform.macOS => QueueBase.applicationCache,
  _ => QueueBase.applicationSupport,
};

/// [QueueStorage] in the folder `upload_queue/` below [queueBaseDirectory].
class FileQueueStorage implements QueueStorage {
  FileQueueStorage({TargetPlatform? platform})
    : _base = queueBaseDirectory(platform ?? defaultTargetPlatform);

  final QueueBase _base;
  Directory? _folder;

  static const indexName = 'queue.json';

  /// The folder, created on first use. The absolute path can change on iOS
  /// between starts, so `queue.json` only keeps file names.
  Future<Directory> _directory() async {
    final cached = _folder;
    if (cached != null) return cached;
    final base = switch (_base) {
      QueueBase.applicationSupport => await getApplicationSupportDirectory(),
      QueueBase.applicationCache => await getApplicationCacheDirectory(),
    };
    final folder = Directory(
      '${base.path}${Platform.pathSeparator}upload_queue',
    );
    await folder.create(recursive: true);
    return _folder = folder;
  }

  Future<File> _file(String name) async =>
      File('${(await _directory()).path}${Platform.pathSeparator}$name');

  @override
  Future<String?> readIndex() async {
    final file = await _file(indexName);
    try {
      return await file.readAsString();
    } on PathNotFoundException {
      return null;
    }
  }

  @override
  Future<void> writeIndex(String json) async {
    // Write a new file, then replace the old one: a crash in between never
    // leaves half a list.
    final file = await _file(indexName);
    final temporary = await _file('$indexName.new');
    await temporary.writeAsString(json, flush: true);
    await temporary.rename(file.path);
  }

  @override
  Future<void> writeFile(String name, Uint8List bytes) async =>
      (await _file(name)).writeAsBytes(bytes, flush: true);

  @override
  Future<Uint8List?> readFile(String name) async {
    final file = await _file(name);
    try {
      return await file.readAsBytes();
    } on PathNotFoundException {
      return null;
    }
  }

  @override
  Future<Set<String>> listCopies() async {
    final folder = await _directory();
    // UploadQueue names each copy with a timestamp and a counter.
    final copyName = RegExp(r'^\d+_\d+$');
    final names = <String>{};
    await for (final entry in folder.list(followLinks: false)) {
      if (entry is! File) continue;
      final name = entry.uri.pathSegments.last;
      if (copyName.hasMatch(name)) names.add(name);
    }
    return names;
  }

  @override
  Future<void> deleteFile(String name) async {
    final file = await _file(name);
    if (await file.exists()) await file.delete();
  }

  @override
  Future<void> clear() async {
    final folder = await _directory();
    if (await folder.exists()) await folder.delete(recursive: true);
    _folder = null;
  }
}

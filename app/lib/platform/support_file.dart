import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// A small text file in the app's support folder: outside the temporary
/// folder that `LocalData.clear` empties and outside the folder of the
/// upload queue. It stays after logout, so it must not hold personal data.
class SupportFile {
  const SupportFile(this.name);

  final String name;

  Future<File> _file() async {
    final base = await getApplicationSupportDirectory();
    return File('${base.path}${Platform.pathSeparator}$name');
  }

  /// The content, or `null` if there is no file.
  Future<String?> read() async {
    final file = await _file();
    return await file.exists() ? file.readAsString() : null;
  }

  Future<void> write(String text) async {
    // A new file, then replace the old one: never half a file.
    final file = await _file();
    final temporary = File('${file.path}.new');
    await temporary.writeAsString(text, flush: true);
    await temporary.rename(file.path);
  }
}

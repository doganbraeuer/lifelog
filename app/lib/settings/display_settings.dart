import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:path_provider/path_provider.dart';

/// „Symbolgröße“ under „Einstellungen“: how large the status icons are in
/// the timeline, the entry screen and the review series.
enum IconSize {
  normal('Normal', 24),
  large('Groß', 32),
  extraLarge('Sehr groß', 40);

  const IconSize(this.label, this.status);

  /// Name in the settings.
  final String label;

  /// Size of a status icon in dp; the check of „In Ordnung“ takes two
  /// thirds of it.
  final double status;

  static IconSize? byName(Object? name) {
    for (final size in values) {
      if (size.name == name) return size;
    }
    return null;
  }
}

/// Where the display settings live on this device. They are a display
/// preference, not personal data: they stay after logout.
abstract interface class DisplaySettingsStore {
  /// The stored settings as JSON; `null` if there are none.
  Future<String?> read();

  Future<void> write(String json);
}

/// `display_settings.json` in the app's support folder: outside the
/// temporary folder that `LocalData.clear` empties and outside the folder
/// of the upload queue.
class FileDisplaySettingsStore implements DisplaySettingsStore {
  static const fileName = 'display_settings.json';

  Future<File> _file() async {
    final base = await getApplicationSupportDirectory();
    return File('${base.path}${Platform.pathSeparator}$fileName');
  }

  @override
  Future<String?> read() async {
    final file = await _file();
    return await file.exists() ? file.readAsString() : null;
  }

  @override
  Future<void> write(String json) async {
    // A new file, then replace the old one: never half a file.
    final file = await _file();
    final temporary = File('${file.path}.new');
    await temporary.writeAsString(json, flush: true);
    await temporary.rename(file.path);
  }
}

/// The display settings of this device. A change takes effect at once on
/// every page ([DisplaySettingsScope]) and is saved in the background.
class DisplaySettings extends ChangeNotifier {
  DisplaySettings(this._store);

  final DisplaySettingsStore _store;

  IconSize _iconSize = IconSize.normal;
  IconSize get iconSize => _iconSize;

  /// Reads the stored settings. Missing or unreadable: the defaults.
  Future<void> load() async {
    IconSize? stored;
    try {
      final text = await _store.read();
      if (text != null) {
        final json = jsonDecode(text);
        if (json is Map) stored = IconSize.byName(json['iconSize']);
      }
    } catch (_) {
      // A broken file or no folder: keep the defaults.
    }
    if (stored != null && stored != _iconSize) {
      _iconSize = stored;
      notifyListeners();
    }
  }

  Future<void> setIconSize(IconSize size) async {
    if (size == _iconSize) return;
    _iconSize = size;
    notifyListeners();
    try {
      await _store.write(jsonEncode({'iconSize': size.name}));
    } catch (_) {
      // Not saved: it still applies until the app is closed.
    }
  }
}

/// Provides the [DisplaySettings] above the MaterialApp, so that every page
/// rebuilds when they change.
class DisplaySettingsScope extends InheritedNotifier<DisplaySettings> {
  const DisplaySettingsScope({
    super.key,
    required DisplaySettings settings,
    required super.child,
  }) : super(notifier: settings);

  static DisplaySettings? maybeOf(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<DisplaySettingsScope>()
      ?.notifier;

  /// The chosen icon size; [IconSize.normal] without a scope.
  static IconSize iconSizeOf(BuildContext context) =>
      maybeOf(context)?.iconSize ?? IconSize.normal;
}

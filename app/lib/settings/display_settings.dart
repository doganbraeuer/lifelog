import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:path_provider/path_provider.dart';

import '../l10n/app_localizations.dart';

/// „Symbolgröße“ under „Einstellungen“: how large the status icons are in
/// the timeline, the entry screen and the review series.
enum IconSize {
  normal(24),
  large(32),
  extraLarge(40);

  const IconSize(this.status);

  /// Name in the settings, from the ARB files.
  String label(AppLocalizations l) => switch (this) {
    normal => l.settingsIconSizeNormal,
    large => l.settingsIconSizeLarge,
    extraLarge => l.settingsIconSizeExtraLarge,
  };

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
///
/// The app loads them before its first frame (`main`), so that it never
/// shows the wrong language or icon size for a moment.
class DisplaySettings extends ChangeNotifier {
  /// With the defaults; [load] reads the stored settings.
  DisplaySettings(this._store);

  /// Already loaded from [json], the content of the store (`null`: nothing
  /// stored). For a start without waiting, e.g. in tests.
  DisplaySettings.loaded(this._store, String? json) {
    _apply(json);
  }

  final DisplaySettingsStore _store;

  IconSize _iconSize = IconSize.normal;
  IconSize get iconSize => _iconSize;

  String? _language;

  /// „Sprache“: the language tag chosen in the settings (e.g. `de`, `en`),
  /// or `null` for „Wie am Handy“ (the phone's language). A stored tag of
  /// a language the app no longer ships counts as „Wie am Handy“
  /// (`resolveAppLocale` in l10n/app_language.dart).
  String? get language => _language;

  /// Reads the stored settings. Missing or unreadable: the defaults.
  Future<void> load() async {
    String? text;
    try {
      text = await _store.read();
    } catch (_) {
      // No folder or no access: keep the defaults.
    }
    if (_apply(text)) notifyListeners();
  }

  /// Takes the values from the stored [text]; a value that is missing or
  /// not valid keeps the default. Returns whether anything changed.
  bool _apply(String? text) {
    if (text == null) return false;
    Object? json;
    try {
      json = jsonDecode(text);
    } on FormatException {
      return false; // a broken file: keep the defaults
    }
    if (json is! Map) return false;
    final size = IconSize.byName(json['iconSize']);
    final language = switch (json['language']) {
      final String tag when tag.trim().isNotEmpty => tag.trim(),
      _ => null,
    };
    var changed = false;
    if (size != null && size != _iconSize) {
      _iconSize = size;
      changed = true;
    }
    if (language != _language) {
      _language = language;
      changed = true;
    }
    return changed;
  }

  Future<void> setIconSize(IconSize size) async {
    if (size == _iconSize) return;
    _iconSize = size;
    notifyListeners();
    await _save();
  }

  /// [tag] of a shipped language, or `null` for „Wie am Handy“.
  Future<void> setLanguage(String? tag) async {
    if (tag == _language) return;
    _language = tag;
    notifyListeners();
    await _save();
  }

  /// Without a chosen language the file stays exactly as before the setting
  /// existed (only `iconSize`).
  Future<void> _save() async {
    try {
      await _store.write(
        jsonEncode({'iconSize': _iconSize.name, 'language': ?_language}),
      );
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

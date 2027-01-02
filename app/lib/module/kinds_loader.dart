import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../api/api_client.dart';
import '../api/api_exception.dart';
import '../model/json_helpers.dart';
import '../model/kind.dart';
import '../platform/support_file.dart';

/// Where the last answer is kept between starts. It is the same for every
/// user (docs/API.md 3.33), so it stays after logout.
abstract interface class KindsStore {
  /// The stored answers as JSON; `null` if there are none.
  Future<String?> read();

  Future<void> write(String json);
}

/// `kinds.json` in the app's support folder.
class FileKindsStore implements KindsStore {
  static const _file = SupportFile('kinds.json');

  @override
  Future<String?> read() => _file.read();

  @override
  Future<void> write(String json) => _file.write(json);
}

/// Asks the backend for the kinds of every module (`GET /kinds`) and keeps
/// the last answer, also for the next start and for times without a
/// connection. Nothing waits for it, and an error shows no message.
///
/// A backend without `/kinds` answers 404: then there is no answer, and the
/// types of `defaultModules` apply.
class KindsLoader extends ChangeNotifier {
  KindsLoader({
    required this._store,
    required this._api,
    required this._modules,
    required this._language,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  final KindsStore _store;
  final ApiClient _api;
  final List<String> _modules;

  /// The tag of the app's language right now.
  final String Function() _language;
  final DateTime Function() _clock;

  /// While the app stays open it asks again after this time, because a kind
  /// can be switched on meanwhile.
  static const maxAge = Duration(days: 1);

  /// The last answer of each module; none for a module without an answer.
  Map<String, KindsAnswer> get answers => _answers;
  Map<String, KindsAnswer> _answers = const {};

  /// For each module the language and the time of the last request the
  /// backend answered since the start, a 404 too.
  final _answered = <String, (String, DateTime)>{};

  late final Future<void> _stored = _readStored();
  var _disposed = false;

  /// Reads the stored answer. The app starts it at once, so that the names
  /// are there before the first list.
  Future<void> load() => _stored;

  Future<void> _readStored() async {
    try {
      final text = await _store.read();
      if (text == null) return;
      final json = asObject(jsonDecode(text), 'kinds');
      _show({
        for (final MapEntry(:key, :value) in json.entries)
          key: KindsAnswer.fromJson(asObject(value, key)),
      });
    } catch (_) {
      // No access or a broken file: as if nothing was stored.
    }
  }

  /// Asks for the kinds of every module: at the start of a session and after
  /// a change of the language.
  Future<void> ask() => _askFor(_modules);

  /// Asks only if the last request failed or is older than [maxAge]: when
  /// the app comes back to the foreground.
  Future<void> askIfDue() {
    final now = _clock();
    return _askFor([
      for (final module in _modules)
        if (switch (_answered[module]) {
          (final language, final at) =>
            language != _language() || now.difference(at) > maxAge,
          null => true,
        })
          module,
    ]);
  }

  Future<void> _askFor(List<String> modules) async {
    await _stored;
    await Future.wait([for (final module in modules) _askOne(module)]);
  }

  Future<void> _askOne(String module) async {
    final language = _language();
    List<Kind>? kinds;
    try {
      kinds = await _api.listKinds(module: module);
    } on ApiException catch (error) {
      // By the status: a backend from before may answer without our error
      // format. Any other error keeps the last answer.
      if (error.httpStatus != 404) return;
    }
    // The language changed meanwhile: that change has asked again.
    if (_disposed || language != _language()) return;
    _answered[module] = (language, _clock());
    final before = jsonEncode(_answers);
    _show({
      for (final MapEntry(:key, :value) in _answers.entries)
        if (key != module) key: value,
      if (kinds != null) module: KindsAnswer(language: language, kinds: kinds),
    });
    final after = jsonEncode(_answers);
    if (after == before) return;
    try {
      await _store.write(after);
    } catch (_) {
      // Not stored: it still applies until the app is closed.
    }
  }

  void _show(Map<String, KindsAnswer> answers) {
    if (_disposed || jsonEncode(answers) == jsonEncode(_answers)) return;
    _answers = Map.unmodifiable(answers);
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

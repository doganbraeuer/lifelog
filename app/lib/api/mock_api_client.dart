import 'dart:convert';
import 'dart:math';
import 'dart:ui' show Locale;

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';

import '../l10n/app_localizations.dart';
import '../model/answer.dart';
import '../model/plain_date.dart';
import '../model/entry.dart';
import '../model/entry_patch.dart';
import '../model/json_helpers.dart';
import '../model/kind.dart';
import '../model/routine.dart';
import '../model/series.dart';
import '../model/server_status.dart';
import '../model/transcript.dart';
import '../model/user.dart';
import '../model/verification.dart';
import '../module/module_catalog.dart';
import '../session/consent_text.dart' as notice;
import 'api_client.dart';
import 'api_exception.dart';
import 'mime_type.dart';
import 'mock/mock_data.dart';
import 'mock/mock_examples.dart';
import 'mock/mock_routines.dart';
import 'mock/mock_series.dart';
import 'mock/mock_status.dart';
import 'mock/mock_time_zones.dart';
import 'mock/mock_verification.dart';
import 'timeline_sort.dart';

/// The German answer without a hit, literally from docs/API.md.
const notFoundAnswer = 'Dazu finde ich nichts in deinen Dokumenten.';

/// What the mock writes itself in an answer, per language. The same
/// languages as in the backend (core/language.go).
typedef _AnswerTexts = ({
  /// The fixed sentence for „nothing found“, word for word as there.
  String notFound,

  /// The sentence around the excerpt of a hit.
  String Function(
    String type,
    String? issuer,
    PlainDate? date,
    String excerpt,
    int number,
  )
  hit,
});

final _answerTexts = <String, _AnswerTexts>{
  'de': (
    notFound: notFoundAnswer,
    hit: (type, issuer, date, excerpt, number) {
      final byIssuer = issuer == null ? '' : ' von $issuer';
      final onDate = date == null ? '' : ' vom ${date.display}';
      return 'Im Dokument „$type“$byIssuer$onDate steht: '
          '$excerpt [$number].';
    },
  ),
  'en': (
    notFound: "I can't find anything about that in your documents.",
    hit: (type, issuer, date, excerpt, number) {
      final byIssuer = issuer == null ? '' : ' from $issuer';
      final onDate = date == null ? '' : ', dated ${_englishDate(date)},';
      return 'The document “$type”$byIssuer$onDate says: '
          '$excerpt [$number].';
    },
  ),
};

/// `Oct 14, 2026`, as the backend writes dates in an English answer.
String _englishDate(PlainDate date) {
  const months = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];
  return '${months[date.month - 1]} ${date.day}, ${date.year}';
}

/// An in-memory backend that behaves like docs/API.md: same sorting, same
/// correction rules, same error codes. That way switching to the real
/// backend brings no surprises.
///
/// Internally the mock stores every entry as a JSON map, exactly as the
/// backend would return it. It checks corrections against the JSON body,
/// so that errors like a wrong date format can be reproduced too.
///
/// `verification` comes from a simplified second reader
/// (mock/mock_verification.dart): uploads and text imports are checked
/// against what the mock "reads", and every correction checks the entry
/// again, as the backend does.
///
/// Errors for trying out by hand:
/// - An upload with `unreadable`, `extractionerror` or `modelerror` in
///   the file name returns 422, 502 or 503.
/// - A question with the word `modelerror` returns 503.
/// - A transcription with `nospeech`, `toolong`, `unreadable` or
///   `modelerror` in the file name returns 422 NO_SPEECH, 413
///   AUDIO_TOO_LONG, 422 UNREADABLE or 503. The app names its recordings
///   itself, so these only work in tests.
/// - With [speechStatus] other than `ok`, `/status` reports it and a
///   transcription returns 503.
/// - `limitreached` in a file name, a text, a question or the file name of
///   a recording returns `429 LIMIT_REACHED` (daily limit).
///
/// Background uploads (docs/API.md 3.1 "In the background", 3.30, 3.31):
/// `upload(background: true)` stores the entry as `processing` and returns
/// it at once. A "worker" without a timer reads the entries one after
/// another by the mock's clock: each is done [backgroundDelay] after the
/// one before (or after its upload, if the worker was idle), and the mock
/// finishes it on the next call that reads entries. Tests stay
/// deterministic and leave no timers behind. `unreadable`,
/// `extractionerror` or `modelerror` in the file name make it `failed`; a
/// `modelerror` (overload) works on the second attempt ([retryEntry]), the
/// others fail again.
///
/// Accounts and login (docs/API.md section 1, 3.10–3.15) work as in the
/// backend: every call except `/status` and the login needs a token from
/// [login], otherwise `401 UNAUTHORIZED`; while the start password is
/// unchanged, everything except [me], [changePassword] and [logout] answers
/// `403 PASSWORD_CHANGE_REQUIRED`. Test accounts (synthetic, only in the
/// mock):
///
/// | Username | Password | Note |
/// |---|---|---|
/// | `tester01` | `Startpasswort1` | start password: must change it, no consent yet |
/// | `admin` | `Adminpasswort1` | no password change required, no consent yet |
///
/// After 5 failed attempts for a username (wrong password at login, or a
/// wrong current password when changing it) the next attempt gets
/// `429 TOO_MANY_ATTEMPTS` with `retryAfterSeconds: 60`, measured with the
/// mock's clock. Unlike the backend the mock does not separate entries per
/// user: every account sees the sample data.
///
/// Routines (docs/API.md 3.16–3.27) follow the backend's rules: the mock
/// expands schedules in the user's time zone (daylight saving time
/// included), keeps logs and pauses and computes status and progress, with
/// the backend's messages (mock/mock_routines.dart). With sample data it
/// has three synthetic routines: „Vitamin D“, „Blutdruck messen“ and
/// „Wasser“.
class MockApiClient implements ApiClient {
  MockApiClient({
    bool withSampleData = true,
    this.delay = const Duration(milliseconds: 300),
    this.uploadDelay = const Duration(seconds: 2),
    this.transcriptionDelay = const Duration(seconds: 3),
    this.backgroundDelay,
    DateTime Function()? clock,
    ModuleCatalog? catalog,
    this._language,
    this.withKinds = false,
  }) : _clock = clock ?? (() => DateTime.now().toUtc()),
       _catalog = (catalog ?? ModuleCatalog.defaults()).withKinds({
         if (withKinds)
           'health': KindsAnswer(language: 'de', kinds: _kinds(kindsExampleDe)),
       }) {
    if (withSampleData) {
      for (final e in [...sampleData(), if (withKinds) ...kindsSampleData()]) {
        final id = e.json['id'] as String;
        _entries[id] = e.json;
        _files[id] = e.bytes;
        if (e.original case final original?) _originals[id] = original;
      }
      _routines.addSamples();
    }
  }

  /// With the ten kinds of docs/examples/, an infusion card and a letter
  /// with fields. Without them the mock is like a backend from before
  /// `GET /kinds`, which answers 404.
  final bool withKinds;

  /// Artificial delay per call, so that loading indicators become visible.
  final Duration delay;

  /// Delay for uploads (the real backend needs up to 60 s).
  final Duration uploadDelay;

  /// Delay for transcriptions (the real backend needs up to 120 s).
  final Duration transcriptionDelay;

  /// How long the background worker reads one document, by the mock's
  /// clock. `null`: a random 3 to 6 seconds per document (the real backend
  /// needs 20 to 60).
  final Duration? backgroundDelay;

  /// If `true`, every call fails with `500 INTERNAL_ERROR`.
  bool simulateError = false;

  /// Field `speech` in `/status`. Anything but `ok` makes a transcription
  /// fail with 503, as in the backend.
  SpeechStatus speechStatus = SpeechStatus.ok;

  final DateTime Function() _clock;

  /// Allowed types per module, as the backend checks them too.
  final ModuleCatalog _catalog;

  /// The tag of the app's language, as [HttpApiClient] sends it in
  /// `Accept-Language`: read anew for each question. Without it the mock
  /// answers in German, as the backend does without the header.
  final String Function()? _language;

  /// The language of an answer, as the backend picks it (api/language.go)
  /// for the one tag the app sends: only the base language counts (`de-AT`
  /// is `de`), and a language without [_answerTexts] gets English.
  String get _answerLanguage {
    final tag = _language?.call().trim() ?? '';
    if (tag.isEmpty) return 'de';
    final base = tag.split(RegExp('[-_]')).first.toLowerCase();
    return _answerTexts.containsKey(base) ? base : 'en';
  }

  final _entries = <String, Map<String, dynamic>>{};
  final _files = <String, Uint8List>{};

  /// What the second reader saw at upload, like the backend's collection
  /// `ocr`. Missing for entries that are `unchecked`.
  final _originals = <String, MockOriginal>{};
  final _random = Random();
  var _counter = 0;

  /// Accounts by username; see the table in the class comment.
  final _users = <String, _MockUser>{
    'tester01': _MockUser(
      id: '673b0c1fa2d4e5f6a7b8c9d0',
      username: 'tester01',
      password: mockStartPassword,
      mustChangePassword: true,
    ),
    'admin': _MockUser(
      id: '673b0c1fa2d4e5f6a7b8c9d1',
      username: 'admin',
      password: mockAdminPassword,
      mustChangePassword: false,
    ),
  };

  /// Valid tokens → username. One per login, like the backend's `sessions`.
  final _sessions = <String, String>{};

  /// Token of this client (what HttpApiClient would send).
  String? _token;

  /// Failed attempts per username, and until when it is locked.
  final _failures = <String, int>{};
  final _lockedUntil = <String, DateTime>{};

  /// Passwords of the test accounts in the class comment (synthetic).
  static const mockStartPassword = 'Startpasswort1';
  static const mockAdminPassword = 'Adminpasswort1';

  /// Failed attempts that lock a username, and for how long.
  static const maxFailedAttempts = 5;
  static const lockDuration = Duration(seconds: 60);

  @override
  bool get isMock => true;

  @override
  void close() {}

  // ---------------------------------------------------------------------
  // GET /entries
  // ---------------------------------------------------------------------

  @override
  Future<List<EntrySummary>> listEntries({
    required String module,
    Sort sort = Sort.documentDate,
    SortOrder order = SortOrder.desc,
    ListStatus status = ListStatus.ready,
  }) => listEntriesWithParameters({
    'module': module,
    'sort': sort.name,
    'order': order.name,
    'status': status.name,
  });

  /// Like [listEntries], but with raw query parameters. This makes it
  /// possible to test `400 INVALID_PARAMETER` too.
  @visibleForTesting
  Future<List<EntrySummary>> listEntriesWithParameters(
    Map<String, String> parameter,
  ) async {
    await _wait(delay);
    final chosen = _checkModuleParameter(parameter['module'] ?? '');
    final sort = _enumParameter(
      parameter,
      'sort',
      Sort.values,
      Sort.documentDate,
      'Unbekannte Sortierung. Erlaubt sind documentDate und importedAt.',
    );
    final order = _enumParameter(
      parameter,
      'order',
      SortOrder.values,
      SortOrder.desc,
      'Unbekannte Richtung. Erlaubt sind desc und asc.',
    );
    final status = _enumParameter(
      parameter,
      'status',
      ListStatus.values,
      ListStatus.ready,
      'Unbekannter Status. Erlaubt sind ready und all.',
    );
    _runWorker();
    // Without status=all only read entries, as before background uploads.
    // Those that are not ready come first (timeline_sort.dart, rule 0).
    return sortTimeline(
      _entries.values
          .where((json) => json['module'] == chosen)
          .where(
            (json) =>
                status == ListStatus.all ||
                storedStatus(json) == EntryStatus.ready.name,
          )
          .map((json) => EntrySummary.fromJson(entryView(json))),
      sort,
      order,
    );
  }

  // ---------------------------------------------------------------------
  // Modules (docs/API.md, section 1 "Modules")
  // ---------------------------------------------------------------------

  static const _unknownModule = 'Unbekanntes Modul.';

  /// If `module` is missing or empty, `health` applies.
  static String _moduleOrDefault(String module) =>
      module.isEmpty ? 'health' : module;

  /// Every module from the catalog is known. The real backend only knows
  /// `health` so far and refuses the others (and its message names the
  /// allowed modules). On purpose: the app does not request other modules
  /// while they are inactive, and the mock can show one that is active.
  bool _isKnownModule(String module) =>
      _catalog.byId(_moduleOrDefault(module)) != null;

  /// Checks the module in the query of a GET request: an unknown one
  /// results in `400 INVALID_PARAMETER`. Returns the valid module ID.
  String _checkModuleParameter(String module) {
    if (!_isKnownModule(module)) {
      throw ApiException(
        httpStatus: 400,
        code: ErrorCode.invalidParameter,
        message: _unknownModule,
        details: {'parameter': 'module', 'value': module},
      );
    }
    return _moduleOrDefault(module);
  }

  /// Checks the module for upload, text import and question: an unknown one
  /// results in `400 INVALID_REQUEST`. Returns the valid module ID.
  ///
  /// This error and the one of [_checkImportModule] have no
  /// `details.reason`: with `unknown_value` the app would show the backend's
  /// sentence instead, „Unbekanntes Modul. Im Prototyp gibt es nur health.“
  String _checkModule(String module) {
    if (!_isKnownModule(module)) {
      throw ApiException(
        httpStatus: 400,
        code: ErrorCode.invalidRequest,
        message: _unknownModule,
        details: {'field': 'module', 'value': module},
      );
    }
    return _moduleOrDefault(module);
  }

  /// Like [_checkModule], plus: nothing can be imported into a module
  /// without types, because there is no allowed `type`.
  String _checkImportModule(String module) {
    final id = _checkModule(module);
    if (_catalog.types(id).isEmpty) {
      throw ApiException(
        httpStatus: 400,
        code: ErrorCode.invalidRequest,
        message: 'In diesem Modul ist noch kein Import möglich.',
        details: {'field': 'module', 'value': module},
      );
    }
    return id;
  }

  /// Preferred type if the module knows it, otherwise the first one.
  String _typeFor(String module, String preferred) {
    final types = _catalog.types(module).map((t) => t.id).toList();
    return types.contains(preferred) ? preferred : types.first;
  }

  T _enumParameter<T extends Enum>(
    Map<String, String> parameter,
    String name,
    List<T> values,
    T defaultValue,
    String message,
  ) {
    // Missing or empty: the default, as in the backend.
    final value = parameter[name] ?? '';
    if (value.isEmpty) return defaultValue;
    for (final w in values) {
      if (w.name == value) return w;
    }
    throw ApiException(
      httpStatus: 400,
      code: ErrorCode.invalidParameter,
      message: message,
      details: {'parameter': name, 'value': value},
    );
  }

  // ---------------------------------------------------------------------
  // GET /entries/{id} and /entries/{id}/file
  // ---------------------------------------------------------------------

  @override
  Future<Entry> getEntry(String id) async {
    await _wait(delay);
    _runWorker();
    return _view(_find(id));
  }

  /// The stored entry as the backend returns it (mock/mock_status.dart).
  static Entry _view(Map<String, dynamic> json) =>
      Entry.fromJson(entryView(json));

  @override
  Future<FileContent> getFile(String id) async {
    await _wait(delay);
    final json = _find(id);
    final file = asObject(json['file'], 'file');
    return FileContent(
      bytes: _files[json['id']]!,
      mimeType: readString(file, 'mimeType'),
    );
  }

  static final _objectId = RegExp(r'^[0-9a-fA-F]{24}$');

  Map<String, dynamic> _find(String id) {
    if (!_objectId.hasMatch(id)) {
      throw ApiException(
        httpStatus: 400,
        code: ErrorCode.invalidId,
        message: 'Diese Eintrag-ID ist ungültig.',
      );
    }
    final json = _entries[id.toLowerCase()];
    if (json == null) {
      throw const ApiException(
        httpStatus: 404,
        code: ErrorCode.entryNotFound,
        message: 'Diesen Eintrag gibt es nicht.',
      );
    }
    return json;
  }

  // ---------------------------------------------------------------------
  // POST /entries
  // ---------------------------------------------------------------------

  @override
  Future<Entry> upload(
    Uint8List bytes,
    String fileName, {
    required String module,
    bool background = false,
  }) async {
    // In the background a request only takes as long as the transfer.
    await _wait(background ? delay : uploadDelay);
    _runWorker();

    // 1. Check module, size and type.
    final moduleId = _checkImportModule(module);
    if (bytes.isEmpty) {
      throw const ApiException(
        httpStatus: 400,
        code: ErrorCode.fileMissing,
        message: 'Die Datei ist leer.',
      );
    }
    if (bytes.length > maxFileSize) {
      throw const ApiException(
        httpStatus: 413,
        code: ErrorCode.fileTooLarge,
        message: 'Die Datei ist größer als 10 MB.',
      );
    }
    final mimeType = detectMimeType(bytes);
    if (mimeType == null) {
      throw const ApiException(
        httpStatus: 415,
        code: ErrorCode.unsupportedFileType,
        message:
            'Dieser Dateityp wird nicht unterstützt. '
            'Erlaubt sind JPEG, PNG, HEIC, WebP und PDF.',
      );
    }

    // 2. Duplicate check via the SHA-256 hash, before the model call.
    final hash = _checkDuplicate(
      bytes,
      'Diese Datei hast du schon hochgeladen.',
    );

    if (background) {
      // 3. The daily limit is checked in the request; the model errors only
      // come later, as `error` on the entry (3.1 "In the background").
      if (fileName.toLowerCase().contains('limitreached')) throw _limitReached;
      // Stored as processing, answered with 202; the worker reads it.
      final entry = _store(
        module: moduleId,
        reading: null,
        fileName: fileName,
        mimeType: mimeType,
        bytes: bytes,
        hash: hash,
      );
      _enqueue(entry.id);
      return entry;
    }

    // 3. "Vision LLM": errors can be triggered via the file name.
    _checkTriggers(fileName);

    // 4.–6. Create and store the entry.
    return _store(
      module: moduleId,
      reading: _readFile(moduleId, fileName),
      fileName: fileName,
      mimeType: mimeType,
      bytes: bytes,
      hash: hash,
    );
  }

  /// What the mock "reads" from a file instead of a vision LLM. Every value
  /// is in the text and every fact in the row of its name, so a PDF needs
  /// no review (text layer, row rule) and a photo does (OCR, rule 3).
  _Reading _readFile(String moduleId, String fileName) {
    final date = PlainDate.fromDateTime(_clock().toLocal());
    String two(int n) => n.toString().padLeft(2, '0');
    return _Reading(
      type: _typeFor(moduleId, 'doctor_letter'),
      documentDate: date,
      issuer: 'Mock-Praxis Beispiel',
      fullText:
          'Mock-Praxis Beispiel\n'
          'Dieser Eintrag stammt aus dem Mock, nicht aus einer echten '
          'Auswertung.\n'
          'Befund vom ${two(date.day)}.${two(date.month)}.${date.year}\n'
          'Dateiname: $fileName\n'
          'Blutdruck 120/80 mmHg',
      facts: const [
        {'id': 'f1', 'name': 'Blutdruck', 'value': '120/80', 'unit': 'mmHg'},
      ],
    );
  }

  /// Date `DD.MM.YYYY` in the text (e.g. „vom 21.10.2026“).
  static final _dateInText = RegExp(r'\b(\d{1,2})\.(\d{1,2})\.(\d{4})\b');

  @override
  Future<Entry> importText(String text, {required String module}) async {
    await _wait(uploadDelay);
    _runWorker();

    // 1. Check module and text.
    final moduleId = _checkImportModule(module);
    if (text.trim().isEmpty) {
      throw const ApiException(
        httpStatus: 400,
        code: ErrorCode.fileMissing,
        message: 'Bitte einen Text eingeben.',
      );
    }
    if (text.runes.length > maxTextLength) {
      throw const ApiException(
        httpStatus: 413,
        code: ErrorCode.fileTooLarge,
        message: 'Der Text ist länger als 100 000 Zeichen.',
        details: {'maxChars': maxTextLength},
      );
    }

    // 2. The text is stored as text.txt; duplicates via these bytes.
    final bytes = Uint8List.fromList(utf8.encode(text));
    final hash = _checkDuplicate(
      bytes,
      'Diesen Text hast du schon importiert.',
    );

    // 3. "Language model": triggers as for the file name, here in the text.
    _checkTriggers(text);

    // Instead of a model: first date in the text, first line as the issuer.
    // fullText is the entered text, unchanged (docs/API.md 3.1).
    PlainDate? date;
    for (final hits in _dateInText.allMatches(text)) {
      final day = int.parse(hits[1]!);
      final month = int.parse(hits[2]!);
      final year = int.parse(hits[3]!);
      if (PlainDate.isValid(year, month, day)) {
        date = PlainDate(year, month, day);
        break;
      }
    }
    final firstLine = text
        .split('\n')
        .map((z) => z.trim())
        .firstWhere((z) => z.isNotEmpty);

    // Without a date in the text: the day of the import, marked as such
    // (docs/API.md 3.1). The backend takes the day in Europe/Vienna; the
    // mock the device's local day.
    final importDay = date == null;

    return _store(
      module: moduleId,
      reading: _Reading(
        type: _typeFor(moduleId, 'other'),
        documentDate: date ?? PlainDate.fromDateTime(_clock().toLocal()),
        importDay: importDay,
        issuer: firstLine,
        fullText: text,
        facts: const [],
      ),
      fileName: 'text.txt',
      mimeType: 'text/plain; charset=utf-8',
      bytes: bytes,
      hash: hash,
    );
  }

  /// Throws `409 DUPLICATE` if the hash already exists (across all modules).
  /// Otherwise returns the hash.
  String _checkDuplicate(Uint8List bytes, String message) {
    final hash = sha256.convert(bytes).toString();
    for (final json in _entries.values) {
      if (asObject(json['file'], 'file')['sha256'] == hash) {
        // An entry being read or failed counts as uploaded too; the status
        // says which one it is.
        throw ApiException(
          httpStatus: 409,
          code: ErrorCode.duplicate,
          message: message,
          details: {'entryId': json['id'], 'status': storedStatus(json)},
        );
      }
    }
    return hash;
  }

  /// Model errors for trying out: `unreadable`, `extractionerror` or
  /// `modelerror` in the file name or in the text.
  void _checkTriggers(String content) {
    final lower = content.toLowerCase();
    // The daily limit is checked before the model call (section 1).
    if (lower.contains('limitreached')) throw _limitReached;
    if (lower.contains('unreadable')) throw _unreadable;
    if (lower.contains('extractionerror')) throw _extractionFailed;
    if (lower.contains('modelerror')) throw _modelUnavailable;
  }

  static const _unreadable = ApiException(
    httpStatus: 422,
    code: ErrorCode.unreadable,
    message:
        'Darauf ist kein lesbares Dokument zu erkennen. '
        'Versuche es mit einem schärferen Foto.',
  );

  static const _extractionFailed = ApiException(
    httpStatus: 502,
    code: ErrorCode.extractionFailed,
    message:
        'Das Dokument konnte nicht ausgelesen werden. '
        'Bitte versuche es noch einmal.',
  );

  /// Creates a new entry together with its original file. With a
  /// [reading] it is `ready`; without one it is `processing`, with nothing
  /// read yet (docs/API.md, section 2).
  Entry _store({
    required String module,
    required _Reading? reading,
    required String fileName,
    required String mimeType,
    required Uint8List bytes,
    required String hash,
  }) {
    final id = _newId();
    final json = <String, dynamic>{
      'id': id,
      'module': module,
      ..._notRead,
      'importedAt': formatTimestamp(_clock()),
      'file': <String, dynamic>{
        'id': _newId(),
        'fileName': fileName,
        'mimeType': mimeType,
        'size': bytes.length,
        'sha256': hash,
      },
      'corrections': <dynamic>[],
      'status': EntryStatus.processing.name,
      'error': null,
      'reviewedAt': null,
    };
    _entries[id] = json;
    _files[id] = Uint8List.fromList(bytes);
    if (reading != null) {
      _applyReading(json, reading, checkedAt: json['importedAt'] as String);
    }
    return _view(json);
  }

  /// The read fields of an entry that is `processing` or `failed`: nothing
  /// read yet, `verification` unchecked with reason `not_run`.
  static Map<String, dynamic> get _notRead => {
    'type': null,
    'documentDate': null,
    'documentDateSource': 'document',
    'issuer': null,
    'fullText': '',
    'facts': <dynamic>[],
    'verification': uncheckedVerification(VerificationReason.notRun),
  };

  /// Writes what was read into [json], checks it against what the second
  /// reader sees and sets `ready`.
  void _applyReading(
    Map<String, dynamic> json,
    _Reading reading, {
    required String checkedAt,
  }) {
    final mimeType = asObject(json['file'], 'file')['mimeType'] as String;
    // The mock "reads" its own full text: a text layer for a PDF, OCR for
    // an image, the entered text for a text import.
    final original = mediaType(mimeType) == 'text/plain'
        ? MockOriginal.text(reading.fullText)
        : MockOriginal.page(
            mediaType(mimeType) == 'application/pdf'
                ? VerificationSource.pdfText
                : VerificationSource.ocr,
            reading.fullText.split('\n'),
          );
    json
      ..['type'] = reading.type
      ..['documentDate'] = reading.documentDate?.iso
      ..['documentDateSource'] = reading.importDay ? 'import' : 'document'
      ..['issuer'] = reading.issuer
      ..['fullText'] = reading.fullText
      ..['facts'] = <dynamic>[
        for (final fact in reading.facts) <String, dynamic>{...fact},
      ]
      ..['status'] = EntryStatus.ready.name
      ..['error'] = null;
    json['verification'] = checkEntry(json, original, checkedAt: checkedAt);
    _originals[json['id'] as String] = original;
  }

  // ---------------------------------------------------------------------
  // Background worker (3.1 "In the background", 3.30)
  // ---------------------------------------------------------------------

  /// Entries waiting for the worker, in order, with the time by the mock's
  /// clock at which each is read.
  final _queue = <String, DateTime>{};

  /// When the worker has read everything in [_queue].
  DateTime? _workerFreeAt;

  /// How often each entry was started, for the retry of `modelerror`.
  final _attempts = <String, int>{};

  /// Puts an entry at the end of the worker's queue.
  void _enqueue(String id) {
    final now = _clock();
    final freeAt = _workerFreeAt;
    final start = freeAt != null && freeAt.isAfter(now) ? freeAt : now;
    final readyAt = start.add(
      backgroundDelay ?? Duration(milliseconds: 3000 + _random.nextInt(3001)),
    );
    _workerFreeAt = readyAt;
    _queue[id] = readyAt;
    _attempts[id] = (_attempts[id] ?? 0) + 1;
  }

  /// Finishes every entry whose time has come, in the order of the queue.
  void _runWorker() {
    final now = _clock();
    while (_queue.isNotEmpty) {
      final MapEntry(key: id, value: readyAt) = _queue.entries.first;
      if (readyAt.isAfter(now)) break;
      _queue.remove(id);
      final json = _entries[id];
      if (json != null) {
        _readInBackground(json, checkedAt: formatTimestamp(readyAt));
      }
    }
  }

  /// The worker reads one entry: `failed` for the error triggers in the
  /// file name, otherwise `ready` as after a synchronous upload.
  void _readInBackground(
    Map<String, dynamic> json, {
    required String checkedAt,
  }) {
    final fileName = asObject(json['file'], 'file')['fileName'] as String;
    final lower = fileName.toLowerCase();
    final id = json['id'] as String;
    final error = lower.contains('unreadable')
        ? _unreadable
        : lower.contains('extractionerror')
        ? _extractionFailed
        // An overload: the second attempt works.
        : lower.contains('modelerror') && _attempts[id] == 1
        ? _modelUnavailable
        : null;
    if (error == null) {
      _applyReading(
        json,
        _readFile(json['module'] as String, fileName),
        checkedAt: checkedAt,
      );
      return;
    }
    // Nothing of what was read is kept; the original file stays.
    json
      ..addAll(_notRead)
      ..['status'] = EntryStatus.failed.name
      ..['error'] = {'code': error.code, 'message': error.message};
    _originals.remove(id);
  }

  // ---------------------------------------------------------------------
  // DELETE /entries/{id}
  // ---------------------------------------------------------------------

  @override
  Future<void> deleteEntry(String id) async {
    await _wait(delay);
    final json = _find(id); // 400 INVALID_ID or 404
    // The mock has no chunks; file and entry disappear, in every status.
    // Afterwards the hash is free, the same file can be uploaded again.
    _files.remove(json['id']);
    _originals.remove(json['id']);
    _entries.remove(json['id']);
    _queue.remove(json['id']);
    _attempts.remove(json['id']);
  }

  // ---------------------------------------------------------------------
  // POST /entries/{id}/retry and PUT /entries/{id}/review
  // ---------------------------------------------------------------------

  @override
  Future<Entry> retryEntry(String id) async {
    await _wait(delay);
    _runWorker();
    final json = _find(id); // 400 INVALID_ID or 404
    final status = storedStatus(json);
    if (status != EntryStatus.failed.name) {
      throw ApiException(
        httpStatus: 409,
        code: ErrorCode.entryNotFailed,
        message: 'Dieser Eintrag muss nicht erneut verarbeitet werden.',
        details: {'status': status},
      );
    }
    // id, importedAt and the original file stay; back to the end of the
    // worker's queue.
    json
      ..['status'] = EntryStatus.processing.name
      ..['error'] = null;
    _enqueue(json['id'] as String);
    return _view(json);
  }

  @override
  Future<Entry> reviewEntry(String id) async {
    await _wait(delay);
    _runWorker();
    final json = _find(id);
    _checkReady(json);
    // Calling again changes nothing: the first review stays.
    json['reviewedAt'] ??= formatTimestamp(_clock());
    return _view(json);
  }

  /// `409 ENTRY_NOT_READY` for an entry that is `processing` or `failed`:
  /// it cannot be corrected or reviewed yet.
  void _checkReady(Map<String, dynamic> json) {
    final status = storedStatus(json);
    if (status == EntryStatus.ready.name) return;
    throw ApiException(
      httpStatus: 409,
      code: ErrorCode.entryNotReady,
      message: status == EntryStatus.failed.name
          ? 'Dieser Eintrag konnte nicht verarbeitet werden.'
          : 'Dieser Eintrag wird noch verarbeitet.',
      details: {'status': status},
    );
  }

  /// ID in the style of a MongoDB ObjectId: 24 hex characters.
  String _newId() {
    String id;
    do {
      final seconds = _clock().millisecondsSinceEpoch ~/ 1000;
      final randomPart = [
        for (var i = 0; i < 5; i++)
          _random.nextInt(256).toRadixString(16).padLeft(2, '0'),
      ].join();
      _counter = (_counter + 1) & 0xFFFFFF;
      id =
          seconds.toRadixString(16).padLeft(8, '0') +
          randomPart +
          _counter.toRadixString(16).padLeft(6, '0');
    } while (_entries.containsKey(id));
    return id;
  }

  // ---------------------------------------------------------------------
  // PATCH /entries/{id}
  // ---------------------------------------------------------------------

  @override
  Future<Entry> correct(String id, EntryPatch patch) =>
      correctWithJson(id, patch.toJson());

  /// Like [correct], but with a raw JSON body. This makes it possible to
  /// test invalid requests too that cannot be created with [EntryPatch]
  /// (e.g. `"documentDate": "15.10.2026"`).
  @visibleForTesting
  Future<Entry> correctWithJson(String id, Map<String, dynamic> body) async {
    await _wait(delay);
    _runWorker();
    final json = _find(id);
    // As in the backend: the status before the body.
    _checkReady(json);

    // 1. Check everything. If any part is invalid, nothing is changed.
    final changes = _checkPatch(json, body);

    // 2. and 3. Write the values and maintain `corrections`.
    final timestamp = formatTimestamp(_clock());
    var changed = false;
    // A date set from the import day was never recognized: a request with
    // documentDate starts from null and removes the mark (docs/API.md 3.5).
    if (json['documentDateSource'] == 'import' &&
        changes.any((change) => change.$1 == 'documentDate')) {
      json['documentDate'] = null;
      json['documentDateSource'] = 'document';
      changed = true;
    }
    for (final (field, newValue) in changes) {
      if (_set(json, field, newValue, timestamp)) changed = true;
    }

    // 4. If a value changed, check again against the stored original (no
    // new OCR run). An unchecked entry stays unchecked.
    final original = _originals[json['id']];
    if (changed && original != null) {
      json['verification'] = checkEntry(json, original, checkedAt: timestamp);
    }
    return _view(json);
  }

  static const _correctable = {'type', 'documentDate', 'issuer', 'facts'};
  static const _notCorrectable = {
    'id',
    'module',
    'importedAt',
    'fullText',
    'file',
    'corrections',
  };

  /// Checks the body and returns the changes as a list of
  /// (field path, new value).
  List<(String, String?)> _checkPatch(
    Map<String, dynamic> json,
    Map<String, dynamic> body,
  ) {
    if (body.isEmpty) {
      throw _invalid('Die Anfrage enthält keine Änderung.');
    }
    for (final field in body.keys) {
      if (_notCorrectable.contains(field)) {
        throw _notCorrectableError(field);
      }
      if (!_correctable.contains(field)) {
        throw _invalid('Unbekanntes Feld: $field.', {
          'field': field,
          'reason': 'unknown_field',
        });
      }
    }

    final result = <(String, String?)>[];

    if (body.containsKey('type')) {
      final type = body['type'];
      // A type only applies within the module the entry belongs to.
      final allowed = [
        for (final t in _catalog.types(json['module'] as String)) t.id,
      ];
      if (type is! String || !allowed.contains(type)) {
        throw _invalid('Unbekannter Typ. Erlaubt sind ${allowed.join(', ')}.', {
          'field': 'type',
          // For anything but a text the backend says „Der Typ muss ein Text
          // sein.“; its reasons would show that instead.
          if (type is String) 'reason': 'unknown_value',
          'value': ?type,
        });
      }
      result.add(('type', type));
    }

    if (body.containsKey('documentDate')) {
      final value = body['documentDate'];
      if (value == null) {
        result.add(('documentDate', null));
      } else if (value is String && PlainDate.tryParse(value) != null) {
        result.add(('documentDate', value));
      } else if (value is String && PlainDate.format.hasMatch(value)) {
        throw _invalid('Das Dokumentdatum ist kein gültiges Kalenderdatum.', {
          'field': 'documentDate',
          'reason': 'invalid_format',
          'value': value,
        });
      } else {
        throw _invalid(
          'Das Dokumentdatum muss im Format JJJJ-MM-TT angegeben werden.',
          {
            'field': 'documentDate',
            'reason': value is String ? 'invalid_format' : 'wrong_type',
            'value': value,
          },
        );
      }
    }

    if (body.containsKey('issuer')) {
      final value = body['issuer'];
      if (value != null && value is! String) {
        throw _invalid('Die Quelle muss ein Text oder null sein.', {
          'field': 'issuer',
          'reason': 'wrong_type',
          'value': value,
        });
      }
      // Remove whitespace; if nothing remains, it counts as null (3.5).
      result.add(('issuer', _trimToNull(value as String?)));
    }

    if (body.containsKey('facts')) {
      final facts = body['facts'];
      if (facts is! List) {
        throw _invalid('"facts" muss eine Liste sein.', {
          'field': 'facts',
          'reason': 'wrong_type',
        });
      }
      final existingIds = {
        for (final fact in json['facts'] as List) (fact as Map)['id'],
      };
      final seen = <String>{};
      for (final element in facts) {
        if (element is! Map<String, dynamic>) {
          throw _invalid('Jede Info muss ein Objekt sein.', {
            'field': 'facts',
            'reason': 'wrong_type',
          });
        }
        final id = element['id'];
        if (id is! String || id.isEmpty) {
          throw _invalid('Jede Info braucht eine id.', {
            'field': 'facts',
            'reason': 'required',
          });
        }
        if (!seen.add(id)) {
          throw _invalid('Die Info $id kommt mehrfach vor.', {
            'field': 'facts',
            'reason': 'duplicate',
            'factId': id,
          });
        }
        for (final key in element.keys) {
          if (key == 'name') {
            throw _notCorrectableError('facts.$id.name');
          }
          if (!{'id', 'value', 'unit'}.contains(key)) {
            throw _invalid('Unbekanntes Feld: facts.$id.$key.', {
              'field': 'facts.$id.$key',
              'reason': 'unknown_field',
            });
          }
        }
        if (!element.containsKey('value') && !element.containsKey('unit')) {
          throw _invalid('Die Info $id enthält keine Änderung.', {
            'field': 'facts',
            'reason': 'no_change',
            'factId': id,
          });
        }
        if (!existingIds.contains(id)) {
          throw ApiException(
            httpStatus: 404,
            code: ErrorCode.factNotFound,
            message: 'Diese Info gibt es in dem Eintrag nicht.',
            details: {'factId': id},
          );
        }
        if (element.containsKey('value')) {
          final value = element['value'];
          if (value is! String) {
            throw _invalid('Der Wert muss ein Text sein.', {
              'field': 'facts.$id.value',
              'reason': value == null ? 'required' : 'wrong_type',
              'value': ?value,
            });
          }
          // A fact always has a value: empty is an error (3.5).
          if (value.trim().isEmpty) {
            throw _invalid('Der Wert darf nicht leer sein.', {
              'field': 'facts.$id.value',
              'reason': 'required',
              'value': value,
            });
          }
          result.add(('facts.$id.value', value.trim()));
        }
        if (element.containsKey('unit')) {
          final unit = element['unit'];
          if (unit != null && unit is! String) {
            throw _invalid('Die Einheit muss ein Text oder null sein.', {
              'field': 'facts.$id.unit',
              'reason': 'wrong_type',
              'value': unit,
            });
          }
          result.add(('facts.$id.unit', _trimToNull(unit as String?)));
        }
      }
    }
    return result;
  }

  /// Removes whitespace at the start and end; an empty string becomes `null`.
  static String? _trimToNull(String? text) {
    final trimmed = text?.trim();
    return (trimmed == null || trimmed.isEmpty) ? null : trimmed;
  }

  /// Sets a field and maintains `corrections` according to the rules from
  /// docs/API.md, section 2:
  /// - A field whose value does not change creates no correction.
  /// - At most one correction per field; `recognized` stays the original.
  /// - Back to the recognized value: the correction is removed.
  ///
  /// Returns whether the value changed.
  bool _set(
    Map<String, dynamic> json,
    String field,
    String? newValue,
    String correctedAt,
  ) {
    final old = _read(json, field);
    if (old == newValue) return false;

    final corrections = json['corrections'] as List;
    final index = corrections.indexWhere((k) => (k as Map)['field'] == field);
    // Without a correction yet, the current value is the recognized one.
    final recognized = index >= 0
        ? (corrections[index] as Map)['recognized'] as String?
        : old;

    _write(json, field, newValue);

    if (newValue == recognized) {
      if (index >= 0) corrections.removeAt(index);
    } else if (index >= 0) {
      final correction = corrections[index] as Map<String, dynamic>;
      correction['corrected'] = newValue;
      correction['correctedAt'] = correctedAt;
    } else {
      corrections.add(<String, dynamic>{
        'field': field,
        'recognized': recognized,
        'corrected': newValue,
        'correctedAt': correctedAt,
      });
    }
    return true;
  }

  String? _read(Map<String, dynamic> json, String field) {
    final (fact, key) = _target(json, field);
    return fact[key] as String?;
  }

  void _write(Map<String, dynamic> json, String field, String? value) {
    final (target, key) = _target(json, field);
    // A unit without a value is missing from the JSON entirely ("optional").
    if (value == null && field.startsWith('facts.')) {
      target.remove(key);
    } else {
      target[key] = value;
    }
  }

  /// Returns the map and the key under which a field path is stored.
  (Map<String, dynamic>, String) _target(
    Map<String, dynamic> json,
    String field,
  ) {
    if (!field.startsWith('facts.')) return (json, field);
    final parts = field.split('.'); // facts, <id>, value|unit
    final fact = (json['facts'] as List)
        .cast<Map<String, dynamic>>()
        .firstWhere((i) => i['id'] == parts[1]);
    return (fact, parts[2]);
  }

  ApiException _invalid(String message, [Map<String, dynamic>? details]) =>
      ApiException(
        httpStatus: 400,
        code: ErrorCode.invalidRequest,
        message: message,
        details: details ?? const {},
      );

  ApiException _notCorrectableError(String field) => ApiException(
    httpStatus: 400,
    code: ErrorCode.fieldNotCorrectable,
    message: 'Das Feld $field kann nicht korrigiert werden.',
    details: {'field': field},
  );

  // ---------------------------------------------------------------------
  // POST /questions
  // ---------------------------------------------------------------------

  static const maxQuestionLength = 500;

  @override
  Future<List<Series>> listSeries({required String module}) async {
    await _wait(delay);
    _runWorker();
    final moduleId = _checkModuleParameter(module);
    final series = mockSeries(_entries.values, moduleId);
    // The mock does not build series from fields and rows: as long as the
    // card is there, its series is the one of the example.
    if (moduleId != 'health' || !_entries.containsKey(infusionCardId)) {
      return series;
    }
    return [
      ...series,
      ...readList(
        asObject(jsonDecode(infusionSeriesExample), 'series'),
        'series',
        Series.fromJson,
      ),
    ]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  }

  @override
  Future<List<Kind>> listKinds({required String module}) async {
    final language = _answerLanguage;
    await _wait(delay);
    if (!withKinds) {
      throw const ApiException(
        httpStatus: 404,
        code: ErrorCode.notFound,
        message: 'Diese Adresse gibt es nicht.',
      );
    }
    return _checkModuleParameter(module) == 'health'
        ? _kinds(language == 'de' ? kindsExampleDe : kindsExampleEn)
        : const [];
  }

  static List<Kind> _kinds(String example) =>
      readList(asObject(jsonDecode(example), 'kinds'), 'kinds', Kind.fromJson);

  @override
  Future<Answer> ask(String question, {required String module}) async {
    // Before the wait: the real client sends the language with the request.
    final language = _answerLanguage;
    await _wait(delay);
    // As in the backend: check the question first, then the module.
    if (question.trim().isEmpty) {
      throw const ApiException(
        httpStatus: 400,
        code: ErrorCode.questionMissing,
        message: 'Bitte stelle eine Frage.',
      );
    }
    // As in the backend, without details (docs/API.md 3.6).
    if (question.runes.length > maxQuestionLength) {
      throw const ApiException(
        httpStatus: 400,
        code: ErrorCode.questionTooLong,
        message:
            'Die Frage ist zu lang. Erlaubt sind höchstens '
            '$maxQuestionLength Zeichen.',
      );
    }
    final moduleId = _checkModule(module);
    final words = _words(question).where((w) => !_stopWords.contains(w));
    if (words.contains('limitreached')) throw _limitReached;
    if (words.contains('modelerror')) throw _searchUnavailable;

    // Instead of vector search: a simple word search in the lines of the
    // full text. A line scores per question word contained in one of its
    // words (or the other way round, so "Hämoglobinwert" finds "Hämoglobin").
    final searchWords = words.where((w) => w.length >= 4).toSet();
    final hits = <(int, Map<String, dynamic>, String)>[];
    // Only search read documents of the chosen module: an entry being read
    // or failed is never a source (3.6).
    _runWorker();
    final searched = _entries.values.where(
      (j) =>
          j['module'] == moduleId && storedStatus(j) == EntryStatus.ready.name,
    );
    for (final json in searched) {
      for (final line in (json['fullText'] as String).split('\n')) {
        final lineWords = _words(line).where((w) => w.length >= 4).toList();
        final score = searchWords
            .where((s) => lineWords.any((z) => z.contains(s) || s.contains(z)))
            .length;
        if (score > 0) hits.add((score, json, line.trim()));
      }
    }
    final texts = _answerTexts[language]!;
    if (hits.isEmpty) {
      return Answer(answer: texts.notFound, found: false, sources: const []);
    }

    // At most two chunks with the best score.
    hits.sort((a, b) => b.$1.compareTo(a.$1));
    final best = hits.where((t) => t.$1 == hits.first.$1).take(2);
    final sources = <Source>[];
    final sentences = <String>[];
    final names = lookupAppLocalizations(Locale(language));
    for (final (_, json, excerpt) in best) {
      final summary = EntrySummary.fromJson(json);
      // Only ready entries are searched, and they always have a type.
      final type = summary.type!;
      final number = sources.length + 1;
      sources.add(
        Source(
          number: number,
          entryId: summary.id,
          module: summary.module,
          type: type,
          issuer: summary.issuer,
          documentDate: summary.documentDate,
          excerpt: excerpt,
        ),
      );
      // The excerpt stays as it is in the document.
      sentences.add(
        texts.hit(
          _catalog.typeName(names, summary.module, type),
          summary.issuer,
          summary.documentDate,
          excerpt,
          number,
        ),
      );
    }
    return Answer(answer: sentences.join(' '), found: true, sources: sources);
  }

  static final _wordPattern = RegExp(r'[\p{L}\p{N}]+', unicode: true);

  static Iterable<String> _words(String text) =>
      _wordPattern.allMatches(text.toLowerCase()).map((m) => m[0]!);

  // German on purpose, like the sample documents: filler words of a German
  // question would hit lines that say nothing about it.
  static const _stopWords = {
    'aber',
    'alle',
    'auch',
    'beim',
    'bitte',
    'dass',
    'diese',
    'dieser',
    'dokument',
    'dokumente',
    'dokumenten',
    'eine',
    'einem',
    'einen',
    'einer',
    'gibt',
    'habe',
    'haben',
    'hatte',
    'hatten',
    'meine',
    'meinem',
    'meinen',
    'meiner',
    'nach',
    'nicht',
    'noch',
    'oder',
    'sind',
    'stand',
    'steht',
    'über',
    'unter',
    'wann',
    'warum',
    'welche',
    'welchem',
    'welchen',
    'welcher',
    'welches',
    'wieso',
    'wurde',
    'wurden',
    'werden',
    'zeig',
    'zeige',
  };

  // ---------------------------------------------------------------------
  // POST /transcriptions and GET /status
  // ---------------------------------------------------------------------

  /// Fixed sample text instead of a speech recognition. It stands for what a
  /// user says, so it is in the language of the recording (German), whatever
  /// language the app has. It has numbers with units, so that
  /// their marks in the app can be seen (`widgets/quantity_highlight.dart`).
  static const sampleTranscript =
      'Notiz vom 12.11.2026 nach dem Arzttermin. Kniegelenk rechts, '
      'leichter Erguss. Ibuprofen 400 Milligramm dreimal täglich für eine '
      'Woche. TSH 2,5 Milliunits pro Liter, Blutdruck 130/85 mmHg, '
      'Temperatur 37,6 Grad.';

  @override
  Future<Transcript> transcribe(Uint8List bytes, String fileName) async {
    await _wait(transcriptionDelay);

    // 1. Size and format, as in docs/API.md 3.9 (messages from the table).
    if (bytes.isEmpty) {
      throw const ApiException(
        httpStatus: 400,
        code: ErrorCode.fileMissing,
        message: 'Bitte eine Aufnahme mitschicken.',
      );
    }
    if (bytes.length > maxFileSize) {
      throw const ApiException(
        httpStatus: 413,
        code: ErrorCode.fileTooLarge,
        message: 'Die Aufnahme ist größer als 10 MB.',
      );
    }
    if (detectAudioType(bytes) == null) {
      throw const ApiException(
        httpStatus: 415,
        code: ErrorCode.unsupportedFileType,
        message:
            'Dieses Audioformat wird nicht unterstützt. Erlaubt sind M4A, '
            '3GP, AMR, WAV, OGG, WebM, MP3 und FLAC.',
      );
    }

    // 2. "Speech recognition": switched off or failing, or errors
    // triggered via the file name.
    final lower = fileName.toLowerCase();
    if (lower.contains('limitreached')) throw _limitReached;
    if (speechStatus != SpeechStatus.ok || lower.contains('modelerror')) {
      throw _speechUnavailable;
    }
    if (lower.contains('toolong')) {
      throw const ApiException(
        httpStatus: 413,
        code: ErrorCode.audioTooLong,
        message:
            'Die Aufnahme ist länger als 5 Minuten. Bitte kürzer sprechen '
            'oder aufteilen.',
        details: {'maxSeconds': maxRecordingSeconds},
      );
    }
    if (lower.contains('unreadable')) {
      throw const ApiException(
        httpStatus: 422,
        code: ErrorCode.unreadable,
        message: 'Die Aufnahme lässt sich nicht abspielen.',
      );
    }
    if (lower.contains('nospeech')) {
      throw const ApiException(
        httpStatus: 422,
        code: ErrorCode.noSpeech,
        message: 'In der Aufnahme ist keine Sprache zu hören.',
      );
    }

    // 3. Only the text comes back; nothing is stored (3.9).
    return const Transcript(
      text: sampleTranscript,
      durationSeconds: 21.4,
      language: 'de',
      engine: 'Mock',
    );
  }

  @override
  Future<ServerStatus> getStatus() async {
    await _wait(delay, access: _Access.public);
    return ServerStatus(status: 'ok', database: 'ok', speech: speechStatus);
  }

  // ---------------------------------------------------------------------
  // Accounts and login (3.10–3.15)
  // ---------------------------------------------------------------------

  @override
  void useToken(String? token) => _token = token;

  @override
  Future<LoginResult> login(String username, String password) async {
    await _wait(delay, access: _Access.public);
    if (username.trim().isEmpty || password.isEmpty) {
      throw _invalid('Bitte Benutzername und Passwort schicken.');
    }
    // As in the backend: trimmed and lowercase, the password exactly as sent.
    final name = username.trim().toLowerCase();
    _checkLock(name);
    final user = _users[name];
    if (user == null ||
        utf8.encode(password).length > maxPasswordBytes ||
        user.password != password) {
      _countFailure(name);
      throw const ApiException(
        httpStatus: 401,
        code: ErrorCode.invalidCredentials,
        message: 'Benutzername oder Passwort stimmt nicht.',
      );
    }
    _failures.remove(name);
    final token = _newToken();
    _sessions[token] = name;
    _token = token;
    return LoginResult(
      token: token,
      expiresAt: _clock().add(const Duration(days: 180)),
      user: user.toUser(withTimeZone: false),
    );
  }

  @override
  Future<void> logout() async {
    try {
      await _wait(delay, access: _Access.duringPasswordChange);
      _sessions.remove(_token);
    } finally {
      _token = null;
    }
  }

  @override
  Future<User> me() async {
    final user = await _wait(delay, access: _Access.duringPasswordChange);
    return user!.toUser();
  }

  @override
  Future<User> updateDisplayName(String displayName) async {
    final user = (await _wait(delay))!;
    final trimmed = displayName.trim();
    _checkText(
      trimmed,
      50,
      'displayName',
      'Der Anzeigename muss 1 bis 50 Zeichen lang sein.',
    );
    user.displayName = trimmed;
    return user.toUser();
  }

  /// A short text (display name, consent version): 1 to [maxChars]
  /// characters, no control characters.
  void _checkText(String trimmed, int maxChars, String field, String message) {
    final reason = trimmed.isEmpty ? 'required' : textReason(trimmed, maxChars);
    if (reason == null) return;
    throw _invalid(message, {
      'field': field,
      'reason': reason,
      if (reason == 'too_long') 'max': maxChars,
    });
  }

  /// bcrypt's limit in the backend (3.14).
  static const maxPasswordBytes = 72;

  @override
  Future<void> changePassword(
    String currentPassword,
    String newPassword,
  ) async {
    final user = (await _wait(delay, access: _Access.duringPasswordChange))!;
    // Order as in the backend: lock, current password, new password.
    _checkLock(user.username);
    if (currentPassword != user.password) {
      _countFailure(user.username);
      throw const ApiException(
        httpStatus: 400,
        code: ErrorCode.wrongPassword,
        message: 'Das bisherige Passwort stimmt nicht.',
      );
    }
    ApiException weak(String message, Map<String, dynamic> rule) =>
        ApiException(
          httpStatus: 400,
          code: ErrorCode.weakPassword,
          message: message,
          details: {'field': 'newPassword', ...rule},
        );
    if (newPassword.runes.length < 10) {
      throw weak('Das neue Passwort muss mindestens 10 Zeichen lang sein.', {
        'reason': 'too_short',
        'min': 10,
      });
    }
    if (utf8.encode(newPassword).length > maxPasswordBytes) {
      throw weak(
        'Das neue Passwort ist zu lang. Erlaubt sind höchstens 72 Byte, '
        'Umlaute zählen doppelt.',
        {'reason': 'too_long', 'max': maxPasswordBytes},
      );
    }
    if (newPassword == currentPassword) {
      throw weak('Das neue Passwort muss sich vom bisherigen unterscheiden.', {
        'reason': 'no_change',
      });
    }
    user
      ..password = newPassword
      ..mustChangePassword = false;
    // All other tokens of the account end; this one stays valid.
    _sessions.removeWhere((t, name) => name == user.username && t != _token);
  }

  @override
  Future<void> recordConsent(String version) async {
    final user = (await _wait(delay))!;
    final trimmed = version.trim();
    _checkText(
      trimmed,
      100,
      'version',
      'Bitte die Version des Hinweises schicken.',
    );
    user.consentVersion = trimmed;
  }

  @override
  Future<User> updateTimeZone(String timeZone) async {
    final user = (await _wait(delay))!;
    if (!isAcceptedTimeZone(timeZone)) {
      throw _invalid('Unbekannte Zeitzone.', {
        'field': 'timeZone',
        'reason': timeZone.trim().isEmpty ? 'required' : 'unknown_value',
        'value': timeZone,
      });
    }
    user.timeZone = timeZone;
    return user.toUser();
  }

  // ---------------------------------------------------------------------
  // Routines (3.16–3.27)
  // ---------------------------------------------------------------------

  /// Routines and logs; occurrences, status and progress computed as in
  /// the backend (mock/mock_routines.dart).
  late final _routines = MockRoutines(
    clock: _clock,
    isKnownModule: _isKnownModule,
  );

  @override
  Future<List<Routine>> listRoutines({required String module}) async {
    final user = (await _wait(delay))!;
    return _routines.list(module, user.timeZone);
  }

  @override
  Future<Routine> createRoutine(NewRoutine routine) =>
      createRoutineFromJson(routine.toJson());

  /// Like [createRoutine], with a raw body (`null`: not a JSON object), to
  /// test the backend's checks with any request.
  @visibleForTesting
  Future<Routine> createRoutineFromJson(Map<String, dynamic>? body) async {
    final user = (await _wait(delay))!;
    return _routines.create(body, user.timeZone);
  }

  @override
  Future<Routine> getRoutine(String id) async {
    final user = (await _wait(delay))!;
    return _routines.get(id, user.timeZone);
  }

  @override
  Future<Routine> updateRoutine(String id, RoutinePatch patch) =>
      updateRoutineFromJson(id, patch.toJson());

  /// Like [updateRoutine], with a raw body.
  @visibleForTesting
  Future<Routine> updateRoutineFromJson(
    String id,
    Map<String, dynamic>? body,
  ) async {
    final user = (await _wait(delay))!;
    return _routines.update(id, body, user.timeZone);
  }

  @override
  Future<Routine> pauseRoutine(String id, {PlainDate? until}) =>
      pauseRoutineFromJson(id, {if (until != null) 'until': until.iso});

  /// Like [pauseRoutine], with a raw body.
  @visibleForTesting
  Future<Routine> pauseRoutineFromJson(
    String id,
    Map<String, dynamic>? body,
  ) async {
    final user = (await _wait(delay))!;
    return _routines.pause(id, body, user.timeZone);
  }

  @override
  Future<Routine> resumeRoutine(String id) async {
    final user = (await _wait(delay))!;
    return _routines.resume(id, user.timeZone);
  }

  @override
  Future<void> deleteRoutine(String id) async {
    await _wait(delay);
    _routines.delete(id);
  }

  @override
  Future<OccurrenceList> listOccurrences({
    required String module,
    PlainDate? from,
    PlainDate? to,
  }) => listOccurrencesWithParameters({
    'module': module,
    if (from != null) 'from': from.iso,
    if (to != null) 'to': to.iso,
  });

  /// Like [listOccurrences], with raw query parameters.
  @visibleForTesting
  Future<OccurrenceList> listOccurrencesWithParameters(
    Map<String, String> parameters,
  ) async {
    final user = (await _wait(delay))!;
    return _routines.occurrences(parameters, user.timeZone);
  }

  @override
  Future<List<RoutineLog>> listRoutineLogs(
    String id, {
    PlainDate? from,
    PlainDate? to,
  }) => listRoutineLogsWithParameters(id, {
    if (from != null) 'from': from.iso,
    if (to != null) 'to': to.iso,
  });

  /// Like [listRoutineLogs], with raw query parameters.
  @visibleForTesting
  Future<List<RoutineLog>> listRoutineLogsWithParameters(
    String id,
    Map<String, String> parameters,
  ) async {
    final user = (await _wait(delay))!;
    return _routines.logs(id, parameters, user.timeZone);
  }

  @override
  Future<RoutineLog> addRoutineLog(String id, NewRoutineLog log) =>
      addRoutineLogFromJson(id, log.toJson());

  /// Like [addRoutineLog], with a raw body, e.g. with `takenAt`.
  @visibleForTesting
  Future<RoutineLog> addRoutineLogFromJson(
    String id,
    Map<String, dynamic>? body,
  ) async {
    final user = (await _wait(delay))!;
    return _routines.addLog(id, body, user.timeZone);
  }

  @override
  Future<void> deleteRoutineLog(String id, String logId) async {
    await _wait(delay);
    _routines.deleteLog(id, logId);
  }

  /// Creates a session for [username] without a login and returns its
  /// token, e.g. to start a test already logged in. With [consent] the user
  /// has agreed to the current notice, without it not at all; the password
  /// change is done.
  @visibleForTesting
  String signInForTest(String username, {bool consent = true}) {
    final user = _users[username]!;
    user.mustChangePassword = false;
    user.consentVersion = consent ? notice.consentVersion : null;
    final token = _newToken();
    _sessions[token] = username;
    return token;
  }

  /// Ends every session, as if all tokens expired. The next call answers
  /// `401 UNAUTHORIZED`.
  @visibleForTesting
  void expireAllSessions() => _sessions.clear();

  /// Sets the consent version stored for a user (e.g. an old one).
  @visibleForTesting
  void setConsentVersion(String username, String? version) =>
      _users[username]!.consentVersion = version;

  /// Demands a password change, as if an administrator reset the password
  /// while the app was open. Calls then answer `403`.
  @visibleForTesting
  void requirePasswordChange(String username) =>
      _users[username]!.mustChangePassword = true;

  /// The user as the mock stores it, for checks in tests.
  @visibleForTesting
  User userForTest(String username) => _users[username]!.toUser();

  /// 429 while [username] is locked after failed attempts.
  void _checkLock(String username) {
    final until = _lockedUntil[username];
    if (until == null) return;
    final remaining = until.difference(_clock());
    if (remaining <= Duration.zero) {
      _lockedUntil.remove(username);
      return;
    }
    final seconds = (remaining.inMilliseconds / 1000).ceil();
    throw ApiException(
      httpStatus: 429,
      code: ErrorCode.tooManyAttempts,
      message:
          'Zu viele Fehlversuche. Bitte versuche es in einigen Minuten '
          'erneut.',
      details: {'retryAfterSeconds': seconds},
    );
  }

  void _countFailure(String username) {
    final count = (_failures[username] ?? 0) + 1;
    if (count >= maxFailedAttempts) {
      _failures.remove(username);
      _lockedUntil[username] = _clock().add(lockDuration);
    } else {
      _failures[username] = count;
    }
  }

  /// 43 characters like the backend's token (32 random bytes, base64url).
  String _newToken() {
    final random = Random.secure();
    final bytes = [for (var i = 0; i < 32; i++) random.nextInt(256)];
    return base64Url.encode(bytes).replaceAll('=', '');
  }

  static const _speechUnavailable = ApiException(
    httpStatus: 503,
    code: ErrorCode.modelUnavailable,
    message:
        'Die Spracherkennung ist gerade nicht erreichbar. Bitte später noch '
        'einmal versuchen.',
  );

  // ---------------------------------------------------------------------
  // Shared
  // ---------------------------------------------------------------------

  /// Reading a document: the text of a failed entry in the backend
  /// (core.EntryErrorModelUnavailable).
  static const _modelUnavailable = ApiException(
    httpStatus: 503,
    code: ErrorCode.modelUnavailable,
    message:
        'Die Texterkennung ist gerade nicht erreichbar. '
        'Bitte versuche es später noch einmal.',
  );

  /// Asking a question: the backend's text of POST /questions.
  static const _searchUnavailable = ApiException(
    httpStatus: 503,
    code: ErrorCode.modelUnavailable,
    message:
        'Die Suche ist gerade nicht erreichbar. '
        'Bitte versuche es später noch einmal.',
  );

  /// Waits, then checks the token like the backend: first `401`, then `403`
  /// for a start password (docs/API.md section 1). Returns the logged-in
  /// user, `null` for public endpoints.
  Future<_MockUser?> _wait(
    Duration duration, {
    _Access access = _Access.user,
  }) async {
    if (duration > Duration.zero) await Future<void>.delayed(duration);
    if (simulateError) {
      throw const ApiException(
        httpStatus: 500,
        code: ErrorCode.internalError,
        message:
            'Da ist im Backend etwas schiefgegangen. '
            'Bitte versuche es später noch einmal.',
      );
    }
    if (access == _Access.public) return null;
    final user = _users[_sessions[_token]];
    if (user == null) {
      throw const ApiException(
        httpStatus: 401,
        code: ErrorCode.unauthorized,
        message: 'Bitte melde dich an.',
      );
    }
    if (user.mustChangePassword && access != _Access.duringPasswordChange) {
      throw const ApiException(
        httpStatus: 403,
        code: ErrorCode.passwordChangeRequired,
        message: 'Bitte ändere zuerst dein Startpasswort.',
      );
    }
    return user;
  }

  static const _limitReached = ApiException(
    httpStatus: 429,
    code: ErrorCode.limitReached,
    message: 'Du hast dein Tageslimit erreicht. Morgen geht es weiter.',
  );
}

/// Who may call an endpoint of the mock.
enum _Access {
  /// `/status` and the login: no token.
  public,

  /// `GET /me`, `POST /me/password`, `POST /auth/logout`: also with a start
  /// password.
  duringPasswordChange,

  /// Everything else.
  user,
}

/// An account of the mock. Mutable: password, display name and consent
/// change through the API.
class _MockUser {
  _MockUser({
    required this.id,
    required this.username,
    required this.password,
    required this.mustChangePassword,
  }) : displayName = username;

  final String id;
  final String username;
  String password;
  String displayName;
  bool mustChangePassword;
  String? consentVersion;

  /// `Europe/Vienna` until the app sets another one (3.12).
  String timeZone = 'Europe/Vienna';

  /// As `GET /me` returns it. The login response has no `timeZone` (3.13),
  /// so [login] passes `withTimeZone: false`.
  User toUser({bool withTimeZone = true}) => User(
    id: id,
    username: username,
    displayName: displayName,
    mustChangePassword: mustChangePassword,
    consentVersion: consentVersion,
    timeZone: withTimeZone ? timeZone : null,
  );
}

/// What the mock "read" from a file or a text, instead of a model.
class _Reading {
  const _Reading({
    required this.type,
    required this.documentDate,
    required this.issuer,
    required this.fullText,
    required this.facts,
    this.importDay = false,
  });

  final String type;
  final PlainDate? documentDate;

  /// [documentDate] is the day of the import, not from the text.
  final bool importDay;
  final String? issuer;
  final String fullText;
  final List<Map<String, dynamic>> facts;
}

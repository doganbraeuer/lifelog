import 'dart:typed_data';

import 'json_helpers.dart';
import 'plain_date.dart';
import 'verification.dart';

/// Where the document date comes from (`documentDateSource`, docs/API.md,
/// section 2).
enum DocumentDateSource {
  /// From the document or the entered text (or there is none).
  document,

  /// A text import named no date; the backend set the day of the import.
  /// Shown as „(Importdatum)“ with the time of the import. (`import` cannot
  /// be a name in Dart.)
  importDay;

  /// `"import"` → [importDay]; anything else, also a missing field (older
  /// backend), → [document].
  static DocumentDateSource fromJson(String? value) =>
      value == 'import' ? importDay : document;

  String get json => this == importDay ? 'import' : 'document';
}

/// How far an entry has been read (`status`, docs/API.md, section 2
/// "Processing status and review"). Never just "status" in code:
/// `verification.status` exists too.
enum EntryStatus {
  /// Accepted with `mode=background`, being read on the server. Nothing is
  /// read yet: no type, date, issuer or facts.
  processing,

  /// Read and stored, like every entry before background uploads.
  ready,

  /// Reading failed, see [EntrySummary.error]. The original is kept.
  failed;

  /// The value from the JSON; `null` if it is missing or unknown (e.g. a
  /// status a newer backend adds).
  static EntryStatus? fromJson(Object? value) =>
      values.where((s) => s.name == value).firstOrNull;
}

/// Why reading a failed entry failed (`error`): code and German message, the
/// same as a synchronous upload answers. Shown through `entryErrorText` in
/// `lib/l10n/error_texts.dart`.
class EntryError {
  const EntryError({required this.code, required this.message});

  /// `null` for JSON `null`.
  static EntryError? fromJson(Object? json) {
    if (json == null) return null;
    final object = asObject(json, 'error');
    return EntryError(
      code: readString(object, 'code'),
      message: readString(object, 'message'),
    );
  }

  final String code;
  final String message;
}

/// Why an entry needs a review: `reviewReasons[].reason` (docs/API.md,
/// section 2, "When an entry needs a review").
enum ReviewReasonKind {
  /// The values were not compared with the original at all.
  notChecked('not_checked'),

  /// A field was not found in the original.
  notFound('not_found'),

  /// A field was found, but a second reading model did not read the same.
  readDifferently('read_differently'),

  /// The second reading model read a value the first one did not.
  moreValues('more_values'),

  /// A photo or scan without a second reading model.
  noSecondReading('no_second_reading'),

  /// Compared by rules that are no longer enough.
  olderCheck('older_check'),

  /// Nothing was recognized in the file.
  nothingRecognized('nothing_recognized'),

  /// A reason a newer backend adds.
  unknown('');

  const ReviewReasonKind(this.code);

  /// The value in the JSON.
  final String code;

  static ReviewReasonKind parse(String value) =>
      values.firstWhere((r) => r.code == value, orElse: () => unknown);
}

/// One item of `reviewReasons`.
class ReviewReason {
  const ReviewReason(this.kind, {this.field});

  factory ReviewReason.fromJson(Map<String, dynamic> json) => ReviewReason(
    ReviewReasonKind.parse(readString(json, 'reason')),
    field: readStringOrNull(json, 'field'),
  );

  final ReviewReasonKind kind;

  /// `documentDate`, `issuer` or `facts.<id>`; `null` for a reason about the
  /// whole entry.
  final String? field;
}

/// Short form of an entry for the timeline (docs/API.md, section 2).
class EntrySummary {
  const EntrySummary({
    required this.id,
    required this.module,
    required this.type,
    required this.documentDate,
    required this.importedAt,
    required this.issuer,
    this.documentDateSource = DocumentDateSource.document,
    this.status = EntryStatus.ready,
    this.statusKnown = false,
    this.error,
    this.needsReview = false,
    this.reviewedAt,
    this.fileName,
  });

  factory EntrySummary.fromJson(Map<String, dynamic> json) {
    final status = EntryStatus.fromJson(json['status']);
    return EntrySummary(
      id: readString(json, 'id'),
      module: readString(json, 'module'),
      type: readStringOrNull(json, 'type'),
      documentDate: readDateOrNull(json, 'documentDate'),
      documentDateSource: DocumentDateSource.fromJson(
        readStringOrNull(json, 'documentDateSource'),
      ),
      importedAt: readTimestamp(json, 'importedAt'),
      issuer: readStringOrNull(json, 'issuer'),
      status: status ?? EntryStatus.ready,
      statusKnown: status != null,
      error: EntryError.fromJson(json['error']),
      // Missing (older backend): no review asked for.
      needsReview: json['needsReview'] == null
          ? false
          : readBool(json, 'needsReview'),
      reviewedAt: readTimestampOrNull(json, 'reviewedAt'),
      fileName: readStringOrNull(json, 'fileName'),
    );
  }

  final String id;
  final String module;

  /// `null` while the entry is [EntryStatus.processing] or
  /// [EntryStatus.failed]: nothing has been read yet. `entryTitle` names
  /// such an entry.
  final String? type;

  /// `null` if the vision LLM recognized no date. A text import always has
  /// one: without a date in the text it is the day of the import
  /// ([documentDateSource] is then [DocumentDateSource.importDay]).
  final PlainDate? documentDate;

  /// Where [documentDate] comes from.
  final DocumentDateSource documentDateSource;

  /// The date is the day of the import, not from the document.
  bool get hasImportDate =>
      documentDate != null &&
      documentDateSource == DocumentDateSource.importDay;

  /// Time of the upload in UTC.
  final DateTime importedAt;

  /// Issuing body, `null` if not recognized.
  final String? issuer;

  /// [EntryStatus.ready] if the backend sent no status, or one the app does
  /// not know; then [statusKnown] is `false`.
  final EntryStatus status;

  /// `false` for an older backend without `status`, or an unknown value. The
  /// timeline then shows no status symbol, rather than failing.
  final bool statusKnown;

  /// Only for [EntryStatus.failed], otherwise `null`.
  final EntryError? error;

  /// The user should check the recognized values against the original. The
  /// backend computes it; `false` if it is missing.
  final bool needsReview;

  /// When the user marked the entry as checked, in UTC; `null` until then.
  final DateTime? reviewedAt;

  /// Name of the original file (`file.fileName`), to name an entry without a
  /// type. `null` in the short form of an older backend.
  final String? fileName;

  /// Being read on the server. Only with a known status.
  bool get isProcessing => statusKnown && status == EntryStatus.processing;

  /// Reading failed. Only with a known status.
  bool get isFailed => statusKnown && status == EntryStatus.failed;

  /// Read, but not yet checked by the user although it should be.
  bool get needsOpenReview =>
      statusKnown &&
      status == EntryStatus.ready &&
      needsReview &&
      reviewedAt == null;
}

/// Full entry with full text, facts, file, corrections and verification.
class Entry extends EntrySummary {
  const Entry({
    required super.id,
    required super.module,
    required super.type,
    required super.documentDate,
    required super.importedAt,
    required super.issuer,
    super.documentDateSource,
    super.status,
    super.statusKnown,
    super.error,
    super.needsReview,
    super.reviewedAt,
    super.fileName,
    this.reviewReasons,
    required this.fullText,
    required this.facts,
    required this.file,
    required this.corrections,
    this.verification = const Verification.notRun(),
  });

  factory Entry.fromJson(Map<String, dynamic> json) {
    final summary = EntrySummary.fromJson(json);
    final file = File.fromJson(asObject(json['file'], 'file'));
    return Entry(
      id: summary.id,
      module: summary.module,
      type: summary.type,
      documentDate: summary.documentDate,
      documentDateSource: summary.documentDateSource,
      importedAt: summary.importedAt,
      issuer: summary.issuer,
      status: summary.status,
      statusKnown: summary.statusKnown,
      error: summary.error,
      needsReview: summary.needsReview,
      reviewedAt: summary.reviewedAt,
      // The full entry has no `fileName` of its own; it is in `file`.
      fileName: summary.fileName ?? file.fileName,
      reviewReasons: json['reviewReasons'] == null
          ? null
          : readList(json, 'reviewReasons', ReviewReason.fromJson),
      fullText: readString(json, 'fullText'),
      facts: readList(json, 'facts', Fact.fromJson),
      file: file,
      corrections: readList(json, 'corrections', Correction.fromJson),
      // Always present according to docs/API.md; an older backend without
      // it counts as "never checked".
      verification: json['verification'] == null
          ? const Verification.notRun()
          : Verification.fromJson(
              asObject(json['verification'], 'verification'),
            ),
    );
  }

  /// Why the entry needs a review, in the order of the backend; empty if it
  /// needs none. `null` from an older backend, which does not say why.
  final List<ReviewReason>? reviewReasons;

  /// Whether [field] (`documentDate`, `issuer`, `facts.<id>`) is open because
  /// the second reading model did not read it the same.
  bool isReadDifferently(String field) =>
      needsOpenReview &&
      (reviewReasons ?? const []).any(
        (r) => r.kind == ReviewReasonKind.readDifferently && r.field == field,
      );

  final String fullText;
  final List<Fact> facts;
  final File file;
  final List<Correction> corrections;

  /// Check of date, issuer and facts against the original.
  final Verification verification;

  /// The correction for a field path like `documentDate` or
  /// `facts.f2.value`, or `null` if the field was not corrected.
  Correction? correctionFor(String field) =>
      corrections.where((c) => c.field == field).firstOrNull;
}

/// An extracted fact, e.g. Hämoglobin 14,2 g/dl.
class Fact {
  const Fact({
    required this.id,
    required this.name,
    required this.value,
    this.unit,
    this.field,
    this.row,
    this.date,
    this.context,
  });

  factory Fact.fromJson(Map<String, dynamic> json) => Fact(
    id: readString(json, 'id'),
    name: readString(json, 'name'),
    value: readString(json, 'value'),
    unit: readStringOrNull(json, 'unit'),
    field: readStringOrNull(json, 'field'),
    row: readIntOrNull(json, 'row'),
    date: readDateOrNull(json, 'date'),
    context: readStringOrNull(json, 'context'),
  );

  final String id;
  final String name;

  /// Always a string, exactly as on the document (`"14,2"`, `"<0,5"`); empty
  /// if no value was read for it.
  final String value;
  final String? unit;

  /// ID of the field of the kind this value belongs to, e.g. `next`; `null`
  /// for a value without a field and from an older backend.
  final String? field;

  /// Number of the row of a table or card, from 1. The values of a row
  /// belong together.
  final int? row;

  /// The value's own date, if the document gives one that is not simply its
  /// date.
  final PlainDate? date;

  /// What a laboratory value refers to, e.g. `urine`. [name] says it too.
  final String? context;
}

/// Reference to the original file.
class File {
  const File({
    required this.id,
    required this.fileName,
    required this.mimeType,
    required this.size,
    required this.sha256,
  });

  factory File.fromJson(Map<String, dynamic> json) => File(
    id: readString(json, 'id'),
    fileName: readString(json, 'fileName'),
    mimeType: readString(json, 'mimeType'),
    size: readInt(json, 'size'),
    sha256: readString(json, 'sha256'),
  );

  final String id;
  final String fileName;
  final String mimeType;

  /// Size in bytes.
  final int size;
  final String sha256;

  bool get isPdf => mediaType(mimeType) == 'application/pdf';
  bool get isImage => mediaType(mimeType).startsWith('image/');

  /// Text, e.g. `text.txt` from a text import (`text/plain`, also with
  /// `; charset=utf-8`).
  bool get isText => mediaType(mimeType) == 'text/plain';
}

/// The bare media type without parameters, in lower case:
/// `Text/Plain; charset=UTF-8` → `text/plain`.
String mediaType(String mimeType) =>
    mimeType.split(';').first.trim().toLowerCase();

/// A correction: originally recognized and current value.
class Correction {
  const Correction({
    required this.field,
    required this.recognized,
    required this.corrected,
    required this.correctedAt,
  });

  factory Correction.fromJson(Map<String, dynamic> json) => Correction(
    field: readString(json, 'field'),
    recognized: readStringOrNull(json, 'recognized'),
    corrected: readStringOrNull(json, 'corrected'),
    correctedAt: readTimestamp(json, 'correctedAt'),
  );

  /// Path like `type`, `documentDate`, `issuer`, `facts.f2.value`.
  final String field;
  final String? recognized;
  final String? corrected;
  final DateTime correctedAt;
}

/// Content of the original file as returned by `GET /entries/{id}/file`.
class FileContent {
  const FileContent({required this.bytes, required this.mimeType});

  final Uint8List bytes;
  final String mimeType;

  bool get isPdf => mediaType(mimeType) == 'application/pdf';
  bool get isImage => mediaType(mimeType).startsWith('image/');
  bool get isText => mediaType(mimeType) == 'text/plain';
}

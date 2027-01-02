import '../model/entry.dart';

/// Error codes from docs/API.md (section 1) plus local codes of the app.
abstract final class ErrorCode {
  static const invalidRequest = 'INVALID_REQUEST';
  static const invalidParameter = 'INVALID_PARAMETER';
  static const invalidId = 'INVALID_ID';
  static const fileMissing = 'FILE_MISSING';
  static const fieldNotCorrectable = 'FIELD_NOT_CORRECTABLE';
  static const questionMissing = 'QUESTION_MISSING';
  static const questionTooLong = 'QUESTION_TOO_LONG';
  static const notFound = 'NOT_FOUND';
  static const entryNotFound = 'ENTRY_NOT_FOUND';
  static const factNotFound = 'FACT_NOT_FOUND';
  static const duplicate = 'DUPLICATE';
  static const fileTooLarge = 'FILE_TOO_LARGE';
  static const unsupportedFileType = 'UNSUPPORTED_FILE_TYPE';
  static const unreadable = 'UNREADABLE';
  static const internalError = 'INTERNAL_ERROR';
  static const extractionFailed = 'EXTRACTION_FAILED';
  static const modelUnavailable = 'MODEL_UNAVAILABLE';

  /// Upload and transcription (3.1, 3.9): the form did not arrive within
  /// 5 minutes. Nothing was stored; sending it again can work.
  static const uploadTimeout = 'UPLOAD_TIMEOUT';

  // Background uploads (section 2 "Processing status and review"):
  /// The entry is still being read or reading it failed, so it cannot be
  /// corrected or marked as reviewed; see [ApiException.entryStatus].
  static const entryNotReady = 'ENTRY_NOT_READY';

  /// Retry of an entry whose reading did not fail; see
  /// [ApiException.entryStatus].
  static const entryNotFailed = 'ENTRY_NOT_FAILED';

  /// Transcription (3.9): the recording is longer than 5 minutes.
  static const audioTooLong = 'AUDIO_TOO_LONG';

  /// Transcription (3.9): no speech in the recording (silence, noise, or
  /// shorter than 0.5 s).
  static const noSpeech = 'NO_SPEECH';

  // Accounts and login (section 1 "Login and tokens", 3.10–3.15):
  /// Token missing, unknown or expired, or account disabled. The app logs
  /// the user out and asks for a new login.
  static const unauthorized = 'UNAUTHORIZED';

  /// The start password has not been changed yet.
  static const passwordChangeRequired = 'PASSWORD_CHANGE_REQUIRED';

  /// Login: unknown username, wrong password or disabled account.
  static const invalidCredentials = 'INVALID_CREDENTIALS';

  /// Password change: the current password is wrong.
  static const wrongPassword = 'WRONG_PASSWORD';

  /// Password change: the new password breaks a rule.
  static const weakPassword = 'WEAK_PASSWORD';

  /// Too many failed attempts; see [ApiException.retryAfterSeconds].
  static const tooManyAttempts = 'TOO_MANY_ATTEMPTS';

  /// A daily limit is reached (`details.limit`).
  static const limitReached = 'LIMIT_REACHED';

  // Routines (3.16–3.27):
  /// No routine with this ID, or it belongs to another user.
  static const routineNotFound = 'ROUTINE_NOT_FOUND';

  /// No log with this ID in this routine.
  static const routineLogNotFound = 'ROUTINE_LOG_NOT_FOUND';

  /// The occurrence already has a log (`details.logId`). The app treats it
  /// as "already done", not as an error.
  static const routineLogExists = 'ROUTINE_LOG_EXISTS';

  /// The user already has a routine with this name (`details.routineId`).
  static const routineNameTaken = 'ROUTINE_NAME_TAKEN';

  /// Too many routines, pauses or logs (`details.limit`, `details.max`).
  static const routineLimitReached = 'ROUTINE_LIMIT_REACHED';

  // Only in the app, never sent by the backend:
  /// No connection or timeout.
  static const networkError = 'NETWORK_ERROR';

  /// The server returned something that does not match the contract.
  static const unexpectedResponse = 'UNEXPECTED_RESPONSE';

  /// Recording a spoken note failed on the device: microphone access
  /// denied, or the recorder did not start.
  static const recordingFailed = 'RECORDING_FAILED';

  /// Choosing a photo or file failed on the device (camera, photo library
  /// or file picker), e.g. access denied.
  static const pickFailed = 'PICK_FAILED';
}

/// Values of `details.cause` (docs/GLOSSARY.md): which case of an app-only
/// code it is, so that the app picks its text. Only in the app, never sent
/// by the backend; the backend's `details.reason` names rules of a field.
/// For [ErrorCode.unexpectedResponse] `cause` holds the free debug text of
/// an incomplete answer instead.
abstract final class ErrorCause {
  /// [ErrorCode.networkError]: the server did not answer in time.
  static const timeout = 'timeout';

  /// [ErrorCode.networkError]: no connection to the server.
  static const offline = 'offline';

  /// [ErrorCode.pickFailed]: no access to the camera or the photos.
  static const accessDenied = 'access_denied';

  /// [ErrorCode.pickFailed]: choosing failed for another reason.
  static const failed = 'failed';

  /// [ErrorCode.recordingFailed]: no access to the microphone.
  static const microphoneDenied = 'microphone_denied';

  /// [ErrorCode.recordingFailed]: the recorder did not start.
  static const start = 'start';

  /// [ErrorCode.recordingFailed]: the recording could not be saved.
  static const save = 'save';
}

/// Every error of an [ApiClient] call. The app evaluates [code]; [message]
/// is never shown directly, its text comes from `lib/l10n/error_texts.dart`
/// (which falls back on [message] in German where the server words it).
class ApiException implements Exception {
  const ApiException({
    this.httpStatus,
    required this.code,
    required this.message,
    this.details = const {},
  });

  /// HTTP status, `null` for local errors (e.g. no connection).
  final int? httpStatus;
  final String code;
  final String message;
  final Map<String, dynamic> details;

  /// Wait in seconds for `429 TOO_MANY_ATTEMPTS` (`details.retryAfterSeconds`),
  /// otherwise `null`.
  int? get retryAfterSeconds => switch (details['retryAfterSeconds']) {
    final num seconds => seconds.ceil(),
    _ => null,
  };

  /// `details.cause` of an app-only code ([ErrorCause]), otherwise `null`.
  String? get cause => switch (details['cause']) {
    final String cause => cause,
    _ => null,
  };

  /// The status of the entry concerned (`details.status`) for
  /// `409 ENTRY_NOT_READY`, `409 ENTRY_NOT_FAILED` and `409 DUPLICATE`,
  /// otherwise `null`. Also `null` if it is missing (an older backend sends
  /// none with `DUPLICATE`) or unknown.
  EntryStatus? get entryStatus => switch (code) {
    ErrorCode.entryNotReady ||
    ErrorCode.entryNotFailed ||
    ErrorCode.duplicate => EntryStatus.fromJson(details['status']),
    _ => null,
  };

  @override
  String toString() => 'ApiException($httpStatus $code: $message)';
}

// The text of every error in the app's language, in one place. Screens
// never show ApiException.message or EntryError.message themselves; they
// call errorText, entryErrorText or fieldErrorText.
//
// German stays exactly as it was before the texts moved here. The backend's
// `message` is German (docs/API.md), so the kinds of codes differ:
//
// - Fixed: backend and mock send one and the same text, or details pick it
//   (ENTRY_NOT_READY by status, ROUTINE_LIMIT_REACHED by limit). The text
//   comes from the ARB files in every language. Since 2026-12-09 also
//   QUESTION_MISSING, QUESTION_TOO_LONG, EXTRACTION_FAILED and
//   INTERNAL_ERROR, and every code of a failed entry: the mock now uses the
//   backend's texts.
// - Server wording: the meaning is fixed, but the backend has several texts
//   for the code, one per endpoint (INVALID_ID, FILE_MISSING, UNREADABLE,
//   MODEL_UNAVAILABLE, …). German shows `message` as before; other
//   languages get their own sentence. With an empty `message` German gets
//   its ARB text too.
// - Generic: the meaning itself varies (INVALID_PARAMETER, INVALID_REQUEST
//   without a field, unknown codes). German shows `message`, other languages
//   errorGeneric with the code.
// - Field errors (INVALID_REQUEST with details.field, WEAK_PASSWORD): with
//   a known details.reason that has exactly one backend text, the ARB text
//   in every language. Without a reason (an older backend, or the mock
//   where its text differs), with an unknown reason, or with a reason that
//   has several backend texts: German shows `message`, other languages one
//   text per field.
// - App-only codes say their case in details.cause (ErrorCause); without a
//   cause German shows `message`, other languages the code's usual text.
// - FILE_TOO_LARGE from the app's own check of the chosen files carries
//   details.fileNames; the names go into its text in every language.
import '../api/api_exception.dart';
import '../model/entry.dart';
import '../session/password_rules.dart';
import 'app_localizations.dart';

/// The text for [error] in the language of [l].
String errorText(AppLocalizations l, ApiException error) {
  final details = error.details;
  final fileNames = _fileNames(details);
  String server(String own) => _server(l, error.message, own);
  String generic() => server(l.errorGeneric(error.code));
  return switch (error.code) {
    ErrorCode.invalidRequest => switch (details['field']) {
      final String field when field.isNotEmpty =>
        fieldErrorText(
              l,
              field,
              _reason(details),
              details,
              message: error.message,
            ) ??
            generic(),
      _ => generic(),
    },
    ErrorCode.weakPassword =>
      fieldErrorText(
            l,
            switch (details['field']) {
              final String field when field.isNotEmpty => field,
              _ => 'newPassword',
            },
            _reason(details),
            details,
            message: error.message,
          ) ??
          generic(),
    ErrorCode.invalidParameter => generic(),
    ErrorCode.invalidId => server(l.errorInvalidId),
    ErrorCode.fileMissing => server(l.errorFileMissing),
    ErrorCode.fieldNotCorrectable => switch (details['field']) {
      final String field when field.isNotEmpty => l.errorFieldNotCorrectable(
        field,
      ),
      _ => generic(),
    },
    ErrorCode.questionMissing => l.errorQuestionMissing,
    ErrorCode.questionTooLong => l.errorQuestionTooLong,
    ErrorCode.entryNotFound => l.errorEntryNotFound,
    ErrorCode.factNotFound => l.errorFactNotFound,
    ErrorCode.duplicate => server(l.errorDuplicate),
    ErrorCode.fileTooLarge when fileNames != null => l.errorFilesTooLarge(
      fileNames.length,
      fileNames.join(', '),
    ),
    ErrorCode.fileTooLarge when details.containsKey('maxChars') =>
      l.errorTextTooLong,
    ErrorCode.fileTooLarge => server(l.errorFileTooLarge),
    ErrorCode.unsupportedFileType => server(l.errorUnsupportedFileType),
    ErrorCode.unreadable => server(l.errorUnreadable),
    ErrorCode.internalError => l.errorInternal,
    ErrorCode.extractionFailed => l.errorExtractionFailed,
    ErrorCode.modelUnavailable => server(l.errorModelUnavailable),
    ErrorCode.uploadTimeout => l.errorUploadTimeout,
    ErrorCode.entryNotReady =>
      error.entryStatus == EntryStatus.failed
          ? l.errorEntryNotReadyFailed
          : l.errorEntryNotReadyProcessing,
    ErrorCode.entryNotFailed => l.errorEntryNotFailed,
    ErrorCode.audioTooLong => l.errorAudioTooLong,
    ErrorCode.noSpeech => l.errorNoSpeech,
    ErrorCode.unauthorized => l.errorUnauthorized,
    ErrorCode.passwordChangeRequired => l.errorPasswordChangeRequired,
    ErrorCode.invalidCredentials => l.errorInvalidCredentials,
    ErrorCode.wrongPassword => l.errorWrongPassword,
    ErrorCode.tooManyAttempts => switch (error.retryAfterSeconds) {
      final seconds? => l.errorTooManyAttemptsWait(_waitMinutes(seconds)),
      null => l.errorTooManyAttempts,
    },
    ErrorCode.limitReached => l.errorLimitReached,
    ErrorCode.routineNotFound => l.errorRoutineNotFound,
    ErrorCode.routineLogNotFound => l.errorRoutineLogNotFound,
    ErrorCode.routineLogExists => l.errorRoutineLogExists,
    ErrorCode.routineNameTaken => l.errorRoutineNameTaken,
    ErrorCode.routineLimitReached => switch (details['limit']) {
      'routines' => l.errorRoutineLimitRoutines,
      'pauses' => l.errorRoutineLimitPauses,
      'logs' => l.errorRoutineLimitLogs,
      _ => server(l.errorRoutineLimitOther),
    },
    ErrorCode.networkError => switch (error.cause) {
      ErrorCause.timeout => l.errorNetworkTimeout,
      ErrorCause.offline => l.errorNetworkOffline,
      _ => server(l.errorNetworkOffline),
    },
    ErrorCode.unexpectedResponse => switch ((error.cause, error.httpStatus)) {
      (_?, _) => l.errorUnexpectedIncomplete,
      (null, final status?) => l.errorUnexpectedStatus(status),
      (null, null) => server(l.errorUnexpectedResponse),
    },
    ErrorCode.pickFailed => switch (error.cause) {
      ErrorCause.accessDenied => l.errorPickAccessDenied,
      ErrorCause.failed => l.errorPickFailed,
      _ => server(l.errorPickFailed),
    },
    ErrorCode.recordingFailed => switch (error.cause) {
      ErrorCause.microphoneDenied => l.errorMicrophoneDenied,
      ErrorCause.start => l.errorRecordingStart,
      ErrorCause.save => l.errorRecordingSave,
      _ => server(l.errorRecordingStart),
    },
    _ => generic(),
  };
}

/// Why reading [error]'s entry failed (`error` of a failed entry), in the
/// language of [l]. The backend has one text per code (core.EntryError),
/// and the mock uses the same, so all four are fixed texts. An unknown code
/// shows the server's text in German.
String entryErrorText(AppLocalizations l, EntryError error) {
  return switch (error.code) {
    ErrorCode.unreadable => l.errorEntryUnreadable,
    ErrorCode.extractionFailed => l.errorExtractionFailed,
    ErrorCode.modelUnavailable => l.errorEntryModelUnavailable,
    ErrorCode.internalError => l.errorInternal,
    _ => _server(l, error.message, l.errorGeneric(error.code)),
  };
}

/// The text of a field error (`details.field`, `details.reason`, docs/API.md
/// "Reasons for field errors"); [message] is the server's German text.
/// `null` for a field the app does not know and a reason that does not
/// name it; then [errorText] uses the text of the code.
String? fieldErrorText(
  AppLocalizations l,
  String field,
  String? reason,
  Map<String, dynamic> details, {
  String? message,
}) {
  if (reason != null) {
    final fixed = _fixedFieldText(l, field, reason, details);
    if (fixed != null) return fixed;
  }
  final perField = _perFieldText(l, field, details);
  if (perField == null) return null;
  return _server(l, message ?? '', perField);
}

/// The text of a rule the new password breaks in the app's own check
/// (`checkNewPassword`). Too short, too long and unchanged are the same
/// sentences as the server's field errors for `newPassword`.
String newPasswordProblemText(AppLocalizations l, NewPasswordProblem problem) =>
    switch (problem) {
      NewPasswordProblem.currentMissing => l.passwordErrorCurrentMissing,
      NewPasswordProblem.tooShort => l.errorFieldPasswordTooShort,
      NewPasswordProblem.tooLong => l.errorFieldPasswordTooLong,
      NewPasswordProblem.sameAsCurrent => l.errorFieldPasswordNoChange,
      NewPasswordProblem.mismatch => l.passwordErrorMismatch,
    };

/// Seconds in whole minutes, rounded up and at least 1.
int _waitMinutes(int seconds) => (seconds / 60).ceil().clamp(1, 1 << 30);

/// The German `message` is shown as it is while it says the same in other
/// words (see the top of this file); every other language gets [own].
String _server(AppLocalizations l, String message, String own) =>
    _isGerman(l) && message.trim().isNotEmpty ? message : own;

/// `message` is German (docs/API.md), so only German may show it.
bool _isGerman(AppLocalizations l) =>
    l.localeName.split(RegExp('[_-]')).first == 'de';

/// `details.fileNames` of FILE_TOO_LARGE from the app's own check of the
/// chosen files (upload page; never sent by the backend). `null` if missing
/// or empty.
List<String>? _fileNames(Map<String, dynamic> details) =>
    switch (details['fileNames']) {
      final List<Object?> names when names.isNotEmpty => [
        for (final name in names) '$name',
      ],
      _ => null,
    };

String? _reason(Map<String, dynamic> details) => switch (details['reason']) {
  final String reason when reason.isNotEmpty => reason,
  _ => null,
};

int? _int(Object? value) => switch (value) {
  final int n => n,
  final double n when n == n.truncateToDouble() => n.toInt(),
  _ => null,
};

String? _string(Object? value) => switch (value) {
  final String s when s.isNotEmpty => s,
  _ => null,
};

/// The text of a reason that has exactly one backend text for [field]
/// (`main` 7284bcb); `null` otherwise.
String? _fixedFieldText(
  AppLocalizations l,
  String field,
  String reason,
  Map<String, dynamic> details,
) {
  const textRules = {
    'required',
    'wrong_type',
    'too_long',
    'control_characters',
    'invalid_format',
  };
  final schedule = field.startsWith('schedule.');
  final factValue = field.startsWith('facts.') && field.endsWith('.value');
  final factUnit = field.startsWith('facts.') && field.endsWith('.unit');
  if (reason == 'unknown_field') return l.errorFieldUnknown(field);
  if (reason == 'not_allowed' && !schedule && field != 'amount') {
    return l.errorFieldReadOnly(field);
  }
  if (field == 'schedule.interval') {
    final (min, max) = (_int(details['min']), _int(details['max']));
    return min != null && max != null ? l.errorFieldInterval(min, max) : null;
  }
  return switch ((field, reason)) {
    ('mode', 'unknown_value') => l.errorFieldMode,
    ('text', 'invalid_format') => l.errorFieldTextEncoding,
    ('module', 'unknown_value' || 'wrong_type') => l.errorFieldModule,
    ('audio', 'too_many') => l.errorFieldAudio,
    ('type', 'required' || 'wrong_type') => l.errorFieldType,
    ('documentDate', 'wrong_type') => l.errorFieldDocumentDate,
    ('issuer', 'wrong_type') => l.errorFieldIssuer,
    ('facts', 'required') => l.errorFieldFactId,
    ('facts', 'duplicate') => switch (_string(details['factId'])) {
      final id? => l.errorFieldFactDuplicate(id),
      null => null,
    },
    ('facts', 'no_change') => switch (_string(details['factId'])) {
      final id? => l.errorFieldFactNoChange(id),
      null => null,
    },
    (_, 'wrong_type') when factValue => l.errorFieldFactValueType,
    (_, 'wrong_type') when factUnit => l.errorFieldFactUnit,
    ('displayName', _) when textRules.contains(reason) =>
      l.errorFieldDisplayName,
    ('timeZone', 'required' || 'wrong_type' || 'unknown_value') =>
      l.errorFieldTimeZone,
    ('version', _) when textRules.contains(reason) =>
      l.errorFieldConsentVersion,
    ('newPassword', 'too_short') => l.errorFieldPasswordTooShort,
    ('newPassword', 'too_long') => l.errorFieldPasswordTooLong,
    ('newPassword', 'no_change') => l.errorFieldPasswordNoChange,
    ('name', _) when textRules.contains(reason) => l.errorFieldName,
    ('amount', 'wrong_type' || 'out_of_range') => l.errorFieldAmount,
    ('amount', 'not_allowed') => l.errorFieldAmountSkipped,
    ('unit', 'wrong_type') => l.errorFieldUnitType,
    ('unit', 'too_long' || 'control_characters' || 'invalid_format') =>
      l.errorFieldUnitLength,
    ('unit', 'requires_amount') => l.errorFieldUnitNeedsAmount,
    ('schedule', 'required' || 'wrong_type') => l.errorFieldSchedule,
    ('schedule.frequency', 'required' || 'wrong_type' || 'unknown_value') =>
      l.errorFieldFrequency,
    (_, 'not_allowed') when schedule => l.errorFieldScheduleForeign,
    (
      'schedule.windowStart' || 'schedule.windowEnd',
      'required' || 'wrong_type' || 'invalid_format',
    ) =>
      l.errorFieldTimeFormat,
    ('schedule.windowEnd', 'before_start') => l.errorFieldWindowOrder,
    ('schedule.times', 'wrong_type' || 'invalid_format') =>
      l.errorFieldTimeFormat,
    ('schedule.times', 'required') => l.errorFieldTimesRequired,
    ('schedule.times', 'too_many') => l.errorFieldTimesTooMany,
    ('schedule.times', 'duplicate') => l.errorFieldTimesDuplicate,
    ('schedule.weekdays', 'required') => l.errorFieldWeekdaysRequired,
    ('schedule.weekdays', 'unknown_value') => l.errorFieldWeekdayUnknown,
    ('schedule.weekdays', 'duplicate') => l.errorFieldWeekdayDuplicate,
    (
      'startDate' || 'endDate' || 'until',
      'required' || 'wrong_type' || 'invalid_format',
    ) =>
      l.errorFieldDateFormat,
    ('startDate' || 'endDate' || 'until', 'out_of_range') =>
      l.errorFieldDateRange,
    ('endDate', 'before_start') => l.errorFieldEndBeforeStart,
    ('startDate', 'before_start') => l.errorFieldStartAfterEnd,
    ('alarm', 'required' || 'wrong_type') => l.errorFieldAlarm,
    ('until', 'before_start') => l.errorFieldPauseUntil,
    ('status', 'required' || 'wrong_type' || 'unknown_value') =>
      l.errorFieldLogStatus,
    ('source', 'required' || 'wrong_type' || 'unknown_value') =>
      l.errorFieldLogSource,
    ('dueAt' || 'takenAt', 'wrong_type' || 'invalid_format') =>
      l.errorFieldInstant,
    ('dueAt', 'unknown_value') => l.errorFieldNoOccurrence,
    ('dueAt', 'in_future') => l.errorFieldFutureOccurrence,
    ('takenAt', 'out_of_range') => l.errorFieldEarlyTakenAt,
    ('takenAt', 'in_future') => l.errorFieldFutureTakenAt,
    _ => null,
  };
}

/// One text per field, for a field error without a reason, with an unknown
/// reason or with a reason the backend words in several ways. Only other
/// languages see it while German shows `message`. `null` for a field the
/// app does not know.
String? _perFieldText(
  AppLocalizations l,
  String field,
  Map<String, dynamic> details,
) {
  if (field.startsWith('facts.') && field.endsWith('.value')) {
    // „Der Wert darf nicht leer sein.“ comes with the value sent.
    return details.containsKey('value')
        ? l.errorFieldFactValueEmpty
        : l.errorFieldFactValueType;
  }
  if (field.startsWith('facts.') && field.endsWith('.unit')) {
    return l.errorFieldFactUnit;
  }
  if (field.startsWith('schedule.')) return l.errorFieldScheduleCheck;
  return switch (field) {
    'mode' => l.errorFieldMode,
    'text' => l.errorFieldTextEncoding,
    'module' => l.errorFieldModule,
    'audio' => l.errorFieldAudio,
    'type' => l.errorFieldTypeUnknown,
    'documentDate' => l.errorFieldDocumentDateCheck,
    'issuer' => l.errorFieldIssuer,
    'facts' => l.errorFieldFacts,
    'displayName' => l.errorFieldDisplayName,
    'timeZone' => l.errorFieldTimeZone,
    'version' => l.errorFieldConsentVersion,
    'newPassword' => l.errorFieldPassword,
    'name' => l.errorFieldName,
    'amount' => l.errorFieldAmount,
    'unit' => l.errorFieldUnit,
    'schedule' => l.errorFieldScheduleCheck,
    'startDate' || 'endDate' || 'until' => l.errorFieldDate,
    'alarm' => l.errorFieldAlarm,
    'status' => l.errorFieldLogStatus,
    'source' => l.errorFieldLogSource,
    'dueAt' || 'takenAt' => l.errorFieldInstant,
    _ => null,
  };
}

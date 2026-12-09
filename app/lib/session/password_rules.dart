import 'dart:convert';

/// Minimum length of a new password in Unicode characters (docs/API.md 3.14).
const minPasswordLength = 10;

/// Maximum length of a new password in UTF-8 bytes (bcrypt's limit). An
/// umlaut counts as 2 bytes.
const maxPasswordBytes = 72;

/// The first rule a new password breaks ([checkNewPassword]). The text in
/// the app's language comes from `newPasswordProblemText` in
/// `l10n/error_texts.dart`.
enum NewPasswordProblem {
  /// „Bisheriges Passwort“ is empty.
  currentMissing,

  /// Fewer than [minPasswordLength] characters.
  tooShort,

  /// More than [maxPasswordBytes] bytes in UTF-8.
  tooLong,

  /// The same as the current password.
  sameAsCurrent,

  /// The repetition differs.
  mismatch,
}

/// Checks a new password in the app before it is sent, with the same rules
/// as the backend (3.14) plus the repetition. Returns the first rule that is
/// broken, or `null` if everything is fine.
///
/// The backend checks again; its error is shown if it still refuses.
NewPasswordProblem? checkNewPassword({
  required String current,
  required String next,
  required String repeat,
}) {
  if (current.isEmpty) return NewPasswordProblem.currentMissing;
  // runes: Unicode characters, as the backend counts them (not UTF-16).
  if (next.runes.length < minPasswordLength) return NewPasswordProblem.tooShort;
  if (utf8.encode(next).length > maxPasswordBytes) {
    return NewPasswordProblem.tooLong;
  }
  if (next == current) return NewPasswordProblem.sameAsCurrent;
  if (next != repeat) return NewPasswordProblem.mismatch;
  return null;
}

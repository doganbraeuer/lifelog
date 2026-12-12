import '../l10n/app_localizations.dart';

/// Version of the consent notice. The app sends it with `PUT /me/consent`
/// and compares it with `consentVersion` from `GET /me`; if they differ, the
/// notice is shown again (docs/API.md 3.15).
///
/// The text is in `lib/l10n/app_<language>.arb` (`consentP1` to
/// `consentP7`). Change the version whenever the text changes in substance,
/// in any language.
///
/// 2026-12-12: paragraph 2 names Claude from Anthropic, the second
/// reading model: it reads photos and scanned pages as a check, and any
/// document when Google Gemini is overloaded. The backend uses it only for
/// users who agreed to this version or a later one (SECOND_MODEL_CONSENT).
/// Before:
/// 2026-12-09: paragraph 2 says that the original files are stored
/// encrypted on our server at netcup (point K, docs/SERVER.md „Original
/// files on disk“), the rest at MongoDB Atlas; paragraph 5 names the
/// nightly encrypted backup of both (14 days) instead of „no backup copy“,
/// and that deleted data is gone from the backups after 14 days at the
/// latest. K is switched on only after the testers agreed to this version.
/// Before:
/// 2026-11-26 (routines and reminders, docs/API.md 3.16), before that
/// 2026-11-23.
const consentVersion = '2026-12-12';

/// Where a user writes to withdraw the consent; in the text of every
/// language.
const consentContactEmail = 'dylan.mueller@stud.plus.ac.at';

/// Paragraphs of the consent notice, version [consentVersion], in the
/// language of [l]. Some begin with a lead-in ([consentLeadIn]).
List<String> consentParagraphs(AppLocalizations l) => [
  l.consentP1,
  l.consentP2,
  l.consentP3,
  l.consentP4,
  l.consentP5,
  l.consentP6(consentContactEmail),
  l.consentP7,
];

/// The lead-in of a paragraph, shown in bold: everything up to and with the
/// first colon before a space („Widerruf:“), if at most 40 characters come
/// before the colon. `null`: the paragraph has none.
String? consentLeadIn(String paragraph) {
  final colon = paragraph.indexOf(': ');
  return colon < 0 || colon > 40 ? null : paragraph.substring(0, colon + 1);
}

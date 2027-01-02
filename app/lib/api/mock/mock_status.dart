// Processing status and review in the mock (docs/API.md, section 2
// "Processing status and review"), computed like the backend's
// core.ReviewReasons (backend/internal/core/status.go).

import '../../model/entry.dart';

/// The status of a stored entry. An entry without one (the sample data,
/// stored before background uploads) is `ready`, as in the backend.
String storedStatus(Map<String, dynamic> json) =>
    json['status'] as String? ?? EntryStatus.ready.name;

/// Why the user should check the recognized values (`reviewReasons`), as the
/// items of the response: `reason`, and `field` where the reason is about
/// one field, otherwise `null`. Every reason that applies, in the order of
/// the rules, then of the fields:
///
/// Only a ready entry that is not reviewed yet can need a review.
/// 1. `not_checked`: `verification.status` is `unchecked` (also no
///    verification at all). Always alone: there is no result to judge.
/// 2. `not_found`: a field is `unconfirmed` or `corrected_unconfirmed`.
/// 3. `verification.source` is `ocr` or `mixed` (a photo or a scanned page):
///    `no_second_reading` without a second reading model (`crossCheck`),
///    otherwise `read_differently` for a confirmed field it did not read the
///    same (a corrected field is excepted, rule 2 covers it) and
///    `more_values` for a value only it read. In the mock only one sample
///    entry has a second reading.
///    `older_check`: a digital PDF (`pdf_text`) that was checked before the
///    row rule (`nameRowRule`). The mock checks every file by the row rule
///    (mock_verification.dart), so none of its entries has this reason.
///    `crossCheck` and `nameRowRule` are stored but not in the response.
/// 4. `nothing_recognized`: it is a file and `verification.total` is 0. A
///    text import with total 0 needs no review: the user wrote the text.
List<Map<String, dynamic>> reviewReasonsFor(Map<String, dynamic> json) {
  if (storedStatus(json) != EntryStatus.ready.name ||
      json['reviewedAt'] != null) {
    return const [];
  }
  Map<String, dynamic> reason(String code, [Object? field]) => {
    'reason': code,
    'field': field,
  };
  final verification = json['verification'];
  if (verification is! Map || verification['status'] != 'checked') {
    return [reason('not_checked')]; // rule 1
  }
  final fields = (verification['fields'] as List? ?? const []).cast<Map>();
  final source = verification['source'];
  final crossCheck = verification['crossCheck'] as Map?;
  final byOcr = source == 'ocr' || source == 'mixed';
  final textImport =
      mediaType((json['file'] as Map?)?['mimeType'] as String? ?? '') ==
      'text/plain';
  return [
    for (final field in fields) // rule 2
      if (field['status'] case 'unconfirmed' || 'corrected_unconfirmed')
        reason('not_found', field['field']),
    if (byOcr && crossCheck == null) reason('no_second_reading'), // rule 3
    if (byOcr && crossCheck != null) ...[
      for (final field in fields)
        // Not the issuer: the original shows it (since 2027-01-02).
        if (field['status'] == 'confirmed' &&
            field['field'] != 'issuer' &&
            !(crossCheck['agreed'] as List).contains(field['field']))
          reason('read_differently', field['field']),
      if (crossCheck['extra'] as int > 0) reason('more_values'),
    ],
    if (source == 'pdf_text' && verification['nameRowRule'] != true)
      reason('older_check'),
    if (verification['total'] == 0 && !textImport) // rule 4
      reason('nothing_recognized'),
  ];
}

/// Whether the user should check the recognized values: there is at least
/// one reason ([reviewReasonsFor]).
bool needsReviewFor(Map<String, dynamic> json) =>
    reviewReasonsFor(json).isNotEmpty;

/// The full entry as the backend returns it: with `status`, `error`,
/// `reviewedAt` and `fileName` filled in, and `needsReview` and
/// `reviewReasons` computed on every read (so a correction changes them at
/// once). The comparison with the second reading model and the rule of the
/// check stay inside, as in the backend. The stored map stays unchanged.
Map<String, dynamic> entryView(Map<String, dynamic> json) {
  final reasons = reviewReasonsFor(json);
  return {
    ...json,
    'status': storedStatus(json),
    'error': json['error'],
    'needsReview': reasons.isNotEmpty,
    'reviewReasons': reasons,
    'reviewedAt': json['reviewedAt'],
    'fileName': (json['file'] as Map?)?['fileName'],
    if (json['verification'] case final Map<String, dynamic> verification)
      'verification': {...verification}
        ..remove('crossCheck')
        ..remove('nameRowRule'),
  };
}

// Processing status and review in the mock (docs/API.md, section 2
// "Processing status and review"), computed like the backend's
// core.NeedsReview (backend/internal/core/status.go).

import '../../model/entry.dart';

/// The status of a stored entry. An entry without one (the sample data,
/// stored before background uploads) is `ready`, as in the backend.
String storedStatus(Map<String, dynamic> json) =>
    json['status'] as String? ?? EntryStatus.ready.name;

/// Whether the user should check the recognized values (rules 1–4):
///
/// Only a ready entry that is not reviewed yet can need a review; then any
/// of these is enough:
/// 1. `verification.status` is `unchecked` (also no verification at all).
/// 2. A field is `unconfirmed` or `corrected_unconfirmed`.
/// 3. `verification.source` is `ocr`, `mixed` or `pdf_text`: until plan
///    item F every file needs a review. (The backend lets a `pdf_text` entry
///    pass once its check uses the row rule; the mock never does.)
/// 4. It is a file and `verification.total` is 0. A text import with total
///    0 needs no review: the user wrote the text.
bool needsReviewFor(Map<String, dynamic> json) {
  if (storedStatus(json) != EntryStatus.ready.name ||
      json['reviewedAt'] != null) {
    return false;
  }
  final verification = json['verification'];
  if (verification is! Map || verification['status'] != 'checked') {
    return true; // rule 1
  }
  for (final field in verification['fields'] as List? ?? const []) {
    final status = (field as Map)['status'];
    if (status == 'unconfirmed' || status == 'corrected_unconfirmed') {
      return true; // rule 2
    }
  }
  switch (verification['source']) {
    case 'ocr' || 'mixed' || 'pdf_text':
      return true; // rule 3
  }
  final file = json['file'] as Map?;
  final textImport =
      mediaType(file?['mimeType'] as String? ?? '') == 'text/plain';
  return verification['total'] == 0 && !textImport; // rule 4
}

/// The entry as the backend returns it: with `status`, `error`,
/// `reviewedAt` and `fileName` filled in, and `needsReview` computed on
/// every read (so a correction changes it at once). The stored map stays
/// unchanged.
Map<String, dynamic> entryView(Map<String, dynamic> json) => {
  ...json,
  'status': storedStatus(json),
  'error': json['error'],
  'needsReview': needsReviewFor(json),
  'reviewedAt': json['reviewedAt'],
  'fileName': (json['file'] as Map?)?['fileName'],
};

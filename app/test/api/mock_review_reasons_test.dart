// The mock's review reasons against the cases of the backend's own test
// (backend/internal/core/testdata/review_reasons.json, used by
// TestReviewReasons_Cases in status_test.go). The expected values were
// worked out by hand from the rules in docs/API.md, section 2.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lifelog/api/mock/mock_status.dart';

/// `flutter test` runs in app/.
const casesPath = '../backend/internal/core/testdata/review_reasons.json';

List<Map<String, dynamic>> readCases() {
  final json = jsonDecode(File(casesPath).readAsStringSync());
  return (json['cases'] as List).cast<Map<String, dynamic>>();
}

/// The case as an entry the mock stores: an old entry has no `status` and no
/// `verification` at all.
Map<String, dynamic> storedEntry(Map<String, dynamic> c) => {
  'status': ?c['status'],
  'reviewedAt': c['reviewedAt'],
  'file': {'mimeType': c['mimeType'], 'fileName': 'original'},
  'verification': ?c['verification'],
};

void main() {
  final cases = readCases();

  test('the file holds the cases of the backend test', () {
    expect(cases.length, greaterThanOrEqualTo(20));
  });

  for (final c in cases) {
    test(c['name'] as String, () {
      final entry = storedEntry(c);
      final want = c['reasons'] as List;
      expect(reviewReasonsFor(entry), want);
      expect(needsReviewFor(entry), want.isNotEmpty);

      // The same in the answer, and nothing in it that the backend keeps to
      // itself.
      final view = entryView(entry);
      expect(view['reviewReasons'], want);
      expect(view['needsReview'], want.isNotEmpty);
      if (view['verification'] case final Map<dynamic, dynamic> verification) {
        expect(verification.keys, isNot(contains('crossCheck')));
        expect(verification.keys, isNot(contains('nameRowRule')));
      }
    });
  }
}

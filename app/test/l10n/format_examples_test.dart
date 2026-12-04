// The examples of the former test/widgets/format_test.dart, now with the
// functions of formats.dart in German: the same texts as before.
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:lifelog/l10n/formats.dart';

const de = Locale('de');

void main() {
  setUpAll(initializeFormats);

  test('file size', () {
    expect(formatFileSize(512, de), '512 Bytes');
    expect(formatFileSize(340 * 1024, de), '340 KB');
    expect(formatFileSize((2.4 * 1024 * 1024).round(), de), '2,4 MB');
    expect(formatFileSize(10 * 1024 * 1024, de), '10,0 MB');
  });

  test('point in time is shown in local time', () {
    // Independent of the machine's time zone: create 19:42 local time,
    // pass it as UTC, and 19:42 must come out again.
    final local = DateTime(2026, 11, 3, 19, 42);
    expect(formatDateTime(local.toUtc(), de), '03.11.2026, 19:42');
  });
}

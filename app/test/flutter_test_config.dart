import 'dart:async';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';

/// The phone language of every test: Austrian German, like our users. The
/// app follows the phone's language, so the tests see the German texts
/// they look for (`find.text('Bereiche')`); flutter_test alone would report
/// en-US.
const testPhoneLocales = [Locale('de', 'AT')];

/// Runs around every test file in this folder and below (flutter_test).
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  // Before every test, not once: a test that changes the phone language
  // does not pass it on to the next one (flutter_test does not reset it).
  setUp(() => binding.platformDispatcher.localesTestValue = testPhoneLocales);
  await testMain();
}

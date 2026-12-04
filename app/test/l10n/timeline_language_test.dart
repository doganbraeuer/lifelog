// The timeline in the app's language: month titles and dates follow it,
// German stays as before (timeline_axis_test, entry_screen_test).
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers.dart';

void main() {
  testWidgets('phone in English: month titles and dates in English', (
    tester,
  ) async {
    tester.platformDispatcher.localesTestValue = const [Locale('en', 'US')];
    useLargeScreen(tester);
    await tester.pumpWidget(testApp(fastMock()));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Health'));
    await tester.pumpAndSettle();

    expect(find.text('October 2026'), findsOneWidget);
    expect(find.text('September 2026'), findsOneWidget);
    expect(find.text('Oktober 2026'), findsNothing);
    // The lab report of 14 October 2026.
    expect(find.text('Oct 14, 2026'), findsOneWidget);
    expect(find.text('14.10.2026'), findsNothing);
    // Type names from the ARB files.
    expect(find.text('Lab report'), findsWidgets);
    expect(find.text("Doctor's letter"), findsWidgets);
    expect(find.text('Laborbefund'), findsNothing);
  });
}

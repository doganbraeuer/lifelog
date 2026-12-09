// GlidingSize: the size glides with animations on, and changes at once
// without an error with „Animationen entfernen“.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifelog/widgets/motion.dart';

import '../helpers.dart';

/// A box of [height] in a GlidingSize, at the top of the screen.
Widget box(double height) => MaterialApp(
  home: Align(
    alignment: Alignment.topCenter,
    child: GlidingSize(
      duration: Durations.medium2,
      curve: Curves.linear,
      child: SizedBox(width: 100, height: height),
    ),
  ),
);

double heightOf(WidgetTester tester) =>
    tester.getSize(find.byType(GlidingSize)).height;

void main() {
  testWidgets('animations on: the height glides to the new one', (
    tester,
  ) async {
    await tester.pumpWidget(box(100));
    await tester.pumpWidget(box(300));
    await tester.pump(Durations.medium2 ~/ 2);

    expect(find.byType(AnimatedSize), findsOneWidget);
    expect(heightOf(tester), inExclusiveRange(100, 300));

    await tester.pumpAndSettle();
    expect(heightOf(tester), 300);
  });

  testWidgets('animations off: the new height at once, without an error', (
    tester,
  ) async {
    turnOffAnimations(tester);
    await tester.pumpWidget(box(100));
    await tester.pumpWidget(box(300));

    // An AnimatedSize with Duration.zero would throw here: it asks for a
    // new layout inside its own.
    expect(tester.takeException(), isNull);
    expect(find.byType(AnimatedSize), findsNothing);
    expect(heightOf(tester), 300);
  });
}

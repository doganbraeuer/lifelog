// Going back to the „Bereiche“ screen and to the timeline must leave the
// tile and the entry row visible and tappable, whether the device has
// „Animationen entfernen“ on or not, and whether the user swipes back
// (Android predictive back) or taps the back button.
//
// Background (meeting of 30 November): with OpenContainer and animations
// turned off, the tile „Gesundheit“ and every opened entry row stayed an
// empty gap after going back. find.text would still find a surface that is
// only hidden in the tree, so the checks use hitTestable().

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifelog/screens/entry_screen.dart';
import 'package:lifelog/screens/module_shell.dart';
import 'package:lifelog/widgets/navigation.dart';

import '../helpers.dart';

const labIssuer = 'Labor Muster GmbH, Salzburg';

/// Sends an Android predictive back gesture from the left edge through the
/// channel the engine uses (flutter/backgesture): start, some progress,
/// commit.
Future<void> swipeBack(WidgetTester tester) async {
  Future<void> send(String method, [Map<String, Object?>? arguments]) async {
    await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
      SystemChannels.backGesture.name,
      const StandardMethodCodec().encodeMethodCall(
        MethodCall(method, arguments),
      ),
      (_) {},
    );
  }

  Map<String, Object?> event(double progress) => {
    'touchOffset': <double>[5, 400],
    'progress': progress,
    'swipeEdge': 0, // left
  };

  await send('startBackGesture', event(0));
  await tester.pump();
  for (final progress in [0.25, 0.5, 0.75]) {
    await send('updateBackGestureProgress', event(progress));
    await tester.pump(const Duration(milliseconds: 16));
  }
  await send('commitBackGesture');
  await tester.pumpAndSettle();
}

Future<void> tapModulesButton(WidgetTester tester) async {
  await tester.tap(find.byType(ModulesButton));
  await tester.pumpAndSettle();
}

/// Starts the app on the „Bereiche“ screen, with or without animations.
Future<void> startApp(
  WidgetTester tester, {
  required bool animationsOff,
}) async {
  if (animationsOff) {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
  }
  useLargeScreen(tester);
  await tester.pumpWidget(testApp(fastMock()));
  await tester.pumpAndSettle();
}

void main() {
  for (final animationsOff in [true, false]) {
    final animations = animationsOff ? 'animations off' : 'animations on';
    for (final (way, backFromEntry, backFromModule) in [
      ('predictive back gesture', swipeBack, swipeBack),
      ('back button', tapBack, tapModulesButton),
    ]) {
      testWidgets('$animations, $way: the tile „Gesundheit“ stays visible '
          'and opens again', (tester) async {
        await startApp(tester, animationsOff: animationsOff);
        await openHealth(tester);
        expect(find.byType(ModuleShell), findsOneWidget);

        await backFromModule(tester);
        expect(find.byType(ModuleShell), findsNothing);
        expect(find.text('Gesundheit').hitTestable(), findsOneWidget);

        await openHealth(tester);
        expect(find.byType(ModuleShell), findsOneWidget);
        expect(tester.takeException(), isNull);
      });

      testWidgets('$animations, $way: the entry row stays visible in the '
          'timeline and opens again', (tester) async {
        await startApp(tester, animationsOff: animationsOff);
        await openHealth(tester);
        await tester.tap(find.text(labIssuer));
        await tester.pumpAndSettle();
        expect(find.byType(EntryScreen), findsOneWidget);

        await backFromEntry(tester);
        expect(find.byType(EntryScreen), findsNothing);
        expect(find.text(labIssuer).hitTestable(), findsOneWidget);

        await tester.tap(find.text(labIssuer));
        await tester.pumpAndSettle();
        expect(find.byType(EntryScreen), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }
  }
}

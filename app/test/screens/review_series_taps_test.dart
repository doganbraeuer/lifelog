// „Alle prüfen“: nobody skips or marks an entry before it could be seen, and
// one tap counts once, however fast the next one follows.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifelog/api/api_exception.dart';
import 'package:lifelog/api/mock_api_client.dart';
import 'package:lifelog/model/entry.dart';
import 'package:lifelog/module/module_catalog.dart';
import 'package:lifelog/screens/entry_screen.dart';
import 'package:lifelog/screens/review_series_screen.dart';
import 'package:lifelog/screens/timeline_screen.dart';

import '../helpers.dart';
import 'background_timeline_test.dart' show startOnTimeline;

const skip = Key('seriesSkip');
const review = Key('markReviewed');

/// The sample data; in the series every entry needs [loading] to open.
class LoadingMock extends MockApiClient {
  LoadingMock(this.loading)
    : super(
        delay: Duration.zero,
        uploadDelay: Duration.zero,
        clock: () => mockNow,
      ) {
    useToken(signInForTest('admin'));
  }

  Duration loading;

  /// This entry fails to load.
  String? failing;

  /// The entries „Geprüft“ was sent for, in order.
  final reviewed = <String>[];

  /// The entries of „Alle prüfen“, in their order.
  Future<List<String>> waitingIds() async => [
    for (final e in await listEntries(module: 'health'))
      if (e.needsOpenReview) e.id,
  ];

  @override
  Future<Entry> getEntry(String id) async {
    if (loading > Duration.zero) await Future<void>.delayed(loading);
    if (id == failing) {
      throw const ApiException(code: ErrorCode.networkError, message: '');
    }
    return super.getEntry(id);
  }

  @override
  Future<Entry> reviewEntry(String id) {
    reviewed.add(id);
    return super.reviewEntry(id);
  }
}

/// Long enough for every entry to load and for its buttons to work.
Future<void> look(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// Lets [milliseconds] pass with a frame every 20 ms, as on a phone.
Future<void> wait(WidgetTester tester, int milliseconds) async {
  for (var passed = 0; passed < milliseconds; passed += 20) {
    await tester.pump(const Duration(milliseconds: 20));
  }
}

/// How a series of three entries runs above a page that must stay open.
class SeriesRun {
  SeriesRun(this.tester, this.mock, this.ids);

  final WidgetTester tester;
  final LoadingMock mock;
  final List<String> ids;
  ReviewSeriesResult? result;

  /// Taps on the page below: it has a button where the bar of the series is,
  /// as the timeline has its tabs.
  var tapsBelow = 0;

  /// Opens the page, and on it the series.
  static Future<SeriesRun> start(
    WidgetTester tester,
    Duration loading, {
    int? failing,
  }) async {
    useLargeScreen(tester);
    turnOffAnimations(tester); // Spinners stand still; the page still slides.
    final mock = LoadingMock(loading);
    final ids = (await mock.waitingIds()).take(3).toList();
    expect(ids, hasLength(3));
    if (failing != null) mock.failing = ids[failing - 1];
    final run = SeriesRun(tester, mock, ids);
    await tester.pumpWidget(
      ModuleCatalogScope(
        catalog: ModuleCatalog.defaults(),
        child: localizedApp(const Text('start')),
      ),
    );
    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    navigator.push(
      MaterialPageRoute<void>(
        builder: (_) => Scaffold(
          body: const Text(below),
          bottomNavigationBar: SizedBox(
            height: 80,
            child: TextButton(
              onPressed: () => run.tapsBelow++,
              child: const SizedBox.expand(),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    navigator
        .push(
          MaterialPageRoute<ReviewSeriesResult>(
            builder: (_) => ReviewSeriesScreen(api: mock, entryIds: ids),
          ),
        )
        .then((result) => run.result = result);
    await tester.pump();
    return run;
  }

  static const below = 'the page below';

  /// Goes on to entry [number] at a normal pace.
  Future<void> goTo(int number) async {
    await look(tester);
    for (var i = 1; i < number; i++) {
      expectAt(i);
      await tester.tap(find.byKey(skip));
      await look(tester);
    }
    expectAt(number);
  }

  void expectAt(int number) =>
      expect(find.text('$number von ${ids.length}'), findsOneWidget);

  /// The series is closed with this result, the page below is still open.
  void expectClosed({required int reviewed, required int skipped}) {
    expect(find.byType(EntryScreen), findsNothing);
    expect(find.text(below), findsOneWidget);
    expect(result?.reviewed, reviewed);
    expect(result?.skipped, skipped);
    expect(tapsBelow, 0);
  }
}

void main() {
  for (final (loadingName, loading) in [
    ('fast', Duration.zero),
    ('slow', const Duration(milliseconds: 300)),
  ]) {
    for (final (buttonName, button) in [
      ('Überspringen', skip),
      ('Geprüft', review),
    ]) {
      final byReview = button == review;
      for (final gap in [0, 100, 400]) {
        for (final number in [1, 2, 3]) {
          testWidgets('two taps on „$buttonName“, $gap ms apart, $loadingName '
              'loading, entry $number of 3: one step', (tester) async {
            final run = await SeriesRun.start(tester, loading);
            await run.goTo(number);

            // The same place twice, as a finger does. 0 ms: before the next
            // frame; at the last entry after it, because right after a page
            // was closed Flutter itself takes no tap until then.
            final place = tester.getCenter(find.byKey(button));
            await tester.tapAt(place);
            if (number == 3) await tester.pump();
            await wait(tester, gap);
            await tester.tapAt(place);
            await look(tester);

            expect(tester.takeException(), isNull);
            expect(run.mock.reviewed, [if (byReview) run.ids[number - 1]]);
            if (number < 3) {
              run.expectAt(number + 1);
            } else {
              run.expectClosed(
                reviewed: byReview ? 1 : 0,
                skipped: byReview ? 2 : 3,
              );
            }
          });
        }
      }

      testWidgets('„$buttonName“ at a normal pace, $loadingName loading: every '
          'tap counts', (tester) async {
        final run = await SeriesRun.start(tester, loading);
        for (var i = 1; i <= 3; i++) {
          // Loaded, and then a little more than half a second to look.
          await tester.pump(loading);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 550));
          run.expectAt(i);
          await tester.tap(find.byKey(button));
          await tester.pump();
        }
        await look(tester);
        run.expectClosed(reviewed: byReview ? 3 : 0, skipped: byReview ? 0 : 3);
        expect(run.mock.reviewed, byReview ? run.ids : isEmpty);
      });
    }
  }

  testWidgets('„Geprüft“ and at once „Überspringen“: the next entry stays', (
    tester,
  ) async {
    final run = await SeriesRun.start(tester, Duration.zero);
    await run.goTo(1);
    await tester.tap(find.byKey(review));
    await wait(tester, 100);
    await tester.tap(find.byKey(skip));
    await look(tester);
    run.expectAt(2);
  });

  testWidgets('an entry that loads for long: „Überspringen“ works after one '
      'second', (tester) async {
    final run = await SeriesRun.start(tester, const Duration(seconds: 30));
    // Every entry has a second of its own.
    for (final number in [1, 2]) {
      await tester.pump(const Duration(milliseconds: 900));
      await tester.tap(find.byKey(skip));
      await tester.pump();
      run.expectAt(number);
      await tester.pump(const Duration(milliseconds: 150));
      await tester.tap(find.byKey(skip));
      await tester.pump();
      run.expectAt(number + 1);
    }
    await tester.pump(const Duration(seconds: 60)); // The late answers.
    expect(tester.takeException(), isNull);
    run.expectAt(3);
  });

  testWidgets('an entry that appears after more than a second: a tap meant '
      'for the empty page does nothing', (tester) async {
    final run = await SeriesRun.start(
      tester,
      const Duration(milliseconds: 1500),
    );
    await tester.pump(const Duration(milliseconds: 1500));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byType(CircularProgressIndicator), findsNothing);
    await tester.tap(find.byKey(skip));
    await tester.tap(find.byKey(review));
    await tester.pump();
    run.expectAt(1);
    expect(run.mock.reviewed, isEmpty);

    await tester.pump(const Duration(milliseconds: 450));
    await tester.tap(find.byKey(skip));
    await tester.pump();
    run.expectAt(2);
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('an error: a second quick tap does not skip it unseen, a later '
      'one does', (tester) async {
    final run = await SeriesRun.start(tester, Duration.zero, failing: 2);
    await run.goTo(1);
    await tester.tap(find.byKey(skip));
    await wait(tester, 100);
    await tester.tap(find.byKey(skip));
    await look(tester);
    run.expectAt(2);
    expect(find.text('Erneut versuchen'), findsOneWidget);
    await tester.tap(find.byKey(skip));
    await look(tester);
    run.expectAt(3);
  });

  testWidgets('two quick taps at the last entry: the timeline stays open', (
    tester,
  ) async {
    final mock = LoadingMock(Duration.zero);
    final n = (await mock.waitingIds()).length;
    await startOnTimeline(tester, mock);
    await tester.tap(find.byKey(const Key('reviewAll')));
    await look(tester);
    for (var i = 1; i < n; i++) {
      await tester.tap(find.byKey(skip));
      await look(tester);
    }
    expect(find.text('$n von $n'), findsOneWidget);
    final place = tester.getCenter(find.byKey(skip));
    await tester.tapAt(place);
    await wait(tester, 100);
    await tester.tapAt(place);
    await look(tester);
    expect(find.byType(EntryScreen), findsNothing);
    expect(find.byType(TimelineScreen), findsOneWidget);
    expect(find.text('0 geprüft, $n übersprungen.'), findsOneWidget);
  });
}

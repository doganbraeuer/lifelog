// The timeline with background uploads (plan item E, part 3): polling while
// something is read, „Alle prüfen (n)“ as a series, „Alle erneut versuchen
// (n)“ and the greyed row of an entry being read.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifelog/api/api_exception.dart';
import 'package:lifelog/api/mock_api_client.dart';
import 'package:lifelog/model/entry.dart';
import 'package:lifelog/screens/entry_screen.dart';
import 'package:lifelog/screens/timeline_screen.dart';
import 'package:lifelog/widgets/error_view.dart';
import 'package:lifelog/widgets/status_icon.dart';

import '../helpers.dart';

/// The mock with a clock the test moves; counts the list requests and can
/// make them fail.
class CountingMock extends MockApiClient {
  CountingMock({Duration backgroundDelay = const Duration(seconds: 20)})
    : super(
        delay: Duration.zero,
        uploadDelay: Duration.zero,
        transcriptionDelay: Duration.zero,
        backgroundDelay: backgroundDelay,
        clock: () => _now,
      ) {
    _now = mockNow;
    useToken(signInForTest('admin'));
  }

  static var _now = mockNow;

  /// Moves the mock's clock (the worker reads by it).
  void advance(Duration duration) => _now = _now.add(duration);

  var lists = 0;
  var failLists = false;

  @override
  Future<List<EntrySummary>> listEntriesWithParameters(
    Map<String, String> parameter,
  ) async {
    lists++;
    if (failLists) {
      throw const ApiException(
        code: ErrorCode.networkError,
        message: 'Keine Verbindung zum Server.',
      );
    }
    return super.listEntriesWithParameters(parameter);
  }
}

Future<Entry> uploadInBackground(MockApiClient mock, String name) =>
    mock.upload(testPdf(name).bytes, name, module: 'health', background: true);

/// The app on the timeline of „Gesundheit“; spinners are still icons, so
/// that it can settle while entries are being read.
Future<void> startOnTimeline(WidgetTester tester, MockApiClient mock) async {
  turnOffAnimations(tester);
  useLargeScreen(tester);
  await tester.pumpWidget(testApp(mock));
  await tester.pumpAndSettle();
  await openHealth(tester);
}

/// The next entry of „Alle prüfen“ is there and was looked at: right after it
/// appeared, its buttons ignore a tap (review_series_taps_test.dart).
Future<void> settleInSeries(WidgetTester tester) async {
  await tester.pumpAndSettle();
  await tester.pump(const Duration(milliseconds: 500));
}

/// Moves the app through the lifecycle states one by one, as the platform
/// does.
void lifecycle(WidgetTester tester, List<AppLifecycleState> states) {
  for (final state in states) {
    tester.binding.handleAppLifecycleStateChanged(state);
  }
}

int openReviews(List<EntrySummary> entries) =>
    entries.where((e) => e.needsOpenReview).length;

void main() {
  group('polling', () {
    testWidgets('a failed silent reload ends the progress of a visible '
        'reload it overtook', (tester) async {
      final mock = CountingMock();
      await startOnTimeline(tester, mock);
      final state = tester.state<TimelineScreenState>(
        find.byType(TimelineScreen),
      );
      final before = mock.lists;

      // Start both before yielding, so the first reply is already stale.
      final visible = state.reload();
      mock.failLists = true;
      await state.reload(silent: true);
      await visible;
      await tester.pump();

      expect(mock.lists, before + 2);
      expect(find.byKey(const ValueKey('entry-$noteId')), findsOneWidget);
      expect(find.byType(ErrorView), findsNothing);
      expect(find.byType(LinearProgressIndicator), findsNothing);
    });

    testWidgets('every 5 s while something is read; stops once all are '
        'done', (tester) async {
      final mock = CountingMock();
      await uploadInBackground(mock, 'neu.pdf');
      await startOnTimeline(tester, mock);
      expect(find.text(notReadyTitleText), findsOneWidget);
      expect(findFileName('neu.pdf'), findsOneWidget);
      final start = mock.lists;

      await tester.pump(const Duration(seconds: 4));
      expect(mock.lists, start);
      await tester.pump(const Duration(seconds: 1));
      expect(mock.lists, start + 1);
      await tester.pump(const Duration(seconds: 5));
      expect(mock.lists, start + 2);

      // Read now: the next poll shows it as read and stops polling.
      mock.advance(const Duration(seconds: 30));
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      expect(mock.lists, start + 3);
      expect(find.text(notReadyTitleText), findsNothing);
      await tester.pump(const Duration(minutes: 1));
      expect(mock.lists, start + 3);
    });

    testWidgets('no polling without an entry being read', (tester) async {
      final mock = CountingMock();
      await startOnTimeline(tester, mock);
      final start = mock.lists;

      await tester.pump(const Duration(minutes: 1));
      expect(mock.lists, start);
    });

    testWidgets('stops in the background, loads at once on resuming', (
      tester,
    ) async {
      final mock = CountingMock();
      await uploadInBackground(mock, 'neu.pdf');
      await startOnTimeline(tester, mock);
      final start = mock.lists;

      lifecycle(tester, [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
      ]);
      await tester.pump(const Duration(minutes: 1));
      expect(mock.lists, start);

      lifecycle(tester, [
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]);
      await tester.pump();
      expect(mock.lists, start + 1);
      // And polls again from there.
      await tester.pump(const Duration(seconds: 5));
      expect(mock.lists, start + 2);
    });

    testWidgets('a failed poll keeps the list, no error screen; the next '
        'pause is longer', (tester) async {
      final mock = CountingMock();
      await uploadInBackground(mock, 'neu.pdf');
      await startOnTimeline(tester, mock);
      final start = mock.lists;

      mock.failLists = true;
      await tester.pump(const Duration(seconds: 5));
      await tester.pump();
      expect(mock.lists, start + 1);
      expect(find.byType(ErrorView), findsNothing);
      expect(findFileName('neu.pdf'), findsOneWidget);

      // 10 s instead of 5 s now.
      await tester.pump(const Duration(seconds: 5));
      expect(mock.lists, start + 1);
      await tester.pump(const Duration(seconds: 5));
      expect(mock.lists, start + 2);
      // Then 20 s.
      await tester.pump(const Duration(seconds: 19));
      expect(mock.lists, start + 2);
      await tester.pump(const Duration(seconds: 1));
      expect(mock.lists, start + 3);

      // Back again: 5 s.
      mock.failLists = false;
      await tester.pump(const Duration(seconds: 30));
      await tester.pump();
      expect(mock.lists, start + 4);
      await tester.pump(const Duration(seconds: 5));
      expect(mock.lists, start + 5);
    });
  });

  group('rows', () {
    testWidgets('an entry being read: file name, upload time in italics, '
        '„Wird verarbeitet“, greyed except its icon', (tester) async {
      final mock = CountingMock();
      final entry = await uploadInBackground(mock, 'neu.pdf');
      await startOnTimeline(tester, mock);

      final row = find.byKey(ValueKey('entry-${entry.id}'));
      final title = find.descendant(of: row, matching: findFileName('neu.pdf'));
      expect(title, findsOneWidget);
      expect(
        find.descendant(of: row, matching: find.text('Wird verarbeitet')),
        findsOneWidget,
      );
      final time = find.descendant(
        of: row,
        matching: find.textContaining('04.11.2026, '),
      );
      expect(tester.widget<Text>(time).style?.fontStyle, FontStyle.italic);

      final opacity = tester.widget<Opacity>(
        find.ancestor(of: title, matching: find.byType(Opacity)).first,
      );
      expect(opacity.opacity, processingOpacity);
      expect(
        find.ancestor(
          of: find.byType(EntryStatusIcon),
          matching: find.byType(Opacity),
        ),
        findsNothing,
      );
    });

    testWidgets('a failed entry: its reason in the row', (tester) async {
      final mock = CountingMock(backgroundDelay: Duration.zero);
      final entry = await uploadInBackground(mock, 'unreadable.pdf');
      await startOnTimeline(tester, mock);

      final row = find.byKey(ValueKey('entry-${entry.id}'));
      expect(find.text(notReadyTitleText), findsOneWidget);
      expect(
        find.descendant(of: row, matching: find.byIcon(Icons.close)),
        findsOneWidget,
      );
      final failed = await mock.getEntry(entry.id);
      expect(
        find.descendant(of: row, matching: find.text(failed.error!.message)),
        findsOneWidget,
      );
    });
  });

  group('„Alle prüfen (n)“', () {
    testWidgets('counts the entries to check and is gone at 0', (tester) async {
      final mock = fastMock();
      final n = openReviews(await mock.listEntries(module: 'health'));
      expect(n, greaterThan(1));
      await startOnTimeline(tester, mock);
      expect(find.text('Alle prüfen ($n)'), findsOneWidget);

      for (final e in await mock.listEntries(module: 'health')) {
        if (e.needsOpenReview) await mock.reviewEntry(e.id);
      }
      // Reload by switching the order.
      await tester.tap(
        find.byTooltip('Neueste zuerst (tippen: älteste zuerst)'),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('reviewAll')), findsNothing);
    });

    testWidgets('the series: „Geprüft“ marks and goes on, „Überspringen“ '
        'goes on, then the summary', (tester) async {
      final mock = fastMock();
      final ids = [
        for (final e in await mock.listEntries(module: 'health'))
          if (e.needsOpenReview) e.id,
      ];
      final n = ids.length;
      await startOnTimeline(tester, mock);

      await tester.tap(find.byKey(const Key('reviewAll')));
      await settleInSeries(tester);
      expect(find.byType(EntryScreen), findsOneWidget);
      expect(find.text('1 von $n'), findsOneWidget);

      await tester.tap(find.byKey(const Key('markReviewed')));
      await settleInSeries(tester);
      expect(find.text('2 von $n'), findsOneWidget);
      expect((await mock.getEntry(ids[0])).reviewedAt, isNotNull);

      await tester.tap(find.byKey(const Key('seriesSkip')));
      await settleInSeries(tester);
      expect((await mock.getEntry(ids[1])).reviewedAt, isNull);

      // The rest: check all.
      for (var i = 3; i <= n; i++) {
        expect(find.text('$i von $n'), findsOneWidget);
        await tester.tap(find.byKey(const Key('markReviewed')));
        await settleInSeries(tester);
      }

      expect(find.byType(EntryScreen), findsNothing);
      expect(find.text('${n - 1} geprüft, 1 übersprungen.'), findsOneWidget);
      // Reloaded: only the skipped one is left.
      expect(find.text('Alle prüfen (1)'), findsOneWidget);
    });

    // An entry that does not open must not hold up the others.
    for (final (name, error) in [
      (
        'no connection',
        const ApiException(code: ErrorCode.networkError, message: ''),
      ),
      (
        'deleted meanwhile (404)',
        const ApiException(
          httpStatus: 404,
          code: ErrorCode.entryNotFound,
          message: '',
        ),
      ),
      (
        'an error of the server',
        const ApiException(
          httpStatus: 500,
          code: ErrorCode.internalError,
          message: '',
        ),
      ),
    ]) {
      testWidgets('an entry that cannot be loaded, $name: „Überspringen“ goes '
          'on, „Geprüft“ is off', (tester) async {
        final mock = FirstEntryMock();
        final ids = await mock.waitingIds();
        await startOnTimeline(tester, mock);
        mock.blocked = ids.first;
        mock.error = error;

        await tester.tap(find.byKey(const Key('reviewAll')));
        await settleInSeries(tester);
        expect(find.text('1 von ${ids.length}'), findsOneWidget);
        expect(find.text('Erneut versuchen'), findsOneWidget);
        expect(buttonOf(tester, 'markReviewed').onPressed, isNull);

        await tester.tap(find.byKey(const Key('seriesSkip')));
        await settleInSeries(tester);
        expect(find.text('2 von ${ids.length}'), findsOneWidget);
        expect(buttonOf(tester, 'markReviewed').onPressed, isNotNull);

        for (var i = 2; i <= ids.length; i++) {
          await tester.tap(find.byKey(const Key('markReviewed')));
          await settleInSeries(tester);
        }
        expect(
          find.text('${ids.length - 1} geprüft, 1 übersprungen.'),
          findsOneWidget,
        );
      });
    }

    testWidgets('an entry that is still loading can be skipped; its answer '
        'comes too late and changes nothing', (tester) async {
      turnOffAnimations(tester);
      final mock = FirstEntryMock();
      final ids = await mock.waitingIds();
      final late = await mock.getEntry(ids.first);
      await startOnTimeline(tester, mock);
      mock.blocked = ids.first;

      await tester.tap(find.byKey(const Key('reviewAll')));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('1 von ${ids.length}'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(buttonOf(tester, 'markReviewed').onPressed, isNull);

      await tester.tap(find.byKey(const Key('seriesSkip')));
      await tester.pumpAndSettle();
      expect(find.text('2 von ${ids.length}'), findsOneWidget);
      mock.answer.complete(late);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('2 von ${ids.length}'), findsOneWidget);
      expect(buttonOf(tester, 'markReviewed').onPressed, isNotNull);
      expect((await mock.getEntry(ids[1])).reviewedAt, isNull);
    });

    testWidgets('„Erneut versuchen“ in the series: „Geprüft“ is on again', (
      tester,
    ) async {
      final mock = FirstEntryMock();
      final ids = await mock.waitingIds();
      await startOnTimeline(tester, mock);
      mock.blocked = ids.first;
      mock.error = const ApiException(
        code: ErrorCode.networkError,
        message: '',
      );
      await tester.tap(find.byKey(const Key('reviewAll')));
      await tester.pumpAndSettle();

      mock.blocked = null;
      await tester.tap(find.text('Erneut versuchen'));
      await tester.pumpAndSettle();
      expect(buttonOf(tester, 'markReviewed').onPressed, isNotNull);
    });

    testWidgets('„Zurück“ ends the series early', (tester) async {
      final mock = fastMock();
      await startOnTimeline(tester, mock);
      await tester.tap(find.byKey(const Key('reviewAll')));
      await tester.pumpAndSettle();

      await tapBack(tester);
      expect(find.byType(EntryScreen), findsNothing);
      expect(find.textContaining('übersprungen'), findsNothing);
    });
  });

  group('„Alle erneut versuchen (n)“', () {
    testWidgets('only from 2 failed entries', (tester) async {
      final mock = CountingMock(backgroundDelay: Duration.zero);
      await uploadInBackground(mock, 'modelerror1.pdf');
      await startOnTimeline(tester, mock);
      expect(find.byKey(const Key('retryAll')), findsNothing);
    });

    testWidgets('sends all failed again, then a message with the number', (
      tester,
    ) async {
      final mock = CountingMock(backgroundDelay: Duration.zero);
      final a = await uploadInBackground(mock, 'modelerror1.pdf');
      final b = await uploadInBackground(mock, 'modelerror2.pdf');
      await startOnTimeline(tester, mock);
      expect(find.text('Alle erneut versuchen (2)'), findsOneWidget);

      await tester.tap(find.byKey(const Key('retryAll')));
      await tester.pumpAndSettle();

      expect(
        find.text('2 Einträge werden erneut verarbeitet.'),
        findsOneWidget,
      );
      // An overload works on the second attempt: both read now.
      expect((await mock.getEntry(a.id)).isFailed, isFalse);
      expect((await mock.getEntry(b.id)).isFailed, isFalse);
      expect(find.byKey(const Key('retryAll')), findsNothing);
    });
  });
}

/// The title of the group at the top.
const notReadyTitleText = 'Noch nicht fertig';

/// The button with this key.
ButtonStyleButton buttonOf(WidgetTester tester, String key) =>
    tester.widget<ButtonStyleButton>(find.byKey(Key(key)));

/// The sample data, but the entry [blocked] fails with [error], or without
/// one answers only once [answer] is complete.
class FirstEntryMock extends MockApiClient {
  FirstEntryMock()
    : super(
        delay: Duration.zero,
        uploadDelay: Duration.zero,
        clock: () => mockNow,
      ) {
    useToken(signInForTest('admin'));
  }

  String? blocked;
  ApiException? error;
  final answer = Completer<Entry>();

  /// The entries of „Alle prüfen“, in their order.
  Future<List<String>> waitingIds() async => [
    for (final e in await listEntries(module: 'health'))
      if (e.needsOpenReview) e.id,
  ];

  @override
  Future<Entry> getEntry(String id) async {
    if (id != blocked) return super.getEntry(id);
    if (error case final error?) throw error;
    return answer.future;
  }
}

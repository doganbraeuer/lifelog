// The timeline with background uploads (plan item E, part 3): polling while
// something is read, „Alle prüfen (n)“ as a series, „Alle erneut versuchen
// (n)“ and the greyed row of an entry being read.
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
      await tester.pumpAndSettle();
      expect(find.byType(EntryScreen), findsOneWidget);
      expect(find.text('1 von $n'), findsOneWidget);

      await tester.tap(find.byKey(const Key('markReviewed')));
      await tester.pumpAndSettle();
      expect(find.text('2 von $n'), findsOneWidget);
      expect((await mock.getEntry(ids[0])).reviewedAt, isNotNull);

      await tester.tap(find.byKey(const Key('seriesSkip')));
      await tester.pumpAndSettle();
      expect((await mock.getEntry(ids[1])).reviewedAt, isNull);

      // The rest: check all.
      for (var i = 3; i <= n; i++) {
        expect(find.text('$i von $n'), findsOneWidget);
        await tester.tap(find.byKey(const Key('markReviewed')));
        await tester.pumpAndSettle();
      }

      expect(find.byType(EntryScreen), findsNothing);
      expect(find.text('${n - 1} geprüft, 1 übersprungen.'), findsOneWidget);
      // Reloaded: only the skipped one is left.
      expect(find.text('Alle prüfen (1)'), findsOneWidget);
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

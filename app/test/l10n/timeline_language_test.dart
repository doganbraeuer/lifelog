// The timeline in English: the English texts are there and no German is
// left. German stays as before (timeline_screen_test, timeline_axis_test,
// background_timeline_test, entry_screen_test). Issuers and other document
// content stay as they are.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifelog/api/api_exception.dart';
import 'package:lifelog/api/mock_api_client.dart';
import 'package:lifelog/l10n/formats.dart';
import 'package:lifelog/model/entry.dart';
import 'package:lifelog/model/plain_date.dart';

import '../helpers.dart';
import '../screens/background_timeline_test.dart'
    show CountingMock, uploadInBackground;
import 'frame_language_test.dart' show usePhoneInEnglish;

const english = Locale('en');

/// The issuers of the mock's sample entries: document content, never
/// translated.
const _issuers = [
  'Labor Muster GmbH, Salzburg',
  'Dr. Erika Beispiel, Allgemeinmedizin',
  'Blutdruckmessung zu Hause',
  'Dr. Jonas Muster, Innere Medizin',
  'Radiologie Beispiel, Salzburg',
  'Laborpraxis Nord, Salzburg',
];

/// German letters and quotation marks, and German words of the timeline
/// that have none.
final _german = RegExp(
  '[äöüßÄÖÜ„]|'
  r'\b(alle|bitte|datum|dokument|dokumente|dokumentdatum|eintrag|erneut|'
  r'fertig|hochladen|importdatum|importiert|keine|lade|nach|neueste|nicht|'
  r'noch|ohne|quelle|sortieren|unbekannt|versuchen|werden|wird|zeitleiste|'
  r'zuerst)\b',
  caseSensitive: false,
);

/// Nothing on the screen is German except [content].
void expectNoGerman(WidgetTester tester, {List<String> content = _issuers}) {
  final texts = [
    for (final text in tester.widgetList<RichText>(find.byType(RichText)))
      text.text.toPlainText(),
    for (final tip in tester.widgetList<Tooltip>(find.byType(Tooltip)))
      tip.message ?? '',
  ];
  for (final text in texts) {
    var rest = text;
    for (final typed in content) {
      rest = rest.replaceAll(typed, '');
    }
    expect(rest, isNot(contains(_german)), reason: 'still German: "$text"');
  }
}

/// The app with the phone in English, on the timeline of „Health“.
/// Spinners are still icons, so that it can settle while entries are read.
Future<void> openTimelineInEnglish(
  WidgetTester tester, [
  MockApiClient? mock,
]) async {
  usePhoneInEnglish(tester);
  turnOffAnimations(tester);
  await tester.pumpWidget(testApp(mock ?? fastMock()));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Health'));
  await tester.pumpAndSettle();
}

/// Retrying works once, then the daily limit stops it.
class LimitAfterOneRetryMock extends CountingMock {
  LimitAfterOneRetryMock() : super(backgroundDelay: Duration.zero);

  var _retries = 0;

  @override
  Future<Entry> retryEntry(String id) {
    if (_retries++ >= 1) {
      throw const ApiException(
        httpStatus: 429,
        code: ErrorCode.limitReached,
        message: 'Du hast dein Tageslimit erreicht.',
      );
    }
    return super.retryEntry(id);
  }
}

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

  group('timeline', () {
    testWidgets('title, sort menu, order and the line below the app bar', (
      tester,
    ) async {
      final mock = fastMock();
      final lab = await mock.getEntry(labReportId);
      await openTimelineInEnglish(tester, mock);

      expect(
        find.descendant(
          of: find.byType(AppBar),
          matching: find.text('Timeline'),
        ),
        findsOneWidget,
      );
      expect(find.byTooltip('Sort by'), findsOneWidget);
      expect(
        find.byTooltip('Newest first (tap: oldest first)'),
        findsOneWidget,
      );
      expect(find.text('Document date · newest first'), findsOneWidget);
      expectNoGerman(tester);

      await tester.tap(find.byTooltip('Sort by'));
      await tester.pumpAndSettle();
      expect(find.text('By document date'), findsOneWidget);
      expect(find.text('By date added'), findsOneWidget);
      expectNoGerman(tester);

      await tester.tap(find.text('By date added'));
      await tester.pumpAndSettle();
      expect(find.text('Date added · newest first'), findsOneWidget);
      // Each row says when it was added.
      expect(
        find.text(
          'Labor Muster GmbH, Salzburg\n'
          'Added: ${formatDateTime(lab.importedAt, english)}',
        ),
        findsOneWidget,
      );
      expectNoGerman(tester);

      await tester.tap(find.byTooltip('Newest first (tap: oldest first)'));
      await tester.pumpAndSettle();
      expect(find.text('Date added · oldest first'), findsOneWidget);
      expect(
        find.byTooltip('Oldest first (tap: newest first)'),
        findsOneWidget,
      );
      expectNoGerman(tester);

      await tester.tap(find.byTooltip('Sort by'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('By document date'));
      await tester.pumpAndSettle();
      expect(find.text('Document date · oldest first'), findsOneWidget);
    });

    testWidgets('rows and groups: issuer unknown, no date, „Check all“', (
      tester,
    ) async {
      final mock = fastMock();
      final toCheck = (await mock.listEntries(module: 'health'))
          .where((e) => e.needsOpenReview)
          .length;
      await openTimelineInEnglish(tester, mock);

      expect(find.text('Check all ($toCheck)'), findsOneWidget);
      expect(find.text('Issuer unknown'), findsOneWidget);
      // The group at the end and the place of the date in its row.
      expect(find.text('No date'), findsOneWidget);
      expect(find.text('no date'), findsOneWidget);
      expectNoGerman(tester);
    });

    testWidgets('not ready yet, „Try all again“ and its message', (
      tester,
    ) async {
      final mock = CountingMock(backgroundDelay: Duration.zero);
      await uploadInBackground(mock, 'modelerror1.pdf');
      await uploadInBackground(mock, 'modelerror2.pdf');
      await openTimelineInEnglish(tester, mock);

      expect(find.text('Not ready yet'), findsOneWidget);
      expect(find.text('Try all again (2)'), findsOneWidget);
      expectNoGerman(tester);

      await tester.tap(find.byKey(const Key('retryAll')));
      await tester.pumpAndSettle();
      expect(find.text('2 entries are being processed again.'), findsOneWidget);
      expectNoGerman(tester);
    });

    testWidgets('the message in the singular, with the error that stopped '
        'it', (tester) async {
      final mock = LimitAfterOneRetryMock();
      await uploadInBackground(mock, 'modelerror1.pdf');
      await uploadInBackground(mock, 'modelerror2.pdf');
      await openTimelineInEnglish(tester, mock);

      await tester.tap(find.byKey(const Key('retryAll')));
      await tester.pumpAndSettle();
      expect(
        find.text(
          "1 entry is being processed again. You've reached your daily "
          'limit. You can continue tomorrow.',
        ),
        findsOneWidget,
      );
      expectNoGerman(tester);
    });

    testWidgets('empty timeline', (tester) async {
      await openTimelineInEnglish(tester, fastMock(withSampleData: false));

      expect(find.text('No documents yet.'), findsOneWidget);
      expect(
        find.text(
          'Upload a photo, a PDF or a text. It will then show up here in '
          'the timeline.',
        ),
        findsOneWidget,
      );
      expect(find.text('Upload document'), findsOneWidget);
      expectNoGerman(tester);
    });

    testWidgets('a text without a date: date and time of the import', (
      tester,
    ) async {
      final clock = DateTime.utc(2026, 11, 23, 9, 46);
      final mock = fastMock(clock: () => clock);
      const note = 'Blutdruck 130 zu 85, Puls 64';
      await mock.importText(note, module: 'health');
      await openTimelineInEnglish(tester, mock);

      final day = PlainDate.fromDateTime(clock.toLocal());
      expect(
        find.text('${formatDate(day, english)}, ${formatTime(clock, english)}'),
        findsOneWidget,
      );
      expectNoGerman(tester, content: [..._issuers, note]);
    });
  });
}

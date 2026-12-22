// The timeline, the entry and its verification in English: the English
// texts are there and no German is left. German stays as before
// (timeline_screen_test, timeline_axis_test, background_timeline_test,
// entry_screen_test, verification_view_test). Issuers, values and other
// document content stay as they are.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifelog/api/api_exception.dart';
import 'package:lifelog/api/mock_api_client.dart';
import 'package:lifelog/l10n/error_texts.dart';
import 'package:lifelog/l10n/formats.dart';
import 'package:lifelog/model/entry.dart';
import 'package:lifelog/model/entry_patch.dart';
import 'package:lifelog/model/plain_date.dart';
import 'package:lifelog/model/verification.dart';
import 'package:lifelog/screens/entry_screen.dart';
import 'package:lifelog/screens/timeline_screen.dart';
import 'package:lifelog/screens/verification_view.dart';

import '../helpers.dart';
import '../screens/background_timeline_test.dart'
    show CountingMock, settleInSeries, uploadInBackground;
import '../screens/verification_view_test.dart' as check;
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
  'Institut Probelabor, Hallein',
];

/// German letters and quotation marks, and German words of the timeline,
/// the entry, the verification and the correction dialogs that have none.
final _german = RegExp(
  '[äöüßÄÖÜ„]|'
  r'\b(abbrechen|abgleich|alle|angaben|bild|bitte|datum|dokument|'
  r'dokumente|dokumentdatum|eingegebenen|eintrag|einheit|entfernen|'
  r'erkannt|erkannte|erkannten|erneut|fertig|gefunden|gescannten|'
  r'gespeichert|hochladen|importdatum|importiert|keine|korrigiert|'
  r'korrigieren|lade|leer|leeren|lesen|markierung|nach|neueste|nicht|'
  r'nichts|noch|ohne|originaldatei|programm|quelle|sekunden|seiten|'
  r'sortieren|speichern|textebene|texterkennung|typ|uhr|unbekannt|'
  r'verarbeitet|versuchen|verworfen|volltext|von|werden|wert|werte|werten|'
  r'wird|zeitleiste|zuerst)\b',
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

/// The timeline in English, then the entry [id] as a tap on its row would
/// open it; [review] as right after an upload.
Future<void> openEntryInEnglish(
  WidgetTester tester,
  MockApiClient mock,
  String id, {
  bool review = false,
}) async {
  await openTimelineInEnglish(tester, mock);
  unawaited(
    tester
        .state<TimelineScreenState>(find.byType(TimelineScreen))
        .openEntry(id, review: review),
  );
  await tester.pumpAndSettle();
}

/// What [entry] says: never translated.
List<String> contentOf(Entry entry) => [
  ..._issuers,
  ?entry.issuer,
  entry.file.fileName,
  for (final fact in entry.facts) ...[fact.name, fact.value, ?fact.unit],
  for (final correction in entry.corrections) ?correction.recognized,
  ?entry.verification.engine,
];

/// „Save“ in the pencil's dialog.
Future<void> saveDialog(WidgetTester tester) async {
  await tester.tap(
    find.descendant(
      of: find.byType(AlertDialog),
      matching: find.widgetWithText(FilledButton, 'Save'),
    ),
  );
  await tester.pumpAndSettle();
}

/// Marking as checked fails: the entry is still being read.
class ReviewFailsMock extends CountingMock {
  ReviewFailsMock() : super(backgroundDelay: Duration.zero);

  @override
  Future<Entry> reviewEntry(String id) async => throw const ApiException(
    httpStatus: 409,
    code: ErrorCode.entryNotReady,
    message: 'Dieser Eintrag wird noch verarbeitet.',
    details: {'status': 'processing'},
  );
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

  group('entry', () {
    testWidgets('a read entry: sections, fields, notes, the original file '
        'and the tooltips', (tester) async {
      final mock = fastMock();
      final lab = await mock.getEntry(labReportId);
      await openEntryInEnglish(tester, mock, labReportId);

      expect(find.text('Document'), findsOneWidget);
      expect(find.text('Details found'), findsOneWidget);
      expect(find.text('Full text'), findsOneWidget);
      expect(find.text('Type'), findsOneWidget);
      expect(find.text('Document date'), findsOneWidget);
      expect(find.text('Issued by'), findsOneWidget);
      expect(find.text('Added'), findsOneWidget);
      expect(find.text('Oct 14, 2026'), findsOneWidget);
      expect(
        find.text(formatDateTime(lab.importedAt, english)),
        findsOneWidget,
      );
      // Leukocytes: corrected, and the second reading found the new value.
      expect(
        find.text('Value changed (detected: 6,3) · found in original'),
        findsOneWidget,
      );
      // CRP: not found in the original.
      expect(find.text('Not found in original'), findsWidgets);
      expect(find.text('Checked by you on Nov 3, 2026'), findsOneWidget);
      expect(
        find.text("The full text can't be changed in the prototype."),
        findsOneWidget,
      );
      expect(
        find.text('${formatFileSize(lab.file.size, english)} · PDF'),
        findsOneWidget,
      );
      expect(find.text('Open original'), findsOneWidget);
      expect(find.byTooltip('Change type'), findsOneWidget);
      expect(find.byTooltip('Change document date'), findsOneWidget);
      expect(find.byTooltip('Change issuer'), findsOneWidget);
      expect(find.byTooltip('Change Hämoglobin'), findsOneWidget);
      expect(find.byTooltip('Change CRP'), findsOneWidget);
      expect(find.byTooltip('Delete entry'), findsOneWidget);
      expectNoGerman(tester, content: contentOf(lab));
    });

    testWidgets('correction notes: type, date, value and unit, nothing '
        'detected', (tester) async {
      final mock = fastMock();
      await mock.correct(
        labReportId,
        EntryPatch(
          type: 'doctor_letter',
          documentDate: Value(PlainDate(2026, 10, 15)),
          facts: const [FactPatch('f2', unit: Value('g/l'))],
        ),
      );
      await mock.correct(
        otherId,
        const EntryPatch(issuer: Value('Praxis Beispiel')),
      );
      final lab = await mock.getEntry(labReportId);
      final other = await mock.getEntry(otherId);
      await openEntryInEnglish(tester, mock, labReportId);

      // Raw values as the screen shows them: the type's name, the date in
      // English.
      expect(find.text('Changed (detected: Lab report)'), findsOneWidget);
      expect(
        find.textContaining('Changed (detected: Oct 14, 2026)'),
        findsOneWidget,
      );
      // Value and unit of one fact, one line each.
      expect(
        find.textContaining(
          'Value changed (detected: 6,3)\nUnit changed (detected: G/l)',
        ),
        findsOneWidget,
      );
      expectNoGerman(tester, content: contentOf(lab));

      await tester.pageBack();
      await tester.pumpAndSettle();
      unawaited(
        tester
            .state<TimelineScreenState>(find.byType(TimelineScreen))
            .openEntry(otherId),
      );
      await tester.pumpAndSettle();
      expect(find.text('Changed (nothing detected)'), findsOneWidget);
      // No date detected, and a photo.
      expect(find.text('not detected'), findsOneWidget);
      expect(
        find.text('${formatFileSize(other.file.size, english)} · Photo'),
        findsOneWidget,
      );
      expectNoGerman(tester, content: contentOf(other));
    });

    testWidgets('a corrected value that is not in the original', (
      tester,
    ) async {
      final mock = fastMock();
      final prescription = await mock.getEntry(prescriptionId);
      await openEntryInEnglish(tester, mock, prescriptionId);

      expect(find.text('Value changed (detected: 2)'), findsOneWidget);
      expect(find.text('Please check: not found in original'), findsOneWidget);
      expectNoGerman(tester, content: contentOf(prescription));

      await tester.tap(find.byKey(const Key('markReviewed')));
      await tester.pumpAndSettle();
      expect(
        find.text('Value changed (detected: 2) · not found in original'),
        findsOneWidget,
      );
      expect(find.textContaining('Please check'), findsNothing);
      expectNoGerman(tester, content: contentOf(prescription));
    });

    testWidgets('a correction saved with the pencil', (tester) async {
      final mock = fastMock();
      await openEntryInEnglish(tester, mock, labReportId);

      await tester.tap(find.byTooltip('Change issuer'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Labor Beispiel');
      await saveDialog(tester);
      expect(find.text('Change saved.'), findsOneWidget);
      // Then what the second reading says about the new value.
      expect(
        find.textContaining('Changed (detected: ${_issuers.first})'),
        findsOneWidget,
      );
    });

    testWidgets('right after an upload: the notice, „Save“ and „Discard“', (
      tester,
    ) async {
      final mock = fastMock();
      final lab = await mock.getEntry(labReportId);
      await openEntryInEnglish(tester, mock, labReportId, review: true);

      expect(
        find.text(
          'Please check the details found and change them with the pencil '
          'if needed. Then save or discard.',
        ),
        findsOneWidget,
      );
      expect(find.text('Discard'), findsOneWidget);
      expect(find.text('Save'), findsOneWidget);
      expectNoGerman(tester, content: contentOf(lab));

      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(find.text('Saved.'), findsOneWidget);
      expect(find.byType(TimelineScreen), findsOneWidget);
      // The next message would wait for this one.
      ScaffoldMessenger.of(tester.element(find.byType(TimelineScreen)))
          .removeCurrentSnackBar();
      await tester.pumpAndSettle();

      unawaited(
        tester
            .state<TimelineScreenState>(find.byType(TimelineScreen))
            .openEntry(labReportId, review: true),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Discard'));
      await tester.pumpAndSettle();
      expect(find.text('Discarded.'), findsOneWidget);
      expectNoGerman(tester);
    });

    testWidgets('„Save“ when marking as checked fails: saved anyway', (
      tester,
    ) async {
      await openEntryInEnglish(
        tester,
        ReviewFailsMock(),
        doctorLetterId,
        review: true,
      );

      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(
        find.text(
          'Saved, but not marked as checked: This entry is still being '
          'processed.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('delete: the question, „Cancel“, „Delete“ and the message', (
      tester,
    ) async {
      final mock = fastMock();
      final lab = await mock.getEntry(labReportId);
      await openEntryInEnglish(tester, mock, labReportId);

      await tester.tap(find.byTooltip('Delete entry'));
      await tester.pumpAndSettle();
      expect(find.text('Delete entry?'), findsOneWidget);
      expect(
        find.text(
          'The entry, its original file and its search data will be '
          'deleted for good.',
        ),
        findsOneWidget,
      );
      expect(find.text('Cancel'), findsOneWidget);
      expectNoGerman(tester, content: contentOf(lab));

      await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
      await tester.pumpAndSettle();
      expect(find.text('Entry deleted.'), findsOneWidget);
      expectNoGerman(tester);
    });

    testWidgets('an entry that asks for a review: „Checked“', (tester) async {
      final mock = fastMock();
      final letter = await mock.getEntry(doctorLetterId);
      await openEntryInEnglish(tester, mock, doctorLetterId);

      expectNoGerman(tester, content: contentOf(letter));
      await tester.tap(find.text('Checked'));
      await tester.pumpAndSettle();
      expect(find.text('Marked as checked.'), findsOneWidget);
    });

    testWidgets('a series from „Check all“: position, „Skip“, „Checked“ and '
        'the message at the end', (tester) async {
      final mock = fastMock();
      final toCheck = [
        for (final e in await mock.listEntries(module: 'health'))
          if (e.needsOpenReview) e,
      ];
      expect(toCheck, hasLength(6));
      await openTimelineInEnglish(tester, mock);

      await tester.tap(find.text('Check all (6)'));
      await settleInSeries(tester);
      expect(find.text('1 of 6'), findsOneWidget);
      expect(find.text('Skip'), findsOneWidget);
      expect(find.text('Checked'), findsOneWidget);
      expectNoGerman(
        tester,
        content: contentOf(await mock.getEntry(toCheck.first.id)),
      );

      await tester.tap(find.text('Skip'));
      await settleInSeries(tester);
      for (var i = 2; i <= 6; i++) {
        expect(find.text('$i of 6'), findsOneWidget);
        await tester.tap(find.text('Checked'));
        await settleInSeries(tester);
      }
      expect(find.text('5 entries checked, 1 skipped.'), findsOneWidget);
      expectNoGerman(tester);
    });

    test('the message after a series: singular and plural', () {
      expect(en.reviewSeriesResult(1, 0), '1 entry checked, 0 skipped.');
      expect(en.reviewSeriesResult(3, 2), '3 entries checked, 2 skipped.');
      expect(en.reviewSeriesResult(0, 2), '0 entries checked, 2 skipped.');
    });

    testWidgets('being read: „Processing“ and how long it takes', (
      tester,
    ) async {
      final mock = fastMock(backgroundDelay: const Duration(hours: 1));
      final entry = await mock.upload(
        testPdf('neu.pdf').bytes,
        'neu.pdf',
        module: 'health',
        background: true,
      );
      await openEntryInEnglish(tester, mock, entry.id);

      expect(find.text('Processing'), findsOneWidget);
      expect(
        find.text(
          'Reading takes about 20 to 60 seconds. You can close the app.',
        ),
        findsOneWidget,
      );
      expect(find.text('Open original'), findsOneWidget);
      expect(find.byTooltip('Delete entry'), findsOneWidget);
      expectNoGerman(tester, content: [..._issuers, 'neu.pdf']);
    });

    testWidgets('reading failed: the reason, „Delete“, „Try again“', (
      tester,
    ) async {
      final mock = fastMock();
      final entry = await mock.upload(
        testPdf('modelerror.pdf').bytes,
        'modelerror.pdf',
        module: 'health',
        background: true,
      );
      final failed = await mock.getEntry(entry.id);
      await openEntryInEnglish(tester, mock, entry.id);

      expect(find.text(entryErrorText(en, failed.error!)), findsOneWidget);
      expect(find.widgetWithText(OutlinedButton, 'Delete'), findsOneWidget);
      expectNoGerman(tester, content: [..._issuers, 'modelerror.pdf']);

      await tester.tap(find.widgetWithText(FilledButton, 'Try again'));
      await tester.pump();
      await tester.pump();
      expect(find.text('Processing again.'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
    });

    testWidgets('a text without a date: the date it was added, and a text '
        'file', (tester) async {
      final clock = DateTime.utc(2026, 11, 23, 9, 46);
      final mock = fastMock(clock: () => clock);
      const note = 'Blutdruck 130 zu 85, Puls 64';
      final entry = await mock.importText(note, module: 'health');
      await openEntryInEnglish(tester, mock, entry.id);

      final day = PlainDate.fromDateTime(clock.toLocal());
      expect(
        find.text('${formatDate(day, english)} (date added)'),
        findsOneWidget,
      );
      expect(
        find.text(
          'The text had no date. Added at ${formatTime(clock, english)}.',
        ),
        findsOneWidget,
      );
      expect(
        find.text('${formatFileSize(entry.file.size, english)} · Text'),
        findsOneWidget,
      );
      expectNoGerman(tester, content: [...contentOf(entry), note]);
    });
  });

  group('verification', () {
    test('summary: singular, plural and the percentage', () {
      expect(
        verificationTitle(en, check.unchecked(VerificationReason.noText)),
        'Not compared with the original',
      );
      expect(
        verificationTitle(en, check.checked(confirmed: 0, total: 0)),
        'No values to compare',
      );
      expect(
        verificationTitle(en, check.checked(confirmed: 1, total: 1)),
        'The value was found in the original',
      );
      expect(
        verificationTitle(en, check.checked(confirmed: 6, matchPercent: 100)),
        'All 6 values found in the original',
      );
      expect(
        verificationTitle(en, check.checked(confirmed: 0, total: 1)),
        '0 of 1 value found in the original',
      );
      expect(
        verificationTitle(en, check.checked()),
        '5 of 6 values found in the original',
      );
      expect(
        verificationTitle(en, check.checked(matchPercent: 83)),
        '5 of 6 values found in the original (83%)',
      );
      expect(
        verificationTitle(
          en,
          check.checked(confirmed: 0, total: 1, matchPercent: 0),
        ),
        '0 of 1 value found in the original (0%)',
      );
    });

    test('what was compared against, and corrected values', () {
      expect(
        sourceText(en, VerificationSource.pdfText, check.pdf),
        "Compared with the PDF's text layer",
      );
      expect(
        sourceText(en, VerificationSource.ocr, check.pdf),
        'Compared using text recognition in the scanned PDF',
      );
      expect(
        sourceText(en, VerificationSource.ocr, check.photo),
        'Compared using text recognition in the photo',
      );
      expect(
        sourceText(en, VerificationSource.ocr, check.text),
        'Compared using text recognition',
      );
      expect(
        sourceText(en, VerificationSource.text, check.text),
        'Compared with the typed text',
      );
      expect(
        sourceText(en, VerificationSource.mixed, check.pdf),
        'Compared with text layer and text recognition in the PDF',
      );
      expect(
        sourceText(en, VerificationSource.unknown, check.pdf),
        'Compared with the original',
      );
      expect(sourceText(en, null, check.pdf), 'Compared with the original');
      expect(
        verificationDetail(en, check.checked(), check.pdf),
        "Compared with the PDF's text layer",
      );
      expect(
        verificationDetail(en, check.checked(corrected: 1), check.pdf),
        "Compared with the PDF's text layer · 1 value changed",
      );
      expect(
        verificationDetail(en, check.checked(corrected: 2), check.pdf),
        "Compared with the PDF's text layer · 2 values changed",
      );
    });

    test('one neutral sentence per reason', () {
      final sentences = {
        for (final reason in [...VerificationReason.values, null])
          reason: reasonText(en, reason),
      };
      expect(
        sentences[VerificationReason.ocrUnavailable],
        "The automatic comparison isn't set up on this server.",
      );
      expect(
        sentences[VerificationReason.ocrFailed],
        "The original couldn't be read for the comparison.",
      );
      expect(
        sentences[VerificationReason.unsupportedFileType],
        "This file type can't be compared automatically.",
      );
      expect(
        sentences[VerificationReason.tooManyPages],
        "The PDF has more than 10 pages, so it isn't compared automatically.",
      );
      expect(
        sentences[VerificationReason.imageTooLarge],
        'The image is too large for the automatic comparison.',
      );
      expect(
        sentences[VerificationReason.noText],
        'No readable text was found in the original.',
      );
      expect(
        sentences[VerificationReason.notRun],
        "This entry hasn't been compared automatically yet.",
      );
      expect(
        sentences[VerificationReason.unknown],
        sentences[VerificationReason.notRun],
      );
      expect(sentences[null], sentences[VerificationReason.notRun]);
      expect(
        verificationDetail(
          en,
          check.unchecked(VerificationReason.tooManyPages),
          check.pdf,
        ),
        "The PDF has more than 10 pages, so it isn't compared automatically.",
      );
    });

    testWidgets('the summary in the entry, and the explanation', (
      tester,
    ) async {
      final mock = fastMock();
      final lab = await mock.getEntry(labReportId);
      await openEntryInEnglish(tester, mock, labReportId);

      expect(
        find.text('5 of 6 values found in the original (83%)'),
        findsOneWidget,
      );
      expect(
        find.text("Compared with the PDF's text layer · 1 value changed"),
        findsOneWidget,
      );
      expect(find.byTooltip('What does the comparison mean?'), findsOneWidget);
      expectNoGerman(tester, content: contentOf(lab));

      await tester.tap(find.byTooltip('What does the comparison mean?'));
      await tester.pumpAndSettle();
      expect(find.text('How Lifelog compares the values'), findsOneWidget);
      expect(
        find.text(
          'Lifelog reads the original a second time, separately from the '
          'analysis: the text layer of a PDF, text recognition for photos '
          'and scans, and typed text as it is. Then it looks for the '
          'document date, the issuer and each detail found in it.',
        ),
        findsOneWidget,
      );
      expect(find.text('No mark: found in original'), findsOneWidget);
      expect(
        find.text('The value is in the original just like this.'),
        findsOneWidget,
      );
      expect(
        find.text(
          "The value couldn't be found in the original. That doesn't mean "
          'it is wrong, for example with a blurry photo or a unit read '
          'differently. Compare it with the original and change it if '
          'needed.',
        ),
        findsOneWidget,
      );
      expect(
        find.text(
          'After a change, Lifelog looks for the new value in the original. '
          'Type and date added are not compared.',
        ),
        findsOneWidget,
      );
      expect(
        find.text(
          'The comparison says nothing about whether a value is medically fine.',
        ),
        findsOneWidget,
      );
      final checkedAt = formatDateTime(lab.verification.checkedAt!, english);
      expect(
        find.text('Program: ${lab.verification.engine} · Compared: $checkedAt'),
        findsOneWidget,
      );
      expectNoGerman(tester, content: contentOf(lab));
    });

    testWidgets('values only two AI models read the same', (tester) async {
      expect(
        en.verificationModelCount(1),
        '1 more value read the same by two AI models',
      );
      final mock = fastMock();
      final photo = await mock.getEntry(photoLabId);
      await openEntryInEnglish(tester, mock, photoLabId);

      expect(find.text('4 of 6 values found in the original'), findsOneWidget);
      expect(
        find.text('2 more values read the same by two AI models'),
        findsOneWidget,
      );
      expectNoGerman(tester, content: contentOf(photo));

      await tester.tap(find.byTooltip('What does the comparison mean?'));
      await tester.pumpAndSettle();
      expect(find.text('Grey: read the same by two AI models'), findsOneWidget);
      expect(
        find.text(
          "Text recognition didn't find the value in the original, but two "
          'different AI models read exactly this value. That supports the '
          "value, but it isn't a match in the original.",
        ),
        findsOneWidget,
      );
      expectNoGerman(tester, content: contentOf(photo));
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.text('0,9 mg/dl'),
        200,
        scrollable: find
            .descendant(
              of: find.byType(EntryScreen),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      expect(find.text('Read the same by two AI models'), findsWidgets);
      expectNoGerman(tester, content: contentOf(photo));
    });

    testWidgets('photo, typed text and mixed PDF', (tester) async {
      final mock = fastMock();
      Future<void> open(String id) async {
        unawaited(
          tester
              .state<TimelineScreenState>(find.byType(TimelineScreen))
              .openEntry(id),
        );
        await tester.pumpAndSettle();
        expectNoGerman(tester, content: contentOf(await mock.getEntry(id)));
      }

      await openTimelineInEnglish(tester, mock);
      await open(doctorLetterId);
      expect(
        find.text('Compared using text recognition in the photo'),
        findsOneWidget,
      );
      await tester.pageBack();
      await tester.pumpAndSettle();

      await open(noteId);
      expect(
        find.text('4 of 5 values found in the original (80%)'),
        findsOneWidget,
      );
      expect(find.text('Compared with the typed text'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();

      await open(prescriptionId);
      expect(
        find.text(
          'Compared with text layer and text recognition in the PDF · '
          '1 value changed',
        ),
        findsOneWidget,
      );
    });

    testWidgets('every reason for a review', (tester) async {
      final mock = ReasonsMock(photoLabId, const [
        ReviewReason(ReviewReasonKind.readDifferently, field: 'facts.f1'),
        ReviewReason(ReviewReasonKind.moreValues),
        ReviewReason(ReviewReasonKind.noSecondReading),
        ReviewReason(ReviewReasonKind.olderCheck),
        ReviewReason(ReviewReasonKind.nothingRecognized),
        ReviewReason(ReviewReasonKind.unknown),
        ReviewReason(ReviewReasonKind.notChecked),
      ]);
      final photo = await mock.getEntry(photoLabId);
      await openEntryInEnglish(tester, mock, photoLabId);
      for (final text in [
        'A second AI model read more values. Please compare with the '
            'original to see if something is missing.',
        'For photos and scans, please compare the values with the original '
            'yourself.',
        'This entry was compared using older rules. Please compare the '
            'values with the original.',
        'No details were found. Please compare with the original.',
        'Please compare the values with the original.',
        'Please compare the values with the original yourself.',
      ]) {
        expect(find.text(text), findsOneWidget, reason: text);
      }
      expectNoGerman(tester, content: contentOf(photo));

      await tester.tap(find.byTooltip('What does the comparison mean?'));
      await tester.pumpAndSettle();
      expect(
        find.text('Please check: not read the same by two AI models'),
        findsWidgets,
      );
      expect(
        find.text(
          'The value was found in the original, but a second AI model read '
          "it differently or didn't read it. Compare it with the original "
          'and change it if needed.',
        ),
        findsOneWidget,
      );
      expectNoGerman(tester, content: contentOf(photo));
    });

    testWidgets('not checked: neutral, with the reason', (tester) async {
      final mock = fastMock();
      await openTimelineInEnglish(tester, mock);
      for (final (id, reason) in [
        (xRayId, "The automatic comparison isn't set up on this server."),
        (otherId, 'No readable text was found in the original.'),
        (oldLabId, "This entry hasn't been compared automatically yet."),
      ]) {
        unawaited(
          tester
              .state<TimelineScreenState>(find.byType(TimelineScreen))
              .openEntry(id),
        );
        await tester.pumpAndSettle();
        expect(
          find.text('Not compared with the original'),
          findsOneWidget,
          reason: id,
        );
        expect(find.text(reason), findsOneWidget);
        expectNoGerman(tester, content: contentOf(await mock.getEntry(id)));
        await tester.pageBack();
        await tester.pumpAndSettle();
      }
    });

    testWidgets('screen readers hear „Show in original“', (tester) async {
      final semantics = tester.ensureSemantics();
      await openEntryInEnglish(tester, fastMock(), labReportId);

      expect(
        tester.getSemantics(find.text('14,2 g/dl')),
        isSemantics(hint: 'Show in original', hasTapAction: true),
      );
      semantics.dispose();
    });
  });

  group('correction dialogs', () {
    Finder inDialog(Finder finder) =>
        find.descendant(of: find.byType(AlertDialog), matching: finder);

    Future<void> openOther(WidgetTester tester) async {
      await tester.pageBack();
      await tester.pumpAndSettle();
      unawaited(
        tester
            .state<TimelineScreenState>(find.byType(TimelineScreen))
            .openEntry(otherId),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('type: title, the detected type, „Cancel“ and „Save“', (
      tester,
    ) async {
      final mock = fastMock();
      await mock.correct(labReportId, const EntryPatch(type: 'doctor_letter'));
      final lab = await mock.getEntry(labReportId);
      await openEntryInEnglish(tester, mock, labReportId);

      await tester.tap(find.byTooltip('Change type'));
      await tester.pumpAndSettle();
      expect(inDialog(find.text('Change type')), findsOneWidget);
      expect(inDialog(find.text('Type')), findsOneWidget);
      expect(inDialog(find.text('Cancel')), findsOneWidget);
      expect(inDialog(find.text('Save')), findsOneWidget);
      expectNoGerman(tester, content: contentOf(lab));

      await tester.tap(find.byType(DropdownButtonFormField<String>));
      await tester.pumpAndSettle();
      expect(find.text('Lab report (detected)'), findsWidgets);
      expectNoGerman(tester, content: contentOf(lab));
    });

    testWidgets('document date: the choices and the date picker', (
      tester,
    ) async {
      final mock = fastMock();
      await mock.correct(
        labReportId,
        EntryPatch(documentDate: Value(PlainDate(2026, 10, 15))),
      );
      await mock.correct(
        otherId,
        EntryPatch(documentDate: Value(PlainDate(2026, 10, 1))),
      );
      final lab = await mock.getEntry(labReportId);
      await openEntryInEnglish(tester, mock, labReportId);

      await tester.tap(find.byTooltip('Change document date'));
      await tester.pumpAndSettle();
      expect(find.text('Choose date'), findsOneWidget);
      expect(find.text('Remove date'), findsOneWidget);
      expect(find.text('Restore detected date: Oct 14, 2026'), findsOneWidget);
      expectNoGerman(tester, content: contentOf(lab));

      await tester.tap(find.text('Choose date'));
      await tester.pumpAndSettle();
      expect(find.text('Choose document date'), findsOneWidget);
      expectNoGerman(tester, content: contentOf(lab));
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      await openOther(tester);
      await tester.tap(find.byTooltip('Change document date'));
      await tester.pumpAndSettle();
      expect(find.text('Restore detected date: no date'), findsOneWidget);
    });

    testWidgets('issuer: label, help, clear button and the detected value', (
      tester,
    ) async {
      final mock = fastMock();
      await mock.correct(
        labReportId,
        const EntryPatch(issuer: Value('Labor Beispiel')),
      );
      await mock.correct(
        otherId,
        const EntryPatch(issuer: Value('Praxis Beispiel')),
      );
      final lab = await mock.getEntry(labReportId);
      await openEntryInEnglish(tester, mock, labReportId);

      await tester.tap(find.byTooltip('Change issuer'));
      await tester.pumpAndSettle();
      expect(inDialog(find.text('Change issuer')), findsOneWidget);
      expect(inDialog(find.text('Issued by')), findsOneWidget);
      expect(find.text('Leave empty to remove the issuer.'), findsOneWidget);
      expect(find.byTooltip('Clear issuer'), findsOneWidget);
      expect(
        find.text('Use detected value: Labor Muster GmbH, Salzburg'),
        findsOneWidget,
      );
      expectNoGerman(tester, content: contentOf(lab));
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      await openOther(tester);
      await tester.tap(find.byTooltip('Change issuer'));
      await tester.pumpAndSettle();
      expect(find.text('Use detected value: empty'), findsOneWidget);
    });

    testWidgets('a detail: value, unit, help, clear buttons, and an empty '
        'value', (tester) async {
      final mock = fastMock();
      await mock.correct(
        labReportId,
        const EntryPatch(facts: [FactPatch('f2', unit: Value('g/l'))]),
      );
      final lab = await mock.getEntry(labReportId);
      await openEntryInEnglish(tester, mock, labReportId);

      await tester.tap(find.byTooltip('Change Leukozyten'));
      await tester.pumpAndSettle();
      expect(inDialog(find.text('Change Leukozyten')), findsOneWidget);
      expect(inDialog(find.text('Value')), findsOneWidget);
      expect(inDialog(find.text('Unit')), findsOneWidget);
      expect(
        find.text('Exactly as on the document, e.g. “<0.5”.'),
        findsOneWidget,
      );
      expect(find.text('Leave empty if there is no unit.'), findsOneWidget);
      expect(find.byTooltip('Clear value'), findsOneWidget);
      expect(find.byTooltip('Clear unit'), findsOneWidget);
      expect(find.text('Use detected value: 6,3'), findsOneWidget);
      expect(find.text('Use detected value: G/l'), findsOneWidget);
      expectNoGerman(tester, content: contentOf(lab));

      await tester.tap(find.byTooltip('Clear value'));
      await tester.pumpAndSettle();
      await saveDialog(tester);
      expect(find.text("The value can't be empty."), findsOneWidget);
      expectNoGerman(tester, content: contentOf(lab));
    });
  });
}

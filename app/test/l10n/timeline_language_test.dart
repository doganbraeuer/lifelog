// The timeline in English: the English texts are there and no German is
// left. German stays as before (timeline_screen_test, timeline_axis_test,
// background_timeline_test, entry_screen_test). Issuers and other document
// content stay as they are.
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
import 'package:lifelog/screens/timeline_screen.dart';
import 'package:lifelog/screens/verification_view.dart';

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
/// and the entry that have none.
final _german = RegExp(
  '[äöüßÄÖÜ„]|'
  r'\b(alle|angaben|bild|bitte|datum|dokument|dokumente|dokumentdatum|'
  r'eintrag|einheit|erkannt|erkannte|erneut|fertig|gefunden|gespeichert|'
  r'hochladen|importdatum|importiert|keine|korrigiert|korrigieren|lade|'
  r'lesen|nach|neueste|nicht|nichts|noch|ohne|originaldatei|quelle|'
  r'sekunden|sortieren|typ|uhr|unbekannt|verarbeitet|versuchen|verworfen|'
  r'volltext|von|werden|wert|wird|zeitleiste|zuerst)\b',
  caseSensitive: false,
);

/// Nothing on the screen is German except [content] and what is inside a
/// widget of type [except].
void expectNoGerman(
  WidgetTester tester, {
  List<String> content = _issuers,
  Type? except,
}) {
  Iterable<T> outside<T extends Widget>() {
    final inside = except == null
        ? const <Element>{}
        : find
              .descendant(of: find.byType(except), matching: find.byType(T))
              .evaluate()
              .toSet();
    return [
      for (final element in find.byType(T).evaluate())
        if (!inside.contains(element)) element.widget as T,
    ];
  }

  final texts = [
    for (final text in outside<RichText>()) text.text.toPlainText(),
    for (final tip in outside<Tooltip>()) tip.message ?? '',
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
];

/// The pencil's dialog is saved (its texts follow in step C).
Future<void> saveDialog(WidgetTester tester) async {
  await tester.tap(
    find.descendant(
      of: find.byType(AlertDialog),
      matching: find.byType(FilledButton),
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

  // The summary of the second reading at the top follows in step C.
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
      expect(find.text('Please check: not found in original'), findsWidgets);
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
      expectNoGerman(
        tester,
        content: contentOf(lab),
        except: VerificationSummary,
      );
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
      expectNoGerman(
        tester,
        content: contentOf(lab),
        except: VerificationSummary,
      );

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
      expectNoGerman(
        tester,
        content: contentOf(other),
        except: VerificationSummary,
      );
    });

    testWidgets('a corrected value that is not in the original', (
      tester,
    ) async {
      final mock = fastMock();
      final prescription = await mock.getEntry(prescriptionId);
      await openEntryInEnglish(tester, mock, prescriptionId);

      expect(
        find.text('Value changed (detected: 2) · not found in original'),
        findsOneWidget,
      );
      expectNoGerman(
        tester,
        content: contentOf(prescription),
        except: VerificationSummary,
      );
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
      expectNoGerman(
        tester,
        content: contentOf(lab),
        except: VerificationSummary,
      );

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
      expectNoGerman(
        tester,
        content: contentOf(lab),
        except: VerificationSummary,
      );

      await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
      await tester.pumpAndSettle();
      expect(find.text('Entry deleted.'), findsOneWidget);
      expectNoGerman(tester);
    });

    testWidgets('an entry that asks for a review: „Checked“', (tester) async {
      final mock = fastMock();
      final letter = await mock.getEntry(doctorLetterId);
      await openEntryInEnglish(tester, mock, doctorLetterId);

      expectNoGerman(
        tester,
        content: contentOf(letter),
        except: VerificationSummary,
      );
      await tester.tap(find.text('Checked'));
      await tester.pumpAndSettle();
      expect(find.text('Marked as checked.'), findsOneWidget);
    });

    testWidgets('a series from „Check all“: position, „Skip“ and „Checked“', (
      tester,
    ) async {
      final mock = fastMock();
      final toCheck = (await mock.listEntries(module: 'health'))
          .where((e) => e.needsOpenReview)
          .length;
      await openTimelineInEnglish(tester, mock);

      await tester.tap(find.text('Check all ($toCheck)'));
      await tester.pumpAndSettle();
      expect(find.text('1 of $toCheck'), findsOneWidget);
      expect(find.text('Skip'), findsOneWidget);
      expect(find.text('Checked'), findsOneWidget);

      await tester.tap(find.text('Skip'));
      await tester.pumpAndSettle();
      expect(find.text('2 of $toCheck'), findsOneWidget);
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
      expectNoGerman(
        tester,
        content: [...contentOf(entry), note],
        except: VerificationSummary,
      );
    });
  });
}

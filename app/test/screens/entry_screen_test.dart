import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifelog/api/api_client.dart';
import 'package:lifelog/api/mock_api_client.dart';
import 'package:lifelog/model/entry.dart';
import 'package:lifelog/model/plain_date.dart';
import 'package:lifelog/model/entry_patch.dart';
import 'package:lifelog/screens/original_file_screen.dart';

import '../helpers.dart';

const labIssuer = 'Labor Muster GmbH, Salzburg';
const doctorIssuer = 'Dr. Erika Beispiel, Allgemeinmedizin';

/// The lab report of October as the backend returns it when no value was read
/// for its hemoglobin: the fact has the value "" and is not found; once the
/// user entered one, its correction says that "" was recognized.
class _ValueNotReadMock extends MockApiClient {
  _ValueNotReadMock()
    : super(
        delay: Duration.zero,
        uploadDelay: Duration.zero,
        clock: () => mockNow,
      ) {
    useToken(signInForTest('admin'));
  }

  @override
  Future<Entry> getEntry(String id) async =>
      _withoutValue(await super.getEntry(id));

  @override
  Future<Entry> correct(String id, EntryPatch patch) async =>
      _withoutValue(await super.correct(id, patch));

  Entry _withoutValue(Entry entry) {
    final index = entry.facts.indexWhere((f) => f.name == 'Hämoglobin');
    if (entry.issuer != labIssuer || index < 0) return entry;
    final id = entry.facts[index].id;
    final corrected = entry.correctionFor('facts.$id.value') != null;
    return Entry(
      id: entry.id,
      module: entry.module,
      type: entry.type,
      documentDate: entry.documentDate,
      documentDateSource: entry.documentDateSource,
      importedAt: entry.importedAt,
      issuer: entry.issuer,
      status: entry.status,
      statusKnown: entry.statusKnown,
      needsReview: entry.needsReview,
      reviewReasons: entry.reviewReasons,
      fileName: entry.fileName,
      fullText: entry.fullText,
      facts: [
        for (final f in entry.facts)
          f.id == id && !corrected
              ? Fact(id: f.id, name: f.name, value: '', unit: f.unit)
              : f,
      ],
      file: entry.file,
      corrections: [
        for (final c in entry.corrections)
          c.field == 'facts.$id.value'
              ? Correction(
                  field: c.field,
                  recognized: '',
                  corrected: c.corrected,
                  correctedAt: c.correctedAt,
                )
              : c,
      ],
      verification: entry.verification,
    );
  }
}

/// Starts the app and opens the entry with this issuer.
Future<void> openEntryNamed(
  WidgetTester tester,
  MockApiClient mock,
  String issuer,
) async {
  useLargeScreen(tester);
  await tester.pumpWidget(testApp(mock));
  await tester.pumpAndSettle();
  await openHealth(tester);
  await tester.tap(find.textContaining(issuer));
  await tester.pumpAndSettle();
}

Future<void> tapAndSettle(WidgetTester tester, Finder finder) async {
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Finder saveButton() => find.widgetWithText(FilledButton, 'Speichern');

Finder textField(String label) => find.widgetWithText(TextField, label);

void main() {
  testWidgets('shows details, correction hint and PDF file', (tester) async {
    await openEntryNamed(tester, fastMock(), labIssuer);

    expect(find.text('Laborbefund'), findsWidgets);
    expect(find.text('14.10.2026'), findsOneWidget);
    expect(find.text(labIssuer), findsOneWidget);
    expect(find.text('6,8 G/l'), findsOneWidget);
    expect(
      find.text('Wert korrigiert, erkannt: 6,3 · im Original gefunden'),
      findsOneWidget,
    );
    expect(findFileName('befund_oktober.pdf'), findsOneWidget);
    expect(find.text('180 KB · PDF'), findsOneWidget);
    expect(find.textContaining('nicht korrigiert werden'), findsOneWidget);
    // The import date has no pencil button.
    expect(find.byTooltip('Importiert korrigieren'), findsNothing);
  });

  testWidgets('a fact without a value: not detected, can be entered', (
    tester,
  ) async {
    await openEntryNamed(tester, _ValueNotReadMock(), labIssuer);

    // Not „ g/dl“, a unit without a value.
    expect(find.text('nicht erkannt'), findsOneWidget);

    await tapAndSettle(tester, find.byTooltip('Hämoglobin korrigieren'));
    await tester.enterText(textField('Wert'), '13,9');
    await tapAndSettle(tester, saveButton());

    expect(find.text('nicht erkannt'), findsNothing);
    expect(find.text('13,9 g/dl'), findsOneWidget);
    expect(
      find.textContaining('Wert korrigiert, erkannt: nichts'),
      findsOneWidget,
    );

    // There is no detected value to go back to.
    await tapAndSettle(tester, find.byTooltip('Hämoglobin korrigieren'));
    expect(find.textContaining('Erkannten Wert übernehmen'), findsNothing);
  });

  testWidgets('image as original file is shown', (tester) async {
    await openEntryNamed(tester, fastMock(), doctorIssuer);

    expect(find.byType(Image), findsOneWidget);
    expect(find.textContaining('· Bild'), findsOneWidget);
  });

  testWidgets('the preview: a tap opens the original, but a screen reader '
      'gets only the button below', (tester) async {
    final semantics = tester.ensureSemantics();
    await openEntryNamed(tester, fastMock(), doctorIssuer);

    // The file line does not become a second, tappable element.
    expect(
      tester.getSemantics(find.textContaining('· Bild')),
      isSemantics(hasTapAction: false, isImage: false, isButton: false),
    );
    expect(
      tester.getSemantics(find.text('Originaldatei öffnen')),
      isSemantics(
        label: 'Originaldatei öffnen',
        isButton: true,
        hasTapAction: true,
      ),
    );
    semantics.dispose();

    await tapAndSettle(tester, find.byType(Image));
    expect(find.byType(OriginalFileScreen), findsOneWidget);
  });

  group('facts', () {
    testWidgets('correct a value', (tester) async {
      final mock = fastMock();
      await openEntryNamed(tester, mock, labIssuer);

      await tapAndSettle(tester, find.byTooltip('Hämoglobin korrigieren'));
      await tester.enterText(textField('Wert'), '15,0');
      await tapAndSettle(tester, saveButton());

      expect(find.text('15,0 g/dl'), findsOneWidget);
      expect(
        find.text(
          'Wert korrigiert, erkannt: 14,2 · nicht im Original gefunden',
        ),
        findsOneWidget,
      );
      expect(find.text('Korrektur gespeichert.'), findsOneWidget);
      expect((await mock.getEntry(labReportId)).facts.first.value, '15,0');
    });

    testWidgets('resetting to the recognized value removes the hint', (
      tester,
    ) async {
      await openEntryNamed(tester, fastMock(), labIssuer);

      await tapAndSettle(tester, find.byTooltip('Leukozyten korrigieren'));
      await tapAndSettle(tester, find.text('Erkannten Wert übernehmen: 6,3'));
      await tapAndSettle(tester, saveButton());

      expect(find.text('6,3 G/l'), findsOneWidget);
      expect(find.textContaining('korrigiert, erkannt'), findsNothing);
    });

    testWidgets('remove the unit', (tester) async {
      await openEntryNamed(tester, fastMock(), labIssuer);

      await tapAndSettle(tester, find.byTooltip('CRP korrigieren'));
      await tapAndSettle(tester, find.byTooltip('Einheit leeren'));
      await tapAndSettle(tester, saveButton());

      expect(find.text('<0,5'), findsOneWidget);
      // The row says „CRP unter 0,5 mg/dl (Ref. <0,5)“: by the row rule the
      // reference bound „<0,5“ does not confirm the value.
      expect(
        find.text(
          'Einheit korrigiert, erkannt: mg/dl · nicht im Original gefunden',
        ),
        findsOneWidget,
      );
    });

    testWidgets('an empty value is not saved', (tester) async {
      await openEntryNamed(tester, fastMock(), labIssuer);

      await tapAndSettle(tester, find.byTooltip('CRP korrigieren'));
      await tapAndSettle(tester, find.byTooltip('Wert leeren'));
      await tapAndSettle(tester, saveButton());

      expect(find.text('Der Wert darf nicht leer sein.'), findsOneWidget);
      expect(saveButton(), findsOneWidget); // dialog stays open
    });

    testWidgets('no change, no save', (tester) async {
      await openEntryNamed(tester, fastMock(), labIssuer);

      await tapAndSettle(tester, find.byTooltip('CRP korrigieren'));
      await tapAndSettle(tester, saveButton());

      expect(find.text('Korrektur gespeichert.'), findsNothing);
    });
  });

  group('document date', () {
    testWidgets('remove and restore', (tester) async {
      await openEntryNamed(tester, fastMock(), labIssuer);

      await tapAndSettle(tester, find.byTooltip('Dokumentdatum korrigieren'));
      await tapAndSettle(tester, find.text('Datum entfernen'));

      expect(find.text('nicht erkannt'), findsOneWidget);
      expect(find.text('korrigiert, erkannt: 14.10.2026'), findsOneWidget);

      await tapAndSettle(tester, find.byTooltip('Dokumentdatum korrigieren'));
      await tapAndSettle(tester, find.textContaining('Erkanntes Datum'));

      expect(find.text('14.10.2026'), findsOneWidget);
      expect(find.textContaining('erkannt: 14.10.2026'), findsNothing);
    });

    testWidgets('new date via the date picker', (tester) async {
      final mock = fastMock();
      await openEntryNamed(tester, mock, labIssuer);

      await tapAndSettle(tester, find.byTooltip('Dokumentdatum korrigieren'));
      await tapAndSettle(tester, find.text('Datum wählen'));
      // The date picker is German and starts at the current date.
      expect(find.text('Abbrechen'), findsOneWidget);
      await tapAndSettle(tester, find.text('15'));
      await tapAndSettle(tester, find.text('OK'));

      expect(find.text('15.10.2026'), findsOneWidget);
      expect(
        find.text(
          'korrigiert, erkannt: 14.10.2026 · nicht im Original gefunden',
        ),
        findsOneWidget,
      );
      expect(
        (await mock.getEntry(labReportId)).documentDate,
        PlainDate(2026, 10, 15),
      );
    });

    testWidgets('wrongly recognized year 1026: picker starts today', (
      tester,
    ) async {
      // Starting point: the date lies outside 1900–2100.
      final mock = fastMock();
      await mock.correct(
        labReportId,
        EntryPatch(documentDate: Value(PlainDate(1026, 10, 14))),
      );
      await openEntryNamed(tester, mock, labIssuer);
      expect(find.text('14.10.1026'), findsOneWidget);

      await tapAndSettle(tester, find.byTooltip('Dokumentdatum korrigieren'));
      await tapAndSettle(tester, find.text('Datum wählen'));

      // No crash: the picker is open, in the current month.
      expect(tester.takeException(), isNull);
      expect(find.text('Abbrechen'), findsOneWidget);
      await tapAndSettle(tester, find.text('15'));
      await tapAndSettle(tester, find.text('OK'));

      final today = DateTime.now();
      final newDate = PlainDate(today.year, today.month, 15);
      expect(find.text(newDate.display), findsOneWidget);
      expect((await mock.getEntry(labReportId)).documentDate, newDate);
    });

    testWidgets('timeline shows the correction after going back', (
      tester,
    ) async {
      await openEntryNamed(tester, fastMock(), labIssuer);

      await tapAndSettle(tester, find.byTooltip('Dokumentdatum korrigieren'));
      await tapAndSettle(tester, find.text('Datum entfernen'));
      await tapBack(tester);

      expect(find.text('ohne Datum'), findsNWidgets(2));
    });
  });

  testWidgets('type via the dropdown', (tester) async {
    await openEntryNamed(tester, fastMock(), labIssuer);

    await tapAndSettle(tester, find.byTooltip('Typ korrigieren'));
    await tapAndSettle(tester, find.byType(DropdownButtonFormField<String>));
    await tapAndSettle(tester, find.text('Arztbrief').last);
    await tapAndSettle(tester, saveButton());

    expect(find.text('Arztbrief'), findsWidgets);
    expect(find.text('korrigiert, erkannt: Laborbefund'), findsOneWidget);
  });

  group('issuer', () {
    testWidgets('change', (tester) async {
      await openEntryNamed(tester, fastMock(), labIssuer);

      await tapAndSettle(tester, find.byTooltip('Quelle korrigieren'));
      await tester.enterText(textField('Quelle'), 'Labor Beispiel');
      await tapAndSettle(tester, saveButton());

      expect(find.text('Labor Beispiel'), findsOneWidget);
      expect(
        find.text(
          'korrigiert, erkannt: $labIssuer · nicht im Original gefunden',
        ),
        findsOneWidget,
      );
    });

    testWidgets('cancel changes nothing', (tester) async {
      await openEntryNamed(tester, fastMock(), labIssuer);

      await tapAndSettle(tester, find.byTooltip('Quelle korrigieren'));
      await tester.enterText(textField('Quelle'), 'Verworfen');
      await tapAndSettle(tester, find.text('Abbrechen'));

      expect(find.text(labIssuer), findsOneWidget);
      expect(find.text('Verworfen'), findsNothing);
    });

    testWidgets('an empty field removes the issuer', (tester) async {
      await openEntryNamed(tester, fastMock(), labIssuer);

      await tapAndSettle(tester, find.byTooltip('Quelle korrigieren'));
      await tapAndSettle(tester, find.byTooltip('Quelle leeren'));
      await tapAndSettle(tester, saveButton());

      expect(find.text('nicht erkannt'), findsOneWidget);
      expect(find.text('korrigiert, erkannt: $labIssuer'), findsOneWidget);
    });
  });

  testWidgets('error while saving: message, old state stays', (tester) async {
    final mock = fastMock();
    await openEntryNamed(tester, mock, labIssuer);

    await tapAndSettle(tester, find.byTooltip('Hämoglobin korrigieren'));
    await tester.enterText(textField('Wert'), '99');
    mock.simulateError = true;
    await tapAndSettle(tester, saveButton());

    expect(find.textContaining('etwas schiefgegangen'), findsOneWidget);
    expect(find.text('14,2 g/dl'), findsOneWidget);
  });

  group('by status (background uploads)', () {
    testWidgets('processing: file name, „Wird verarbeitet“, the original, '
        'no pencils; switches as soon as it is read', (tester) async {
      var now = mockNow;
      final mock = fastMock(
        clock: () => now,
        backgroundDelay: const Duration(seconds: 20),
      );
      await uploadInBackground(mock, 'neu.pdf');
      await openFromTimeline(tester, mock, 'neu.pdf');

      expect(find.byKey(const Key('processingCard')), findsOneWidget);
      expect(find.text('Wird verarbeitet'), findsOneWidget);
      expect(
        find.text(
          'Das Lesen dauert etwa 20 bis 60 Sekunden. Du kannst die App '
          'schließen.',
        ),
        findsOneWidget,
      );
      expect(find.text('Originaldatei öffnen'), findsOneWidget);
      expect(find.byTooltip('Typ korrigieren'), findsNothing);
      expect(find.text('Erkannte Angaben'), findsNothing);
      expect(find.byTooltip('Eintrag löschen'), findsOneWidget);
      expect(find.byKey(const Key('markReviewed')), findsNothing);

      // Read on the server; the next check after 5 s shows the values.
      now = now.add(const Duration(seconds: 30));
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('processingCard')), findsNothing);
      expect(find.text('Erkannte Angaben'), findsOneWidget);
      expect(find.byTooltip('Typ korrigieren'), findsOneWidget);
    });

    testWidgets('processing: can be deleted', (tester) async {
      final mock = fastMock(backgroundDelay: const Duration(hours: 1));
      final entry = await uploadInBackground(mock, 'weg.pdf');
      await openFromTimeline(tester, mock, 'weg.pdf');

      await tester.tap(find.byTooltip('Eintrag löschen'));
      await tester.pumpAndSettle();
      await confirmDelete(tester);

      expect(find.text('Eintrag gelöscht.'), findsOneWidget);
      expect(findFileName('weg.pdf'), findsNothing);
      final all = await mock.listEntries(
        module: 'health',
        status: ListStatus.all,
      );
      expect(all.map((e) => e.id), isNot(contains(entry.id)));
    });

    testWidgets('failed: the reason; „Erneut versuchen“ leads to processing', (
      tester,
    ) async {
      final mock = fastMock();
      final entry = await uploadInBackground(mock, 'modelerror.pdf');
      final failed = await mock.getEntry(entry.id);
      expect(failed.isFailed, isTrue);
      await openFromTimeline(tester, mock, 'modelerror.pdf');

      expect(find.byKey(const Key('failedCard')), findsOneWidget);
      expect(find.text(failed.error!.message), findsOneWidget);
      expect(find.text('Erkannte Angaben'), findsNothing);

      await tester.tap(find.widgetWithText(FilledButton, 'Erneut versuchen'));
      await tester.pump();
      await tester.pump();
      expect(find.text('Wird erneut verarbeitet.'), findsOneWidget);
      expect(find.byKey(const Key('processingCard')), findsOneWidget);
      // The overload is gone on the second attempt: read at the next check.
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      expect(find.text('Erkannte Angaben'), findsOneWidget);
    });

    testWidgets('failed: „Löschen“ with the same question', (tester) async {
      final mock = fastMock();
      await uploadInBackground(mock, 'unreadable.pdf');
      await openFromTimeline(tester, mock, 'unreadable.pdf');

      await tester.tap(find.widgetWithText(OutlinedButton, 'Löschen'));
      await tester.pumpAndSettle();
      expect(find.text('Eintrag löschen?'), findsOneWidget);
      await confirmDelete(tester);

      expect(find.text('Eintrag gelöscht.'), findsOneWidget);
      expect(findFileName('unreadable.pdf'), findsNothing);
    });

    testWidgets('ready and asks for a review: „Geprüft“ marks it', (
      tester,
    ) async {
      final mock = fastMock();
      final before = await mock.getEntry(doctorLetterId);
      expect(before.needsOpenReview, isTrue);
      await openEntryNamed(tester, mock, doctorIssuer);

      await tapAndSettle(tester, find.byKey(const Key('markReviewed')));

      expect(find.text('Als geprüft markiert.'), findsOneWidget);
      expect(find.byKey(const Key('markReviewed')), findsNothing);
      expect((await mock.getEntry(doctorLetterId)).reviewedAt, isNotNull);
    });

    testWidgets('ready without an open review: no „Geprüft“', (tester) async {
      await openEntryNamed(tester, fastMock(), labIssuer);
      expect(find.byKey(const Key('markReviewed')), findsNothing);
    });
  });
}

/// Opens the timeline of [mock] (spinners as still icons) and taps the row
/// with the file name [text].
Future<void> openFromTimeline(
  WidgetTester tester,
  MockApiClient mock,
  String text,
) async {
  turnOffAnimations(tester);
  useLargeScreen(tester);
  await tester.pumpWidget(testApp(mock));
  await tester.pumpAndSettle();
  await openHealth(tester);
  await tester.tap(findFileName(text));
  await tester.pumpAndSettle();
}

Future<Entry> uploadInBackground(MockApiClient mock, String name) =>
    mock.upload(testPdf(name).bytes, name, module: 'health', background: true);

/// Confirms the delete dialog.
Future<void> confirmDelete(WidgetTester tester) async {
  await tester.tap(find.widgetWithText(FilledButton, 'Löschen'));
  await tester.pumpAndSettle();
}

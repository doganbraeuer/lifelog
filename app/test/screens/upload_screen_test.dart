import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifelog/api/mock/mock_data.dart' show sampleCount;
import 'package:lifelog/api/api_client.dart';
import 'package:lifelog/api/api_exception.dart';
import 'package:lifelog/api/mock_api_client.dart';
import 'package:lifelog/model/entry.dart';
import 'package:lifelog/platform/file_chooser.dart';
import 'package:lifelog/screens/entry_screen.dart';
import 'package:lifelog/screens/upload_screen.dart';

import '../helpers.dart';

/// Starts the app and switches to the „Hochladen“ page.
Future<void> goToUpload(
  WidgetTester tester,
  MockApiClient mock,
  FakeFileChooser chooser, {
  MemoryQueueStorage? queueStorage,
}) async {
  useLargeScreen(tester);
  await tester.pumpWidget(
    testApp(mock, chooser: chooser, queueStorage: queueStorage),
  );
  await tester.pumpAndSettle();
  await openHealth(tester);
  await tester.tap(
    find.descendant(
      of: find.byType(NavigationBar),
      matching: find.text('Upload'),
    ),
  );
  await tester.pumpAndSettle();
}

Finder queueCard() => find.byKey(const Key('queueCard'));

/// Taps [label] after scrolling it into view.
Future<void> tapVisible(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

/// Ids of all entries of the mock, also those not read yet.
Future<Set<String>> allIds(MockApiClient mock) async => {
  for (final e in await mock.listEntries(
    module: 'health',
    status: ListStatus.all,
  ))
    e.id,
};

void main() {
  testWidgets('shows the cloud notice and the four choice buttons', (
    tester,
  ) async {
    await goToUpload(tester, fastMock(), FakeFileChooser());

    expect(
      find.text(
        'Dokumente und Sprachnotizen werden zur Auswertung an Google Gemini '
        'gesendet, Fotos und Scans zur Kontrolle auch an Claude von Anthropic '
        '(jeweils bezahlte Version). Mehr dazu in der Einwilligung unter '
        'Einstellungen.',
      ),
      findsOneWidget,
    );
    expect(find.text('Foto aufnehmen'), findsOneWidget);
    expect(find.text('Bilder auswählen'), findsOneWidget);
    expect(find.text('PDFs auswählen'), findsOneWidget);
    expect(find.text('Text eingeben'), findsOneWidget);
    // Nothing sent yet: no queue card.
    expect(queueCard(), findsNothing);
  });

  testWidgets('cancelling the choice changes nothing', (tester) async {
    await goToUpload(tester, fastMock(), FakeFileChooser());

    await tester.tap(find.text('Foto aufnehmen'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Bilder auswählen'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('PDFs auswählen'));
    await tester.pumpAndSettle();

    expect(find.text('Foto aufnehmen'), findsOneWidget);
    expect(find.textContaining('Hochladen ('), findsNothing);
  });

  group('selection list', () {
    testWidgets('several PDFs become a list; X removes one, the last X '
        'brings back the choice', (tester) async {
      final mock = fastMock();
      final chooser = FakeFileChooser()
        ..pdfs = [testPdf('a.pdf'), testPdf('b.pdf'), testPdf('c.pdf')];
      await goToUpload(tester, mock, chooser);

      await tester.tap(find.text('PDFs auswählen'));
      await tester.pumpAndSettle();
      expect(findFileName('a.pdf'), findsOneWidget);
      expect(findFileName('b.pdf'), findsOneWidget);
      expect(findFileName('c.pdf'), findsOneWidget);
      expect(find.byTooltip('Datei entfernen'), findsNWidgets(3));
      expect(uploadSelectionButton(3), findsOneWidget);

      await tester.tap(find.byTooltip('Datei entfernen').at(1));
      await tester.pumpAndSettle();
      expect(findFileName('b.pdf'), findsNothing);
      expect(uploadSelectionButton(2), findsOneWidget);

      await tester.tap(find.byTooltip('Datei entfernen').first);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Datei entfernen'));
      await tester.pumpAndSettle();
      expect(find.text('PDFs auswählen'), findsOneWidget);
      // Nothing went to the server.
      expect(await allIds(mock), hasLength(sampleCount));
    });

    testWidgets('the camera twice: two photos in the list', (tester) async {
      final chooser = FakeFileChooser()..photo = testWebp('foto1.webp');
      await goToUpload(tester, fastMock(), chooser);

      await tester.tap(find.text('Foto aufnehmen'));
      await tester.pumpAndSettle();
      chooser.photo = testWebp('foto2.webp');
      await tapVisible(tester, find.text('Weiteres Foto'));

      expect(findFileName('foto1.webp'), findsOneWidget);
      expect(findFileName('foto2.webp'), findsOneWidget);
      expect(uploadSelectionButton(2), findsOneWidget);
    });

    testWidgets('„Bilder hinzufügen“ and „PDFs hinzufügen“ add to the end of '
        'the list', (tester) async {
      final chooser = FakeFileChooser()..photo = testWebp('foto.webp');
      await goToUpload(tester, fastMock(), chooser);

      await tester.tap(find.text('Foto aufnehmen'));
      await tester.pumpAndSettle();
      chooser.images = [testWebp('bild1.webp'), testWebp('bild2.webp')];
      await tapVisible(tester, find.text('Bilder hinzufügen'));
      chooser.pdfs = [testPdf('brief.pdf')];
      await tapVisible(tester, find.text('PDFs hinzufügen'));

      final names = ['foto.webp', 'bild1.webp', 'bild2.webp', 'brief.pdf'];
      final tops = [
        for (final name in names) tester.getTopLeft(findFileName(name)).dy,
      ];
      expect(tops, orderedEquals([...tops]..sort()));
      expect(uploadSelectionButton(4), findsOneWidget);

      // Cancelling a picker keeps the list as it is.
      chooser.pdfs = [];
      await tapVisible(tester, find.text('PDFs hinzufügen'));
      expect(uploadSelectionButton(4), findsOneWidget);
    });

    testWidgets('„Bilder hinzufügen“: „Bilder werden vorbereitet …“ and '
        'every button locked until the gallery returns', (tester) async {
      final chooser = _SlowGallery()..pdfs = [testPdf('brief.pdf')];
      await goToUpload(tester, fastMock(), chooser);
      await tester.tap(find.text('PDFs auswählen'));
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Bilder hinzufügen'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Bilder hinzufügen'));
      await tester.pump();
      expect(find.text('Bilder werden vorbereitet …'), findsOneWidget);
      for (final label in [
        'Weiteres Foto',
        'Bilder hinzufügen',
        'PDFs hinzufügen',
        'Hochladen (1)',
        'Auswahl verwerfen',
      ]) {
        expect(_button(tester, label).onPressed, isNull, reason: label);
      }

      chooser.gallery.complete([testWebp('bild.webp')]);
      await tester.pumpAndSettle();
      expect(find.text('Bilder werden vorbereitet …'), findsNothing);
      expect(findFileName('brief.pdf'), findsOneWidget);
      expect(findFileName('bild.webp'), findsOneWidget);
      expect(_button(tester, 'Hochladen (2)').onPressed, isNotNull);
    });

    testWidgets('„Auswahl verwerfen“ empties the list without a question; '
        'nothing is sent', (tester) async {
      final mock = fastMock();
      final chooser = FakeFileChooser()
        ..pdfs = [SizedFile('riesig.pdf', maxFileSize + 1), testPdf('a.pdf')];
      await goToUpload(tester, mock, chooser);
      await tester.tap(find.text('PDFs auswählen'));
      await tester.pumpAndSettle();
      expect(find.textContaining('riesig.pdf ist größer'), findsOneWidget);

      await tapVisible(tester, find.text('Auswahl verwerfen'));

      expect(find.byType(AlertDialog), findsNothing);
      expect(findFileName('a.pdf'), findsNothing);
      expect(find.textContaining('Hochladen ('), findsNothing);
      // The message about the list goes with it.
      expect(find.textContaining('riesig.pdf ist größer'), findsNothing);
      expect(find.text('PDFs auswählen'), findsOneWidget);
      expect(queueCard(), findsNothing);
      expect(await allIds(mock), hasLength(sampleCount));
    });

    testWidgets('an image gets a small preview, a PDF the icon', (
      tester,
    ) async {
      final chooser = FakeFileChooser()
        ..images = [testWebp('befund.webp')]
        ..pdfs = [testPdf('brief.pdf')];
      await goToUpload(tester, fastMock(), chooser);

      await tester.tap(find.text('Bilder auswählen'));
      await tester.pumpAndSettle();
      final preview = tester.widget<Image>(find.byType(Image));
      // Decoded at thumbnail size, not at the photo's full size.
      final image = preview.image as ResizeImage;
      expect(image.imageProvider, isA<MemoryImage>());
      expect(image.width, isNotNull);
      // In the list; „PDFs hinzufügen“ below has the same icon.
      expect(
        find.descendant(
          of: find.byType(ListTile),
          matching: find.byIcon(Icons.picture_as_pdf_outlined),
        ),
        findsNothing,
      );
    });

    testWidgets('over 10 MB: not taken over, with a message; the rest is', (
      tester,
    ) async {
      final chooser = FakeFileChooser()
        ..pdfs = [SizedFile('riesig.pdf', maxFileSize + 1), testPdf('ok.pdf')];
      await goToUpload(tester, fastMock(), chooser);

      await tester.tap(find.text('PDFs auswählen'));
      await tester.pumpAndSettle();

      expect(
        find.text(
          'riesig.pdf ist größer als 10 MB und wurde nicht übernommen.',
        ),
        findsOneWidget,
      );
      expect(findFileName('ok.pdf'), findsOneWidget);
      expect(uploadSelectionButton(1), findsOneWidget);
    });

    testWidgets('several over 10 MB: one message with all names', (
      tester,
    ) async {
      final chooser = FakeFileChooser()
        ..pdfs = [
          SizedFile('a.pdf', maxFileSize + 1),
          SizedFile('b.pdf', 20 * 1024 * 1024),
        ];
      await goToUpload(tester, fastMock(), chooser);

      await tester.tap(find.text('PDFs auswählen'));
      await tester.pumpAndSettle();

      expect(
        find.text(
          '2 Dateien sind größer als 10 MB und wurden nicht übernommen: '
          'a.pdf, b.pdf.',
        ),
        findsOneWidget,
      );
      expect(find.text('PDFs auswählen'), findsOneWidget);
    });

    testWidgets('from 50 files: how long it takes, no lock', (tester) async {
      final chooser = FakeFileChooser()
        ..pdfs = [for (var i = 0; i < 49; i++) testPdf('d$i.pdf')];
      await goToUpload(tester, fastMock(), chooser);

      await tester.tap(find.text('PDFs auswählen'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Das Lesen dauert'), findsNothing);

      chooser.photo = testWebp('foto.webp');
      await tapVisible(tester, find.text('Weiteres Foto'));
      expect(
        find.text(
          '50 Dateien: Das Lesen dauert etwa 17 bis 50 Minuten. Zum Senden '
          'muss die App offen bleiben, das Lesen läuft auf dem Server weiter.',
        ),
        findsOneWidget,
      );
      final button = tester.widget<FilledButton>(
        find.ancestor(
          of: find.text('Hochladen (50)'),
          matching: find.byWidgetPredicate((w) => w is FilledButton),
        ),
      );
      expect(button.onPressed, isNotNull);
    });

    testWidgets('a photo after a restart (Android) is in the list', (
      tester,
    ) async {
      final chooser = FakeFileChooser()..lost = testPdf('verloren.pdf');
      await goToUpload(tester, fastMock(), chooser);

      expect(findFileName('verloren.pdf'), findsOneWidget);
      expect(uploadSelectionButton(1), findsOneWidget);
    });
  });

  group('queue card', () {
    testWidgets('„Hochladen (3)“: „1 von 3 gesendet“, then the result; '
        'no review view', (tester) async {
      final mock = MockApiClient(
        delay: const Duration(milliseconds: 500),
        backgroundDelay: const Duration(hours: 1),
      );
      // The timeline (alive on its page) shows the entries as processing;
      // a still hourglass instead of a spinner lets the test settle.
      turnOffAnimations(tester);
      final chooser = FakeFileChooser()
        ..pdfs = [testPdf('a.pdf'), testPdf('b.pdf'), testPdf('c.pdf')];
      await goToUpload(tester, mock, chooser);
      await tester.tap(find.text('PDFs auswählen'));
      await tester.pumpAndSettle();

      await tester.ensureVisible(uploadSelectionButton(3));
      await tester.pumpAndSettle();
      await tester.tap(uploadSelectionButton(3));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('0 von 3 gesendet'), findsOneWidget);
      // A screen reader reads the line, not the bare number of the bar.
      final semantics = tester.ensureSemantics();
      final values = <String>[];
      void collect(SemanticsNode node) {
        values.add(node.value);
        node.visitChildren((child) {
          collect(child);
          return true;
        });
      }

      collect(tester.getSemantics(queueCard()));
      expect(values, everyElement(isEmpty));
      expect(find.bySemanticsLabel('0 von 3 gesendet'), findsOneWidget);
      semantics.dispose();

      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('1 von 3 gesendet'), findsOneWidget);
      // The selection is gone, the choice buttons are back.
      expect(findFileName('a.pdf'), findsNothing);
      expect(find.text('PDFs auswählen'), findsOneWidget);
      final bar = tester.widget<LinearProgressIndicator>(
        find.byType(LinearProgressIndicator),
      );
      expect(bar.value, closeTo(1 / 3, 0.001));

      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
      expect(
        find.text(
          '3 Dateien gesendet. Sie werden jetzt im Hintergrund gelesen. Den '
          'Stand siehst du in der Zeitleiste.',
        ),
        findsOneWidget,
      );
      expect(find.text('Zur Zeitleiste'), findsOneWidget);
      expect(find.byType(EntryScreen), findsNothing);

      // On the server: three entries, still being read.
      // The mock waits 500 ms for real here, outside the test's fake clock.
      final all = (await tester.runAsync(
        () => mock.listEntries(module: 'health', status: ListStatus.all),
      ))!;
      expect(all.where((e) => e.isProcessing), hasLength(3));
    });

    testWidgets('one file: the text in the singular', (tester) async {
      final chooser = FakeFileChooser()..pdfs = [testPdf('a.pdf')];
      await goToUpload(tester, fastMock(), chooser);
      await uploadPdfs(tester, 1);

      expect(
        find.text(
          '1 Datei gesendet. Sie wird jetzt im Hintergrund gelesen. Den Stand '
          'siehst du in der Zeitleiste.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('done: no empty strip below „Zur Zeitleiste“', (tester) async {
      final chooser = FakeFileChooser()..pdfs = [testPdf('a.pdf')];
      await goToUpload(tester, fastMock(), chooser);
      await uploadPdfs(tester, 1);

      final button = find.ancestor(
        of: find.text('Zur Zeitleiste'),
        matching: find.byType(TextButton),
      );
      final gap =
          tester.getBottomLeft(queueCard()).dy -
          tester.getBottomLeft(button).dy;
      // 4 inside the card plus the card's own margin of 4 (was 16 + 4).
      expect(gap, lessThanOrEqualTo(8));
    });

    testWidgets('a WebP image is sent as image/webp', (tester) async {
      final mock = fastMock();
      final chooser = FakeFileChooser()..images = [testWebp('befund.webp')];
      await goToUpload(tester, mock, chooser);
      final before = await allIds(mock);

      await tester.tap(find.text('Bilder auswählen'));
      await tester.pumpAndSettle();
      await tapVisible(tester, uploadSelectionButton(1));

      final added = (await allIds(mock)).difference(before).single;
      expect((await mock.getEntry(added)).file.mimeType, 'image/webp');
    });

    testWidgets('a file the server refuses: „1 nicht möglich“ with the '
        'reason; the others are sent', (tester) async {
      final chooser = FakeFileChooser()
        ..pdfs = [
          ChosenFile(bytes: Uint8List.fromList([1, 2, 3]), name: 'kaputt.pdf'),
          testPdf('gut.pdf'),
        ];
      await goToUpload(tester, fastMock(), chooser);
      await uploadPdfs(tester, 2);

      expect(find.textContaining('1 Datei gesendet.'), findsOneWidget);
      expect(find.text('1 nicht möglich'), findsOneWidget);
      expect(
        find.textContaining('nicht möglich: kaputt.pdf – '),
        findsOneWidget,
      );
    });

    testWidgets('a damaged list of waiting files: a line with their number, '
        'gone with the next upload', (tester) async {
      final storage = MemoryQueueStorage()..index = '{not json';
      await storage.writeFile('1_0', testPdf('a.pdf').bytes);
      await storage.writeFile('2_0', testPdf('b.pdf').bytes);
      final chooser = FakeFileChooser()..pdfs = [testPdf('a.pdf')];
      await goToUpload(tester, fastMock(), chooser, queueStorage: storage);

      final line = find.text(
        'Die Liste der wartenden Dateien war beschädigt. 2 Dateien wurden '
        'nicht gesendet. Bitte noch einmal auswählen.',
      );
      expect(line, findsOneWidget);
      expect(find.ancestor(of: line, matching: queueCard()), findsOneWidget);
      expect(find.textContaining('nicht möglich'), findsNothing);
      expect(find.textContaining('schon vorhanden'), findsNothing);
      // The line ends the card, with the usual space below it.
      expect(
        tester.getBottomLeft(queueCard()).dy - tester.getBottomLeft(line).dy,
        greaterThanOrEqualTo(16),
      );

      await uploadPdfs(tester, 1);
      expect(line, findsNothing);
      expect(find.textContaining('1 Datei gesendet.'), findsOneWidget);
    });

    group('duplicates (D)', () {
      Future<void> sendAgain(
        WidgetTester tester,
        MockApiClient mock,
        ChosenFile file,
      ) async {
        final chooser = FakeFileChooser()..pdfs = [file];
        await goToUpload(tester, mock, chooser);
        await uploadPdfs(tester, 1);
        expect(find.text('Keine neue Datei gesendet.'), findsOneWidget);
        expect(find.text('1 schon vorhanden'), findsOneWidget);
      }

      testWidgets('ready: „schon hochgeladen“ and the jump to the entry', (
        tester,
      ) async {
        final mock = fastMock();
        final file = testPdf('doppelt.pdf');
        final existing = await mock.upload(
          file.bytes,
          file.name,
          module: 'health',
        );
        await sendAgain(tester, mock, file);

        expect(find.text('doppelt.pdf: schon hochgeladen'), findsOneWidget);
        await tester.tap(find.text('Vorhandenen Eintrag öffnen'));
        await tester.pumpAndSettle();
        expect(find.byType(EntryScreen), findsOneWidget);
        expect(find.textContaining(existing.file.fileName), findsWidgets);
      });

      testWidgets('processing: „wird noch verarbeitet“', (tester) async {
        final mock = fastMock(backgroundDelay: const Duration(hours: 1));
        turnOffAnimations(tester);
        final file = testPdf('laeuft.pdf');
        await mock.upload(
          file.bytes,
          file.name,
          module: 'health',
          background: true,
        );
        await sendAgain(tester, mock, file);

        expect(
          find.text('laeuft.pdf: schon hochgeladen, wird noch verarbeitet'),
          findsOneWidget,
        );
        expect(find.text('Vorhandenen Eintrag öffnen'), findsNothing);
      });

      testWidgets('failed: „fehlgeschlagen – in der Zeitleiste erneut '
          'versuchen“', (tester) async {
        final mock = fastMock();
        final file = testPdf('unreadable.pdf');
        await mock.upload(
          file.bytes,
          file.name,
          module: 'health',
          background: true,
        );
        await sendAgain(tester, mock, file);

        expect(
          find.text(
            'unreadable.pdf: schon hochgeladen, fehlgeschlagen – in der '
            'Zeitleiste erneut versuchen',
          ),
          findsOneWidget,
        );
      });
    });

    testWidgets('phone size: the card with long lines does not overflow', (
      tester,
    ) async {
      final mock = fastMock();
      final duplicate = testPdf(
        'Arztbrief_Kardiologie_Nachsorge_mit_sehr_langem_Namen_2026.pdf',
      );
      await mock.upload(duplicate.bytes, duplicate.name, module: 'health');
      final chooser = FakeFileChooser()
        ..pdfs = [
          duplicate,
          ChosenFile(
            bytes: Uint8List.fromList([1, 2, 3]),
            name: 'Laborbefund_Blutbild_gross_ohne_Inhalt_und_langem_Namen.pdf',
          ),
          for (var i = 0; i < 50; i++) testPdf('Befund_Nummer_$i.pdf'),
        ];
      await tester.pumpWidget(testApp(mock, chooser: chooser));
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await tester.pumpAndSettle();
      await openHealth(tester);
      await tester.tap(
        find.descendant(
          of: find.byType(NavigationBar),
          matching: find.text('Upload'),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('PDFs auswählen'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Das Lesen dauert'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tapVisible(tester, uploadSelectionButton(52));
      expect(find.textContaining('50 Dateien gesendet.'), findsOneWidget);
      expect(find.text('1 schon vorhanden'), findsOneWidget);
      expect(find.text('1 nicht möglich'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('fallback A: backend without background uploads', () {
    testWidgets('one file: the entry opens with Speichern and Verwerfen, '
        'no delete icon', (tester) async {
      final chooser = FakeFileChooser()..pdfs = [testPdf('befund.pdf')];
      await goToUpload(tester, LegacyMock(), chooser);
      await uploadPdfs(tester, 1);

      expect(find.byType(EntryScreen), findsOneWidget);
      expect(find.text('Erkannte Angaben'), findsOneWidget);
      expect(find.byKey(const Key('reviewSave')), findsOneWidget);
      expect(find.byKey(const Key('reviewDiscard')), findsOneWidget);
      expect(find.textContaining('speichern oder verwerfen'), findsOneWidget);
      expect(find.byTooltip('Eintrag löschen'), findsNothing);
    });

    testWidgets('Speichern keeps the entry and goes to the timeline', (
      tester,
    ) async {
      final mock = LegacyMock();
      final chooser = FakeFileChooser()..pdfs = [testPdf('befund.pdf')];
      await goToUpload(tester, mock, chooser);
      await uploadPdfs(tester, 1);

      await tester.tap(find.byKey(const Key('reviewSave')));
      await tester.pumpAndSettle();

      expect(find.text('Gespeichert.'), findsOneWidget);
      expect(find.byKey(const Key('reviewSave')), findsNothing);
      expect(find.text('Mock-Praxis Beispiel'), findsOneWidget);
      expect(
        await mock.listEntries(module: 'health'),
        hasLength(sampleCount + 1),
      );

      // Opened from the timeline: no review bar.
      await tester.tap(find.text('Mock-Praxis Beispiel'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('reviewSave')), findsNothing);
      expect(find.byTooltip('Eintrag löschen'), findsOneWidget);
    });

    testWidgets('Verwerfen deletes the entry at once', (tester) async {
      final mock = LegacyMock();
      final chooser = FakeFileChooser()..pdfs = [testPdf('befund.pdf')];
      await goToUpload(tester, mock, chooser);
      await uploadPdfs(tester, 1);

      await tester.tap(find.byKey(const Key('reviewDiscard')));
      await tester.pumpAndSettle();

      expect(find.text('Verworfen.'), findsOneWidget);
      expect(find.text('Mock-Praxis Beispiel'), findsNothing);
      expect(await mock.listEntries(module: 'health'), hasLength(sampleCount));
    });

    testWidgets('several files: no review view, a hint to check them', (
      tester,
    ) async {
      final chooser = FakeFileChooser()
        ..pdfs = [testPdf('a.pdf'), testPdf('b.pdf')];
      await goToUpload(tester, LegacyMock(), chooser);
      await uploadPdfs(tester, 2);

      expect(find.byType(EntryScreen), findsNothing);
      expect(find.textContaining('2 Dateien gesendet.'), findsOneWidget);
      expect(
        find.text('Bitte prüfe die neuen Einträge in der Zeitleiste.'),
        findsOneWidget,
      );
    });
  });

  group('text import: „Speichern“', () {
    Future<void> importAndSave(WidgetTester tester, MockApiClient mock) async {
      await goToUpload(tester, mock, FakeFileChooser());
      await tester.tap(find.text('Text eingeben'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byType(TextField),
        'Laborbefund vom 02.11.2026\nHämoglobin 13,9 g/dl',
      );
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, 'Importieren'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('reviewSave')), findsOneWidget);
      await tester.tap(find.byKey(const Key('reviewSave')));
      await tester.pumpAndSettle();
    }

    testWidgets('an entry that needs a review is marked as checked', (
      tester,
    ) async {
      final mock = _ReviewMock();
      await importAndSave(tester, mock);

      expect(find.text('Gespeichert.'), findsOneWidget);
      expect(mock.reviewed, hasLength(1));
      final saved = await mock.getEntry(mock.reviewed.single);
      expect(saved.reviewedAt, isNotNull);
      expect(saved.needsOpenReview, isFalse);
    });

    testWidgets('review fails: saved anyway, with the reason', (tester) async {
      final mock = _ReviewMock(failReview: true);
      await importAndSave(tester, mock);

      expect(
        find.text(
          'Gespeichert, aber nicht als geprüft markiert: Dieser Eintrag '
          'wird noch verarbeitet.',
        ),
        findsOneWidget,
      );
      expect(find.byType(EntryScreen), findsNothing);
    });

    testWidgets('a text the second reader confirmed: no review call', (
      tester,
    ) async {
      final mock = _ReviewMock(needsReview: false);
      await importAndSave(tester, mock);

      expect(find.text('Gespeichert.'), findsOneWidget);
      expect(mock.reviewed, isEmpty);
    });
  });

  group('„Bilder werden vorbereitet …“ (C)', () {
    testWidgets('while the gallery scales: spinner and text, every choice '
        'locked; cancelling unlocks', (tester) async {
      final chooser = _SlowGallery();
      await goToUpload(tester, fastMock(), chooser);

      await tester.tap(find.text('Bilder auswählen'));
      await tester.pump();
      expect(find.text('Bilder werden vorbereitet …'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(UploadScreen),
          matching: find.byType(CircularProgressIndicator),
        ),
        findsOneWidget,
      );
      for (final label in [
        'Foto aufnehmen',
        'Bilder auswählen',
        'PDFs auswählen',
        'Text eingeben',
      ]) {
        expect(_button(tester, label).onPressed, isNull, reason: label);
      }

      chooser.gallery.complete([]);
      await tester.pumpAndSettle();
      expect(find.text('Bilder werden vorbereitet …'), findsNothing);
      expect(_button(tester, 'Bilder auswählen').onPressed, isNotNull);
    });

    testWidgets('the images arrive: into the list', (tester) async {
      final chooser = _SlowGallery();
      await goToUpload(tester, fastMock(), chooser);

      await tester.tap(find.text('Bilder auswählen'));
      await tester.pump();
      chooser.gallery.complete([testWebp('a.webp'), testWebp('b.webp')]);
      await tester.pumpAndSettle();

      expect(find.text('Bilder werden vorbereitet …'), findsNothing);
      expect(uploadSelectionButton(2), findsOneWidget);
    });

    testWidgets('„Animationen entfernen“: an hourglass, no spinner', (
      tester,
    ) async {
      turnOffAnimations(tester);
      final chooser = _SlowGallery();
      await goToUpload(tester, fastMock(), chooser);

      await tester.tap(find.text('Bilder auswählen'));
      await tester.pump();
      expect(find.text('Bilder werden vorbereitet …'), findsOneWidget);
      expect(find.byIcon(Icons.hourglass_empty), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(UploadScreen),
          matching: find.byType(CircularProgressIndicator),
        ),
        findsNothing,
      );

      chooser.gallery.complete([]);
      await tester.pumpAndSettle();
    });
  });

  testWidgets('no access to the camera: understandable message', (
    tester,
  ) async {
    await goToUpload(tester, fastMock(), _NoAccessChooser());

    await tester.tap(find.text('Foto aufnehmen'));
    await tester.pumpAndSettle();

    expect(find.textContaining('Kein Zugriff'), findsOneWidget);
  });

  testWidgets('choice failed for another reason: message to try again', (
    tester,
  ) async {
    await goToUpload(tester, fastMock(), _BrokenChooser());

    await tester.tap(find.text('Bilder auswählen'));
    await tester.pumpAndSettle();

    expect(
      find.text('Die Auswahl hat nicht geklappt. Bitte noch einmal versuchen.'),
      findsOneWidget,
    );
    expect(_button(tester, 'Bilder auswählen').onPressed, isNotNull);
  });

  test('PICK_FAILED is the app-only code from docs/GLOSSARY.md', () {
    expect(ErrorCode.pickFailed, 'PICK_FAILED');
  });
}

/// The button (filled or outlined) with [label].
ButtonStyleButton _button(WidgetTester tester, String label) =>
    tester.widget<ButtonStyleButton>(
      find.ancestor(
        of: find.text(label),
        matching: find.byWidgetPredicate((w) => w is ButtonStyleButton),
      ),
    );

/// The gallery returns only when the test completes [gallery].
class _SlowGallery extends FakeFileChooser {
  final gallery = Completer<List<PickedFile>>();

  @override
  Future<List<PickedFile>> pickImages() => gallery.future;
}

class _NoAccessChooser extends FakeFileChooser {
  @override
  Future<ChosenFile?> takePhoto() async =>
      throw PlatformException(code: 'camera_access_denied');
}

class _BrokenChooser extends FakeFileChooser {
  @override
  Future<List<PickedFile>> pickImages() async =>
      throw PlatformException(code: 'invalid_image');
}

/// A text import that needs a review ([needsReview]); records the
/// review calls, or answers them with 409 ([failReview]).
class _ReviewMock extends MockApiClient {
  _ReviewMock({this.needsReview = true, this.failReview = false})
    : super(delay: Duration.zero, uploadDelay: Duration.zero);

  final bool needsReview;
  final bool failReview;
  final reviewed = <String>[];

  @override
  Future<Entry> importText(String text, {required String module}) async =>
      _withReview(await super.importText(text, module: module));

  @override
  Future<Entry> getEntry(String id) async =>
      _withReview(await super.getEntry(id));

  @override
  Future<Entry> reviewEntry(String id) async {
    if (failReview) {
      throw const ApiException(
        httpStatus: 409,
        code: ErrorCode.entryNotReady,
        message: 'Dieser Eintrag wird noch verarbeitet.',
        details: {'status': 'processing'},
      );
    }
    reviewed.add(id);
    return _withReview(await super.reviewEntry(id));
  }

  Entry _withReview(Entry e) => Entry(
    id: e.id,
    module: e.module,
    type: e.type,
    documentDate: e.documentDate,
    documentDateSource: e.documentDateSource,
    importedAt: e.importedAt,
    issuer: e.issuer,
    status: e.status,
    statusKnown: e.statusKnown,
    error: e.error,
    needsReview: needsReview && e.reviewedAt == null,
    reviewedAt: e.reviewedAt,
    fileName: e.fileName,
    fullText: e.fullText,
    facts: e.facts,
    file: e.file,
    corrections: e.corrections,
    verification: e.verification,
  );
}

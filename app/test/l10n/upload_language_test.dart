// The upload page, the voice note, the questions and the original in
// English: the English texts are there and no German is left. German stays
// as before (upload_screen_test, voice_note_test, states_test, limits_test,
// question_screen_test, original_*_screen_test). File names, what the user
// typed or said, answers, excerpts, issuers and MIME types stay as they are.
import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifelog/api/api_client.dart';
import 'package:lifelog/api/api_exception.dart';
import 'package:lifelog/api/mock_api_client.dart';
import 'package:lifelog/model/answer.dart';
import 'package:lifelog/model/entry.dart';
import 'package:lifelog/model/server_status.dart';
import 'package:lifelog/module/module_catalog.dart';
import 'package:lifelog/platform/file_chooser.dart';
import 'package:lifelog/screens/entry_screen.dart';
import 'package:lifelog/screens/original_file_screen.dart';
import 'package:lifelog/uploads/upload_queue.dart';

import '../helpers.dart';
import 'frame_language_test.dart' show usePhoneInEnglish;

/// German letters and quotation marks, and German words of the upload page,
/// the questions and the original that have none.
final _german = RegExp(
  '[äöüßÄÖÜ„]|'
  r'\b(abbrechen|anzeigen|aufnahme|ausblenden|auswahl|bild|bilder|bis|'
  r'datei|dateien|dateityp|datum|deine|deinen|diktieren|dokument|'
  r'dokumente|dokumentinhalt|eingeben|eintrag|erlaubt|erneut|foto|frage|'
  r'fragen|fundstelle|ganze|ganzes|geladen|gesendet|hochladen|'
  r'importieren|kann|keine|leer|lesen|markiert|nicht|noch|oder|ohne|'
  r'quelle|quellen|schon|seite|sprachnotiz|sprachnotizen|speichern|stelle|'
  r'stopp|suche|textstelle|unbekannt|und|versuchen|verwerfen|vorhanden|'
  r'vorherige|weiteres|werden|wird|zeichen|zeitleiste|zur)\b',
  caseSensitive: false,
);

/// Nothing on the screen or in a screen reader label is German except
/// [content] (file names, typed or spoken text).
void expectNoGerman(WidgetTester tester, {List<String> content = const []}) {
  final texts = [
    for (final text in tester.widgetList<RichText>(find.byType(RichText)))
      text.text.toPlainText(),
    for (final tip in tester.widgetList<Tooltip>(find.byType(Tooltip)))
      tip.message ?? '',
    for (final field in tester.widgetList<TextField>(
      find.byType(TextField),
    )) ...[?field.decoration?.labelText, ?field.decoration?.hintText],
    for (final node in tester.widgetList<Semantics>(find.byType(Semantics)))
      ?node.properties.label,
  ];
  // Longest first, so a short piece (e.g. „.“) does not break a long one.
  final pieces = [...content]..sort((a, b) => b.length - a.length);
  for (final text in texts) {
    var rest = text;
    for (final typed in pieces) {
      rest = rest.replaceAll(typed, '');
    }
    expect(rest, isNot(contains(_german)), reason: 'still German: "$text"');
  }
}

/// The [Semantics] widgets whose label contains [label].
Finder semanticsLabelled(Pattern label) => find.byWidgetPredicate(
  (w) =>
      w is Semantics &&
      w.properties.label != null &&
      label.allMatches(w.properties.label!).isNotEmpty,
);

/// The app with the phone in English, on the upload page of „Health“.
Future<void> openUploadInEnglish(
  WidgetTester tester, {
  MockApiClient? mock,
  FakeFileChooser? chooser,
  FakeVoiceRecorder? recorder,
}) async {
  usePhoneInEnglish(tester);
  await tester.pumpWidget(
    testApp(mock ?? fastMock(), chooser: chooser, recorder: recorder),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.text('Health'));
  await tester.pumpAndSettle();
  await tester.tap(
    find.descendant(
      of: find.byType(NavigationBar),
      matching: find.text('Upload'),
    ),
  );
  await tester.pumpAndSettle();
}

/// Scrolls [finder] into view and taps it.
Future<void> tapVisible(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

/// „Choose PDFs“, then „Upload (n)“.
Future<void> uploadPdfsInEnglish(WidgetTester tester, int count) async {
  await tester.tap(find.text('Choose PDFs'));
  await tester.pumpAndSettle();
  await tapVisible(
    tester,
    find.widgetWithText(FilledButton, 'Upload ($count)'),
  );
}

const _english = (
  notice:
      'Documents and voice notes are sent to Google Gemini to be read, '
      'photos and scans also to Claude from Anthropic as a check (paid '
      'version of both). More about this in the privacy notice under '
      'Settings.',
  allowed:
      'You can add JPEG, PNG, HEIC, WebP and PDF up to 10 MB, or text up to '
      '100,000 characters.',
  dictation:
      'You can add JPEG, PNG, HEIC, WebP and PDF up to 10 MB, or text up to '
      '100,000 characters. Under “Type text” you can also dictate the text '
      '(up to 5 minutes).',
);

void main() {
  group('choice', () {
    testWidgets('title, notice, the four buttons and the dictation hint', (
      tester,
    ) async {
      await openUploadInEnglish(tester);

      expect(
        find.descendant(of: find.byType(AppBar), matching: find.text('Upload')),
        findsOneWidget,
      );
      expect(find.text(_english.notice), findsOneWidget);
      for (final label in [
        'Take photo',
        'Choose photos',
        'Choose PDFs',
        'Type text',
      ]) {
        expect(find.text(label), findsOneWidget, reason: label);
      }
      expect(find.text(_english.dictation), findsOneWidget);
      expectNoGerman(tester);
    });

    testWidgets('voice notes off: the hint without dictation', (tester) async {
      final mock = fastMock()..speechStatus = SpeechStatus.off;
      await openUploadInEnglish(tester, mock: mock);

      expect(find.text(_english.allowed), findsOneWidget);
      expectNoGerman(tester);
    });

    testWidgets('the gallery prepares the photos', (tester) async {
      final chooser = _SlowGallery();
      await openUploadInEnglish(tester, chooser: chooser);

      await tester.tap(find.text('Choose photos'));
      await tester.pump();
      expect(find.text('Preparing photos …'), findsOneWidget);
      expectNoGerman(tester);

      chooser.gallery.complete([]);
      await tester.pumpAndSettle();
    });
  });

  group('selection list', () {
    testWidgets('buttons, tooltip and a file over 10 MB with its name', (
      tester,
    ) async {
      final chooser = FakeFileChooser()
        ..pdfs = [
          SizedFile('riesig.pdf', maxFileSize + 1),
          testPdf('befund.pdf'),
          testPdf('laborwerte.pdf'),
        ];
      await openUploadInEnglish(tester, chooser: chooser);
      await tester.tap(find.text('Choose PDFs'));
      await tester.pumpAndSettle();

      expect(
        find.text('riesig.pdf is larger than 10 MB and was not added.'),
        findsOneWidget,
      );
      for (final label in [
        'Another photo',
        'Add photos',
        'Add PDFs',
        'Upload (2)',
        'Discard all',
      ]) {
        expect(find.text(label), findsOneWidget, reason: label);
      }
      expect(find.byTooltip('Remove file'), findsNWidgets(2));
      expectNoGerman(
        tester,
        content: ['riesig.pdf', 'befund.pdf', 'laborwerte.pdf'],
      );
    });

    testWidgets('several files over 10 MB: how many and their names', (
      tester,
    ) async {
      final chooser = FakeFileChooser()
        ..pdfs = [
          SizedFile('a.pdf', maxFileSize + 1),
          SizedFile('b.pdf', 20 * 1024 * 1024),
        ];
      await openUploadInEnglish(tester, chooser: chooser);
      await tester.tap(find.text('Choose PDFs'));
      await tester.pumpAndSettle();

      expect(
        find.text(
          '2 files are larger than 10 MB and were not added: a.pdf, b.pdf.',
        ),
        findsOneWidget,
      );
      expectNoGerman(tester, content: ['a.pdf', 'b.pdf']);
    });

    testWidgets('from 50 files: how long reading takes', (tester) async {
      final names = [for (var i = 0; i < 50; i++) 'd$i.pdf'];
      final chooser = FakeFileChooser()
        ..pdfs = [for (final name in names) testPdf(name)];
      await openUploadInEnglish(tester, chooser: chooser);
      await tester.tap(find.text('Choose PDFs'));
      await tester.pumpAndSettle();

      expect(
        find.text(
          '50 files: Reading takes about 17 to 50 minutes. The app has to '
          'stay open while they are sent; reading goes on on the server.',
        ),
        findsOneWidget,
      );
      expectNoGerman(tester, content: names);
    });
  });

  group('text input', () {
    testWidgets('field, microphone and the bar', (tester) async {
      await openUploadInEnglish(tester);
      await tester.tap(find.text('Type text'));
      await tester.pumpAndSettle();

      final field = tester.widget<TextField>(find.byType(TextField));
      expect(field.decoration?.labelText, 'Document text');
      expect(
        field.decoration?.hintText,
        'Type, paste or dictate the document\'s text',
      );
      expect(find.byTooltip('Record voice note'), findsOneWidget);
      expect(find.text('Cancel'), findsOneWidget);
      expect(find.text('Add'), findsOneWidget);
      expectNoGerman(tester);
    });

    testWidgets('voice notes unavailable: the line and „Check again“', (
      tester,
    ) async {
      final mock = fastMock()..speechStatus = SpeechStatus.unavailable;
      await openUploadInEnglish(tester, mock: mock);
      await tester.tap(find.text('Type text'));
      await tester.pumpAndSettle();

      expect(find.text("Voice notes aren't available right now."), findsOne);
      expect(find.text('Check again'), findsOneWidget);
      expect(
        tester.widget<TextField>(find.byType(TextField)).decoration?.hintText,
        "Type or paste the document's text",
      );
      expectNoGerman(tester);
    });

    testWidgets('while the text is read', (tester) async {
      final mock = MockApiClient(
        delay: Duration.zero,
        uploadDelay: const Duration(seconds: 2),
        transcriptionDelay: Duration.zero,
      );
      await openUploadInEnglish(tester, mock: mock);
      await tester.tap(find.text('Type text'));
      await tester.pumpAndSettle();
      const typed = 'Blutdruck 130 zu 85';
      await tester.enterText(find.byType(TextField), typed);
      await tester.pump();
      await tester.tap(find.text('Add'));
      await tester.pump(const Duration(milliseconds: 100));

      expect(
        find.text('The document is being read.\nThis can take up to a minute.'),
        findsOneWidget,
      );
      // The animation above it, for the screen reader only.
      expect(semanticsLabelled(RegExp(r'^Document is being read$')), findsOne);
      expectNoGerman(tester, content: [typed]);

      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
    });

    testWidgets('a text added before: the error and „Open existing entry“', (
      tester,
    ) async {
      const typed = 'Blutdruck 130 zu 85, Puls 64';
      final mock = fastMock();
      await mock.importText(typed, module: 'health');
      await openUploadInEnglish(tester, mock: mock);
      await tester.tap(find.text('Type text'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), typed);
      await tester.pump();
      await tester.tap(find.text('Add'));
      await tester.pumpAndSettle();

      expect(find.text("You've already added this."), findsOneWidget);
      expect(find.text('Open existing entry'), findsOneWidget);
      expect(find.text('Add'), findsOneWidget);
      expectNoGerman(tester, content: [typed]);
    });

    testWidgets('after a voice note: the notice and „Save“', (tester) async {
      await openUploadInEnglish(tester, recorder: FakeVoiceRecorder());
      await tester.tap(find.text('Type text'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Record voice note'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.tap(find.byIcon(Icons.stop));
      await tester.pumpAndSettle();

      expect(
        find.text(
          'Text recognized from your voice note. Please check it and change '
          'it if needed before you save.',
        ),
        findsOneWidget,
      );
      expect(
        find.text(
          'Numbers and units are marked. Please check them especially '
          'carefully.',
        ),
        findsOneWidget,
      );
      expect(find.widgetWithText(FilledButton, 'Save'), findsOneWidget);
      expectNoGerman(tester, content: [MockApiClient.sampleTranscript]);
    });
  });

  group('voice note', () {
    /// „Type text“, then the microphone. No pumpAndSettle afterwards: the
    /// clock ticks while recording.
    Future<void> tapMicrophone(WidgetTester tester) async {
      await tester.tap(find.text('Type text'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Record voice note'));
      await tester.pump();
    }

    String? microphoneLabel(WidgetTester tester) =>
        tester.widget<Icon>(find.byIcon(Icons.mic)).semanticLabel;

    testWidgets('starting, then recording: the line, „Stop“, „Cancel“ and '
        'the microphone for the screen reader', (tester) async {
      final recorder = _SlowRecorder();
      await openUploadInEnglish(tester, recorder: recorder);
      await tapMicrophone(tester);

      expect(find.text('Starting recording …'), findsOneWidget);
      expect(microphoneLabel(tester), isNull);
      expectNoGerman(tester);

      recorder.ready.complete();
      await tester.pump();
      await tester.pump(const Duration(seconds: 7));

      expect(find.text('0:07'), findsOneWidget);
      expect(find.text('Recording · at most 5 minutes'), findsOneWidget);
      expect(find.widgetWithText(FilledButton, 'Stop'), findsOneWidget);
      expect(find.widgetWithText(TextButton, 'Cancel'), findsOneWidget);
      expect(microphoneLabel(tester), 'Recording');
      expectNoGerman(tester);

      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(recorder.hasFile, isFalse);
    });

    testWidgets('while it is turned into text', (tester) async {
      final mock = MockApiClient(
        delay: Duration.zero,
        uploadDelay: Duration.zero,
        transcriptionDelay: const Duration(seconds: 2),
      );
      await openUploadInEnglish(
        tester,
        mock: mock,
        recorder: FakeVoiceRecorder(),
      );
      await tapMicrophone(tester);
      await tester.pump(const Duration(milliseconds: 500));
      await tester.tap(find.text('Stop'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(
        find.text(
          'Your voice note is being turned into text.\n'
          'This can take up to two minutes.',
        ),
        findsOneWidget,
      );
      expectNoGerman(tester);

      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
    });

    testWidgets('it could not be turned into text: „Try again“ and '
        '„Discard“', (tester) async {
      final recorder = FakeVoiceRecorder()..fileName = 'note_modelerror.m4a';
      await openUploadInEnglish(tester, recorder: recorder);
      await tapMicrophone(tester);
      await tester.pump(const Duration(milliseconds: 500));
      await tester.tap(find.text('Stop'));
      await tester.pumpAndSettle();

      expect(find.widgetWithText(FilledButton, 'Try again'), findsOneWidget);
      expect(find.widgetWithText(TextButton, 'Discard'), findsOneWidget);
      expectNoGerman(tester);

      await tester.tap(find.text('Discard'));
      await tester.pumpAndSettle();
      expect(recorder.hasFile, isFalse);
    });
  });

  group('queue card', () {
    testWidgets('progress, then the result in the plural', (tester) async {
      final mock = MockApiClient(
        delay: const Duration(milliseconds: 500),
        backgroundDelay: const Duration(hours: 1),
      );
      turnOffAnimations(tester);
      final names = ['a.pdf', 'b.pdf', 'c.pdf'];
      final chooser = FakeFileChooser()
        ..pdfs = [for (final name in names) testPdf(name)];
      await openUploadInEnglish(tester, mock: mock, chooser: chooser);
      await tester.tap(find.text('Choose PDFs'));
      await tester.pumpAndSettle();
      final upload = find.widgetWithText(FilledButton, 'Upload (3)');
      await tester.ensureVisible(upload);
      await tester.pumpAndSettle();
      await tester.tap(upload);
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.text('1 of 3 sent'), findsOneWidget);
      expectNoGerman(tester, content: names);

      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
      expect(
        find.text(
          '3 files sent. They are now being read in the background. You can '
          'follow them in the timeline.',
        ),
        findsOneWidget,
      );
      expect(find.text('Go to timeline'), findsOneWidget);
      expectNoGerman(tester, content: names);
    });

    testWidgets('one file: the result in the singular', (tester) async {
      final chooser = FakeFileChooser()..pdfs = [testPdf('a.pdf')];
      await openUploadInEnglish(tester, chooser: chooser);
      await uploadPdfsInEnglish(tester, 1);

      expect(
        find.text(
          '1 file sent. It is now being read in the background. You can '
          'follow it in the timeline.',
        ),
        findsOneWidget,
      );
      expectNoGerman(tester);
    });

    testWidgets('nothing new: „No new file sent.“, the duplicate with '
        '„Open existing entry“', (tester) async {
      final mock = fastMock();
      final file = testPdf('doppelt.pdf');
      await mock.upload(file.bytes, file.name, module: 'health');
      final chooser = FakeFileChooser()..pdfs = [testPdf('doppelt.pdf')];
      await openUploadInEnglish(tester, mock: mock, chooser: chooser);
      await uploadPdfsInEnglish(tester, 1);

      expect(find.text('No new file sent.'), findsOneWidget);
      expect(find.text('1 already uploaded'), findsOneWidget);
      expect(find.text('doppelt.pdf: already uploaded'), findsOneWidget);
      expect(find.text('Open existing entry'), findsOneWidget);
      expect(find.text('Go to timeline'), findsNothing);
      expectNoGerman(tester, content: ['doppelt.pdf']);
    });

    testWidgets('a file the server refuses: „1 not possible“', (tester) async {
      final chooser = FakeFileChooser()
        ..pdfs = [
          ChosenFile(bytes: Uint8List.fromList([1, 2, 3]), name: 'kaputt.pdf'),
          testPdf('gut.pdf'),
        ];
      await openUploadInEnglish(tester, chooser: chooser);
      await uploadPdfsInEnglish(tester, 2);

      expect(find.textContaining('1 file sent.'), findsOneWidget);
      expect(find.text('1 not possible'), findsOneWidget);
      // The whole line in English, the server's reason too.
      expect(
        find.text("Not possible: kaputt.pdf – This file type isn't supported."),
        findsOneWidget,
      );
      expectNoGerman(tester, content: ['kaputt.pdf', 'gut.pdf']);
    });

    testWidgets('an older server read several files at once: check them', (
      tester,
    ) async {
      final chooser = FakeFileChooser()
        ..pdfs = [testPdf('a.pdf'), testPdf('b.pdf')];
      await openUploadInEnglish(tester, mock: LegacyMock(), chooser: chooser);
      await uploadPdfsInEnglish(tester, 2);

      expect(
        find.text('Please check the new entries in the timeline.'),
        findsOneWidget,
      );
      expectNoGerman(tester, content: ['a.pdf', 'b.pdf']);
    });

    testWidgets('the daily limit: the reason and „Try again“', (tester) async {
      final chooser = FakeFileChooser()
        ..pdfs = [testPdf('limitreached.pdf'), testPdf('b.pdf')];
      await openUploadInEnglish(tester, chooser: chooser);
      await uploadPdfsInEnglish(tester, 2);

      expect(find.text('0 of 2 sent'), findsOneWidget);
      expect(
        find.text(
          "You've reached your daily limit. You can continue tomorrow.",
        ),
        findsOneWidget,
      );
      expect(find.text('Try again'), findsOneWidget);
      expectNoGerman(tester, content: ['limitreached.pdf', 'b.pdf']);
    });
  });

  group('queue lines', () {
    QueueNotice notice(QueueNoticeReason reason) => QueueNotice(
      reason: reason,
      fileName: 'befund.pdf',
      error: reason == QueueNoticeReason.rejected
          ? const ApiException(
              httpStatus: 422,
              code: ErrorCode.unreadable,
              message: 'Die Datei lässt sich nicht lesen.',
            )
          : null,
    );

    test('every reason in English', () {
      expect(
        notice(QueueNoticeReason.fileMissing).textIn(en),
        'Not possible: befund.pdf – file no longer there',
      );
      expect(
        notice(QueueNoticeReason.tooLarge).textIn(en),
        'Not possible: befund.pdf – larger than 10 MB',
      );
      expect(
        notice(QueueNoticeReason.notStored).textIn(en),
        "Not possible: befund.pdf – couldn't be stored on the phone",
      );
      expect(
        notice(QueueNoticeReason.rejected).textIn(en),
        'Not possible: befund.pdf – ${en.errorUnreadable}',
      );
      expect(
        notice(QueueNoticeReason.duplicate).textIn(en),
        'befund.pdf: already uploaded',
      );
      expect(
        notice(QueueNoticeReason.duplicateProcessing).textIn(en),
        'befund.pdf: already uploaded, still being processed',
      );
      expect(
        notice(QueueNoticeReason.duplicateFailed).textIn(en),
        'befund.pdf: already uploaded, failed – try again in the timeline',
      );
      expect(
        const QueueNotice.listLost(1).textIn(en),
        "The list of waiting files was damaged. 1 file wasn't sent. "
        'Please choose it again.',
      );
      expect(
        const QueueNotice.listLost(3).textIn(en),
        "The list of waiting files was damaged. 3 files weren't sent. "
        'Please choose them again.',
      );
    });

    test('no German left in any reason', () {
      for (final reason in QueueNoticeReason.values) {
        final line = reason == QueueNoticeReason.listLost
            ? const QueueNotice.listLost(2)
            : notice(reason);
        final text = line.textIn(en).replaceAll('befund.pdf', '');
        expect(text, isNot(contains(_german)), reason: reason.name);
      }
    });
  });

  group('questions', () {
    /// A question the sample documents answer with sources, as a user
    /// would type it: content, never translated.
    const hit = 'Welchen Hämoglobinwert hatte ich im Oktober?';

    /// The app with the phone in English, on the „Ask“ page of „Health“.
    Future<void> openAskInEnglish(
      WidgetTester tester,
      MockApiClient mock,
    ) async {
      usePhoneInEnglish(tester);
      await tester.pumpWidget(testApp(mock));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Health'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(NavigationBar),
          matching: find.text('Ask'),
        ),
      );
      await tester.pumpAndSettle();
    }

    Future<void> ask(WidgetTester tester, String question) async {
      await tester.enterText(find.byType(TextField), question);
      await tester.pump();
      await tester.tap(find.byTooltip('Send question'));
      await tester.pumpAndSettle();
    }

    /// What an answer shows from the documents: the answer text around the
    /// references, issuers and excerpts. The references themselves are
    /// read as „Show source n“.
    List<String> contentOf(Answer answer) => [
      hit,
      for (final piece in answer.answer.split(RegExp(r'\[[\d,\s]+\]')))
        if (piece.trim().isNotEmpty) piece,
      for (final source in answer.sources) ...[?source.issuer, source.excerpt],
    ];

    testWidgets('before a question: title, field, send button and the text', (
      tester,
    ) async {
      await openAskInEnglish(tester, fastMock());

      expect(find.widgetWithText(AppBar, 'Ask'), findsOneWidget);
      final field = tester.widget<TextField>(find.byType(TextField));
      expect(field.decoration?.labelText, 'Your question');
      expect(
        field.decoration?.hintText,
        'e.g. What was my hemoglobin level in October?',
      );
      expect(find.byTooltip('Send question'), findsOneWidget);
      expect(
        find.text(
          'The answer is based only on the documents you uploaded and names '
          'the passages it comes from.',
        ),
        findsOneWidget,
      );
      expectNoGerman(tester);
    });

    testWidgets('while it searches', (tester) async {
      final mock = MockApiClient(
        delay: const Duration(seconds: 1),
        uploadDelay: Duration.zero,
      );
      await openAskInEnglish(tester, mock);
      await tester.enterText(find.byType(TextField), hit);
      await tester.pump();
      await tester.tap(find.byTooltip('Send question'));
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('Searching your documents …'), findsOneWidget);
      // The placeholder of the answer, for the screen reader only.
      expect(semanticsLabelled(RegExp(r'^Loading$')), findsOne);
      expectNoGerman(tester, content: [hit]);

      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
    });

    testWidgets('an answer: the question in quotes, the sources and their '
        'screen reader texts', (tester) async {
      final mock = fastMock();
      final answer = await mock.ask(hit, module: 'health');
      final first = answer.sources.first;
      await openAskInEnglish(tester, mock);
      await ask(tester, hit);

      expect(find.text('“$hit”'), findsOneWidget);
      expect(find.text('Sources'), findsOneWidget);
      expect(
        semanticsLabelled(RegExp('^Source ${first.number}: .+, .+, .+\$')),
        findsOneWidget,
      );
      expect(
        find.byWidgetPredicate(
          (w) =>
              w is Semantics &&
              w.properties.hintOverrides?.onTapHint == 'Open entry',
        ),
        findsNWidgets(answer.sources.length),
      );
      expect(
        semanticsLabelled('Show passage of source ${first.number}'),
        findsOneWidget,
      );
      // The reference in the answer text, as a screen reader reads it.
      expect(
        find.byWidgetPredicate(
          (w) =>
              w is RichText &&
              w.text.toPlainText().contains('Show source ${first.number}'),
        ),
        findsOneWidget,
      );
      expectNoGerman(tester, content: contentOf(answer));

      await tester.tap(find.byTooltip('Show passage').first);
      await tester.pumpAndSettle();
      expect(find.byTooltip('Hide passage'), findsOneWidget);
      expect(
        semanticsLabelled('Hide passage of source ${first.number}'),
        findsOneWidget,
      );
      expectNoGerman(tester, content: contentOf(answer));
    });

    testWidgets('the full text can\'t be loaded: the line, „Try again“ and '
        'the excerpt in quotes', (tester) async {
      final mock = fastMock();
      final answer = await mock.ask(hit, module: 'health');
      await openAskInEnglish(tester, mock);
      await ask(tester, hit);

      mock.simulateError = true;
      await tester.tap(find.byTooltip('Show passage').first);
      await tester.pumpAndSettle();

      expect(
        find.text("The full text can't be loaded right now."),
        findsOneWidget,
      );
      expect(find.text('Try again'), findsOneWidget);
      expect(find.text('“${answer.sources.first.excerpt}”'), findsOneWidget);
      expectNoGerman(tester, content: contentOf(answer));
      mock.simulateError = false;
    });

    testWidgets('the entry was deleted after the answer', (tester) async {
      final mock = fastMock();
      final answer = await mock.ask(hit, module: 'health');
      await openAskInEnglish(tester, mock);
      await ask(tester, hit);

      await mock.deleteEntry(answer.sources.first.entryId);
      await tester.tap(find.byTooltip('Show passage').first);
      await tester.pumpAndSettle();

      expect(find.text('This entry no longer exists.'), findsOneWidget);
      expect(find.text('Try again'), findsNothing);
      expectNoGerman(tester, content: contentOf(answer));
    });

    testWidgets('nothing found: the app\'s own sentence, not the server\'s', (
      tester,
    ) async {
      const question = 'Wie war das Wetter in Paris?';
      await openAskInEnglish(tester, fastMock());
      await ask(tester, question);

      expect(
        find.text("I can't find anything about that in your documents."),
        findsOneWidget,
      );
      expect(find.text(notFoundAnswer), findsNothing);
      expect(find.text('Sources'), findsNothing);
      expectNoGerman(tester, content: [question]);
    });

    testWidgets('an error: the message and „Try again“', (tester) async {
      final mock = fastMock();
      await openAskInEnglish(tester, mock);
      mock.simulateError = true;
      await ask(tester, hit);

      expect(find.text('Try again'), findsOneWidget);
      expectNoGerman(tester, content: [hit]);
      mock.simulateError = false;
    });
  });

  group('original', () {
    /// The entry [id] in English, with a fake PDF viewer.
    Future<void> openEntryInEnglish(
      WidgetTester tester,
      String id, {
      FakePdfViewer? viewer,
    }) async {
      useLargeScreen(tester);
      await tester.pumpWidget(
        ModuleCatalogScope(
          catalog: ModuleCatalog.defaults(),
          child: localizedApp(
            EntryScreen(
              api: fastMock(),
              entryId: id,
              pdfViewer: viewer ?? FakePdfViewer(),
            ),
            locale: const Locale('en'),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    /// The original file [file] in English.
    Future<void> showFileInEnglish(
      WidgetTester tester,
      String fileName,
      FileContent file,
    ) async {
      await tester.pumpWidget(
        localizedApp(
          OriginalFileScreen(
            api: fastMock(),
            entryId: labReportId,
            fileName: fileName,
            preloaded: file,
            pdfViewer: FakePdfViewer(),
          ),
          locale: const Locale('en'),
        ),
      );
      await tester.pumpAndSettle();
    }

    // „Ramipril 5 mg“ is on page 1 and on page 2 of the prescription.
    const content = ['Ramipril', '5 mg'];

    testWidgets('the bar: match, page, the arrows and the whole original', (
      tester,
    ) async {
      await openEntryInEnglish(tester, prescriptionId);
      await tester.tap(find.text('5 mg'));
      await tester.pumpAndSettle();

      expect(find.text('Match 1 of 2 · Page 1'), findsOneWidget);
      expect(find.byTooltip('Previous match'), findsOneWidget);
      expect(find.byTooltip('Next match'), findsOneWidget);
      expect(find.byTooltip('Open full original'), findsOneWidget);
      expect(
        semanticsLabelled(RegExp(r'^Place in original: 5 mg$')),
        findsOneWidget,
      );
      expectNoGerman(tester, content: content);

      await tester.tap(find.byTooltip('Next match'));
      await tester.pumpAndSettle();
      expect(find.text('Match 2 of 2 · Page 2'), findsOneWidget);
    });

    testWidgets('a place that can\'t be shown: the line and the button', (
      tester,
    ) async {
      await openEntryInEnglish(
        tester,
        prescriptionId,
        viewer: FakePdfViewer()..pageCount = 1,
      );
      await tester.tap(find.text('5 mg'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Next match'));
      await tester.pumpAndSettle();

      expect(find.text("This place can't be shown."), findsOneWidget);
      expect(
        find.widgetWithText(FilledButton, 'Open full original'),
        findsOneWidget,
      );
      expectNoGerman(tester, content: content);
    });

    testWidgets('a file type the app can\'t show', (tester) async {
      await showFileInEnglish(
        tester,
        'archive.zip',
        FileContent(
          bytes: Uint8List.fromList([80, 75, 3, 4]),
          mimeType: 'application/zip',
        ),
      );

      expect(
        find.text("This file type (application/zip) can't be shown."),
        findsOneWidget,
      );
      expectNoGerman(tester, content: ['archive.zip']);
    });

    testWidgets('an empty text file', (tester) async {
      await showFileInEnglish(
        tester,
        'text.txt',
        FileContent(bytes: Uint8List(0), mimeType: 'text/plain'),
      );

      expect(find.text('The text file is empty.'), findsOneWidget);
      expectNoGerman(tester, content: ['text.txt']);
    });

    testWidgets('an image the phone can\'t decode', (tester) async {
      await showFileInEnglish(
        tester,
        'photo.png',
        FileContent(
          bytes: Uint8List.fromList([1, 2, 3, 4]),
          mimeType: 'image/png',
        ),
      );
      final message = find.text("This image can't be shown on this device.");
      // Decoding runs for real; fake time does not move it on.
      for (var i = 0; i < 50 && message.evaluate().isEmpty; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump();
      }

      expect(message, findsOneWidget);
      expectNoGerman(tester, content: ['photo.png']);
    });
  });

  // pdfx needs the phone's PDF functions, so the real viewer cannot run in
  // a widget test; its two texts are checked here.
  test('the PDF view in English', () {
    expect(
      en.originalPdfUnavailable,
      "This PDF can't be shown. The file may be damaged or protected.",
    );
    expect(en.originalPdfPageOf(2, 5), 'Page 2 of 5');
    for (final text in [
      en.originalPdfUnavailable,
      en.originalPdfPageOf(2, 5),
    ]) {
      expect(_german.hasMatch(text), isFalse, reason: text);
    }
  });
}

/// The gallery takes its time to scale the photos down, until [gallery]
/// completes.
class _SlowGallery extends FakeFileChooser {
  final gallery = Completer<List<PickedFile>>();

  @override
  Future<List<PickedFile>> pickImages() => gallery.future;
}

/// The microphone takes its time to start, until [ready] completes.
class _SlowRecorder extends FakeVoiceRecorder {
  final ready = Completer<void>();

  @override
  Future<void> start() async {
    await ready.future;
    await super.start();
  }
}

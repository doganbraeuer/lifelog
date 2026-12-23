// Upload page, voice note, questions and original on a small phone with
// large text, in every language: nothing overflows (see
// frame_overflow_test). Each case is reached the way the app gets there, so
// that an overflow is reported where it is.
//
// With Android's font instead of the one of flutter_test, like
// timeline_overflow_test: its letters are squares and about twice as wide,
// so these screens would overflow only in the test.
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifelog/api/api_client.dart';
import 'package:lifelog/api/mock_api_client.dart';
import 'package:lifelog/l10n/app_language.dart';
import 'package:lifelog/l10n/app_localizations.dart';
import 'package:lifelog/model/answer.dart';
import 'package:lifelog/model/entry.dart';
import 'package:lifelog/model/server_status.dart';
import 'package:lifelog/module/module_catalog.dart';
import 'package:lifelog/platform/file_chooser.dart';
import 'package:lifelog/screens/entry_screen.dart';
import 'package:lifelog/screens/original_file_screen.dart';
import 'package:lifelog/screens/original_location_screen.dart';

import '../helpers.dart';
import 'frame_overflow_test.dart' show scrollToEnd, useSmallPhone;
import 'routine_overflow_test.dart' show loadRoboto, tap;

/// A screen and how to show it with the texts of a language.
class UploadCase {
  const UploadCase(this.name, this.show, {this.scrollAll = true});

  final String name;
  final Future<void> Function(WidgetTester tester, AppLocalizations l) show;

  /// `false` if the case shows the end itself: a field with 90 000
  /// characters would take thousands of steps of [scrollToEnd].
  final bool scrollAll;
}

/// File names as long as they come from a phone: content, never translated.
const longNames = [
  'Arztbrief_Kardiologie_Nachsorge_mit_sehr_langem_Namen_2026.pdf',
  'Laborbefund_Blutbild_Differentialblutbild_und_Gerinnung_Oktober.pdf',
  'Entlassungsbrief_Innere_Medizin_Station_3B_Landeskrankenhaus.pdf',
];

/// A question the sample documents answer with sources: content.
const hit = 'Welchen Hämoglobinwert hatte ich im Oktober?';

/// Answers a question after a second; everything else at once, so that no
/// other call is still waiting when the test ends.
class SlowAnswerMock extends MockApiClient {
  SlowAnswerMock() : super(delay: Duration.zero, uploadDelay: Duration.zero);

  @override
  Future<Answer> ask(String question, {required String module}) async {
    await Future<void>.delayed(const Duration(seconds: 1));
    return super.ask(question, module: module);
  }
}

/// The app in the language of [l] on the tab [tab] of health.
Future<void> showTab(
  WidgetTester tester,
  AppLocalizations l,
  String tab, {
  MockApiClient? mock,
  FakeFileChooser? chooser,
  FakeVoiceRecorder? recorder,
  MemoryQueueStorage? queueStorage,
}) async {
  turnOffAnimations(tester);
  await tester.pumpWidget(
    testApp(
      mock ?? fastMock(),
      chooser: chooser,
      recorder: recorder,
      queueStorage: queueStorage,
      displaySettingsStore: MemoryDisplaySettingsStore(
        jsonEncode({'iconSize': 'normal', 'language': l.localeName}),
      ),
    ),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.text(l.moduleHealth));
  await tester.pumpAndSettle();
  await tester.tap(
    find.descendant(of: find.byType(NavigationBar), matching: find.text(tab)),
  );
  await tester.pumpAndSettle();
}

Future<void> showUpload(
  WidgetTester tester,
  AppLocalizations l, {
  MockApiClient? mock,
  FakeFileChooser? chooser,
  FakeVoiceRecorder? recorder,
  MemoryQueueStorage? queueStorage,
}) => showTab(
  tester,
  l,
  l.navUploadTab,
  mock: mock,
  chooser: chooser,
  recorder: recorder,
  queueStorage: queueStorage,
);

/// The PDFs of [chooser] chosen and sent; the pumping is left to [after]
/// (default: until everything settled).
Future<void> uploadPdfs(
  WidgetTester tester,
  AppLocalizations l,
  int count, {
  Future<void> Function()? after,
}) async {
  await tap(tester, find.text(l.uploadChoosePdfs));
  final upload = find.widgetWithText(FilledButton, l.uploadSelection(count));
  await tester.ensureVisible(upload);
  await tester.pumpAndSettle();
  await tester.tap(upload);
  await (after?.call() ?? tester.pumpAndSettle());
}

/// The text screen with the microphone tapped. No pumpAndSettle: the clock
/// of the recording ticks.
Future<void> startRecording(
  WidgetTester tester,
  AppLocalizations l, {
  MockApiClient? mock,
  FakeVoiceRecorder? recorder,
}) async {
  await showUpload(
    tester,
    l,
    mock: mock,
    recorder: recorder ?? FakeVoiceRecorder(),
  );
  await tap(tester, find.text(l.uploadTypeText));
  await tester.tap(find.byTooltip(l.uploadRecordVoiceNote));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 500));
}

/// The question [question] sent on the ask page.
Future<void> ask(
  WidgetTester tester,
  AppLocalizations l,
  String question,
) async {
  await tester.enterText(find.byType(TextField), question);
  await tester.pump();
  await tester.tap(find.byTooltip(l.questionSend));
  await tester.pumpAndSettle();
}

/// The entry [id] of the sample data, with a fake PDF viewer; [value] tapped
/// opens the place in the original.
Future<void> showPlace(
  WidgetTester tester,
  AppLocalizations l,
  String id,
  String value, {
  FakePdfViewer? viewer,
}) async {
  turnOffAnimations(tester);
  await tester.pumpWidget(
    ModuleCatalogScope(
      catalog: ModuleCatalog.defaults(),
      child: localizedApp(
        EntryScreen(
          api: fastMock(),
          entryId: id,
          pdfViewer: viewer ?? FakePdfViewer(),
        ),
        locale: Locale(l.localeName),
      ),
    ),
  );
  await tester.pumpAndSettle();
  await tap(tester, find.text(value));
  expect(find.byType(OriginalLocationScreen), findsOneWidget);
}

/// The whole original [file] with a long name.
Future<void> showFile(
  WidgetTester tester,
  AppLocalizations l,
  FileContent file,
) async {
  await tester.pumpWidget(
    localizedApp(
      OriginalFileScreen(
        api: fastMock(),
        entryId: labReportId,
        fileName: longNames.first,
        preloaded: file,
        pdfViewer: FakePdfViewer(),
      ),
      locale: Locale(l.localeName),
    ),
  );
  await tester.pumpAndSettle();
}

final cases = [
  UploadCase('upload: empty', (tester, l) async {
    await showUpload(tester, l);
    expect(find.text(l.uploadCloudNotice), findsOneWidget);
  }),
  UploadCase('upload: long names, the hint from 50 files', (tester, l) async {
    final chooser = FakeFileChooser()
      ..pdfs = [
        for (final name in longNames) testPdf(name),
        for (var i = 0; i < 50; i++) testPdf('Befund_Nummer_$i.pdf'),
      ];
    await showUpload(tester, l, chooser: chooser);
    await tap(tester, find.text(l.uploadChoosePdfs));
    expect(find.text(l.uploadLongBatch(53, 18, 53)), findsOneWidget);
  }),
  UploadCase('upload: several files too large', (tester, l) async {
    final chooser = FakeFileChooser()
      ..pdfs = [
        for (final name in longNames) SizedFile(name, maxFileSize + 1),
        testPdf('befund.pdf'),
      ];
    await showUpload(tester, l, chooser: chooser);
    await tap(tester, find.text(l.uploadChoosePdfs));
    expect(
      find.text(l.errorFilesTooLarge(3, longNames.join(', '))),
      findsOneWidget,
    );
  }),
  UploadCase('upload: text after a voice note, with the counter', (
    tester,
    l,
  ) async {
    await showUpload(tester, l, recorder: FakeVoiceRecorder());
    await tap(tester, find.text(l.uploadTypeText));
    await tester.enterText(
      find.byType(TextField),
      'Blutdruck 130 zu 85, Puls 64. ' * 3000,
    );
    await tester.pump();
    // The long text scrolled the microphone at its top out of view.
    final microphone = find.byTooltip(l.uploadRecordVoiceNote);
    await tester.ensureVisible(microphone);
    await tester.pumpAndSettle();
    await tester.tap(microphone);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tap(tester, find.widgetWithText(FilledButton, l.voiceStop));
    expect(find.text(l.uploadTranscriptNotice), findsOneWidget);
    expect(find.text(l.uploadTranscriptNumbers), findsOneWidget);
    expect(tester.takeException(), isNull);
    // The counter below the field, and the bar.
    final counter = find.textContaining(' / ');
    expect(counter, findsOneWidget);
    await tester.ensureVisible(counter);
    await tester.pumpAndSettle();
  }, scrollAll: false),
  UploadCase('upload: voice notes unavailable', (tester, l) async {
    final mock = fastMock()..speechStatus = SpeechStatus.unavailable;
    await showUpload(tester, l, mock: mock);
    await tap(tester, find.text(l.uploadTypeText));
    expect(find.text(l.uploadSpeechUnavailable), findsOneWidget);
  }),
  UploadCase('upload: files being sent', (tester, l) async {
    final mock = MockApiClient(
      delay: const Duration(milliseconds: 500),
      backgroundDelay: const Duration(hours: 1),
    );
    final chooser = FakeFileChooser()
      ..pdfs = [for (final name in longNames) testPdf(name)];
    await showUpload(tester, l, mock: mock, chooser: chooser);
    await uploadPdfs(
      tester,
      l,
      longNames.length,
      after: () async {
        await tester.pump(const Duration(milliseconds: 100));
        await tester.pump(const Duration(milliseconds: 500));
      },
    );
    expect(find.text(l.uploadProgress(1, longNames.length)), findsOneWidget);
    expect(tester.takeException(), isNull);
    // Done: the result is laid out as well.
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(find.text(l.uploadGoToTimeline), findsOneWidget);
  }),
  UploadCase('upload: result with long duplicate and not-possible lines', (
    tester,
    l,
  ) async {
    final mock = fastMock();
    final duplicate = testPdf(longNames[0]);
    await mock.upload(duplicate.bytes, duplicate.name, module: 'health');
    final chooser = FakeFileChooser()
      ..pdfs = [
        duplicate,
        ChosenFile(bytes: Uint8List.fromList([1, 2, 3]), name: longNames[1]),
        testPdf(longNames[2]),
      ];
    await showUpload(tester, l, mock: mock, chooser: chooser);
    await uploadPdfs(tester, l, 3);
    expect(find.text(l.uploadDuplicates(1)), findsOneWidget);
    expect(find.text(l.uploadNotPossible(1)), findsOneWidget);
    expect(find.text(l.uploadOpenExisting), findsOneWidget);
  }),
  UploadCase('upload: the list of waiting files was damaged', (
    tester,
    l,
  ) async {
    final storage = MemoryQueueStorage()..index = '{not json';
    await storage.writeFile('1_0', testPdf('a.pdf').bytes);
    await storage.writeFile('2_0', testPdf('b.pdf').bytes);
    await showUpload(tester, l, queueStorage: storage);
    expect(find.text(l.uploadNoticeListLost(2)), findsOneWidget);
  }),
  UploadCase('upload: paused by the daily limit', (tester, l) async {
    final chooser = FakeFileChooser()
      ..pdfs = [testPdf('limitreached.pdf'), testPdf(longNames[0])];
    await showUpload(tester, l, chooser: chooser);
    await uploadPdfs(tester, l, 2);
    expect(find.text(l.uploadProgress(0, 2)), findsOneWidget);
    expect(find.text(l.commonTryAgain), findsOneWidget);
  }),
  UploadCase('upload: a text being read', (tester, l) async {
    final mock = MockApiClient(
      delay: Duration.zero,
      uploadDelay: const Duration(seconds: 2),
      transcriptionDelay: Duration.zero,
    );
    await showUpload(tester, l, mock: mock);
    await tap(tester, find.text(l.uploadTypeText));
    await tester.enterText(find.byType(TextField), 'Blutdruck 130 zu 85');
    await tester.pump();
    await tester.tap(find.text(l.uploadImport));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text(l.uploadProcessing), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
  }),
  UploadCase('voice note: recording', (tester, l) async {
    await startRecording(tester, l);
    expect(find.text(l.voiceRecordingLimit), findsOneWidget);
    expect(find.text(l.commonCancel), findsWidgets);
  }),
  UploadCase('voice note: turned into text', (tester, l) async {
    final mock = MockApiClient(
      delay: Duration.zero,
      uploadDelay: Duration.zero,
      transcriptionDelay: const Duration(seconds: 2),
    );
    await startRecording(tester, l, mock: mock);
    await tester.tap(find.widgetWithText(FilledButton, l.voiceStop));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text(l.voiceTranscribing), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
  }),
  UploadCase('voice note: failed', (tester, l) async {
    await startRecording(
      tester,
      l,
      recorder: FakeVoiceRecorder()..fileName = 'note_modelerror.m4a',
    );
    await tester.tap(find.widgetWithText(FilledButton, l.voiceStop));
    await tester.pumpAndSettle();
    expect(find.text(l.voiceDiscard), findsOneWidget);
    expect(find.text(l.commonTryAgain), findsOneWidget);
  }),
  UploadCase('questions: an answer, one source open', (tester, l) async {
    await showTab(tester, l, l.navAsk);
    await ask(tester, l, hit);
    expect(find.text(l.questionSources), findsOneWidget);
    await tap(tester, find.byTooltip(l.questionShowPassage).first);
    expect(find.byTooltip(l.questionHidePassage), findsOneWidget);
  }),
  UploadCase('questions: too long', (tester, l) async {
    await showTab(tester, l, l.navAsk);
    // As dictation does it: past the limiter of the field.
    tester.widget<TextField>(find.byType(TextField)).controller!.text =
        'Frage ' * 90;
    await tester.pumpAndSettle();
    final error = find.text(l.errorQuestionTooLong);
    expect(error, findsOneWidget);
    expect(
      tester.renderObject<RenderParagraph>(error).didExceedMaxLines,
      isFalse,
    );
  }),
  UploadCase('questions: nothing found', (tester, l) async {
    await showTab(tester, l, l.navAsk);
    await ask(tester, l, 'Wie war das Wetter in Paris?');
    expect(find.text(l.questionNotFound), findsOneWidget);
  }),
  UploadCase('questions: error', (tester, l) async {
    final mock = fastMock();
    await showTab(tester, l, l.navAsk, mock: mock);
    mock.simulateError = true;
    await ask(tester, l, hit);
    expect(find.text(l.commonTryAgain), findsOneWidget);
  }),
  UploadCase('questions: searching', (tester, l) async {
    await showTab(tester, l, l.navAsk, mock: SlowAnswerMock());
    await tester.enterText(find.byType(TextField), hit);
    await tester.pump();
    await tester.tap(find.byTooltip(l.questionSend));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text(l.questionSearching), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
  }),
  UploadCase('questions: a source can\'t be loaded', (tester, l) async {
    final mock = fastMock();
    await showTab(tester, l, l.navAsk, mock: mock);
    await ask(tester, l, hit);
    mock.simulateError = true;
    await tap(tester, find.byTooltip(l.questionShowPassage).first);
    expect(find.text(l.questionTextUnavailable), findsOneWidget);
  }),
  UploadCase('original: the bar with match, page and arrows', (
    tester,
    l,
  ) async {
    // „Ramipril 5 mg“ is on page 1 and on page 2 of the prescription.
    await showPlace(tester, l, prescriptionId, '5 mg');
    final label = find.text('${l.originalMatch(1, 2)} · ${l.originalPage(1)}');
    expect(label, findsOneWidget);
    for (final tooltip in [l.originalPreviousMatch, l.originalNextMatch]) {
      final button = find.byWidgetPredicate(
        (w) => w is IconButton && w.tooltip == tooltip,
      );
      expect(tester.getSize(button), const Size.square(48));
    }
    // A clipped paragraph need not produce a layout overflow.
    final paragraph = tester.renderObject<RenderParagraph>(label);
    final requiredHeight = paragraph.getMaxIntrinsicHeight(
      paragraph.size.width,
    );
    expect(paragraph.didExceedMaxLines, isFalse);
    expect(
      paragraph.size.height,
      greaterThanOrEqualTo(requiredHeight - 0.5),
      reason: 'The full match and page label needs $requiredHeight dp',
    );
  }),
  UploadCase('original: a place that can\'t be shown', (tester, l) async {
    await showPlace(
      tester,
      l,
      prescriptionId,
      '5 mg',
      viewer: FakePdfViewer()..pageCount = 1,
    );
    await tester.tap(find.byTooltip(l.originalNextMatch));
    await tester.pumpAndSettle();
    expect(find.text(l.originalLocationUnavailable), findsOneWidget);
    expect(find.text(l.originalOpenWhole), findsOneWidget);
  }),
  UploadCase('original: an image the phone can\'t decode', (tester, l) async {
    await showFile(
      tester,
      l,
      FileContent(
        bytes: Uint8List.fromList([1, 2, 3, 4]),
        mimeType: 'image/png',
      ),
    );
    final message = find.text(l.originalImageUnavailable);
    // Decoding runs for real; fake time does not move it on.
    for (var i = 0; i < 50 && message.evaluate().isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
    }
    expect(message, findsOneWidget);
  }),
  UploadCase('original: a file type it can\'t show', (tester, l) async {
    const mimeType =
        'application/vnd.openxmlformats-officedocument.wordprocessingml.'
        'document';
    await showFile(
      tester,
      l,
      FileContent(
        bytes: Uint8List.fromList([80, 75, 3, 4]),
        mimeType: mimeType,
      ),
    );
    expect(find.text(l.originalTypeUnavailable(mimeType)), findsOneWidget);
  }),
  UploadCase('original: an empty text file', (tester, l) async {
    await showFile(
      tester,
      l,
      FileContent(bytes: Uint8List(0), mimeType: 'text/plain'),
    );
    expect(find.text(l.originalTextEmpty), findsOneWidget);
  }),
];

void main() {
  setUpAll(loadRoboto);

  for (final locale in AppLocalizations.supportedLocales) {
    final language = locale.toLanguageTag();
    for (final scale in [1.5, 2.0]) {
      group('$language, font size $scale:', () {
        for (final c in cases) {
          testWidgets('${c.name}: no overflow', (tester) async {
            useSmallPhone(tester, scale);
            await c.show(tester, appLocalizationsFor(locale));
            expect(tester.takeException(), isNull);
            if (c.scrollAll) await scrollToEnd(tester);
          });
        }
      });
    }
  }
}

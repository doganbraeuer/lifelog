// The German texts of the upload page, the voice note, the questions and the
// original are exactly the ones the code had before they moved to
// app_de.arb. Copied word for word from the removed strings, so that a typo
// in app_de.arb fails here even where no screen test looks.
import 'package:flutter_test/flutter_test.dart';
import 'package:lifelog/api/api_exception.dart';
import 'package:lifelog/uploads/upload_queue.dart';

import '../helpers.dart';

void main() {
  group('upload', () {
    test('title, privacy notice and choice buttons', () {
      expect(de.navUpload, 'Hochladen');
      expect(
        de.uploadCloudNotice,
        'Dokumente und Sprachnotizen werden zur Auswertung an Google Gemini '
        'gesendet, Fotos und Scans zur Kontrolle auch an Claude von Anthropic '
        '(jeweils bezahlte Version). Mehr dazu in der Einwilligung unter '
        'Einstellungen.',
      );
      expect(de.uploadTakePhoto, 'Foto aufnehmen');
      expect(de.uploadChoosePhotos, 'Bilder auswählen');
      expect(de.uploadChoosePdfs, 'PDFs auswählen');
      expect(de.uploadTypeText, 'Text eingeben');
      expect(de.uploadPreparingPhotos, 'Bilder werden vorbereitet …');
    });

    test('allowed formats, with and without dictation', () {
      expect(
        de.uploadAllowed,
        'Erlaubt sind JPEG, PNG, HEIC, WebP und PDF bis 10 MB '
        'oder Text bis 100 000 Zeichen.',
      );
      expect(
        de.uploadAllowedWithDictation,
        'Erlaubt sind JPEG, PNG, HEIC, WebP und PDF bis 10 MB oder '
        'Text bis 100 000 Zeichen. Unter „Text eingeben“ kannst '
        'du den Text auch diktieren (bis 5 Minuten).',
      );
    });

    test('text input and its bar', () {
      expect(de.uploadTextLabel, 'Dokumentinhalt');
      expect(
        de.uploadTextHintDictation,
        'Text des Dokuments eingeben, einfügen oder diktieren',
      );
      expect(de.uploadTextHint, 'Text des Dokuments eingeben oder einfügen');
      expect(de.uploadRecordVoiceNote, 'Sprachnotiz aufnehmen');
      expect(
        de.uploadSpeechUnavailable,
        'Sprachnotizen sind gerade nicht verfügbar.',
      );
      expect(de.uploadCheckAgain, 'Erneut prüfen');
      expect(de.commonCancel, 'Abbrechen');
      expect(de.commonTryAgain, 'Erneut versuchen');
      expect(de.commonSave, 'Speichern');
      expect(de.uploadImport, 'Importieren');
      expect(
        de.uploadProcessing,
        'Das Dokument wird ausgewertet.\n'
        'Das kann bis zu einer Minute dauern.',
      );
      // Screen reader of the animation above it.
      expect(de.uploadReadingDocument, 'Dokument wird ausgewertet');
      expect(
        de.uploadTranscriptNotice,
        'Erkannter Text aus deiner Sprachnotiz. Bitte prüfen und '
        'bei Bedarf korrigieren, bevor du speicherst.',
      );
      expect(
        de.uploadTranscriptNumbers,
        'Zahlen und Einheiten sind markiert. Bitte besonders '
        'genau prüfen.',
      );
    });

    test('selection list', () {
      expect(de.uploadRemoveFile, 'Datei entfernen');
      expect(de.uploadAnotherPhoto, 'Weiteres Foto');
      expect(de.uploadAddPhotos, 'Bilder hinzufügen');
      expect(de.uploadAddPdfs, 'PDFs hinzufügen');
      expect(de.uploadSelection(3), 'Hochladen (3)');
      expect(de.uploadDiscardAll, 'Auswahl verwerfen');
      expect(
        de.uploadLongBatch(60, 20, 60),
        '60 Dateien: Das Lesen dauert etwa 20 bis 60 Minuten. '
        'Zum Senden muss die App offen bleiben, das Lesen läuft auf '
        'dem Server weiter.',
      );
    });

    test('files over 10 MB: one, several', () {
      expect(
        de.errorFilesTooLarge(1, 'riesig.pdf'),
        'riesig.pdf ist größer als 10 MB und wurde nicht übernommen.',
      );
      expect(
        de.errorFilesTooLarge(2, 'a.pdf, b.pdf'),
        '2 Dateien sind größer als 10 MB und '
        'wurden nicht übernommen: a.pdf, b.pdf.',
      );
    });

    test('queue card: progress and result, 0, 1 and several', () {
      expect(de.uploadProgress(3, 12), '3 von 12 gesendet');
      expect(de.uploadDone(0), 'Keine neue Datei gesendet.');
      expect(
        de.uploadDone(1),
        '1 Datei gesendet. Sie wird jetzt im Hintergrund gelesen. Den Stand '
        'siehst du in der Zeitleiste.',
      );
      expect(
        de.uploadDone(3),
        '3 Dateien gesendet. Sie werden jetzt im Hintergrund gelesen. Den '
        'Stand siehst du in der Zeitleiste.',
      );
      expect(
        de.uploadCheckNewEntries,
        'Bitte prüfe die neuen Einträge in der Zeitleiste.',
      );
      expect(de.uploadGoToTimeline, 'Zur Zeitleiste');
      expect(de.uploadDuplicates(1), '1 schon vorhanden');
      expect(de.uploadNotPossible(2), '2 nicht möglich');
      expect(de.uploadOpenExisting, 'Vorhandenen Eintrag öffnen');
    });
  });

  group('upload queue: one line per reason', () {
    QueueNotice notice(QueueNoticeReason reason, {ApiException? error}) =>
        QueueNotice(reason: reason, fileName: 'befund.pdf', error: error);

    test('not possible, for the reasons of the app', () {
      expect(
        notice(QueueNoticeReason.fileMissing).textIn(de),
        'nicht möglich: befund.pdf – Datei nicht mehr vorhanden',
      );
      expect(
        notice(QueueNoticeReason.tooLarge).textIn(de),
        'nicht möglich: befund.pdf – größer als 10 MB',
      );
      expect(
        notice(QueueNoticeReason.notStored).textIn(de),
        'nicht möglich: befund.pdf – konnte nicht zwischengespeichert werden',
      );
    });

    test('not possible, with the server’s reason', () {
      expect(
        notice(
          QueueNoticeReason.rejected,
          error: const ApiException(
            httpStatus: 413,
            code: ErrorCode.fileTooLarge,
            message: 'Die Datei ist größer als 10 MB.',
          ),
        ).textIn(de),
        'nicht möglich: befund.pdf – Die Datei ist größer als 10 MB.',
      );
    });

    test('already uploaded: read, being read, failed', () {
      expect(
        notice(QueueNoticeReason.duplicate).textIn(de),
        'befund.pdf: schon hochgeladen',
      );
      expect(
        notice(QueueNoticeReason.duplicateProcessing).textIn(de),
        'befund.pdf: schon hochgeladen, wird noch verarbeitet',
      );
      expect(
        notice(QueueNoticeReason.duplicateFailed).textIn(de),
        'befund.pdf: schon hochgeladen, fehlgeschlagen – in der Zeitleiste '
        'erneut versuchen',
      );
    });

    test('a damaged list of waiting files, with their number', () {
      expect(
        const QueueNotice.listLost(1).textIn(de),
        'Die Liste der wartenden Dateien war beschädigt. 1 Datei wurde nicht '
        'gesendet. Bitte noch einmal auswählen.',
      );
      expect(
        const QueueNotice.listLost(3).textIn(de),
        'Die Liste der wartenden Dateien war beschädigt. 3 Dateien wurden '
        'nicht gesendet. Bitte noch einmal auswählen.',
      );
    });
  });

  group('voice note', () {
    test('recording: the line, the buttons and the microphone', () {
      expect(de.voiceRecordingLimit, 'Aufnahme läuft · höchstens 5 Minuten');
      expect(de.voiceStarting, 'Aufnahme startet …');
      expect(de.voiceStop, 'Stopp');
      expect(de.commonCancel, 'Abbrechen');
      expect(de.voiceRecording, 'Aufnahme läuft');
    });

    test('turning it into text, and after an error', () {
      expect(
        de.voiceTranscribing,
        'Die Sprachnotiz wird in Text umgewandelt.\n'
        'Das kann bis zu zwei Minuten dauern.',
      );
      expect(de.commonTryAgain, 'Erneut versuchen');
      expect(de.voiceDiscard, 'Verwerfen');
    });
  });

  group('questions', () {
    test('title, field, send button and the text before a question', () {
      expect(de.navAsk, 'Fragen');
      expect(de.questionLabel, 'Deine Frage');
      expect(
        de.questionHint,
        'z. B. Welchen Hämoglobinwert hatte ich im Oktober?',
      );
      expect(de.questionSend, 'Frage senden');
      expect(
        de.questionIntro,
        'Die Antwort stützt sich nur auf deine hochgeladenen Dokumente '
        'und nennt die Stellen, aus denen sie stammt.',
      );
    });

    test('the question, the search and the answer', () {
      expect(de.questionAsked('Blutdruck?'), '„Blutdruck?“');
      expect(de.questionSearching, 'Suche in deinen Dokumenten …');
      // Screen reader of the placeholder below it (also the timeline's).
      expect(de.commonLoading, 'Wird geladen');
      expect(
        de.questionNotFound,
        'Dazu finde ich nichts in deinen Dokumenten.',
      );
      expect(de.questionSources, 'Quellen');
      expect(de.questionShowSource(2), 'Quelle 2 anzeigen');
    });

    test('a source: row, screen reader and passage', () {
      expect(de.questionNoDate, 'ohne Datum');
      expect(de.questionIssuerUnknown, 'Quelle unbekannt');
      expect(
        de.questionSourceLabel(1, 'Laborbefund', '14.10.2026', 'Labor Berger'),
        'Quelle 1: Laborbefund, 14.10.2026, Labor Berger',
      );
      expect(de.questionOpenEntry, 'Eintrag öffnen');
      expect(de.questionShowPassageOf(3), 'Textstelle von Quelle 3 anzeigen');
      expect(de.questionHidePassageOf(3), 'Textstelle von Quelle 3 ausblenden');
      expect(de.questionShowPassage, 'Textstelle anzeigen');
      expect(de.questionHidePassage, 'Textstelle ausblenden');
      expect(de.questionLoadingText, 'Text wird geladen');
      expect(
        de.questionExcerpt('Hämoglobin 14,2 g/dl'),
        '„Hämoglobin 14,2 g/dl“',
      );
      expect(de.questionEntryGone, 'Der Eintrag ist nicht mehr vorhanden.');
      expect(
        de.questionTextUnavailable,
        'Der ganze Text kann gerade nicht geladen werden.',
      );
    });
  });

  group('original', () {
    test('the whole original', () {
      expect(
        de.originalImageUnavailable,
        'Das Bild kann auf diesem Gerät nicht angezeigt werden.',
      );
      expect(
        de.originalTypeUnavailable('application/zip'),
        'Dieser Dateityp (application/zip) kann nicht angezeigt werden.',
      );
      expect(de.originalTextEmpty, 'Die Textdatei ist leer.');
    });

    test('the PDF view (lib/platform/pdf_viewer.dart)', () {
      expect(
        de.originalPdfUnavailable,
        'Das PDF kann nicht angezeigt werden. '
        'Möglicherweise ist die Datei beschädigt oder geschützt.',
      );
      expect(de.originalPdfPageOf(2, 5), 'Seite 2 von 5');
    });

    test('the place in the original', () {
      expect(de.originalOpenWhole, 'Ganzes Original öffnen');
      expect(
        de.originalLocationLabel('14,2 g/dl'),
        'Stelle im Original: 14,2 g/dl',
      );
      expect(de.originalMatch(1, 2), 'Fundstelle 1 von 2');
      expect(de.originalPage(3), 'Seite 3');
      expect(de.originalPreviousMatch, 'Vorherige Fundstelle');
      expect(de.originalNextMatch, 'Nächste Fundstelle');
      expect(
        de.originalLocationUnavailable,
        'Diese Stelle kann nicht angezeigt werden.',
      );
    });
  });
}

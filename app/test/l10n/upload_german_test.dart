// The German texts of the upload page are exactly the ones the code had
// before they moved to app_de.arb. Copied word for word from the removed
// strings, so that a typo in app_de.arb fails here even where no screen
// test looks.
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
        'gesendet (bezahlte Version). Mehr dazu in der Einwilligung unter '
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
}

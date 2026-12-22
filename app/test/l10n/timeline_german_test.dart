// The German texts of the timeline are exactly the ones the code had before
// they moved to app_de.arb. Copied word for word from the removed strings,
// so that a typo in app_de.arb fails here even where no screen test looks.
import 'package:flutter_test/flutter_test.dart';

import '../helpers.dart';

void main() {
  group('timeline', () {
    test('title, sort menu and order', () {
      expect(de.navTimeline, 'Zeitleiste');
      expect(de.timelineSortBy, 'Sortieren nach');
      expect(de.timelineSortDocumentDate, 'Nach Dokumentdatum');
      expect(de.timelineSortImportedAt, 'Nach Importdatum');
      expect(
        de.timelineOrderDescTooltip,
        'Neueste zuerst (tippen: älteste zuerst)',
      );
      expect(
        de.timelineOrderAscTooltip,
        'Älteste zuerst (tippen: neueste zuerst)',
      );
    });

    test('the line below the app bar, all four of them', () {
      expect(
        de.timelineSortLine('documentDate', 'desc'),
        'Dokumentdatum · neueste zuerst',
      );
      expect(
        de.timelineSortLine('documentDate', 'asc'),
        'Dokumentdatum · älteste zuerst',
      );
      expect(
        de.timelineSortLine('importedAt', 'desc'),
        'Importdatum · neueste zuerst',
      );
      expect(
        de.timelineSortLine('importedAt', 'asc'),
        'Importdatum · älteste zuerst',
      );
    });

    test('buttons for many entries at once', () {
      expect(de.timelineReviewAll(3), 'Alle prüfen (3)');
      expect(de.timelineRetryAll(2), 'Alle erneut versuchen (2)');
    });

    test('message after „Alle erneut versuchen“: singular and plural', () {
      expect(de.timelineRetried(1), '1 Eintrag wird erneut verarbeitet.');
      expect(de.timelineRetried(2), '2 Einträge werden erneut verarbeitet.');
      expect(de.timelineRetried(0), '0 Einträge werden erneut verarbeitet.');
      expect(
        de.timelineRetriedStopped(1, de.errorLimitReached),
        '1 Eintrag wird erneut verarbeitet. Du hast dein Tageslimit '
        'erreicht. Morgen geht es weiter.',
      );
      expect(
        de.timelineRetriedStopped(0, de.errorLimitReached),
        '0 Einträge werden erneut verarbeitet. Du hast dein Tageslimit '
        'erreicht. Morgen geht es weiter.',
      );
    });

    test('row of an entry and groups', () {
      expect(de.timelineFailedFallback, 'Das Lesen hat nicht geklappt.');
      expect(de.timelineIssuerUnknown, 'Quelle unbekannt');
      expect(
        de.timelineImportedAt('03.11.2026, 19:42'),
        'Importiert: 03.11.2026, 19:42',
      );
      expect(de.timelineNoDate, 'ohne Datum');
      expect(de.timelineGroupNotReady, 'Noch nicht fertig');
      expect(de.timelineGroupNoDate, 'Ohne Datum');
    });

    test('empty timeline', () {
      expect(de.timelineEmptyTitle, 'Noch keine Dokumente.');
      expect(
        de.timelineEmptyText,
        'Lade ein Foto, ein PDF oder einen Text hoch. '
        'Es erscheint dann hier in der Zeitleiste.',
      );
      expect(de.timelineEmptyUpload, 'Dokument hochladen');
    });
  });

  group('entry', () {
    test('app bar, delete and its question', () {
      expect(de.entryLoadingTitle, 'Eintrag');
      expect(de.entrySeriesPosition(2, 5), '2 von 5');
      expect(de.entryDelete, 'Eintrag löschen');
      expect(de.entryDeleteTitle, 'Eintrag löschen?');
      expect(
        de.entryDeleteText,
        'Eintrag, Originaldatei und Suchabschnitte werden endgültig '
        'gelöscht.',
      );
      expect(de.commonCancel, 'Abbrechen');
      expect(de.commonDelete, 'Löschen');
    });

    test('messages', () {
      expect(de.entryMessageCorrected, 'Korrektur gespeichert.');
      expect(de.entryMessageDeleted, 'Eintrag gelöscht.');
      expect(de.entryMessageSaved, 'Gespeichert.');
      expect(
        de.entryMessageSavedNotReviewed(de.errorEntryNotReadyProcessing),
        'Gespeichert, aber nicht als geprüft markiert: Dieser Eintrag '
        'wird noch verarbeitet.',
      );
      expect(de.entryMessageDiscarded, 'Verworfen.');
      expect(de.entryMessageRetrying, 'Wird erneut verarbeitet.');
      expect(de.entryMessageReviewed, 'Als geprüft markiert.');
    });

    test('bars at the bottom, review, processing and failed', () {
      expect(de.entryMarkReviewed, 'Geprüft');
      expect(de.entrySkip, 'Überspringen');
      expect(de.entryDiscard, 'Verwerfen');
      expect(de.commonSave, 'Speichern');
      expect(
        de.entryReviewNotice,
        'Bitte die erkannten Angaben prüfen und bei Bedarf mit dem '
        'Stift korrigieren. Dann speichern oder verwerfen.',
      );
      expect(
        de.entryProcessingText,
        'Das Lesen dauert etwa 20 bis 60 Sekunden. Du kannst die App '
        'schließen.',
      );
      expect(
        de.entryFailedFallback,
        'Das Dokument konnte nicht gelesen werden.',
      );
      expect(de.commonTryAgain, 'Erneut versuchen');
    });

    test('sections and fields', () {
      expect(de.entrySectionDocument, 'Angaben');
      expect(de.entrySectionFacts, 'Erkannte Angaben');
      expect(de.entrySectionFullText, 'Volltext');
      expect(de.entryFieldType, 'Typ');
      expect(de.entryFieldDocumentDate, 'Dokumentdatum');
      expect(de.entryFieldIssuer, 'Quelle');
      expect(de.entryFieldImportedAt, 'Importiert');
      expect(de.entryNotDetected, 'nicht erkannt');
      expect(de.entryImportDateValue('23.11.2026'), '23.11.2026 (Importdatum)');
      expect(
        de.entryImportDateNote('09:46'),
        'Im Text stand kein Datum. Importiert um 09:46 Uhr.',
      );
      expect(de.entryNoFacts, 'Keine Angaben erkannt.');
      expect(
        de.entryFullTextNote,
        'Der Volltext kann im Prototyp nicht korrigiert werden.',
      );
    });

    test('correction notes: field, value and unit; nothing recognized', () {
      expect(
        de.entryCorrected('other', 'Laborbefund'),
        'korrigiert, erkannt: Laborbefund',
      );
      expect(
        de.entryCorrected('value', '6,3'),
        'Wert korrigiert, erkannt: 6,3',
      );
      expect(
        de.entryCorrected('unit', 'g/dl'),
        'Einheit korrigiert, erkannt: g/dl',
      );
      expect(de.entryCorrectedNothing('other'), 'korrigiert, erkannt: nichts');
      expect(
        de.entryCorrectedNothing('value'),
        'Wert korrigiert, erkannt: nichts',
      );
      expect(
        de.entryCorrectedNothing('unit'),
        'Einheit korrigiert, erkannt: nichts',
      );
    });

    test('correction notes with the result of the second reading', () {
      expect(
        de.entryCorrectedFound(de.entryCorrected('value', '6,3')),
        'Wert korrigiert, erkannt: 6,3 · im Original gefunden',
      );
      expect(
        de.entryCorrectedNotFound(de.entryCorrected('value', '2')),
        'Wert korrigiert, erkannt: 2 · nicht im Original gefunden',
      );
      expect(
        de.entryCorrectedNotFound(de.entryCorrectedNothing('other')),
        'korrigiert, erkannt: nichts · nicht im Original gefunden',
      );
    });

    test('tooltips of the pencils', () {
      expect(de.correctionType, 'Typ korrigieren');
      expect(de.correctionDocumentDate, 'Dokumentdatum korrigieren');
      expect(de.correctionIssuer, 'Quelle korrigieren');
      expect(de.correctionFact('Hämoglobin'), 'Hämoglobin korrigieren');
    });

    test('original file', () {
      expect(de.entryFileKindPdf, 'PDF');
      expect(de.entryFileKindText, 'Text');
      expect(de.entryFileKindImage, 'Bild');
      expect(de.entryFileLine('180 KB', 'PDF'), '180 KB · PDF');
      expect(
        de.entryFileLoadFailed,
        'Originaldatei konnte nicht geladen werden.',
      );
      expect(de.entryOpenOriginal, 'Originaldatei öffnen');
    });
  });

  // The summary as a whole: test/screens/verification_view_test.dart.
  group('verification', () {
    test('summary: singular, plural and the percentage', () {
      expect(de.verificationNotChecked, 'Nicht mit dem Original abgeglichen');
      expect(de.verificationNoValues, 'Keine Werte zum Abgleichen');
      expect(de.verificationAllFound(1), 'Der Wert wurde im Original gefunden');
      expect(de.verificationAllFound(6), 'Alle 6 Werte im Original gefunden');
      expect(
        de.verificationSomeFound(0, 1),
        '0 von 1 Wert im Original gefunden',
      );
      expect(
        de.verificationSomeFound(5, 6),
        '5 von 6 Werten im Original gefunden',
      );
      expect(
        de.verificationWithPercent(de.verificationSomeFound(5, 6), '83 %'),
        '5 von 6 Werten im Original gefunden (83 %)',
      );
    });

    test('values only two AI models read the same', () {
      expect(
        de.verificationModelCount(1),
        '1 weiterer Wert von zwei KI-Modellen gleich gelesen',
      );
      expect(
        de.verificationModelCount(2),
        '2 weitere Werte von zwei KI-Modellen gleich gelesen',
      );
      expect(de.verificationModelLabel, 'Von zwei KI-Modellen gleich gelesen');
      expect(
        de.verificationModelTitle,
        'Grau: von zwei KI-Modellen gleich gelesen',
      );
      expect(
        de.verificationModelText,
        'Die Texterkennung hat den Wert im Original nicht gefunden. '
        'Zwei verschiedene KI-Modelle haben aber genau diesen Wert '
        'gelesen. Das spricht für den Wert, ist aber kein Fund im '
        'Original.',
      );
    });

    test('what was compared against, and corrected values', () {
      expect(
        de.verificationSourcePdfText,
        'Abgleich mit der Textebene des PDF',
      );
      expect(
        de.verificationSourceOcrPdf,
        'Abgleich per Texterkennung im gescannten PDF',
      );
      expect(
        de.verificationSourceOcrPhoto,
        'Abgleich per Texterkennung im Foto',
      );
      expect(de.verificationSourceOcr, 'Abgleich per Texterkennung');
      expect(de.verificationSourceText, 'Abgleich mit dem eingegebenen Text');
      expect(
        de.verificationSourceMixed,
        'Abgleich mit Textebene und Texterkennung im PDF',
      );
      expect(de.verificationSourceUnknown, 'Abgleich mit dem Original');
      expect(
        de.verificationSourceCorrected(de.verificationSourcePdfText, 1),
        'Abgleich mit der Textebene des PDF · 1 Wert korrigiert',
      );
      expect(
        de.verificationSourceCorrected(de.verificationSourcePdfText, 2),
        'Abgleich mit der Textebene des PDF · 2 Werte korrigiert',
      );
    });

    test('why an entry was not checked', () {
      expect(
        de.verificationReasonOcrUnavailable,
        'Der automatische Abgleich ist auf diesem Server nicht eingerichtet.',
      );
      expect(
        de.verificationReasonOcrFailed,
        'Das Original konnte beim Abgleich nicht gelesen werden.',
      );
      expect(
        de.verificationReasonUnsupportedFileType,
        'Dieser Dateityp kann nicht automatisch abgeglichen werden.',
      );
      expect(
        de.verificationReasonTooManyPages,
        'Das PDF hat mehr als 10 Seiten und wird deshalb nicht automatisch abgeglichen.',
      );
      expect(
        de.verificationReasonImageTooLarge,
        'Das Bild ist zu groß für den automatischen Abgleich.',
      );
      expect(
        de.verificationReasonNoText,
        'Im Original wurde kein lesbarer Text gefunden.',
      );
      expect(
        de.verificationReasonNotRun,
        'Dieser Eintrag wurde noch nicht automatisch abgeglichen.',
      );
    });

    test('why an entry waits for a review', () {
      expect(
        de.verificationReadDifferentlyLabel,
        'Bitte prüfen: von zwei KI-Modellen nicht gleich gelesen',
      );
      expect(
        de.reviewReasonMoreValues,
        'Ein zweites KI-Modell hat noch weitere Werte gelesen. Bitte '
        'vergleiche mit dem Original, ob etwas fehlt.',
      );
      expect(
        de.reviewReasonNoSecondReading,
        'Bei Fotos und Scans bitte die Werte selbst mit dem Original '
        'vergleichen.',
      );
      expect(
        de.reviewReasonOlderCheck,
        'Dieser Eintrag wurde nach älteren Regeln abgeglichen. Bitte '
        'vergleiche die Werte mit dem Original.',
      );
      expect(
        de.reviewReasonNothingRecognized,
        'Es wurden keine Angaben erkannt. Bitte vergleiche mit dem '
        'Original.',
      );
      expect(
        de.reviewReasonNotChecked,
        'Bitte vergleiche die Werte selbst mit dem Original.',
      );
      expect(
        de.reviewReasonGeneral,
        'Bitte vergleiche die Werte mit dem Original.',
      );
    });

    test('after the review', () {
      expect(
        de.verificationReviewedAt('03.11.2026'),
        'Von dir geprüft am 03.11.2026',
      );
      expect(de.verificationNotFoundReviewed, 'Nicht im Original gefunden');
    });

    test('explanation', () {
      expect(de.verificationExplanationTooltip, 'Was bedeutet der Abgleich?');
      expect(
        de.verificationExplanationTitle,
        'So gleicht Lifelog die Werte ab',
      );
      expect(
        de.verificationExplanationIntro,
        'Lifelog liest das Original ein zweites Mal, unabhängig von '
        'der Auswertung: bei PDFs die Textebene, bei Fotos und Scans '
        'mit Texterkennung, bei eingegebenem Text den Text selbst. '
        'Dann sucht es Dokumentdatum, Quelle und jede erkannte Angabe '
        'darin.',
      );
      expect(
        de.verificationFoundLabel,
        'Ohne Markierung: im Original gefunden',
      );
      expect(de.verificationFoundText, 'Der Wert steht so im Original.');
      expect(
        de.verificationNotFoundText,
        'Der Wert ließ sich im Original nicht wiederfinden. Das '
        'heißt nicht, dass er falsch ist, zum Beispiel bei einem '
        'unscharfen Foto oder einer anders gelesenen Einheit. '
        'Vergleiche ihn mit dem Original und korrigiere ihn bei '
        'Bedarf.',
      );
      expect(
        de.verificationAfterCorrection,
        'Nach einer Korrektur wird der neue Wert im Original gesucht. '
        'Typ und Importdatum werden nicht abgeglichen.',
      );
      expect(
        de.verificationNotMedical,
        'Der Abgleich sagt nichts darüber aus, ob ein Wert medizinisch '
        'in Ordnung ist.',
      );
      expect(de.verificationShowInOriginal, 'Im Original zeigen');
    });

    test('program and time of the check', () {
      expect(
        de.verificationEngine('pdftotext 26.11.0'),
        'Programm: pdftotext 26.11.0',
      );
      expect(
        de.verificationCheckedAt('03.11.2026, 19:42'),
        'Abgeglichen: 03.11.2026, 19:42',
      );
      expect(
        de.verificationEngineCheckedAt(
          'pdftotext 26.11.0',
          '03.11.2026, 19:42',
        ),
        'Programm: pdftotext 26.11.0 · Abgeglichen: 03.11.2026, 19:42',
      );
    });
  });

  // Titles of the dialogs: correctionType, correctionIssuer and
  // correctionFact in the group 'entry'.
  group('correction dialogs', () {
    test('type and document date', () {
      expect(de.correctionDetected('Laborbefund'), 'Laborbefund (erkannt)');
      expect(de.correctionPickDate, 'Datum wählen');
      expect(de.correctionRemoveDate, 'Datum entfernen');
      expect(
        de.correctionRestoreDate('14.10.2026'),
        'Erkanntes Datum wiederherstellen: 14.10.2026',
      );
      expect(
        de.correctionRestoreNoDate,
        'Erkanntes Datum wiederherstellen: kein Datum',
      );
      expect(de.correctionPickDocumentDate, 'Dokumentdatum wählen');
    });

    test('issuer, value and unit', () {
      expect(
        de.correctionIssuerHelp,
        'Leer lassen, um die Quelle zu entfernen.',
      );
      expect(de.correctionValue, 'Wert');
      expect(de.correctionUnit, 'Einheit');
      expect(
        de.correctionValueHelp,
        'Genau wie auf dem Dokument, z. B. „<0,5“.',
      );
      expect(de.correctionUnitHelp, 'Leer lassen, wenn es keine Einheit gibt.');
      expect(de.errorFieldFactValueEmpty, 'Der Wert darf nicht leer sein.');
    });

    test('clear buttons and the detected value', () {
      expect(de.correctionClearIssuer, 'Quelle leeren');
      expect(de.correctionClearValue, 'Wert leeren');
      expect(de.correctionClearUnit, 'Einheit leeren');
      expect(de.correctionUseDetected('6,3'), 'Erkannten Wert übernehmen: 6,3');
      expect(de.correctionUseDetectedEmpty, 'Erkannten Wert übernehmen: leer');
    });
  });

  group('review series', () {
    test('the message at the end, without singular or plural', () {
      expect(de.reviewSeriesResult(3, 2), '3 geprüft, 2 übersprungen.');
      expect(de.reviewSeriesResult(1, 0), '1 geprüft, 0 übersprungen.');
      expect(de.reviewSeriesResult(0, 1), '0 geprüft, 1 übersprungen.');
    });
  });
}

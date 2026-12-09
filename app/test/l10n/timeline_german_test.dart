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
}

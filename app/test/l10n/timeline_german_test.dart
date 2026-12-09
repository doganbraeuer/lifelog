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
}

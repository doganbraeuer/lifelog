import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifelog/model/entry.dart';
import 'package:lifelog/model/entry_patch.dart';
import 'package:lifelog/model/verification.dart';
import 'package:lifelog/screens/verification_view.dart';

import '../helpers.dart';
import 'entry_screen_test.dart' show labIssuer, openEntryNamed, tapAndSettle;

const pdf = File(
  id: 'x',
  fileName: 'a.pdf',
  mimeType: 'application/pdf',
  size: 1,
  sha256: '',
);
const photo = File(
  id: 'x',
  fileName: 'a.jpg',
  mimeType: 'image/jpeg',
  size: 1,
  sha256: '',
);
const text = File(
  id: 'x',
  fileName: 'text.txt',
  mimeType: 'text/plain; charset=utf-8',
  size: 1,
  sha256: '',
);

Verification checked({
  int confirmed = 5,
  int corrected = 0,
  int total = 6,
  VerificationSource source = VerificationSource.pdfText,
  int? matchPercent,
}) => Verification(
  status: VerificationStatus.checked,
  reason: null,
  source: source,
  engine: null,
  checkedAt: null,
  confirmed: confirmed,
  corrected: corrected,
  total: total,
  matchPercent: matchPercent,
  fields: const [],
);

/// A photo with [found] values found by text recognition, [models] only read
/// the same by two models and [missing] not confirmed at all.
Verification withModels({
  required int found,
  required int models,
  int missing = 0,
}) {
  final total = found + models + missing;
  FieldCheck field(
    int i,
    FieldCheckStatus status,
    VerificationSource? source,
  ) => FieldCheck(
    field: 'facts.f$i',
    status: status,
    source: source,
    confidence: null,
    locations: const [],
  );
  return Verification(
    status: VerificationStatus.checked,
    reason: null,
    source: VerificationSource.ocr,
    engine: null,
    checkedAt: null,
    confirmed: found + models,
    corrected: 0,
    total: total,
    matchPercent: ((found + models) * 100 / total).round(),
    fields: [
      for (var i = 0; i < total; i++)
        i < found
            ? field(i, FieldCheckStatus.confirmed, VerificationSource.ocr)
            : i < found + models
            ? field(i, FieldCheckStatus.confirmed, VerificationSource.model)
            : field(i, FieldCheckStatus.unconfirmed, null),
    ],
  );
}

Verification unchecked(VerificationReason? reason) => Verification(
  status: VerificationStatus.unchecked,
  reason: reason,
  source: null,
  engine: null,
  checkedAt: null,
  confirmed: 0,
  corrected: 0,
  total: 0,
  matchPercent: null,
  fields: const [],
);

void main() {
  ColorScheme colorsOf(WidgetTester tester, Finder finder) =>
      Theme.of(tester.element(finder)).colorScheme;

  Finder iconNextTo(Finder text) => find.descendant(
    of: find.ancestor(of: text, matching: find.byType(Row)).first,
    matching: find.byType(Icon),
  );

  /// The icon at the left of the card.
  Icon cardIcon(WidgetTester tester) => tester.widget<Icon>(
    find
        .descendant(
          of: find.byType(VerificationSummary),
          matching: find.byType(Icon),
        )
        .first,
  );

  group('texts', () {
    test('summary with singular and plural', () {
      expect(
        verificationTitle(de, checked()),
        '5 von 6 Werten im Original gefunden',
      );
      expect(
        verificationTitle(de, checked(confirmed: 1, total: 1)),
        'Der Wert wurde im Original gefunden',
      );
      expect(
        verificationTitle(de, checked(confirmed: 0, total: 1)),
        '0 von 1 Wert im Original gefunden',
      );
      expect(
        verificationTitle(de, checked(confirmed: 0, total: 0)),
        'Keine Werte zum Abgleichen',
      );
      expect(
        verificationTitle(de, unchecked(VerificationReason.noText)),
        'Nicht mit dem Original abgeglichen',
      );
    });

    test('summary with matchPercent from the backend', () {
      expect(
        verificationTitle(de, checked(matchPercent: 83)),
        '5 von 6 Werten im Original gefunden (83 %)',
      );
      expect(
        verificationTitle(de, checked(confirmed: 6, matchPercent: 100)),
        'Alle 6 Werte im Original gefunden',
      );
      expect(
        verificationTitle(de, checked(confirmed: 0, total: 1, matchPercent: 0)),
        '0 von 1 Wert im Original gefunden (0 %)',
      );
      // The app shows the backend's number and does not compute its own.
      expect(
        verificationTitle(
          de,
          checked(confirmed: 2, total: 3, matchPercent: 66),
        ),
        '2 von 3 Werten im Original gefunden (66 %)',
      );
      // matchPercent null (e.g. total 0): only the sentence.
      expect(
        verificationTitle(de, checked(confirmed: 0, total: 0)),
        'Keine Werte zum Abgleichen',
      );
      expect(
        verificationTitle(de, checked()),
        '5 von 6 Werten im Original gefunden',
      );
    });

    test('values only two models read the same: not counted, no percentage, '
        'a line of their own', () {
      final some = withModels(found: 4, models: 2);
      expect(some.matchPercent, 100);
      expect(
        verificationTitle(de, some),
        '4 von 6 Werten im Original gefunden',
      );
      expect(
        modelCountText(de, some),
        '2 weitere Werte von zwei KI-Modellen gleich gelesen',
      );

      final one = withModels(found: 3, models: 1, missing: 2);
      expect(one.matchPercent, 67);
      expect(verificationTitle(de, one), '3 von 6 Werten im Original gefunden');
      expect(
        modelCountText(de, one),
        '1 weiterer Wert von zwei KI-Modellen gleich gelesen',
      );

      // Nothing at all in the original.
      final none = withModels(found: 0, models: 3);
      expect(
        verificationTitle(de, none),
        '0 von 3 Werten im Original gefunden',
      );
      expect(
        modelCountText(de, none),
        '3 weitere Werte von zwei KI-Modellen gleich gelesen',
      );

      // Without such values: as before, and no line.
      final missing = withModels(found: 5, models: 0, missing: 1);
      expect(
        verificationTitle(de, missing),
        '5 von 6 Werten im Original gefunden (83 %)',
      );
      expect(modelCountText(de, missing), isNull);
      expect(modelCountText(de, unchecked(VerificationReason.noText)), isNull);
    });

    test('source in plain German, depending on the file', () {
      expect(
        sourceText(de, VerificationSource.pdfText, pdf),
        'Abgleich mit der Textebene des PDF',
      );
      expect(
        sourceText(de, VerificationSource.ocr, photo),
        'Abgleich per Texterkennung im Foto',
      );
      expect(
        sourceText(de, VerificationSource.ocr, pdf),
        'Abgleich per Texterkennung im gescannten PDF',
      );
      expect(
        sourceText(de, VerificationSource.text, text),
        'Abgleich mit dem eingegebenen Text',
      );
      expect(
        sourceText(de, VerificationSource.mixed, pdf),
        'Abgleich mit Textebene und Texterkennung im PDF',
      );
      expect(
        sourceText(de, VerificationSource.unknown, pdf),
        'Abgleich mit dem Original',
      );
    });

    test('detail names corrected values', () {
      expect(
        verificationDetail(de, checked(), pdf),
        'Abgleich mit der Textebene des PDF',
      );
      expect(
        verificationDetail(de, checked(corrected: 1), pdf),
        'Abgleich mit der Textebene des PDF · 1 Wert korrigiert',
      );
      expect(
        verificationDetail(de, checked(corrected: 2), pdf),
        'Abgleich mit der Textebene des PDF · 2 Werte korrigiert',
      );
    });

    test('one neutral sentence per reason', () {
      final sentences = {
        for (final reason in [...VerificationReason.values, null])
          reason: reasonText(de, reason),
      };
      expect(
        sentences[VerificationReason.ocrUnavailable],
        'Der automatische Abgleich ist auf diesem Server nicht eingerichtet.',
      );
      expect(
        sentences[VerificationReason.notRun],
        'Dieser Eintrag wurde noch nicht automatisch abgeglichen.',
      );
      expect(
        sentences[VerificationReason.unknown],
        sentences[VerificationReason.notRun],
      );
      expect(sentences[null], sentences[VerificationReason.notRun]);
      // Every known reason has its own sentence.
      final known = VerificationReason.values.where(
        (r) => r != VerificationReason.unknown,
      );
      expect({for (final r in known) sentences[r]}, hasLength(known.length));
      expect(
        verificationDetail(de, unchecked(VerificationReason.tooManyPages), pdf),
        'Das PDF hat mehr als 10 Seiten und wird deshalb nicht automatisch abgeglichen.',
      );
    });
  });

  group('summary in the entry', () {
    testWidgets('PDF with text layer: count, source and corrections', (
      tester,
    ) async {
      await openEntryNamed(tester, fastMock(), labIssuer);
      expect(
        find.text('5 von 6 Werten im Original gefunden (83 %)'),
        findsOneWidget,
      );
      expect(
        find.text('Abgleich mit der Textebene des PDF · 1 Wert korrigiert'),
        findsOneWidget,
      );
    });

    testWidgets('photo, text import and mixed PDF', (tester) async {
      await openEntryNamed(tester, fastMock(), 'Dr. Erika Beispiel');
      expect(
        find.text('5 von 6 Werten im Original gefunden (83 %)'),
        findsOneWidget,
      );
      expect(find.text('Abgleich per Texterkennung im Foto'), findsOneWidget);
      await tapBack(tester);

      await tester.tap(find.textContaining('Blutdruckmessung zu Hause'));
      await tester.pumpAndSettle();
      expect(
        find.text('4 von 5 Werten im Original gefunden (80 %)'),
        findsOneWidget,
      );
      expect(find.text('Abgleich mit dem eingegebenen Text'), findsOneWidget);
      await tapBack(tester);

      await tester.tap(find.textContaining('Dr. Jonas Muster'));
      await tester.pumpAndSettle();
      expect(
        find.text('5 von 6 Werten im Original gefunden (83 %)'),
        findsOneWidget,
      );
      expect(
        find.text(
          'Abgleich mit Textebene und Texterkennung im PDF · 1 Wert korrigiert',
        ),
        findsOneWidget,
      );
    });

    testWidgets('unchecked: the reason, red while it waits for a review', (
      tester,
    ) async {
      await openEntryNamed(tester, fastMock(), 'Radiologie Beispiel');
      expect(find.text('Nicht mit dem Original abgeglichen'), findsOneWidget);
      expect(
        find.text(
          'Der automatische Abgleich ist auf diesem Server nicht eingerichtet.',
        ),
        findsOneWidget,
      );
      final icon = cardIcon(tester);
      final colors = Theme.of(
        tester.element(find.text('Nicht mit dem Original abgeglichen')),
      ).colorScheme;
      expect(icon.icon, Icons.error_outline);
      expect(icon.color, colors.error);
      await tapBack(tester);

      await tester.tap(find.textContaining('Laborpraxis Nord'));
      await tester.pumpAndSettle();
      expect(
        find.text('Dieser Eintrag wurde noch nicht automatisch abgeglichen.'),
        findsOneWidget,
      );
      await tapBack(tester);

      await tester.tap(find.textContaining('Quelle unbekannt'));
      await tester.pumpAndSettle();
      expect(
        find.text('Im Original wurde kein lesbarer Text gefunden.'),
        findsOneWidget,
      );
    });

    testWidgets('the info button opens the explanation', (tester) async {
      await openEntryNamed(tester, fastMock(), labIssuer);
      expect(find.text('So gleicht Lifelog die Werte ab'), findsNothing);

      await tapAndSettle(tester, find.byTooltip('Was bedeutet der Abgleich?'));
      expect(find.text('So gleicht Lifelog die Werte ab'), findsOneWidget);
      expect(find.textContaining('nicht, dass er falsch ist'), findsOneWidget);
      expect(find.textContaining('medizinisch'), findsOneWidget);
      expect(
        find.textContaining('Programm: pdftotext 26.11.0'),
        findsOneWidget,
      );
    });

    testWidgets('after a correction the summary shows the new check', (
      tester,
    ) async {
      final mock = fastMock();
      await openEntryNamed(tester, mock, labIssuer);

      await tapAndSettle(tester, find.byTooltip('Hämoglobin korrigieren'));
      await tester.enterText(find.widgetWithText(TextField, 'Wert'), '15,0');
      await tapAndSettle(
        tester,
        find.widgetWithText(FilledButton, 'Speichern'),
      );

      expect(
        find.text('4 von 6 Werten im Original gefunden (67 %)'),
        findsOneWidget,
      );
      expect(
        find.text('Abgleich mit der Textebene des PDF · 2 Werte korrigiert'),
        findsOneWidget,
      );
    });
  });

  group('values only two models read the same', () {
    const photoLabIssuer = 'Institut Probelabor';
    const line = 'Von zwei KI-Modellen gleich gelesen';
    const countLine = '2 weitere Werte von zwei KI-Modellen gleich gelesen';
    const pointTitle = 'Grau: von zwei KI-Modellen gleich gelesen';

    testWidgets('the card: what is in the original, then the models, no '
        'percentage, not red', (tester) async {
      await openEntryNamed(tester, fastMock(), photoLabIssuer);

      final title = find.text('4 von 6 Werten im Original gefunden');
      expect(title, findsOneWidget);
      expect(find.text(countLine), findsOneWidget);
      expect(find.text('Abgleich per Texterkennung im Foto'), findsOneWidget);
      expect(find.textContaining('%'), findsNothing);
      expect(find.textContaining('Alle 6'), findsNothing);
      // The line of the models is between the title and the source.
      expect(
        tester.getTopLeft(find.text(countLine)).dy,
        inExclusiveRange(
          tester.getTopLeft(title).dy,
          tester.getTopLeft(find.text('Abgleich per Texterkennung im Foto')).dy,
        ),
      );
      final icon = tester.widget<Icon>(find.byIcon(Icons.fact_check_outlined));
      expect(icon.color, colorsOf(tester, title).primary);
    });

    testWidgets('no value in the original: 0 of n and the models', (
      tester,
    ) async {
      await openEntryNamed(tester, OnlyModelsMock(), photoLabIssuer);

      expect(find.text('0 von 6 Werten im Original gefunden'), findsOneWidget);
      expect(
        find.text('6 weitere Werte von zwei KI-Modellen gleich gelesen'),
        findsOneWidget,
      );
      expect(find.textContaining('%'), findsNothing);
      expect(find.text(line), findsNWidgets(6));
      expect(find.text(notFoundLabel(de)), findsNothing);
    });

    testWidgets('the value: a neutral grey line, no jump into the original', (
      tester,
    ) async {
      await openEntryNamed(tester, fastMock(), photoLabIssuer);

      // Creatinine and urea: text recognition read „mgj/dl“.
      expect(find.text(line), findsNWidgets(2));
      final colors = colorsOf(tester, find.text(line).first);
      for (final text in tester.widgetList<Text>(find.text(line))) {
        expect(text.style?.color, colors.onSurfaceVariant);
      }
      expect(find.text(notFoundLabel(de)), findsNothing);

      Finder rowOf(String value) =>
          find.ancestor(of: find.text(value), matching: find.byType(ListTile));
      for (final value in ['0,9 mg/dl', '31 mg/dl']) {
        final row = tester.widget<ListTile>(rowOf(value));
        expect(row.onTap, isNull, reason: value);
        expect(
          find.descendant(of: rowOf(value), matching: find.text(line)),
          findsOneWidget,
          reason: value,
        );
      }
      for (final value in ['4,3 mmol/l', '140 mmol/l']) {
        expect(
          find.descendant(of: rowOf(value), matching: find.text(line)),
          findsNothing,
          reason: value,
        );
      }
    });

    testWidgets('screen readers read the line together with the value', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await openEntryNamed(tester, fastMock(), photoLabIssuer);

      expect(
        tester.getSemantics(find.text('0,9 mg/dl')).label,
        'Kreatinin\n0,9 mg/dl\n$line',
      );
      expect(
        tester.getSemantics(find.text('4,3 mmol/l')).label,
        'Kalium\n4,3 mmol/l',
      );
      semantics.dispose();
    });

    testWidgets('after a correction the grey line goes, only there', (
      tester,
    ) async {
      await openEntryNamed(tester, fastMock(), photoLabIssuer);

      await tapAndSettle(tester, find.byTooltip('Kreatinin korrigieren'));
      await tester.enterText(find.widgetWithText(TextField, 'Wert'), '1,0');
      await tapAndSettle(
        tester,
        find.widgetWithText(FilledButton, 'Speichern'),
      );

      // It is not in the original either, so the entry now waits for a review.
      expect(find.text('Wert korrigiert, erkannt: 0,9'), findsOneWidget);
      expect(find.text(notFoundLabel(de)), findsOneWidget);
      expect(find.text(line), findsOneWidget);
      expect(find.text('4 von 6 Werten im Original gefunden'), findsOneWidget);
      expect(
        find.text('1 weiterer Wert von zwei KI-Modellen gleich gelesen'),
        findsOneWidget,
      );
    });

    testWidgets('a corrected field never claims a match because of the '
        'models', (tester) async {
      final mock = OnlyModelsMock(status: FieldCheckStatus.correctedConfirmed);
      await mock.correct(
        photoLabId,
        const EntryPatch(issuer: Value('Probelabor Nord')),
      );
      await openEntryNamed(tester, mock, 'Probelabor Nord');

      expect(
        find.text('korrigiert, erkannt: Institut Probelabor, Hallein'),
        findsOneWidget,
      );
      expect(find.textContaining('KI-Modell'), findsNothing);
    });

    testWidgets('the explanation has a third point, grey', (tester) async {
      await openEntryNamed(tester, fastMock(), photoLabIssuer);
      await tapAndSettle(tester, find.byTooltip('Was bedeutet der Abgleich?'));

      expect(find.text(pointTitle), findsOneWidget);
      expect(
        find.textContaining('ist aber kein Fund im Original.'),
        findsOneWidget,
      );
      final icon = tester.widget<Icon>(
        find.descendant(
          of: find
              .ancestor(of: find.text(pointTitle), matching: find.byType(Row))
              .first,
          matching: find.byType(Icon),
        ),
      );
      expect(
        icon.color,
        colorsOf(tester, find.text(pointTitle)).onSurfaceVariant,
      );
    });

    testWidgets('an entry without such values shows none of it', (
      tester,
    ) async {
      await openEntryNamed(tester, fastMock(), labIssuer);
      expect(find.textContaining('KI-Modell'), findsNothing);
      await tapAndSettle(tester, find.byTooltip('Was bedeutet der Abgleich?'));
      expect(find.text('So gleicht Lifelog die Werte ab'), findsOneWidget);
      expect(find.textContaining('KI-Modell'), findsNothing);
    });
  });

  group('why an entry waits for a review', () {
    const photoLabIssuer = 'Institut Probelabor';
    const differently =
        'Bitte prüfen: von zwei KI-Modellen nicht gleich gelesen';
    const general = 'Bitte vergleiche die Werte mit dem Original.';
    const sentences = {
      ReviewReasonKind.moreValues:
          'Ein zweites KI-Modell hat noch weitere Werte gelesen. Bitte '
          'vergleiche mit dem Original, ob etwas fehlt.',
      ReviewReasonKind.noSecondReading:
          'Bei Fotos und Scans bitte die Werte selbst mit dem Original '
          'vergleichen.',
      ReviewReasonKind.olderCheck:
          'Dieser Eintrag wurde nach älteren Regeln abgeglichen. Bitte '
          'vergleiche die Werte mit dem Original.',
      ReviewReasonKind.nothingRecognized:
          'Es wurden keine Angaben erkannt. Bitte vergleiche mit dem '
          'Original.',
      ReviewReasonKind.notChecked:
          'Bitte vergleiche die Werte selbst mit dem Original.',
    };

    Finder inCard(String text) => find.descendant(
      of: find.byType(VerificationSummary),
      matching: find.text(text),
    );

    Finder rowOf(String value) =>
        find.ancestor(of: find.text(value), matching: find.byType(ListTile));

    ReasonsMock photoLab(List<ReviewReason>? reasons) =>
        ReasonsMock(photoLabId, reasons);

    for (final MapEntry(key: kind, value: sentence) in sentences.entries) {
      testWidgets('${kind.code}: its sentence in the card, until „Geprüft“', (
        tester,
      ) async {
        await openEntryNamed(
          tester,
          photoLab([ReviewReason(kind)]),
          photoLabIssuer,
        );
        expect(inCard(sentence), findsOneWidget);
        for (final other in sentences.values.where((s) => s != sentence)) {
          expect(find.text(other), findsNothing);
        }
        expect(find.text(general), findsNothing);
        expect(find.text(differently), findsNothing);
        final colors = colorsOf(tester, inCard(sentence));
        expect(cardIcon(tester).icon, Icons.error_outline);
        expect(cardIcon(tester).color, colors.error);

        await tapAndSettle(tester, find.byKey(const Key('markReviewed')));
        expect(find.text(sentence), findsNothing);
        expect(cardIcon(tester).color, colors.primary);
      });
    }

    testWidgets('several reasons: below the headline, in the order of the '
        'backend', (tester) async {
      await openEntryNamed(
        tester,
        photoLab(const [
          ReviewReason(ReviewReasonKind.moreValues),
          ReviewReason(ReviewReasonKind.nothingRecognized),
        ]),
        photoLabIssuer,
      );
      final lines = [
        '4 von 6 Werten im Original gefunden',
        sentences[ReviewReasonKind.moreValues]!,
        sentences[ReviewReasonKind.nothingRecognized]!,
        'Abgleich per Texterkennung im Foto',
      ];
      final tops = [for (final l in lines) tester.getTopLeft(inCard(l)).dy];
      expect(tops, [...tops]..sort());
      expect(tops.toSet(), hasLength(4));
    });

    testWidgets('read differently: all values found, and the row says which '
        'one to check', (tester) async {
      await openEntryNamed(
        tester,
        photoLab(const [
          ReviewReason(ReviewReasonKind.readDifferently, field: 'facts.f1'),
          ReviewReason(ReviewReasonKind.readDifferently, field: 'issuer'),
        ]),
        photoLabIssuer,
      );
      final lines = find.text(differently);
      expect(lines, findsNWidgets(2));
      for (final value in ['4,3 mmol/l', 'Institut Probelabor, Hallein']) {
        expect(
          find.descendant(of: rowOf(value), matching: lines),
          findsOneWidget,
          reason: value,
        );
      }
      final colors = colorsOf(tester, lines.first);
      for (final line in tester.widgetList<Text>(lines)) {
        expect(line.style?.color, colors.error);
      }
      expect(tester.widget<Icon>(iconNextTo(lines.first)).color, colors.error);
      // The card is red too, and has no sentence of its own: the rows say it.
      expect(cardIcon(tester).color, colors.error);
      expect(find.text(general), findsNothing);

      await tapAndSettle(tester, find.byKey(const Key('markReviewed')));
      expect(lines, findsNothing);
      expect(cardIcon(tester).color, colors.primary);
    });

    testWidgets('read differently at a corrected row: below its note', (
      tester,
    ) async {
      final mock = photoLab(const [
        ReviewReason(ReviewReasonKind.readDifferently, field: 'facts.f3'),
      ]);
      await openEntryNamed(tester, mock, photoLabIssuer);
      await tapAndSettle(tester, find.byTooltip('Kreatinin korrigieren'));
      await tester.enterText(find.widgetWithText(TextField, 'Wert'), '1,0');
      await tapAndSettle(
        tester,
        find.widgetWithText(FilledButton, 'Speichern'),
      );

      final row = rowOf('1,0 mg/dl');
      for (final text in [
        'Wert korrigiert, erkannt: 0,9',
        notFoundLabel(de),
        differently,
      ]) {
        expect(
          find.descendant(of: row, matching: find.text(text)),
          findsOneWidget,
          reason: text,
        );
      }
    });

    testWidgets('not compared: the reason of today, then what to do', (
      tester,
    ) async {
      await openEntryNamed(tester, fastMock(), 'Radiologie Beispiel');
      final reason = inCard(
        'Der automatische Abgleich ist auf diesem Server nicht eingerichtet.',
      );
      final request = inCard(sentences[ReviewReasonKind.notChecked]!);
      expect(reason, findsOneWidget);
      expect(request, findsOneWidget);
      expect(
        tester.getTopLeft(request).dy,
        greaterThan(tester.getTopLeft(reason).dy),
      );
    });

    testWidgets('the sample photo: the value and the missing second reading', (
      tester,
    ) async {
      await openEntryNamed(tester, fastMock(), 'Dr. Erika Beispiel');
      expect(find.text(notFoundLabel(de)), findsOneWidget);
      expect(
        inCard(sentences[ReviewReasonKind.noSecondReading]!),
        findsOneWidget,
      );
    });

    // Never without a sentence, and never a crash.
    for (final (name, reasons) in <(String, List<ReviewReason>?)>[
      ('an older backend without the reasons', null),
      ('no reason at all', const []),
      ('an unknown reason', const [ReviewReason(ReviewReasonKind.unknown)]),
      (
        'two unknown reasons, one with a field',
        const [
          ReviewReason(ReviewReasonKind.unknown),
          ReviewReason(ReviewReasonKind.unknown, field: 'facts.f1'),
        ],
      ),
      (
        'a field the entry does not show',
        const [
          ReviewReason(ReviewReasonKind.readDifferently, field: 'facts.f99'),
        ],
      ),
      (
        'a reason about a field without the field',
        const [ReviewReason(ReviewReasonKind.notFound)],
      ),
    ]) {
      testWidgets('$name: one general sentence', (tester) async {
        await openEntryNamed(tester, photoLab(reasons), photoLabIssuer);
        expect(tester.takeException(), isNull);
        expect(inCard(general), findsOneWidget);
        expect(find.text(differently), findsNothing);
        expect(cardIcon(tester).color, colorsOf(tester, inCard(general)).error);
      });
    }

    testWidgets('an entry that needs no review has no such line', (
      tester,
    ) async {
      await openEntryNamed(tester, fastMock(), photoLabIssuer);
      expect(find.text(general), findsNothing);
      for (final sentence in sentences.values) {
        expect(find.text(sentence), findsNothing);
      }
      expect(find.textContaining('Bitte prüfen'), findsNothing);
      await tapAndSettle(tester, find.byTooltip('Was bedeutet der Abgleich?'));
      expect(find.text(differently), findsNothing);
    });

    testWidgets('the explanation has the new line, red', (tester) async {
      await openEntryNamed(
        tester,
        photoLab(const [
          ReviewReason(ReviewReasonKind.readDifferently, field: 'facts.f1'),
        ]),
        photoLabIssuer,
      );
      await tapAndSettle(tester, find.byTooltip('Was bedeutet der Abgleich?'));
      // At the row and in the sheet.
      final titles = find.text(differently);
      expect(titles, findsNWidgets(2));
      expect(
        find.text(
          'Der Wert wurde im Original gefunden, aber ein zweites KI-Modell '
          'hat ihn anders oder gar nicht gelesen. Vergleiche ihn mit dem '
          'Original und korrigiere ihn bei Bedarf.',
        ),
        findsOneWidget,
      );
      expect(
        tester.widget<Icon>(iconNextTo(titles.last)).color,
        colorsOf(tester, titles.last).error,
      );
    });

    testWidgets('screen readers hear the line with its value and the '
        'sentences with the card', (tester) async {
      final semantics = tester.ensureSemantics();
      await openEntryNamed(
        tester,
        photoLab(const [
          ReviewReason(ReviewReasonKind.readDifferently, field: 'facts.f1'),
          ReviewReason(ReviewReasonKind.moreValues),
        ]),
        photoLabIssuer,
      );
      expect(
        tester.getSemantics(find.text('4,3 mmol/l')).label,
        'Kalium\n4,3 mmol/l\n$differently',
      );
      expect(
        tester
            .getSemantics(inCard(sentences[ReviewReasonKind.moreValues]!))
            .label,
        '4 von 6 Werten im Original gefunden\n'
        '${sentences[ReviewReasonKind.moreValues]}\n'
        '2 weitere Werte von zwei KI-Modellen gleich gelesen\n'
        'Abgleich per Texterkennung im Foto',
      );
      semantics.dispose();
    });
  });

  // „Abgleich“ is the automatic comparison, „geprüft“ what the user did.
  group('after the review', () {
    const reviewedLine = 'Von dir geprüft am 04.11.2026';
    const notFoundReviewed = 'Nicht im Original gefunden';

    testWidgets('red before, calm after: the card names the day, a value '
        'that was not found stays named', (tester) async {
      await openEntryNamed(tester, fastMock(), 'Dr. Erika Beispiel');

      final notFound = find.text(notFoundLabel(de));
      expect(notFound, findsOneWidget);
      final colors = colorsOf(tester, notFound);
      expect(cardIcon(tester).color, colors.error);
      expect(find.textContaining('Von dir geprüft'), findsNothing);
      expect(find.text(notFoundReviewed), findsNothing);

      await tapAndSettle(tester, find.byKey(const Key('markReviewed')));

      final reviewed = find.text(reviewedLine);
      expect(reviewed, findsOneWidget);
      expect(tester.widget<Icon>(iconNextTo(reviewed)).icon, Icons.check);
      expect(cardIcon(tester).icon, Icons.fact_check_outlined);
      expect(cardIcon(tester).color, colors.primary);
      // The result of the comparison stays as it is.
      expect(
        find.text('5 von 6 Werten im Original gefunden (83 %)'),
        findsOneWidget,
      );
      // Nothing asks for a check any more.
      expect(find.textContaining('Bitte prüfen'), findsNothing);
      final line = find.text(notFoundReviewed);
      expect(line, findsOneWidget);
      expect(tester.widget<Text>(line).style?.color, colors.onSurfaceVariant);
      expect(
        tester.widget<Icon>(iconNextTo(line)).color,
        colors.onSurfaceVariant,
      );
    });

    testWidgets('an entry that was never compared: both statements side by '
        'side, without a contradiction', (tester) async {
      await openEntryNamed(tester, fastMock(), 'Laborpraxis Nord');
      await tapAndSettle(tester, find.byKey(const Key('markReviewed')));

      expect(find.text('Nicht mit dem Original abgeglichen'), findsOneWidget);
      expect(find.text(reviewedLine), findsOneWidget);
      expect(
        find.text('Dieser Eintrag wurde noch nicht automatisch abgeglichen.'),
        findsOneWidget,
      );
      expect(find.textContaining('nicht geprüft'), findsNothing);
      final colors = colorsOf(tester, find.text(reviewedLine));
      expect(cardIcon(tester).icon, Icons.remove_done);
      expect(cardIcon(tester).color, colors.onSurfaceVariant);
    });

    testWidgets('a correction afterwards: still reviewed, neutral', (
      tester,
    ) async {
      await openEntryNamed(tester, fastMock(), labIssuer);
      await tapAndSettle(tester, find.byTooltip('Hämoglobin korrigieren'));
      await tester.enterText(find.widgetWithText(TextField, 'Wert'), '15,0');
      await tapAndSettle(
        tester,
        find.widgetWithText(FilledButton, 'Speichern'),
      );
      expect(find.text('Von dir geprüft am 03.11.2026'), findsOneWidget);
      expect(
        cardIcon(tester).color,
        colorsOf(tester, find.byType(VerificationSummary)).primary,
      );
    });

    testWidgets('screen readers hear the day with the card, and the neutral '
        'line with the value', (tester) async {
      final semantics = tester.ensureSemantics();
      await openEntryNamed(tester, fastMock(), labIssuer);

      expect(
        tester.getSemantics(find.text('Von dir geprüft am 03.11.2026')).label,
        '5 von 6 Werten im Original gefunden (83 %)\n'
        'Von dir geprüft am 03.11.2026\n'
        'Abgleich mit der Textebene des PDF · 1 Wert korrigiert',
      );
      expect(
        tester.getSemantics(find.text(notFoundReviewed)).label,
        endsWith('\n$notFoundReviewed'),
      );
      semantics.dispose();
    });

    testWidgets('the explanation names the line of the entry', (tester) async {
      await openEntryNamed(tester, fastMock(), 'Dr. Erika Beispiel');
      await tapAndSettle(tester, find.byTooltip('Was bedeutet der Abgleich?'));
      // Behind the sheet and in it.
      expect(find.text(notFoundLabel(de)), findsNWidgets(2));
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();

      await tapAndSettle(tester, find.byKey(const Key('markReviewed')));
      await tapAndSettle(tester, find.byTooltip('Was bedeutet der Abgleich?'));
      final titles = find.text(notFoundReviewed);
      expect(titles, findsNWidgets(2));
      expect(find.text(notFoundLabel(de)), findsNothing);
      for (final icon in tester.widgetList<Icon>(iconNextTo(titles.last))) {
        expect(icon.color, colorsOf(tester, titles.last).onSurfaceVariant);
      }
    });
  });

  group('marks per value', () {
    // Since 16.11. found values carry no mark at all.
    Finder foundMarks() => find.byIcon(Icons.check_circle_outline);
    Finder notFoundLines() => find.text(notFoundLabel(de));

    testWidgets('found: no mark, not found: red line, corrected: hint', (
      tester,
    ) async {
      await openEntryNamed(tester, fastMock(), 'Dr. Erika Beispiel');

      expect(foundMarks(), findsNothing);
      // Pulse: text recognition read „/mln“.
      expect(notFoundLines(), findsOneWidget);

      // „Bitte prüfen“ in red.
      final colors = Theme.of(tester.element(notFoundLines())).colorScheme;
      final line = tester.widget<Text>(notFoundLines());
      expect(line.style?.color, colors.error);
      await tapBack(tester);

      await tester.tap(find.textContaining(labIssuer));
      await tester.pumpAndSettle();
      expect(foundMarks(), findsNothing);
      expect(
        find.text('Wert korrigiert, erkannt: 6,3 · im Original gefunden'),
        findsOneWidget,
      );
    });

    testWidgets('photo and mixed PDF', (tester) async {
      await openEntryNamed(tester, fastMock(), 'Dr. Erika Beispiel');
      // Puls: OCR read „/mln“.
      expect(notFoundLines(), findsOneWidget);
      expect(foundMarks(), findsNothing);
      await tapBack(tester);

      await tester.tap(find.textContaining('Dr. Jonas Muster'));
      await tester.pumpAndSettle();
      // Not checked by the user yet: the red line below the note.
      expect(find.text('Wert korrigiert, erkannt: 2'), findsOneWidget);
      expect(foundMarks(), findsNothing);
      expect(notFoundLines(), findsOneWidget);

      await tapAndSettle(tester, find.byKey(const Key('markReviewed')));
      expect(
        find.text('Wert korrigiert, erkannt: 2 · nicht im Original gefunden'),
        findsOneWidget,
      );
      expect(notFoundLines(), findsNothing);
    });

    testWidgets('unchecked: no marks at all', (tester) async {
      await openEntryNamed(tester, fastMock(), 'Radiologie Beispiel');
      expect(foundMarks(), findsNothing);
      expect(notFoundLines(), findsNothing);
      expect(find.textContaining('im Original gefunden'), findsNothing);
    });

    testWidgets('a correction shows the new result from the response', (
      tester,
    ) async {
      await openEntryNamed(tester, fastMock(), labIssuer);

      await tapAndSettle(tester, find.byTooltip('Hämoglobin korrigieren'));
      await tester.enterText(find.widgetWithText(TextField, 'Wert'), '15,0');
      await tapAndSettle(
        tester,
        find.widgetWithText(FilledButton, 'Speichern'),
      );

      expect(
        find.text(
          'Wert korrigiert, erkannt: 14,2 · nicht im Original gefunden',
        ),
        findsOneWidget,
      );
      expect(foundMarks(), findsNothing);
    });

    testWidgets('back to the recognized value: the hint goes, a mark comes', (
      tester,
    ) async {
      await openEntryNamed(tester, fastMock(), labIssuer);

      await tapAndSettle(tester, find.byTooltip('Leukozyten korrigieren'));
      await tapAndSettle(tester, find.text('Erkannten Wert übernehmen: 6,3'));
      await tapAndSettle(
        tester,
        find.widgetWithText(FilledButton, 'Speichern'),
      );

      expect(find.textContaining('korrigiert, erkannt'), findsNothing);
      // 6,3 is not in the PDF: Leukozyten and CRP are not found. The entry
      // is reviewed already, so the lines are neutral.
      expect(notFoundLines(), findsNothing);
      expect(find.text('Nicht im Original gefunden'), findsNWidgets(2));
      expect(foundMarks(), findsNothing);
      expect(
        find.text('4 von 6 Werten im Original gefunden (67 %)'),
        findsOneWidget,
      );
    });
  });
}

// The entry with the longest texts of the comparison and of the reasons for
// a review, on a phone 360 dp wide at font size 2.0, in every language:
// nothing overflows, and no text is cut off, neither in the card and the
// rows nor in the bar with „Geprüft“ and in the one of „Alle prüfen“. The
// overflow tests do not see a text that ends in „…“. With Android's font,
// see timeline_overflow_test.
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifelog/l10n/app_language.dart';
import 'package:lifelog/l10n/app_localizations.dart';
import 'package:lifelog/model/entry.dart';
import 'package:lifelog/model/verification.dart';
import 'package:lifelog/screens/entry_screen.dart';

import '../helpers.dart';
import 'frame_overflow_test.dart' show useSmallPhone;
import 'routine_overflow_test.dart' show loadRoboto;
import 'timeline_overflow_test.dart'
    show correctedFact, longIssuer, scrollTo, showEntry, showTimeline;

const _widthInDp = 360.0;

/// The entry [id] with long names and values and a row for every line the
/// comparison can put under a value, waiting for a review with every
/// sentence at once; or, not [compared], with the longest sentence why not.
/// Synthetic, like all test data.
class LongestMock extends ReasonsMock {
  LongestMock(String id, {this.compared = true})
    : super(id, compared ? _reasons : _notChecked);

  final bool compared;

  static const _notChecked = [ReviewReason(ReviewReasonKind.notChecked)];
  static const _reasons = [
    ReviewReason(ReviewReasonKind.notFound, field: 'documentDate'),
    ReviewReason(ReviewReasonKind.notFound, field: 'issuer'),
    ReviewReason(ReviewReasonKind.notFound, field: 'facts.x1'),
    ReviewReason(ReviewReasonKind.notFound, field: 'facts.x2'),
    ReviewReason(ReviewReasonKind.readDifferently, field: 'facts.x3'),
    ReviewReason(ReviewReasonKind.moreValues),
    ReviewReason(ReviewReasonKind.noSecondReading),
    ReviewReason(ReviewReasonKind.olderCheck),
    ReviewReason(ReviewReasonKind.nothingRecognized),
    ReviewReason(ReviewReasonKind.unknown),
  ];

  static const _facts = [
    Fact(id: 'x1', name: correctedFact, value: '38', unit: 'U/l'),
    Fact(
      id: 'x2',
      name: 'LDL-Cholesterin (berechnet nach Friedewald-Formel)',
      value: '131',
      unit: 'mg/dl',
    ),
    Fact(
      id: 'x3',
      name: 'Glomeruläre Filtrationsrate (CKD-EPI)',
      value: '>90',
      unit: 'ml/min/1,73m²',
    ),
    Fact(
      id: 'x4',
      name: 'Befundkommentar',
      value: 'Probe leicht hämolytisch, Kalium nur eingeschränkt beurteilbar',
    ),
    Fact(id: 'x5', name: 'Erythrozytensedimentationsrate', value: '12'),
  ];

  static const _checks = {
    'documentDate': (FieldCheckStatus.correctedUnconfirmed, null),
    'issuer': (FieldCheckStatus.correctedUnconfirmed, null),
    'facts.x1': (FieldCheckStatus.correctedUnconfirmed, null),
    'facts.x2': (FieldCheckStatus.unconfirmed, null),
    'facts.x3': (FieldCheckStatus.confirmed, VerificationSource.ocr),
    'facts.x4': (FieldCheckStatus.confirmed, VerificationSource.model),
    'facts.x5': (FieldCheckStatus.correctedConfirmed, VerificationSource.ocr),
  };

  static const _recognized = {
    'documentDate': '2026-05-21',
    'issuer': 'Medizinisches Versorgungszentrum für Labordiagnostik',
    'facts.x1.value': 'nicht eindeutig lesbar, 38 oder 83',
    'facts.x1.unit': null,
    'facts.x5.value': '21',
  };

  @override
  Future<Entry> getEntry(String id) async => _long(await super.getEntry(id));

  @override
  Future<Entry> reviewEntry(String id) async =>
      _long(await super.reviewEntry(id));

  Entry _long(Entry e) => e.id != id
      ? e
      : Entry(
          id: e.id,
          module: e.module,
          type: e.type,
          documentDate: e.documentDate,
          importedAt: e.importedAt,
          issuer: longIssuer,
          status: e.status,
          statusKnown: e.statusKnown,
          needsReview: e.needsReview,
          reviewReasons: e.reviewReasons,
          reviewedAt: e.reviewedAt,
          fileName: e.fileName,
          fullText: e.fullText,
          facts: _facts,
          file: e.file,
          corrections: [
            for (final MapEntry(:key, :value) in _recognized.entries)
              Correction(
                field: key,
                recognized: value,
                corrected: 'x',
                correctedAt: DateTime.utc(2026, 11, 4, 9),
              ),
          ],
          verification: Verification(
            status: compared
                ? VerificationStatus.checked
                : VerificationStatus.unchecked,
            reason: compared ? null : VerificationReason.tooManyPages,
            source: compared ? VerificationSource.mixed : null,
            engine: null,
            checkedAt: null,
            confirmed: compared ? 3 : 0,
            corrected: compared ? 4 : 0,
            total: compared ? 7 : 0,
            matchPercent: compared ? 43 : null,
            fields: [
              if (compared)
                for (final MapEntry(key: field, value: (status, source))
                    in _checks.entries)
                  FieldCheck(
                    field: field,
                    status: status,
                    source: source,
                    confidence: null,
                    locations: const [],
                  ),
            ],
          ),
        );
}

/// The texts of the entry that are cut off: shortened with „…“, less high
/// than their lines, or beyond the edge of the screen. A long word that wraps
/// in the middle is all there. The title at the top has one line on purpose
/// and is left out.
Set<String> cutOff(WidgetTester tester) {
  final title = find
      .descendant(of: find.byType(AppBar), matching: find.byType(RichText))
      .evaluate()
      .toSet();
  final cut = <String>{};
  for (final element
      in find
          .descendant(
            of: find.byType(EntryScreen),
            matching: find.byType(RichText),
          )
          .evaluate()) {
    if (title.contains(element)) continue;
    final box = element.renderObject! as RenderParagraph;
    final rect = box.localToGlobal(Offset.zero) & box.size;
    final height = box.getMaxIntrinsicHeight(box.size.width);
    final why = [
      if (box.didExceedMaxLines) 'shortened',
      if (box.size.height < height) 'needs a height of $height',
      if (rect.left < 0 || rect.right > _widthInDp) 'beyond the edge',
    ];
    if (why.isNotEmpty) {
      cut.add('${box.text.toPlainText()}: $rect, ${why.join("; ")}');
    }
  }
  return cut;
}

/// Nothing overflows and no text is cut off, from the top of the entry to
/// its end.
Future<void> expectAllReadable(WidgetTester tester) async {
  final position = tester
      .state<ScrollableState>(
        find
            .descendant(
              of: find.byType(EntryScreen),
              matching: find.byType(Scrollable),
            )
            .first,
      )
      .position;
  position.jumpTo(0);
  await tester.pumpAndSettle();
  while (true) {
    expect(tester.takeException(), isNull);
    expect(cutOff(tester), isEmpty);
    if (position.pixels >= position.maxScrollExtent) return;
    position.jumpTo(
      min(
        position.pixels + position.viewportDimension / 2,
        position.maxScrollExtent,
      ),
    );
    await tester.pumpAndSettle();
  }
}

void main() {
  setUpAll(loadRoboto);

  for (final locale in AppLocalizations.supportedLocales) {
    final l = appLocalizationsFor(locale);

    group('${l.localeName}, font size 2.0:', () {
      testWidgets('the longest card and rows, before and after „Geprüft“', (
        tester,
      ) async {
        useSmallPhone(tester, 2.0);
        await showEntry(tester, l, photoLabId, mock: LongestMock(photoLabId));
        expect(find.text(l.entryMarkReviewed), findsOneWidget);
        await scrollTo(tester, find.text(l.verificationReadDifferentlyLabel));
        await expectAllReadable(tester);

        await tester.tap(find.byKey(const Key('markReviewed')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('markReviewed')), findsNothing);
        await expectAllReadable(tester);
      });

      testWidgets('not compared, before and after „Geprüft“', (tester) async {
        useSmallPhone(tester, 2.0);
        await showEntry(
          tester,
          l,
          photoLabId,
          mock: LongestMock(photoLabId, compared: false),
        );
        await scrollTo(tester, find.text(l.reviewReasonNotChecked));
        await expectAllReadable(tester);

        await tester.tap(find.byKey(const Key('markReviewed')));
        await tester.pumpAndSettle();
        await expectAllReadable(tester);
      });

      testWidgets('in „Alle prüfen“', (tester) async {
        useSmallPhone(tester, 2.0);
        final first = (await fastMock().listEntries(module: 'health'))
            .firstWhere((e) => e.needsOpenReview);
        await showTimeline(tester, l, mock: LongestMock(first.id));
        await tester.tap(find.byKey(const Key('reviewAll')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('seriesSkip')), findsOneWidget);
        await scrollTo(tester, find.text(l.reviewReasonMoreValues));
        await expectAllReadable(tester);
      });
    });

    for (final width in [360.0, 320.0]) {
      for (final scale in [1.0, 1.3, 2.0, 3.0]) {
        testWidgets('${l.localeName}, $width dp, font size $scale: '
            '„Verwerfen“ and „Speichern“ in full, as wide as each other', (
          tester,
        ) async {
          useSmallPhone(tester, scale, width: width);
          await showEntry(tester, l, labReportId, review: true);
          expect(tester.takeException(), isNull);

          final discard = tester.getRect(
            find.byKey(const Key('reviewDiscard')),
          );
          final save = tester.getRect(find.byKey(const Key('reviewSave')));
          expect(save.width, discard.width);
          for (final label in [l.entryDiscard, l.commonSave]) {
            final text = tester.renderObject<RenderParagraph>(find.text(label));
            expect(text.didExceedMaxLines, isFalse, reason: label);
            expect(
              text.size.height,
              text.getMaxIntrinsicHeight(double.infinity),
              reason: '$label on one line',
            );
          }
          if (scale == 1.0) {
            expect(save.top, discard.top, reason: 'side by side');
            expect(save.left, greaterThan(discard.right));
          }
          if (scale == 3.0) {
            expect(save.top, greaterThan(discard.bottom), reason: 'below');
            expect(save.left, discard.left);
          }
        });
      }
    }

    for (final scale in [1.0, 1.3, 2.0, 3.0]) {
      testWidgets('${l.localeName}, font size $scale: both buttons of „Alle '
          'prüfen“ in full, as wide as each other', (tester) async {
        useSmallPhone(tester, scale);
        await showTimeline(tester, l);
        await tester.tap(find.byKey(const Key('reviewAll')));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        final skip = tester.getRect(find.byKey(const Key('seriesSkip')));
        final checked = tester.getRect(find.byKey(const Key('markReviewed')));
        expect(checked.width, skip.width);
        for (final label in [l.entrySkip, l.entryMarkReviewed]) {
          final text = tester.renderObject<RenderParagraph>(find.text(label));
          expect(text.didExceedMaxLines, isFalse, reason: label);
          expect(
            text.size.height,
            text.getMaxIntrinsicHeight(double.infinity),
            reason: '$label on one line',
          );
        }
        if (scale == 1.0) {
          expect(checked.top, skip.top, reason: 'side by side');
          expect(checked.left, greaterThan(skip.right));
        }
        if (scale == 2.0) {
          // „Überspringen“ needs more than its half of the bar, „Skip“ and
          // „Checked“ do not.
          if (l.localeName == 'de') {
            expect(checked.top, greaterThan(skip.bottom), reason: 'below');
            expect(checked.left, skip.left);
          } else {
            expect(checked.top, skip.top);
          }
        }
      });
    }
  }
}

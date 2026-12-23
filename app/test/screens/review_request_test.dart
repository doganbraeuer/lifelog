// The promise of `reviewReasons` (docs/API.md, section 2): an entry never
// asks for a review without a word. For every reason with every kind of row
// it can stand at: while the entry waits for a review, a text says what to
// check, at the row or in the card, and after „Geprüft“ nothing asks any
// more. In every language, also for screen readers.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifelog/l10n/app_language.dart';
import 'package:lifelog/l10n/app_localizations.dart';
import 'package:lifelog/model/entry.dart';
import 'package:lifelog/model/verification.dart';
import 'package:lifelog/screens/entry_screen.dart';
import 'package:lifelog/screens/verification_view.dart';

import '../helpers.dart';
import 'timeline_overflow_test.dart' show showEntry;

/// The word with which a text of the app asks for something, per language.
/// The photo lab report itself does not have it.
final asking = {
  'de': RegExp(r'\bbitte\b', caseSensitive: false),
  'en': RegExp(r'\bplease\b', caseSensitive: false),
};

/// A row a reason about one field can stand at.
class RowCase {
  const RowCase(
    this.name,
    this.field,
    this.value, [
    this.corrections = const {},
  ]);

  final String name;

  /// As in `verification.fields`.
  final String field;

  /// The value as the photo lab report shows it, per language.
  final String Function(String language) value;

  /// The corrected fields with what was recognized at first.
  final Map<String, String?> corrections;
}

String _fact(String language) => '4,3 mmol/l';
String _issuer(String language) => 'Institut Probelabor, Hallein';
String _date(String language) =>
    language == 'de' ? '12.05.2026' : 'May 12, 2026';

const rows = [
  RowCase('a detail', 'facts.f1', _fact),
  RowCase('the document date', 'documentDate', _date),
  RowCase('the issuer', 'issuer', _issuer),
  RowCase('a detail, value corrected', 'facts.f1', _fact, {
    'facts.f1.value': '4,8',
  }),
  RowCase('a detail, unit corrected', 'facts.f1', _fact, {
    'facts.f1.unit': 'mg/dl',
  }),
  RowCase('a detail, value and unit corrected', 'facts.f1', _fact, {
    'facts.f1.value': '4,8',
    'facts.f1.unit': null,
  }),
  RowCase('the document date, corrected', 'documentDate', _date, {
    'documentDate': '2026-05-21',
  }),
  RowCase('the issuer, corrected', 'issuer', _issuer, {'issuer': 'Probe'}),
  RowCase('the issuer, nothing recognized', 'issuer', _issuer, {
    'issuer': null,
  }),
];

/// The note of each corrected row.
final notes = <String, String Function(AppLocalizations l)>{
  'a detail, value corrected': (l) => l.entryCorrected('value', '4,8'),
  'a detail, unit corrected': (l) => l.entryCorrected('unit', 'mg/dl'),
  'a detail, value and unit corrected': (l) => [
    l.entryCorrected('value', '4,8'),
    l.entryCorrectedNothing('unit'),
  ].join('\n'),
  'the document date, corrected': (l) => l.entryCorrected(
    'other',
    l.localeName == 'de' ? '21.05.2026' : 'May 21, 2026',
  ),
  'the issuer, corrected': (l) => l.entryCorrected('other', 'Probe'),
  'the issuer, nothing recognized': (l) => l.entryCorrectedNothing('other'),
};

/// The photo lab report waiting for a review because of [kind], as the
/// backend would send it: with the result of the comparison that belongs to
/// the reason, at [row] if it is about one field. „Geprüft“ ends it.
class RequestMock extends ReasonsMock {
  RequestMock(this.kind, {this.row, this.unchecked})
    : super(photoLabId, [ReviewReason(kind, field: row?.field)]);

  final ReviewReasonKind kind;
  final RowCase? row;

  /// Why the entry was not compared, for `not_checked`.
  final VerificationReason? unchecked;

  @override
  Future<Entry> getEntry(String id) async => _asSent(await super.getEntry(id));

  @override
  Future<Entry> reviewEntry(String id) async =>
      _asSent(await super.reviewEntry(id));

  Entry _asSent(Entry e) {
    if (e.id != photoLabId) return e;
    final empty = kind == ReviewReasonKind.nothingRecognized;
    return Entry(
      id: e.id,
      module: e.module,
      type: e.type,
      documentDate: empty ? null : e.documentDate,
      importedAt: e.importedAt,
      issuer: empty ? null : e.issuer,
      status: e.status,
      statusKnown: e.statusKnown,
      needsReview: e.needsReview,
      reviewReasons: e.reviewReasons,
      reviewedAt: e.reviewedAt,
      fileName: e.fileName,
      fullText: e.fullText,
      facts: empty ? const [] : e.facts,
      file: e.file,
      corrections: [
        for (final MapEntry(key: field, value: recognized)
            in (row?.corrections ?? const <String, String?>{}).entries)
          Correction(
            field: field,
            recognized: recognized,
            corrected: 'x',
            correctedAt: DateTime.utc(2026, 11, 4, 9),
          ),
      ],
      verification: _verification(e, empty: empty),
    );
  }

  Verification _verification(Entry e, {required bool empty}) {
    if (kind == ReviewReasonKind.notChecked) {
      return Verification(
        status: VerificationStatus.unchecked,
        reason: unchecked,
        source: null,
        engine: null,
        checkedAt: null,
        confirmed: 0,
        corrected: 0,
        total: 0,
        matchPercent: null,
        fields: const [],
      );
    }
    final corrected = row?.corrections.isNotEmpty ?? false;
    final notFound = kind == ReviewReasonKind.notFound;
    final fields = [
      if (!empty)
        for (final field in [
          'documentDate',
          'issuer',
          for (final fact in e.facts) 'facts.${fact.id}',
        ])
          FieldCheck(
            field: field,
            status: field != row?.field
                ? FieldCheckStatus.confirmed
                : switch ((notFound, corrected)) {
                    (true, true) => FieldCheckStatus.correctedUnconfirmed,
                    (true, false) => FieldCheckStatus.unconfirmed,
                    (false, true) => FieldCheckStatus.correctedConfirmed,
                    (false, false) => FieldCheckStatus.confirmed,
                  },
            source: notFound && field == row?.field
                ? null
                : VerificationSource.ocr,
            confidence: null,
            locations: const [],
          ),
    ];
    final found = fields.where((f) => f.status.isFound).length;
    return Verification(
      status: VerificationStatus.checked,
      reason: null,
      source: kind == ReviewReasonKind.olderCheck
          ? VerificationSource.pdfText
          : VerificationSource.ocr,
      engine: null,
      checkedAt: null,
      confirmed: found,
      corrected: corrected ? 1 : 0,
      total: fields.length,
      matchPercent: empty ? null : (found * 100 / fields.length).round(),
      fields: fields,
    );
  }
}

/// The texts of the entry (all but its title bar) that match [pattern], in
/// [within] if given.
List<String> textsWith(WidgetTester tester, RegExp pattern, [Finder? within]) =>
    [
      for (final text in tester.widgetList<Text>(
        find.descendant(
          of: within ?? find.byType(EntryScreen),
          matching: find.byType(Text),
        ),
      ))
        if (text.data case final data? when pattern.hasMatch(data)) data,
    ];

Finder rowOf(String value) =>
    find.ancestor(of: find.text(value), matching: find.byType(ListTile));

void main() {
  /// Opens the entry of [mock], checks that it asks in [place], also for a
  /// screen reader, and that nothing asks after „Geprüft“.
  Future<void> asksUntilReviewed(
    WidgetTester tester,
    AppLocalizations l,
    RequestMock mock,
    Finder Function() place,
  ) async {
    final semantics = tester.ensureSemantics();
    useLargeScreen(tester);
    await showEntry(tester, l, photoLabId, mock: mock);
    final asks = asking[l.localeName]!;

    final texts = textsWith(tester, asks, place());
    expect(texts, isNotEmpty, reason: 'It waits for a review without a word');
    for (final text in texts) {
      expect(
        tester
            .getSemantics(
              find.descendant(of: place(), matching: find.text(text)).first,
            )
            .label,
        contains(text),
      );
    }
    // Only there: the entry has no other reason.
    expect(textsWith(tester, asks), hasLength(texts.length));

    await tester.tap(find.byKey(const Key('markReviewed')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('markReviewed')), findsNothing);
    expect(textsWith(tester, asks), isEmpty);
    expect(find.semantics.byLabel(asks), findsNothing);
    semantics.dispose();
  }

  for (final locale in AppLocalizations.supportedLocales) {
    final language = locale.languageCode;
    final l = appLocalizationsFor(locale);

    group('$language: asks until „Geprüft“:', () {
      for (final kind in ReviewReasonKind.values) {
        switch (kind) {
          case ReviewReasonKind.notFound || ReviewReasonKind.readDifferently:
            // The backend never sends read_differently for a corrected
            // field; the app would still say it.
            for (final row in rows) {
              testWidgets('${kind.code}, ${row.name}', (tester) async {
                await asksUntilReviewed(
                  tester,
                  l,
                  RequestMock(kind, row: row),
                  () => rowOf(row.value(language)),
                );
              });
            }
          case ReviewReasonKind.notChecked:
            for (final reason in [...VerificationReason.values, null]) {
              testWidgets('${kind.code}, ${reason?.name}', (tester) async {
                await asksUntilReviewed(
                  tester,
                  l,
                  RequestMock(kind, unchecked: reason),
                  () => find.byType(VerificationSummary),
                );
              });
            }
          case ReviewReasonKind.moreValues ||
              ReviewReasonKind.noSecondReading ||
              ReviewReasonKind.olderCheck ||
              ReviewReasonKind.nothingRecognized ||
              ReviewReasonKind.unknown:
            testWidgets(
              kind == ReviewReasonKind.unknown ? 'unknown' : kind.code,
              (tester) async {
                await asksUntilReviewed(
                  tester,
                  l,
                  RequestMock(kind),
                  () => find.byType(VerificationSummary),
                );
              },
            );
        }
      }
    });

    group('$language: corrected, but not found in the original:', () {
      for (final row in rows.where((r) => r.corrections.isNotEmpty)) {
        testWidgets('${row.name}: the note and the red line, after „Geprüft“ '
            'only the note', (tester) async {
          final semantics = tester.ensureSemantics();
          useLargeScreen(tester);
          await showEntry(
            tester,
            l,
            photoLabId,
            mock: RequestMock(ReviewReasonKind.notFound, row: row),
          );
          final value = row.value(language);
          final note = notes[row.name]!(l);
          final request = notFoundLabel(l);
          final colors = Theme.of(tester.element(rowOf(value))).colorScheme;
          Finder inRow(String text) =>
              find.descendant(of: rowOf(value), matching: find.text(text));
          Color? colorOf(String text) =>
              tester.widget<Text>(inRow(text)).style?.color;

          expect(colorOf(note), colors.tertiary);
          expect(colorOf(request), colors.error);
          expect(
            tester.getTopLeft(inRow(request)).dy,
            greaterThanOrEqualTo(tester.getBottomLeft(inRow(note)).dy),
          );
          expect(
            tester.getSemantics(find.text(value)).label,
            endsWith('\n$value\n$note\n$request'),
          );

          await tester.tap(find.byKey(const Key('markReviewed')));
          await tester.pumpAndSettle();
          final reviewed = l.entryCorrectedNotFound(note);
          expect(colorOf(reviewed), colors.tertiary);
          expect(find.text(request), findsNothing);
          expect(find.text(l.verificationNotFoundReviewed), findsNothing);
          expect(
            tester.getSemantics(find.text(value)).label,
            endsWith('\n$value\n$reviewed'),
          );
          semantics.dispose();
        });
      }
    });
  }
}

// Timeline, entry, verification and the correction dialogs on a small phone
// with large text, in every language: nothing overflows (see
// frame_overflow_test). Each case is reached the way the app gets there, so
// that an overflow is reported where it is.
//
// With Android's font instead of the one of flutter_test, like
// routine_overflow_test: its letters are squares and about twice as wide,
// so these screens would overflow only in the test.
import 'dart:async';
import 'dart:convert';

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifelog/api/api_exception.dart';
import 'package:lifelog/api/mock_api_client.dart';
import 'package:lifelog/l10n/app_language.dart';
import 'package:lifelog/l10n/app_localizations.dart';
import 'package:lifelog/model/entry.dart';
import 'package:lifelog/model/entry_patch.dart';
import 'package:lifelog/model/kind.dart';
import 'package:lifelog/model/plain_date.dart';
import 'package:lifelog/model/series.dart';
import 'package:lifelog/model/verification.dart';
import 'package:lifelog/screens/entry_screen.dart';
import 'package:lifelog/screens/timeline_screen.dart';
import 'package:lifelog/screens/verification_view.dart';

import '../helpers.dart';
import '../l10n/timeline_language_test.dart' show LimitAfterOneRetryMock;
import 'background_timeline_test.dart'
    show CountingMock, FirstEntryMock, uploadInBackground;
import 'frame_overflow_test.dart' show scrollToEnd, useSmallPhone;
import 'routine_overflow_test.dart' show loadRoboto, tap;
import 'series_screen_test.dart' show SeriesMock, point;

/// A screen and how to show it with the texts of a language.
class TimelineCase {
  const TimelineCase(this.name, this.show);

  final String name;
  final Future<void> Function(WidgetTester tester, AppLocalizations l) show;
}

/// An issuer as long as they come: document content, never translated.
const longIssuer =
    'Medizinisches Versorgungszentrum für Labordiagnostik und '
    'Mikrobiologie Dr. Erika Beispiel-Musterfrau und Kollegen GmbH, '
    'Standort Salzburg-Lehen';

/// A detail with a long name whose value and unit were corrected.
const correctedFact = 'Gamma-Glutamyltransferase (GGT) im Serum';

/// The lab report with [longIssuer] and twelve details: long names and
/// values, value and unit corrected, values not found in the original. It
/// asks for a review. Synthetic, like all test data.
class CrowdedMock extends CountingMock {
  CrowdedMock() : super(backgroundDelay: Duration.zero);

  /// The long issuer as a correction, so that the timeline shows it too.
  Future<void> prepare() =>
      correct(labReportId, const EntryPatch(issuer: Value(longIssuer)));

  @override
  Future<Entry> getEntry(String id) async {
    final entry = await super.getEntry(id);
    return id == labReportId ? _crowded(entry) : entry;
  }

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
      name: 'Thyreoidea-stimulierendes Hormon basal',
      value: '2,14',
      unit: 'µIU/ml',
    ),
    Fact(
      id: 'x5',
      name: 'Befundkommentar',
      value: 'Probe leicht hämolytisch, Kalium nur eingeschränkt beurteilbar',
    ),
    Fact(
      id: 'x6',
      name: 'Urinstatus',
      value:
          'Leukozyten negativ, Nitrit negativ, Protein negativ, '
          'Glukose negativ',
    ),
    Fact(
      id: 'x7',
      name: 'Erythrozytensedimentationsrate',
      value: '12',
      unit: 'mm/h',
    ),
    Fact(
      id: 'x8',
      name: 'HbA1c (IFCC-standardisiert)',
      value: '38',
      unit: 'mmol/mol',
    ),
  ];

  static FieldCheck _check(String id, FieldCheckStatus status) => FieldCheck(
    field: 'facts.$id',
    status: status,
    source: VerificationSource.pdfText,
    confidence: null,
    locations: const [],
  );

  Entry _crowded(Entry e) {
    final at = DateTime.utc(2026, 11, 4, 9);
    final checks = [
      _check('x1', FieldCheckStatus.correctedUnconfirmed),
      _check('x2', FieldCheckStatus.unconfirmed),
      _check('x3', FieldCheckStatus.unconfirmed),
      _check('x4', FieldCheckStatus.correctedConfirmed),
      for (final id in ['x5', 'x6', 'x7', 'x8'])
        _check(id, FieldCheckStatus.confirmed),
    ];
    final old = e.verification;
    final confirmed = old.confirmed + 5;
    final total = old.total + checks.length;
    return Entry(
      id: e.id,
      module: e.module,
      type: e.type,
      documentDate: e.documentDate,
      importedAt: e.importedAt,
      issuer: e.issuer,
      documentDateSource: e.documentDateSource,
      status: e.status,
      statusKnown: e.statusKnown,
      error: e.error,
      needsReview: true,
      fileName: e.fileName,
      fullText: e.fullText,
      facts: [...e.facts, ..._facts],
      file: e.file,
      corrections: [
        ...e.corrections,
        Correction(
          field: 'facts.x1.value',
          recognized: '83',
          corrected: '38',
          correctedAt: at,
        ),
        Correction(
          field: 'facts.x1.unit',
          recognized: 'U/ml',
          corrected: 'U/l',
          correctedAt: at,
        ),
        Correction(
          field: 'facts.x4.value',
          recognized: null,
          corrected: '2,14',
          correctedAt: at,
        ),
      ],
      verification: Verification(
        status: old.status,
        reason: old.reason,
        source: old.source,
        engine: old.engine,
        checkedAt: old.checkedAt,
        confirmed: confirmed,
        corrected: old.corrected + 2,
        total: total,
        matchPercent: (confirmed * 100 / total).round(),
        fields: [...old.fields, ...checks],
      ),
    );
  }
}

/// The app in the language of [l] on the timeline of health. [afterStart]
/// runs once the app has started, before the timeline loads. Spinners are
/// still icons, so that it can settle while entries are read.
Future<void> showTimeline(
  WidgetTester tester,
  AppLocalizations l, {
  MockApiClient? mock,
  void Function()? afterStart,
}) async {
  turnOffAnimations(tester);
  await tester.pumpWidget(
    testApp(
      mock ?? fastMock(),
      displaySettingsStore: MemoryDisplaySettingsStore(
        jsonEncode({'iconSize': 'normal', 'language': l.localeName}),
      ),
    ),
  );
  await tester.pumpAndSettle();
  afterStart?.call();
  await tester.tap(find.text(l.moduleHealth));
  await tester.pumpAndSettle();
  expect(find.byType(TimelineScreen), findsOneWidget);
}

/// The entry [id] as a tap on its row opens it; [review] as right after an
/// upload.
Future<void> showEntry(
  WidgetTester tester,
  AppLocalizations l,
  String id, {
  MockApiClient? mock,
  bool review = false,
}) async {
  await showTimeline(tester, l, mock: mock);
  unawaited(
    tester
        .state<TimelineScreenState>(find.byType(TimelineScreen))
        .openEntry(id, review: review),
  );
  await tester.pumpAndSettle();
  expect(find.byType(EntryScreen), findsOneWidget);
}

/// Scrolls the entry until [finder] is laid out.
Future<void> scrollTo(WidgetTester tester, Finder finder) =>
    tester.scrollUntilVisible(
      finder,
      200,
      scrollable: find
          .descendant(
            of: find.byType(EntryScreen),
            matching: find.byType(Scrollable),
          )
          .first,
    );

/// The sample data with type, document date and a unit of the lab report
/// corrected.
Future<MockApiClient> correctedMock() async {
  final mock = fastMock();
  await mock.correct(
    labReportId,
    EntryPatch(
      type: 'doctor_letter',
      documentDate: Value(PlainDate(2026, 10, 15)),
      facts: const [FactPatch('f2', unit: Value('g/l'))],
    ),
  );
  return mock;
}

/// The crowded lab report, with the long issuer set.
Future<CrowdedMock> crowdedMock() async {
  final mock = CrowdedMock();
  await mock.prepare();
  return mock;
}

const longType = 'Impfung und Auffrischung laut Impfpass';

/// The backend calls one type [longType].
class LongTypeMock extends MockApiClient {
  LongTypeMock()
    : super(
        delay: Duration.zero,
        uploadDelay: Duration.zero,
        clock: () => mockNow,
      ) {
    useToken(signInForTest('admin'));
  }

  @override
  Future<List<Kind>> listKinds({required String module}) async => const [
    Kind(id: 'lab_report', name: 'Laborbefund', icon: 'lab', fields: []),
    Kind(id: 'prescription', name: longType, icon: 'syringe', fields: []),
  ];
}

/// Six-digit counts give the value axis a wider label than blood pressure.
Future<void> showValues(WidgetTester tester, AppLocalizations l) async {
  final counts = Series(
    key: 'thrombozyten|/µl',
    name: 'Thrombozyten',
    unit: '/µl',
    points: [
      point('2026-03-01', '180000', unit: '/µl', number: 180000),
      point('2026-10-14', '250000', unit: '/µl', number: 250000),
    ],
  );
  await showTimeline(tester, l, mock: SeriesMock([counts]));
  await tap(
    tester,
    find.descendant(
      of: find.byType(NavigationBar),
      matching: find.text(l.navSeries),
    ),
  );
  expect(find.text('Thrombozyten (/µl)'), findsOneWidget);
}

final cases = [
  TimelineCase('Values: list', showValues),
  TimelineCase('Values: none yet', (tester, l) async {
    await showTimeline(tester, l, mock: SeriesMock(const []));
    await tap(
      tester,
      find.descendant(
        of: find.byType(NavigationBar),
        matching: find.text(l.navSeries),
      ),
    );
    final text = tester.renderObject<RenderParagraph>(
      find.text(l.seriesEmptyText),
    );
    expect(text.didExceedMaxLines, isFalse);
  }),
  TimelineCase('Values: detail with wide axis labels', (tester, l) async {
    await showValues(tester, l);
    await tap(tester, find.text('Thrombozyten (/µl)'));
    final chart = find.byType(LineChart);
    final dates = find.descendant(
      of: chart,
      matching: find.byType(SideTitleWidget),
    );
    expect(dates, findsNWidgets(2));
    final first = tester.getRect(
      find.descendant(of: dates.first, matching: find.byType(Text)),
    );
    final last = tester.getRect(
      find.descendant(of: dates.last, matching: find.byType(Text)),
    );
    expect(
      first.overlaps(last),
      isFalse,
      reason: 'Date labels: $first and $last',
    );
    if (tester.platformDispatcher.textScaleFactor < 2) {
      expect(first.top, last.top, reason: 'Both dates fit on one row');
    }
    final labels = find.descendant(of: chart, matching: find.byType(Text));
    expect(labels, findsWidgets);
    // A clipped label need not cause a Flutter overflow exception.
    final clipped = <String>[];
    for (final text in tester.widgetList<Text>(labels)) {
      final box = tester.renderObject<RenderBox>(find.byWidget(text));
      final width = box.getMaxIntrinsicWidth(double.infinity);
      final height = box.getMaxIntrinsicHeight(double.infinity);
      if (box.size.width < width || box.size.height < height) {
        clipped.add('${text.data}: ${box.size} needs ${Size(width, height)}');
      }
    }
    expect(clipped, isEmpty);
  }),
  TimelineCase('timeline: both buttons, a long issuer', (tester, l) async {
    final mock = await crowdedMock();
    await uploadInBackground(mock, 'modelerror1.pdf');
    await uploadInBackground(mock, 'modelerror2.pdf');
    await showTimeline(tester, l, mock: mock);
    expect(find.byKey(const Key('reviewAll')), findsOneWidget);
    expect(find.text(l.timelineRetryAll(2)), findsOneWidget);
    // The row with the long issuer is further down: scrollToEnd lays it out.
  }),
  TimelineCase('timeline: sort menu, then by date added', (tester, l) async {
    await showTimeline(tester, l);
    await tester.tap(find.byTooltip(l.timelineSortBy));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.tap(find.text(l.timelineSortImportedAt));
    await tester.pumpAndSettle();
    expect(find.text(l.timelineSortLine('importedAt', 'desc')), findsOneWidget);
  }),
  TimelineCase('timeline: types to choose from', (tester, l) async {
    final mock = fastMock(withKinds: true, language: () => l.localeName);
    await showTimeline(tester, l, mock: mock);
    await tap(tester, find.text(l.timelineAllTypes));
    expect(find.text(l.timelineFilterTitle), findsOneWidget);
  }),
  TimelineCase('timeline: one type with a long name', (tester, l) async {
    await showTimeline(tester, l, mock: LongTypeMock());
    await tap(tester, find.text(l.timelineAllTypes));
    await tap(tester, find.text(l.timelineTypeCount(longType, 1)));
    expect(find.text(longType), findsNWidgets(2));
  }),
  TimelineCase('timeline: empty', (tester, l) async {
    await showTimeline(tester, l, mock: fastMock(withSampleData: false));
    expect(find.text(l.timelineEmptyText), findsOneWidget);
  }),
  TimelineCase('timeline: error', (tester, l) async {
    final mock = fastMock();
    // Only after the start, or GET /me fails first.
    await showTimeline(
      tester,
      l,
      mock: mock,
      afterStart: () => mock.simulateError = true,
    );
    expect(find.text(l.commonTryAgain), findsOneWidget);
  }),
  TimelineCase('timeline: message, stopped by the daily limit', (
    tester,
    l,
  ) async {
    final mock = LimitAfterOneRetryMock();
    await uploadInBackground(mock, 'modelerror1.pdf');
    await uploadInBackground(mock, 'modelerror2.pdf');
    await showTimeline(tester, l, mock: mock);
    await tester.tap(find.byKey(const Key('retryAll')));
    await tester.pumpAndSettle();
    expect(find.byType(SnackBar), findsOneWidget);
  }),
  TimelineCase('entry: read, with corrections', (tester, l) async {
    await showEntry(tester, l, labReportId, mock: await correctedMock());
  }),
  TimelineCase('entry: long issuer and twelve details', (tester, l) async {
    await showEntry(tester, l, labReportId, mock: await crowdedMock());
    await tester.scrollUntilVisible(
      find.text(longIssuer),
      200,
      scrollable: find
          .descendant(
            of: find.byType(EntryScreen),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    expect(find.text(l.entryMarkReviewed), findsOneWidget);
  }),
  TimelineCase('entry: right after an upload', (tester, l) async {
    await showEntry(
      tester,
      l,
      labReportId,
      mock: await crowdedMock(),
      review: true,
    );
    expect(find.text(l.entryReviewNotice), findsOneWidget);
    expect(find.text(l.entryDiscard), findsOneWidget);
  }),
  TimelineCase('entry: in a series', (tester, l) async {
    await showTimeline(tester, l, mock: await crowdedMock());
    await tester.tap(find.byKey(const Key('reviewAll')));
    await tester.pumpAndSettle();
    expect(find.text(l.entrySkip), findsOneWidget);
  }),
  TimelineCase('the series of checks: an entry that cannot be loaded', (
    tester,
    l,
  ) async {
    final mock = FirstEntryMock();
    mock.blocked = (await mock.waitingIds()).first;
    mock.error = const ApiException(
      httpStatus: 404,
      code: ErrorCode.entryNotFound,
      message: '',
    );
    await showTimeline(tester, l, mock: mock);
    await tester.tap(find.byKey(const Key('reviewAll')));
    await tester.pumpAndSettle();
    expect(find.text(l.commonTryAgain), findsOneWidget);
    expect(find.text(l.entrySkip), findsOneWidget);
  }),
  TimelineCase('entry: processing', (tester, l) async {
    final mock = fastMock(backgroundDelay: const Duration(hours: 1));
    final entry = await mock.upload(
      testPdf('befund_mit_einem_sehr_langen_dateinamen_2026.pdf').bytes,
      'befund_mit_einem_sehr_langen_dateinamen_2026.pdf',
      module: 'health',
      background: true,
    );
    await showEntry(tester, l, entry.id, mock: mock);
    expect(find.text(l.entryProcessingText), findsOneWidget);
  }),
  TimelineCase('entry: failed', (tester, l) async {
    final mock = fastMock();
    final entry = await mock.upload(
      testPdf('modelerror.pdf').bytes,
      'modelerror.pdf',
      module: 'health',
      background: true,
    );
    await showEntry(tester, l, entry.id, mock: mock);
    expect(find.text(l.commonTryAgain), findsOneWidget);
  }),
  TimelineCase('entry: a text without a date', (tester, l) async {
    final mock = fastMock();
    final entry = await mock.importText(
      'Blutdruck 130 zu 85, Puls 64',
      module: 'health',
    );
    await showEntry(tester, l, entry.id, mock: mock);
  }),
  TimelineCase('entry: a photo, not checked', (tester, l) async {
    await showEntry(tester, l, otherId);
    expect(find.text(l.verificationNotChecked), findsOneWidget);
  }),
  TimelineCase('entry: checked by the user, a value not found', (
    tester,
    l,
  ) async {
    await showEntry(tester, l, labReportId);
    final entry = await fastMock().getEntry(labReportId);
    await scrollTo(tester, find.text(reviewedText(l, entry.reviewedAt)!));
    await scrollTo(tester, find.text(l.verificationNotFoundReviewed));
    expect(find.text(notFoundLabel(l)), findsNothing);
  }),
  TimelineCase('entry: every reason for a review', (tester, l) async {
    await showEntry(
      tester,
      l,
      photoLabId,
      mock: ReasonsMock(photoLabId, const [
        ReviewReason(ReviewReasonKind.readDifferently, field: 'documentDate'),
        ReviewReason(ReviewReasonKind.readDifferently, field: 'facts.f1'),
        ReviewReason(ReviewReasonKind.moreValues),
        ReviewReason(ReviewReasonKind.noSecondReading),
        ReviewReason(ReviewReasonKind.olderCheck),
        ReviewReason(ReviewReasonKind.nothingRecognized),
        ReviewReason(ReviewReasonKind.unknown),
        ReviewReason(ReviewReasonKind.notChecked),
      ]),
    );
    for (final text in [
      l.reviewReasonMoreValues,
      l.reviewReasonNoSecondReading,
      l.reviewReasonOlderCheck,
      l.reviewReasonNothingRecognized,
      l.reviewReasonGeneral,
      l.reviewReasonNotChecked,
    ]) {
      await scrollTo(tester, find.text(text));
    }
    await scrollTo(tester, find.text('4,3 mmol/l'));
    expect(find.text(l.verificationReadDifferentlyLabel), findsWidgets);
  }),
  TimelineCase('verification: the explanation of a value read differently', (
    tester,
    l,
  ) async {
    await showEntry(
      tester,
      l,
      photoLabId,
      mock: ReasonsMock(photoLabId, const [
        ReviewReason(ReviewReasonKind.readDifferently, field: 'facts.f1'),
      ]),
    );
    await tap(tester, find.byTooltip(l.verificationExplanationTooltip));
    expect(find.text(l.verificationReadDifferentlyText), findsOneWidget);
  }),
  TimelineCase('verification: the explanation, not compared', (
    tester,
    l,
  ) async {
    await showEntry(tester, l, xRayId);
    await tap(tester, find.byTooltip(l.verificationExplanationTooltip));
    expect(find.text(l.verificationExplanationTitle), findsOneWidget);
    expect(find.text(notFoundLabel(l)), findsOneWidget);
  }),
  TimelineCase('entry: the delete question', (tester, l) async {
    await showEntry(tester, l, labReportId);
    await tester.tap(find.byTooltip(l.entryDelete));
    await tester.pumpAndSettle();
    expect(find.text(l.entryDeleteText), findsOneWidget);
  }),
  TimelineCase('verification: the explanation', (tester, l) async {
    await showEntry(tester, l, labReportId);
    await tester.tap(find.byTooltip(l.verificationExplanationTooltip));
    await tester.pumpAndSettle();
    expect(find.text(l.verificationNotFoundText), findsOneWidget);
  }),
  TimelineCase('entry: values only two models read the same', (
    tester,
    l,
  ) async {
    await showEntry(tester, l, photoLabId);
    await scrollTo(tester, find.text(l.verificationModelCount(2)));
    await scrollTo(tester, find.text('31 mg/dl'));
    expect(find.text(l.verificationModelLabel), findsWidgets);
  }),
  TimelineCase('entry: no value in the original, only two models', (
    tester,
    l,
  ) async {
    await showEntry(tester, l, photoLabId, mock: OnlyModelsMock());
    await scrollTo(tester, find.text(l.verificationSomeFound(0, 6)));
    expect(find.text(l.verificationModelCount(6)), findsOneWidget);
  }),
  TimelineCase('verification: the explanation with the models', (
    tester,
    l,
  ) async {
    await showEntry(tester, l, photoLabId);
    await tap(tester, find.byTooltip(l.verificationExplanationTooltip));
    expect(find.text(l.verificationModelTitle), findsOneWidget);
    expect(find.text(l.verificationModelText), findsOneWidget);
  }),
  TimelineCase('dialog: type, the list open', (tester, l) async {
    await showEntry(tester, l, labReportId, mock: await correctedMock());
    await tap(tester, find.byTooltip(l.correctionType));
    expect(tester.takeException(), isNull);
    await tester.tap(find.byType(DropdownButtonFormField<String>));
    await tester.pumpAndSettle();
  }),
  TimelineCase('dialog: document date, the choices', (tester, l) async {
    await showEntry(tester, l, labReportId, mock: await correctedMock());
    await tap(tester, find.byTooltip(l.correctionDocumentDate));
    expect(find.text(l.correctionRemoveDate), findsOneWidget);
  }),
  TimelineCase('dialog: the date picker', (tester, l) async {
    await showEntry(tester, l, labReportId, mock: await correctedMock());
    await tap(tester, find.byTooltip(l.correctionDocumentDate));
    await tester.tap(find.text(l.correctionPickDate));
    await tester.pumpAndSettle();
    expect(find.text(l.correctionPickDocumentDate), findsOneWidget);
  }),
  TimelineCase('dialog: issuer', (tester, l) async {
    await showEntry(tester, l, labReportId, mock: await crowdedMock());
    await tap(tester, find.byTooltip(l.correctionIssuer));
    expect(find.text(l.correctionIssuerHelp), findsOneWidget);
  }),
  TimelineCase('dialog: a detail, value left empty', (tester, l) async {
    await showEntry(tester, l, labReportId, mock: await crowdedMock());
    await tap(tester, find.byTooltip(l.correctionFact(correctedFact)));
    expect(tester.takeException(), isNull);
    await tester.tap(find.byTooltip(l.correctionClearValue));
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.widgetWithText(FilledButton, l.commonSave),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text(l.errorFieldFactValueEmpty), findsOneWidget);
  }),
];

void main() {
  setUpAll(loadRoboto);

  for (final locale in AppLocalizations.supportedLocales) {
    final language = locale.toLanguageTag();
    testWidgets('$language: Values: changing the text size with a chart '
        'open keeps both dates inside it', (tester) async {
      useSmallPhone(tester, 1.0);
      await showValues(tester, appLocalizationsFor(locale));
      await tap(tester, find.text('Thrombozyten (/µl)'));
      tester.platformDispatcher.textScaleFactorTestValue = 2.0;
      await tester.pumpAndSettle();

      final chart = tester.getRect(find.byType(LineChart));
      final dates = find.descendant(
        of: find.byType(SideTitleWidget),
        matching: find.byType(Text),
      );
      expect(dates, findsNWidgets(2));
      expect(tester.getRect(dates.last).right, lessThanOrEqualTo(chart.right));
      expect(
        tester.getRect(dates.first).left,
        greaterThanOrEqualTo(chart.left),
      );
    });
    for (final scale in [1.5, 2.0]) {
      group('$language, font size $scale:', () {
        for (final c in cases) {
          testWidgets('${c.name}: no overflow', (tester) async {
            useSmallPhone(tester, scale);
            await c.show(tester, appLocalizationsFor(locale));
            expect(tester.takeException(), isNull);
            await scrollToEnd(tester);
          });
        }
      });
    }
  }
}

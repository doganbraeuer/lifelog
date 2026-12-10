// Tab „Verlauf“ (docs/API.md 3.32): list of the series, chart with band and
// marked points, every value as printed, a tap opens the entry.
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifelog/api/mock_api_client.dart';
import 'package:lifelog/model/series.dart';

import '../helpers.dart';
import '../l10n/frame_language_test.dart' show usePhoneInEnglish;

/// The mock with fixed series instead of those of its sample data. The
/// entry IDs are those of the sample data, so a tap opens a real entry.
class SeriesMock extends MockApiClient {
  SeriesMock(this.fixed)
    : super(delay: Duration.zero, uploadDelay: Duration.zero);

  final List<Series> fixed;
  var calls = 0;

  @override
  Future<List<Series>> listSeries({required String module}) async {
    calls++;
    return fixed;
  }
}

/// The lab report of the sample data (Hämoglobin, Leukozyten, CRP).
const labReport = '6727a1f3c2b4e5d6f7a8b9c0';

SeriesPoint point(
  String date,
  String value, {
  String unit = 'g/dl',
  double? number,
  String? reference,
  double? low,
  double? high,
  String? flag,
  bool converted = false,
}) => SeriesPoint.fromJson({
  'entryId': labReport,
  'factId': 'f1',
  'date': date,
  'value': value,
  'unit': unit,
  'reference': reference,
  'flag': flag,
  'number': number,
  'low': low,
  'high': high,
  'converted': converted,
});

final haemoglobin = Series(
  key: '=haemoglobin|g/dl',
  name: 'Hämoglobin',
  unit: 'g/dl',
  points: [
    point(
      '2026-01-20',
      '13,1',
      number: 13.1,
      reference: '13,5 - 17,5',
      low: 13.5,
      high: 17.5,
      flag: 'L',
    ),
    point(
      '2026-05-02',
      '142',
      unit: 'g/l',
      number: 14.2,
      reference: '135 - 175',
      low: 13.5,
      high: 17.5,
      converted: true,
    ),
    point(
      '2026-10-14',
      '14,2',
      number: 14.2,
      reference: '13,5 - 17,5',
      low: 13.5,
      high: 17.5,
    ),
  ],
);

final crp = Series(
  key: '=crp|mg/dl',
  name: 'CRP',
  unit: 'mg/dl',
  points: [
    point('2026-03-01', '<0,5', unit: 'mg/dl'),
    point('2026-10-14', '<0,5', unit: 'mg/dl'),
  ],
);

Future<void> openSeries(WidgetTester tester, MockApiClient mock) async {
  useLargeScreen(tester);
  await tester.pumpWidget(testApp(mock));
  await tester.pumpAndSettle();
  await openHealth(tester);
  await tester.tap(
    find.descendant(
      of: find.byType(NavigationBar),
      matching: find.text('Verlauf'),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('list: name, unit, count and latest value as printed', (
    tester,
  ) async {
    await openSeries(tester, SeriesMock([crp, haemoglobin]));

    expect(find.text('CRP (mg/dl)'), findsOneWidget);
    expect(find.text('Hämoglobin (g/dl)'), findsOneWidget);
    expect(
      find.text('3 Werte · zuletzt 14,2 g/dl am 14.10.2026'),
      findsOneWidget,
    );
    expect(
      find.text('Nur was in deinen Dokumenten steht, ohne Bewertung.'),
      findsOneWidget,
    );
  });

  testWidgets('empty: the notice', (tester) async {
    await openSeries(tester, SeriesMock(const []));

    expect(find.text('Noch kein Verlauf'), findsOneWidget);
  });

  testWidgets('chart with band, marked point and every value', (tester) async {
    await openSeries(tester, SeriesMock([haemoglobin]));
    await tester.tap(find.text('Hämoglobin (g/dl)'));
    await tester.pumpAndSettle();

    final chart = tester.widget<LineChart>(find.byType(LineChart));
    final bars = chart.data.lineBarsData;
    expect(bars, hasLength(3), reason: 'values, low and high edge');
    expect([for (final s in bars.first.spots) s.y], [13.1, 14.2, 14.2]);
    expect(chart.data.betweenBarsData, hasLength(1));
    expect(
      find.text('Fläche: Referenzbereich laut dem jeweiligen Befund'),
      findsOneWidget,
    );
    expect(find.text('Roter Punkt: vom Labor markiert'), findsOneWidget);

    // Every value as printed, newest first; the converted one with its
    // number in the unit of the series.
    expect(find.text('142 g/l'), findsOneWidget);
    expect(
      find.text('02.05.2026 · Referenz 135 - 175 · umgerechnet: 14,2 g/dl'),
      findsOneWidget,
    );
    expect(find.text('L'), findsOneWidget);
  });

  testWidgets('no plain numbers: no chart, the values as a list', (
    tester,
  ) async {
    await openSeries(tester, SeriesMock([crp]));
    await tester.tap(find.text('CRP (mg/dl)'));
    await tester.pumpAndSettle();

    expect(find.byType(LineChart), findsNothing);
    expect(
      find.text('Zu wenige Zahlen für ein Diagramm. Die Werte stehen unten.'),
      findsOneWidget,
    );
    expect(find.text('<0,5 mg/dl'), findsNWidgets(2));
  });

  testWidgets('no band when one point has no range', (tester) async {
    final gap = Series(
      key: 'k',
      name: 'Puls',
      unit: '/min',
      points: [
        point('2026-01-01', '72', unit: '/min', number: 72, low: 60, high: 100),
        point('2026-02-01', '64', unit: '/min', number: 64),
      ],
    );
    await openSeries(tester, SeriesMock([gap]));
    await tester.tap(find.text('Puls (/min)'));
    await tester.pumpAndSettle();

    final chart = tester.widget<LineChart>(find.byType(LineChart));
    expect(chart.data.lineBarsData, hasLength(1));
    expect(chart.data.betweenBarsData, isEmpty);
  });

  testWidgets('blood pressure 135/85: two lines, no band', (tester) async {
    final bp = Series(
      key: '=blood_pressure|mmHg',
      name: 'Blutdruck',
      unit: 'mmHg',
      points: [
        SeriesPoint.fromJson({
          'entryId': labReport,
          'factId': 'f2',
          'date': '2026-09-02',
          'value': '128/82',
          'unit': 'mmHg',
          'reference': null,
          'flag': null,
          'number': 128,
          'number2': 82,
          'low': null,
          'high': null,
          'converted': false,
        }),
        SeriesPoint.fromJson({
          'entryId': labReport,
          'factId': 'f1',
          'date': '2026-11-05',
          'value': '135/85',
          'unit': 'mmHg',
          'reference': null,
          'flag': null,
          'number': 135,
          'number2': 85,
          'low': null,
          'high': null,
          'converted': false,
        }),
      ],
    );
    await openSeries(tester, SeriesMock([bp]));
    await tester.tap(find.text('Blutdruck (mmHg)'));
    await tester.pumpAndSettle();

    final chart = tester.widget<LineChart>(find.byType(LineChart));
    final bars = chart.data.lineBarsData;
    expect(bars, hasLength(2));
    expect([for (final s in bars[0].spots) s.y], [128, 135]);
    expect([for (final s in bars[1].spots) s.y], [82, 85]);
    expect(chart.data.betweenBarsData, isEmpty);
    expect(find.textContaining('gestrichelt: unterer Wert'), findsOneWidget);
    expect(find.text('135/85 mmHg'), findsOneWidget);
  });

  testWidgets('a tap on a value opens the entry', (tester) async {
    await openSeries(tester, SeriesMock([haemoglobin]));
    await tester.tap(find.text('Hämoglobin (g/dl)'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('13,1 g/dl'));
    await tester.pumpAndSettle();

    expect(find.text('Laborbefund'), findsWidgets);
  });

  testWidgets('English: tab, texts and numbers', (tester) async {
    usePhoneInEnglish(tester);
    await tester.pumpWidget(testApp(SeriesMock([haemoglobin])));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Health'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(NavigationBar),
        matching: find.text('Charts'),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.text('3 values · latest 14,2 g/dl on Oct 14, 2026'),
      findsOneWidget,
    );
    await tester.tap(find.text('Hämoglobin (g/dl)'));
    await tester.pumpAndSettle();
    expect(
      find.text('May 2, 2026 · reference 135 - 175 · converted: 14.2 g/dl'),
      findsOneWidget,
    );
  });
}

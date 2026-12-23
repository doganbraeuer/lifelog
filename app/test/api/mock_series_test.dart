// Values over time in the mock (mock_series.dart) and the JSON of
// GET /series (model/series.dart), as in docs/API.md 3.32.
import 'package:flutter_test/flutter_test.dart';
import 'package:lifelog/api/api_exception.dart';
import 'package:lifelog/api/mock/mock_data.dart' show sampleData;
import 'package:lifelog/api/mock/mock_series.dart';
import 'package:lifelog/model/series.dart';

import '../helpers.dart';

Map<String, dynamic> entry(
  String id,
  String? date,
  List<Map<String, dynamic>> facts, {
  bool confirmed = true,
  String? reviewedAt,
  String status = 'ready',
}) => {
  'id': id,
  'module': 'health',
  'documentDate': date,
  'importedAt': '2026-12-01T10:00:00Z',
  'status': status,
  'reviewedAt': reviewedAt,
  'facts': facts,
  'verification': {
    'fields': [
      for (final f in facts)
        {
          'field': 'facts.${f['id']}',
          'status': confirmed ? 'confirmed' : 'unconfirmed',
        },
    ],
  },
};

Map<String, dynamic> fact(String name, String value, [String? unit]) => {
  'id': 'f1',
  'name': name,
  'value': value,
  'unit': unit,
};

void main() {
  test('Series.fromJson: the example of API.md 3.32', () {
    final s = Series.fromJson({
      'key': '=haemoglobin|g/dl',
      'name': 'Hämoglobin',
      'unit': 'g/dl',
      'points': [
        {
          'entryId': 'a',
          'factId': 'f3',
          'date': '2026-01-20',
          'value': '131',
          'unit': 'g/l',
          'reference': '135 - 175',
          'flag': 'L',
          'number': 13.1,
          'low': 13.5,
          'high': 17.5,
          'converted': true,
        },
        {
          'entryId': 'b',
          'factId': 'f1',
          'date': '2026-10-28',
          'value': '14,2',
          'unit': 'g/dl',
          'reference': '13,5 - 17,5',
          'flag': null,
          'number': 14.2,
          'low': 13.5,
          'high': 17.5,
          'converted': false,
        },
      ],
    });
    expect(s.points, hasLength(2));
    expect(s.points.first.converted, isTrue);
    expect(s.points.last.converted, isFalse);
    expect(s.points.first.flag, 'L');
    expect(s.hasBand, isTrue);
    expect(s.numeric, hasLength(2));
  });

  test('parseNumber and parseReference like the backend', () {
    expect(parseNumber('14,2'), 14.2);
    expect(parseNumber('128'), 128);
    expect(parseNumber('0.123'), 0.123);
    for (final text in ['<0,5', 'negativ', '128/82', '1.234', '1.234,5']) {
      expect(parseNumber(text), isNull, reason: text);
    }
    expect(parseReference('13,5 - 17,5'), (13.5, 17.5));
    expect(parseReference('< 0,5'), (null, 0.5));
    expect(parseReference('> 60'), (60.0, null));
    expect(parseReference('10 - 4'), (null, null));
    expect(parseReference(null), (null, null));
    expect(parsePair('135/85', 'mmHg'), (135.0, 85.0));
    expect(parsePair('135 / 85', 'mm Hg'), (135.0, 85.0));
    expect(parsePair('1/2', 'Tbl'), isNull);
    expect(parsePair('120/80', null), isNull);
  });

  test('mockSeries: same name and unit, checked values, two points', () {
    final series = mockSeries([
      entry('b', '2026-05-01', [fact('Hämoglobin ', '13,8', 'g/dl')]),
      entry('a', '2026-01-01', [fact('hämoglobin', '13,1', 'g/dl')]),
      // Another unit: its own series (with one point: left out).
      entry('c', '2026-06-01', [fact('Hämoglobin', '8,6', 'mmol/l')]),
      // Not found in the original and not reviewed: left out.
      entry('d', '2026-07-01', [
        fact('Hämoglobin', '9', 'g/dl'),
      ], confirmed: false),
      // Not found, but reviewed: counts.
      entry(
        'e',
        '2026-08-01',
        [fact('Hämoglobin', '14,0', 'g/dl')],
        confirmed: false,
        reviewedAt: '2026-12-01T11:00:00Z',
      ),
      // Without a date or not ready: left out.
      entry('f', null, [fact('Hämoglobin', '15', 'g/dl')]),
      entry('g', '2026-09-01', [
        fact('Hämoglobin', '15', 'g/dl'),
      ], status: 'failed'),
    ], 'health');

    expect(series, hasLength(1));
    final s = series.single;
    expect(s.name, 'Hämoglobin');
    expect(s.unit, 'g/dl');
    expect([for (final p in s.points) p.entryId], ['a', 'b', 'e']);
    expect([for (final p in s.points) p.number], [13.1, 13.8, 14.0]);
    expect(mockSeries([], 'health'), isEmpty);
  });

  test(
    'mockSeries: no prescriptions, two values of one entry are left out',
    () {
      final rx = entry('r1', '2026-01-01', [fact('Ibuprofen', '400', 'mg')])
        ..['type'] = 'prescription';
      final rx2 = entry('r2', '2026-02-01', [fact('Ibuprofen', '400', 'mg')])
        ..['type'] = 'prescription';
      expect(mockSeries([rx, rx2], 'health'), isEmpty);

      final twice = entry('a', '2026-01-01', [
        fact('Leukozyten', '6,5', 'G/l'),
        {...fact('Leukozyten', '6,9', 'G/l'), 'id': 'f2'},
      ]);
      final once = entry('b', '2026-02-01', [fact('Leukozyten', '7,0', 'G/l')]);
      final third = entry('c', '2026-03-01', [
        fact('Leukozyten', '7,2', 'G/l'),
      ]);
      final series = mockSeries([twice, once, third], 'health');
      expect([for (final p in series.single.points) p.entryId], ['b', 'c']);
    },
  );

  test('mockSeries: an unchecked second value still makes the entry '
      'ambiguous', () {
    final mixed =
        entry('a', '2026-01-01', [
            fact('Glukose', '11', 'mg/dl'),
            {...fact('Glukose', '12', 'mg/dl'), 'id': 'f2'},
          ])
          ..['verification'] = {
            'fields': [
              {'field': 'facts.f1', 'status': 'confirmed'},
              {'field': 'facts.f2', 'status': 'unconfirmed'},
            ],
          };
    final reviewed = entry(
      'r',
      '2026-01-15',
      [
        fact('Glukose', '13', 'mg/dl'),
        {...fact('Glukose', '14', 'mg/dl'), 'id': 'f2'},
      ],
      confirmed: false,
      reviewedAt: '2026-12-01T11:00:00Z',
    );
    final b = entry('b', '2026-02-01', [fact('Glukose', '95', 'mg/dl')]);
    final c = entry('c', '2026-03-01', [fact('Glukose', '98', 'mg/dl')]);
    final series = mockSeries([mixed, reviewed, b, c], 'health');
    expect([for (final p in series.single.points) p.entryId], ['b', 'c']);
  });

  test('mockSeries: a blood-pressure pair has no band', () {
    const refs = ['100 - 140', '< 140', '<140/90'];
    Map<String, dynamic> bp(String value, String ref) => {
      ...fact('Blutdruck', value, 'mmHg'),
      'reference': ref,
    };
    final series = mockSeries([
      entry('a', '2026-09-02', [bp('128/82', refs[0])]),
      entry('b', '2026-10-02', [bp('135/85', refs[1])]),
      entry('c', '2026-11-05', [bp('130/80', refs[2])]),
    ], 'health');
    final points = series.single.points;
    expect([for (final p in points) p.number], [128, 135, 130]);
    expect([for (final p in points) p.number2], [82, 85, 80]);
    expect([for (final p in points) p.low], [null, null, null]);
    expect([for (final p in points) p.high], [null, null, null]);
    expect([for (final p in points) p.reference], refs);
  });

  test('values only a second model confirmed count, as in the backend', () {
    final photo = sampleData().firstWhere((e) => e.json['id'] == photoLabId);
    final series = mockSeries([
      photo.json,
      entry('b', '2026-10-01', [fact('Kreatinin', '1,0', 'mg/dl')]),
    ], 'health');
    expect(series.single.name, 'Kreatinin');
    expect(
      [for (final p in series.single.points) p.entryId],
      [photoLabId, 'b'],
    );
  });

  test('unknown module: 400 INVALID_PARAMETER, as in the backend', () async {
    try {
      await fastMock().listSeries(module: 'garden');
      fail('Fehler erwartet');
    } on ApiException catch (f) {
      expect(f.httpStatus, 400);
      expect(f.code, ErrorCode.invalidParameter);
      expect(f.details, {'parameter': 'module', 'value': 'garden'});
    }
    // No module: health.
    expect(await fastMock().listSeries(module: ''), isNotEmpty);
  });

  test('the sample data of the mock gives series without errors', () async {
    final series = await fastMock().listSeries(module: 'health');
    for (final s in series) {
      expect(s.points.length, greaterThanOrEqualTo(2), reason: s.name);
    }
  });
}

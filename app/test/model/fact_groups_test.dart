// How the entry view groups the values of an entry (fact_groups.dart).
import 'package:flutter_test/flutter_test.dart';
import 'package:lifelog/model/entry.dart';
import 'package:lifelog/model/fact_groups.dart';
import 'package:lifelog/model/kind.dart';
import 'package:lifelog/model/plain_date.dart';

const fields = [
  KindField(id: 'preparation', name: 'Präparat'),
  KindField(id: 'amount', name: 'Menge'),
  KindField(id: 'next', name: 'Nächster Termin'),
];

final january = PlainDate(2026, 1, 12);
final march = PlainDate(2026, 3, 10);

Fact fact(String id, {String? field, int? row, PlainDate? date}) =>
    Fact(id: id, name: id, value: 'x', field: field, row: row, date: date);

/// Each row as its title (the date, the number or nothing) and the IDs of its
/// values.
List<String> rowsOf(FactGroups groups) => [
  for (final row in groups.rows)
    [
      if (row.titled) '${row.date ?? 'row ${row.number}'}:',
      for (final (_, fact) in row.values) fact.id,
    ].join(' '),
];

List<String> ids(List<Fact> facts) => [for (final fact in facts) fact.id];

void main() {
  test('rows by number, values by field, the rest below', () {
    final groups = groupFacts([
      fact('lab'),
      fact('b2', field: 'amount', row: 2, date: march),
      fact('b1', field: 'preparation', row: 2, date: march),
      fact('a2', field: 'amount', row: 1, date: january),
      fact('a1', field: 'preparation', row: 1, date: january),
    ], fields);
    expect(rowsOf(groups), ['2026-01-12: a1 a2', '2026-03-10: b1 b2']);
    expect(ids(groups.others), ['lab']);
    expect(groups.emptyFields.map((f) => f.id), ['next']);
  });

  test('a value with a field but no row stands above the rows', () {
    final groups = groupFacts([
      fact('a', field: 'amount', row: 1, date: january),
      fact('n', field: 'next'),
    ], fields);
    expect(rowsOf(groups), ['n', '2026-01-12: a']);
  });

  test('rows without a date have their number, one row alone no title', () {
    expect(
      rowsOf(
        groupFacts([
          fact('a', field: 'preparation', row: 1),
          fact('b', field: 'preparation', row: 2),
        ], fields),
      ),
      ['row 1: a', 'row 2: b'],
    );
    expect(
      rowsOf(groupFacts([fact('a', field: 'preparation', row: 1)], fields)),
      ['a'],
    );
  });

  test('one row with the date of the document has no title', () {
    final facts = [fact('a', field: 'amount', row: 1, date: january)];
    expect(rowsOf(groupFacts(facts, fields, documentDate: january)), ['a']);
    expect(rowsOf(groupFacts(facts, fields, documentDate: march)), [
      '2026-01-12: a',
    ]);
  });

  test('two dates in a row: the one most values have', () {
    final groups = groupFacts([
      fact('a', field: 'preparation', row: 1, date: march),
      fact('b', field: 'amount', row: 1, date: january),
      fact('c', field: 'amount', row: 1, date: january),
      fact('d', field: 'next', row: 1),
    ], fields);
    expect(rowsOf(groups), ['2026-01-12: a b c d']);
  });

  test('two values of one field keep their order', () {
    final groups = groupFacts([
      fact('b', field: 'amount'),
      fact('a', field: 'amount'),
    ], fields);
    expect(rowsOf(groups), ['b a']);
  });

  test('no value with a field of the kind: all as before, nothing empty', () {
    final facts = [
      fact('a', field: 'against', row: 1),
      fact('b'),
      // A kind that is switched off or corrected to one without the field.
      fact('c', field: 'preparation', row: 2, date: january),
    ];
    for (final kindFields in [
      const <KindField>[],
      [fields.last],
    ]) {
      final groups = groupFacts(facts, kindFields);
      expect(groups.rows, isEmpty);
      expect(ids(groups.others), ['a', 'b', 'c']);
      expect(groups.othersDate, isNull);
      expect(groups.emptyFields, isEmpty);
    }
  });

  group('the date all values have in common', () {
    test('stands once, unless it is the date of the document', () {
      final facts = [fact('a', date: january), fact('b', date: january)];
      expect(groupFacts(facts, const []).othersDate, january);
      expect(
        groupFacts(facts, const [], documentDate: january).othersDate,
        isNull,
      );
    });

    test('not if one value has another one, none, or is alone', () {
      for (final facts in [
        [fact('a', date: january), fact('b', date: march)],
        [fact('a', date: january), fact('b')],
        [fact('a'), fact('b', date: january)],
        [fact('a', date: january)],
        [fact('a'), fact('b')],
      ]) {
        expect(groupFacts(facts, const []).othersDate, isNull);
      }
    });

    test('not below values with a field: it would not be all', () {
      final groups = groupFacts([
        fact('f', field: 'next'),
        fact('a', date: january),
        fact('b', date: january),
      ], fields);
      expect(groups.othersDate, isNull);
    });
  });
}

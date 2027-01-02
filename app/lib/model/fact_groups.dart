import 'entry.dart';
import 'kind.dart';
import 'plain_date.dart';

/// The values of an entry in the order and groups of the entry view
/// (docs/API.md, section 2 "Kinds, rows and own dates"). No value is lost:
/// each is in exactly one of [rows] and [others].
class FactGroups {
  const FactGroups({
    required this.rows,
    required this.others,
    required this.othersDate,
    required this.emptyFields,
  });

  /// The values with a field of the kind: first those without a row, then
  /// the rows by their number. Empty if no value has such a field; the entry
  /// then looks as it did before there were fields.
  final List<FactRow> rows;

  /// All other values in the order of the backend, also those whose field
  /// the kind does not have (any more).
  final List<Fact> others;

  /// The own date all [others] have in common, to show it once above them;
  /// `null` if there is none or it is the date of the document.
  final PlainDate? othersDate;

  /// The fields of the kind without any value. Empty if [rows] is: an entry
  /// from before the fields is not full of gaps.
  final List<KindField> emptyFields;
}

/// Values of the same row, in the order of the fields.
class FactRow {
  const FactRow({
    required this.number,
    required this.date,
    required this.titled,
    required this.values,
  });

  /// `row` of the values; `null` for the values without a row.
  final int? number;

  /// The own date of the row: the one most of its values have.
  final PlainDate? date;

  /// Whether the row needs a title: its [date], or its [number] without one.
  final bool titled;

  final List<(KindField, Fact)> values;
}

/// Groups [facts] by the [fields] of their kind. [documentDate] is the date
/// of the document: an own date that is the same is not worth a line.
FactGroups groupFacts(
  List<Fact> facts,
  List<KindField> fields, {
  PlainDate? documentDate,
}) {
  final others = <Fact>[];
  final byRow = <int?, List<Fact>>{};
  for (final fact in facts) {
    if (fields.any((f) => f.id == fact.field)) {
      byRow.putIfAbsent(fact.row, () => []).add(fact);
    } else {
      others.add(fact);
    }
  }
  final numbers = byRow.keys.nonNulls.toList()..sort();
  final rows = [
    for (final number in [if (byRow.containsKey(null)) null, ...numbers])
      _row(
        number,
        byRow[number]!,
        fields,
        onlyRow: numbers.length == 1,
        documentDate: documentDate,
      ),
  ];

  final othersDate = others.firstOrNull?.date;
  final sameDate =
      rows.isEmpty &&
      others.length > 1 &&
      othersDate != documentDate &&
      others.every((fact) => fact.date == othersDate);
  return FactGroups(
    rows: rows,
    others: others,
    othersDate: sameDate ? othersDate : null,
    emptyFields: [
      if (rows.isNotEmpty)
        for (final field in fields)
          if (!facts.any((fact) => fact.field == field.id)) field,
    ],
  );
}

FactRow _row(
  int? number,
  List<Fact> facts,
  List<KindField> fields, {
  required bool onlyRow,
  required PlainDate? documentDate,
}) {
  final date = number == null ? null : _mostFrequentDate(facts);
  return FactRow(
    number: number,
    date: date,
    // One row alone needs no title, unless it has a date of its own.
    titled:
        number != null && (!onlyRow || (date ?? documentDate) != documentDate),
    values: [
      for (final field in fields)
        for (final fact in facts)
          if (fact.field == field.id) (field, fact),
    ],
  );
}

PlainDate? _mostFrequentDate(List<Fact> facts) {
  final counts = <PlainDate, int>{};
  for (final date in facts.map((fact) => fact.date).nonNulls) {
    counts[date] = (counts[date] ?? 0) + 1;
  }
  PlainDate? best;
  for (final MapEntry(key: date, value: count) in counts.entries) {
    if (best == null || count > counts[best]!) best = date;
  }
  return best;
}

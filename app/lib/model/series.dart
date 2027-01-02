import 'json_helpers.dart';
import 'plain_date.dart';

/// One value (e.g. haemoglobin) in one unit over time: an item of
/// `GET /api/v1/series` (docs/API.md 3.32).
///
/// The backend only groups, reads numbers and converts between prefixes of
/// the same unit (g/l → g/dl). Nothing here is assessed: no trend, no
/// "too high". [SeriesPoint.flag] is the lab's own mark as printed.
class Series {
  const Series({
    required this.key,
    required this.name,
    required this.unit,
    required this.points,
  });

  factory Series.fromJson(Map<String, dynamic> json) => Series(
    key: readString(json, 'key'),
    name: readString(json, 'name'),
    unit: readStringOrNull(json, 'unit'),
    points: readList(json, 'points', SeriesPoint.fromJson),
  );

  /// Only for telling series apart (list keys); never shown.
  final String key;

  /// As printed in the newest document of the series.
  final String name;

  /// Unit of the series: [SeriesPoint.number], [SeriesPoint.low] and
  /// [SeriesPoint.high] are in it. `null` for values without a unit.
  final String? unit;

  /// Oldest first. At least two, or a single one of a kind with fields (an
  /// infusion): it is listed without a chart.
  final List<SeriesPoint> points;

  /// The points that can be drawn (with a number), oldest first.
  List<SeriesPoint> get numeric => [
    for (final p in points)
      if (p.number != null) p,
  ];

  /// `true` if a point is a pair (blood pressure): the chart draws a second
  /// line for the lower values.
  bool get hasPairs => points.any((p) => p.number2 != null);

  /// `true` if every drawn point has a complete range, so that the chart
  /// can show a band. Labs print different ranges; a band with gaps would
  /// suggest a range where the document has none.
  bool get hasBand {
    final drawn = numeric;
    return drawn.isNotEmpty &&
        drawn.every((p) => p.low != null && p.high != null);
  }
}

/// One value of one document.
class SeriesPoint {
  const SeriesPoint({
    required this.entryId,
    required this.factId,
    required this.date,
    required this.value,
    required this.unit,
    required this.reference,
    required this.flag,
    required this.number,
    this.number2,
    required this.low,
    required this.high,
    required this.converted,
    this.issuer,
  });

  factory SeriesPoint.fromJson(Map<String, dynamic> json) => SeriesPoint(
    entryId: readString(json, 'entryId'),
    factId: readString(json, 'factId'),
    date:
        readDateOrNull(json, 'date') ??
        (throw const FormatException('Field "date" is null')),
    value: readString(json, 'value'),
    unit: readStringOrNull(json, 'unit'),
    reference: readStringOrNull(json, 'reference'),
    flag: readStringOrNull(json, 'flag'),
    number: readDoubleOrNull(json, 'number'),
    // Optional: a backend before pairs (blood pressure) does not send it.
    number2: readDoubleOrNull(json, 'number2'),
    low: readDoubleOrNull(json, 'low'),
    high: readDoubleOrNull(json, 'high'),
    converted: readBool(json, 'converted'),
    issuer: readStringOrNull(json, 'issuer'),
  );

  final String entryId;
  final String factId;

  /// The document date of the entry.
  final PlainDate date;

  /// As printed (or as corrected): `"14,2"`, `"<0,5"`, `"142"`.
  final String value;

  /// As printed; differs from [Series.unit] when [converted].
  final String? unit;

  /// The reference range as printed.
  final String? reference;

  /// The lab's own mark as printed (`H`, `L`, `*` …); never computed.
  final String? flag;

  /// The value in the unit of the series; `null` if it is no plain number
  /// (`<0,5`, `negativ`): such a point is listed, not drawn.
  final double? number;

  /// Only for a pair in mmHg printed as `135/85` (blood pressure): the lower
  /// value; [number] is then the upper one. Drawn as a second line.
  final double? number2;

  /// The range in the unit of the series; `null` where open or unreadable.
  final double? low;
  final double? high;

  /// [number], [low] and [high] were converted by a prefix factor from
  /// [unit] (e.g. g/l → g/dl).
  final bool converted;

  /// Issuer of the entry (lab, practice), so that a different range can be
  /// told apart; `null` if unknown.
  final String? issuer;
}

/// The units the app knows, in one list for `source_marks.dart` and
/// `widgets/quantity_highlight.dart`.
///
/// Both have to tell a year from an amount: in `October 14, 2000 ml` the
/// 2000 is water, in `October 14, 2000 at home` it is a year.
library;

/// Units of measurements, normalized (lowercase, `µ`). Longer ones first, so
/// that `mg/dl` is not read as `mg`.
const measurementUnits = [
  'mmol/l', 'µmol/l', 'umol/l', 'nmol/l', 'pmol/l', 'ml/min', //
  'mg/dl', 'µg/dl', 'ug/dl', 'ng/ml', 'pg/ml', 'mg/l', 'µg/l', 'ug/l', //
  'mu/l', 'iu/l', 'ie/l', 'u/l', 'g/dl', 'g/l', 'mmhg', 'prozent', //
  '/min', '°c', 'mg', 'ml', 'µg', 'kg', 'ie', '%',
];

/// Further units, German and English, of which there can be about 2000. No
/// words that often follow a date ("tablets", "at", "days").
const _amountUnits = [
  'milliliter', 'milliliters', 'millilitre', 'millilitres', 'liter', //
  'liters', 'litre', 'litres', 'dl', 'cl', 'µl', 'ul', 'cc', //
  'milligramm', 'milligram', 'milligrams', 'mikrogramm', 'microgram', //
  'micrograms', 'mcg', 'ug', 'ng', 'pg', 'gramm', 'gram', 'grams', //
  'mmol', 'µmol', 'umol', 'nmol', 'pmol', //
  'iu', 'einheiten', 'unit', 'units', 'internationale einheiten', //
  'international units', //
  'kcal', 'cal', 'kj', 'kalorien', 'kilokalorien', 'calories', //
  'kilocalories', 'kilojoule', 'kilojoules', //
  'schritt', 'schritte', 'schritten', 'step', 'steps', //
  'mm', 'cm', 'km', 'meter', 'metern', 'meters', 'metre', 'metres', //
  'kilometer', 'kilometern', 'kilometers', 'kilometre', 'kilometres', //
  'zellen', 'cells', '/µl', '/ul', '/mm³', //
  'euro', 'euros', 'eur', '€',
];

/// [units] as one pattern, `µ` also as the Greek letter μ.
String unitPattern(Iterable<String> units) => units
    .map((u) => u.replaceAll('/', r'\/').replaceAll('µ', '[µμ]'))
    .join('|');

/// Whether a known unit follows at [at], the end of a number that could be a
/// year: `2000 ml`, `2000ml`, also after a range (`2000-2500 ml`).
bool isFollowedByUnit(String text, int at) {
  final range = _restOfRange.matchAsPrefix(text, at);
  return [at, ?range?.end].any(
    (i) =>
        _unit.matchAsPrefix(text, i) != null ||
        _shortUnit.matchAsPrefix(text, i) != null,
  );
}

final _unit = RegExp(
  r'[^\S\r\n]*(?:'
  '${unitPattern([...measurementUnits, ..._amountUnits])}'
  r')(?![\p{L}\p{N}])',
  unicode: true,
  caseSensitive: false,
);

/// Only in lowercase: `G. Muster` and `Ms. Example` are names.
final _shortUnit = RegExp(
  r'[^\S\r\n]*(?:g|l|m|ms)(?![\p{L}\p{N}])',
  unicode: true,
);

/// Without spaces around the dash: in `14 April 2026 – 2000 ml` it only
/// separates.
final _restOfRange = RegExp(r'(?:[-–]|[^\S\r\n](?:to|bis)[^\S\r\n])\d{4,5}');

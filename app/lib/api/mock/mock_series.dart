import '../../model/series.dart';

// Values over time for the mock (docs/API.md 3.32), simplified: values with
// the same name (case and spaces do not matter) and exactly the same unit
// form a series. The backend also merges known synonyms („Hb“ and
// „Hämoglobin“) and converts between prefixes (g/l → g/dl); the mock does
// neither, so `converted` is always false here. It knows no values with a
// `field` either: no rows, no own dates, no series with a single point.

/// The series of the mock's [entries] (stored JSON) in [module]: only ready
/// entries with a document date and no prescriptions, only values that were
/// found in the original or whose entry was reviewed, one point per entry
/// and series (two are ambiguous: both left out, also when one of them is
/// unchecked), at least two points per series.
List<Series> mockSeries(Iterable<Map<String, dynamic>> entries, String module) {
  final groups = <String, List<(SeriesPoint, String, String)>>{};
  for (final e in entries) {
    final status = e['status'] as String?;
    final date = e['documentDate'] as String?;
    if (e['module'] != module ||
        (status != null && status != 'ready') ||
        date == null ||
        e['type'] == 'prescription') {
      continue;
    }
    final facts = [
      for (final fact in (e['facts'] as List? ?? const []))
        fact as Map<String, dynamic>,
    ];
    // Counted before the check filter: an unchecked second value in the
    // series makes the entry just as ambiguous.
    final perKey = <String, int>{};
    for (final f in facts) {
      perKey.update(_key(f), (n) => n + 1, ifAbsent: () => 1);
    }
    final confirmed = _confirmedFacts(e);
    final reviewed = e['reviewedAt'] != null;
    for (final f in facts) {
      final id = f['id'] as String;
      final key = _key(f);
      if (perKey[key]! > 1 || (!reviewed && !confirmed.contains(id))) continue;
      final name = (f['name'] as String).trim();
      final unit = (f['unit'] as String?)?.trim();
      final reference = f['reference'] as String?;
      final pair = parsePair(f['value'] as String, unit);
      // A pair has no band (API.md 3.32); the reference stays as printed.
      final (low, high) = pair == null
          ? parseReference(reference)
          : (null, null);
      final point = SeriesPoint.fromJson({
        'entryId': e['id'],
        'factId': id,
        'date': date,
        'value': f['value'],
        'unit': unit,
        'reference': reference,
        'flag': f['flag'],
        'number': pair?.$1 ?? parseNumber(f['value'] as String),
        'number2': pair?.$2,
        'low': low,
        'high': high,
        'converted': false,
        'issuer': e['issuer'],
      });
      groups.putIfAbsent(key, () => []).add((
        point,
        name,
        e['importedAt'] as String,
      ));
    }
  }

  final series = <Series>[];
  for (final MapEntry(:key, value: items) in groups.entries) {
    if (items.length < 2) continue;
    items.sort((a, b) {
      final byDate = a.$1.date.compareTo(b.$1.date);
      return byDate != 0 ? byDate : a.$3.compareTo(b.$3);
    });
    final newest = items.last;
    series.add(
      Series(
        key: key,
        name: newest.$2,
        unit: newest.$1.unit,
        points: [for (final item in items) item.$1],
      ),
    );
  }
  series.sort((a, b) {
    final byName = a.name.toLowerCase().compareTo(b.name.toLowerCase());
    return byName != 0 ? byName : (a.unit ?? '').compareTo(b.unit ?? '');
  });
  return series;
}

Set<String> _confirmedFacts(Map<String, dynamic> entry) {
  final verification = entry['verification'] as Map<String, dynamic>?;
  final fields = verification?['fields'] as List? ?? const [];
  return {
    for (final field in fields)
      if (field
          case {
            'field': final String name,
            'status': 'confirmed' || 'corrected_confirmed',
          }
          when name.startsWith('facts.'))
        name.substring('facts.'.length),
  };
}

String _normalize(String name) =>
    name.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

/// The series of a fact: normalized name and exact unit.
String _key(Map<String, dynamic> fact) =>
    '${_normalize(fact['name'] as String)}|'
    '${(fact['unit'] as String?)?.trim() ?? ''}';

final _plainNumber = RegExp(r'^[+-]?\d+(?:[.,]\d+)?$');

/// Like the backend (core.ParseNumber): a plain decimal number with `,` or
/// `.`; `null` for anything else (`<0,5`, `128/82`) and for the ambiguous
/// `1.234`.
double? parseNumber(String value) {
  final s = value.trim().replaceAll('−', '-');
  if (!_plainNumber.hasMatch(s)) return null;
  final dot = s.replaceFirst(RegExp('^[+-]'), '').split('.');
  if (dot.length == 2 &&
      dot[1].length == 3 &&
      dot[0].replaceAll('0', '').isNotEmpty) {
    return null;
  }
  return double.tryParse(s.replaceFirst(',', '.'));
}

final _pair = RegExp(r'^(\d+(?:[.,]\d+)?)\s*/\s*(\d+(?:[.,]\d+)?)$');

/// Like the backend (core.ParsePair): `135/85` in mmHg is a blood pressure,
/// upper and lower value. Any other unit gives `null`.
(double, double)? parsePair(String value, String? unit) {
  if (unit?.replaceAll(' ', '').toLowerCase() != 'mmhg') return null;
  final m = _pair.firstMatch(value.trim());
  if (m == null) return null;
  final first = parseNumber(m.group(1)!);
  final second = parseNumber(m.group(2)!);
  if (first == null || second == null) return null;
  return (first, second);
}

final _rangeBoth = RegExp(
  r'^([+-]?\d+(?:[.,]\d+)?)\s*(?:-|–|—|bis)\s*([+-]?\d+(?:[.,]\d+)?)$',
);
final _rangeUpper = RegExp(r'^(?:<|<=|≤)\s*([+-]?\d+(?:[.,]\d+)?)$');
final _rangeLower = RegExp(r'^(?:>|>=|≥)\s*([+-]?\d+(?:[.,]\d+)?)$');

/// Like the backend (core.ParseReference): `a - b`, `< b`, `> a` and the
/// like; `(null, null)` for anything else.
(double?, double?) parseReference(String? reference) {
  if (reference == null) return (null, null);
  final s = reference.trim().replaceAll('−', '-');
  if (_rangeBoth.firstMatch(s) case final m?) {
    final low = parseNumber(m.group(1)!);
    final high = parseNumber(m.group(2)!);
    if (low == null || high == null || low > high) return (null, null);
    return (low, high);
  }
  if (_rangeUpper.firstMatch(s) case final m?) {
    return (null, parseNumber(m.group(1)!));
  }
  if (_rangeLower.firstMatch(s) case final m?) {
    return (parseNumber(m.group(1)!), null);
  }
  return (null, null);
}

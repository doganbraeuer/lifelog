// Which types the filter of the timeline offers, with which number.
import 'package:flutter_test/flutter_test.dart';
import 'package:lifelog/model/entry.dart';
import 'package:lifelog/module/module_catalog.dart';
import 'package:lifelog/module/type_choices.dart';

EntrySummary entry(String? type) => EntrySummary.fromJson({
  'id': 'a',
  'module': 'health',
  'type': type,
  'documentDate': null,
  'importedAt': '2026-11-01T18:42:00Z',
  'issuer': null,
  'fileName': 'a.pdf',
  'status': type == null ? 'processing' : 'ready',
});

void main() {
  final catalog = ModuleCatalog.defaults();

  Map<String, int> choices(List<String?> types) =>
      typeChoices(catalog, 'health', [for (final t in types) entry(t)]);

  test('only what occurs, in the order of the catalog', () {
    final result = choices(['other', 'lab_report', 'other', 'doctor_letter']);
    expect(result, {'doctor_letter': 1, 'lab_report': 1, 'other': 2});
    expect(result.keys, ['doctor_letter', 'lab_report', 'other']);
  });

  test('all types without a name are one choice, the last one', () {
    final result = choices(['vaccination', 'scan_report', 'other']);
    expect(result, {'other': 1, unnamedType: 2});
    expect(result.keys.last, unnamedType);
  });

  test('an entry without a type does not count', () {
    expect(choices([null, 'other']), {'other': 1});
    expect(choices([null]), isEmpty);
  });
}

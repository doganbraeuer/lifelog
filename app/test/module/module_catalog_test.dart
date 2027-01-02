import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifelog/model/entry.dart';
import 'package:lifelog/model/kind.dart';
import 'package:lifelog/module/module_definition.dart';
import 'package:lifelog/module/module_catalog.dart';

import '../helpers.dart';

void main() {
  final catalog = ModuleCatalog.defaults();

  group('default modules', () {
    test('IDs as planned (still to be agreed), in this order', () {
      expect(catalog.modules.map((m) => m.id), [
        'health',
        'nutrition',
        'recipes',
        'sport',
      ]);
    });

    test('only health is active', () {
      expect(catalog.modules.where((m) => m.active).map((m) => m.id), [
        'health',
      ]);
    });

    test('health has exactly the types from docs/API.md', () {
      expect(catalog.types('health').map((t) => t.id), [
        'doctor_letter',
        'lab_report',
        'prescription',
        'other',
      ]);
    });

    test('inactive modules have no types yet', () {
      for (final module in catalog.modules.where((m) => !m.active)) {
        expect(module.types, isEmpty, reason: module.id);
      }
    });

    test('every module has its own color', () {
      final scheme = catalog.modules.map((m) => m.color.toARGB32()).toSet();
      expect(scheme, hasLength(catalog.modules.length));
    });

    test('type IDs are unique within every module', () {
      for (final module in catalog.modules) {
        final ids = module.types.map((t) => t.id).toList();
        expect(ids.toSet(), hasLength(ids.length), reason: module.id);
      }
    });
  });

  group('lookup', () {
    test('module by ID', () {
      expect(catalog.byId('health')?.label(de), 'Gesundheit');
      expect(catalog.byId('nutrition')?.label(de), 'Ernährung');
      expect(catalog.byId('garden'), isNull);
    });

    test('type name and icon', () {
      expect(catalog.typeName(de, 'health', 'lab_report'), 'Laborbefund');
      expect(catalog.typeIcon('health', 'lab_report'), Icons.science_outlined);
    });

    test('unknown type or unknown module: „Dokument“ and fallback icon', () {
      expect(catalog.typeName(de, 'health', 'roentgenbild'), 'Dokument');
      expect(catalog.typeName(en, 'garden', 'lab_report'), 'Document');
      expect(
        catalog.typeIcon('garden', 'lab_report'),
        ModuleCatalog.unknownIcon,
      );
      expect(catalog.types('garden'), isEmpty);
    });

    test('a type only applies in its module', () {
      // „prescription“ is a medical prescription in health; sport does not
      // know it, so it has no name there.
      expect(catalog.typeName(de, 'health', 'prescription'), 'Rezept');
      expect(catalog.byId('sport')!.typeById('prescription'), isNull);
    });
  });

  group('withKinds: the kinds of the backend', () {
    KindsAnswer answer(String language, List<Kind> kinds) =>
        KindsAnswer(language: language, kinds: kinds);
    const other = Kind(id: 'other', name: 'Anderes', icon: 'file', fields: []);
    const lab = Kind(id: 'lab_report', name: 'Labor', icon: 'lab', fields: []);
    const drip = Kind(
      id: 'infusion',
      name: 'Infusion',
      icon: 'drip',
      fields: [KindField(id: 'next', name: 'Nächster Termin')],
    );
    const strange = Kind(
      id: 'strange',
      name: 'Neues',
      icon: 'a_new_key',
      fields: [],
    );

    test('order, names, icons and fields of the backend', () {
      final changed = catalog.withKinds({
        'health': answer('de', const [other, drip, lab, strange]),
      });
      expect(changed.types('health').map((t) => t.id), [
        'other',
        'infusion',
        'lab_report',
        'strange',
      ]);
      expect(changed.typeName(de, 'health', 'lab_report'), 'Labor');
      expect(changed.typeName(de, 'health', 'infusion'), 'Infusion');
      expect(changed.typeIcon('health', 'infusion'), Icons.water_drop_outlined);
      expect(
        changed.byId('health')!.typeById('infusion')!.fields.single.name,
        'Nächster Termin',
      );
      // Not offered (any more): like any kind the app does not know.
      expect(changed.typeName(de, 'health', 'prescription'), 'Dokument');
      // The other modules stay.
      expect(changed.types('sport'), isEmpty);
      expect(changed.modules, hasLength(catalog.modules.length));
    });

    test('unknown key of an icon: the neutral one', () {
      final changed = catalog.withKinds({
        'health': answer('de', const [strange]),
      });
      expect(changed.typeIcon('health', 'strange'), ModuleCatalog.unknownIcon);
      expect(changed.typeName(de, 'health', 'strange'), 'Neues');
    });

    test('known kinds keep their color, new ones have the module color', () {
      final changed = catalog.withKinds({
        'health': answer('de', const [lab, drip]),
      });
      expect(
        changed.typeColor('health', 'lab_report'),
        catalog.typeColor('health', 'lab_report'),
      );
      expect(changed.typeColor('health', 'infusion'), Colors.teal);
    });

    test('names in another language: known kinds from the ARB files', () {
      final changed = catalog.withKinds({
        'health': answer('de', const [lab, drip]),
      });
      expect(changed.typeName(en, 'health', 'lab_report'), 'Lab report');
      // The app has no English name for it until the next answer.
      expect(changed.typeName(en, 'health', 'infusion'), 'Infusion');
    });

    test('no answer: as before', () {
      final changed = catalog.withKinds(const {});
      expect(changed.types('health'), catalog.types('health'));
    });
  });

  test('duplicate module IDs are rejected', () {
    final module = ModuleDefinition(
      id: 'doppelt',
      label: (_) => 'Doppelt',
      description: (_) => '',
      icon: Icons.star,
      color: Colors.red,
      types: [],
      active: true,
    );
    expect(() => ModuleCatalog([module, module]), throwsArgumentError);
  });

  test('a new module is just a new item', () {
    final withGarden = ModuleCatalog([
      ...defaultModules,
      ModuleDefinition(
        id: 'garden',
        label: (_) => 'Garten',
        description: (_) => 'Pflanzen und Ernten',
        icon: Icons.yard_outlined,
        color: Colors.lime,
        types: [
          TypeDefinition(
            id: 'seeds',
            label: (_) => 'Saatgut',
            icon: Icons.grass,
          ),
        ],
        active: true,
      ),
    ]);
    expect(withGarden.typeName(de, 'garden', 'seeds'), 'Saatgut');
    expect(withGarden.modules, hasLength(5));
  });

  group('entryTitle and an entry without a type', () {
    EntrySummary entry(String? type, String? fileName) => EntrySummary(
      id: '6750a1b2c3d4e5f6a7b8c9d0',
      module: 'health',
      type: type,
      documentDate: null,
      importedAt: DateTime.utc(2026, 12, 3),
      issuer: null,
      fileName: fileName,
    );

    test('type name, else file name, else „Dokument“', () {
      expect(
        entryTitle(de, catalog, entry('lab_report', 'a.pdf')),
        'Laborbefund',
      );
      expect(entryTitle(de, catalog, entry(null, 'befund.pdf')), 'befund.pdf');
      expect(entryTitle(de, catalog, entry(null, null)), 'Dokument');
      expect(entryTitle(de, catalog, entry(null, '  ')), 'Dokument');
    });

    test('without a type: unknown icon and the module color', () {
      expect(catalog.typeIcon('health', null), ModuleCatalog.unknownIcon);
      expect(catalog.typeColor('health', null), Colors.teal);
    });
  });
}

import 'package:flutter/material.dart';

import '../l10n/app_language.dart';
import '../l10n/app_localizations.dart';
import '../model/entry.dart';
import '../model/kind.dart';
import 'module_definition.dart';

/// The modules of Lifelog. A new module is a new item here.
///
/// The IDs are values of `module` in the API. So far only `health` is fixed
/// (docs/API.md); `nutrition`, `recipes` and `sport` still need to be agreed
/// with Dogan and the backend. Inactive modules have no types yet; they are
/// only defined once the module is built.
final defaultModules = <ModuleDefinition>[
  ModuleDefinition(
    id: 'health',
    label: (l) => l.moduleHealth,
    description: (l) => l.moduleHealthDescription,
    icon: Icons.monitor_heart_outlined,
    color: Colors.teal,
    active: true,
    // The four kinds from before `GET /kinds`. They apply until the backend
    // has answered it, and with a backend that does not know it
    // ([ModuleCatalog.withKinds]); their colors always apply.
    // Colors of the dots on the timeline axis, based on the balls in the
    // app icon (orange, blue). Prescription gets violet instead of red: red
    // looks like a warning in a health timeline. The colors only mark the
    // type, never a value.
    types: [
      TypeDefinition(
        id: 'doctor_letter',
        label: (l) => l.typeDoctorLetter,
        icon: Icons.description_outlined,
        color: Color(0xFFF5A623), // orange as in the icon
      ),
      TypeDefinition(
        id: 'lab_report',
        label: (l) => l.typeLabReport,
        icon: Icons.science_outlined,
        color: Color(0xFF2F80ED), // blue as in the icon
      ),
      TypeDefinition(
        id: 'prescription',
        label: (l) => l.typePrescription,
        icon: Icons.medication_outlined,
        color: Color(0xFF7E57C2), // violet
      ),
      TypeDefinition(
        id: 'other',
        label: (l) => l.typeOther,
        icon: Icons.insert_drive_file_outlined,
        // no color of its own: module color (teal)
      ),
    ],
  ),
  ModuleDefinition(
    id: 'nutrition',
    label: (l) => l.moduleNutrition,
    description: (l) => l.moduleNutritionDescription,
    icon: Icons.eco_outlined,
    color: Color(0xFF8DC63F), // light apple green, clearly unlike teal
    active: false,
    types: [],
  ),
  ModuleDefinition(
    id: 'recipes',
    label: (l) => l.moduleRecipes,
    description: (l) => l.moduleRecipesDescription,
    icon: Icons.menu_book_outlined,
    color: Colors.orange,
    active: false,
    types: [],
  ),
  ModuleDefinition(
    id: 'sport',
    label: (l) => l.moduleSport,
    description: (l) => l.moduleSportDescription,
    icon: Icons.directions_run,
    color: Colors.blue,
    active: false,
    types: [],
  ),
];

/// The picture for the `icon` of a kind (docs/API.md 3.33); the neutral one
/// for a key the app does not know.
IconData kindIcon(String key) => switch (key) {
  'letter' => Icons.description_outlined,
  'lab' => Icons.science_outlined,
  'pill' => Icons.medication_outlined,
  'visit' => Icons.medical_services_outlined,
  'drip' => Icons.water_drop_outlined,
  'syringe' => Icons.vaccines_outlined,
  'gauge' => Icons.speed_outlined,
  'mood' => Icons.mood_outlined,
  'scan' => Icons.image_search_outlined,
  _ => ModuleCatalog.unknownIcon,
};

/// The list of modules with lookup functions.
///
/// The modules come from [defaultModules], the types of a module from the
/// backend as soon as it has answered ([withKinds]).
class ModuleCatalog {
  ModuleCatalog(List<ModuleDefinition> modules)
    : modules = List.unmodifiable(modules) {
    final ids = modules.map((m) => m.id).toSet();
    if (ids.length != modules.length) {
      throw ArgumentError('Module IDs must be unique.');
    }
  }

  factory ModuleCatalog.defaults() => ModuleCatalog(defaultModules);

  final List<ModuleDefinition> modules;

  /// This catalog with the kinds the backend answered per module: their
  /// order, names, icons and fields. A module without an answer keeps its
  /// types, and a kind that is known here keeps its color.
  ///
  /// The names are in the language of the answer. While the app already uses
  /// another one, a kind that is known here has its name from the ARB files.
  ModuleCatalog withKinds(Map<String, KindsAnswer> answers) => ModuleCatalog([
    for (final module in modules)
      switch (answers[module.id]) {
        null => module,
        final answer => module.withTypes([
          for (final kind in answer.kinds)
            _type(kind, module.typeById(kind.id), answer.language),
        ]),
      },
  ]);

  static TypeDefinition _type(
    Kind kind,
    TypeDefinition? known,
    String language,
  ) => TypeDefinition(
    id: kind.id,
    label: (l) => known == null || l.locale.toLanguageTag() == language
        ? kind.name
        : known.label(l),
    icon: kindIcon(kind.icon),
    color: known?.color,
    fields: kind.fields,
  );

  /// The IDs of the modules that can be opened; each has its own routines.
  List<String> get activeIds => [
    for (final module in modules)
      if (module.active) module.id,
  ];

  /// Icon for unknown types.
  static const unknownIcon = Icons.insert_drive_file_outlined;

  /// The catalog from the nearest [ModuleCatalogScope] above.
  static ModuleCatalog of(BuildContext context) {
    final scope = context
        .dependOnInheritedWidgetOfExactType<ModuleCatalogScope>();
    assert(scope != null, 'No ModuleCatalogScope above $context');
    return scope!.catalog;
  }

  ModuleDefinition? byId(String id) =>
      modules.where((m) => m.id == id).firstOrNull;

  /// Allowed types of a module; empty if the module is unknown.
  List<TypeDefinition> types(String moduleId) => byId(moduleId)?.types ?? [];

  /// The fields of a type in the order for display; empty if the type has
  /// none, is unknown or `null`.
  List<KindField> fields(String moduleId, String? typeId) =>
      types(moduleId).where((t) => t.id == typeId).firstOrNull?.fields ??
      const [];

  /// Display name of a type in the language of [l]. A type the app has no
  /// name for (e.g. a kind that is switched off again) is a „Dokument“.
  String typeName(AppLocalizations l, String moduleId, String typeId) =>
      byId(moduleId)?.typeById(typeId)?.label(l) ?? l.entryTitleFallback;

  /// Icon of a type; [unknownIcon] for an unknown type or none (an entry
  /// that is not read yet).
  IconData typeIcon(String moduleId, String? typeId) =>
      (typeId == null ? null : byId(moduleId)?.typeById(typeId)?.icon) ??
      unknownIcon;

  /// Color of a type: its own type color, otherwise the module color (also
  /// without a type), otherwise neutral.
  Color typeColor(String moduleId, String? typeId) {
    final module = byId(moduleId);
    final type = typeId == null ? null : module?.typeById(typeId);
    return type?.color ?? module?.color ?? Colors.blueGrey;
  }
}

/// How the app names an entry in the language of [l]: the name of its type;
/// without a type (not read yet, docs/API.md section 2) the name of the
/// original file, and without that [AppLocalizations.entryTitleFallback]
/// („Dokument“).
String entryTitle(
  AppLocalizations l,
  ModuleCatalog catalog,
  EntrySummary entry,
) {
  if (entry.type case final type?) {
    return catalog.typeName(l, entry.module, type);
  }
  final fileName = entry.fileName?.trim() ?? '';
  return fileName.isEmpty ? l.entryTitleFallback : fileName;
}

/// Provides the [ModuleCatalog] to all pages and dialogs.
///
/// Sits above the `MaterialApp`, so that pages opened with `Navigator.push`
/// find it too.
class ModuleCatalogScope extends InheritedWidget {
  const ModuleCatalogScope({
    super.key,
    required this.catalog,
    required super.child,
  });

  final ModuleCatalog catalog;

  @override
  bool updateShouldNotify(ModuleCatalogScope oldWidget) =>
      catalog != oldWidget.catalog;
}

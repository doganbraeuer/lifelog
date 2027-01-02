import 'package:flutter/widgets.dart';

import '../l10n/app_localizations.dart';
import '../model/kind.dart';

/// A text of the app in the language of the given [AppLocalizations], e.g.
/// `(l) => l.typeLabReport` („Laborbefund“, „Lab report“). Names of modules
/// and types are such functions, so that they follow the app's language.
typedef LocalizedText = String Function(AppLocalizations l);

/// An allowed document type within a module: what the API calls the kind of
/// an entry (docs/API.md 3.33).
class TypeDefinition {
  const TypeDefinition({
    required this.id,
    required this.label,
    required this.icon,
    this.color,
    this.fields = const [],
  });

  /// Value of `type` in the API, e.g. `lab_report`.
  final String id;

  /// Display name in the app's language, e.g. `(l) => l.typeLabReport`.
  final LocalizedText label;
  final IconData icon;

  /// Color of the dot on the timeline axis. It only marks the type, never a
  /// value. If it is missing, the module's color applies.
  final Color? color;

  /// The fields of the kind in the order for display; only the backend
  /// knows them.
  final List<KindField> fields;
}

/// An area of Lifelog, e.g. health or sport.
///
/// All modules use the same screens; they only differ in these settings.
/// A new module is therefore just a new item in `defaultModules`
/// (module_catalog.dart), with its texts in `lib/l10n/app_<language>.arb`.
///
/// Later the modules are meant to come from the backend. An icon cannot be
/// sent as `IconData`; the backend would then send a key like `"heart"`
/// that the app maps to an icon.
class ModuleDefinition {
  const ModuleDefinition({
    required this.id,
    required this.label,
    required this.description,
    required this.icon,
    required this.color,
    required this.types,
    required this.active,
  });

  /// Value of `module` in the API, e.g. `health`.
  final String id;

  /// Display name in the app's language, e.g. `(l) => l.moduleHealth`.
  final LocalizedText label;

  /// Short text on the tile in the „Übersicht“ screen.
  final LocalizedText description;
  final IconData icon;

  /// Base color; the module's color scheme is derived from it.
  final Color color;

  /// Allowed document types. A `type` only ever applies within its module
  /// (docs/API.md, further modules).
  final List<TypeDefinition> types;

  /// The same module with other [types].
  ModuleDefinition withTypes(List<TypeDefinition> types) => ModuleDefinition(
    id: id,
    label: label,
    description: description,
    icon: icon,
    color: color,
    types: types,
    active: active,
  );

  /// `false`: shown as „Bald verfügbar“ and not usable.
  final bool active;

  /// The type with this ID, or `null` if the module does not know it.
  TypeDefinition? typeById(String id) =>
      types.where((t) => t.id == id).firstOrNull;
}

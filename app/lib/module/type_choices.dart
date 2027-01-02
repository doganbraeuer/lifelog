import '../model/entry.dart';
import 'module_catalog.dart';

/// Stands for all types the app has no name for; like them it is called
/// „Dokument“ ([ModuleCatalog.typeName]). No `type` of the API is empty.
const unnamedType = '';

/// [type] as a choice of the timeline's filter: itself, or [unnamedType].
String typeChoice(ModuleCatalog catalog, String moduleId, String type) =>
    catalog.byId(moduleId)?.typeById(type) == null ? unnamedType : type;

/// The choices of the timeline's filter: the types that occur in [entries]
/// with their number, in the order of the catalog, [unnamedType] last.
/// Entries without a type (not read yet, or failed) do not count.
Map<String, int> typeChoices(
  ModuleCatalog catalog,
  String moduleId,
  List<EntrySummary> entries,
) {
  final counts = <String, int>{};
  for (final entry in entries) {
    if (entry.type case final type?) {
      final choice = typeChoice(catalog, moduleId, type);
      counts[choice] = (counts[choice] ?? 0) + 1;
    }
  }
  return {
    for (final type in catalog.types(moduleId)) type.id: ?counts[type.id],
    unnamedType: ?counts[unnamedType],
  };
}

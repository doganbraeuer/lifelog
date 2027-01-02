import 'json_helpers.dart';

/// A kind of entries as the backend lists it (docs/API.md 3.33): the value
/// of `type`, its name, the key of its icon and its fields. The names are in
/// the language of the request.
class Kind {
  const Kind({
    required this.id,
    required this.name,
    required this.icon,
    required this.fields,
  });

  factory Kind.fromJson(Map<String, dynamic> json) => Kind(
    id: readString(json, 'id'),
    name: readString(json, 'name'),
    icon: readString(json, 'icon'),
    fields: readList(json, 'fields', KindField.fromJson),
  );

  /// Value of `type`, e.g. `infusion`.
  final String id;
  final String name;

  /// A short key, e.g. `drip`; `kindIcon` in module_catalog.dart maps it to
  /// a picture.
  final String icon;

  /// In the order for display; empty if the kind has none.
  final List<KindField> fields;

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'icon': icon,
    'fields': [for (final field in fields) field.toJson()],
  };
}

/// A field of a [Kind], e.g. `next` („Nächster Termin“). Its type, its units
/// and whether it has a chart are in the answer too; the app does not need
/// them yet.
class KindField {
  const KindField({required this.id, required this.name});

  factory KindField.fromJson(Map<String, dynamic> json) =>
      KindField(id: readString(json, 'id'), name: readString(json, 'name'));

  /// Value of `field` of a fact.
  final String id;
  final String name;

  Map<String, dynamic> toJson() => {'id': id, 'name': name};
}

/// The kinds of a module with the language their names are in.
class KindsAnswer {
  const KindsAnswer({required this.language, required this.kinds});

  factory KindsAnswer.fromJson(Map<String, dynamic> json) => KindsAnswer(
    language: readString(json, 'language'),
    kinds: readList(json, 'kinds', Kind.fromJson),
  );

  /// Tag of the app's language when it asked, e.g. `de`.
  final String language;

  /// In the order for display.
  final List<Kind> kinds;

  Map<String, dynamic> toJson() => {
    'language': language,
    'kinds': [for (final kind in kinds) kind.toJson()],
  };
}

import 'package:flutter/material.dart';

import '../l10n/l10n.dart';
import '../model/entry.dart';
import '../module/module_catalog.dart';

/// [name] with a zero-width space after every „_“, „-“ and „.“, so a long
/// file name wraps there („modelerror_brief2.“ / „pdf“) and not in the
/// middle of a word.
String breakableFileName(String name) =>
    name.replaceAllMapped(_breakAfter, (match) => '${match[0]}$zeroWidthSpace');

final _breakAfter = RegExp(r'[_\-.]');

/// U+200B: invisible, but a line may break there.
final zeroWidthSpace = String.fromCharCode(0x200B);

/// A file name that wraps after „_“, „-“ and „.“. A screen reader gets the
/// name without the invisible characters.
class FileNameText extends StatelessWidget {
  const FileNameText(
    this.name, {
    super.key,
    this.style,
    this.maxLines,
    this.overflow,
  });

  final String name;
  final TextStyle? style;
  final int? maxLines;
  final TextOverflow? overflow;

  @override
  Widget build(BuildContext context) => Text(
    breakableFileName(name),
    semanticsLabel: name,
    style: style,
    maxLines: maxLines,
    overflow: overflow,
  );
}

/// [entryTitle] as text: a file name (entry not read yet) as a
/// [FileNameText], a type name as it is.
class EntryTitleText extends StatelessWidget {
  const EntryTitleText(
    this.entry, {
    super.key,
    this.style,
    this.maxLines,
    this.overflow,
  });

  final EntrySummary entry;
  final TextStyle? style;
  final int? maxLines;
  final TextOverflow? overflow;

  @override
  Widget build(BuildContext context) {
    final title = entryTitle(context.l10n, ModuleCatalog.of(context), entry);
    if (entry.type == null && title == entry.fileName?.trim()) {
      return FileNameText(
        title,
        style: style,
        maxLines: maxLines,
        overflow: overflow,
      );
    }
    return Text(title, style: style, maxLines: maxLines, overflow: overflow);
  }
}

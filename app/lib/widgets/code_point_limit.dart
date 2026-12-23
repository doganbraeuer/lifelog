import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show CharacterRange;

/// The API counts Unicode code points. A cut still has to fall between
/// whole grapheme clusters, even if this leaves a little room unused.
///
/// Not together with `maxLength` of the field: that brings a limiter of its
/// own, which counts visible characters. What it also does, telling a screen
/// reader the maximum length, `Semantics(maxValueLength: …)` around the field
/// does instead; it becomes part of the field's own node.
class CodePointLimit extends TextInputFormatter {
  CodePointLimit(this.limit, {this.trim = false});

  final int limit;
  final bool trim;

  // Keep one formatter per field. A keyboard can change the provisional
  // text several times before it commits a word.
  ({TextEditingValue before, String text})? _composition;

  int count(String text) => (trim ? text.trim() : text).runes.length;

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    // Flutter skips formatters when the keyboard only marks a word.
    // Dictation can also replace the text directly on the controller.
    // Reuse the starting value only while editing the same composition.
    final pending = _composition;
    final before =
        pending != null &&
            !oldValue.composing.isCollapsed &&
            pending.text == oldValue.text
        ? pending.before
        : oldValue;
    if (!newValue.composing.isCollapsed) {
      _composition = (before: before, text: newValue.text);
      return newValue;
    }
    _composition = null;
    final text = newValue.text;
    final length = count(text);
    if (length <= limit) return newValue;

    // An overlong transcript can be shortened or corrected. Reject
    // growth by undoing just this edit, without cutting the original.
    final previous = count(before.text);
    if (previous > limit) {
      return length <= previous
          ? newValue
          : before.copyWith(composing: TextRange.empty);
    }
    if (previous == limit &&
        oldValue.composing.isCollapsed &&
        oldValue.selection.isCollapsed) {
      return oldValue;
    }

    // Remove excess input just before the caret, preserving the suffix
    // of a paste in the middle. TextEditingValue.replaced adjusts the
    // selection in UTF-16 units.
    final end = trim ? text.trimRight().length : text.length;
    final caret = newValue.selection.extentOffset;
    final keepSuffix =
        caret > 0 &&
        caret < end &&
        oldValue.text.endsWith(text.substring(caret));
    var excess = length - limit;
    final range = CharacterRange.at(text, keepSuffix ? caret : end);
    range.expandBackWhile((cluster) {
      if (excess <= 0) return false;
      excess -= cluster.runes.length;
      return true;
    });
    return newValue.replaced(
      TextRange(
        start: range.stringBeforeLength,
        end: text.length - range.stringAfterLength,
      ),
      '',
    );
  }
}

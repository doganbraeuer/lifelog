import 'dart:ui';

import 'app_localizations.dart';
import 'formats.dart';

// Rules of language that are more than a text with placeholders: lists,
// singular and plural of a typed unit, a capital first letter. Pure
// functions without a BuildContext, so that screens, the background isolate
// of the reminders and tests use the same ones.

/// [items] as a list in a sentence: „a“, „a und b“, „a, b und c“; in English
/// “a, b, and c”. Joined with the list patterns of CLDR from the ARB files
/// (`listTwo`, `listStart`, `listMiddle`, `listEnd`), so that every language
/// decides about its own commas and its own „und“.
String joinList(AppLocalizations l, List<String> items) {
  switch (items) {
    case []:
      return '';
    case [final only]:
      return only;
    case [final first, final second]:
      return l.listTwo(first, second);
  }
  var joined = l.listEnd(items[items.length - 2], items.last);
  for (var i = items.length - 3; i > 0; i--) {
    joined = l.listMiddle(items[i], joined);
  }
  return l.listStart(items.first, joined);
}

/// Units whose plural differs, singular → plural, by language. A unit is
/// free text, so the user may have typed either form, in any language.
///
/// The same word twice is a word of this language that stays as typed. It
/// keeps another language's table from changing it: without them „2 Dose“
/// and „2 Pack“ would become “2 Doses” and “2 Packs” in a German app.
const _unitPlurals = {
  'de': {
    'Tablette': 'Tabletten',
    'Kapsel': 'Kapseln',
    'Portion': 'Portionen',
    'Tasse': 'Tassen',
    'Glas': 'Gläser',
    'Flasche': 'Flaschen',
    'Dosis': 'Dosen',
    'Spritze': 'Spritzen',
    'Packung': 'Packungen',
    'Hub': 'Hübe',
    'Dose': 'Dose',
    'Pack': 'Pack',
  },
  'en': {
    'tablet': 'tablets',
    'capsule': 'capsules',
    'portion': 'portions',
    'cup': 'cups',
    'glass': 'glasses',
    'bottle': 'bottles',
    'dose': 'doses',
    'syringe': 'syringes',
    'pack': 'packs',
    'puff': 'puffs',
    'piece': 'pieces',
    'drop': 'drops',
  },
};

/// By language: both forms in lowercase → (singular, plural).
final _unitForms = {
  for (final MapEntry(key: language, value: plurals) in _unitPlurals.entries)
    language: {
      for (final MapEntry(key: singular, value: plural) in plurals.entries) ...{
        singular.toLowerCase(): (singular, plural),
        plural.toLowerCase(): (singular, plural),
      },
    },
};

/// [unit] in the form that goes with [amount]: singular for 1 („1
/// Tablette“), plural for anything else („2 Tabletten“, „0,5 Tabletten“),
/// whichever form was typed. 1 means 1 as displayed, so a sum like
/// 0.1 + 0.9 counts as 1 too.
///
/// The unit is what the user typed and is never translated, so a German
/// unit keeps its German plural in an English app („2 Tabletten“) and the
/// other way round. The table of the app's language comes first: „Portion“
/// gets „Portionen“ in German and “Portions” in English.
///
/// The case stays as typed („tabletten“ → „tablette“, „GLAS“ → „GLÄSER“).
/// Units in no table stay unchanged („Stück“, „ml“).
String unitFor(double amount, String unit, Locale locale) {
  final typed = unit.toLowerCase();
  final forms =
      _unitForms[locale.languageCode]?[typed] ??
      _unitForms.values.map((table) => table[typed]).nonNulls.firstOrNull;
  if (forms == null) return unit;
  final (singular, plural) = forms;
  if (singular == plural) return unit;
  final form = formatLocalizedAmount(amount, locale) == '1' ? singular : plural;
  if (unit == typed) return form.toLowerCase();
  if (unit.length > 1 && unit == unit.toUpperCase()) return form.toUpperCase();
  return capitalize(form);
}

/// [text] with a capital first letter. Scripts without capital letters
/// (Arabic, Chinese, Georgian, …) stay as they are.
String capitalize(String text) {
  if (text.isEmpty) return text;
  // A whole character, not half of a surrogate pair.
  final first = String.fromCharCode(text.runes.first);
  return first.toUpperCase() + text.substring(first.length);
}

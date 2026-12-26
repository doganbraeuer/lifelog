import 'package:flutter/material.dart';

import '../model/known_units.dart';

/// A number: digits, joined by `.`, `,`, `:` or `/` (`400`, `2,5`,
/// `1.000`, `12.11.2026`, `8:30`, `130/85`), or `½`, `¼`, `¾`, alone or
/// right after them (`1½`). Not inside a word, so the `1` in `HbA1c` or the
/// `12` in `B12` is no number of its own.
final _number = RegExp(
  r'(?<![\p{L}\p{N}])(?:\d+(?:[.,:/]\d+)*[½¼¾]?|[½¼¾])',
  unicode: true,
);

/// A unit word right after a number or after `pro` or `per`: at most one
/// space before it, then a letter, `°` or `%`. Inside it may have digits,
/// `/`, and dots or hyphens between letters (`mg/dl`, `m²`, `µg`, `I.E`,
/// `Milli-Units`). A dot at the end of a sentence is not part of it.
final _word = RegExp(
  r'[   ]?([\p{L}°%][\p{L}\p{N}°%/]*(?:[.\-][\p{L}\p{N}°%/]+)*)',
  unicode: true,
);

/// `pro`, `je` or `per` between two unit words (`Milliunits pro Liter`,
/// `milliunits per liter`, `mg PER day`).
final _per = RegExp(
  r'[   ](?:pro|je|[Pp][Ee][Rr])(?![\p{L}\p{N}])',
  unicode: true,
);

/// The German month names, also Austrian, with the usual abbreviations. The
/// names as in source_marks.dart.
const _germanMonths =
    'januar|jänner|jaenner|februar|feber|märz|maerz|april|mai|juni|juli|'
    'august|september|oktober|november|dezember|'
    r'(?:jan|jän|feb|mär|mrz|apr|jun|jul|aug|sept?|okt|nov|dez)\.?';

/// The English month names with the usual abbreviations.
const _englishMonths =
    'january|february|march|april|may|june|july|august|september|october|'
    r'november|december|(?:jan|feb|mar|apr|jun|jul|aug|sept?|oct|nov|dec)\.?';

/// A month name as a word of its own, then one space and a year: `Juni `,
/// `Jänner `, `Jän. `, `Oct `. [_findDates] uses it to find years like
/// `Juni 2029`.
final _month = RegExp(
  r'(?<![\p{L}\p{N}])'
  '(?:$_germanMonths|$_englishMonths)'
  r'[   ](?=\d{4}(?![\p{N}]|[.,:/]\d))',
  unicode: true,
  caseSensitive: false,
);

/// A German month name at the start of a match of [_month].
final _germanMonth = RegExp(
  '(?:$_germanMonths)'
  r'(?![\p{L}\p{N}])',
  unicode: true,
  caseSensitive: false,
);

/// A day of a month, also with an English ending.
const _day = '(?:0?[1-9]|[12][0-9]|3[01])(?:st|nd|rd|th)?';

/// An English month name and a day, then a year: `October 14, `,
/// `Oct 14th `.
final _monthAndDay = RegExp(
  r'(?<![\p{L}\p{N}])'
  '(?:$_englishMonths)'
  r'[   ]'
  '$_day'
  r'(?:,[   ]?|[   ])'
  '$_yearAhead',
  unicode: true,
  caseSensitive: false,
);

/// An English month name after a day, with a comma before the year:
/// `October, ` in `14 October, 2026`. Without a comma: [_month].
final _monthAndComma = RegExp(
  r'(?<=(?<![\p{L}\p{N}]|\d[.,:/])'
  '$_day'
  r'(?:[   ]of)?[   ])'
  '(?:$_englishMonths)'
  r',[   ]?'
  '$_yearAhead',
  unicode: true,
  caseSensitive: false,
);

/// A year in an English date: only 1900 to 2099, because an amount can
/// follow a day and a month as well (`On October 14, 2500 ml …`).
const _yearAhead = r'(?=(?:19|20)\d{2}(?![\p{L}\p{N}]|[.,:/]\d))';
final _englishYear = RegExp(_yearAhead, unicode: true);

/// The dates with a month name in [text]: where a month name before a year
/// starts, and where the year starts (`im Juni 2029 fällig`). Neither the
/// month (`14 October 2026`) nor the word after the year is a unit.
///
/// In the English forms the year can be an amount: with a known unit after
/// it, it is one and keeps the unit (`On October 14, 2000 ml …`). Right
/// after a German month name the number always counts as a year (`April 2000
/// ml`).
({Set<int> months, Set<int> years}) _findDates(String text) {
  final months = <int>{};
  final years = <int>{};
  bool isAmount(int start) => isFollowedByUnit(text, start + 4);
  for (final month in _month.allMatches(text)) {
    final german = _germanMonth.matchAsPrefix(text, month.start) != null;
    final english =
        _englishYear.matchAsPrefix(text, month.end) != null &&
        !isAmount(month.end);
    if (german || english) years.add(month.end);
    if (english) months.add(month.start);
  }
  for (final month in _monthAndComma.allMatches(text)) {
    if (isAmount(month.end)) continue;
    months.add(month.start);
    years.add(month.end);
  }
  for (final date in _monthAndDay.allMatches(text)) {
    if (!isAmount(date.end)) years.add(date.end);
  }
  return (months: months, years: years);
}

/// Words that often follow a number but are no unit (`12.11.2026 nach dem
/// Termin`, `3 bis 5`, `130 over 85`). After them only the number is marked.
/// One set per language; both always count, because the language of a text
/// says nothing about the language of the app.
///
/// Before adding a word: it must be no unit in German or English. An English
/// word in capitals does not count: it is rather a short form (`2 ITS`).
bool _isNoUnit(String word) {
  final lower = word.toLowerCase();
  return _germanNotUnits.contains(lower) ||
      (_englishNotUnits.contains(lower) && word != word.toUpperCase());
}

const _germanNotUnits = {
  'ab', 'aber', 'als', 'also', 'am', 'an', 'auch', 'auf', 'aus', 'bei', //
  'bis', 'bzw', 'ca', 'circa', 'danach', 'dann', 'das', 'dem', 'den', //
  'der', 'des', 'die', 'durch', 'ein', 'eine', 'einem', 'einen', 'einer', //
  'eines', 'er', 'es', 'etwa', 'für', 'gegen', 'hat', 'haben', 'hatte', //
  'ich', 'im', 'in', 'ist', 'jeweils', 'kein', 'keine', 'laut', 'mit', //
  'nach', 'nicht', 'noch', 'ohne', 'oder', 'seit', 'sie', 'sind', 'so', //
  'sowie', 'um', 'und', 'unter', 'über', 'vom', 'von', 'vor', 'war', //
  'waren', 'wie', 'wir', 'wird', 'werden', 'wurde', 'wurden', 'zu', 'zum', //
  'zur',
};

/// Left out, because they are a unit too: `a` (year), `are` (area), `as`
/// (ampere-second), `at` (technical atmosphere), `be` (Broteinheit), `can`,
/// `he` (Hounsfield-Einheit), `i` (a misread litre), `my` (µ), `we`
/// (Wärmeeinheit). For `to` see [_to].
const _englishNotUnits = {
  'above', 'according', 'after', 'also', 'and', 'because', 'been', //
  'before', 'below', 'between', 'both', 'but', 'by', 'did', 'does', //
  'during', 'each', 'for', 'from', 'had', 'has', 'have', 'her', //
  'here', 'his', 'if', 'into', 'is', 'it', 'its', 'may', 'not', 'of', //
  'on', 'only', 'or', 'our', 'over', 'she', 'should', 'since', 'still', //
  'than', 'that', 'the', 'their', 'then', 'there', 'these', 'they', //
  'this', 'those', 'through', 'under', 'until', 'was', 'were', 'when', //
  'where', 'which', 'while', 'who', 'will', 'with', 'without', 'would', //
  'you', 'your',
};

/// `to` before another number (`3 to 5 tablets`). Alone it can be the
/// German short form of a tonne (`5 to`), so it is not in [_englishNotUnits].
final _to = RegExp(r'[   ]?to(?=[   ][\d½¼¾])', caseSensitive: false);

/// Finds numbers and the unit word right after them, e.g. `400 Milligramm`,
/// `2,5 Milliunits pro Liter`, `130/85 mmHg` or `37,6 °C`. The ranges are
/// sorted and do not overlap.
///
/// Speech recognition can write a real but wrong unit (`mL pro Liter`
/// instead of `Milliunits pro Liter`). No check catches that, only the
/// reader, so these places are marked for checking.
///
/// Generous on purpose: any word right after a number counts as its unit,
/// unless it is a common function word ([_isNoUnit]) or the number is a year
/// of a date with a month name (`Juni 2029`, [_findDates]). With a list of
/// known units, an unusual or misspelled unit would stay unmarked, and that
/// is exactly the case that matters.
List<TextRange> findQuantities(String text) {
  final ranges = <TextRange>[];
  final dates = _findDates(text);
  for (final number in _number.allMatches(text)) {
    // A digit inside the previous unit (`mg/2`) starts nothing new.
    if (ranges.isNotEmpty && number.start < ranges.last.end) continue;
    var end = number.end;
    // Also a year inside the number: `October 14,2026`.
    final isYear = dates.years.any((y) => y >= number.start && y < number.end);
    final unitEnd = isYear ? null : _unitEnd(text, end, dates.months);
    if (unitEnd != null) {
      end = unitEnd;
      // „… pro Liter“ belongs to the unit as well.
      final per = _per.matchAsPrefix(text, end);
      final perEnd = per == null ? null : _unitEnd(text, per.end, dates.months);
      if (perEnd != null) end = perEnd;
    }
    ranges.add(TextRange(start: number.start, end: end));
  }
  return ranges;
}

/// End of the unit word that starts at [start], or `null` if there is none.
/// `pro Tag` right after a number (`3 pro Tag`) counts as one unit. A month
/// name that starts at one of [months] is none.
int? _unitEnd(String text, int start, Set<int> months) {
  final match = _word.matchAsPrefix(text, start);
  if (match == null) return null;
  if (_to.matchAsPrefix(text, start) != null) return null;
  final word = match.group(1)!;
  if (_isNoUnit(word)) return null;
  if (months.contains(match.end - word.length)) return null;
  if (const {'pro', 'je', 'per'}.contains(word.toLowerCase())) {
    return _unitEnd(text, match.end, months);
  }
  return match.end;
}

/// Text controller that marks numbers and units ([findQuantities]) while
/// [highlightQuantities] is on. The text itself stays plain: the marks are
/// only drawn, they are never part of [text].
class QuantityHighlightController extends TextEditingController {
  QuantityHighlightController({super.text});

  var _highlightQuantities = false;

  bool get highlightQuantities => _highlightQuantities;

  set highlightQuantities(bool value) {
    if (value == _highlightQuantities) return;
    _highlightQuantities = value;
    notifyListeners(); // the field draws itself again
  }

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    if (!_highlightQuantities) {
      return super.buildTextSpan(
        context: context,
        style: style,
        withComposing: withComposing,
      );
    }
    final colors = Theme.of(context).colorScheme;
    return TextSpan(
      style: style,
      children: quantitySpans(
        text,
        findQuantities(text),
        // The word the keyboard is still working on, underlined as usual.
        composing: withComposing && value.isComposingRangeValid
            ? value.composing
            : TextRange.empty,
        // Only background and weight: the text color stays the field's, so
        // the marks turn grey with the rest while the field is disabled
        // (during saving). Bold, so the marks do not rely on color alone.
        marked: TextStyle(
          backgroundColor: colors.tertiaryContainer,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

/// Splits [text] into spans: [marked] for the [quantities], an underline
/// for the [composing] range (like Flutter's own [TextEditingController]).
/// Together the spans give back [text] unchanged.
@visibleForTesting
List<TextSpan> quantitySpans(
  String text,
  List<TextRange> quantities, {
  TextRange composing = TextRange.empty,
  required TextStyle marked,
}) {
  const underline = TextStyle(decoration: TextDecoration.underline);
  final spans = <TextSpan>[];

  void add(int start, int end, TextStyle? style) {
    if (start >= end) return;
    if (!composing.isValid ||
        composing.isCollapsed ||
        composing.end <= start ||
        composing.start >= end) {
      spans.add(TextSpan(text: text.substring(start, end), style: style));
      return;
    }
    final from = composing.start.clamp(start, end);
    final to = composing.end.clamp(start, end);
    if (start < from) {
      spans.add(TextSpan(text: text.substring(start, from), style: style));
    }
    spans.add(
      TextSpan(
        text: text.substring(from, to),
        style: style?.merge(underline) ?? underline,
      ),
    );
    if (to < end) {
      spans.add(TextSpan(text: text.substring(to, end), style: style));
    }
  }

  var position = 0;
  for (final quantity in quantities) {
    add(position, quantity.start, null);
    add(quantity.start, quantity.end, marked);
    position = quantity.end;
  }
  add(position, text.length, null);
  return spans;
}

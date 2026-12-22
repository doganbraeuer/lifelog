/// Which lines of a source passage are marked in the full text of its entry.
///
/// The excerpt of a source is a whole chunk. In a short document that is
/// often the whole text, so marking the excerpt would mark everything. Instead
/// only the lines that match the answer sentence citing the source are
/// marked, and rather nothing than too much:
///
/// 1. The anchor is the answer sentence (or sentences) with `[n]` for this
///    source. The question counts with half weight.
/// 2. Terms are numbers, dates, units and words of at least 3 characters
///    ([findTerms]).
/// 3. The text is split into segments: lines, long lines into sentences.
///    Only segments inside the passage can be marked.
/// 4. A term weighs its base weight ([Term.baseWeight]) times its rarity:
///    1 / the number of segments in the whole text that contain it.
/// 5. A segment qualifies only with a number from the anchor or at least two
///    different rare words from the anchor (see [markPassage]).
/// 6. At most [maxMarkedSegments] segments with at least [minScoreShare] of
///    the best score are marked, and never more than [maxMarkedShare] of the
///    text.
library;

import 'answer.dart';
import 'citations.dart';
import 'excerpt_location.dart';
import 'known_units.dart';
import 'verification.dart';

/// At most this many segments are marked for one source.
const maxMarkedSegments = 3;

/// A segment is marked only with at least this share of the best score.
const minScoreShare = 0.6;

/// Nothing is marked if the marks would cover more than this share of the
/// characters of the whole text.
const maxMarkedShare = 0.35;

/// Lines longer than this (characters) are split into sentences.
const maxSegmentLength = 200;

/// A word with at least this rarity counts as rare.
const minRarity = 0.5;

/// The marks for one source card.
///
/// [current] are the lines of this source (marked strongly), [others] the
/// lines of the other sources from the same entry (marked lightly). Both
/// can be empty. [scrollTo] is the first line of this source, or the whole
/// passage if nothing is marked, so the view scrolls to its start.
typedef SourceMarks = ({
  List<TextLocation> current,
  List<TextLocation> others,
  TextLocation scrollTo,
});

/// The marks of [source] in [fullText], together with the light marks of the
/// other sources in [sameEntry] (this one may be included).
///
/// Returns `null` if the passage of [source] is not found in [fullText].
SourceMarks? markSources({
  required String fullText,
  required Source source,
  required List<Source> sameEntry,
  required String answer,
  required String question,
}) {
  final passage = locateExcerpt(fullText, source.excerpt);
  if (passage == null) return null;
  final current = markPassage(
    fullText: fullText,
    passage: passage,
    answer: answer,
    number: source.number,
    question: question,
  );
  // The 35 % hold for all marks together: another source is only added
  // while the total stays below it.
  final limit = maxMarkedShare * fullText.runes.length;
  var marked = _length(current);
  final others = <TextLocation>[];
  for (final other in sameEntry) {
    if (other.number == source.number) continue;
    final otherPassage = locateExcerpt(fullText, other.excerpt);
    if (otherPassage == null) continue;
    final lines = [
      for (final line in markPassage(
        fullText: fullText,
        passage: otherPassage,
        answer: answer,
        number: other.number,
        question: question,
      ))
        if (![...current, ...others].any((l) => _overlaps(l, line))) line,
    ];
    final length = _length(lines);
    if (marked + length > limit) continue;
    marked += length;
    others.addAll(lines);
  }
  return (
    current: current,
    others: others,
    scrollTo: current.isEmpty ? passage : current.first,
  );
}

/// The segments of [fullText] inside [passage] to mark for source [number],
/// in text order. Empty if nothing should be marked.
///
/// A segment qualifies if it contains a number from the anchor, or at least
/// two different words from the anchor with a rarity of at least
/// [minRarity]. A date alone qualifies a segment only if the anchor has no
/// other number and no rare word, because the date of a document often
/// stands in its header as well. Terms of the [question] only add to the
/// score (half weight); they never qualify a segment.
List<TextLocation> markPassage({
  required String fullText,
  required TextLocation passage,
  required String answer,
  required int number,
  required String question,
}) {
  final anchor = findTerms(anchorText(answer, number));
  if (anchor.isEmpty) return const [];
  final fromQuestion = findTerms(question).difference(anchor);

  final segments = splitSegments(fullText);
  final segmentTerms = [
    for (final (start, end) in segments)
      findTerms(fullText.substring(start, end)),
  ];
  final rarity = <Term, double>{
    for (final term in {...anchor, ...fromQuestion})
      term: _rarity(term, segmentTerms),
  };

  final anchorNumbers = anchor.where((t) => t.kind == TermKind.number).toSet();
  final anchorDates = anchor.where((t) => t.kind == TermKind.date).toSet();
  final rareWords = anchor
      .where((t) => t.kind == TermKind.word && rarity[t]! >= minRarity)
      .toSet();
  final datesQualify = anchorNumbers.isEmpty && rareWords.isEmpty;

  bool qualifies(Set<Term> terms) =>
      terms.any(anchorNumbers.contains) ||
      terms.where(rareWords.contains).length >= 2 ||
      (datesQualify && terms.any(anchorDates.contains));

  double score(Set<Term> terms) {
    var sum = 0.0;
    for (final term in terms) {
      final weight = anchor.contains(term)
          ? 1.0
          : fromQuestion.contains(term)
          ? 0.5
          : 0.0;
      if (weight > 0) sum += term.baseWeight * rarity[term]! * weight;
    }
    return sum;
  }

  final (passageStart, passageEnd) = passage.utf16Range(fullText);
  final candidates = <((int, int), double)>[];
  for (final (start, end) in segments) {
    if (end <= passageStart || start >= passageEnd) continue;
    // A segment that sticks out of the passage is cut at its border.
    final range = _trim(
      fullText,
      start < passageStart ? passageStart : start,
      end > passageEnd ? passageEnd : end,
    );
    if (range == null) continue;
    final terms = findTerms(fullText.substring(range.$1, range.$2));
    if (!qualifies(terms)) continue;
    final points = score(terms);
    if (points > 0) candidates.add((range, points));
  }
  if (candidates.isEmpty) return const [];

  // Best first; with the same score the earlier one.
  candidates.sort((a, b) {
    final byScore = b.$2.compareTo(a.$2);
    return byScore != 0 ? byScore : a.$1.$1.compareTo(b.$1.$1);
  });
  final best = candidates.first.$2;
  final chosen =
      candidates
          .where((c) => c.$2 >= minScoreShare * best)
          .take(maxMarkedSegments)
          .map((c) => c.$1)
          .toList()
        ..sort((a, b) => a.$1.compareTo(b.$1));

  final locations = [
    for (final (start, end) in chosen) _toLocation(fullText, start, end),
  ];
  if (_length(locations) > maxMarkedShare * fullText.runes.length) {
    return const [];
  }
  return locations;
}

/// The answer sentences that cite source [number], without any citations
/// (otherwise the `1` of `[1]` would count as a number). Empty if no
/// sentence cites it.
String anchorText(String answer, int number) {
  final cited = findCitations(
    answer,
  ).where((c) => c.number == number).toList();
  if (cited.isEmpty) return '';
  return [
    for (final (start, end) in splitSentences(answer))
      if (cited.any((c) => c.start >= start && c.start < end))
        answer.substring(start, end).replaceAll(_citationList, ' '),
  ].join('\n');
}

/// Splits [text] into sentences: after `.`, `!` or `?` (and closing quotes)
/// followed by whitespace, and at line breaks. Citations right after the end
/// of a sentence (`… 84 ng/ml. [1]`) belong to it.
///
/// Not split: inside numbers and dates (`2.1`, `14.10.2026`), after common
/// abbreviations (`Dr.`, `z. B.`, `ca.`, `approx.`), between a day and a
/// month name (`14. Oktober`) and before a lowercase letter or digit.
///
/// Returns trimmed, non-empty ranges as UTF-16 indices (for `substring`).
List<(int, int)> splitSentences(String text) {
  final ranges = <(int, int)>[];
  var at = 0;
  void cut(int end, int next) {
    final range = _trim(text, at, end);
    if (range != null) ranges.add(range);
    at = next;
  }

  for (final match in _sentenceEnd.allMatches(text)) {
    if (match.start < at) continue;
    if (match[0] == '\n') {
      cut(match.start, match.end);
      continue;
    }
    if (_keepsSentence(text, match)) continue;
    cut(match.end, match.end);
  }
  cut(text.length, text.length);
  return ranges;
}

/// The segments of [text]: its lines, trimmed and non-empty; a line longer
/// than [maxSegmentLength] split into sentences. UTF-16 indices.
List<(int, int)> splitSegments(String text) {
  final segments = <(int, int)>[];
  var start = 0;
  while (start <= text.length) {
    var end = text.indexOf('\n', start);
    if (end < 0) end = text.length;
    final line = _trim(text, start, end);
    if (line != null) {
      final (from, to) = line;
      if (to - from > maxSegmentLength) {
        for (final (s, e) in splitSentences(text.substring(from, to))) {
          segments.add((from + s, from + e));
        }
      } else {
        segments.add(line);
      }
    }
    start = end + 1;
  }
  return segments;
}

/// Kind of a [Term].
enum TermKind { number, date, unit, word }

/// A term of a text that can match a line: normalized, so that equal
/// values compare equal.
class Term {
  const Term(this.kind, this.text);

  final TermKind kind;

  /// Normalized: lowercase, ä → ae, ö → oe, ü → ue, ß → ss; in numbers `,`
  /// → `.`; a date as `d.m.yyyy`; a unit in one spelling (`µ`, `%`).
  final String text;

  /// Base weight: a number says most, a date less (it is often in the header
  /// too), a word in between, a unit least (often on every line).
  double get baseWeight => switch (kind) {
    TermKind.number => 3,
    TermKind.date => 1.5,
    TermKind.word => 2,
    TermKind.unit => 1,
  };

  @override
  bool operator ==(Object other) =>
      other is Term && other.kind == kind && other.text == text;

  @override
  int get hashCode => Object.hash(kind, text);

  @override
  String toString() => '${kind.name}:$text';
}

/// The terms of [text]: numbers (`2,1` and `2.1` equal; also `130/85`),
/// dates (`02.09.2026`, `2.9.2026`, `2026-09-02`, `2. September 2026`,
/// `Sep 2, 2026` and `2nd of September 2026` equal), units from a fixed
/// list (`mg/dl`, `mmol/l`, `%`, `mmHg`, …) and words of at least 3
/// characters that are not filler or general words of any language
/// (`Befund`, `Wert`, `result`, …). Umlauts and ß do not matter, nor does
/// case, except for filler words that are more than that in another
/// spelling ([_MarkLanguage.ignoredLowercase]).
Set<Term> findTerms(String text) {
  final terms = <Term>{};
  for (final match in _termMatches(text)) {
    if (match[1] ?? match[2] case final date?) {
      terms.add(_writtenDate(date));
    } else if (match[3] != null) {
      terms.add(
        Term(
          TermKind.date,
          '${int.parse(match[5]!)}.${int.parse(match[4]!)}.${match[3]}',
        ),
      );
    } else if (match[6] != null) {
      terms.add(_number(match[6]!));
    } else if (match[7] != null) {
      final unit = match[7]!.toLowerCase().replaceAll('μ', 'µ');
      terms.add(Term(TermKind.unit, _unitAliases[unit] ?? unit));
    } else {
      final word = match[8]!;
      if (word.length < 3) continue;
      final normalized = _normalize(word);
      if (_isIgnored(text, match, normalized)) continue;
      terms.add(Term(TermKind.word, normalized));
    }
  }
  return terms;
}

/// The matches of [_term] in [text]. In a form without a dot the year can
/// be an amount (`October 14, 2000 ml`). With a unit after it, it is one,
/// and the place is read again without these forms.
Iterable<RegExpMatch> _termMatches(String text) sync* {
  var at = 0;
  while (true) {
    var match = _term.allMatches(text, at).firstOrNull;
    if (match == null) return;
    if (match[2] != null && isFollowedByUnit(text, match.end)) {
      match = _termWithAmounts.matchAsPrefix(text, match.start)! as RegExpMatch;
    }
    yield match;
    at = match.end;
  }
}

/// Whether the word [match] is a filler or general word of any language. The
/// words of [_MarkLanguage.ignoredWords] always are. The others are not in
/// capitals, because that is a short form (`ARE`, `HAD`), and not next to a
/// hyphen, because that is a longer word (`Cut-off`, `Burn-out`).
bool _isIgnored(String text, RegExpMatch match, String normalized) {
  if (_ignoredWords.contains(normalized)) return true;
  final word = match[0]!;
  if (word == word.toUpperCase()) return false;
  if (_hyphenBefore.matchAsPrefix(text, match.start) != null ||
      _hyphenAfter.matchAsPrefix(text, match.end) != null) {
    return false;
  }
  return _ignoredUnlessShortForm.contains(normalized) ||
      (word == word.toLowerCase() && _ignoredLowercase.contains(normalized));
}

/// A date with a month name, in any form of [_MarkLanguage.dates]: the first
/// number is the day, the last one the year.
Term _writtenDate(String text) {
  final numbers = _digits.allMatches(text);
  final month = _letters
      .allMatches(text)
      .map((word) => _monthNumbers[_normalize(word[0]!)])
      .nonNulls
      .first;
  return Term(
    TermKind.date,
    '${int.parse(numbers.first[0]!)}.$month.${numbers.last[0]}',
  );
}

/// A number, or a date if it has the form `d.m.yyyy` (also `dd.mm.yy`).
Term _number(String digits) {
  final date = _numericDate.firstMatch(digits);
  if (date != null) {
    return Term(
      TermKind.date,
      '${int.parse(date[1]!)}.${int.parse(date[2]!)}.${date[3]}',
    );
  }
  return Term(TermKind.number, digits.replaceAll(',', '.'));
}

double _rarity(Term term, List<Set<Term>> segmentTerms) {
  final count = segmentTerms.where((terms) => terms.contains(term)).length;
  return count == 0 ? 0 : 1 / count;
}

String _normalize(String word) => word
    .toLowerCase()
    .replaceAll('ä', 'ae')
    .replaceAll('ö', 'oe')
    .replaceAll('ü', 'ue')
    .replaceAll('ß', 'ss')
    // The old long s: a pattern that ignores case takes it for an s.
    .replaceAll('\u017f', 's');

/// [start]–[end] without whitespace at both ends, or `null` if nothing is
/// left.
(int, int)? _trim(String text, int start, int end) {
  while (start < end && _isSpace(text.codeUnitAt(start))) {
    start++;
  }
  while (end > start && _isSpace(text.codeUnitAt(end - 1))) {
    end--;
  }
  return start < end ? (start, end) : null;
}

bool _isSpace(int unit) =>
    unit == 0x20 || (unit >= 0x09 && unit <= 0x0D) || unit == 0xA0;

/// A UTF-16 range of [text] as a [TextLocation] in code points.
TextLocation _toLocation(String text, int start, int end) {
  final from = text.substring(0, start).runes.length;
  return TextLocation(
    start: from,
    end: from + text.substring(start, end).runes.length,
  );
}

int _length(Iterable<TextLocation> locations) =>
    locations.fold(0, (sum, l) => sum + l.end - l.start);

bool _overlaps(TextLocation a, TextLocation b) =>
    a.start < b.end && b.start < a.end;

/// Whether the sentence end [match] is none: after an abbreviation or title,
/// between a day and a month name (`14. Oktober`), before a lowercase letter
/// or a digit.
bool _keepsSentence(String text, RegExpMatch match) {
  final next = _nextWord.matchAsPrefix(text, match.end);
  if (next != null) {
    final word = next[1]!;
    if (match[0] == '.' &&
        _monthNumbers.containsKey(_normalize(word)) &&
        _dayAtEnd.hasMatch(text.substring(0, match.start))) {
      return true;
    }
    final first = word[0];
    if (first != first.toUpperCase() || RegExp(r'\d').hasMatch(first)) {
      return true;
    }
  }
  if (match[0] != '.') return false;
  final before = _wordBefore.firstMatch(text.substring(0, match.start));
  if (before == null) return false;
  final word = before[1]!;
  return _abbreviations.contains(word.toLowerCase()) || _titles.contains(word);
}

/// The end of a sentence (punctuation, closing quotes, citations right after
/// it), followed by whitespace or the end; or a line break.
final _sentenceEnd = RegExp(
  r'\n|[.!?]+["“”»«)]*(?:\s*\[\d+(?:\s*,\s*\d+)*\])*(?=\s|$)',
);

final _nextWord = RegExp(r'\s+([\p{L}\p{N}]+)', unicode: true);
final _wordBefore = RegExp(r'(?<![\p{L}])(\p{L}+)$', unicode: true);

/// A day from 1 to 31 at the end, not the last digits of a number (`14.2`).
final _dayAtEnd = RegExp(
  r'(?<![\p{L}\p{N}]|\d[.,:])(?:0?[1-9]|[12]\d|3[01])$',
  unicode: true,
);

/// A hyphen that joins the word to the one before it or after it.
final _hyphenBefore = RegExp(r'(?<=[\p{L}\p{N}][-‐‑])', unicode: true);
final _hyphenAfter = RegExp(r'[-‐‑](?=[\p{L}\p{N}])', unicode: true);

final _digits = RegExp(r'\d+');
final _letters = RegExp(r'\p{L}+', unicode: true);

/// All citations, also `[1, 3]` (as in `findCitations`).
final _citationList = RegExp(r'\[\d+(?:\s*,\s*\d+)*\]');

/// `dd.mm.yyyy`, `d.m.yyyy` or `dd.mm.yy`.
final _numericDate = RegExp(r'^(\d{1,2})\.(\d{1,2})\.(\d{4}|\d{2})$');

const _unitAliases = {
  'umol/l': 'µmol/l',
  'ug/dl': 'µg/dl',
  'ug/l': 'µg/l',
  'prozent': '%',
};

/// One pass over the text, tried in this order at each position:
/// 1 date with a month name after a dot, 2 other date with a month name,
/// 3–5 ISO date, 6 number, 7 unit, 8 word.
final _term = _termPattern(
  _languages.map((l) => l.datesWithoutDot).nonNulls.join('|'),
);

/// [_term] without group 2, see [_termMatches].
final _termWithAmounts = _termPattern('(?!)');

RegExp _termPattern(String datesWithoutDot) => RegExp(
  r'(?<![\p{L}\p{N}])(?:'
  '(${_languages.map((l) => l.datesWithDot).nonNulls.join('|')})'
  r'(?![\p{N}])'
  '|($datesWithoutDot)'
  r'(?![\p{L}\p{N}]|[.,:/]\d)'
  r'|(\d{4})-(\d{1,2})-(\d{1,2})(?![\p{N}])'
  r'|(\d+(?:[.,:/]\d+)*)'
  r')'
  r'|(?<![\p{L}])('
  '${unitPattern(measurementUnits)}'
  r')(?![\p{L}\p{N}])'
  r'|(\p{L}[\p{L}\p{N}]*)',
  unicode: true,
  caseSensitive: false,
);

/// What marking needs to know about one language. The language of a
/// document or an answer says nothing about the language of the app, so
/// every language in [_languages] always counts.
class _MarkLanguage {
  const _MarkLanguage({
    required this.months,
    this.datesWithDot,
    this.datesWithoutDot,
    required this.abbreviations,
    this.titles = const {},
    this.ignoredWords = const {},
    this.ignoredUnlessShortForm = const {},
    this.ignoredLowercase = const {},
  });

  /// The number of each month name, normalized ([_normalize]).
  final Map<String, int> months;

  /// The forms of a date with a month name, as a pattern without groups of
  /// its own. It starts with the day or the month and ends with the year.
  /// With a dot after the day (`14. Oktober 2026`) it always is a date.
  final String? datesWithDot;

  /// Like [datesWithDot], for the forms in which the year can be an amount
  /// ([_termMatches]). Here only 1900 to 2099 is a year.
  final String? datesWithoutDot;

  /// Words with a dot that end no sentence, in lowercase.
  final Set<String> abbreviations;

  /// Like [abbreviations], but only in exactly this spelling.
  final Set<String> titles;

  /// Filler and general words that say nothing about a line, normalized
  /// (ae, oe, ue, ss). Every language counts in every text, so a new word
  /// must not take one with a meaning from another language: `last` is the
  /// German `Last`, too. That is what the two sets below are for. A word
  /// that means something in lowercase as well (`her`, `still`, `will`) is
  /// in none of them.
  final Set<String> ignoredWords;

  /// Like [ignoredWords], but not in capitals and not next to a hyphen
  /// ([_isIgnored]).
  final Set<String> ignoredUnlessShortForm;

  /// Like [ignoredUnlessShortForm], but only if every letter is lowercase:
  /// with a capital it is a German noun or a name (`Last`, `See`, `Down`).
  final Set<String> ignoredLowercase;
}

/// A new language needs one entry here.
const _languages = [_german, _english];

final _monthNumbers = {for (final l in _languages) ...l.months};
final _abbreviations = {for (final l in _languages) ...l.abbreviations};
final _titles = {for (final l in _languages) ...l.titles};
final _ignoredWords = {for (final l in _languages) ...l.ignoredWords};
final _ignoredUnlessShortForm = {
  for (final l in _languages) ...l.ignoredUnlessShortForm,
};
final _ignoredLowercase = {for (final l in _languages) ...l.ignoredLowercase};

const _german = _MarkLanguage(
  months: {
    'januar': 1, 'jaenner': 1, 'februar': 2, 'feber': 2, 'maerz': 3, //
    'april': 4, 'mai': 5, 'juni': 6, 'juli': 7, 'august': 8, //
    'september': 9, 'oktober': 10, 'november': 11, 'dezember': 12,
  },
  // `14. Oktober 2026`.
  datesWithDot:
      r'\d{1,2}\.\s?'
      '(?:januar|j(?:ae|ä)nner|februar|feber|m(?:ae|ä)rz|april|mai|juni|'
      'juli|august|september|oktober|november|dezember)'
      r'\s\d{4}',
  abbreviations: {
    'a', 'b', 'bzw', 'ca', 'd', 'dr', 'evtl', 'ggf', 'h', 'inkl', 'mag', //
    'med', 'nr', 'prof', 'ref', 'st', 'str', 'tel', 'u', 'usw', 'vgl', 'z', //
  },
  ignoredWords: {
    // Function words.
    'aber', 'alle', 'allem', 'allen', 'aller', 'alles', 'als', 'also', //
    'andere', 'anderen', 'anderer', 'auch', 'auf', 'aus', 'bei', 'beim', //
    'bereits', 'bis', 'bzw', 'circa', 'dabei', 'damit', 'dann', 'darauf', //
    'darin', 'das', 'dass', 'davon', 'dazu', 'dein', 'deine', 'deinem', //
    'deinen', 'deiner', 'deines', 'dem', 'den', 'denn', 'der', 'des', 'die', //
    'dies', 'diese', 'diesem', 'diesen', 'dieser', 'dieses', 'doch', 'dort', //
    'durch', 'ein', 'eine', 'einem', 'einen', 'einer', 'eines', 'etwa', //
    'etwas', 'euch', 'fuer', 'gab', 'gegen', 'gibt', 'habe', 'haben', 'hast', //
    'hat', 'hatte', 'hatten', 'heute', 'hier', 'ihm', 'ihn', 'ihr', 'ihre', //
    'ihrem', 'ihren', 'ihrer', 'immer', 'jede', 'jedem', 'jeden', 'jeder', //
    'jedes', 'jeweils', 'kann', 'kein', 'keine', 'keinem', 'keinen', //
    'keiner', 'koennen', 'konnte', 'lag', 'lagen', 'laut', 'letzte', //
    'letzten', 'letzter', 'liegt', 'liegen', 'man', 'mehr', 'mein', 'meine', //
    'meinem', 'meinen', 'meiner', 'meines', 'mit', 'nach', 'nicht', 'nichts', //
    'noch', 'nur', 'ohne', 'oder', 'schon', 'sehr', 'seit', 'sein', 'seine', //
    'seinem', 'seinen', 'seiner', 'sich', 'sie', 'sind', 'sowie', 'stand', //
    'standen', 'steht', 'stehen', 'ueber', 'uns', 'und', 'unter', 'viel', //
    'viele', 'vom', 'von', 'vor', 'war', 'waren', 'was', 'wann', 'warum', //
    'welche', 'welchem', 'welchen', 'welcher', 'welches', 'wem', 'wen', //
    'wer', 'werden', 'wie', 'wieder', 'wir', 'wird', 'wurde', //
    'wurden', 'zum', 'zur', 'zuletzt', 'betrug', 'betraegt', 'betragen', //
    'finde', 'findet', 'finden', 'gefunden', 'zeigt', 'zeigen', 'bitte', //
    'aktuell', 'aktuelle', 'aktuellen', 'neueste', 'neuesten', 'ich', //
    'mir', 'mich', 'dir', 'dich', 'bin', 'bist', 'ist', 'seid', 'muss', //
    'musst', 'soll', 'sollte', 'worden', 'gewesen', 'waere', 'haette', //
    // General words of documents.
    'angabe', 'angaben', 'arzt', 'aerztin', 'aerzte', 'arztbrief', //
    'arztbriefe', 'arztbriefen', 'befund', 'befunde', 'befunden', 'befundes', //
    'befundbericht', 'datum', 'daten', 'dokument', 'dokumente', 'dokumenten', //
    'dokuments', 'eintrag', 'eintraege', 'eintraegen', 'ergebnis', //
    'ergebnisse', 'ergebnissen', 'information', 'informationen', 'labor', //
    'labors', 'laborbefund', 'laborbefunde', 'laborbefunden', 'laborwert', //
    'laborwerte', 'laborwerten', 'messung', 'messungen', 'normbereich', //
    'normbereiche', 'normwert', 'normwerte', 'patient', 'patientin', //
    'patienten', 'quelle', 'quellen', 'ref', 'referenz', 'referenzbereich', //
    'referenzwert', 'referenzwerte', 'text', 'texte', 'wert', 'werte', //
    'werten', 'wertes',
  },
);

const _english = _MarkLanguage(
  months: {
    'january': 1, 'jan': 1, 'february': 2, 'feb': 2, 'march': 3, 'mar': 3, //
    'april': 4, 'apr': 4, 'may': 5, 'june': 6, 'jun': 6, 'july': 7, //
    'jul': 7, 'august': 8, 'aug': 8, 'september': 9, 'sept': 9, 'sep': 9, //
    'october': 10, 'oct': 10, 'november': 11, 'nov': 11, 'december': 12, //
    'dec': 12,
  },
  // `Oct 14, 2026` and `14th of October 2026`. More forms than the backend
  // confirms in a text import (core/verification_english.go), for example
  // `October 14,2026`: a mark is only a hint.
  datesWithoutDot:
      '$_englishMonth'
      r'\.?\s+'
      '$_englishDay'
      r'(?:\s*,\s*|\s+)(?:19|20)\d{2}'
      '|$_englishDay'
      r'\.?\s+(?:of\s+)?'
      '$_englishMonth'
      r'\.?(?:\s*,\s*|\s+)(?:19|20)\d{2}',
  // Not "no": it often is a whole sentence.
  abbreviations: {'approx', 'vs'},
  // "ms" in lowercase is a unit: "QT was 400 ms. Everything fine."
  titles: {'Mr', 'Mrs', 'Ms'},
  // "may" is not here: like every month name it stays a word. Nor are "her",
  // "just", "per", "still", "via" and "will", which are German words too.
  ignoredUnlessShortForm: {
    // Function words.
    'about', 'above', 'according', 'again', 'already', 'always', //
    'and', 'any', 'are', 'aren', 'around', 'because', 'been', //
    'before', 'being', 'below', 'between', 'both', 'but', 'can', //
    'could', 'couldn', 'current', 'currently', 'did', 'didn', 'does', //
    'doesn', 'during', 'each', 'either', 'every', 'few', 'find', //
    'finds', 'for', 'found', 'from', 'gave', 'get', 'give', 'given', //
    'gives', 'had', 'hadn', 'has', 'hasn', 'have', 'haven', 'having', //
    'here', 'him', 'how', 'into', 'isn', 'latest', 'least', 'less', //
    'many', 'might', 'more', 'much', 'must', 'newest', 'nor', //
    'nothing', 'now', 'once', 'one', 'only', 'other', 'others', 'our', //
    'over', 'please', 'recent', 'recently', 'said', 'say', 'says', //
    'she', 'should', 'shouldn', 'showed', 'shown', 'since', 'some', //
    'such', 'than', 'that', 'the', 'their', 'them', 'then', 'there', //
    'they', 'this', 'those', 'through', 'today', 'under', 'until', //
    'upon', 'very', 'wasn', 'were', 'weren', 'what', 'when', 'where', //
    'whether', 'which', 'while', 'whom', 'whose', 'why', 'with', //
    'within', 'without', 'would', 'wouldn', 'yet', 'you', 'your', //
    'yours', //
    // General words of documents.
    'data', 'doctor', 'doctors', 'document', 'documents', 'entries', //
    'entry', 'finding', 'findings', 'laboratory', 'measured', //
    'measurement', 'measurements', 'patients', 'physician', //
    'physicians', 'reference', 'references', 'result', 'results', //
    'source', 'sources', 'texts', 'value', 'values',
  },
  ignoredLowercase: {
    // Function words.
    'after', 'all', 'don', 'down', 'his', 'its', 'last', 'most', 'not', //
    'off', 'out', 'same', 'see', 'seen', 'show', 'shows', 'these', //
    'who', 'won', //
    // General words of documents.
    'date', 'dates', 'lab', 'labs', 'letter', 'letters', 'level', //
    'levels', 'range', 'ranges', 'report', 'reports',
  },
);

/// The English month names and their usual abbreviations.
const _englishMonth =
    '(?:jan(?:uary)?|feb(?:ruary)?|mar(?:ch)?|apr(?:il)?|may|june?|july?|'
    'aug(?:ust)?|sep(?:t(?:ember)?)?|oct(?:ober)?|nov(?:ember)?|'
    'dec(?:ember)?)';

/// A day from 1 to 31, also with its right ending: 1st, 2nd, 3rd, 11th.
const _englishDay =
    '(?:0?[1-9]|[12][0-9]|3[01]|[23]?1st|2?2nd|2?3rd|'
    '(?:1[0-9]|2?[4-9]|[23]0)th)';

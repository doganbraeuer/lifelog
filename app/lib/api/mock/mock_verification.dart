// A simplified second reader for the mock: it checks date, issuer and facts
// of an entry against the "original" the way docs/API.md, section 2
// ("Verification") describes it, so that switching to the real backend
// brings no surprises.
//
// Simplifications compared to the backend (on purpose, the mock only needs
// plausible results):
// - No Unicode NFKC and no visual rows from positions: a line is a line of
//   the mock original.
// - Text import: the unit only has to follow the value in the same line (no
//   limit of three words), and the issuer is not searched across line
//   breaks.
// - File: facts by the row rule (`nameRowRule`, backend
//   verification_namerow.go), but without other spellings of a unit
//   (`µg/l` = `ng/ml`) and without the extra check for rows with several
//   units.
// - Rectangles are estimated from line and column in the layout of the page
//   (`MockLayout`: the mock PDF or the mock photo), not measured.

import '../../model/plain_date.dart';
import '../../model/verification.dart';
import 'mock_files.dart';

/// One page of the original as the second reader sees it.
class MockPage {
  const MockPage(this.source, this.lines, {this.layout = MockLayout.pdfA4});

  /// `pdfText`, `ocr` or `text`.
  final VerificationSource source;
  final List<String> lines;

  /// Where the lines are on the page; for rectangles.
  final MockLayout layout;
}

/// What the second reader sees of a document. It may differ from `fullText`
/// (the reading of the vision LLM), e.g. a unit OCR read wrongly.
class MockOriginal {
  const MockOriginal(this.pages);

  /// One page of a file read by text layer or OCR.
  MockOriginal.page(
    VerificationSource source,
    List<String> lines, {
    MockLayout layout = MockLayout.pdfA4,
  }) : pages = [MockPage(source, lines, layout: layout)];

  /// A text import: the entered text itself.
  MockOriginal.text(String fullText)
    : pages = [MockPage(VerificationSource.text, fullText.split('\n'))];

  final List<MockPage> pages;

  /// `mixed` if the pages used both text layer and OCR.
  VerificationSource get source {
    final sources = {for (final page in pages) page.source};
    return sources.length == 1 ? sources.single : VerificationSource.mixed;
  }

  /// Programs with version, both separated by a comma for `mixed`, `null`
  /// for a text import.
  String? get engine {
    final names = [
      for (final source in [VerificationSource.pdfText, VerificationSource.ocr])
        if (pages.any((p) => p.source == source)) _engines[source]!,
    ];
    return names.isEmpty ? null : names.join(', ');
  }

  static const _engines = {
    VerificationSource.pdfText: 'pdftotext 26.11.0',
    VerificationSource.ocr: 'tesseract 5.5.4 deu',
  };
}

/// `verification` of an entry that could not be checked.
Map<String, dynamic> uncheckedVerification(VerificationReason reason) => {
  'status': 'unchecked',
  'reason': reason.code,
  'source': null,
  'engine': null,
  'checkedAt': null,
  'confirmed': 0,
  'corrected': 0,
  'total': 0,
  'matchPercent': null,
  'fields': <dynamic>[],
};

/// The comparison with the second reading model (docs/API.md, "Second
/// reading model"), like the backend's `core.CrossCheck`: [agreed] are the
/// fields (`documentDate`, `issuer`, `facts.<id>`) it read exactly the same,
/// [extra] is the number of values only it read.
///
/// It is made once, at the upload, and kept in the stored `verification`, so
/// that a check after a correction still knows it. It is not part of the
/// response (`entryView`).
Map<String, dynamic> crossCheckJson(List<String> agreed, {int extra = 0}) => {
  'agreed': agreed,
  'extra': extra,
};

/// Checks the current values of [entry] (JSON as from the backend) against
/// [original] and returns `verification` as JSON.
///
/// A value that is not in the original but that the second reading model
/// read the same (`crossCheck` of the stored verification) is `confirmed`
/// with `source: model`, unless the user corrected it: the models agreed on
/// the value before that.
///
/// A field counts as corrected while `corrections` holds an item for it;
/// its status is then `corrected_confirmed` or `corrected_unconfirmed`.
/// Fields that are `null` are not checked.
Map<String, dynamic> checkEntry(
  Map<String, dynamic> entry,
  MockOriginal original, {
  required String checkedAt,
}) {
  final corrected = [
    for (final c in entry['corrections'] as List) (c as Map)['field'] as String,
  ];
  final crossCheck =
      (entry['verification'] as Map?)?['crossCheck'] as Map<String, dynamic>?;
  final agreed = crossCheck?['agreed'] as List? ?? const [];
  final reader = _Reader(original);
  final fields = <Map<String, dynamic>>[];

  void add(String field, List<_Match> matches, bool isCorrected) {
    final found = matches.isNotEmpty;
    final byModel = !found && !isCorrected && agreed.contains(field);
    final status = switch ((isCorrected, found || byModel)) {
      (false, true) => FieldCheckStatus.confirmed,
      (false, false) => FieldCheckStatus.unconfirmed,
      (true, true) => FieldCheckStatus.correctedConfirmed,
      (true, false) => FieldCheckStatus.correctedUnconfirmed,
    };
    final best = matches.take(3).toList();
    final source = found
        ? reader.pageSource(best.first)
        : byModel
        ? VerificationSource.model
        : null;
    fields.add({
      'field': field,
      'status': status.code,
      'source': source?.code,
      'confidence': source == VerificationSource.ocr
          ? reader.confidence(best.first)
          : null,
      'locations': [for (final m in best) reader.location(m)],
    });
  }

  final date = PlainDate.tryParse(entry['documentDate'] as String? ?? '');
  // A date set from the import day is not in the text: not checked, as in
  // the backend (docs/API.md, verification).
  if (date != null && entry['documentDateSource'] != 'import') {
    add(
      'documentDate',
      reader.findDate(date),
      corrected.contains('documentDate'),
    );
  }
  final issuer = entry['issuer'] as String?;
  if (issuer != null) {
    add('issuer', reader.findIssuer(issuer), corrected.contains('issuer'));
  }
  // A file is checked by the row rule (docs/API.md, verification rule 4,
  // `nameRowRule`), a text import by the earlier rule.
  final rowRule = original.source != VerificationSource.text;
  for (final fact in (entry['facts'] as List).cast<Map<String, dynamic>>()) {
    final id = fact['id'] as String;
    final name = fact['name'] as String;
    final value = fact['value'] as String;
    final unit = fact['unit'] as String?;
    add(
      'facts.$id',
      rowRule
          ? reader.findFactNameRow(name, value, unit)
          : reader.findFact(name, value, unit),
      corrected.any((field) => field.startsWith('facts.$id.')),
    );
  }

  final total = fields.length;
  final confirmed = fields
      .where((f) => FieldCheckStatus.parse(f['status'] as String).isFound)
      .length;
  final correctedCount = fields
      .where((f) => (f['status'] as String).startsWith('corrected_'))
      .length;
  return {
    'status': 'checked',
    'reason': null,
    'source': original.source.code,
    'engine': original.engine,
    'checkedAt': checkedAt,
    'confirmed': confirmed,
    'corrected': correctedCount,
    'total': total,
    'matchPercent': total == 0 ? null : (confirmed * 100 / total).round(),
    'fields': fields,
    // Stored, not in the response (`entryView`).
    'nameRowRule': rowRule,
    'crossCheck': ?crossCheck,
  };
}

/// A hit: page and line index, range in code points of the line.
class _Match {
  const _Match(this.page, this.line, this.start, this.end);

  final int page;
  final int line;
  final int start;

  /// Exclusive.
  final int end;

  int compareTo(_Match other) => page != other.page
      ? page - other.page
      : line != other.line
      ? line - other.line
      : start - other.start;
}

/// A line without whitespace, in lower case, with a decimal comma between
/// digits as a point and uniform dashes and quotation marks. [origin] maps
/// every code unit of [text] back to the code point in the line.
class _Normalized {
  _Normalized(String line) : runes = line.runes.toList() {
    final buffer = StringBuffer();
    for (var i = 0; i < runes.length; i++) {
      final char = String.fromCharCode(runes[i]);
      if (char.trim().isEmpty) continue;
      var normal = _replacements[char] ?? char.toLowerCase();
      if (char == ',' && _digitAt(i - 1) && _digitAt(i + 1)) normal = '.';
      for (final unit in normal.codeUnits) {
        buffer.writeCharCode(unit);
        origin.add(i);
      }
    }
    text = buffer.toString();
  }

  final List<int> runes;
  final origin = <int>[];
  late final String text;

  static const _replacements = {
    '–': '-',
    '—': '-',
    '‑': '-',
    '−': '-',
    '„': '"',
    '“': '"',
    '”': '"',
    '‚': "'",
    '‘': "'",
    '’': "'",
  };

  static final _wordChar = RegExp(r'[\p{L}\p{N}]', unicode: true);

  bool _digitAt(int i) =>
      i >= 0 &&
      i < runes.length &&
      runes[i] >= 0x30 && // '0'
      runes[i] <= 0x39; // '9'

  /// Part of a word: a letter or digit, or a decimal separator between
  /// digits (so `2` is not found inside `14,2`).
  bool _wordAt(int i) {
    if (i < 0 || i >= runes.length) return false;
    final char = String.fromCharCode(runes[i]);
    if (_wordChar.hasMatch(char)) return true;
    return (char == ',' || char == '.') && _digitAt(i - 1) && _digitAt(i + 1);
  }

  /// All hits of [needle] (already normalized), as ranges of code points,
  /// without looking at word boundaries.
  Iterable<(int, int)> findAll(String needle) sync* {
    if (needle.isEmpty) return;
    var from = 0;
    while (true) {
      final index = text.indexOf(needle, from);
      if (index < 0) return;
      yield (origin[index], origin[index + needle.length - 1] + 1);
      from = index + 1;
    }
  }

  /// A word boundary lies before code point [start].
  bool boundaryBefore(int start) => !_wordAt(start - 1);

  /// A word boundary lies after a range ending (exclusively) at [end].
  bool boundaryAfter(int end) => !_wordAt(end);

  /// All hits of [needle] that start and end at word boundaries.
  Iterable<(int, int)> find(String needle) =>
      findAll(needle)
          .where((hit) => boundaryBefore(hit.$1) && boundaryAfter(hit.$2));
}

class _Reader {
  _Reader(this.original)
    : _lines = [
        for (final page in original.pages)
          [for (final line in page.lines) _Normalized(line)],
      ];

  final MockOriginal original;
  final List<List<_Normalized>> _lines;

  static String _normalize(String phrase) => _Normalized(phrase).text;

  /// All hits of [phrase] in document order.
  List<_Match> find(String phrase) {
    final needle = _normalize(phrase);
    return [
      for (var p = 0; p < _lines.length; p++)
        for (var l = 0; l < _lines[p].length; l++)
          for (final (start, end) in _lines[p][l].find(needle))
            _Match(p, l, start, end),
    ];
  }

  /// The date in common German forms (docs/API.md, rule 2).
  List<_Match> findDate(PlainDate date) {
    String two(int n) => n.toString().padLeft(2, '0');
    final d = date.day, m = date.month, y = date.year;
    final shortYear = two(y % 100);
    final forms = {
      '${two(d)}.${two(m)}.$y',
      '$d.$m.$y',
      '${two(d)}.${two(m)}.$shortYear',
      '$d.$m.$shortYear',
      date.iso,
      '${two(d)}/${two(m)}/$y',
      '$d. ${_months[m - 1]} $y',
      '${two(d)}. ${_months[m - 1]} $y',
      if (m == 1) '$d. Jänner $y',
    };
    final hits = <_Match>[];
    for (final form in forms) {
      for (final hit in find(form)) {
        if (!hits.any((h) => h.compareTo(hit) == 0)) hits.add(hit);
      }
    }
    return hits..sort((a, b) => a.compareTo(b));
  }

  static const _months = [
    'Januar',
    'Februar',
    'März',
    'April',
    'Mai',
    'Juni',
    'Juli',
    'August',
    'September',
    'Oktober',
    'November',
    'Dezember',
  ];

  /// The issuer as a whole, or each comma-separated part somewhere in the
  /// document; then one location per part (rule 3).
  List<_Match> findIssuer(String issuer) {
    final whole = find(issuer);
    if (whole.isNotEmpty) return whole;
    final parts = [
      for (final part in issuer.split(','))
        if (part.trim().isNotEmpty) part.trim(),
    ];
    if (parts.length < 2) return const [];
    final firstHits = <_Match>[];
    for (final part in parts) {
      final hits = find(part);
      if (hits.isEmpty) return const [];
      firstHits.add(hits.first);
    }
    return firstHits;
  }

  /// The value as a whole; the unit after it in the same line. A short value
  /// without a unit only counts in the line of the first word of the name.
  /// Hits in the line of the name come first (rule 4).
  List<_Match> findFact(String name, String value, String? unit) {
    final nameWord = _normalize(name.trim().split(RegExp(r'\s+')).first);
    bool inNameLine(_Match m) => _lines[m.page][m.line].text.contains(nameWord);

    final hits = <_Match>[];
    if (unit == null) {
      for (final hit in find(value)) {
        if (value.trim().runes.length <= 3 && !inNameLine(hit)) continue;
        hits.add(hit);
      }
    } else {
      // Whitespace does not count, so the unit may follow the value
      // directly (`64/min`, `14,2g/dl`); otherwise both need boundaries.
      final valueNeedle = _normalize(value);
      final unitNeedle = _normalize(unit);
      for (var p = 0; p < _lines.length; p++) {
        for (var l = 0; l < _lines[p].length; l++) {
          final line = _lines[p][l];
          for (final (start, end) in line.findAll(valueNeedle)) {
            if (!line.boundaryBefore(start)) continue;
            final unitHit = line
                .findAll(unitNeedle)
                .where(
                  (u) =>
                      u.$1 >= end &&
                      line.boundaryAfter(u.$2) &&
                      (u.$1 == end ||
                          (line.boundaryAfter(end) &&
                              line.boundaryBefore(u.$1))),
                )
                .firstOrNull;
            if (unitHit != null) hits.add(_Match(p, l, start, unitHit.$2));
          }
        }
      }
    }
    final inLine = hits.where(inNameLine);
    return [...inLine, ...hits.where((h) => !inNameLine(h))];
  }

  /// The row rule for facts in a file (docs/API.md, verification rule 4):
  /// the value must be the first value after the name in the name's line
  /// (flags and the unit are skipped), and the unit must be somewhere in
  /// that line, or written together with the value (`14,2g/dl`). Name
  /// words of at most 3 characters must be a whole word, longer ones the
  /// beginning of one. Hits in document order.
  List<_Match> findFactNameRow(String name, String value, String? unit) {
    final nameWords = [
      for (final word in name.trim().split(RegExp(r'\s+')))
        if (_key(word).isNotEmpty) _key(word),
    ];
    final valueKey = _key(value);
    if (nameWords.isEmpty || valueKey.isEmpty) return const [];
    final unitKey = unit == null ? null : _key(unit);
    final numeric = valueKey.contains(RegExp('[0-9]'));

    final hits = <_Match>[];
    for (var p = 0; p < original.pages.length; p++) {
      for (var l = 0; l < original.pages[p].lines.length; l++) {
        final tokens = _tokens(original.pages[p].lines[l]);
        for (var i = 0; i < tokens.length; i++) {
          if (!_nameWordMatches(tokens[i].key, nameWords.first)) continue;
          var end = i;
          for (final word in nameWords.skip(1)) {
            if (end + 1 >= tokens.length ||
                !_nameWordMatches(tokens[end + 1].key, word)) {
              break;
            }
            end++;
          }
          // The first value after the name.
          var k = end + 1;
          while (k < tokens.length) {
            final key = tokens[k].key;
            if (key == unitKey || _flags.contains(key)) {
              k++;
            } else if (!numeric || _looksLikeValue(key)) {
              break;
            } else {
              k++;
            }
          }
          if (k >= tokens.length) continue;
          // The value may span several tokens („< 0,5“).
          var last = k;
          var joined = tokens[k].key;
          while (joined.length < valueKey.length && last + 1 < tokens.length) {
            joined += tokens[++last].key;
          }
          if (joined == valueKey) {
            if (unitKey == null) {
              hits.add(_Match(p, l, tokens[k].start, tokens[last].end));
              continue;
            }
            final unitInLine = [
              for (var t = 0; t < tokens.length; t++)
                if ((t < k || t > last) && tokens[t].key == unitKey) t,
            ];
            if (unitInLine.isEmpty) continue;
            // The location covers the unit if it follows the value
            // directly (flags in between allowed).
            var t = last + 1;
            while (t < tokens.length && _flags.contains(tokens[t].key)) {
              t++;
            }
            final stop = unitInLine.contains(t)
                ? tokens[t].end
                : tokens[last].end;
            hits.add(_Match(p, l, tokens[k].start, stop));
          } else if (unitKey != null && tokens[k].key == valueKey + unitKey) {
            hits.add(
              _Match(p, l, tokens[k].start, tokens[k].end),
            ); // „14,2g/dl“
          }
        }
      }
    }
    return hits;
  }

  /// A word as the row rule compares it: normalized, without punctuation at
  /// its edges (`<`, `>`, `%`, `/`, `+` and `-` stay).
  static String _key(String word) => _normalize(word).replaceAll(
    RegExp(r'^[^\p{L}\p{N}<>%/+\-]+|[^\p{L}\p{N}<>%/+\-]+$', unicode: true),
    '',
  );

  /// The words of a line with their range in code points (punctuation at
  /// the edges not included). Words that are only punctuation are left out.
  static List<({String key, int start, int end})> _tokens(String line) {
    final runes = line.runes.toList();
    final tokens = <({String key, int start, int end})>[];
    var i = 0;
    while (i < runes.length) {
      if (String.fromCharCode(runes[i]).trim().isEmpty) {
        i++;
        continue;
      }
      var j = i;
      while (j < runes.length &&
          String.fromCharCode(runes[j]).trim().isNotEmpty) {
        j++;
      }
      final word = String.fromCharCodes(runes.sublist(i, j));
      final key = _key(word);
      if (key.isNotEmpty) {
        // Where the key starts and ends inside the word.
        final keep = RegExp(r'[\p{L}\p{N}<>%/+\-]', unicode: true);
        var start = i, end = j;
        while (!keep.hasMatch(String.fromCharCode(runes[start]))) {
          start++;
        }
        while (!keep.hasMatch(String.fromCharCode(runes[end - 1]))) {
          end--;
        }
        tokens.add((key: key, start: start, end: end));
      }
      i = j;
    }
    return tokens;
  }

  /// A short name word (at most 3 characters) must be the whole word
  /// (`MCH` is not `MCHC`), a longer one its beginning.
  static bool _nameWordMatches(String token, String word) =>
      word.runes.length <= 3 ? token == word : token.startsWith(word);

  /// A lab's mark next to a result (`H`, `*`, `↑` …), skipped by the rule.
  static const _flags = {
    'h', 'l', 'hh', 'll', '*', '**', '+', '++', '-', '--', '!', //
    '↑', '↓', '↑↑', '↓↓', 'pathologisch',
  };

  /// The start of a measured value: it has a digit, or it is a lone
  /// comparison sign (`<` in `< 0,5`).
  static bool _looksLikeValue(String key) =>
      const {'<', '>', '≤', '≥', '<=', '>='}.contains(key) ||
      key.contains(RegExp('[0-9]'));

  VerificationSource pageSource(_Match m) => original.pages[m.page].source;

  /// A made-up but stable OCR confidence between 80 and 96.
  int confidence(_Match m) {
    final text = String.fromCharCodes(
      _lines[m.page][m.line].runes.sublist(m.start, m.end),
    );
    return 80 + text.codeUnits.fold(0, (a, b) => a + b) % 17;
  }

  static double _fraction(double value) =>
      double.parse(value.toStringAsFixed(4));

  /// A range in `fullText` for a text import, otherwise a rectangle.
  Map<String, dynamic> location(_Match m) {
    final page = original.pages[m.page];
    if (page.source == VerificationSource.text) {
      // Code points of the lines before, plus one per line break.
      var offset = 0;
      for (var l = 0; l < m.line; l++) {
        offset += page.lines[l].runes.length + 1;
      }
      return {'start': offset + m.start, 'end': offset + m.end};
    }
    final layout = page.layout;
    final runes = page.lines[m.line].runes.toList();
    final before = layout.widthOf(runes.sublist(0, m.start));
    final width = layout.widthOf(runes.sublist(m.start, m.end));
    return {
      'page': m.page + 1,
      'x': _fraction((layout.left + before) / layout.pageWidth),
      'y': _fraction(
        (layout.firstTop + m.line * layout.lineHeight) / layout.pageHeight,
      ),
      'width': _fraction(width / layout.pageWidth),
      'height': _fraction(layout.textHeight / layout.pageHeight),
    };
  }
}

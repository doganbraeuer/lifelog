// Checks that no text the user sees or hears is fixed in the code of lib/.
// Every such text belongs in lib/l10n/app_<language>.arb (README, "Texts
// and languages").
//
//   cd app
//   dart run tool/check_ui_literals.dart
//
// Two rules, both on the syntax tree (package:analyzer), so comments never
// count:
//
// A. A string literal with letters where the user sees or hears it: the
//    first argument of Text, `label:`, `tooltip:`, `title:`, `hintText:`,
//    `message:` of a Tooltip, `label:`/`hint:`/`value:` of Semantics and so
//    on (see [_anyCallNamed], [_namedFor], [_positionalFor]).
// B. Any string literal with typically German characters („ “ ä ö ü Ä Ö Ü
//    ß), wherever it is.
//
// Files that may hold such literals by design are skipped (see
// [isExcluded]). Every other exception has a line with a reason in
// tool/ui_literals_allow.txt; a line that matches nothing any more is an
// error too, so the list never goes stale.
//
// Exit code: 0 nothing found, 1 findings or stale exceptions, 2 the list of
// exceptions or a file could not be read.
import 'dart:io';

import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/token.dart';
import 'package:analyzer/dart/ast/visitor.dart';

/// The list of exceptions, relative to `app/`.
const allowListPath = 'tool/ui_literals_allow.txt';

/// Separates file, literal and reason in a line of the list of exceptions.
const _separator = ' | ';

/// Characters that are typical of German text (rule B).
final _germanCharacters = RegExp('[„“äöüÄÖÜß]');

final _letter = RegExp(r'\p{L}', unicode: true);

/// Named arguments that are shown or read out whichever call they belong
/// to (rule A).
const _anyCallNamed = {
  'label',
  'tooltip',
  'semanticsLabel',
  'semanticLabel',
  'title',
  'hintText',
  'labelText',
  'helperText',
  'errorText',
  'counterText',
  'prefixText',
  'suffixText',
  'helpText',
  'cancelText',
  'confirmText',
  'fieldHintText',
  'fieldLabelText',
  'errorFormatText',
  'errorInvalidText',
  'barrierLabel',
};

const _semanticsNamed = {
  'hint',
  'value',
  'onTapHint',
  'onLongPressHint',
  'increasedValue',
  'decreasedValue',
};

/// Named arguments that are shown or read out only for these calls (rule
/// A); elsewhere the same name means something else (`message:` of an
/// ApiException is never shown directly).
const _namedFor = {
  'Tooltip': {'message'},
  'Semantics': _semanticsNamed,
  'SemanticsProperties': _semanticsNamed,
  'TextSpan': {'text'},
  'TextEditingController': {'text'},
  'show': {'body'},
  'zonedSchedule': {'body'},
  'AndroidNotificationChannel': {'description'},
  'AndroidNotificationDetails': {'channelDescription'},
};

/// Positional arguments (counted from 0) that are shown or read out (rule
/// A): the text of a Text, an announcement for the screen reader, the name
/// of a notification channel and the title of a notification button.
const _positionalFor = {
  'Text': {0},
  'FixedTitle': {0},
  'SelectableText': {0},
  'SemanticsService.announce': {0},
  'AndroidNotificationChannel': {1},
  'AndroidNotificationDetails': {1},
  'AndroidNotificationAction': {1},
  'DarwinNotificationAction.plain': {1},
};

/// Files that may hold such literals by design: the generated
/// localizations, the demo contents of the mock, the mock client that
/// copies the backend's German `message` (docs/API.md), and the marks of
/// quantities that read German documents.
bool isExcluded(String path) =>
    (path.startsWith('lib/l10n/app_localizations') && path.endsWith('.dart')) ||
    path.startsWith('lib/api/mock/') ||
    path == 'lib/api/mock_api_client.dart' ||
    path == 'lib/widgets/quantity_highlight.dart';

/// A string literal that breaks a rule.
class Finding {
  const Finding({
    required this.path,
    required this.line,
    required this.literal,
    required this.why,
  });

  /// Relative to `app/`, with `/`, e.g. `lib/main.dart`.
  final String path;
  final int line;

  /// The literal as written between its quotes; the parts of `'a' 'b'`
  /// joined, `$x` and `${x}` as in the code.
  final String literal;

  /// Where it is shown, or that it has German characters.
  final String why;

  /// The line for tool/ui_literals_allow.txt, without the reason.
  String get allowLine => '$path$_separator$literal$_separator';

  @override
  String toString() => '$path:$line: $literal ($why)';
}

/// The string literals of one file that break a rule. [path] is relative
/// to `app/`, with `/`. Throws a [FormatException] if [source] is not valid
/// Dart.
List<Finding> findUiLiterals(String path, String source) {
  final result = parseString(
    content: source,
    path: path,
    throwIfDiagnostics: false,
  );
  if (result.errors.isNotEmpty) {
    final error = result.errors.first;
    final line = result.lineInfo.getLocation(error.offset).lineNumber;
    throw FormatException('$path:$line: ${error.message}');
  }
  final visitor = _Visitor();
  result.unit.accept(visitor);
  return [
    for (final literal in visitor.literals)
      if (_why(literal, visitor.shown[literal]) case final why?)
        Finding(
          path: path,
          line: result.lineInfo.getLocation(literal.offset).lineNumber,
          literal: _contents(literal, source),
          why: why,
        ),
  ];
}

String? _why(StringLiteral literal, String? shownAs) {
  final text = _fixedText(literal);
  if (shownAs != null && _letter.hasMatch(text)) return 'shown as $shownAs';
  if (_germanCharacters.hasMatch(text)) return 'German characters';
  return null;
}

/// The fixed parts of [literal], without what `$x` or `${x}` inserts.
String _fixedText(StringLiteral literal) => switch (literal) {
  SimpleStringLiteral(:final value) => value,
  StringInterpolation(:final elements) => [
    for (final element in elements)
      if (element is InterpolationString) element.value,
  ].join(),
  AdjacentStrings(:final strings) => strings.map(_fixedText).join(),
};

/// [literal] as written between its quotes.
String _contents(StringLiteral literal, String source) => switch (literal) {
  SingleStringLiteral() => source.substring(
    literal.contentsOffset,
    literal.contentsEnd,
  ),
  AdjacentStrings(:final strings) => [
    for (final part in strings) _contents(part, source),
  ].join(),
};

class _Visitor extends RecursiveAstVisitor<void> {
  /// Every string literal, outermost only: the parts of `'a' 'b'` are one.
  final literals = <StringLiteral>[];

  /// Literals in a place the user sees or hears, with that place.
  final shown = <StringLiteral, String>{};

  void _add(StringLiteral literal) {
    if (literal.parent is! AdjacentStrings) literals.add(literal);
  }

  @override
  void visitSimpleStringLiteral(SimpleStringLiteral node) {
    _add(node);
    super.visitSimpleStringLiteral(node);
  }

  @override
  void visitStringInterpolation(StringInterpolation node) {
    _add(node);
    super.visitStringInterpolation(node);
  }

  @override
  void visitAdjacentStrings(AdjacentStrings node) {
    _add(node);
    super.visitAdjacentStrings(node);
  }

  @override
  void visitInstanceCreationExpression(InstanceCreationExpression node) {
    final constructor = node.constructorName;
    final type = constructor.type.name.lexeme;
    final named = constructor.name?.name;
    _call(named == null ? type : '$type.$named', node.argumentList);
    super.visitInstanceCreationExpression(node);
  }

  @override
  void visitMethodInvocation(MethodInvocation node) {
    // Without types, `Text('x')` (no `const`) is a method call. A target
    // with a capital letter is a class (`SemanticsService.announce`,
    // `DarwinNotificationAction.plain`); otherwise an object or an import
    // prefix (`_plugin.show`, `material.Text`).
    final method = node.methodName.name;
    final target = node.target;
    final name =
        target is SimpleIdentifier && target.name.startsWith(RegExp('[A-Z]'))
        ? '${target.name}.$method'
        : method;
    _call(name, node.argumentList);
    super.visitMethodInvocation(node);
  }

  void _call(String callee, ArgumentList arguments) {
    final positional = _positionalFor[callee] ?? const <int>{};
    final named = _namedFor[callee] ?? const <String>{};
    var index = 0;
    for (final argument in arguments.arguments) {
      switch (argument) {
        case NamedArgument(name: Token(:final lexeme)):
          if (_anyCallNamed.contains(lexeme) || named.contains(lexeme)) {
            _markShown(argument.argumentExpression, '$lexeme: of $callee');
          }
        case Expression():
          if (positional.contains(index)) {
            _markShown(argument, 'argument ${index + 1} of $callee');
          }
          index++;
        default:
      }
    }
  }

  /// Marks the literals that [expression] may give as its value: through
  /// parentheses, `? :`, `+`, `??` and switch expressions, but not into
  /// other calls (`Text(l.foo('id'))` shows no literal).
  void _markShown(Expression expression, String place) {
    switch (expression) {
      case StringLiteral():
        shown[expression] = place;
      case ParenthesizedExpression(:final expression):
        _markShown(expression, place);
      case ConditionalExpression(:final thenExpression, :final elseExpression):
        _markShown(thenExpression, place);
        _markShown(elseExpression, place);
      case BinaryExpression(:final leftOperand, :final rightOperand)
          when const {
            TokenType.PLUS,
            TokenType.QUESTION_QUESTION,
          }.contains(expression.operator.type):
        _markShown(leftOperand, place);
        _markShown(rightOperand, place);
      case SwitchExpression(:final cases):
        for (final c in cases) {
          _markShown(c.expression, place);
        }
      default:
    }
  }
}

/// A line of tool/ui_literals_allow.txt.
class AllowEntry {
  const AllowEntry({
    required this.path,
    required this.literal,
    required this.reason,
    required this.line,
  });

  final String path;
  final String literal;
  final String reason;

  /// Line in the list, for messages.
  final int line;

  bool matches(Finding finding) =>
      finding.path == path && finding.literal == literal;
}

/// The list of exceptions and what is wrong with it.
class AllowList {
  const AllowList(this.entries, this.errors);

  final List<AllowEntry> entries;

  /// Lines that cannot be read, a missing reason, a duplicate line.
  final List<String> errors;
}

/// Reads the list of exceptions: `<file> | <literal> | <reason>` per line,
/// split at the first and the last ` | `, so a literal may contain `|`.
/// Empty lines and lines starting with `#` are skipped.
AllowList parseAllowList(String text) {
  final entries = <AllowEntry>[];
  final errors = <String>[];
  final seen = <(String, String)>{};
  final lines = text.split(RegExp(r'\r?\n'));
  for (var i = 0; i < lines.length; i++) {
    final line = lines[i].trim();
    final number = i + 1;
    if (line.isEmpty || line.startsWith('#')) continue;
    final first = line.indexOf(_separator);
    final last = line.lastIndexOf(_separator);
    if (first < 0 || last == first) {
      errors.add(
        '$allowListPath:$number: expected "<file> | <literal> | <reason>".',
      );
      continue;
    }
    final path = line.substring(0, first).trim();
    final literal = line.substring(first + _separator.length, last);
    final reason = line.substring(last + _separator.length).trim();
    if (path.isEmpty || literal.isEmpty) {
      errors.add('$allowListPath:$number: file or literal is missing.');
      continue;
    }
    if (reason.isEmpty) {
      errors.add('$allowListPath:$number: the reason is missing.');
      continue;
    }
    if (!seen.add((path, literal))) {
      errors.add('$allowListPath:$number: the same exception twice.');
      continue;
    }
    entries.add(
      AllowEntry(path: path, literal: literal, reason: reason, line: number),
    );
  }
  return AllowList(entries, errors);
}

/// The result of [checkUiLiterals].
class CheckResult {
  const CheckResult(this.findings, this.stale);

  /// Literals that break a rule and have no exception.
  final List<Finding> findings;

  /// Exceptions that match no literal any more.
  final List<AllowEntry> stale;

  bool get ok => findings.isEmpty && stale.isEmpty;
}

/// Checks [files] (path relative to `app/` → source) against [allow].
/// Excluded files ([isExcluded]) are skipped.
CheckResult checkUiLiterals(Map<String, String> files, List<AllowEntry> allow) {
  final used = <AllowEntry>{};
  final findings = <Finding>[];
  for (final MapEntry(key: path, value: source) in files.entries) {
    if (isExcluded(path)) continue;
    for (final finding in findUiLiterals(path, source)) {
      final entry = allow.where((e) => e.matches(finding)).firstOrNull;
      if (entry == null) {
        findings.add(finding);
      } else {
        used.add(entry);
      }
    }
  }
  return CheckResult(findings, [
    for (final entry in allow)
      if (!used.contains(entry)) entry,
  ]);
}

void main() {
  final lib = Directory('lib');
  final allowFile = File(allowListPath);
  if (!lib.existsSync() || !allowFile.existsSync()) {
    stderr.writeln(
      'Run this in app/: lib/ or $allowListPath not found in '
      '${Directory.current.path}.',
    );
    exitCode = 2;
    return;
  }
  final allow = parseAllowList(allowFile.readAsStringSync());
  if (allow.errors.isNotEmpty) {
    allow.errors.forEach(stderr.writeln);
    exitCode = 2;
    return;
  }
  final files = {
    for (final file in lib.listSync(recursive: true).whereType<File>())
      if (file.path.endsWith('.dart'))
        file.path.replaceAll(r'\', '/'): file.readAsStringSync(),
  };
  final CheckResult result;
  try {
    result = checkUiLiterals(files, allow.entries);
  } on FormatException catch (e) {
    stderr.writeln(e.message);
    exitCode = 2;
    return;
  }
  for (final finding in result.findings) {
    stdout
      ..writeln(
        '${finding.path}:${finding.line}: \'${finding.literal}\' '
        '(${finding.why}).',
      )
      ..writeln(
        '  Add the text to app_en.arb and app_de.arb and read it with '
        'context.l10n, or add an exception with a reason to $allowListPath:',
      )
      ..writeln('  ${finding.allowLine}<reason>');
  }
  for (final entry in result.stale) {
    stdout.writeln(
      '$allowListPath:${entry.line}: \'${entry.literal}\' no longer occurs '
      'in ${entry.path}. Remove the line.',
    );
  }
  if (result.ok) {
    stdout.writeln(
      'No texts for the user fixed in the code '
      '(${files.length} files, ${allow.entries.length} exceptions).',
    );
  } else {
    stdout.writeln(
      '${result.findings.length} texts fixed in the code, '
      '${result.stale.length} stale exceptions.',
    );
    exitCode = 1;
  }
}

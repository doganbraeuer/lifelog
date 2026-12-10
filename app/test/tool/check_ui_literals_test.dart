// The check for texts fixed in the code (tool/check_ui_literals.dart): what
// it must find, what it must leave alone, and the list of exceptions.
import 'package:flutter_test/flutter_test.dart';

import '../../tool/check_ui_literals.dart'
    show AllowEntry, checkUiLiterals, findUiLiterals, parseAllowList;

const _path = 'lib/screens/example_screen.dart';

/// The literals [findUiLiterals] reports for [body] inside a function.
List<String> _found(String body) => [
  for (final finding in findUiLiterals(_path, 'void f() {\n$body\n}\n'))
    finding.literal,
];

void main() {
  group('finds', () {
    test('the text of a Text, with and without const', () {
      expect(_found("Text('Hallo');"), ['Hallo']);
      expect(_found("const Text('Hallo');"), ['Hallo']);
      expect(_found("SelectableText('Copy me');"), ['Copy me']);
    });

    test('a tooltip with German characters, once', () {
      final findings = findUiLiterals(
        _path,
        "void f() {\n  IconButton(tooltip: 'Löschen', onPressed: null);\n}\n",
      );
      expect(findings, hasLength(1));
      expect(findings.single.literal, 'Löschen');
      expect(findings.single.line, 2);
      expect(findings.single.why, contains('tooltip:'));
    });

    test('German characters anywhere', () {
      expect(_found("final s = 'größer';"), ['größer']);
      expect(_found("print('„Zitat“');"), ['„Zitat“']);
      expect(_found(r"final r = RegExp(r'ä');"), ['ä']);
    });

    test('the places the user sees or hears', () {
      expect(_found("Tooltip(message: 'Help');"), ['Help']);
      expect(_found("Semantics(label: 'Close');"), ['Close']);
      expect(_found("Semantics(hint: 'Opens it', value: 'On');"), [
        'Opens it',
        'On',
      ]);
      expect(_found("InputDecoration(hintText: 'Name');"), ['Name']);
      expect(_found("AppBar(title: Text('Title'));"), ['Title']);
      expect(_found("TextSpan(text: 'More');"), ['More']);
      expect(_found("SemanticsService.announce('Saved', dir);"), ['Saved']);
      expect(_found("AndroidNotificationAction('done', 'Yes');"), ['Yes']);
    });

    test('both branches of a choice and both sides of ??', () {
      expect(_found("Text(ok ? 'Yes' : l.no);"), ['Yes']);
      expect(_found("Text(name ?? 'Nobody');"), ['Nobody']);
      expect(_found("Text(switch (n) { 1 => 'One', _ => l.many });"), ['One']);
    });

    test('a literal of several parts once, at the line of its start', () {
      final findings = findUiLiterals(
        _path,
        "void f() {\n  Text(\n    'Hello '\n    'world',\n  );\n}\n",
      );
      expect(findings, hasLength(1));
      expect(findings.single.literal, 'Hello world');
      expect(findings.single.line, 3);
    });

    test('an interpolation, written as in the code', () {
      expect(_found(r"Text('Page $page of $count');"), [
        r'Page $page of $count',
      ]);
    });
  });

  group('leaves alone', () {
    test('keys, IDs, field paths and map keys', () {
      expect(
        _found('''
  Key('entryStatus');
  ValueKey('today-\$id');
  entry.correctionFor('documentDate');
  details['field'];
  Navigator.pushNamed(context, 'settings');
'''),
        isEmpty,
      );
    });

    test('message: outside a Tooltip', () {
      expect(
        _found("ApiException(code: 'X', message: 'Unexpected');"),
        isEmpty,
      );
    });

    test('comments', () {
      expect(
        findUiLiterals(
          _path,
          '// Löschen\n/// „Zitat“, Text(\'Hallo\')\nvoid f() {} /* größer */\n',
        ),
        isEmpty,
      );
    });

    test('texts from the ARB files and literals without letters', () {
      expect(
        _found(r'''
  Text(l.foo);
  Text(l.bar('id'));
  Text('$number');
  Text(':');
  Text('${l.a} · $b');
  Text('${a}\n${b}');
'''),
        isEmpty,
      );
    });
  });

  group('checkUiLiterals', () {
    const screen = "void f() {\n  Text('Lifelog');\n  Text('Hallo');\n}\n";
    const lifelog = AllowEntry(
      path: _path,
      literal: 'Lifelog',
      reason: 'App name.',
      line: 1,
    );

    test('an exception lets its literal through', () {
      final result = checkUiLiterals({_path: screen}, [lifelog]);
      expect(result.findings.map((f) => f.literal), ['Hallo']);
      expect(result.stale, isEmpty);
      expect(result.ok, isFalse);
    });

    test('an exception only counts for its own file', () {
      final result = checkUiLiterals({'lib/other.dart': screen}, [lifelog]);
      expect(result.findings.map((f) => f.literal), ['Lifelog', 'Hallo']);
      expect(result.stale, [lifelog]);
    });

    test('an exception that matches nothing is stale', () {
      final result = checkUiLiterals({_path: 'void f() {}\n'}, [lifelog]);
      expect(result.findings, isEmpty);
      expect(result.stale, [lifelog]);
      expect(result.ok, isFalse);
    });

    test('skips generated files, the mock and the quantity marks', () {
      const german = "void f() {\n  Text('Hämoglobin');\n}\n";
      final result = checkUiLiterals({
        'lib/l10n/app_localizations_de.dart': german,
        'lib/api/mock/mock_data.dart': german,
        'lib/api/mock_api_client.dart': german,
        'lib/widgets/quantity_highlight.dart': german,
      }, const []);
      expect(result.ok, isTrue);
    });

    test('nothing to report', () {
      final result = checkUiLiterals({_path: "void f() { Text(l.a); }\n"}, []);
      expect(result.ok, isTrue);
    });
  });

  group('parseAllowList', () {
    test('reads file, literal and reason; a literal may contain |', () {
      final list = parseAllowList(
        '# comment\n'
        '\n'
        'lib/a.dart | Lifelog | App name.\r\n'
        r'lib/b.dart | (?:ae|ä) | Regex for document text.'
        '\n',
      );
      expect(list.errors, isEmpty);
      expect(list.entries, hasLength(2));
      expect(list.entries[0].path, 'lib/a.dart');
      expect(list.entries[0].literal, 'Lifelog');
      expect(list.entries[0].reason, 'App name.');
      expect(list.entries[0].line, 3);
      expect(list.entries[1].literal, '(?:ae|ä)');
    });

    test('a missing reason, a missing part and a duplicate are errors', () {
      final list = parseAllowList(
        'lib/a.dart | Lifelog | \n'
        'lib/a.dart Lifelog\n'
        'lib/a.dart | Hallo | Reason.\n'
        'lib/a.dart | Hallo | Another reason.\n',
      );
      expect(list.entries, hasLength(1));
      expect(list.errors, hasLength(3));
      expect(list.errors[0], contains(':1:'));
      expect(list.errors[1], contains(':2:'));
      expect(list.errors[2], contains(':4:'));
    });
  });
}

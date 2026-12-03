// File names as titles wrap after „_“, „-“ and „.“, not in the middle of
// a word; a screen reader gets the name without the invisible characters.
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifelog/api/mock_api_client.dart';
import 'package:lifelog/widgets/file_name_text.dart';

import '../helpers.dart';

/// Short parts, so that the name has to wrap at 360 dp and can wrap at
/// every break point.
const name = 'brief_scan_labor.pdf';

/// A phone 360 dp wide.
void usePhoneWidth(WidgetTester tester) {
  tester.view.physicalSize = const Size(360, 800);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
}

/// Where the shown text of [text] starts a new line (offsets into its
/// string), measured on the laid out paragraph.
List<int> lineStarts(WidgetTester tester, Finder text) {
  final paragraph = tester.renderObject<RenderParagraph>(
    find.descendant(of: text, matching: find.byType(RichText)),
  );
  final shown = paragraph.text.toPlainText();
  final starts = <int>[];
  double? lastTop;
  for (var i = 0; i < shown.length; i++) {
    final boxes = paragraph.getBoxesForSelection(
      TextSelection(baseOffset: i, extentOffset: i + 1),
    );
    if (boxes.isEmpty) continue;
    final top = boxes.first.top;
    if (lastTop != null && top > lastTop + 0.5) starts.add(i);
    lastTop = top;
  }
  return starts;
}

/// Every new line starts right after a break point.
void expectWrapsAtBreakPoints(WidgetTester tester, Finder text) {
  final shown = breakableFileName(name);
  final starts = lineStarts(tester, text);
  expect(starts, isNotEmpty, reason: 'the name should wrap at 360 dp');
  for (final start in starts) {
    expect(shown[start - 1], zeroWidthSpace, reason: 'line starts at $start');
  }
}

void main() {
  test('a zero-width space after „_“, „-“ and „.“', () {
    final z = zeroWidthSpace;
    expect(
      breakableFileName('modelerror_brief2.pdf'),
      'modelerror_${z}brief2.${z}pdf',
    );
    expect(
      breakableFileName('01_lab_report_2026-01-20.pdf'),
      '01_${z}lab_${z}report_${z}2026-${z}01-${z}20.${z}pdf',
    );
    expect(breakableFileName('Befund'), 'Befund');
  });

  testWidgets('timeline at 360 dp: the file name wraps at its break points; '
      'its label has no invisible characters', (tester) async {
    final semantics = tester.ensureSemantics();
    usePhoneWidth(tester);
    turnOffAnimations(tester);
    final mock = MockApiClient(
      delay: Duration.zero,
      uploadDelay: Duration.zero,
      backgroundDelay: const Duration(hours: 1),
    );
    mock.useToken(mock.signInForTest('admin'));
    await mock.upload(
      testPdf(name).bytes,
      name,
      module: 'health',
      background: true,
    );
    await tester.pumpWidget(testApp(mock));
    await tester.pumpAndSettle();
    await openHealth(tester);

    expectWrapsAtBreakPoints(tester, findFileName(name));
    expect(
      find.bySemanticsLabel(RegExp(r'brief_scan_labor\.pdf')),
      findsWidgets,
    );
    expect(find.bySemanticsLabel(RegExp(zeroWidthSpace)), findsNothing);
    semantics.dispose();
  });

  testWidgets('selection list at 360 dp: the same', (tester) async {
    final semantics = tester.ensureSemantics();
    usePhoneWidth(tester);
    final chooser = FakeFileChooser()..pdfs = [testPdf(name)];
    await tester.pumpWidget(testApp(fastMock(), chooser: chooser));
    await tester.pumpAndSettle();
    await openHealth(tester);
    await tester.tap(
      find.descendant(
        of: find.byType(NavigationBar),
        matching: find.text('Hochladen'),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('PDFs auswählen'));
    await tester.pumpAndSettle();

    expectWrapsAtBreakPoints(tester, findFileName(name));
    expect(find.bySemanticsLabel(RegExp(zeroWidthSpace)), findsNothing);
    semantics.dispose();
  });
}

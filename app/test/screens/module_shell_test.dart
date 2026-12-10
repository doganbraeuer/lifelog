import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifelog/api/api_client.dart';
import 'package:lifelog/api/mock_api_client.dart';
import 'package:lifelog/screens/entry_screen.dart';
import 'package:lifelog/screens/question_screen.dart';
import 'package:lifelog/screens/series_screen.dart';
import 'package:lifelog/screens/routines_screen.dart';
import 'package:lifelog/screens/upload_screen.dart';
import 'package:lifelog/screens/timeline_screen.dart';

import '../helpers.dart';

/// Which page the navigation bar marks as selected.
int selectedTab(WidgetTester tester) =>
    tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex;

/// Which page is visible. Invisible pages (kept alive) do not count for
/// the finders.
int visiblePage(WidgetTester tester) {
  final pages = [
    find.byType(TimelineScreen),
    find.byType(RoutinesScreen),
    find.byType(UploadScreen),
    find.byType(QuestionScreen),
    find.byType(SeriesScreen),
  ];
  final hit = [
    for (var i = 0; i < pages.length; i++)
      if (pages[i].evaluate().isNotEmpty) i,
  ];
  expect(hit, hasLength(1), reason: 'exactly one page visible');
  return hit.single;
}

/// Swipe: to the left pages forward, to the right back.
Future<void> swipe(WidgetTester tester, {required bool toLeft}) async {
  await tester.fling(
    find.byType(PageView),
    Offset(toLeft ? -300 : 300, 0),
    1000,
  );
  await tester.pumpAndSettle();
}

/// Runs a page animation frame by frame (0.6 s). Needed where
/// pumpAndSettle() does not work: a single pump(400 ms) only produces one
/// frame in which the animation is only just starting.
Future<void> waitForAnimation(WidgetTester tester) async {
  for (var i = 0; i < 30; i++) {
    await tester.pump(const Duration(milliseconds: 20));
  }
}

Finder navItem(String label) =>
    find.descendant(of: find.byType(NavigationBar), matching: find.text(label));

Future<void> startApp(
  WidgetTester tester,
  MockApiClient mock, {
  FakeFileChooser? chooser,
}) async {
  await tester.pumpWidget(testApp(mock, chooser: chooser));
  await tester.pumpAndSettle();
  await openHealth(tester);
}

void main() {
  group('swiping and navigation bar', () {
    testWidgets('swiping changes the page, the bar follows', (tester) async {
      await startApp(tester, fastMock());
      expect((visiblePage(tester), selectedTab(tester)), (0, 0));

      await swipe(tester, toLeft: true);
      expect((visiblePage(tester), selectedTab(tester)), (1, 1));

      await swipe(tester, toLeft: true);
      expect((visiblePage(tester), selectedTab(tester)), (2, 2));

      await swipe(tester, toLeft: true);
      expect((visiblePage(tester), selectedTab(tester)), (3, 3));

      await swipe(tester, toLeft: true);
      expect((visiblePage(tester), selectedTab(tester)), (4, 4));

      // At the end („Verlauf“) it goes no further.
      await swipe(tester, toLeft: true);
      expect((visiblePage(tester), selectedTab(tester)), (4, 4));

      await swipe(tester, toLeft: false);
      expect((visiblePage(tester), selectedTab(tester)), (3, 3));
    });

    testWidgets('tapping in the bar pages to the page', (tester) async {
      await startApp(tester, fastMock());

      await tester.tap(navItem('Hochladen'));
      await tester.pumpAndSettle();
      expect((visiblePage(tester), selectedTab(tester)), (2, 2));

      await tester.tap(navItem('Routinen'));
      await tester.pumpAndSettle();
      expect((visiblePage(tester), selectedTab(tester)), (1, 1));

      await tester.tap(navItem('Zeitleiste'));
      await tester.pumpAndSettle();
      expect((visiblePage(tester), selectedTab(tester)), (0, 0));
    });

    testWidgets('jump over a page: the bar does not flicker', (tester) async {
      await startApp(tester, fastMock());

      await tester.tap(navItem('Fragen'));
      // During the animation the PageView passes „Routinen“ and
      // „Hochladen“; the bar should still show „Fragen“ throughout.
      for (var i = 0; i < 25; i++) {
        await tester.pump(const Duration(milliseconds: 16));
        expect(selectedTab(tester), 3, reason: 'Frame $i');
      }
      await tester.pumpAndSettle();
      expect(visiblePage(tester), 3);
    });
  });

  group('state is kept when switching', () {
    testWidgets('sort of the timeline', (tester) async {
      await startApp(tester, fastMock());

      await tester.tap(find.byIcon(Icons.sort));
      await tester.pumpAndSettle();
      await tester.tap(
        find.widgetWithText(CheckedPopupMenuItem<Sort>, 'Nach Importdatum'),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.arrow_downward));
      await tester.pumpAndSettle();

      await swipe(tester, toLeft: true);
      await swipe(tester, toLeft: true);
      await tester.tap(navItem('Zeitleiste'));
      await tester.pumpAndSettle();

      expect(find.text('Importdatum · älteste zuerst'), findsOneWidget);
    });

    testWidgets('scroll position of the timeline', (tester) async {
      // Enough entries so that the list scrolls.
      final mock = fastMock();
      for (var i = 0; i < 20; i++) {
        await mock.upload(
          Uint8List.fromList(utf8.encode('%PDF-1.4 Nr. $i')),
          'dokument_$i.pdf',
          module: 'health',
        );
      }
      await startApp(tester, mock);

      Finder readList() => find
          .descendant(
            of: find.byType(TimelineScreen),
            matching: find.byType(Scrollable),
          )
          .first;
      double position() =>
          tester.state<ScrollableState>(readList()).position.pixels;

      await tester.drag(readList(), const Offset(0, -400));
      await tester.pumpAndSettle();
      final before = position();
      expect(before, greaterThan(0));

      await swipe(tester, toLeft: true);
      await swipe(tester, toLeft: true);
      await swipe(tester, toLeft: false);
      await swipe(tester, toLeft: false);

      expect(visiblePage(tester), 0);
      expect(position(), before);
    });

    testWidgets('chosen file on „Hochladen“', (tester) async {
      final chooser = FakeFileChooser()..pdfs = [testPdf('befund.pdf')];
      await startApp(tester, fastMock(), chooser: chooser);
      await tester.tap(navItem('Hochladen'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('PDFs auswählen'));
      await tester.pumpAndSettle();

      await swipe(tester, toLeft: false); // to the routines
      await swipe(tester, toLeft: true); // back

      expect(findFileName('befund.pdf'), findsOneWidget);
      expect(uploadSelectionButton(1), findsOneWidget);
    });

    testWidgets('last answer on „Fragen“', (tester) async {
      await startApp(tester, fastMock());
      await tester.tap(navItem('Fragen'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Hämoglobin');
      await tester.pump();
      await tester.tap(find.byTooltip('Frage senden'));
      await tester.pumpAndSettle();
      expect(find.text('Quellen'), findsOneWidget);

      await tester.tap(navItem('Zeitleiste'));
      await tester.pumpAndSettle();
      await swipe(tester, toLeft: true);
      await swipe(tester, toLeft: true);
      await swipe(tester, toLeft: true);

      expect(visiblePage(tester), 3);
      expect(find.text('„Hämoglobin“'), findsOneWidget);
      expect(find.text('Quellen'), findsOneWidget);
    });
  });

  testWidgets('the queue keeps sending across the switch; then timeline '
      'with the new entries', (tester) async {
    // Each POST takes 500 ms; reading in the background takes no time.
    final mock = MockApiClient(
      delay: const Duration(milliseconds: 500),
      backgroundDelay: Duration.zero,
    );
    final chooser = FakeFileChooser()
      ..pdfs = [testPdf('neu1.pdf'), testPdf('neu2.pdf'), testPdf('neu3.pdf')];
    await startApp(tester, mock, chooser: chooser);
    await tester.tap(navItem('Hochladen'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('PDFs auswählen'));
    await tester.pumpAndSettle();

    // The bar is determinate, but pumpAndSettle() would wait for the
    // whole queue; pump(duration) shows the state in between.
    await tester.ensureVisible(uploadSelectionButton(3));
    await tester.pumpAndSettle();
    await tester.tap(uploadSelectionButton(3));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('0 von 3 gesendet'), findsOneWidget);

    // To „Fragen“ and back: the queue keeps sending.
    await tester.tap(navItem('Fragen'));
    await waitForAnimation(tester);
    expect(visiblePage(tester), 3);
    await tester.tap(navItem('Hochladen'));
    await waitForAnimation(tester);
    // Still sending (the card may be scrolled out of view).
    expect(
      find.textContaining(
        RegExp(r'^[12] von 3 gesendet$'),
        skipOffstage: false,
      ),
      findsOneWidget,
    );

    // To „Fragen“ again and let it finish there.
    await tester.tap(navItem('Fragen'));
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    await tester.tap(navItem('Hochladen'));
    await tester.pumpAndSettle();
    expect(find.textContaining('3 Dateien gesendet.'), findsOneWidget);

    // No review view opens for files; „Zur Zeitleiste“ shows the new
    // entries, which the shell has loaded again.
    expect(find.byType(EntryScreen), findsNothing);
    await tester.tap(find.text('Zur Zeitleiste'));
    await tester.pumpAndSettle();
    expect((visiblePage(tester), selectedTab(tester)), (0, 0));
    expect(find.text('Mock-Praxis Beispiel'), findsWidgets);
  });

  testWidgets('duplicate: „Vorhandenen Eintrag öffnen“ switches to the '
      'timeline', (tester) async {
    final mock = fastMock();
    await mock.upload(
      testPdf('doppelt.pdf').bytes,
      'doppelt.pdf',
      module: 'health',
    );
    final chooser = FakeFileChooser()..pdfs = [testPdf('doppelt.pdf')];
    await startApp(tester, mock, chooser: chooser);
    await tester.tap(navItem('Hochladen'));
    await tester.pumpAndSettle();
    await uploadPdfs(tester, 1);

    expect(find.text('1 schon vorhanden'), findsOneWidget);
    expect(find.text('doppelt.pdf: schon hochgeladen'), findsOneWidget);
    await tester.tap(find.text('Vorhandenen Eintrag öffnen'));
    await tester.pumpAndSettle();
    expect(find.byType(EntryScreen), findsOneWidget);

    await tapBack(tester);
    expect((visiblePage(tester), selectedTab(tester)), (0, 0));
  });
}

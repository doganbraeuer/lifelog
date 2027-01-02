// The filter of the timeline: one type of entries, chosen from those that
// are there.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifelog/api/api_client.dart';
import 'package:lifelog/api/mock/mock_data.dart' show infusionCardId;
import 'package:lifelog/api/mock_api_client.dart';
import 'package:lifelog/model/entry.dart';
import 'package:lifelog/model/entry_patch.dart';
import 'package:lifelog/screens/entry_screen.dart';
import 'package:lifelog/screens/review_series_screen.dart';
import 'package:lifelog/screens/timeline_screen.dart';

import '../helpers.dart';

final allTypes = find.text('Alle Typen');
final sheet = find.byType(BottomSheet);

/// „Infusion ✕“ above the list.
final active = find.byKey(const Key('removeFilter'));

Future<void> start(
  WidgetTester tester,
  ApiClient api, {
  FakeFileChooser? chooser,
}) async {
  turnOffAnimations(tester);
  useLargeScreen(tester);
  await tester.pumpWidget(testApp(api, chooser: chooser));
  await tester.pumpAndSettle();
  await openHealth(tester);
}

/// The texts of the sheet from top to bottom.
List<String> sheetTexts(WidgetTester tester) => [
  for (final text in tester.widgetList<Text>(
    find.descendant(of: sheet, matching: find.byType(Text)),
  ))
    text.data!,
];

/// Chooses [item], without its number, in the sheet.
Future<void> choose(WidgetTester tester, String item) async {
  await tester.tap(allTypes);
  await tester.pumpAndSettle();
  await tester.tap(
    find.descendant(
      of: sheet,
      matching: find.textContaining(RegExp("^$item( |\$)")),
    ),
  );
  await tester.pumpAndSettle();
}

/// The IDs of the rows, from top to bottom.
List<String> rows(WidgetTester tester) => [
  for (final element
      in find
          .descendant(
            of: find.byType(TimelineScreen),
            matching: find.byWidgetPredicate(
              (w) => switch (w.key) {
                ValueKey<String>(:final value) => value.startsWith('entry-'),
                _ => false,
              },
            ),
          )
          .evaluate())
    (element.widget.key! as ValueKey<String>).value.substring(6),
];

Future<List<String>> idsOf(MockApiClient mock, String type) async => [
  for (final entry in await mock.listEntries(module: 'health'))
    if (entry.type == type) entry.id,
];

Future<void> reload(WidgetTester tester) async {
  await tester.state<TimelineScreenState>(find.byType(TimelineScreen)).reload();
  await tester.pumpAndSettle();
}

Future<void> openPageNamed(WidgetTester tester, String name) async {
  await tester.tap(
    find.descendant(of: find.byType(NavigationBar), matching: find.text(name)),
  );
  await tester.pumpAndSettle();
}

/// Lists one entry with a type the app has no name for.
class UnnamedTypeMock extends MockApiClient {
  UnnamedTypeMock()
    : super(
        delay: Duration.zero,
        uploadDelay: Duration.zero,
        transcriptionDelay: Duration.zero,
        clock: () => mockNow,
      ) {
    useToken(signInForTest('admin'));
  }

  @override
  Future<List<EntrySummary>> listEntriesWithParameters(
    Map<String, String> parameter,
  ) async => [
    for (final (id, type) in [
      ('a', 'lab_report'),
      ('b', 'vaccination'),
      ('c', 'scan_report'),
    ])
      EntrySummary.fromJson({
        'id': id,
        'module': 'health',
        'type': type,
        'documentDate': '2026-10-14',
        'documentDateSource': 'document',
        'importedAt': '2026-11-01T18:42:00Z',
        'issuer': 'Ordination $id',
        'fileName': '$id.pdf',
        'status': 'ready',
        'needsReview': false,
      }),
  ];
}

void main() {
  testWidgets('the sheet has the types that occur, each with its number, in '
      'the order of the backend', (tester) async {
    final mock = fastMock(withKinds: true);
    await start(tester, mock);
    final all = await mock.listEntries(module: 'health');
    final names = {
      for (final kind in await mock.listKinds(module: 'health'))
        kind.id: kind.name,
    };
    int count(String id) => all.where((e) => e.type == id).length;

    await tester.tap(allTypes);
    await tester.pumpAndSettle();

    expect(sheetTexts(tester), [
      'Nach Typ filtern',
      'Alle Typen',
      for (final MapEntry(key: id, value: name) in names.entries)
        if (count(id) > 0) '$name (${count(id)})',
    ]);
    expect(sheetTexts(tester), contains('Infusion (1)'));
    expect(names.values, contains('Impfung'));
    expect(sheetTexts(tester).join(), isNot(contains('Impfung')));
  });

  testWidgets('choosing shows only this type, one tap shows all again', (
    tester,
  ) async {
    final mock = fastMock(withKinds: true);
    await start(tester, mock);
    final before = rows(tester);

    await choose(tester, 'Arztbrief');
    expect(sheet, findsNothing);
    expect(rows(tester), await idsOf(mock, 'doctor_letter'));
    expect(
      find.descendant(of: active, matching: find.text('Arztbrief')),
      findsOneWidget,
    );
    expect(allTypes, findsNothing);

    await tester.tap(active);
    await tester.pumpAndSettle();
    expect(rows(tester), before);
    expect(active, findsNothing);
    expect(allTypes, findsOneWidget);
  });

  testWidgets('„Alle Typen“ in the sheet and closing it change nothing', (
    tester,
  ) async {
    await start(tester, fastMock(withKinds: true));
    final before = rows(tester);
    await choose(tester, 'Alle Typen');
    expect(rows(tester), before);
    await tester.tap(allTypes);
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(sheet, findsNothing);
    expect(rows(tester), before);
    expect(active, findsNothing);
  });

  testWidgets('the filter stands above the list and does not scroll away', (
    tester,
  ) async {
    await start(tester, fastMock(withKinds: true));
    await choose(tester, 'Arztbrief');
    expect(
      find.ancestor(of: active, matching: find.byType(Scrollable)),
      // The page view of the module, not the list.
      findsOneWidget,
    );
  });

  testWidgets('works with a backend that does not know the kinds', (
    tester,
  ) async {
    final mock = fastMock();
    await start(tester, mock);
    await tester.tap(allTypes);
    await tester.pumpAndSettle();
    expect(
      [for (final text in sheetTexts(tester).skip(2)) text.split(' (').first],
      ['Arztbrief', 'Laborbefund', 'Rezept', 'Sonstiges'],
    );
    final letters = await idsOf(mock, 'doctor_letter');
    await tester.tap(find.text('Arztbrief (${letters.length})'));
    await tester.pumpAndSettle();
    expect(rows(tester), letters);
  });

  testWidgets('types without a name are one item at the end', (tester) async {
    await start(tester, UnnamedTypeMock());
    await tester.tap(allTypes);
    await tester.pumpAndSettle();
    expect(sheetTexts(tester).skip(2), ['Laborbefund (1)', 'Dokument (2)']);

    await tester.tap(find.text('Dokument (2)'));
    await tester.pumpAndSettle();
    expect(rows(tester), ['b', 'c']);
    expect(
      find.descendant(of: active, matching: find.text('Dokument')),
      findsOneWidget,
    );
  });

  testWidgets('with one type there is no button', (tester) async {
    final mock = fastMock();
    for (final entry in await mock.listEntries(module: 'health')) {
      if (entry.type != 'lab_report') await mock.deleteEntry(entry.id);
    }
    await start(tester, mock);
    expect(rows(tester), isNotEmpty);
    expect(allTypes, findsNothing);
  });

  testWidgets('the filter goes away with the last entry of the type', (
    tester,
  ) async {
    final mock = fastMock(withKinds: true);
    await start(tester, mock);
    await choose(tester, 'Infusion');
    expect(rows(tester), [infusionCardId]);

    await mock.deleteEntry(infusionCardId);
    await reload(tester);
    expect(active, findsNothing);
    expect(
      rows(tester),
      hasLength((await mock.listEntries(module: 'health')).length),
    );
  });

  testWidgets('a corrected type does the same, and the filter does not come '
      'back with the next entry of the type', (tester) async {
    final mock = fastMock(withKinds: true);
    await start(tester, mock);
    await choose(tester, 'Infusion');

    await mock.correct(infusionCardId, const EntryPatch(type: 'other'));
    await reload(tester);
    expect(active, findsNothing);
    final all = rows(tester);

    await mock.correct(infusionCardId, const EntryPatch(type: 'infusion'));
    await reload(tester);
    expect(active, findsNothing);
    expect(rows(tester), all);
  });

  testWidgets('opening an entry, sorting and reloading keep the filter', (
    tester,
  ) async {
    final mock = fastMock(withKinds: true);
    await start(tester, mock);
    await choose(tester, 'Arztbrief');
    final letters = rows(tester);

    await tester.tap(find.byKey(ValueKey('entry-${letters.first}')));
    await tester.pumpAndSettle();
    expect(find.byType(EntryScreen), findsOneWidget);
    await tapBack(tester);
    expect(rows(tester), letters);

    await tester.tap(find.byIcon(Icons.arrow_downward));
    await tester.pumpAndSettle();
    expect(rows(tester), letters.reversed);
    expect(active, findsOneWidget);
  });

  testWidgets('„Alle prüfen (n)“ counts and opens only what is shown', (
    tester,
  ) async {
    final mock = fastMock(withKinds: true);
    await start(tester, mock);
    await choose(tester, 'Infusion');
    await tester.tap(find.text('Alle prüfen (1)'));
    await tester.pumpAndSettle();
    final series = tester.widget<ReviewSeriesScreen>(
      find.byType(ReviewSeriesScreen),
    );
    expect(series.entryIds, [infusionCardId]);
  });

  testWidgets('what is being read is hidden, and the list still notices when '
      'it is ready', (tester) async {
    var now = mockNow;
    final mock = MockApiClient(
      delay: Duration.zero,
      uploadDelay: Duration.zero,
      transcriptionDelay: Duration.zero,
      backgroundDelay: const Duration(seconds: 20),
      clock: () => now,
    );
    mock.useToken(mock.signInForTest('admin'));
    final pdf = testPdf('labor.pdf');
    final sent = await mock.upload(
      pdf.bytes,
      pdf.name,
      module: 'health',
      background: true,
    );
    await start(tester, mock);
    expect(rows(tester), contains(sent.id));

    final type = (await mock.listEntries(module: 'health')).first.type!;
    final name = {
      'doctor_letter': 'Arztbrief',
      'lab_report': 'Laborbefund',
      'prescription': 'Rezept',
      'other': 'Sonstiges',
    }[type]!;
    final ofType = await idsOf(mock, type);
    await choose(tester, name);
    expect(rows(tester), ofType);

    now = now.add(const Duration(seconds: 30));
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    await tester.tap(active);
    await tester.pumpAndSettle();
    final ready = await mock.listEntries(module: 'health');
    expect([for (final e in ready) e.id], contains(sent.id));
    expect(find.text('Noch nicht fertig'), findsNothing);
  });

  testWidgets('a text import ends the filter', (tester) async {
    await start(tester, fastMock(withKinds: true));
    await choose(tester, 'Infusion');

    await openPageNamed(tester, 'Upload');
    await tester.tap(find.text('Text eingeben'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, 'Dokumentinhalt'),
      'Zahnarztpraxis Beispiel\nKontrolle vom 03.11.2026',
    );
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'Importieren'));
    await tester.pumpAndSettle();
    await tapBack(tester);

    expect(active, findsNothing);
    expect(find.text('Zahnarztpraxis Beispiel'), findsOneWidget);
  });

  testWidgets('sent files end the filter', (tester) async {
    final chooser = FakeFileChooser()
      ..pdfs = [testPdf('unreadable.pdf'), testPdf('labor.pdf')];
    await start(tester, fastMock(withKinds: true), chooser: chooser);
    await choose(tester, 'Infusion');

    await openPageNamed(tester, 'Upload');
    await uploadPdfs(tester, 2);
    // Without „Zur Zeitleiste“.
    await openPageNamed(tester, 'Zeitleiste');

    expect(active, findsNothing);
    expect(findFileName('unreadable.pdf'), findsOneWidget);
  });

  testWidgets('a screen reader hears what the buttons do', (tester) async {
    final handle = tester.ensureSemantics();
    await start(tester, fastMock(withKinds: true));
    expect(
      tester.getSemantics(allTypes),
      isSemantics(label: 'Alle Typen', isButton: true, hasTapAction: true),
    );
    await choose(tester, 'Infusion');
    expect(find.semantics.byLabel('Filter „Infusion“ entfernen'), findsOne);
    expect(tester.getSize(active).height, greaterThanOrEqualTo(40));
    handle.dispose();
  });
}

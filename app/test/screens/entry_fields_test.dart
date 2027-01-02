// The entry view with the fields and rows of its kind: the infusion card and
// the letter of the mock, and that entries without fields look as before.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifelog/api/api_client.dart';
import 'package:lifelog/api/mock/mock_data.dart';
import 'package:lifelog/api/mock_api_client.dart';
import 'package:lifelog/model/entry.dart';
import 'package:lifelog/model/entry_patch.dart';
import 'package:lifelog/model/kind.dart';
import 'package:lifelog/model/plain_date.dart';
import 'package:lifelog/model/verification.dart';
import 'package:lifelog/module/module_catalog.dart';
import 'package:lifelog/screens/entry_screen.dart';

import '../helpers.dart';
import 'routine_overflow_test.dart' show loadRoboto;

const _letterId = '6727a19ac2b4e5d6f7a8b9fc';
const _askAgain = 'Bitte prüfen: Wert oder Datum nicht im Original gefunden';

/// Remembers the corrections it gets, and answers [facts] for the lab report
/// if they are set.
class _Mock extends MockApiClient {
  _Mock() : super(delay: Duration.zero, clock: () => mockNow, withKinds: true) {
    useToken(signInForTest('admin'));
  }

  final patches = <Map<String, dynamic>>[];
  List<Fact>? facts;
  PlainDate? documentDate;

  @override
  Future<Entry> correct(String id, EntryPatch patch) {
    patches.add(patch.toJson());
    return super.correct(id, patch);
  }

  @override
  Future<Entry> getEntry(String id) async {
    final entry = await super.getEntry(id);
    final facts = this.facts;
    return facts == null
        ? entry
        : Entry(
            id: entry.id,
            module: entry.module,
            type: entry.type,
            documentDate: documentDate,
            importedAt: entry.importedAt,
            issuer: entry.issuer,
            fullText: '',
            facts: facts,
            file: entry.file,
            corrections: const [],
            verification: const Verification.notRun(),
          );
  }
}

Future<void> _open(
  WidgetTester tester,
  ApiClient api,
  String id, {
  Locale locale = const Locale('de'),
  bool withKinds = true,
}) async {
  final kinds = withKinds ? await api.listKinds(module: 'health') : null;
  await tester.pumpWidget(const SizedBox()); // closes an entry from before
  await tester.pumpWidget(
    ModuleCatalogScope(
      catalog: ModuleCatalog.defaults().withKinds({
        if (kinds != null)
          'health': KindsAnswer(language: locale.languageCode, kinds: kinds),
      }),
      child: localizedApp(
        EntryScreen(api: api, entryId: id),
        locale: locale,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

/// The texts of the section „Erkannte Angaben“ from top to bottom.
List<String> _details(WidgetTester tester) {
  final texts = [
    for (final text in tester.widgetList<Text>(find.byType(Text))) ?text.data,
  ];
  return texts.sublist(
    texts.indexOf('Erkannte Angaben') + 1,
    texts.indexOf('Volltext'),
  );
}

void main() {
  testWidgets('the infusion card: rows with their date, the rest below', (
    tester,
  ) async {
    useLargeScreen(tester);
    await _open(tester, fastMock(withKinds: true), infusionCardId);
    expect(_details(tester), [
      '12.01.2026',
      ...['Präparat', 'Ferromust'],
      ...['Menge', '500 mg'],
      ...['Ort', 'Ordination'],
      ...['Beschwerden', 'Kopfschmerzen', 'Von dir ergänzt', _askAgain],
      '10.03.2026',
      ...['Präparat', 'Ferromust'],
      ...['Menge', '1 g'],
      ...['Ort', 'Ordination'],
      '16.06.2026',
      ...['Präparat', 'Magnemust', _askAgain],
      ...['Menge', '200 mg', _askAgain],
      ...['Ort', 'Ambulanz', _askAgain],
      'Weitere Angaben',
      ...['Ferritin', '18 µg/l'],
      'Noch leer: Nächster Termin',
    ]);
  });

  testWidgets('in English: names of the fields, dates and lines', (
    tester,
  ) async {
    useLargeScreen(tester);
    final api = fastMock(withKinds: true, language: () => 'en');
    await _open(tester, api, infusionCardId, locale: const Locale('en'));
    expect(find.text('Jan 12, 2026'), findsOneWidget);
    expect(find.text('Preparation'), findsNWidgets(3));
    expect(find.byTooltip('Change Preparation'), findsNWidgets(3));
    expect(find.text('Präparat'), findsNothing);
    expect(
      find.text('Please check: value or date not found in the original'),
      findsNWidgets(4),
    );
    expect(find.text('Added by you'), findsOneWidget);
    expect(find.text('More details'), findsOneWidget);
    expect(find.text('Still empty: Next appointment'), findsOneWidget);
  });

  testWidgets('a letter: no titles, the empty field asks for nothing', (
    tester,
  ) async {
    useLargeScreen(tester);
    await _open(tester, fastMock(withKinds: true), _letterId);
    expect(_details(tester), [
      ...['Grund', 'Kontrolle nach Erkältung'],
      ...['Ergebnis', 'Lunge frei'],
      ...['Behandlung', 'Zwei Wochen Schonung'],
      'Noch leer: Nächster Termin',
    ]);
    expect(find.text('Geprüft'), findsNothing);
  });

  testWidgets('without a field at its values an entry looks as before', (
    tester,
  ) async {
    useLargeScreen(tester);
    for (final id in [labReportId, doctorLetterId, prescriptionId]) {
      await _open(tester, fastMock(), id, withKinds: false);
      final before = _details(tester);
      // The kinds of the letter and the prescription have fields.
      await _open(tester, fastMock(withKinds: true), id);
      expect(_details(tester), before, reason: id);
      expect(find.textContaining('Noch leer'), findsNothing);
    }
  });

  testWidgets('an unknown kind: every value with its name and its date', (
    tester,
  ) async {
    useLargeScreen(tester);
    await _open(
      tester,
      fastMock(withKinds: true),
      infusionCardId,
      withKinds: false,
    );
    final details = _details(tester);
    expect(details.take(2), ['Ferritin', '18 µg/l']);
    expect(details, containsAllInOrder(['Magnemust', 'Datum: 16.06.2026']));
    expect(find.text('Datum: 12.01.2026'), findsNWidgets(4));
    expect(details, isNot(contains('Weitere Angaben')));
    expect(find.text('Dokument'), findsWidgets);
  });

  testWidgets('a correction sends what it sent before and keeps the row', (
    tester,
  ) async {
    useLargeScreen(tester);
    final api = _Mock();
    await _open(tester, api, infusionCardId);
    await tester.tap(find.byTooltip('Menge korrigieren').at(1));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, '2');
    await tester.tap(find.text('Speichern'));
    await tester.pumpAndSettle();
    expect(api.patches, [
      {
        'facts': [
          {'id': 'f6', 'value': '2'},
        ],
      },
    ]);
    expect(
      _details(tester),
      containsAllInOrder(['10.03.2026', 'Ferromust', '2 g', '16.06.2026']),
    );
    final fact = (await api.getEntry(infusionCardId)).facts
        .firstWhere((f) => f.id == 'f6');
    expect((fact.field, fact.row, fact.date?.iso), ('amount', 2, '2026-03-10'));
  });

  testWidgets('another kind and back: nothing is lost', (tester) async {
    useLargeScreen(tester);
    final api = _Mock();
    await _open(tester, api, infusionCardId);
    final before = _details(tester);

    Future<void> choose(String current, String next) async {
      await tester.tap(find.byTooltip('Typ korrigieren'));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(DropdownButtonFormField<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining(next).last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Speichern'));
      await tester.pumpAndSettle();
    }

    await choose('Infusion', 'Befinden');
    // Of the fields only „Beschwerden“ is one of this kind too.
    expect(_details(tester).take(3), [
      '12.01.2026',
      'Beschwerden',
      'Kopfschmerzen',
    ]);
    expect(_details(tester), contains('Datum: 16.06.2026'));
    await choose('Befinden', 'Infusion');
    expect(_details(tester), before);
  });

  testWidgets('checked by the user: the lines are neutral', (tester) async {
    useLargeScreen(tester);
    final api = fastMock(withKinds: true);
    await api.reviewEntry(infusionCardId);
    await _open(tester, api, infusionCardId);
    expect(find.text(_askAgain), findsNothing);
    expect(
      find.text('Wert oder Datum nicht im Original gefunden'),
      findsNWidgets(4),
    );
    expect(find.text('Von dir ergänzt'), findsOneWidget);
  });

  testWidgets('the explanation names the line of a value with a date', (
    tester,
  ) async {
    useLargeScreen(tester);
    await _open(tester, fastMock(withKinds: true), infusionCardId);
    await tester.tap(find.byTooltip(de.verificationExplanationTooltip));
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byType(BottomSheet),
        matching: find.text(_askAgain),
      ),
      findsOneWidget,
    );
  });

  testWidgets('a lab report with a day of collection: once above, or at the '
      'values', (tester) async {
    useLargeScreen(tester);
    final day = PlainDate(2026, 1, 12);
    Fact fact(String id, PlainDate? date) =>
        Fact(id: id, name: id, value: '1', date: date);
    final api = _Mock()..documentDate = PlainDate(2026, 1, 14);
    api.facts = [fact('a', day), fact('b', day)];
    await _open(tester, api, labReportId);
    expect(_details(tester), [
      'Alle Angaben vom 12.01.2026',
      ...['a', '1', 'b', '1'],
    ]);

    api.facts = [fact('a', day), fact('b', api.documentDate), fact('c', null)];
    await _open(tester, api, labReportId);
    expect(_details(tester), [
      ...['a', '1', 'Datum: 12.01.2026'],
      ...['b', '1', 'c', '1'],
    ]);
  });

  testWidgets('rows without a date: their number', (tester) async {
    useLargeScreen(tester);
    final api = _Mock();
    api.facts = [
      for (final (row, name) in [(1, 'Ferromust'), (2, 'Magnemust')])
        Fact(id: 'f$row', name: '', value: name, field: 'medicine', row: row),
    ];
    await _open(tester, api, prescriptionId);
    expect(_details(tester), [
      'Zeile 1',
      ...['Medikament', 'Ferromust'],
      'Zeile 2',
      ...['Medikament', 'Magnemust'],
      'Noch leer: Stärke, Einnahme, Packung',
    ]);
  });

  testWidgets('the title of a row is a heading for a screen reader', (
    tester,
  ) async {
    useLargeScreen(tester);
    final handle = tester.ensureSemantics();
    await _open(tester, fastMock(withKinds: true), infusionCardId);
    for (final title in ['12.01.2026', '16.06.2026', 'Weitere Angaben']) {
      expect(
        tester.getSemantics(find.text(title)).flagsCollection.isHeader,
        isTrue,
        reason: title,
      );
    }
    handle.dispose();
  });

  group('360 dp wide, text at 200 %', () {
    setUpAll(loadRoboto);
    for (final language in ['de', 'en']) {
      testWidgets(language, (tester) async {
        tester.view
          ..physicalSize = const Size(360, 640)
          ..devicePixelRatio = 1;
        tester.platformDispatcher.textScaleFactorTestValue = 2;
        addTearDown(tester.view.reset);
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await _open(
          tester,
          fastMock(withKinds: true, language: () => language),
          infusionCardId,
          locale: Locale(language),
        );
        final last = find.textContaining(
          language == 'de' ? 'Noch leer' : 'Still empty',
        );
        await tester.scrollUntilVisible(
          last,
          300,
          scrollable: find.byType(Scrollable).first,
        );
        expect(last, findsOneWidget);
      });
    }
  });
}

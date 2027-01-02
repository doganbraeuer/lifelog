// The kinds of entries from `GET /kinds`: when the app asks, which answer it
// keeps, and what it shows without one.
import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifelog/api/api_exception.dart';
import 'package:lifelog/api/mock_api_client.dart';
import 'package:lifelog/model/kind.dart';
import 'package:lifelog/module/kinds_loader.dart';
import 'package:lifelog/module/module_catalog.dart';
import 'package:lifelog/session/session_controller.dart';

import '../helpers.dart';

Kind kind(String id, String name) =>
    Kind(id: id, name: name, icon: 'lab', fields: const []);

/// A backend whose answer to `GET /kinds` the test sets.
class KindsMock extends MockApiClient {
  KindsMock() : super(delay: Duration.zero, clock: () => mockNow) {
    useToken(signInForTest('admin'));
  }

  Future<List<Kind>> Function() answer = () async => [
    kind('lab_report', 'Labor'),
  ];
  final asked = <String>[];

  @override
  Future<List<Kind>> listKinds({required String module}) {
    asked.add(module);
    return answer();
  }
}

const offline = ApiException(code: ErrorCode.networkError, message: '');

/// As from a backend that does not know the path, without our error format.
const notThere = ApiException(
  httpStatus: 404,
  code: ErrorCode.unexpectedResponse,
  message: '',
);

class BrokenStore implements KindsStore {
  @override
  Future<String?> read() => throw StateError('no folder');

  @override
  Future<void> write(String json) => throw StateError('no folder');
}

void main() {
  late KindsMock api;
  late MemoryKindsStore store;
  late String language;
  late DateTime now;

  setUp(() {
    api = KindsMock();
    store = MemoryKindsStore();
    language = 'de';
    now = mockNow;
  });

  KindsLoader loader({KindsStore? from}) {
    final result = KindsLoader(
      store: from ?? store,
      api: api,
      modules: const ['health'],
      language: () => language,
      clock: () => now,
    );
    addTearDown(result.dispose);
    return result;
  }

  String? name(KindsLoader kinds) =>
      kinds.answers['health']?.kinds.firstOrNull?.name;

  test(
    'the answer applies, is stored and is there at the next start',
    () async {
      final first = loader();
      await first.ask();
      expect(api.asked, ['health']);
      expect(name(first), 'Labor');

      final second = loader();
      await second.load();
      expect(name(second), 'Labor');
      expect(second.answers['health']!.language, 'de');
      expect(api.asked, hasLength(1));
    },
  );

  test('no connection: the last answer stays', () async {
    await loader().ask();
    api.answer = () async => throw offline;
    final next = loader();
    await next.ask();
    expect(name(next), 'Labor');
    expect(store.json, contains('Labor'));
  });

  test('404: no answer any more, here and at the next start', () async {
    await loader().ask();
    api.answer = () async => throw notThere;
    final next = loader();
    await next.ask();
    expect(next.answers, isEmpty);
    final later = loader();
    await later.load();
    expect(later.answers, isEmpty);
  });

  test('a broken file or no access counts as nothing stored', () async {
    for (final text in ['{', '[]', '{"health":{"language":"de"}}', '""']) {
      store.json = text;
      final kinds = loader();
      await kinds.load();
      expect(kinds.answers, isEmpty, reason: text);
    }
    final kinds = loader(from: BrokenStore());
    await kinds.ask();
    expect(name(kinds), 'Labor');
  });

  test('a late answer in the former language is dropped', () async {
    final german = Completer<List<Kind>>();
    api.answer = () => german.future;
    final kinds = loader();
    final first = kinds.ask();
    await pumpEventQueue();

    language = 'en';
    api.answer = () async => [kind('lab_report', 'Lab')];
    await kinds.ask();
    german.complete([kind('lab_report', 'Labor')]);
    await first;
    expect(name(kinds), 'Lab');
    expect(kinds.answers['health']!.language, 'en');
  });

  test('the same answer again changes nothing', () async {
    final kinds = loader();
    var changes = 0;
    kinds.addListener(() => changes++);
    await kinds.ask();
    await kinds.ask();
    expect(api.asked, hasLength(2));
    expect(changes, 1);
  });

  group('back in the foreground', () {
    test('asks again only if the answer is older than a day', () async {
      final kinds = loader();
      await kinds.ask();
      now = now.add(const Duration(hours: 24));
      await kinds.askIfDue();
      expect(api.asked, hasLength(1));

      now = now.add(const Duration(minutes: 1));
      api.answer = () async => [kind('infusion', 'Infusion')];
      await kinds.askIfDue();
      expect(name(kinds), 'Infusion');
      await kinds.askIfDue();
      expect(api.asked, hasLength(2));
    });

    test('asks again if it failed, not after a 404', () async {
      final kinds = loader();
      api.answer = () async => throw offline;
      await kinds.ask();
      await kinds.askIfDue();
      expect(api.asked, hasLength(2));

      api.answer = () async => throw notThere;
      await kinds.askIfDue();
      await kinds.askIfDue();
      expect(api.asked, hasLength(3));
    });
  });

  group('in the app', () {
    Future<void> start(WidgetTester tester, {String? stored}) async {
      useLargeScreen(tester);
      store.json = stored;
      await tester.pumpWidget(testApp(api, kindsStore: store));
      await tester.pumpAndSettle();
      await openHealth(tester);
    }

    testWidgets('the names of the backend; asked once', (tester) async {
      await start(tester);
      expect(find.text('Labor'), findsWidgets);
      expect(find.text('Laborbefund'), findsNothing);
      // The backend does not offer the other kinds.
      expect(find.text('Arztbrief'), findsNothing);
      expect(find.text('Dokument'), findsWidgets);
      expect(find.byIcon(ModuleCatalog.unknownIcon), findsWidgets);
      expect(find.text('doctor_letter'), findsNothing);
      expect(api.asked, ['health']);
    });

    testWidgets('no connection to /kinds: the stored names, no message', (
      tester,
    ) async {
      api.answer = () async => throw offline;
      await start(
        tester,
        stored: jsonEncode({
          'health': KindsAnswer(
            language: 'de',
            kinds: [kind('lab_report', 'Blutbild')],
          ),
        }),
      );
      expect(find.text('Blutbild'), findsWidgets);
      expect(find.byType(SnackBar), findsNothing);
    });

    testWidgets('a backend without /kinds: the four types of before', (
      tester,
    ) async {
      api.answer = () async => throw notThere;
      await start(tester);
      for (final name in ['Laborbefund', 'Arztbrief', 'Rezept', 'Sonstiges']) {
        expect(find.text(name), findsWidgets, reason: name);
      }
      expect(find.byType(SnackBar), findsNothing);
    });

    testWidgets('a new language asks again and applies to open pages', (
      tester,
    ) async {
      await start(tester);
      api.answer = () async => [kind('lab_report', 'Lab')];
      tester.platformDispatcher.localesTestValue = const [Locale('en')];
      addTearDown(tester.platformDispatcher.clearLocalesTestValue);
      await tester.pumpAndSettle();
      expect(api.asked, hasLength(2));
      expect(find.text('Lab'), findsWidgets);
      expect(find.text('Labor'), findsNothing);
    });

    testWidgets('a new login asks again; the answer stays at logout', (
      tester,
    ) async {
      await tester.pumpWidget(
        testApp(api, store: FakeSessionStore(), kindsStore: store),
      );
      await tester.pumpAndSettle();
      expect(api.asked, isEmpty);

      await logIn(tester, 'admin', MockApiClient.mockAdminPassword);
      expect(api.asked, hasLength(1));
      final stored = store.json;
      expect(stored, contains('Labor'));

      await SessionScope.of(tester.element(find.text('Gesundheit'))).logout();
      await tester.pumpAndSettle();
      expect(store.json, stored);

      await logIn(tester, 'admin', MockApiClient.mockAdminPassword);
      expect(api.asked, hasLength(2));
    });
  });
}

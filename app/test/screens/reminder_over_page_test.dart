// A tap on a reminder while a page lies on top of the open module: the page
// closes and „Routinen“ shows the occurrence. A dialog, a sheet and the
// routine form stay open, because something typed could be lost; a page that
// is saving stays open too, so that its answer still arrives.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifelog/api/api_exception.dart';
import 'package:lifelog/api/mock_api_client.dart';
import 'package:lifelog/model/entry.dart';
import 'package:lifelog/model/entry_patch.dart';
import 'package:lifelog/model/plain_date.dart';
import 'package:lifelog/model/routine.dart';
import 'package:lifelog/module/module_catalog.dart';
import 'package:lifelog/module/module_definition.dart';
import 'package:lifelog/reminders/reminder_plan.dart';
import 'package:lifelog/screens/entry_screen.dart';
import 'package:lifelog/screens/module_shell.dart';
import 'package:lifelog/screens/modules_screen.dart';
import 'package:lifelog/screens/occurrence_sheet.dart';
import 'package:lifelog/screens/original_file_screen.dart';
import 'package:lifelog/screens/original_location_screen.dart';
import 'package:lifelog/screens/review_series_screen.dart';
import 'package:lifelog/screens/routine_detail_screen.dart';
import 'package:lifelog/screens/routine_form_screen.dart';
import 'package:lifelog/screens/routines_screen.dart';
import 'package:lifelog/screens/series_screen.dart';
import 'package:lifelog/screens/timeline_screen.dart';

import '../helpers.dart';
import 'entry_screen_test.dart' show tapAndSettle, uploadInBackground;
import 'routines_screen_test.dart' show navItem;

/// Holds the answers to everything a page saves until [gate] is completed;
/// with [error] they are an error.
mixin _Held on MockApiClient {
  Completer<void>? gate;
  ApiException? error;

  Future<void> _answer() async {
    await gate?.future;
    if (error case final error?) throw error;
  }

  @override
  Future<Entry> correct(String id, EntryPatch patch) async {
    await _answer();
    return super.correct(id, patch);
  }

  @override
  Future<void> deleteEntry(String id) async {
    await _answer();
    await super.deleteEntry(id);
  }

  @override
  Future<Entry> reviewEntry(String id) async {
    await _answer();
    return super.reviewEntry(id);
  }

  @override
  Future<Entry> retryEntry(String id) async {
    await _answer();
    return super.retryEntry(id);
  }

  @override
  Future<void> deleteRoutine(String id) async {
    await _answer();
    await super.deleteRoutine(id);
  }

  @override
  Future<Routine> pauseRoutine(String id, {PlainDate? until}) async {
    await _answer();
    return super.pauseRoutine(id, until: until);
  }

  @override
  Future<Routine> updateRoutine(String id, RoutinePatch patch) async {
    await _answer();
    return super.updateRoutine(id, patch);
  }
}

class _HeldMock extends MockApiClient with _Held {
  _HeldMock()
    : super(
        delay: Duration.zero,
        uploadDelay: Duration.zero,
        backgroundDelay: Duration.zero,
        clock: () => mockNow,
      ) {
    useToken(signInForTest('admin'));
  }
}

/// Reads an uploaded file at once, so that the entry opens with „Speichern“
/// and „Verwerfen“.
class _HeldLegacyMock extends LegacyMock with _Held {
  _HeldLegacyMock() : super(clock: () => mockNow);
}

void main() {
  late MockApiClient mock;
  late FakeReminders reminders;

  /// The app in „Gesundheit“, on the tab [tab].
  Future<void> open(
    WidgetTester tester, {
    String? tab,
    MockApiClient? api,
    FakeFileChooser? chooser,
    ModuleCatalog? catalog,
  }) async {
    mock = api ?? fastMock(catalog: catalog);
    reminders = FakeReminders();
    useLargeScreen(tester);
    await tester.pumpWidget(
      testApp(mock, reminders: reminders, chooser: chooser, catalog: catalog),
    );
    await tester.pumpAndSettle();
    await openHealth(tester);
    if (tab != null) await tapAndSettle(tester, navItem(tab));
  }

  /// The user taps the reminder of „Blutdruck messen“ at 08:00.
  Future<void> tapReminder({String module = 'health', String? action}) async {
    final routines = await mock.listRoutines(module: 'health');
    reminders.onTap!(
      ReminderTap(
        module: module,
        routineId: routines.firstWhere((r) => r.name == 'Blutdruck messen').id,
        dueAt: DateTime.utc(2026, 11, 4, 7),
        actionId: action,
      ),
    );
  }

  /// The module is there once, on the tab „Routinen“, with nothing on top.
  void expectRoutinesTab(WidgetTester tester) {
    expect(find.byType(ModuleShell), findsOneWidget);
    expect(find.byType(RoutinesScreen), findsOneWidget);
    expect(
      ModalRoute.of(tester.element(find.byType(ModuleShell)))!.isCurrent,
      isTrue,
    );
  }

  /// The sheet of the occurrence lies directly on the tab „Routinen“;
  /// „Nein“ logs it and leads back there.
  Future<void> expectOccurrenceOnTab(WidgetTester tester) async {
    expect(find.byType(OccurrenceSheet), findsOneWidget);
    expect(find.byType(RoutinesScreen), findsOneWidget);
    await tapAndSettle(tester, find.text('Nein, ausgelassen'));
    expect(find.text('„Blutdruck messen“ ausgelassen.'), findsOneWidget);
    expect(find.byType(OccurrenceSheet), findsNothing);
    expectRoutinesTab(tester);
  }

  Future<void> openSeriesDetail(WidgetTester tester) async {
    await tapAndSettle(tester, find.text('Blutdruck (mmHg)'));
    expect(find.byType(SeriesDetailScreen), findsOneWidget);
  }

  Future<void> openEntry(WidgetTester tester, [String id = labReportId]) async {
    await tester.ensureVisible(find.byKey(ValueKey('entry-$id')));
    await tapAndSettle(tester, find.byKey(ValueKey('entry-$id')));
    expect(find.byType(EntryScreen), findsOneWidget);
  }

  Future<void> openRoutineDetail(WidgetTester tester) async {
    await tapAndSettle(tester, find.text('Wasser'));
    expect(find.byType(RoutineDetailScreen), findsOneWidget);
  }

  /// A button at the end of the detail of a routine.
  Future<void> tapInDetail(WidgetTester tester, String label) async {
    await tester.scrollUntilVisible(
      find.text(label),
      300,
      scrollable: find.byType(Scrollable).last,
    );
    await tapAndSettle(tester, find.text(label));
  }

  group('the page closes, „Routinen“ shows the occurrence', () {
    testWidgets('detail of a series', (tester) async {
      await open(tester, tab: 'Werte');
      await openSeriesDetail(tester);
      await tapReminder();
      await tester.pumpAndSettle();
      expect(find.byType(SeriesDetailScreen), findsNothing);
      await expectOccurrenceOnTab(tester);
    });

    testWidgets('entry opened from the detail of a series', (tester) async {
      await open(tester, tab: 'Werte');
      await openSeriesDetail(tester);
      await tapAndSettle(tester, find.text('135/85 mmHg'));
      expect(find.byType(EntryScreen), findsOneWidget);
      await tapReminder();
      await tester.pumpAndSettle();
      expect(find.byType(EntryScreen), findsNothing);
      expect(find.byType(SeriesDetailScreen), findsNothing);
      await expectOccurrenceOnTab(tester);
    });

    testWidgets('entry, with „Routinen“ opened before', (tester) async {
      await open(tester, tab: 'Routinen');
      await tapAndSettle(tester, navItem('Zeitleiste'));
      await openEntry(tester);
      await tapReminder();
      await tester.pumpAndSettle();
      expect(find.byType(EntryScreen), findsNothing);
      await expectOccurrenceOnTab(tester);
    });

    testWidgets('the original on top of an entry', (tester) async {
      await open(tester);
      await openEntry(tester, noteId);
      await tester.ensureVisible(find.text('Originaldatei öffnen'));
      await tapAndSettle(tester, find.text('Originaldatei öffnen'));
      expect(find.byType(OriginalFileScreen), findsOneWidget);
      await tapReminder();
      await tester.pumpAndSettle();
      expect(find.byType(OriginalFileScreen), findsNothing);
      expect(find.byType(EntryScreen), findsNothing);
      await expectOccurrenceOnTab(tester);
    });

    testWidgets('a value in the original', (tester) async {
      await open(tester);
      await openEntry(tester, noteId);
      await tapAndSettle(tester, find.text('135/85 mmHg'));
      expect(find.byType(OriginalLocationScreen), findsOneWidget);
      await tapReminder();
      await tester.pumpAndSettle();
      expect(find.byType(OriginalLocationScreen), findsNothing);
      expect(find.byType(EntryScreen), findsNothing);
      await expectOccurrenceOnTab(tester);
    });

    testWidgets('detail of a routine', (tester) async {
      await open(tester, tab: 'Routinen');
      await openRoutineDetail(tester);
      await tapReminder();
      await tester.pumpAndSettle();
      expect(find.byType(RoutineDetailScreen), findsNothing);
      expect(find.text('Routine „Wasser“ gelöscht.'), findsNothing);
      await expectOccurrenceOnTab(tester);
    });

    testWidgets('the review of several entries: the rest stays open, no '
        'summary', (tester) async {
      await open(tester);
      final before = find.textContaining('Alle prüfen (');
      final count = tester.widget<Text>(before).data;
      await tapAndSettle(tester, find.byKey(const Key('reviewAll')));
      expect(find.byType(ReviewSeriesScreen), findsOneWidget);
      await tapReminder();
      await tester.pumpAndSettle();
      expect(find.byType(ReviewSeriesScreen), findsNothing);
      expect(find.textContaining('übersprungen.'), findsNothing);
      await expectOccurrenceOnTab(tester);
      await tapAndSettle(tester, navItem('Zeitleiste'));
      expect(tester.widget<Text>(before).data, count);
    });

    testWidgets('a new entry: it stays stored', (tester) async {
      final chooser = FakeFileChooser()..pdfs = [testPdf('neu.pdf')];
      await open(
        tester,
        tab: de.navUploadTab,
        // Reads the file at once and opens it with „Speichern“.
        api: LegacyMock(clock: () => mockNow),
        chooser: chooser,
      );
      await uploadPdfs(tester, 1);
      expect(find.byKey(const Key('reviewSave')), findsOneWidget);
      final count = (await mock.listEntries(module: 'health')).length;
      await tapReminder();
      await tester.pumpAndSettle();
      expect(find.byType(EntryScreen), findsNothing);
      await expectOccurrenceOnTab(tester);
      expect(await mock.listEntries(module: 'health'), hasLength(count));
    });

    testWidgets('„Ja“ on the reminder: logged, and the user sees it', (
      tester,
    ) async {
      await open(tester);
      await openEntry(tester);
      await tapReminder(action: reminderActionDone);
      await tester.pumpAndSettle();
      expect(find.byType(EntryScreen), findsNothing);
      expect(find.text('„Blutdruck messen“ erledigt.'), findsOneWidget);
      expectRoutinesTab(tester);
    });

    testWidgets('back from „Routinen“ leads to „Bereiche“', (tester) async {
      await open(tester);
      await openEntry(tester);
      await tapReminder();
      await tester.pumpAndSettle();
      await expectOccurrenceOnTab(tester);
      await tapAndSettle(tester, find.text('Übersicht'));
      expect(find.byType(ModuleShell), findsNothing);
      expect(find.byType(ModulesScreen), findsOneWidget);
    });
  });

  group('nothing closes', () {
    testWidgets('a dialog: the typed value stays, the occurrence is there '
        'after closing', (tester) async {
      await open(tester);
      await openEntry(tester);
      await tapAndSettle(tester, find.byTooltip('Hämoglobin korrigieren'));
      final value = find.widgetWithText(TextField, 'Wert');
      await tester.enterText(value, '99,9');
      await tapReminder();
      await tester.pumpAndSettle();
      expect(find.byType(OccurrenceSheet), findsNothing);
      expect(tester.widget<TextField>(value).controller!.text, '99,9');

      await tapAndSettle(tester, find.text('Abbrechen'));
      expect(find.byType(EntryScreen), findsOneWidget);
      await tapBack(tester);
      await expectOccurrenceOnTab(tester);
    });

    testWidgets('a sheet', (tester) async {
      await open(tester);
      await openEntry(tester);
      await tapAndSettle(tester, find.byTooltip(de.correctionDocumentDate));
      expect(find.byType(BottomSheet), findsOneWidget);
      await tapReminder();
      await tester.pumpAndSettle();
      expect(find.byType(BottomSheet), findsOneWidget);
      expect(find.byType(OccurrenceSheet), findsNothing);

      await tester.tapAt(const Offset(20, 20));
      await tester.pumpAndSettle();
      expect(find.byType(EntryScreen), findsOneWidget);
      await tapBack(tester);
      await expectOccurrenceOnTab(tester);
    });

    testWidgets('„Neue Routine“: the typed name stays', (tester) async {
      await open(tester, tab: 'Routinen');
      await tapAndSettle(tester, find.text('Neue Routine').last);
      final name = find.byKey(const ValueKey('routine-name'));
      await tester.enterText(name, 'Dehnen');
      await tapReminder();
      await tester.pumpAndSettle();
      // As before: the sheet lies on top of the form.
      expect(find.byType(OccurrenceSheet), findsOneWidget);
      await tapAndSettle(tester, find.text('Nein, ausgelassen'));
      expect(find.byType(RoutineFormScreen), findsOneWidget);
      expect(find.text('Dehnen'), findsWidgets);
    });

    testWidgets('„Routine bearbeiten“ and the detail below it', (tester) async {
      await open(tester, tab: 'Routinen');
      await openRoutineDetail(tester);
      await tapInDetail(tester, 'Bearbeiten');
      final name = find.byKey(const ValueKey('routine-name'));
      await tester.enterText(name, 'Wasser trinken');
      await tapReminder();
      await tester.pumpAndSettle();
      await tapAndSettle(tester, find.text('Nein, ausgelassen'));
      expect(find.byType(RoutineFormScreen), findsOneWidget);
      expect(find.text('Wasser trinken'), findsWidgets);
      await tapBack(tester);
      expect(find.byType(RoutineDetailScreen), findsOneWidget);
    });
  });

  group('a page that is saving stays open and handles the answer', () {
    /// Taps [save], then the reminder while the answer is on its way. The
    /// page of the type [page] is still open then; the answer arrives.
    Future<void> saveWithReminder(
      WidgetTester tester,
      _Held api,
      Finder save,
      Type page,
    ) async {
      api.gate = Completer();
      await tester.tap(save);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tapReminder();
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(
        find.byType(page, skipOffstage: false),
        findsOneWidget,
        reason: 'the page is still open',
      );
      api.gate!.complete();
      api.gate = null;
      // Long enough for a page to close, too short for a message to go.
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 200));
      }
      expect(tester.takeException(), isNull);
    }

    Finder save() => find.widgetWithText(FilledButton, 'Speichern');

    testWidgets('a correction below the occurrence („Routinen“ was open '
        'before): the message, and „Werte“ is new', (tester) async {
      final api = _HeldMock();
      // So that the corrected value stays in „Werte“.
      await api.reviewEntry(noteId);
      await open(tester, api: api, tab: 'Werte');
      expect(find.textContaining('zuletzt 135/85 mmHg'), findsOneWidget);
      await tapAndSettle(tester, navItem('Routinen'));
      await tapAndSettle(tester, navItem('Zeitleiste'));
      await openEntry(tester, noteId);
      await tapAndSettle(tester, find.byTooltip('Blutdruck korrigieren'));
      await tester.enterText(find.widgetWithText(TextField, 'Wert'), '121/79');

      await saveWithReminder(tester, api, save(), EntryScreen);
      expect(find.byType(OccurrenceSheet), findsOneWidget);
      expect(find.text(de.entryMessageCorrected), findsOneWidget);
      await tapAndSettle(tester, find.text('Nein, ausgelassen'));
      expect(find.byType(EntryScreen), findsOneWidget);
      expect(find.text('121/79 mmHg'), findsOneWidget);

      await tapBack(tester);
      expectRoutinesTab(tester);
      await tapAndSettle(tester, navItem('Werte'));
      expect(find.textContaining('zuletzt 121/79 mmHg'), findsOneWidget);
    });

    testWidgets('a correction: the message, and the row of the timeline is '
        'new', (tester) async {
      final api = _HeldMock();
      await open(tester, api: api);
      await openEntry(tester);
      await tapAndSettle(tester, find.byTooltip(de.correctionIssuer));
      await tester.enterText(find.byType(TextField).last, 'Labor Neu');

      await saveWithReminder(tester, api, save(), EntryScreen);
      expect(find.byType(EntryScreen), findsOneWidget);
      expect(find.text(de.entryMessageCorrected), findsOneWidget);
      expect(find.text('Labor Neu'), findsOneWidget);

      await tapBack(tester);
      await expectOccurrenceOnTab(tester);
      await tapAndSettle(tester, navItem('Zeitleiste'));
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('entry-$labReportId')),
          matching: find.text('Labor Neu'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('„Geprüft“', (tester) async {
      final api = _HeldMock();
      await open(tester, api: api);
      await openEntry(tester, noteId);
      final button = find.byKey(const Key('markReviewed'));
      await saveWithReminder(tester, api, button, EntryScreen);
      expect(find.byType(EntryScreen), findsOneWidget);
      expect(find.text(de.entryMessageReviewed), findsOneWidget);
      expect(button, findsNothing);
      await tapBack(tester);
      await expectOccurrenceOnTab(tester);
    });

    testWidgets('„Erneut versuchen“ on a failed entry', (tester) async {
      final api = _HeldMock();
      final failed = await uploadInBackground(api, 'modelerror.pdf');
      await open(tester, api: api);
      await openEntry(tester, failed.id);
      await saveWithReminder(
        tester,
        api,
        find.widgetWithText(FilledButton, 'Erneut versuchen'),
        EntryScreen,
      );
      expect(find.byType(EntryScreen), findsOneWidget);
      expect(find.text(de.entryMessageRetrying), findsOneWidget);
      await tapBack(tester);
      await expectOccurrenceOnTab(tester);
    });

    // These close their page themselves once the answer is there.
    testWidgets('an entry is deleted: the message, then the occurrence', (
      tester,
    ) async {
      final api = _HeldMock();
      await open(tester, api: api);
      await openEntry(tester);
      await tapAndSettle(tester, find.byTooltip(de.entryDelete));
      await saveWithReminder(
        tester,
        api,
        find.widgetWithText(FilledButton, 'Löschen'),
        EntryScreen,
      );
      expect(find.byType(EntryScreen), findsNothing);
      expect(find.text(de.entryMessageDeleted), findsOneWidget);
      await expectOccurrenceOnTab(tester);
      await tapAndSettle(tester, navItem('Zeitleiste'));
      expect(find.byKey(const ValueKey('entry-$labReportId')), findsNothing);
    });

    for (final (name, button, message, left) in [
      ('„Verwerfen“', 'reviewDiscard', de.entryMessageDiscarded, false),
      ('„Speichern“', 'reviewSave', de.entryMessageSaved, true),
    ]) {
      testWidgets('$name below a new entry: the message, then the '
          'occurrence', (tester) async {
        final api = _HeldMock();
        await open(tester, api: api);
        unawaited(
          tester
              .state<TimelineScreenState>(find.byType(TimelineScreen))
              .openEntry(noteId, review: true),
        );
        await tester.pumpAndSettle();
        await saveWithReminder(
          tester,
          api,
          find.byKey(Key(button)),
          EntryScreen,
        );
        expect(find.byType(EntryScreen), findsNothing);
        expect(find.text(message), findsOneWidget);
        await expectOccurrenceOnTab(tester);
        final entries = await mock.listEntries(module: 'health');
        final note = entries.where((e) => e.id == noteId);
        expect(note, hasLength(left ? 1 : 0));
        expect(note.any((e) => e.needsOpenReview), isFalse);
      });
    }

    testWidgets('„Geprüft“ on the last entry of „Alle prüfen“: the summary, '
        'then the occurrence', (tester) async {
      final api = _HeldMock();
      for (final e in await api.listEntries(module: 'health')) {
        if (e.needsOpenReview && e.id != noteId) await api.reviewEntry(e.id);
      }
      await open(tester, api: api);
      await tapAndSettle(tester, find.byKey(const Key('reviewAll')));
      await tester.pump(const Duration(milliseconds: 500));
      await saveWithReminder(
        tester,
        api,
        find.byKey(const Key('markReviewed')),
        ReviewSeriesScreen,
      );
      expect(find.byType(ReviewSeriesScreen), findsNothing);
      expect(
        find.text(
          const ReviewSeriesResult(reviewed: 1, skipped: 0).message(de),
        ),
        findsOneWidget,
      );
      await expectOccurrenceOnTab(tester);
    });

    testWidgets('a routine is paused: the message, and the list is new', (
      tester,
    ) async {
      final api = _HeldMock();
      await open(tester, api: api, tab: 'Routinen');
      expect(find.textContaining('pausiert'), findsNothing);
      await openRoutineDetail(tester);
      await tapInDetail(tester, 'Pausieren');
      await saveWithReminder(
        tester,
        api,
        find.text(de.routinePauseOpen),
        RoutineDetailScreen,
      );
      expect(find.text(de.routineMessagePaused('Wasser')), findsOneWidget);
      expect(find.byType(OccurrenceSheet), findsOneWidget);
      await tapAndSettle(tester, find.text('Nein, ausgelassen'));
      expect(find.byType(RoutineDetailScreen), findsOneWidget);
      await tapBack(tester);
      expectRoutinesTab(tester);
      // In a card of „Heute“ before, with „Ja“ and „Nein“.
      expect(find.textContaining('pausiert'), findsOneWidget);
    });

    testWidgets('a routine is deleted below the occurrence: the detail '
        'closes, the occurrence stays', (tester) async {
      final api = _HeldMock();
      await open(tester, api: api, tab: 'Routinen');
      await openRoutineDetail(tester);
      await tapInDetail(tester, 'Löschen');
      await saveWithReminder(
        tester,
        api,
        find.widgetWithText(FilledButton, 'Löschen'),
        RoutineDetailScreen,
      );
      expect(
        find.byType(RoutineDetailScreen, skipOffstage: false),
        findsNothing,
      );
      expect(find.text(de.routineMessageDeleted('Wasser')), findsOneWidget);
      expect(find.text('Wasser'), findsNothing);
      await expectOccurrenceOnTab(tester);
    });

    testWidgets('the original on top of an entry that is saving closes, the '
        'entry stays', (tester) async {
      final api = _HeldMock();
      await open(tester, api: api);
      await openEntry(tester, noteId);
      api.gate = Completer();
      await tester.tap(find.byKey(const Key('markReviewed')));
      await tester.pump();
      await tester.ensureVisible(find.text('Originaldatei öffnen'));
      await tester.tap(find.text('Originaldatei öffnen'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(OriginalFileScreen), findsOneWidget);
      await tapReminder();
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(OriginalFileScreen), findsNothing);
      expect(find.byType(EntryScreen), findsOneWidget);
      api.gate!.complete();
      await tester.pumpAndSettle();
      expect(find.text(de.entryMessageReviewed), findsOneWidget);
    });

    for (final (name, error) in [
      ('saved', null),
      (
        'not saved',
        const ApiException(code: ErrorCode.networkError, message: 'offline'),
      ),
    ]) {
      testWidgets('after the answer ($name) the next tap closes the entry', (
        tester,
      ) async {
        final api = _HeldMock();
        await open(tester, api: api);
        await openEntry(tester, noteId);
        api.error = error;
        await saveWithReminder(
          tester,
          api,
          find.byKey(const Key('markReviewed')),
          EntryScreen,
        );
        expect(find.byType(EntryScreen), findsOneWidget);
        await tapReminder();
        await tester.pumpAndSettle();
        expect(find.byType(EntryScreen), findsNothing);
        await expectOccurrenceOnTab(tester);
      });

      testWidgets('after the answer ($name) the next tap closes the detail of '
          'a routine', (tester) async {
        final api = _HeldMock();
        await open(tester, api: api, tab: 'Routinen');
        await openRoutineDetail(tester);
        await tapInDetail(tester, 'Pausieren');
        api.error = error;
        await saveWithReminder(
          tester,
          api,
          find.text(de.routinePauseOpen),
          RoutineDetailScreen,
        );
        await tapAndSettle(tester, find.text('Nein, ausgelassen'));
        expect(find.byType(RoutineDetailScreen), findsOneWidget);
        await tapReminder();
        await tester.pumpAndSettle();
        expect(find.byType(RoutineDetailScreen), findsNothing);
        expect(find.byType(OccurrenceSheet), findsOneWidget);
      });
    }
  });

  // „Zurück“ is possible while a page saves. The page is then on its way out
  // when its answer arrives, and must not close the module below it.
  group('an answer that arrives while the page closes', () {
    /// Taps [save] and „Zurück“, lets the answer arrive in the middle of the
    /// transition and checks the end.
    Future<void> answerWhileClosing(
      WidgetTester tester,
      _Held api,
      Finder save,
      Type page,
    ) async {
      api.gate = Completer();
      await tester.tap(save);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.tap(find.byTooltip('Zurück'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.byType(page), findsOneWidget, reason: 'still closing');
      api.gate!.complete();
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byType(page), findsNothing);
      expect(find.byType(ModuleShell), findsOneWidget);
    }

    testWidgets('an entry is deleted', (tester) async {
      final api = _HeldMock();
      await open(tester, api: api);
      await openEntry(tester);
      await tapAndSettle(tester, find.byTooltip(de.entryDelete));
      await answerWhileClosing(
        tester,
        api,
        find.widgetWithText(FilledButton, 'Löschen'),
        EntryScreen,
      );
      final left = await mock.listEntries(module: 'health');
      expect(left.map((e) => e.id), isNot(contains(labReportId)));
    });

    testWidgets('a new entry is discarded', (tester) async {
      final api = _HeldLegacyMock();
      final chooser = FakeFileChooser()..pdfs = [testPdf('neu.pdf')];
      await open(tester, tab: de.navUploadTab, api: api, chooser: chooser);
      await uploadPdfs(tester, 1);
      final count = (await mock.listEntries(module: 'health')).length;
      await answerWhileClosing(
        tester,
        api,
        find.byKey(const Key('reviewDiscard')),
        EntryScreen,
      );
      expect(await mock.listEntries(module: 'health'), hasLength(count - 1));
    });

    testWidgets('the last entry of the review is checked', (tester) async {
      final api = _HeldMock();
      for (final e in await api.listEntries(module: 'health')) {
        if (e.needsOpenReview && e.id != noteId) await api.reviewEntry(e.id);
      }
      await open(tester, api: api);
      await tapAndSettle(tester, find.byKey(const Key('reviewAll')));
      await tester.pump(const Duration(milliseconds: 500));
      await answerWhileClosing(
        tester,
        api,
        find.byKey(const Key('markReviewed')),
        ReviewSeriesScreen,
      );
    });

    testWidgets('a routine is deleted', (tester) async {
      final api = _HeldMock();
      await open(tester, api: api, tab: 'Routinen');
      await openRoutineDetail(tester);
      await tapInDetail(tester, 'Löschen');
      await answerWhileClosing(
        tester,
        api,
        find.widgetWithText(FilledButton, 'Löschen'),
        RoutineDetailScreen,
      );
    });
  });

  // The page of the module has been closed, but is still there for the
  // animation: nothing below it may close.
  group('a tap while the module closes: „Bereiche“ stays', () {
    final ways = <String, Future<void> Function(WidgetTester)>{
      '„Übersicht“': (tester) => tester.tap(find.text('Übersicht')),
      'Back': (tester) => tester.binding.handlePopRoute(),
    };

    /// „Bereiche“ is there and the module opens again; the occurrence came
    /// either at once or comes on „Routinen“.
    Future<void> expectModules(WidgetTester tester) async {
      expect(tester.takeException(), isNull);
      expect(find.byType(ModuleShell, skipOffstage: false), findsNothing);
      expect(find.byType(ModulesScreen), findsOneWidget);
      final shown = find.byType(OccurrenceSheet).evaluate().isNotEmpty;
      if (shown) await tapAndSettle(tester, find.text('Nein, ausgelassen'));
      expect(find.byType(ModulesScreen), findsOneWidget);

      await openHealth(tester);
      expect(find.byType(ModuleShell), findsOneWidget);
      expect(find.byKey(const ValueKey('entry-$noteId')), findsOneWidget);
      expect(find.byType(OccurrenceSheet), findsNothing);
      await tapAndSettle(tester, navItem('Routinen'));
      if (shown) {
        expectRoutinesTab(tester);
      } else {
        await expectOccurrenceOnTab(tester);
      }
      await tapAndSettle(tester, find.text('Übersicht'));
      expect(find.byType(ModulesScreen), findsOneWidget);
    }

    for (final MapEntry(key: way, value: close) in ways.entries) {
      for (final tab in [null, 'Routinen']) {
        for (final ms in [0, 100, 400]) {
          testWidgets('$ms ms after $way, on ${tab ?? 'Zeitleiste'}', (
            tester,
          ) async {
            await open(tester, tab: tab);
            await close(tester);
            await tester.pump();
            await tester.pump(Duration(milliseconds: ms));
            expect(find.byType(ModuleShell), findsOneWidget, reason: 'closing');
            await tapReminder();
            await tester.pumpAndSettle();
            await expectModules(tester);
          });
        }
      }

      testWidgets('$way, then the app goes to the background; the tap brings '
          'it back', (tester) async {
        await open(tester);
        await close(tester);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        for (final state in [
          AppLifecycleState.inactive,
          AppLifecycleState.hidden,
          AppLifecycleState.paused,
        ]) {
          tester.binding.handleAppLifecycleStateChanged(state);
        }
        await tester.binding.delayed(const Duration(hours: 1));
        // Android delivers the tap before the app is resumed.
        await tapReminder();
        for (final state in [
          AppLifecycleState.hidden,
          AppLifecycleState.inactive,
          AppLifecycleState.resumed,
        ]) {
          tester.binding.handleAppLifecycleStateChanged(state);
        }
        await tester.pumpAndSettle();
        await expectModules(tester);
      });
    }
  });

  testWidgets('the form is saved while the occurrence lies on top of it: the '
      'form closes, the occurrence stays', (tester) async {
    final api = _HeldMock()..gate = Completer();
    await open(tester, api: api, tab: 'Routinen');
    await openRoutineDetail(tester);
    await tapInDetail(tester, 'Bearbeiten');
    await tester.enterText(
      find.byKey(const ValueKey('routine-name')),
      'Wasser trinken',
    );
    await tester.ensureVisible(find.text('Speichern'));
    await tester.tap(find.text('Speichern'));
    await tester.pump();
    await tapReminder();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byType(OccurrenceSheet), findsOneWidget);
    api.gate!.complete();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byType(OccurrenceSheet), findsOneWidget);
    expect(find.byType(RoutineFormScreen, skipOffstage: false), findsNothing);
    await tapAndSettle(tester, find.text('Nein, ausgelassen'));
    expect(find.byType(RoutineDetailScreen), findsOneWidget);
    expect(find.text('Wasser trinken'), findsWidgets);
  });

  group('a reminder of another module', () {
    ModuleCatalog withSport({required bool active}) {
      final health = ModuleCatalog.defaults().byId('health')!;
      return ModuleCatalog([
        health,
        ModuleDefinition(
          id: 'sport',
          label: (_) => 'Sport',
          description: (_) => '',
          icon: Icons.directions_run,
          color: Colors.blue,
          active: active,
          types: health.types,
        ),
      ]);
    }

    testWidgets('it opens on „Routinen“ instead of the module with its pages', (
      tester,
    ) async {
      await open(tester, catalog: withSport(active: true));
      await openEntry(tester);
      await tapReminder(module: 'sport');
      await tester.pumpAndSettle();
      expect(find.byType(EntryScreen), findsNothing);
      expectRoutinesTab(tester);
      final shell = tester.widget<ModuleShell>(find.byType(ModuleShell));
      expect(shell.module.id, 'sport');
      await tapAndSettle(tester, find.text('Übersicht'));
      expect(find.byType(ModulesScreen), findsOneWidget);
    });

    testWidgets('not active: nothing happens', (tester) async {
      await open(tester, catalog: withSport(active: false));
      await openEntry(tester);
      await tapReminder(module: 'sport');
      await tester.pumpAndSettle();
      expect(find.byType(EntryScreen), findsOneWidget);
    });
  });
}

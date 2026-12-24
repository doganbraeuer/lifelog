// „Zurück“ while an entry or a routine is being changed: the answer arrives
// when the page is closing or gone. The change is stored, so the page below
// says so and shows it: timeline, „Werte“ and „Routinen“ load again. After
// the module was closed or after a logout nothing appears and nothing loads.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifelog/api/api_client.dart';
import 'package:lifelog/model/routine.dart';
import 'package:lifelog/screens/entry_screen.dart';
import 'package:lifelog/screens/module_shell.dart';
import 'package:lifelog/screens/modules_screen.dart';
import 'package:lifelog/screens/review_series_screen.dart';
import 'package:lifelog/screens/routine_detail_screen.dart';
import 'package:lifelog/screens/timeline_screen.dart';

import '../helpers.dart';
import 'background_timeline_test.dart' show settleInSeries;
import 'entry_screen_test.dart' show tapAndSettle, uploadInBackground;
import 'late_answer_test.dart';
import 'question_screen_test.dart' show askQuestion;
import 'routine_detail_test.dart' show tapVisible;
import 'routines_screen_test.dart' show idOf, inCard, navItem;
import 'transitions_test.dart' show recordHaptics;

/// Something the user does on a page that is closed before the answer.
class Change {
  const Change(
    this.name, {
    required this.start,
    required this.message,
    required this.check,
    this.prepare,
    this.errorMessage = 'offline',
  });

  final String name;

  /// Before the app starts.
  final Future<void> Function(LateMock api)? prepare;

  /// Everything before the tap that saves; returns the button for that.
  final Future<Finder> Function(WidgetTester tester) start;

  /// What the page says after a success; `null`: nothing.
  final String? message;

  /// What it says when there is no connection.
  final String errorMessage;

  /// The lists show the change ([changed]) or the state before it.
  final Future<void> Function(WidgetTester tester, {required bool changed})
  check;
}

/// Closes the pages on top of the module and opens the tab [label].
Future<void> goToTab(WidgetTester tester, String label) async {
  while (find.byTooltip('Zurück').evaluate().isNotEmpty) {
    await tapBack(tester);
  }
  await tapAndSettle(tester, navItem(label));
}

final row = find.byKey(const ValueKey('entry-$noteId'));

/// Only the note waits for a review.
Future<void> onlyNoteToReview(LateMock api) async {
  for (final e in await api.listEntries(module: 'health')) {
    if (e.needsOpenReview && e.id != noteId) await api.reviewEntry(e.id);
  }
}

Future<void> checkSeries(WidgetTester tester, {required bool changed}) async {
  await goToTab(tester, 'Werte');
  expect(
    find.textContaining('zuletzt ${changed ? '121/79' : '135/85'} mmHg'),
    findsOneWidget,
  );
}

Future<void> checkReviewed(WidgetTester tester, {required bool changed}) async {
  await goToTab(tester, 'Zeitleiste');
  expect(find.text('Alle prüfen (1)'), changed ? findsNothing : findsOneWidget);
}

Future<void> checkGone(WidgetTester tester, {required bool changed}) async {
  await goToTab(tester, 'Zeitleiste');
  expect(row, changed ? findsNothing : findsOneWidget);
  // One value is no series any more.
  await goToTab(tester, 'Werte');
  expect(
    find.text('Blutdruck (mmHg)'),
    changed ? findsNothing : findsOneWidget,
  );
}

final correctValue = Change(
  'a value is corrected',
  start: (tester) async {
    await tapAndSettle(tester, find.byTooltip('Blutdruck korrigieren'));
    await tester.enterText(find.widgetWithText(TextField, 'Wert'), '121/79');
    return find.widgetWithText(FilledButton, 'Speichern');
  },
  // A checked entry keeps its values in „Werte“ after a correction.
  prepare: (api) async => api.reviewEntry(noteId),
  message: de.entryMessageCorrected,
  check: checkSeries,
);

final correctIssuer = Change(
  'the source is corrected',
  start: (tester) async {
    await tapAndSettle(tester, find.byTooltip(de.correctionIssuer));
    await tester.enterText(find.byType(TextField).last, 'Zu Hause');
    return find.widgetWithText(FilledButton, 'Speichern');
  },
  message: de.entryMessageCorrected,
  check: (tester, {required changed}) async {
    await goToTab(tester, 'Zeitleiste');
    expect(
      find.descendant(
        of: row,
        matching: find.text(changed ? 'Zu Hause' : 'Blutdruckmessung zu Hause'),
      ),
      findsOneWidget,
    );
  },
);

final review = Change(
  '„Geprüft“',
  prepare: onlyNoteToReview,
  start: (tester) async => find.byKey(const Key('markReviewed')),
  message: de.entryMessageReviewed,
  check: checkReviewed,
);

final delete = Change(
  'the entry is deleted',
  start: (tester) async {
    await tapAndSettle(tester, find.byTooltip(de.entryDelete));
    return find.widgetWithText(FilledButton, 'Löschen');
  },
  message: de.entryMessageDeleted,
  check: checkGone,
);

final discard = Change(
  '„Verwerfen“',
  start: (tester) async => find.byKey(const Key('reviewDiscard')),
  message: de.entryMessageDiscarded,
  check: checkGone,
);

final keep = Change(
  '„Speichern“',
  prepare: onlyNoteToReview,
  start: (tester) async => find.byKey(const Key('reviewSave')),
  message: de.entryMessageSaved,
  errorMessage: de.entryMessageSavedNotReviewed('offline'),
  check: checkReviewed,
);

final retry = Change(
  '„Erneut versuchen“',
  prepare: (api) => uploadInBackground(api, 'modelerror.pdf'),
  start: (tester) async =>
      find.widgetWithText(FilledButton, 'Erneut versuchen'),
  message: de.entryMessageRetrying,
  check: (tester, {required changed}) async {
    await goToTab(tester, 'Zeitleiste');
    // The mock fails it again at once, so only the list tells.
    expect(find.byType(TimelineScreen), findsOneWidget);
  },
);

/// Where an entry can be opened, with the changes that are possible there.
final places =
    <
      String,
      ({
        Future<void> Function(WidgetTester, LateMock) open,
        Type page,
        List<Change> changes,
      })
    >{
      'the timeline': (
        open: (tester, _) => tapAndSettle(tester, row),
        page: EntryScreen,
        changes: [correctValue, correctIssuer, review, delete],
      ),
      '„Alle prüfen“': (
        open: (tester, _) async {
          await tapAndSettle(tester, find.byKey(const Key('reviewAll')));
          await settleInSeries(tester);
          while (find.byTooltip('Gewicht korrigieren').evaluate().isEmpty) {
            await tapAndSettle(tester, find.byKey(const Key('seriesSkip')));
            await settleInSeries(tester);
          }
        },
        page: ReviewSeriesScreen,
        changes: [correctIssuer, review],
      ),
      'a source of an answer': (
        open: (tester, _) async {
          await tapAndSettle(tester, navItem('Fragen'));
          await askQuestion(tester, 'Gewicht');
          await tapAndSettle(
            tester,
            find.byWidgetPredicate(
              (w) =>
                  w is Semantics &&
                  w.properties.hintOverrides?.onTapHint ==
                      de.questionOpenEntry &&
                  w.properties.label!.contains('Blutdruckmessung'),
            ),
          );
        },
        page: EntryScreen,
        changes: [correctValue, correctIssuer, review, delete],
      ),
      '„Werte“': (
        open: (tester, _) async {
          await tapAndSettle(tester, navItem('Werte'));
          await tapAndSettle(tester, find.text('Blutdruck (mmHg)'));
          await tapAndSettle(tester, find.text('135/85 mmHg'));
        },
        page: EntryScreen,
        changes: [correctValue, correctIssuer, review, delete],
      ),
      'an upload': (
        open: (tester, _) async {
          unawaited(
            tester
                .state<TimelineScreenState>(find.byType(TimelineScreen))
                .openEntry(noteId, review: true),
          );
          await tester.pumpAndSettle();
        },
        page: EntryScreen,
        changes: [discard, keep],
      ),
      'the timeline, not read': (
        open: (tester, api) async {
          final entries = await api.listEntries(
            module: 'health',
            status: ListStatus.all,
          );
          final failed = entries.firstWhere((e) => e.isFailed);
          await tapAndSettle(
            tester,
            find.byKey(ValueKey('entry-${failed.id}')),
          );
        },
        page: EntryScreen,
        changes: [retry],
      ),
    };

Future<void> openRoutineDetail(WidgetTester tester, String name) async {
  await tapAndSettle(tester, navItem('Routinen'));
  await tapAndSettle(tester, find.text(name));
}

/// The changes in the detail of a routine, with its name.
final routineChanges = <(String, Change)>[
  (
    'Blutdruck messen',
    Change(
      'it is paused',
      start: (tester) async {
        await tapVisible(tester, find.text('Pausieren'));
        return find.text(de.routinePauseOpen);
      },
      message: de.routineMessagePaused('Blutdruck messen'),
      check: (tester, {required changed}) async => expect(
        inCard('Blutdruck messen', find.textContaining('pausiert')),
        changed ? findsOneWidget : findsNothing,
      ),
    ),
  ),
  (
    'Blutdruck messen',
    Change(
      'it is resumed',
      prepare: (api) async =>
          api.pauseRoutine(await idOf(api, 'Blutdruck messen')),
      start: (tester) async {
        await tester.ensureVisible(find.text('Fortsetzen'));
        return find.text('Fortsetzen');
      },
      message: de.routineMessageResumed('Blutdruck messen'),
      check: (tester, {required changed}) async => expect(
        inCard('Blutdruck messen', find.textContaining('pausiert')),
        changed ? findsNothing : findsOneWidget,
      ),
    ),
  ),
  (
    'Wasser',
    Change(
      'it is deleted',
      start: (tester) async {
        await tapVisible(
          tester,
          find.widgetWithText(OutlinedButton, 'Löschen'),
        );
        return find.widgetWithText(FilledButton, 'Löschen');
      },
      message: de.routineMessageDeleted('Wasser'),
      check: (tester, {required changed}) async =>
          expect(find.text('Wasser'), changed ? findsNothing : findsOneWidget),
    ),
  ),
  (
    'Wasser',
    Change(
      'an extra amount',
      start: (tester) async {
        await tapVisible(tester, find.text('Zusätzlich eintragen'));
        return find.descendant(
          of: find.byType(AlertDialog),
          matching: find.widgetWithText(FilledButton, 'Eintragen'),
        );
      },
      message: de.routineMessageExtra('250 ml'),
      check: (tester, {required changed}) async => expect(
        inCard('Wasser', find.text('heute ${changed ? 250 : 0} von 3.250 ml')),
        findsOneWidget,
      ),
    ),
  ),
  (
    'Wasser',
    Change(
      'a log is deleted',
      prepare: (api) async => api.addRoutineLog(
        await idOf(api, 'Wasser'),
        const NewRoutineLog(
          status: LogStatus.done,
          source: LogSource.manual,
          amount: 250,
        ),
      ),
      start: (tester) async {
        await tapVisible(tester, find.byTooltip(de.routineHistoryDelete));
        return find.widgetWithText(FilledButton, 'Löschen');
      },
      message: null,
      check: (tester, {required changed}) async => expect(
        inCard('Wasser', find.text('heute ${changed ? 0 : 250} von 3.250 ml')),
        findsOneWidget,
      ),
    ),
  ),
  (
    'Vitamin D',
    Change(
      'an occurrence is taken back',
      start: (tester) async {
        await tapVisible(tester, find.text('Zurücknehmen'));
        return find.widgetWithText(FilledButton, 'Zurücknehmen');
      },
      message: null,
      check: (tester, {required changed}) async => expect(
        inCard('Vitamin D', find.text('Ja')),
        changed ? findsOneWidget : findsNothing,
      ),
    ),
  ),
];

void main() {
  late LateMock api;
  late FakeReminders reminders;
  late List<String> haptics;

  Future<void> open(WidgetTester tester, Change change) async {
    api = LateMock();
    await change.prepare?.call(api);
    haptics = recordHaptics(tester);
    useLargeScreen(tester);
    reminders = FakeReminders();
    await tester.pumpWidget(testApp(api, reminders: reminders));
    await tester.pumpAndSettle();
    await openHealth(tester);
    // Every list has been shown once, so none of them is new by itself.
    for (final tab in ['Routinen', 'Werte', 'Zeitleiste']) {
      await tapAndSettle(tester, navItem(tab));
    }
  }

  void beforeAnswer() {
    api.loaded.clear();
    reminders.plans.clear();
    haptics.clear();
  }

  Future<void> back(WidgetTester tester) =>
      tester.tap(find.byTooltip('Zurück'));

  /// One message, or none for `null`.
  void expectMessage(String? message) {
    expect(find.byType(SnackBar), message == null ? findsNothing : findsOne);
    if (message != null) expect(find.text(message), findsOneWidget);
  }

  /// Back to „Bereiche“ from any page of the module.
  Future<void> leaveModule(WidgetTester tester) async {
    while (find.byTooltip('Zurück').evaluate().isNotEmpty) {
      await tapBack(tester);
    }
    await tester.tap(find.text('Übersicht').first);
  }

  Future<void> logOut(WidgetTester tester) async {
    await leaveModule(tester);
    await tester.pumpAndSettle();
    await tapAndSettle(tester, find.byKey(const ValueKey('settings-button')));
    await tapAndSettle(tester, find.text('Abmelden'));
    await tapAndSettle(tester, find.widgetWithText(FilledButton, 'Abmelden'));
    expect(usernameField(), findsOneWidget);
  }

  /// The cases for one [change] on the page that [openIt] opens. [list] is
  /// what loads again.
  void cases(
    Change change, {
    required Future<void> Function(WidgetTester tester) openIt,
    required Type page,
    required String list,
  }) {
    for (final ms in delays) {
      testWidgets('${change.name}, $ms ms after „Zurück“', (tester) async {
        await open(tester, change);
        await openIt(tester);
        expect(find.byType(page), findsOneWidget);
        final save = await change.start(tester);
        await answerAfterClosing(
          tester,
          api,
          save,
          close: () => back(tester),
          ms: ms,
          before: beforeAnswer,
        );
        expect(find.byType(page), findsNothing);
        // Below the detail of a series, or on the tab.
        expect(find.byType(ModuleShell, skipOffstage: false), findsOneWidget);
        expectMessage(change.message);
        expect(api.loaded, contains(list));
        expect(haptics, isEmpty);
        await change.check(tester, changed: true);
      });
    }

    for (final ms in [100, 1000]) {
      testWidgets('${change.name}, an error $ms ms after „Zurück“', (
        tester,
      ) async {
        await open(tester, change);
        await openIt(tester);
        final save = await change.start(tester);
        api.error = offline;
        await answerAfterClosing(
          tester,
          api,
          save,
          close: () => back(tester),
          ms: ms,
          before: beforeAnswer,
        );
        expect(find.byType(page), findsNothing);
        expectMessage(change.errorMessage);
        expect(haptics, isEmpty);
        await change.check(tester, changed: false);
      });
    }

    for (final error in [null, offline]) {
      final what = error == null ? change.name : '${change.name}, an error';

      for (final ms in [100, 1000]) {
        testWidgets('$what $ms ms after the module was closed: nothing', (
          tester,
        ) async {
          await open(tester, change);
          await openIt(tester);
          final save = await change.start(tester);
          api.error = error;
          await answerAfterClosing(
            tester,
            api,
            save,
            close: () => leaveModule(tester),
            ms: ms,
            before: beforeAnswer,
          );
          expect(find.byType(ModulesScreen), findsOneWidget);
          expectMessage(null);
          // The reminders are planned again after a change of a routine, also
          // without the module; that loads the routines once.
          final planned = page == RoutineDetailScreen && error == null;
          expect(reminders.plans, hasLength(planned ? 1 : 0));
          expect(api.loaded, [if (planned) 'routines']);
          expect(haptics, isEmpty);
        });
      }

      testWidgets('$what after a logout: nothing', (tester) async {
        await open(tester, change);
        await openIt(tester);
        final save = await change.start(tester);
        api.error = error;
        await answerAfterClosing(
          tester,
          api,
          save,
          close: () => logOut(tester),
          ms: 0,
          before: () {
            // The server had accepted the request before the logout.
            api.useToken(api.signInForTest('admin'));
            beforeAnswer();
          },
        );
        expect(usernameField(), findsOneWidget);
        expectMessage(null);
        expect(reminders.plans, isEmpty);
        expect(api.loaded, isEmpty);
        expect(haptics, isEmpty);
      });
    }
  }

  for (final MapEntry(key: place, value: way) in places.entries) {
    group('an entry from $place:', () {
      for (final change in way.changes) {
        cases(
          change,
          openIt: (tester) => way.open(tester, api),
          page: way.page,
          list: 'entries',
        );
      }
    });
  }

  group('the detail of a routine:', () {
    for (final (name, change) in routineChanges) {
      cases(
        change,
        openIt: (tester) => openRoutineDetail(tester, name),
        page: RoutineDetailScreen,
        list: 'routines',
      );
    }

    for (final ms in delays) {
      testWidgets('the answer to an occurrence, $ms ms after sheet and detail '
          'were closed', (tester) async {
        await open(tester, routineChanges.first.$2);
        await openRoutineDetail(tester, 'Blutdruck messen');
        await tapVisible(tester, find.text('Eintragen').first);
        await answerAfterClosing(
          tester,
          api,
          find.text('Nein, ausgelassen'),
          close: () async {
            await tester.tapAt(const Offset(20, 20));
            await tester.pumpAndSettle();
            await back(tester);
          },
          ms: ms,
          before: beforeAnswer,
        );
        expect(find.byType(RoutineDetailScreen), findsNothing);
        expect(
          inCard('Blutdruck messen', find.textContaining('Termin um 20:00')),
          findsOneWidget,
        );
      });
    }
  });
}

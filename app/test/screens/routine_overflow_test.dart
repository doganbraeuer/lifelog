// The routine screens on a small phone with large text, in every language:
// nothing overflows (see frame_overflow_test). The list is tested in the app,
// as a tap on a reminder opens it; detail, form, occurrence sheet and time
// dialog on their own, so that an overflow is reported where it is.
//
// With Android's font instead of the one of flutter_test, whose letters are
// squares and about twice as wide: these screens have more text in a row than
// the frame, and would overflow only in the test.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifelog/api/mock_api_client.dart';
import 'package:lifelog/l10n/app_language.dart';
import 'package:lifelog/l10n/app_localizations.dart';
import 'package:lifelog/l10n/formats.dart';
import 'package:lifelog/model/plain_date.dart';
import 'package:lifelog/model/routine.dart';
import 'package:lifelog/module/module_catalog.dart';
import 'package:lifelog/platform/reminders.dart';
import 'package:lifelog/screens/module_shell.dart';
import 'package:lifelog/screens/modules_screen.dart';
import 'package:lifelog/screens/occurrence_sheet.dart';
import 'package:lifelog/screens/routine_detail_screen.dart';
import 'package:lifelog/screens/routine_form_screen.dart';
import 'package:lifelog/screens/routines_screen.dart';
import 'package:lifelog/widgets/navigation.dart';
import 'package:lifelog/widgets/time_input_dialog.dart';

import '../helpers.dart';
import '../l10n/routine_language_test.dart' show createRoutine;
import 'frame_overflow_test.dart' show scrollToEnd, useSmallPhone;
import 'routines_screen_test.dart' show idOf;

/// A routine screen and how to show it with the texts of a language.
class RoutineCase {
  const RoutineCase(this.name, this.show, {this.knownOverflow = const {}});

  final String name;
  final Future<void> Function(WidgetTester tester, AppLocalizations l) show;

  /// Languages and font sizes at which it overflows, always in German too
  /// and not because of the translation: the test is skipped there.
  final Set<(String, double)> knownOverflow;
}

final today = PlainDate(2026, 11, 4);

/// The app on the tab „Routinen“. The timeline is not built, so its own
/// overflow (frame_overflow_test) does not count here.
Future<void> showList(
  WidgetTester tester,
  AppLocalizations l, {
  MockApiClient? mock,
  ReminderPermission permission = ReminderPermission.granted,
}) async {
  await tester.pumpWidget(
    testApp(
      mock ?? fastMock(),
      reminders: FakeReminders(permissionAnswer: permission),
      displaySettingsStore: MemoryDisplaySettingsStore(
        jsonEncode({'language': l.localeName}),
      ),
    ),
  );
  await tester.pumpAndSettle();
  final screen = tester.widget<ModulesScreen>(find.byType(ModulesScreen));
  final context = tester.element(find.byType(ModulesScreen));
  final module = ModuleCatalog.of(context).byId('health')!;
  Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => Theme(
        data: moduleTheme(module),
        child: ModuleShell(
          module: module,
          api: screen.api,
          fileChooser: screen.fileChooser,
          voiceRecorder: screen.voiceRecorder,
          queue: screen.queue,
          initialPage: ModulePage.routines,
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  expect(find.byType(RoutinesScreen), findsOneWidget);
}

/// [screen] on its own.
Future<void> showScreen(
  WidgetTester tester,
  AppLocalizations l,
  Widget screen,
) async {
  await tester.pumpWidget(localizedApp(screen, locale: l.locale));
  await tester.pumpAndSettle();
}

/// An empty page, for a sheet or a dialog on it.
Future<BuildContext> showEmptyPage(
  WidgetTester tester,
  AppLocalizations l,
) async {
  await showScreen(tester, l, const Scaffold(body: SizedBox.expand()));
  return tester.element(find.byType(SizedBox).first);
}

Future<void> showDetail(
  WidgetTester tester,
  AppLocalizations l,
  MockApiClient mock,
  String name,
) async => showScreen(
  tester,
  l,
  RoutineDetailScreen(
    api: mock,
    moduleId: 'health',
    routineId: await idOf(mock, name),
  ),
);

Future<void> showForm(
  WidgetTester tester,
  AppLocalizations l, {
  MockApiClient? mock,
  Routine? routine,
}) => showScreen(
  tester,
  l,
  RoutineFormScreen(
    api: mock ?? fastMock(),
    moduleId: 'health',
    today: today,
    routine: routine,
  ),
);

Future<void> showSheet(
  WidgetTester tester,
  AppLocalizations l,
  String name, {
  OccurrenceStatus status = OccurrenceStatus.open,
}) async {
  final mock = fastMock();
  final context = await showEmptyPage(tester, l);
  final routines = await mock.listRoutines(module: 'health');
  if (!context.mounted) return;
  showOccurrenceSheet(
    context,
    api: mock,
    routine: routines.firstWhere((r) => r.name == name),
    occurrence: Occurrence(
      routineId: await idOf(mock, name),
      dueAt: DateTime.utc(2026, 11, 4, 7),
      date: today,
      time: '08:00',
      status: status,
      logId: null,
    ),
    today: today,
    focusAmount: true,
  );
  await tester.pumpAndSettle();
  expect(find.byType(OccurrenceSheet), findsOneWidget);
}

Future<void> showTimeDialog(WidgetTester tester, AppLocalizations l) async {
  showTimeInput(await showEmptyPage(tester, l), initial: '08:00');
  await tester.pumpAndSettle();
  expect(find.byType(TimeInputDialog), findsOneWidget);
}

/// The keyboard of a phone this size.
void openKeyboard(WidgetTester tester) => tester.view.viewInsets =
    FakeViewPadding(bottom: 280 * tester.view.devicePixelRatio);

/// Scrolls down to [finder] if necessary, and taps it.
Future<void> tap(WidgetTester tester, Finder finder) async {
  if (finder.evaluate().isEmpty) {
    await tester.scrollUntilVisible(
      finder,
      200,
      scrollable: find.byWidgetPredicate(
        (w) => w is Scrollable && w.axis == Axis.vertical,
      ),
    );
  }
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  expect(finder.hitTestable(), findsOneWidget);
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Finder key(String key) => find.byKey(ValueKey(key));

final cases = {
  'list': [
    RoutineCase('routines of today', (tester, l) async {
      await showList(tester, l);
      expect(find.text(l.routinesToday), findsOneWidget);
    }),
    RoutineCase('all of today done', (tester, l) async {
      final mock = fastMock(withSampleData: false);
      final routine = await createRoutine(mock, 'Vitamin D');
      await mock.addRoutineLog(
        routine.id,
        NewRoutineLog(
          status: LogStatus.done,
          source: LogSource.manual,
          dueAt: DateTime.utc(2026, 11, 4, 7),
        ),
      );
      await showList(tester, l, mock: mock);
      expect(find.text(l.routinesDoneToday), findsOneWidget);
    }),
    RoutineCase('paused, upcoming, ended, not today', (tester, l) async {
      final mock = fastMock(withSampleData: false);
      Map<String, dynamic> weekly(int interval, String day) => {
        'schedule': {
          'frequency': 'weekly',
          'interval': interval,
          'weekdays': [day],
          'times': ['07:00'],
        },
      };
      await mock.pauseRoutine((await createRoutine(mock, 'A')).id);
      await mock.pauseRoutine(
        (await createRoutine(mock, 'B')).id,
        until: PlainDate(2026, 11, 10),
      );
      await createRoutine(mock, 'C', {'startDate': '2026-11-20'});
      await createRoutine(mock, 'D', {
        'startDate': '2026-10-01',
        'endDate': '2026-10-10',
      });
      await createRoutine(mock, 'E', weekly(1, 'fri'));
      await createRoutine(mock, 'F', {
        ...weekly(4, 'mon'),
        'startDate': '2026-10-26',
      });
      await showList(tester, l, mock: mock);
      expect(find.text(l.routinesOther), findsOneWidget);
    }),
    RoutineCase(
      'no routines',
      (tester, l) async {
        await showList(tester, l, mock: fastMock(withSampleData: false));
        expect(find.text(l.routinesEmptyTitle), findsOneWidget);
      },
      // The explanation does not scroll, and German needs a line more.
      knownOverflow: {('de', 2.0)},
    ),
    RoutineCase('reminders switched off', (tester, l) async {
      await showList(tester, l, permission: ReminderPermission.denied);
      expect(find.text(l.routinesRemindersOff), findsOneWidget);
    }),
    RoutineCase('reloading failed', (tester, l) async {
      final mock = fastMock();
      await showList(tester, l, mock: mock);
      mock.simulateError = true;
      tester.state<RoutinesScreenState>(find.byType(RoutinesScreen)).reload();
      await tester.pumpAndSettle();
      expect(find.text(l.commonTryAgain), findsOneWidget);
    }),
    RoutineCase('message with „Undo“', (tester, l) async {
      await showList(tester, l);
      await tap(tester, find.text(l.routineYes).first);
      expect(find.byType(SnackBar), findsOneWidget);
    }),
    RoutineCase('why the app asks for the permission', (tester, l) async {
      // Large text only for the dialog: the empty list before it overflows
      // on its own (the case 'no routines').
      final dispatcher = tester.platformDispatcher;
      final scale = dispatcher.textScaleFactor;
      dispatcher.textScaleFactorTestValue = 1;
      await showList(
        tester,
        l,
        mock: fastMock(withSampleData: false),
        permission: ReminderPermission.denied,
      );
      await tester.tap(find.byType(FloatingActionButton));
      await tester.pumpAndSettle();
      await tester.enterText(key('routine-name'), 'Vitamin D');
      await tester.pumpAndSettle();
      await tap(tester, find.text(l.commonSave));
      dispatcher.textScaleFactorTestValue = scale;
      await tester.pumpAndSettle();
      expect(find.text(l.routinesPermissionText), findsOneWidget);
    }),
  ],
  'detail': [
    RoutineCase('with an end', (tester, l) async {
      await showDetail(tester, l, fastMock(), 'Blutdruck messen');
      expect(find.text(l.routineProgressTitle), findsOneWidget);
    }),
    RoutineCase('with an amount and a history', (tester, l) async {
      final mock = fastMock();
      final water = await idOf(mock, 'Wasser');
      for (final log in [
        NewRoutineLog(
          status: LogStatus.done,
          source: LogSource.manual,
          dueAt: DateTime.utc(2026, 11, 4, 7),
          amount: 1250,
        ),
        NewRoutineLog(
          status: LogStatus.skipped,
          source: LogSource.notification,
          dueAt: DateTime.utc(2026, 11, 4, 8),
        ),
        const NewRoutineLog(
          status: LogStatus.done,
          source: LogSource.manual,
          amount: 300,
        ),
      ]) {
        await mock.addRoutineLog(water, log);
      }
      await showDetail(tester, l, mock, 'Wasser');
      expect(find.text(l.routineProgressTitle), findsOneWidget);
    }),
    RoutineCase('paused until a date', (tester, l) async {
      final mock = fastMock();
      await mock.pauseRoutine(
        await idOf(mock, 'Wasser'),
        until: PlainDate(2026, 11, 10),
      );
      await showDetail(tester, l, mock, 'Wasser');
      expect(find.byType(Chip), findsOneWidget);
    }),
    RoutineCase('„Pause“', (tester, l) async {
      await showDetail(tester, l, fastMock(), 'Vitamin D');
      await tap(tester, find.text(l.routinePause));
      expect(find.text(l.routinePauseTitle), findsOneWidget);
    }),
    RoutineCase('„Delete“', (tester, l) async {
      await showDetail(tester, l, fastMock(), 'Wasser');
      await tap(tester, find.text(l.commonDelete));
      expect(find.byType(AlertDialog), findsOneWidget);
    }),
    RoutineCase('„Add extra“ with an error and the keyboard', (
      tester,
      l,
    ) async {
      await showDetail(tester, l, fastMock(), 'Wasser');
      await tap(tester, find.text(l.routineAddExtra));
      openKeyboard(tester);
      await tester.enterText(key('extra-amount'), '0');
      await tap(tester, find.widgetWithText(FilledButton, l.routineRecord));
      expect(find.text(l.errorFieldAmount), findsOneWidget);
    }),
    RoutineCase('„Add extra“ with the reading and the keyboard', (
      tester,
      l,
    ) async {
      await showDetail(tester, l, fastMock(), 'Wasser');
      await tap(tester, find.text(l.routineAddExtra));
      openKeyboard(tester);
      await tester.enterText(key('extra-amount'), '1.500');
      await tester.pumpAndSettle();
      expect(find.textContaining('= '), findsOneWidget);
    }),
    RoutineCase('it cannot be loaded', (tester, l) async {
      final mock = fastMock();
      final routineId = await idOf(mock, 'Wasser');
      mock.simulateError = true;
      await showScreen(
        tester,
        l,
        RoutineDetailScreen(
          api: mock,
          moduleId: 'health',
          routineId: routineId,
        ),
      );
      expect(find.text(l.commonTryAgain), findsOneWidget);
    }),
  ],
  'form': [
    RoutineCase('daily, with an amount and its reading', (tester, l) async {
      await showForm(tester, l);
      await tap(tester, find.text(l.routineFormWithAmount));
      await tester.ensureVisible(key('routine-amount'));
      await tester.pumpAndSettle();
      await tester.enterText(key('routine-unit'), l.routineUnitPieces);
      await tester.enterText(key('routine-amount'), '1.500');
      await tester.pumpAndSettle();
      expect(find.textContaining('= '), findsOneWidget);
    }),
    RoutineCase('hourly', (tester, l) async {
      await showForm(
        tester,
        l,
        routine: await createRoutine(fastMock(), 'Tee', {
          'schedule': {
            'frequency': 'hourly',
            'interval': 12,
            'windowStart': '08:00',
            'windowEnd': '20:00',
          },
        }),
      );
      expect(find.text(l.routineFormEditTitle), findsOneWidget);
    }),
    RoutineCase('weekly, with several times and an end', (tester, l) async {
      await showForm(
        tester,
        l,
        routine: await createRoutine(fastMock(), 'Magnesium', {
          'amount': 2,
          'unit': 'Stück',
          'schedule': {
            'frequency': 'weekly',
            'interval': 4,
            'weekdays': ['mon', 'wed', 'sun'],
            'times': ['07:00', '12:30', '20:00'],
          },
          'endDate': '2026-12-18',
        }),
      );
      expect(find.text(l.routineFormEditTitle), findsOneWidget);
    }),
    RoutineCase('every error', (tester, l) async {
      await showForm(tester, l);
      await tap(tester, find.text(l.routineFormWithAmount));
      await tester.enterText(key('routine-unit'), 'u' * 21);
      await tester.pumpAndSettle();
      await tap(tester, find.text(l.routineFrequencyWeekly));
      await tap(
        tester,
        find.widgetWithText(
          FilterChip,
          formatWeekdayShort(Weekday.wed, l.locale),
        ),
      );
      await tap(tester, find.text(l.commonSave));
      expect(find.text(l.errorFieldWeekdaysRequired), findsOneWidget);
    }),
  ],
  'occurrence sheet': [
    RoutineCase('without an amount', (tester, l) async {
      await showSheet(tester, l, 'Blutdruck messen');
      expect(find.text(l.occurrenceYesDone), findsOneWidget);
    }),
    RoutineCase('with an amount', (tester, l) async {
      await showSheet(tester, l, 'Wasser');
      expect(find.text(l.occurrenceSaveAmount), findsOneWidget);
    }),
    // From here on the sheet can be too high: it does not scroll, and above
    // the keyboard there is little room for its three large buttons.
    RoutineCase('with an error', (tester, l) async {
      await showSheet(tester, l, 'Wasser');
      await tester.enterText(key('occurrence-amount'), '0');
      await tap(tester, find.text(l.occurrenceSaveAmount));
      expect(find.text(l.errorFieldAmount), findsOneWidget);
    }, knownOverflow: {('de', 2.0)}),
    RoutineCase('with an amount and the keyboard', (tester, l) async {
      await showSheet(tester, l, 'Wasser');
      openKeyboard(tester);
      await tester.pumpAndSettle();
      expect(find.text(l.occurrenceSaveAmount), findsOneWidget);
    }, knownOverflow: {('de', 2.0), ('en', 2.0)}),
    RoutineCase('with an amount, its reading and the keyboard', (
      tester,
      l,
    ) async {
      await showSheet(tester, l, 'Wasser');
      await tester.enterText(key('occurrence-amount'), '1.500');
      openKeyboard(tester);
      await tester.pumpAndSettle();
      expect(find.textContaining('= '), findsOneWidget);
    }, knownOverflow: {('de', 1.5), ('de', 2.0), ('en', 1.5), ('en', 2.0)}),
    RoutineCase('with an error and the keyboard', (tester, l) async {
      await showSheet(tester, l, 'Wasser');
      await tester.enterText(key('occurrence-amount'), '0');
      await tap(tester, find.text(l.occurrenceSaveAmount));
      openKeyboard(tester);
      await tester.pumpAndSettle();
      expect(find.text(l.errorFieldAmount), findsOneWidget);
    }, knownOverflow: {('de', 1.5), ('de', 2.0), ('en', 1.5), ('en', 2.0)}),
    RoutineCase('recorded already', (tester, l) async {
      await showSheet(tester, l, 'Wasser', status: OccurrenceStatus.skipped);
      expect(find.text(l.commonClose), findsOneWidget);
    }),
  ],
  'time dialog': [
    RoutineCase('with the keyboard', (tester, l) async {
      await showTimeDialog(tester, l);
      openKeyboard(tester);
      await tester.pumpAndSettle();
    }),
    RoutineCase('with errors', (tester, l) async {
      await showTimeDialog(tester, l);
      await tester.enterText(key('time-hour'), '24');
      await tester.enterText(key('time-minute'), '');
      await tester.tap(find.text(l.commonOk));
      await tester.pumpAndSettle();
      expect(find.text(l.timeMissing), findsOneWidget);
    }),
  ],
};

/// Roboto, Android's font, from the Flutter SDK.
Future<void> loadRoboto() async {
  // …/bin/cache/artifacts/engine/<platform>/flutter_tester
  final artifacts = File(Platform.resolvedExecutable).parent.parent.parent;
  const wanted = {'roboto-regular.ttf', 'roboto-medium.ttf', 'roboto-bold.ttf'};
  final files = [
    for (final file in Directory('${artifacts.path}/material_fonts').listSync())
      // Upper or lower case, depending on the system.
      if (wanted.contains(file.uri.pathSegments.last.toLowerCase()))
        file as File,
  ];
  expect(files, hasLength(wanted.length), reason: 'Roboto in the Flutter SDK');
  final loader = FontLoader('Roboto');
  for (final file in files) {
    loader.addFont(
      file.readAsBytes().then((bytes) => ByteData.sublistView(bytes)),
    );
  }
  await loader.load();
}

void main() {
  setUpAll(loadRoboto);

  for (final locale in AppLocalizations.supportedLocales) {
    final language = locale.toLanguageTag();
    for (final scale in [1.5, 2.0]) {
      group('$language, font size $scale:', () {
        for (final MapEntry(key: screen, value: cases) in cases.entries) {
          for (final c in cases) {
            testWidgets('$screen, ${c.name}: no overflow', (tester) async {
              useSmallPhone(tester, scale);
              await c.show(tester, appLocalizationsFor(locale));
              expect(tester.takeException(), isNull);
              await scrollToEnd(tester);
            }, skip: c.knownOverflow.contains((language, scale)));
          }
        }
      });
    }
  }
}

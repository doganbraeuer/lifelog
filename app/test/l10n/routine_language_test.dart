// The routines in English: the English texts are there and no German is
// left. German stays as before (routines_screen_test, routine_detail_test,
// routine_form_test, reminders_test). The names and units of the routines are what the user
// typed and stay German.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifelog/api/mock_api_client.dart';
import 'package:lifelog/model/plain_date.dart';
import 'package:lifelog/model/routine.dart';
import 'package:lifelog/platform/reminders.dart';
import 'package:lifelog/reminders/reminder_plan.dart';
import 'package:lifelog/screens/occurrence_sheet.dart';
import 'package:lifelog/screens/routine_detail_screen.dart';
import 'package:lifelog/screens/routine_form_screen.dart';
import 'package:lifelog/screens/routines_screen.dart';
import 'package:lifelog/widgets/time_input_dialog.dart';

import '../helpers.dart';
import '../screens/routine_detail_test.dart' show tapVisible;
import '../screens/routines_screen_test.dart' show idOf, inCard, navItem;
import 'frame_language_test.dart' show usePhoneInEnglish;

/// What the mock's sample routines contain: typed by the user, never
/// translated.
const _typed = ['Blutdruck messen', 'Wasser', 'Stück'];

/// German letters and quotation marks, and German words of the routine
/// screens that have none.
final _german = RegExp(
  '[äöüßÄÖÜ„]|'
  r'\b(abbrechen|aktionen|andere|bearbeiten|beginn|bis|bitte|das|der|diese|'
  r'diesen|einheit|einschalten|eintrag|eintragen|ende|entfernen|'
  r'erinnerungen|erledigt|ausgelassen|fehlt|fortsetzen|fortschritt|heute|'
  r'intervall|ist|ja|kein|keine|keinen|menge|mit|morgen|nein|neue|nicht|noch|'
  r'offen|ohne|pausieren|pausiert|rhythmus|routinen|schon|speichern|stunde|'
  r'termin|termine|terminen|tropfen|uhrzeit|uhrzeiten|um|und|verlauf|von|'
  r'weiter|weitere|wird|woche|wochentage|zeitfenster|zeitraum)\b',
  caseSensitive: false,
);

/// Nothing on the screen is German except [content].
void expectNoGerman(WidgetTester tester, {List<String> content = _typed}) {
  final texts = [
    for (final text in tester.widgetList<RichText>(find.byType(RichText)))
      text.text.toPlainText(),
    for (final tip in tester.widgetList<Tooltip>(find.byType(Tooltip)))
      tip.message ?? '',
  ];
  for (final text in texts) {
    var rest = text;
    for (final typed in content) {
      rest = rest.replaceAll(typed, '');
    }
    expect(rest, isNot(contains(_german)), reason: 'still German: "$text"');
  }
}

/// The app with the phone in English, on the tab „Routines“.
Future<void> openRoutinesInEnglish(
  WidgetTester tester,
  MockApiClient mock, {
  FakeReminders? reminders,
}) async {
  usePhoneInEnglish(tester);
  await tester.pumpWidget(testApp(mock, reminders: reminders));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Health'));
  await tester.pumpAndSettle();
  await tester.tap(navItem('Routines'));
  await tester.pumpAndSettle();
}

/// The detail of the routine [name].
Future<void> openDetailInEnglish(
  WidgetTester tester,
  MockApiClient mock,
  String name,
) async {
  await openRoutinesInEnglish(tester, mock);
  await tester.tap(find.text(name));
  await tester.pumpAndSettle();
  expect(find.byType(RoutineDetailScreen), findsOneWidget);
}

/// Types into the routine form and saves, whatever the button says.
Future<void> saveRoutineNamed(WidgetTester tester, String name) async {
  await tester.enterText(find.byKey(const ValueKey('routine-name')), name);
  final save = find
      .descendant(
        of: find.byType(RoutineFormScreen),
        matching: find.byType(FilledButton),
      )
      .last;
  await tester.ensureVisible(save);
  await tester.pumpAndSettle();
  await tester.tap(save);
  await tester.pumpAndSettle();
}

Finder inDialog(Finder finder) =>
    find.descendant(of: find.byType(AlertDialog), matching: finder);

Future<Routine> createRoutine(
  MockApiClient mock,
  String name, [
  Map<String, dynamic> extra = const {},
]) => mock.createRoutineFromJson({
  'name': name,
  'schedule': {
    'frequency': 'daily',
    'interval': 1,
    'times': ['08:00'],
  },
  'startDate': '2026-11-01',
  ...extra,
});

void main() {
  test('expectNoGerman finds German', () {
    for (final text in [
      'Für heute erledigt',
      'Ja',
      'bis 20:00',
      '„Tee“',
      'Mit Menge',
      'Intervall kleiner',
    ]) {
      expect(text, contains(_german), reason: text);
    }
    for (final text in ['Today: 0 of 3,250 ml', 'Yes', 'New routine']) {
      expect(text, isNot(contains(_german)), reason: text);
    }
  });

  group('list', () {
    testWidgets('today: progress, the next occurrence and the buttons', (
      tester,
    ) async {
      await openRoutinesInEnglish(tester, fastMock());

      expect(
        find.descendant(
          of: find.byType(AppBar),
          matching: find.text('Routines'),
        ),
        findsOneWidget,
      );
      expect(find.text('Today'), findsOneWidget);
      expect(
        find.widgetWithText(FloatingActionButton, 'New routine'),
        findsOneWidget,
      );

      const pressure = 'Blutdruck messen';
      expect(inCard(pressure, find.text('Today: 0 of 2')), findsOne);
      expect(
        inCard(pressure, find.text('Due at 08:00 – still to do')),
        findsOne,
      );
      expect(inCard(pressure, find.text('Yes')), findsOne);
      expect(inCard(pressure, find.text('No')), findsOne);

      expect(inCard('Vitamin D', find.text('Today: 2 of 2 Stück')), findsOne);
      expect(inCard('Vitamin D', find.text('Done for today')), findsOne);

      expect(inCard('Wasser', find.text('Today: 0 of 3,250 ml')), findsOne);
      expect(inCard('Wasser', find.text('0 of 13 done')), findsOne);
      expect(inCard('Wasser', find.text('Other amount')), findsOne);
      expectNoGerman(tester);
    });

    testWidgets('an occurrence that is still ahead', (tester) async {
      // Far in the future, so that it is not overdue on the real clock.
      final mock = fastMock(
        withSampleData: false,
        clock: () => DateTime.utc(2090, 11, 4, 5),
      );
      await createRoutine(mock, 'Tea');
      await openRoutinesInEnglish(tester, mock);

      expect(inCard('Tea', find.text('Next: 08:00')), findsOne);
      expectNoGerman(tester);
    });

    testWidgets('„Yes“ with „Undo“, then „No“', (tester) async {
      await openRoutinesInEnglish(tester, fastMock());

      await tester.tap(inCard('Blutdruck messen', find.text('Yes')));
      await tester.pumpAndSettle();
      expect(find.text('“Blutdruck messen” done.'), findsOneWidget);
      expectNoGerman(tester);

      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();
      expect(inCard('Blutdruck messen', find.text('Today: 0 of 2')), findsOne);

      await tester.tap(inCard('Blutdruck messen', find.text('No')));
      await tester.pumpAndSettle();
      expect(find.text('“Blutdruck messen” skipped.'), findsOneWidget);
    });

    testWidgets('other routines: paused, upcoming, ended, not today', (
      tester,
    ) async {
      final mock = fastMock(withSampleData: false);
      Map<String, dynamic> weekly(int interval, String day) => {
        'schedule': {
          'frequency': 'weekly',
          'interval': interval,
          'weekdays': [day],
          'times': ['07:00'],
        },
      };
      final paused = await createRoutine(mock, 'Paused for now');
      await mock.pauseRoutine(paused.id);
      final until = await createRoutine(mock, 'Back soon');
      await mock.pauseRoutine(until.id, until: PlainDate(2026, 11, 10));
      await createRoutine(mock, 'In two weeks', {'startDate': '2026-11-20'});
      await createRoutine(mock, 'Over', {
        'startDate': '2026-10-01',
        'endDate': '2026-10-10',
      });
      await createRoutine(mock, 'Fridays', weekly(1, 'fri'));
      await createRoutine(mock, 'Tomorrow', weekly(1, 'thu'));
      // Every 4 weeks from Monday, October 26: not up to November 10.
      await createRoutine(mock, 'Rarely', {
        ...weekly(4, 'mon'),
        'startDate': '2026-10-26',
      });

      await openRoutinesInEnglish(tester, mock);
      expect(find.text('Today'), findsNothing);
      expect(find.text('Other routines'), findsOneWidget);
      for (final text in [
        'Paused\nDaily at 08:00',
        'Paused until Nov 10, 2026\nDaily at 08:00',
        'Starts on Nov 20, 2026\nDaily at 08:00',
        'Ended on Oct 10, 2026\nDaily at 08:00',
        'Next: Fri, Nov 6, 07:00\nWeekly on Fri at 07:00',
        'Next: tomorrow, 07:00\nWeekly on Thu at 07:00',
        'Nothing else is due up to Nov 10, 2026.\n'
            'Every 4 weeks on Mon at 07:00',
      ]) {
        expect(find.text(text), findsOneWidget, reason: text);
      }
      expectNoGerman(tester);
    });

    testWidgets('no routines: an explanation', (tester) async {
      await openRoutinesInEnglish(tester, fastMock(withSampleData: false));
      expect(find.text('No routines yet'), findsOneWidget);
      expect(
        find.text(
          'A routine reminds you of something you want to do regularly, for '
          'example taking vitamin D every morning. Tap “New routine” below.',
        ),
        findsOneWidget,
      );
      expectNoGerman(tester);
    });

    testWidgets('reloading fails: the error with „Try again“', (tester) async {
      final mock = fastMock();
      await openRoutinesInEnglish(tester, mock);
      mock.simulateError = true;
      await tester.tap(inCard('Blutdruck messen', find.text('Yes')));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(TextButton, 'Try again'), findsOneWidget);
      expectNoGerman(tester);
    });
  });

  group('detail', () {
    /// Every part of the list is built at some point of the way down.
    Future<void> expectNoGermanDownToTheEnd(WidgetTester tester) async {
      expectNoGerman(tester);
      await tester.scrollUntilVisible(
        find.text('Delete'),
        300,
        scrollable: find
            .descendant(
              of: find.byType(RoutineDetailScreen),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.pumpAndSettle();
      expectNoGerman(tester);
    }

    testWidgets('plan, progress, scheduled times and actions', (tester) async {
      await openDetailInEnglish(tester, fastMock(), 'Blutdruck messen');
      for (final text in [
        'active',
        'Daily at 08:00 and 20:00',
        'Start: Oct 30, 2026',
        'End: Nov 12, 2026',
        'Progress',
        'Today: 0 of 2',
        'This week: 0 of 14',
        'Day 6 of 14',
        '0 of 28 done',
        'Due today',
        'Coming up',
        'tomorrow, 08:00',
        'History',
        'No history in the last 30 days.',
        'Actions',
        'Pause',
        'Edit',
        'Delete',
      ]) {
        expect(find.text(text), findsOneWidget, reason: text);
      }
      expect(find.text('still to do'), findsWidgets);
      expect(find.text('Record'), findsNWidgets(2));
      await expectNoGermanDownToTheEnd(tester);
    });

    testWidgets('with an amount; skipped times', (tester) async {
      final mock = fastMock();
      final pressure = await idOf(mock, 'Blutdruck messen');
      await mock.addRoutineLog(
        pressure,
        NewRoutineLog(
          status: LogStatus.skipped,
          source: LogSource.manual,
          dueAt: DateTime.utc(2026, 11, 4, 7),
        ),
      );
      await openDetailInEnglish(tester, mock, 'Wasser');
      for (final text in [
        'Hourly from 08:00 to 20:00',
        'Amount: 250 ml',
        'End: none',
        'Today: 0 of 3,250 ml',
        'This week: 0 of 22,750 ml',
        '0 of 13 done',
        '0 of 91 done',
      ]) {
        expect(find.text(text), findsOneWidget, reason: text);
      }
      await expectNoGermanDownToTheEnd(tester);

      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Blutdruck messen'));
      await tester.pumpAndSettle();
      expect(find.text('0 of 28 done, 1 skipped'), findsOneWidget);
      expect(find.textContaining(' · skipped'), findsOneWidget);
      expect(find.text('skipped'), findsOneWidget);
    });

    testWidgets('nothing due today and in the next days', (tester) async {
      final mock = fastMock(withSampleData: false);
      await createRoutine(mock, 'Rarely', {
        'schedule': {
          'frequency': 'weekly',
          'interval': 4,
          'weekdays': ['mon'],
          'times': ['07:00'],
        },
        'startDate': '2026-10-26',
      });
      await openDetailInEnglish(tester, mock, 'Rarely');
      expect(find.text('Nothing is due today.'), findsOneWidget);
      expect(
        find.text('Nothing else is due up to Nov 10, 2026.'),
        findsOneWidget,
      );
      await expectNoGermanDownToTheEnd(tester);
    });

    testWidgets('history: where it comes from, and deleting it', (
      tester,
    ) async {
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
      await openDetailInEnglish(tester, mock, 'Wasser');
      await tester.scrollUntilVisible(find.text('Actions'), 300);
      await tester.pumpAndSettle();
      Finder row(String source) => find.widgetWithText(ListTile, source);
      Finder inRow(String source, Finder finder) =>
          find.descendant(of: row(source), matching: finder);
      expect(
        inRow('in the app', find.textContaining(', 2026, ')),
        findsOneWidget,
        reason: 'the date in English',
      );
      expect(
        inRow('in the app', find.textContaining(' · done (1,250 ml)')),
        findsOneWidget,
      );
      expect(
        inRow('from the reminder', find.textContaining(' · skipped')),
        findsOneWidget,
      );
      expect(
        inRow('extra, in the app', find.textContaining(' · done (300 ml)')),
        findsOneWidget,
      );
      expectNoGerman(tester);

      final bin = find.byTooltip('Delete history entry');
      await tapVisible(tester, inRow('in the app', bin));
      expect(inDialog(find.text('Delete history entry?')), findsOneWidget);
      expect(
        find.text(
          'The history entry will be deleted, and its scheduled time will be '
          'to do again.',
        ),
        findsOneWidget,
      );
      expectNoGerman(tester);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      await tapVisible(tester, inRow('extra, in the app', bin));
      expect(find.text('The history entry will be deleted.'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
      await tester.pumpAndSettle();
      expect(find.text('extra, in the app'), findsNothing);
    });

    testWidgets('„Undo“ makes a time open again', (tester) async {
      await openDetailInEnglish(tester, fastMock(), 'Vitamin D');
      expect(find.text('done'), findsOneWidget);
      await tapVisible(tester, find.text('Undo'));
      expect(inDialog(find.text('Undo this?')), findsOneWidget);
      expect(find.text('Then 08:00 will be to do again.'), findsOneWidget);
      expectNoGerman(tester);
      await tester.tap(find.widgetWithText(FilledButton, 'Undo'));
      await tester.pumpAndSettle();
      expect(find.text('Today: 0 of 2 Stück'), findsOneWidget);
    });

    testWidgets('pause for a week, resume, pause without an end', (
      tester,
    ) async {
      await openDetailInEnglish(tester, fastMock(), 'Vitamin D');
      await tapVisible(tester, find.text('Pause'));
      for (final text in [
        'Pause routine',
        'Until I resume',
        'For one week',
        'Until a date …',
      ]) {
        expect(find.text(text), findsOneWidget, reason: text);
      }
      expectNoGerman(tester);
      await tester.tap(find.text('For one week'));
      await tester.pumpAndSettle();
      expect(find.text('“Vitamin D” paused.'), findsOneWidget);
      expect(find.text('paused until Nov 10, 2026'), findsOneWidget);
      expectNoGerman(tester);

      await tapVisible(tester, find.text('Resume'));
      expect(find.text('“Vitamin D” is no longer paused.'), findsOneWidget);
      expect(find.text('active'), findsOneWidget);

      await tapVisible(tester, find.text('Pause'));
      await tester.tap(find.text('Until I resume'));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(Chip, 'paused'), findsOneWidget);
    });

    testWidgets('pause until a date: the calendar', (tester) async {
      await openDetailInEnglish(tester, fastMock(), 'Vitamin D');
      await tapVisible(tester, find.text('Pause'));
      await tester.tap(find.text('Until a date …'));
      await tester.pumpAndSettle();
      expect(find.text('Pause until'), findsOneWidget);
      expectNoGerman(tester);
      await tester.tap(find.text('20'));
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(find.text('paused until Nov 20, 2026'), findsOneWidget);
    });

    testWidgets('delete: the question and the message', (tester) async {
      await openDetailInEnglish(tester, fastMock(), 'Wasser');
      await tapVisible(tester, find.widgetWithText(OutlinedButton, 'Delete'));
      expect(inDialog(find.text('Delete routine?')), findsOneWidget);
      expect(
        find.text(
          "“Wasser” and its whole history will be deleted. This can't be "
          'undone.',
        ),
        findsOneWidget,
      );
      expect(inDialog(find.text('Cancel')), findsOneWidget);
      expectNoGerman(tester);
      await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
      await tester.pumpAndSettle();
      expect(find.text('“Wasser” deleted.'), findsOneWidget);
    });

    testWidgets('„Add extra“: the dialog, its errors and the message', (
      tester,
    ) async {
      await openDetailInEnglish(tester, fastMock(), 'Wasser');
      await tapVisible(tester, find.text('Add extra'));
      for (final text in [
        'Add extra',
        'Amount',
        'Counts towards the amount, not as a scheduled time.',
        'Cancel',
      ]) {
        expect(inDialog(find.text(text)), findsOneWidget, reason: text);
      }
      expectNoGerman(tester);

      final field = find.byKey(const ValueKey('extra-amount'));
      final record = inDialog(find.widgetWithText(FilledButton, 'Record'));
      for (final (input, error) in [
        ('much', 'Please enter an amount, e.g. 250 or 0.5.'),
        ('0', 'The amount must be more than 0 and at most 100,000.'),
      ]) {
        await tester.enterText(field, input);
        await tester.tap(record);
        await tester.pumpAndSettle();
        expect(find.text(error), findsOneWidget);
        expectNoGerman(tester);
      }

      await tester.enterText(field, '300');
      await tester.tap(record);
      await tester.pumpAndSettle();
      expect(find.text('300 ml added.'), findsOneWidget);
    });

    testWidgets('edit: the message', (tester) async {
      await openDetailInEnglish(tester, fastMock(), 'Wasser');
      await tapVisible(tester, find.text('Edit'));
      await saveRoutineNamed(tester, 'Water');
      expect(find.text('Changes saved.'), findsOneWidget);
    });

    testWidgets('it cannot be loaded', (tester) async {
      await tester.pumpWidget(
        localizedApp(
          RoutineDetailScreen(
            api: fastMock(),
            routineId: '6742c0a1b2c3d4e5f6a7b8c9',
            moduleId: 'health',
          ),
          locale: const Locale('en'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.widgetWithText(AppBar, 'Routine'), findsOneWidget);
      expect(find.text('Try again'), findsOneWidget);
      expectNoGerman(tester);
    });
  });

  group('form', () {
    final name = find.byKey(const ValueKey('routine-name'));
    final amount = find.byKey(const ValueKey('routine-amount'));
    final unit = find.byKey(const ValueKey('routine-unit'));
    InputDecoration decoration(WidgetTester tester, Finder field) =>
        tester.widget<TextField>(field).decoration!;
    String textOf(WidgetTester tester, Finder field) =>
        tester.widget<TextField>(field).controller!.text;

    /// The form for a new routine, on a screen that shows all of it.
    Future<void> openNew(WidgetTester tester) async {
      await openRoutinesInEnglish(tester, fastMock(withSampleData: false));
      await tester.tap(find.byType(FloatingActionButton));
      await tester.pumpAndSettle();
      expect(find.byType(RoutineFormScreen), findsOneWidget);
    }

    Future<void> tapText(WidgetTester tester, String text) async {
      await tapVisible(tester, find.text(text));
      await tester.pumpAndSettle();
    }

    /// Opens the calendar behind the button [text] and takes [day].
    Future<void> pickDay(WidgetTester tester, String text, String day) async {
      await tapText(tester, text);
      expectNoGerman(tester);
      await tester.tap(
        find.descendant(
          of: find.byType(DatePickerDialog),
          matching: find.text(day),
        ),
      );
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
    }

    void expectTexts(List<String> texts) {
      for (final text in texts) {
        expect(find.text(text), findsOneWidget, reason: text);
      }
    }

    testWidgets('new: name, amount, schedule and period', (tester) async {
      await openNew(tester);
      expectTexts([
        'New routine',
        'Name',
        'With amount',
        'e.g. 2 tablets or 250 ml each time',
        'Schedule',
        'hourly',
        'daily',
        'weekly',
        'every day',
        'Times',
        'Add time',
        'Period',
        'Start: Nov 4, 2026',
        'End: none',
        'Daily at 08:00',
        'Save',
      ]);
      expect(decoration(tester, name).hintText, 'e.g. Vitamin D');
      expect(find.byTooltip('Shorter interval'), findsOneWidget);
      expectNoGerman(tester);

      await tester.tap(find.byTooltip('Longer interval'));
      await tester.pumpAndSettle();
      expectTexts(['every 2 days', 'Every 2 days at 08:00']);

      await tapText(tester, 'With amount');
      expectTexts(['Amount', 'Unit']);
      expect(decoration(tester, unit).hintText, 'e.g. tablets');
      expectNoGerman(tester);
      for (final suggestion in ['pieces', 'ml', 'g', 'mg', 'drops']) {
        await tester.tap(find.widgetWithText(ActionChip, suggestion));
        await tester.pumpAndSettle();
        expect(textOf(tester, unit), suggestion);
      }
    });

    testWidgets('hourly: the time window', (tester) async {
      await openNew(tester);
      await tapText(tester, 'hourly');
      expectTexts([
        'every hour',
        'Time window',
        'from 08:00',
        'to 20:00',
        'Hourly from 08:00 to 20:00',
      ]);
      expect(find.text('Times'), findsNothing);
      expectNoGerman(tester);
    });

    testWidgets('weekly: days, two times, start and end', (tester) async {
      await openNew(tester);
      await tapText(tester, 'weekly');
      expectTexts(['every week', 'Days', 'Mon', 'Wed', 'Sun', 'Times']);
      expectNoGerman(tester);

      await tapText(tester, 'Add time');
      expectNoGerman(tester);
      await tester.enterText(find.byKey(const ValueKey('time-hour')), '20');
      await tapText(tester, 'OK');
      expect(find.byTooltip('Remove 08:00'), findsOneWidget);
      expect(find.byTooltip('Remove 20:00'), findsOneWidget);

      await pickDay(tester, 'End: none', '18');
      await pickDay(tester, 'Start: Nov 4, 2026', '6');
      expectTexts([
        'Start: Nov 6, 2026',
        'End: Nov 18, 2026',
        'Weekly on Wed at 08:00 and 20:00, from Nov 6, 2026 until '
            'Nov 18, 2026',
      ]);
      expectNoGerman(tester);

      await tapText(tester, 'No end');
      expectTexts(['End: none']);
    });

    testWidgets('errors before anything is sent', (tester) async {
      await openNew(tester);
      await tapText(tester, 'With amount');
      await tester.enterText(amount, 'much');
      await tester.enterText(unit, 'u' * 21);
      await tapText(tester, 'weekly');
      await tester.tap(find.widgetWithText(FilterChip, 'Wed'));
      await pickDay(tester, 'End: none', '18');
      await pickDay(tester, 'Start: Nov 4, 2026', '20');
      await tapText(tester, 'Save');
      expectTexts([
        'The name must be 1 to 60 characters long.',
        'Please enter an amount, e.g. 250 or 0.5.',
        'The unit can have at most 20 characters.',
        'Please choose at least one day.',
        "The end date can't be before the start date.",
      ]);
      expectNoGerman(tester);

      await tester.enterText(amount, '0');
      await tapText(tester, 'hourly');
      await tapText(tester, 'to 20:00');
      await tester.enterText(find.byKey(const ValueKey('time-hour')), '07');
      await tapText(tester, 'OK');
      await tapText(tester, 'Save');
      expectTexts([
        'The amount must be more than 0 and at most 100,000.',
        'The time window must end after it starts.',
      ]);
      expectNoGerman(tester);
    });

    testWidgets('edit: the title, and what the user typed stays', (
      tester,
    ) async {
      await openDetailInEnglish(tester, fastMock(), 'Vitamin D');
      await tapVisible(tester, find.text('Edit'));
      expectTexts(['Edit routine']);
      expect(textOf(tester, name), 'Vitamin D');
      expect(textOf(tester, unit), 'Stück');
      expectNoGerman(tester);
    });

    testWidgets('another language while the form is open: the errors too', (
      tester,
    ) async {
      useLargeScreen(tester);
      Future<void> show(String language) async {
        await tester.pumpWidget(
          localizedApp(
            RoutineFormScreen(
              api: fastMock(withSampleData: false),
              moduleId: 'health',
              today: PlainDate(2026, 11, 4),
            ),
            locale: Locale(language),
          ),
        );
        await tester.pumpAndSettle();
      }

      await show('de');
      await tapText(tester, 'Speichern');
      expectTexts(['Der Name muss 1 bis 60 Zeichen lang sein.']);

      await show('en');
      expectTexts(['New routine', 'The name must be 1 to 60 characters long.']);
      expectNoGerman(tester);
    });
  });

  group('occurrence sheet', () {
    Finder inSheet(Finder finder) =>
        find.descendant(of: find.byType(OccurrenceSheet), matching: finder);

    testWidgets('open, with an amount: buttons and errors', (tester) async {
      await openRoutinesInEnglish(tester, fastMock());
      await tester.tap(inCard('Wasser', find.text('Other amount')));
      await tester.pumpAndSettle();
      for (final text in [
        'Due: 08:00 (still to do)',
        'Amount: 250 ml',
        'Other amount',
        'Save amount',
        'Yes, done',
        'No, skipped',
      ]) {
        expect(inSheet(find.text(text)), findsOneWidget, reason: text);
      }
      expectNoGerman(tester);

      final field = find.byKey(const ValueKey('occurrence-amount'));
      for (final (input, error) in [
        ('much', 'Please enter an amount, e.g. 250 or 0.5.'),
        ('0', 'The amount must be more than 0 and at most 100,000.'),
      ]) {
        await tester.enterText(field, input);
        await tester.tap(find.text('Save amount'));
        await tester.pumpAndSettle();
        expect(find.text(error), findsOneWidget);
        expectNoGerman(tester);
      }

      await tester.enterText(field, '300');
      await tester.tap(find.text('Save amount'));
      await tester.pumpAndSettle();
      expect(find.text('“Wasser” done.'), findsOneWidget);
    });

    testWidgets('from the detail, without an amount', (tester) async {
      await openDetailInEnglish(tester, fastMock(), 'Blutdruck messen');
      await tapVisible(tester, find.text('Record').first);
      expect(inSheet(find.text('Due: 08:00 (still to do)')), findsOneWidget);
      expect(find.text('Save amount'), findsNothing);
      await tester.tap(find.text('No, skipped'));
      await tester.pumpAndSettle();
      expect(find.text('0 of 28 done, 1 skipped'), findsOneWidget);
    });

    testWidgets('still ahead', (tester) async {
      final mock = fastMock(
        withSampleData: false,
        clock: () => DateTime.utc(2090, 11, 4, 5),
      );
      await createRoutine(mock, 'Tea');
      await openDetailInEnglish(tester, mock, 'Tea');
      await tapVisible(tester, find.text('Record'));
      expect(inSheet(find.text('Due: 08:00')), findsOneWidget);
      expectNoGerman(tester);
    });

    testWidgets('recorded already: no mix of two languages', (tester) async {
      final mock = fastMock();
      final reminders = FakeReminders();
      await openRoutinesInEnglish(tester, mock, reminders: reminders);
      final pressure = await idOf(mock, 'Blutdruck messen');
      await mock.addRoutineLog(
        pressure,
        NewRoutineLog(
          status: LogStatus.skipped,
          source: LogSource.notification,
          dueAt: DateTime.utc(2026, 11, 4, 7),
        ),
      );
      // The list still shows it as open: load the new log.
      tester.state<RoutinesScreenState>(find.byType(RoutinesScreen)).reload();
      await tester.pumpAndSettle();

      for (final (name, status) in [
        ('Vitamin D', 'done'),
        ('Blutdruck messen', 'skipped'),
      ]) {
        reminders.onTap!(
          ReminderTap(
            module: 'health',
            routineId: await idOf(mock, name),
            dueAt: DateTime.utc(2026, 11, 4, 7),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          inSheet(find.text('Already recorded: $status.')),
          findsOneWidget,
          reason: name,
        );
        expectNoGerman(tester);
        await tester.tap(find.widgetWithText(OutlinedButton, 'Close'));
        await tester.pumpAndSettle();
      }
    });
  });

  testWidgets('time dialog: fields, errors and buttons', (tester) async {
    late BuildContext context;
    await tester.pumpWidget(
      localizedApp(
        Builder(
          builder: (c) {
            context = c;
            return const SizedBox.shrink();
          },
        ),
        locale: const Locale('en'),
      ),
    );
    showTimeInput(context, initial: '08:00');
    await tester.pumpAndSettle();
    for (final text in ['Time', 'Hour', 'Minute', 'Cancel', 'OK']) {
      expect(inDialog(find.text(text)), findsOneWidget, reason: text);
    }
    expectNoGerman(tester);

    await tester.enterText(find.byKey(const ValueKey('time-hour')), '24');
    await tester.enterText(find.byKey(const ValueKey('time-minute')), '60');
    await tester.pumpAndSettle();
    expect(find.text('00 to 23'), findsOneWidget);
    expect(find.text('00 to 59'), findsOneWidget);

    await tester.enterText(find.byKey(const ValueKey('time-minute')), '');
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(find.text('missing'), findsOneWidget);
    expectNoGerman(tester);
  });

  group('reminders', () {
    testWidgets('switched off: the notice and the hint to the settings', (
      tester,
    ) async {
      await openRoutinesInEnglish(
        tester,
        fastMock(),
        reminders: FakeReminders(permissionAnswer: ReminderPermission.denied),
      );
      expect(
        find.text('Reminders are off. You can still record your routines.'),
        findsOneWidget,
      );
      await tester.tap(find.text('Turn on'));
      await tester.pumpAndSettle();
      expect(
        find.text(
          'Please allow notifications under Settings › Apps › Lifelog › '
          'Notifications.',
        ),
        findsOneWidget,
      );
      expectNoGerman(tester);
    });

    testWidgets('the first routine: message, and why the app asks', (
      tester,
    ) async {
      await openRoutinesInEnglish(
        tester,
        fastMock(withSampleData: false),
        reminders: FakeReminders(permissionAnswer: ReminderPermission.denied),
      );
      await tester.tap(find.byType(FloatingActionButton));
      await tester.pumpAndSettle();
      await saveRoutineNamed(tester, 'Vitamin D');

      expect(find.text('“Vitamin D” created.'), findsOneWidget);
      expect(inDialog(find.text('Reminders')), findsOneWidget);
      expect(
        find.text(
          'Lifelog needs your permission to show notifications, so it can '
          'remind you of your routines.',
        ),
        findsOneWidget,
      );
      expect(find.widgetWithText(FilledButton, 'Continue'), findsOneWidget);
      expectNoGerman(tester);
      await tester.tap(find.text('Later'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
    });

    testWidgets('of a routine or a time that no longer exists', (tester) async {
      final mock = fastMock();
      final reminders = FakeReminders();
      await openRoutinesInEnglish(tester, mock, reminders: reminders);

      reminders.onTap!(
        ReminderTap(
          module: 'health',
          routineId: '6742c0a1b2c3d4e5f6a7b8c9',
          dueAt: DateTime.utc(2026, 11, 4, 7),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('This routine no longer exists.'), findsOneWidget);

      reminders.onTap!(
        ReminderTap(
          module: 'health',
          routineId: await idOf(mock, 'Blutdruck messen'),
          dueAt: DateTime.utc(2026, 11, 4, 7, 1),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.text('This scheduled time no longer exists.'),
        findsOneWidget,
      );
      expectNoGerman(tester);
    });
  });
}

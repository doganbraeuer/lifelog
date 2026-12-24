// The field for an amount: written and read in the app's language, checked,
// and „= …“ shows how a number with „.“ or „,“ is read. Its three places:
// routine form, „Zusätzlich eintragen“, occurrence sheet.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifelog/api/mock_api_client.dart';
import 'package:lifelog/model/plain_date.dart';
import 'package:lifelog/model/routine.dart';
import 'package:lifelog/screens/routine_form_screen.dart';
import 'package:lifelog/widgets/amount_field.dart';

import '../helpers.dart';
import '../screens/routine_detail_test.dart' show openDetail, tapVisible;
import '../screens/routines_screen_test.dart' show idOf, inCard, openRoutines;

const german = Locale('de');
const english = Locale('en');

/// The field alone, in [locale]. Showing it again with another [locale]
/// changes the language while it is open.
Future<void> showField(
  WidgetTester tester,
  AmountController controller, {
  Locale locale = german,
  String? unit = 'ml',
  InputDecoration decoration = const InputDecoration(),
}) async {
  await tester.pumpWidget(
    localizedApp(
      Scaffold(
        body: AmountField(
          controller: controller,
          unit: unit,
          decoration: decoration,
        ),
      ),
      locale: locale,
    ),
  );
  await tester.pumpAndSettle();
}

/// How the field reads its text.
Finder reading() => find.textContaining('= ');

void main() {
  late AmountController controller;
  setUp(() => controller = AmountController());
  tearDown(() => controller.dispose());

  group('„= …“', () {
    for (final (locale, input, shown) in [
      // The same digits mean something else in the other language.
      (german, '1.500', '= 1500 ml'),
      (german, '1,5', '= 1,5 ml'),
      (english, '1,500', '= 1500 ml'),
      (english, '1,5', '= 1.5 ml'),
      (german, '1,500', '= 1,5 ml'),
      (english, '1.500', '= 1.5 ml'),
      (german, '1.5', '= 1,5 ml'),
      (german, '1.250,5', '= 1250,5 ml'),
      (english, '1,250.5', '= 1250.5 ml'),
      (german, '100.000', '= 100000 ml'),
    ]) {
      testWidgets('${locale.languageCode} „$input“ → „$shown“', (tester) async {
        await showField(tester, controller, locale: locale);
        await tester.enterText(find.byType(TextField), input);
        await tester.pump();
        expect(find.text(shown), findsOneWidget);
        expect(controller.problem, isNull);
      });
    }

    testWidgets('not without „.“ or „,“, and not for an invalid amount', (
      tester,
    ) async {
      for (final locale in [german, english]) {
        await showField(tester, controller, locale: locale);
        for (final input in [
          '1500',
          '2',
          '',
          'viel',
          ',',
          '1.2.3',
          '1,',
          '0,0',
          '100000,5',
          '-1,5',
        ]) {
          await tester.enterText(find.byType(TextField), input);
          await tester.pump();
          expect(reading(), findsNothing, reason: '$locale „$input“');
        }
      }
    });

    testWidgets('with the unit in singular or plural, or without', (
      tester,
    ) async {
      for (final (unit, input, shown) in [
        ('Tablette', '1,5', '= 1,5 Tabletten'),
        ('Tabletten', '1,0', '= 1 Tablette'),
        (' ml ', '1,5', '= 1,5 ml'),
        ('', '1,5', '= 1,5'),
        ('  ', '1,5', '= 1,5'),
        (null, '1,5', '= 1,5'),
      ]) {
        await showField(tester, controller, unit: unit);
        await tester.enterText(find.byType(TextField), input);
        await tester.pump();
        expect(find.text(shown), findsOneWidget, reason: '„$unit“');
      }
    });

    testWidgets('above the help text; an error hides both', (tester) async {
      const helped = InputDecoration(helperText: 'Hilfe');
      await showField(tester, controller, decoration: helped);
      expect(find.text('Hilfe'), findsOneWidget);
      await tester.enterText(find.byType(TextField), '1.500');
      await tester.pump();
      expect(find.text('= 1500 ml\nHilfe'), findsOneWidget);

      await showField(
        tester,
        controller,
        decoration: helped.copyWith(errorText: 'Fehler'),
      );
      expect(find.text('Fehler'), findsOneWidget);
      expect(reading(), findsNothing);
    });
  });

  group('the amount', () {
    testWidgets('the problems and their texts', (tester) async {
      for (final locale in [german, english]) {
        await showField(tester, controller, locale: locale);
        for (final (input, problem, amount) in [
          ('', AmountProblem.notANumber, null),
          ('viel', AmountProblem.notANumber, null),
          ('1.2.3', AmountProblem.notANumber, null),
          ('-1', AmountProblem.notANumber, null),
          ('0', AmountProblem.outOfRange, null),
          ('0,0', AmountProblem.outOfRange, null),
          ('100001', AmountProblem.outOfRange, null),
          ('100000', null, 100000.0),
          ('0,5', null, 0.5),
          ('250', null, 250.0),
        ]) {
          await tester.enterText(find.byType(TextField), input);
          final reason = '$locale „$input“';
          expect(controller.problem, problem, reason: reason);
          expect(controller.amount, amount, reason: reason);
        }
      }
      expect(
        AmountProblem.notANumber.text(de),
        'Bitte eine Menge eingeben, z. B. 250 oder 0,5.',
      );
      expect(
        AmountProblem.outOfRange.text(de),
        'Die Menge muss größer als 0 und höchstens 100.000 sein.',
      );
    });

    for (final (locale, text) in [(german, '1.250,5'), (english, '1,250.5')]) {
      testWidgets('starts as ${locale.languageCode} writes it', (tester) async {
        final start = AmountController(1250.5);
        addTearDown(start.dispose);
        expect(start.amount, 1250.5, reason: 'before it is shown');
        await showField(tester, start, locale: locale);
        expect(start.text, text);
        expect(start.amount, 1250.5);
      });
    }
  });

  group('another language while the field is open', () {
    testWidgets('keeps the amount and writes it in the new language', (
      tester,
    ) async {
      for (final (germanText, amount, englishText) in [
        ('1.250', 1250.0, '1,250'),
        ('1,25', 1.25, '1.25'),
        ('1.250,5', 1250.5, '1,250.5'),
        ('1,250', 1.25, '1.25'),
      ]) {
        await showField(tester, controller);
        await tester.enterText(find.byType(TextField), germanText);
        await showField(tester, controller, locale: english);
        expect(controller.text, englishText);
        expect(controller.amount, amount);
        expect(
          controller.selection,
          TextSelection.collapsed(offset: englishText.length),
          reason: 'goes on typing at the end',
        );
        await showField(tester, controller);
        expect(controller.amount, amount);
      }
      expect(tester.takeException(), isNull);
    });

    testWidgets('leaves alone what is not a number', (tester) async {
      for (final input in ['', 'viel', '1.2.3']) {
        await showField(tester, controller);
        await tester.enterText(find.byType(TextField), input);
        await showField(tester, controller, locale: english);
        expect(controller.text, input);
      }
    });

    testWidgets('also while the field is hidden', (tester) async {
      await showField(tester, controller);
      await tester.enterText(find.byType(TextField), '1.250');
      await tester.pumpWidget(
        localizedApp(const SizedBox.shrink(), locale: english),
      );
      await tester.pumpAndSettle();
      expect(controller.amount, 1250, reason: 'still read as German');

      await showField(tester, controller, locale: english);
      expect(controller.text, '1,250');
      expect(controller.amount, 1250);
    });
  });

  group('routine form', () {
    final name = find.byKey(const ValueKey('routine-name'));
    final amount = find.byKey(const ValueKey('routine-amount'));
    final unit = find.byKey(const ValueKey('routine-unit'));

    Future<void> showForm(
      WidgetTester tester,
      MockApiClient mock, {
      Locale locale = german,
      Routine? routine,
    }) async {
      useLargeScreen(tester);
      await tester.pumpWidget(
        localizedApp(
          RoutineFormScreen(
            api: mock,
            moduleId: 'health',
            today: PlainDate(2026, 11, 4),
            routine: routine,
          ),
          locale: locale,
        ),
      );
      await tester.pumpAndSettle();
    }

    Future<void> showAmount(WidgetTester tester) async {
      // „Mit Menge“; the second switch is the alarm.
      await tester.tap(find.byType(SwitchListTile).first);
      await tester.pumpAndSettle();
    }

    for (final (locale, input, saved) in [
      (german, '1.500', 1500.0),
      (english, '1.500', 1.5),
      (english, '1,500', 1500.0),
    ]) {
      testWidgets('${locale.languageCode} „$input“ saves $saved', (
        tester,
      ) async {
        final mock = fastMock(withSampleData: false);
        await showForm(tester, mock, locale: locale);
        await tester.enterText(name, 'Wasser');
        await showAmount(tester);
        await tester.enterText(amount, input);
        await tester.enterText(unit, 'ml');
        await tapVisible(tester, find.byType(FilledButton));
        final routine = (await mock.listRoutines(module: 'health')).single;
        expect(routine.amount, saved);
        expect(routine.unit, 'ml');
      });
    }

    testWidgets('„= …“ follows the unit, typed or suggested', (tester) async {
      await showForm(tester, fastMock());
      await showAmount(tester);
      await tester.enterText(amount, '1.500');
      await tester.pump();
      expect(find.text('= 1500'), findsOneWidget);

      await tester.enterText(unit, 'Tropfen');
      await tester.pump();
      expect(find.text('= 1500 Tropfen'), findsOneWidget);

      await tester.tap(find.widgetWithText(ActionChip, 'ml'));
      await tester.pump();
      expect(find.text('= 1500 ml'), findsOneWidget);

      await tester.enterText(amount, '1500');
      await tester.pump();
      expect(reading(), findsNothing);
    });

    testWidgets('typing takes the error away and shows „= …“', (tester) async {
      await showForm(tester, fastMock());
      await showAmount(tester);
      await tester.enterText(amount, 'viel');
      await tapVisible(tester, find.byType(FilledButton));
      const error = 'Bitte eine Menge eingeben, z. B. 250 oder 0,5.';
      expect(find.text(error), findsOneWidget);

      await tester.enterText(amount, '0,5');
      await tester.pumpAndSettle();
      expect(find.text(error), findsNothing);
      expect(find.text('= 0,5'), findsOneWidget);
    });

    testWidgets('another language: no change of the routine', (tester) async {
      final mock = fastMock(withSampleData: false);
      final routine = await mock.createRoutineFromJson({
        'name': 'Wasser',
        'amount': 1250,
        'unit': 'ml',
        'schedule': {
          'frequency': 'daily',
          'interval': 1,
          'times': ['08:00'],
        },
        'startDate': '2026-11-01',
      });
      await showForm(tester, mock, routine: routine);
      expect(tester.widget<TextField>(amount).controller!.text, '1.250');
      expect(find.text('= 1250 ml'), findsOneWidget);

      await showForm(tester, mock, routine: routine, locale: english);
      expect(tester.widget<TextField>(amount).controller!.text, '1,250');
      await tester.enterText(name, 'Water');
      await tapVisible(tester, find.byType(FilledButton));
      expect((await mock.getRoutine(routine.id)).amount, 1250);
    });
  });

  testWidgets('„Zusätzlich eintragen“: „= …“ above the help text', (
    tester,
  ) async {
    const help = 'Zählt für die Menge, nicht als Termin.';
    await openDetail(tester, fastMock(), 'Wasser');
    await tapVisible(tester, find.text('Zusätzlich eintragen'));
    expect(find.text(help), findsOneWidget);

    final field = find.byKey(const ValueKey('extra-amount'));
    await tester.enterText(field, '1.500');
    await tester.pump();
    expect(find.text('= 1500 ml\n$help'), findsOneWidget);

    final save = find.descendant(
      of: find.byType(AlertDialog),
      matching: find.byType(FilledButton),
    );
    await tester.enterText(field, '0,0');
    await tester.tap(save);
    await tester.pumpAndSettle();
    const error = 'Die Menge muss größer als 0 und höchstens 100.000 sein.';
    expect(find.text(error), findsOneWidget);

    await tester.enterText(field, '1.500');
    await tester.pumpAndSettle();
    expect(find.text(error), findsNothing);
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(find.text('1.500 ml eingetragen.'), findsOneWidget);
  });

  testWidgets('occurrence sheet: „= …“, and the phone changes to English', (
    tester,
  ) async {
    final mock = fastMock();
    await openRoutines(tester, mock);
    await tester.tap(inCard('Wasser', find.text('Andere Menge')));
    await tester.pumpAndSettle();
    final field = find.byKey(const ValueKey('occurrence-amount'));
    await tester.enterText(field, '1.500');
    await tester.pump();
    expect(find.text('= 1500 ml'), findsOneWidget);

    tester.platformDispatcher.localesTestValue = const [Locale('en', 'US')];
    addTearDown(tester.platformDispatcher.clearLocalesTestValue);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(tester.widget<TextField>(field).controller!.text, '1,500');
    expect(find.text('= 1500 ml'), findsOneWidget);

    await tester.tap(find.text('Save amount'));
    await tester.pumpAndSettle();
    final log = (await mock.listRoutineLogs(await idOf(mock, 'Wasser'))).single;
    expect(log.amount, 1500);
  });
}

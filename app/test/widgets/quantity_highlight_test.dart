import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifelog/api/mock_api_client.dart';
import 'package:lifelog/widgets/quantity_highlight.dart';

import '../helpers.dart';

/// The marked parts of [text], as the reader sees them.
List<String> marked(String text) =>
    findQuantities(text).map((range) => range.textInside(text)).toList();

const markedStyle = TextStyle(fontWeight: FontWeight.w600);

void main() {
  group('findQuantities', () {
    test('the mock transcript: numbers with their units', () {
      expect(marked(MockApiClient.sampleTranscript), [
        '12.11.2026',
        '400 Milligramm',
        '2,5 Milliunits pro Liter',
        '130/85 mmHg',
        '37,6 Grad',
      ]);
    });

    test('a real but wrong unit is marked too (the Whisper case)', () {
      expect(marked('TSH 2,5 mL pro Liter'), ['2,5 mL pro Liter']);
    });

    test('unknown or misspelled units are marked: no list of units', () {
      expect(marked('2 Milli-Units, 3 Milliunitz'), [
        '2 Milli-Units',
        '3 Milliunitz',
      ]);
    });

    test('decimal comma, decimal point, thousands, time', () {
      expect(marked('0,5 l und 1.5 l, 1.000 Schritte, 8:30 Uhr'), [
        '0,5 l',
        '1.5 l',
        '1.000 Schritte',
        '8:30 Uhr',
      ]);
    });

    test('½, ¼ and ¾, alone and right after a number', () {
      expect(marked('1/2 Tablette, ½ Tablette, 1½ Tabletten, ¼ l, 2¾ h'), [
        '1/2 Tablette',
        '½ Tablette',
        '1½ Tabletten',
        '¼ l',
        '2¾ h',
      ]);
      expect(marked('1 ½ Tabletten'), ['1', '½ Tabletten']);
      expect(marked('½ bis 1 Tablette'), ['½', '1 Tablette']);
    });

    test('units without a space, with signs and with a slash', () {
      expect(marked('400mg, 5 %, 38,5 °C, 37,6°, 0,9 mg/dl, 1,73 m²'), [
        '400mg',
        '5 %',
        '38,5 °C',
        '37,6°',
        '0,9 mg/dl',
        '1,73 m²',
      ]);
    });

    test('a function word after a number is no unit', () {
      expect(marked('3 bis 5 Tabletten'), ['3', '5 Tabletten']);
      expect(marked('Blutdruck 130 zu 85'), ['130', '85']);
      expect(marked('am 12.11.2026 Nach dem Termin'), ['12.11.2026']);
    });

    test('„pro“ joins a unit, also right after the number', () {
      expect(marked('3 pro Tag'), ['3 pro Tag']);
      expect(marked('5 mg pro Tag'), ['5 mg pro Tag']);
      expect(marked('5 mg je Kilogramm'), ['5 mg je Kilogramm']);
      // A number after „pro“ is a quantity of its own.
      expect(marked('5 mg pro 24 Stunden'), ['5 mg', '24 Stunden']);
    });

    test('a year after a month name gets no unit', () {
      expect(marked('im Juni 2029 fällig'), ['2029']);
      expect(marked('Kontrolle Jänner 2030 geplant'), ['2030']);
      expect(marked('ab März 2029 Physiotherapie'), ['2029']);
      expect(marked('ab Maerz 2029 Physiotherapie'), ['2029']);
      expect(marked('am 15. Dezember 2029 nüchtern'), ['15', '2029']);
      expect(marked('JUNI 2029 Kontrolle'), ['2029']);
    });

    test('a year after an abbreviated month name gets no unit', () {
      expect(marked('Jän. 2029 Kontrolle'), ['2029']);
      expect(marked('Feb. 2030 Termin'), ['2030']);
      expect(marked('Sept. 2029 Impfung'), ['2029']);
      expect(marked('Okt 2029 Termin'), ['2029']);
      expect(marked('Mrz. 2029 Kontrolle'), ['2029']);
    });

    test('a month name between a day and a year is no unit', () {
      expect(marked('am 15 Oktober 2026 nüchtern'), ['15', '2026']);
      expect(marked('am 15 Okt. 2026 nüchtern'), ['15', '2026']);
      // Without a year it stays an unknown word.
      expect(marked('am 15 Oktober nüchtern'), ['15 Oktober']);
    });

    test('numbers that are no year keep their unit', () {
      expect(marked('2000 ml'), ['2000 ml']);
      expect(marked('Trinkmenge 2000 ml täglich'), ['2000 ml']);
      // Not four digits: a dose, not a year.
      expect(marked('seit Juni 3 Tabletten'), ['3 Tabletten']);
      // The month name must be a word of its own.
      expect(marked('Dosierjuni 2029 mg'), ['2029 mg']);
    });

    test('digits inside a word are no number', () {
      expect(marked('HbA1c 6,5 Prozent, Vitamin B12'), ['6,5 Prozent']);
    });

    test('the dot at the end of a sentence is not part of the unit', () {
      expect(marked('Gewicht 80 kg. Puls 72. Danach'), ['80 kg', '72']);
    });

    test('a unit on the next line does not belong to the number', () {
      expect(marked('Dosis 5\nTabletten'), ['5']);
    });

    test('non-breaking space between number and unit', () {
      expect(marked('5 mg'), ['5 mg']);
    });

    test('no numbers, empty text', () {
      expect(marked('Kniegelenk rechts, leichter Erguss.'), isEmpty);
      expect(marked(''), isEmpty);
    });

    group('English', () {
      test('“per” joins a unit like „pro“', () {
        expect(marked('TSH 2.5 milliunits per liter'), [
          '2.5 milliunits per liter',
        ]);
        expect(marked('3 per day'), ['3 per day']);
        expect(marked('5 mg per 24 hours'), ['5 mg', '24 hours']);
      });

      test('a function word after a number is no unit', () {
        expect(marked('Blood pressure 130 over 85 after lunch'), ['130', '85']);
        expect(marked('130/85 and 72, then 128/82 before dinner'), [
          '130/85',
          '72',
          '128/82',
        ]);
        expect(marked('130/85 was fine, 150/95 The day before'), [
          '130/85',
          '150/95',
        ]);
        expect(marked('130/85 with a pulse of 72 in the evening'), [
          '130/85',
          '72',
        ]);
      });

      test('“to” before a number is no unit, else it can be a tonne', () {
        expect(marked('3 to 5 tablets'), ['3', '5 tablets']);
        expect(marked('130 to 85'), ['130', '85']);
        expect(marked('¼ to ½ tablet'), ['¼', '½ tablet']);
        expect(marked('Gewicht 5 to'), ['5 to']);
      });

      test('words that are also a unit stay marked', () {
        // Are, ampere-second, technical atmosphere, year, Broteinheit, µ,
        // a misread litre, a can.
        for (final unit in ['are', 'As', 'at', 'a', 'BE', 'my', 'I', 'can']) {
          expect(marked('5 $unit'), ['5 $unit'], reason: unit);
        }
      });

      test('an unknown word after a number is still marked', () {
        expect(marked('2.5 millyunits per litre, 3 puffs'), [
          '2.5 millyunits per litre',
          '3 puffs',
        ]);
      });

      test('a year after a month name gets no unit', () {
        for (final month in [
          'January', 'February', 'March', 'April', 'May', 'June', 'July', //
          'August', 'September', 'October', 'November', 'December', //
          'Jan', 'Feb.', 'Mar', 'Apr.', 'Jun', 'Jul.', 'Aug', 'Sep.', //
          'Sept.', 'Oct', 'Nov.', 'Dec',
        ]) {
          expect(marked('in $month 2029 fasting'), ['2029'], reason: month);
          expect(marked('on $month 14, 2029 fasting'), [
            '14',
            '2029',
          ], reason: month);
          expect(marked('on 14 $month 2029 fasting'), [
            '14',
            '2029',
          ], reason: month);
        }
      });

      test('the forms of a date with the day after the month', () {
        expect(marked('October 14, 2026 fasting'), ['14', '2026']);
        expect(marked('October 14 2026 fasting'), ['14', '2026']);
        expect(marked('October 14,2026 fasting'), ['14,2026']);
        expect(marked('October 14th, 2026 fasting'), ['14th', '2026']);
        expect(marked('14th of October 2026 fasting'), ['14th', '2026']);
        expect(marked('october 14, 2026 fasting'), ['14', '2026']);
      });

      test('an amount after a date keeps its unit', () {
        expect(marked('On October 14, 2500 ml of water'), ['14', '2500 ml']);
        expect(marked('On October 14, 2026 mlx, 400 mg ibuprofen'), [
          '14',
          '2026',
          '400 mg',
        ]);
        expect(marked('On October 14, 2000 ml of water'), ['14', '2000 ml']);
        expect(marked('On October 14, 2000ml of water'), ['14', '2000ml']);
        expect(marked('On October 14, 2000 steps'), ['14', '2000 steps']);
        expect(marked('On October 14, 2000-2500 ml'), [
          '14',
          '2000',
          '2500 ml',
        ]);
        expect(marked('14 October 2000 ml'), ['14 October', '2000 ml']);
        expect(marked('In October 1500 ml of water'), ['1500 ml']);
        expect(marked('In October 2000 ml of water'), ['2000 ml']);
        expect(marked('Since October 3 tablets'), ['3 tablets']);
        expect(marked('Mayer 14, 2026 mg'), ['14', '2026 mg']);
        // No day of a month.
        expect(marked('October 0, 2026 fasting'), ['0', '2026 fasting']);
        expect(marked('October 99, 2026 fasting'), ['99', '2026 fasting']);
      });

      test('the German marks around a month and an amount stay', () {
        expect(marked('am 14. Oktober 2000 ml'), ['14', '2000']);
        expect(marked('Oktober 14, 2000 ml'), ['14', '2000 ml']);
        expect(marked('am 14. Oktober, 2000 ml'), ['14', '2000 ml']);
        expect(marked('Trinkmenge 14 April 2000 ml'), ['14 April', '2000']);
      });

      test('a comma between the month and the year', () {
        expect(marked('14 October, 2026 fasting'), ['14', '2026']);
        expect(marked('14th of October, 2026 fasting'), ['14th', '2026']);
        expect(marked('14 Oct., 2026 fasting'), ['14', '2026']);
        expect(marked('14 October, 2000 ml'), ['14 October', '2000 ml']);
        expect(marked('In October, 2026 fasting people'), ['2026 fasting']);
      });

      test('“per” in any case', () {
        expect(marked('5 mg PER day'), ['5 mg PER day']);
        expect(marked('5 mg Per Liter'), ['5 mg Per Liter']);
        expect(marked('3 PER day'), ['3 PER day']);
      });

      test('a short form in capitals is a unit, not a function word', () {
        // Hounsfield units, also as speech recognition may write them.
        expect(marked('Dichte 40 HE'), ['40 HE']);
        expect(marked('Dichte 40 he'), ['40 he']);
        expect(marked('2 ITS, 3 OR'), ['2 ITS', '3 OR']);
      });
    });
  });

  group('quantitySpans', () {
    String joined(List<TextSpan> spans) => spans.map((s) => s.text).join();

    test('gives back the text unchanged, marks only the quantities', () {
      const text = 'Ibuprofen 400 mg täglich';
      final spans = quantitySpans(
        text,
        findQuantities(text),
        marked: markedStyle,
      );

      expect(joined(spans), text);
      expect(spans.map((s) => (s.text, s.style)), [
        ('Ibuprofen ', null),
        ('400 mg', markedStyle),
        (' täglich', null),
      ]);
    });

    test('underlines the word the keyboard is still working on', () {
      const text = 'Ibuprofen 400 mg';
      final spans = quantitySpans(
        text,
        findQuantities(text),
        composing: const TextRange(start: 7, end: 12),
        marked: markedStyle,
      );

      expect(joined(spans), text);
      expect(spans.map((s) => s.text), ['Ibuprof', 'en ', '40', '0 mg']);
      expect(spans[0].style, isNull);
      expect(spans[1].style!.decoration, TextDecoration.underline);
      expect(spans[2].style!.decoration, TextDecoration.underline);
      expect(spans[2].style!.fontWeight, FontWeight.w600);
      expect(spans[3].style, markedStyle);
    });

    test('text without quantities is one plain span', () {
      final spans = quantitySpans('Erguss', const [], marked: markedStyle);
      expect(spans.map((s) => (s.text, s.style)), [('Erguss', null)]);
    });
  });

  group('QuantityHighlightController', () {
    Future<BuildContext> pumpContext(WidgetTester tester) async {
      late BuildContext context;
      await tester.pumpWidget(
        localizedApp(
          Builder(
            builder: (c) {
              context = c;
              return const SizedBox.shrink();
            },
          ),
        ),
      );
      return context;
    }

    testWidgets('off: plain text as with a normal controller', (tester) async {
      final context = await pumpContext(tester);
      final controller = QuantityHighlightController(text: 'Ibuprofen 400 mg');
      addTearDown(controller.dispose);

      final span = controller.buildTextSpan(
        context: context,
        withComposing: false,
      );

      expect(span.text, 'Ibuprofen 400 mg');
      expect(span.children, isNull);
    });

    testWidgets('on: quantities in the colors of the theme', (tester) async {
      final context = await pumpContext(tester);
      final colors = Theme.of(context).colorScheme;
      final controller = QuantityHighlightController(text: 'Ibuprofen 400 mg')
        ..highlightQuantities = true;
      addTearDown(controller.dispose);

      final span = controller.buildTextSpan(
        context: context,
        withComposing: false,
      );

      final children = span.children!.cast<TextSpan>();
      expect(children.map((s) => s.text), ['Ibuprofen ', '400 mg']);
      expect(children[1].style!.backgroundColor, colors.tertiaryContainer);
      expect(children[1].style!.fontWeight, FontWeight.w600);
      // The color comes from the field, so a disabled field greys it out.
      expect(children[1].style!.color, isNull);
      // The text itself has no marks.
      expect(controller.text, 'Ibuprofen 400 mg');
    });

    test('switching tells the field to draw again, only on a change', () {
      final controller = QuantityHighlightController();
      addTearDown(controller.dispose);
      var notified = 0;
      controller.addListener(() => notified++);

      controller.highlightQuantities = true;
      controller.highlightQuantities = true;
      expect(notified, 1);

      controller.highlightQuantities = false;
      expect(notified, 2);
    });
  });
}

// Below the MaterialApp the formats work without initializeFormats: the
// date data of flutter_localizations is enough and gives the same results.
// A file of its own, so that no other test has loaded intl's data before.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifelog/l10n/app_language.dart';
import 'package:lifelog/l10n/formats.dart';
import 'package:lifelog/l10n/routine_texts.dart';
import 'package:lifelog/model/plain_date.dart';
import 'package:lifelog/model/routine.dart';

import '../helpers.dart';

void main() {
  testWidgets('German and English below the MaterialApp', (tester) async {
    await tester.pumpWidget(localizedApp(const SizedBox.shrink()));

    const de = Locale('de');
    const en = Locale('en');
    final date = PlainDate(2026, 10, 14);
    final evening = DateTime(2026, 11, 3, 19, 42);
    expect(formatDate(date, de), '14.10.2026');
    expect(formatDate(date, en), 'Oct 14, 2026');
    expect(formatDateTime(evening, de), '03.11.2026, 19:42');
    expect(formatDateTime(evening, en), 'Nov 3, 2026, 19:42');
    expect(formatMonthYear(2026, 3, de), 'März 2026');
    expect(formatWeekdayShort(Weekday.mon, de), 'Mo');
    expect(formatWeekdayShort(Weekday.mon, en), 'Mon');
    final friday = PlainDate(2026, 11, 27);
    expect(weekdayDate(appLocalizationsFor(de), friday), 'Fr, 27.11.');
    expect(weekdayDate(appLocalizationsFor(en), friday), 'Fri, Nov 27');
  });
}

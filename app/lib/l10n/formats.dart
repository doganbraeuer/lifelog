import 'dart:ui';

import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/date_symbols.dart';
import 'package:intl/intl.dart';
import 'package:intl/number_symbols.dart';

import '../model/plain_date.dart';
import '../model/routine.dart';
import 'app_language.dart';

// Dates, times and numbers in the app's language: pure functions with the
// language as a parameter, without a BuildContext, so that screens, the
// background isolate and tests format alike. Screens pass
// `context.appLocale` (lib/l10n/l10n.dart). For German every result equals
// the function the screens used before (PlainDate.display, the former
// formatLocalTimestamp, formatLocalTime, formatSize, monthNames,
// weekdayLabels, formatAmount and parseAmount, the date of the timeline
// joined with the time of the import, and the percentage of the
// verification), so the switch changes
// nothing visible; test/l10n/formats_test.dart compares them.
//
// Below the MaterialApp flutter_localizations loads the date data; code
// without widgets (background isolate, unit tests) calls
// [initializeFormats] first.

/// Loads the date data of every language for code without widgets.
Future<void> initializeFormats() => initializeDateFormatting();

/// intl writes languages with `_` (`pt_BR`).
String _intl(Locale locale) => locale.toString();

DateSymbols _dateSymbols(Locale locale) =>
    DateFormat(null, _intl(locale)).dateSymbols;

NumberSymbols _numberSymbols(Locale locale) =>
    NumberFormat.decimalPattern(_intl(locale)).symbols;

/// The medium date pattern of the language (CLDR), with a four-digit year:
/// de `dd.MM.yyyy`, en `MMM d, yyyy`.
String _datePattern(Locale locale) =>
    _fourDigitYear(_dateSymbols(locale).DATEFORMATS[2]);

/// A single `y` (the year as it is) becomes `yyyy`, as `PlainDate.display`
/// pads the year to four digits. Text in quotes stays as it is.
String _fourDigitYear(String pattern) {
  final parts = pattern.split("'");
  for (var i = 0; i < parts.length; i += 2) {
    parts[i] = parts[i].replaceAllMapped(
      RegExp('y+'),
      (match) => match[0]!.length == 1 ? 'yyyy' : match[0]!,
    );
  }
  return parts.join("'");
}

/// A plain date (e.g. `documentDate`): de `14.10.2026`, en `Oct 14, 2026`.
/// Never converted into a time zone.
String formatDate(PlainDate date, Locale locale) => DateFormat(
  _datePattern(locale),
  _intl(locale),
).format(DateTime.utc(date.year, date.month, date.day));

/// A point in time in the device's local time, e.g. `importedAt`: de
/// `03.11.2026, 19:42`, en `Nov 3, 2026, 19:42`. Date and time are joined as
/// the language does it (CLDR date-time pattern of the medium length).
String formatDateTime(DateTime timestamp, Locale locale) {
  final local = timestamp.toLocal();
  final date = DateFormat(_datePattern(locale), _intl(locale)).format(local);
  return _joinDateTime(date, formatTime(timestamp, locale), locale);
}

/// A plain date with the time of day of [timestamp] in the device's local
/// time, joined like [formatDateTime]: de `14.10.2026, 19:42`, en
/// `Oct 14, 2026, 19:42`. For a document date set from the day of the
/// import, with the time of the import. The date is never converted into a
/// time zone.
String formatDateAndTime(PlainDate date, DateTime timestamp, Locale locale) =>
    _joinDateTime(
      formatDate(date, locale),
      formatTime(timestamp, locale),
      locale,
    );

/// Joins a date and a time as the language does it (CLDR date-time pattern
/// of the medium length).
String _joinDateTime(String date, String time, Locale locale) {
  final joined = _dateSymbols(locale).DATETIMEFORMATS[2].replaceAllMapped(
    RegExp("'([^']*)'"),
    (match) => match[1]!.isEmpty ? "'" : match[1]!,
  );
  return joined.replaceAll('{1}', date).replaceAll('{0}', time);
}

/// The time of day in the device's local time, always 24 hours: `19:42`.
String formatTime(DateTime timestamp, Locale locale) =>
    DateFormat.Hm(_intl(locale)).format(timestamp.toLocal());

/// A month with its year, e.g. a section of the timeline: de `Oktober 2026`,
/// en `October 2026`.
String formatMonthYear(int year, int month, Locale locale) =>
    DateFormat.yMMMM(_intl(locale)).format(DateTime.utc(year, month));

/// A weekday, short and standing alone (chips, schedules): de `Mo`, en
/// `Mon`.
String formatWeekdayShort(Weekday day, Locale locale) =>
    // 2024-01-01 was a Monday.
    DateFormat(
      'ccc',
      _intl(locale),
    ).format(DateTime.utc(2024, 1, 1 + day.index));

/// A file size: de `512 Bytes`, en `512 bytes` (`commonFileSizeBytes`),
/// then `340 KB`, de `2,4 MB`, en `2.4 MB`. KB and MB are the same in every
/// language; only their decimal separator follows it.
String formatFileSize(int bytes, Locale locale) {
  const kb = 1024;
  const mb = 1024 * 1024;
  if (bytes < kb) return appLocalizationsFor(locale).commonFileSizeBytes(bytes);
  if (bytes < mb) return '${(bytes / kb).round()} KB';
  final size = (bytes / mb).toStringAsFixed(1);
  return '${size.replaceAll('.', _numberSymbols(locale).DECIMAL_SEP)} MB';
}

/// A whole percentage like the backend's `matchPercent`: de `83 %` with a
/// no-break space, so that number and sign never end up on different
/// lines; en `83%` (CLDR).
String formatPercent(int percent, Locale locale) =>
    NumberFormat.percentPattern(_intl(locale)).format(percent / 100);

/// An amount with the separators of the language: de `1.250` and `0,5`, en
/// `1,250` and `0.5`; `2` without decimals. At most 6 decimal places, like
/// the backend's rounding.
String formatLocalizedAmount(double value, Locale locale) =>
    _formatAmount(value, locale, _numberSymbols(locale).GROUP_SEP);

/// An amount without a thousands separator: 1500 → `1500`, 0.5 → de `0,5`,
/// en `0.5`. For showing how a typed amount was read, where „1.500“ would
/// leave open whether it means 1500 or 1.5.
String formatPlainAmount(double value, Locale locale) =>
    _formatAmount(value, locale, '');

String _formatAmount(double value, Locale locale, String groupSeparator) {
  final fixed = value.abs().toStringAsFixed(6);
  final point = fixed.indexOf('.');
  final whole = fixed.substring(0, point);
  final fraction = fixed.substring(point + 1).replaceFirst(RegExp(r'0+$'), '');
  final grouped = StringBuffer();
  for (var i = 0; i < whole.length; i++) {
    if (i > 0 && (whole.length - i) % 3 == 0) grouped.write(groupSeparator);
    grouped.write(whole[i]);
  }
  final sign = value < 0 && (whole != '0' || fraction.isNotEmpty) ? '-' : '';
  return fraction.isEmpty
      ? '$sign$grouped'
      : '$sign$grouped${_numberSymbols(locale).DECIMAL_SEP}$fraction';
}

/// Reads an amount as typed: the separators of the language, and in any
/// language also `.` and `,` as a decimal point. `null` if it is not a
/// number.
///
/// Thousands are recognized as the language writes them: a group separator
/// followed by exactly three digits after a first group without a leading
/// zero (de `1.250`, en `1,250`). Otherwise `.` and `,` are a decimal point
/// (de `1.5` and en `1,5` both give 1.5).
double? parseLocalizedAmount(String text, Locale locale) {
  final symbols = _numberSymbols(locale);
  final group = symbols.GROUP_SEP;
  final decimal = symbols.DECIMAL_SEP;
  final value = text.trim().replaceAll(' ', '');
  final grouped = RegExp(
    '^[1-9]\\d{0,2}(${RegExp.escape(group)}\\d{3})+'
    '(${RegExp.escape(decimal)}\\d+)?\$',
  );
  if (grouped.hasMatch(value)) {
    return double.parse(value.replaceAll(group, '').replaceAll(decimal, '.'));
  }
  final plain = RegExp('^\\d+([.,${RegExp.escape(decimal)}]\\d+)?\$');
  if (plain.hasMatch(value)) {
    return double.parse(value.replaceAll(decimal, '.').replaceAll(',', '.'));
  }
  return null;
}

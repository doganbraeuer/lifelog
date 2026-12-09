// The German formatting the screens used before formats.dart, copied word
// for word from the removed lib/widgets/format.dart and
// lib/model/routine_texts.dart and the month names of
// lib/model/timeline_groups.dart, so that formats_test can keep checking
// „German stays exactly the same“.
import 'package:lifelog/model/routine.dart';

/// German month names for display (without `intl`).
const monthNames = [
  'Januar',
  'Februar',
  'März',
  'April',
  'Mai',
  'Juni',
  'Juli',
  'August',
  'September',
  'Oktober',
  'November',
  'Dezember',
];

/// File size for display, e.g. `340 KB` or `2,4 MB`.
String formatSize(int bytes) {
  const kb = 1024;
  const mb = 1024 * 1024;
  if (bytes < kb) return '$bytes Bytes';
  if (bytes < mb) return '${(bytes / kb).round()} KB';
  return '${(bytes / mb).toStringAsFixed(1).replaceAll('.', ',')} MB';
}

/// Point in time in the device's local time, e.g. `03.11.2026, 19:42`.
String formatLocalTimestamp(DateTime timestamp) {
  final local = timestamp.toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(local.day)}.${two(local.month)}.${local.year}, '
      '${two(local.hour)}:${two(local.minute)}';
}

/// Time of day in the device's local time, e.g. `10:46`.
String formatLocalTime(DateTime timestamp) {
  final local = timestamp.toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(local.hour)}:${two(local.minute)}';
}

/// „Mo“ … „So“.
const weekdayLabels = {
  Weekday.mon: 'Mo',
  Weekday.tue: 'Di',
  Weekday.wed: 'Mi',
  Weekday.thu: 'Do',
  Weekday.fri: 'Fr',
  Weekday.sat: 'Sa',
  Weekday.sun: 'So',
};

/// An amount in German notation: 1250 → „1.250“, 0.5 → „0,5“, 2 → „2“. At
/// most 6 decimal places, like the backend's rounding.
String formatAmount(double value) {
  final fixed = value.abs().toStringAsFixed(6);
  final point = fixed.indexOf('.');
  final whole = fixed.substring(0, point);
  final fraction = fixed.substring(point + 1).replaceFirst(RegExp(r'0+$'), '');
  final grouped = StringBuffer();
  for (var i = 0; i < whole.length; i++) {
    if (i > 0 && (whole.length - i) % 3 == 0) grouped.write('.');
    grouped.write(whole[i]);
  }
  final sign = value < 0 && (whole != '0' || fraction.isNotEmpty) ? '-' : '';
  return fraction.isEmpty ? '$sign$grouped' : '$sign$grouped,$fraction';
}

final _plainNumber = RegExp(r'^\d+([.,]\d+)?$');
final _germanGrouped = RegExp(r'^[1-9]\d{0,2}(\.\d{3})+(,\d+)?$');

/// Reads an amount as typed in German or English: „2“, „0,5“, „0.5“,
/// „1.250“ (thousands), „1.250,5“. `null` if it is not a number.
double? parseAmount(String text) {
  final value = text.trim().replaceAll(' ', '');
  if (_germanGrouped.hasMatch(value)) {
    return double.parse(value.replaceAll('.', '').replaceAll(',', '.'));
  }
  if (_plainNumber.hasMatch(value)) {
    return double.parse(value.replaceAll(',', '.'));
  }
  return null;
}

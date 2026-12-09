// The German formatting the screens used before formats.dart, copied word
// for word from the removed lib/widgets/format.dart and the month names of
// lib/model/timeline_groups.dart, so that formats_test can keep checking
// „German stays exactly the same“.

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

// Amounts in German notation for the amount fields of the routines, until
// these read and write them in the app's language (part C of i18n PR 4).
// Everything else about routines is in lib/l10n/routine_texts.dart.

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
///
/// A point followed by exactly three digits after a first group without a
/// leading zero is a thousands separator, as written in German („1.250 ml“);
/// otherwise a point is a decimal point („0.5“, „1.25“).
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

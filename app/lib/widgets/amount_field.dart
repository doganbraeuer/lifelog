import 'package:flutter/material.dart';

import '../l10n/app_language.dart';
import '../l10n/formats.dart';
import '../l10n/l10n.dart';
import '../l10n/language_rules.dart';

// The field for an amount, shared by the routine form, „Zusätzlich
// eintragen“ and the occurrence sheet: the number is written and read in
// the app's language, checked like in the backend, and while it contains a
// „.“ or „,“ the field shows how it is read.

/// The largest amount (docs/API.md 3.16 "Limits and validation").
const maxAmount = 100000;

/// Why a typed amount cannot be saved.
enum AmountProblem {
  /// Empty or not a number.
  notANumber,

  /// 0, or more than [maxAmount].
  outOfRange;

  String text(AppLocalizations l) => switch (this) {
    notANumber => l.amountInvalid,
    // The same rule and text as the backend.
    outOfRange => l.errorFieldAmount,
  };
}

/// The text of an [AmountField].
///
/// „1.250“ is 1250 in German and 1.25 in English, so the text only means
/// something together with the language it was written in. If the app's
/// language changes while the field is open, the field reads the number in
/// the old language and writes it in the new one.
class AmountController extends TextEditingController {
  /// Starts with [_start], or empty.
  AmountController([this._start]);

  final double? _start;

  /// The language of the text; `null` until the field is shown.
  Locale? _locale;

  void _useLocale(Locale locale) {
    final old = _locale;
    if (old == locale) return;
    final number = old == null ? _start : parseLocalizedAmount(text, old);
    _locale = locale;
    if (number == null) return; // empty, or not a number: stays as typed
    final written = formatLocalizedAmount(number, locale);
    value = TextEditingValue(
      text: written,
      selection: TextSelection.collapsed(offset: written.length),
    );
  }

  double? get _number => switch (_locale) {
    final locale? => parseLocalizedAmount(text, locale),
    null => _start,
  };

  /// What is wrong with the text; `null` if it can be saved.
  AmountProblem? get problem => switch (_number) {
    null => AmountProblem.notANumber,
    final number when !(number > 0) || number > maxAmount =>
      AmountProblem.outOfRange,
    _ => null,
  };

  /// The amount; `null` if there is a [problem].
  double? get amount => problem == null ? _number : null;

  /// How the text is read, „= 1500 ml“: without a thousands separator, so
  /// that a „.“ or „,“ meant differently is noticed before saving. `null`
  /// if there is neither in the text, or a [problem].
  String? reading(AppLocalizations l, String? unit) {
    final amount = this.amount;
    if (amount == null || !text.contains(RegExp('[.,]'))) return null;
    final number = formatPlainAmount(amount, l.locale);
    final typedUnit = unit?.trim() ?? '';
    return l.amountReading(
      typedUnit.isEmpty
          ? number
          : l.amountWithUnit(number, unitFor(amount, typedUnit, l.locale)),
    );
  }
}

/// A number field for an amount, with [AmountController.reading] below it,
/// above the help text of the [decoration] if there is one. An error in the
/// [decoration] hides both.
class AmountField extends StatefulWidget {
  const AmountField({
    super.key,
    this.fieldKey,
    required this.controller,
    required this.decoration,
    this.unit,
    this.enabled = true,
    this.autofocus = false,
    this.textInputAction,
    this.onChanged,
    this.onSubmitted,
  });

  /// The key of the text field itself.
  final Key? fieldKey;

  final AmountController controller;
  final InputDecoration decoration;

  /// The unit shown in the reading, as typed; may be empty.
  final String? unit;

  final bool enabled;
  final bool autofocus;
  final TextInputAction? textInputAction;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;

  @override
  State<AmountField> createState() => _AmountFieldState();
}

class _AmountFieldState extends State<AmountField> {
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    widget.controller._useLocale(context.appLocale);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.controller,
    builder: (context, _) {
      final help = [
        ?widget.controller.reading(context.l10n, widget.unit),
        ?widget.decoration.helperText,
      ];
      return TextField(
        key: widget.fieldKey,
        controller: widget.controller,
        autofocus: widget.autofocus,
        enabled: widget.enabled,
        style: Theme.of(context).textTheme.titleLarge,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        textInputAction: widget.textInputAction,
        onChanged: widget.onChanged,
        onSubmitted: widget.onSubmitted,
        decoration: widget.decoration.copyWith(
          helperText: help.isEmpty ? null : help.join('\n'),
          helperMaxLines: 4,
        ),
      );
    },
  );
}

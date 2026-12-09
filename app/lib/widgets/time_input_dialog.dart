import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../l10n/l10n.dart';

/// Asks for a time of day in [TimeInputDialog], starting with [initial]
/// ("HH:MM"). Returns the new time as "HH:MM", or `null` after
/// „Abbrechen“.
Future<String?> showTimeInput(
  BuildContext context, {
  required String initial,
}) => showDialog<String>(
  context: context,
  builder: (_) => TimeInputDialog(initial: initial),
);

/// Dialog with two large fields „Stunde“ and „Minute“ instead of the
/// Material time picker: a number keyboard, the content is selected when a
/// field gets the focus (typing replaces it), a complete hour (two digits,
/// or a single 3 to 9) moves on to the minutes, and „OK“ only accepts
/// 00–23 and 00–59.
class TimeInputDialog extends StatefulWidget {
  const TimeInputDialog({super.key, required this.initial});

  /// Starting value, "HH:MM".
  final String initial;

  @override
  State<TimeInputDialog> createState() => _TimeInputDialogState();
}

class _TimeInputDialogState extends State<TimeInputDialog> {
  late final _hour = TextEditingController(
    text: widget.initial.split(':').first,
  );
  late final _minute = TextEditingController(
    text: widget.initial.split(':').last,
  );
  final _hourFocus = FocusNode();
  final _minuteFocus = FocusNode();

  /// After a tap on „OK“ an empty field shows an error too.
  var _confirmed = false;

  @override
  void initState() {
    super.initState();
    _hourFocus.addListener(() {
      if (_hourFocus.hasFocus) _selectAll(_hour);
    });
    _minuteFocus.addListener(() {
      if (_minuteFocus.hasFocus) _selectAll(_minute);
    });
  }

  @override
  void dispose() {
    _hour.dispose();
    _minute.dispose();
    _hourFocus.dispose();
    _minuteFocus.dispose();
    super.dispose();
  }

  void _selectAll(TextEditingController controller) => controller.selection =
      TextSelection(baseOffset: 0, extentOffset: controller.text.length);

  /// The number in [text] if it is one or two digits from 0 to [max].
  static int? _parse(String text, int max) {
    final value = int.tryParse(text);
    return value != null && value <= max ? value : null;
  }

  String? _error(String text, int max) {
    if (text.isEmpty) return _confirmed ? context.l10n.timeMissing : null;
    return _parse(text, max) == null ? context.l10n.timeRange(max) : null;
  }

  void _hourChanged(String text) {
    setState(() {});
    // On to the minutes when the hour is complete: two digits of a valid
    // hour, or a single 3 to 9 (no valid hour starts with it). After 0, 1
    // or 2 a second digit may follow.
    final hour = _parse(text, 23);
    if (hour != null && (text.length == 2 || hour >= 3)) {
      _minuteFocus.requestFocus();
    }
  }

  void _confirm() {
    final hour = _parse(_hour.text, 23);
    final minute = _parse(_minute.text, 59);
    if (hour == null || minute == null) {
      setState(() => _confirmed = true);
      return;
    }
    String two(int n) => n.toString().padLeft(2, '0');
    Navigator.of(context).pop('${two(hour)}:${two(minute)}');
  }

  Widget _field({
    required String part,
    required String label,
    required TextEditingController controller,
    required FocusNode focusNode,
    required int max,
    required bool first,
  }) {
    return SizedBox(
      width: 104,
      child: TextField(
        key: ValueKey('time-$part'),
        controller: controller,
        focusNode: focusNode,
        autofocus: first,
        keyboardType: TextInputType.number,
        textInputAction: first ? TextInputAction.next : TextInputAction.done,
        inputFormatters: [
          FilteringTextInputFormatter.digitsOnly,
          LengthLimitingTextInputFormatter(2),
        ],
        textAlign: TextAlign.center,
        style: Theme.of(context).textTheme.displaySmall,
        decoration: InputDecoration(
          labelText: label,
          errorText: _error(controller.text, max),
          border: const OutlineInputBorder(),
        ),
        // A tap first puts the cursor where the finger was; select
        // everything again after that.
        onTap: () => _selectAll(controller),
        onChanged: first ? _hourChanged : (_) => setState(() {}),
        onSubmitted: (_) => first ? _minuteFocus.requestFocus() : _confirm(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(context.l10n.timeTitle),
      content: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _field(
            part: 'hour',
            label: context.l10n.timeHour,
            controller: _hour,
            focusNode: _hourFocus,
            max: 23,
            first: true,
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
            child: Text(':', style: Theme.of(context).textTheme.displaySmall),
          ),
          _field(
            part: 'minute',
            label: context.l10n.timeMinute,
            controller: _minute,
            focusNode: _minuteFocus,
            max: 59,
            first: false,
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(context.l10n.commonCancel),
        ),
        FilledButton(onPressed: _confirm, child: Text(context.l10n.commonOk)),
      ],
    );
  }
}

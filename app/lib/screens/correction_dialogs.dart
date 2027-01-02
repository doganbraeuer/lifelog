// Dialogs for correcting single fields of an entry.
//
// Every dialog returns `null` if the user cancels. Otherwise it returns
// the new value; the entry screen checks before saving whether anything
// really changed.

import 'package:flutter/material.dart';

import '../l10n/formats.dart';
import '../l10n/l10n.dart';
import '../model/plain_date.dart';
import '../model/entry.dart';
import '../model/entry_patch.dart';
import '../module/module_catalog.dart';

// ---------------------------------------------------------------------------
// Type
// ---------------------------------------------------------------------------

/// Choose the type from a dropdown. The choices are the types of the
/// module [moduleId] from the module catalog.
Future<String?> showTypeDialog(
  BuildContext context, {
  required String moduleId,
  required String current,
  required Correction? correction,
}) => showDialog<String>(
  context: context,
  builder: (_) => _TypeDialog(
    moduleId: moduleId,
    current: current,
    recognized: correction?.recognized,
  ),
);

class _TypeDialog extends StatefulWidget {
  const _TypeDialog({
    required this.moduleId,
    required this.current,
    required this.recognized,
  });

  final String moduleId;
  final String current;

  /// Originally recognized type, only set if the type was corrected.
  final String? recognized;

  @override
  State<_TypeDialog> createState() => _TypeDialogState();
}

class _TypeDialogState extends State<_TypeDialog> {
  late String _selection = widget.current;

  @override
  Widget build(BuildContext context) {
    final catalog = ModuleCatalog.of(context);
    // The current type stays selectable even if the module does not know it
    // (any more), e.g. for data from a newer backend.
    final types = {
      for (final t in catalog.types(widget.moduleId)) t.id,
      widget.current,
    };
    final l = context.l10n;
    String name(String type) {
      final typeName = catalog.typeName(l, widget.moduleId, type);
      return type == widget.recognized
          ? l.correctionDetected(typeName)
          : typeName;
    }

    return AlertDialog(
      title: Text(l.correctionType),
      // As wide as the dialog, not as the longest type: with large text
      // „Laborbefund (erkannt)“ is wider than a small phone's dialog. The
      // field shows one line, the open list each type in full.
      content: DropdownButtonFormField<String>(
        initialValue: _selection,
        isExpanded: true,
        itemHeight: null,
        decoration: InputDecoration(labelText: l.entryFieldType),
        selectedItemBuilder: (context) => [
          for (final type in types)
            Text(name(type), maxLines: 1, overflow: TextOverflow.ellipsis),
        ],
        items: [
          for (final type in types)
            DropdownMenuItem(value: type, child: Text(name(type))),
        ],
        onChanged: (type) => setState(() => _selection = type ?? _selection),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(l.commonCancel),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, _selection),
          child: Text(l.commonSave),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Document date
// ---------------------------------------------------------------------------

/// Choice: pick a date, remove the date or restore the recognized date.
/// `Value(null)` means: no date.
Future<Value<PlainDate?>?> showDocumentDateDialog(
  BuildContext context, {
  required PlainDate? current,
  required Correction? correction,
}) async {
  final recognized = correction == null
      ? null
      : Value(
          correction.recognized == null
              ? null
              : PlainDate.tryParse(correction.recognized!),
        );

  final action = await showModalBottomSheet<_DateAction>(
    context: context,
    showDragHandle: true,
    // As high as it needs and no higher than the screen; then it scrolls.
    isScrollControlled: true,
    useSafeArea: true,
    builder: (context) {
      final l = context.l10n;
      return SingleChildScrollView(
        child: SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: const Icon(Icons.calendar_month_outlined),
                title: Text(l.correctionPickDate),
                onTap: () => Navigator.pop(context, _DateAction.pick),
              ),
              if (current != null)
                ListTile(
                  leading: const Icon(Icons.event_busy_outlined),
                  title: Text(l.correctionRemoveDate),
                  onTap: () => Navigator.pop(context, _DateAction.remove),
                ),
              if (recognized != null)
                ListTile(
                  leading: const Icon(Icons.undo),
                  title: Text(switch (recognized.value) {
                    final date? => l.correctionRestoreDate(
                      formatDate(date, context.appLocale),
                    ),
                    null => l.correctionRestoreNoDate,
                  }),
                  onTap: () => Navigator.pop(context, _DateAction.restore),
                ),
            ],
          ),
        ),
      );
    },
  );
  if (action == null || !context.mounted) return null;

  switch (action) {
    case _DateAction.remove:
      return const Value(null);
    case _DateAction.restore:
      return recognized;
    case _DateAction.pick:
      final chosen = await showDatePicker(
        context: context,
        initialDate: initialPickerDate(current, DateTime.now()),
        firstDate: firstPickerDate,
        lastDate: lastPickerDate,
        helpText: context.l10n.correctionPickDocumentDate,
      );
      // Only take year, month and day, no time zone (see PlainDate).
      return chosen == null ? null : Value(PlainDate.fromDateTime(chosen));
  }
}

enum _DateAction { pick, remove, restore }

/// Range of the date picker.
final firstPickerDate = DateTime(1900);
final lastPickerDate = DateTime(2100, 12, 31);

/// Initial date of the date picker: the current document date, else today.
///
/// `showDatePicker` fails with an assertion if `initialDate` lies outside
/// `firstDate` to `lastDate`. But a wrongly recognized year (e.g. 1026
/// instead of 2026) is exactly what one wants to correct.
/// If the date lies outside, the picker therefore starts at [today].
DateTime initialPickerDate(PlainDate? current, DateTime today) {
  final date = current?.toDateTime();
  if (date == null ||
      date.isBefore(firstPickerDate) ||
      date.isAfter(lastPickerDate)) {
    return today;
  }
  return date;
}

// ---------------------------------------------------------------------------
// Issuer
// ---------------------------------------------------------------------------

/// Edit the issuer. An empty field removes the issuer (`Value(null)`).
Future<Value<String?>?> showIssuerDialog(
  BuildContext context, {
  required String? current,
  required Correction? correction,
}) => showDialog<Value<String?>>(
  context: context,
  builder: (_) => _IssuerDialog(current: current, correction: correction),
);

class _IssuerDialog extends StatefulWidget {
  const _IssuerDialog({required this.current, required this.correction});

  final String? current;
  final Correction? correction;

  @override
  State<_IssuerDialog> createState() => _IssuerDialogState();
}

class _IssuerDialogState extends State<_IssuerDialog> {
  late final _field = TextEditingController(text: widget.current ?? '');

  @override
  void dispose() {
    _field.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final correction = widget.correction;
    final l = context.l10n;
    return AlertDialog(
      scrollable: true, // large text, above the keyboard
      title: Text(l.correctionIssuer),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _DialogTextField(
            controller: _field,
            label: l.entryFieldIssuer,
            help: l.correctionIssuerHelp,
            clearTooltip: l.correctionClearIssuer,
          ),
          if (correction != null)
            _UseRecognized(
              recognized: correction.recognized,
              accept: () => _field.text = correction.recognized ?? '',
            ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(l.commonCancel),
        ),
        FilledButton(
          onPressed: () {
            final text = _field.text.trim();
            Navigator.pop(context, Value(text.isEmpty ? null : text));
          },
          child: Text(l.commonSave),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Fact (value and unit)
// ---------------------------------------------------------------------------

/// Edit the value and unit of a fact. Returns only the fields that changed,
/// or `null` if nothing changed.
Future<FactPatch?> showFactDialog(
  BuildContext context, {
  required Fact fact,
  required Correction? valueCorrection,
  required Correction? unitCorrection,
}) => showDialog<FactPatch>(
  context: context,
  builder: (_) => _FactDialog(
    fact: fact,
    valueCorrection: valueCorrection,
    unitCorrection: unitCorrection,
  ),
);

class _FactDialog extends StatefulWidget {
  const _FactDialog({
    required this.fact,
    required this.valueCorrection,
    required this.unitCorrection,
  });

  final Fact fact;
  final Correction? valueCorrection;
  final Correction? unitCorrection;

  @override
  State<_FactDialog> createState() => _FactDialogState();
}

class _FactDialogState extends State<_FactDialog> {
  late final _value = TextEditingController(text: widget.fact.value);
  late final _unit = TextEditingController(text: widget.fact.unit ?? '');

  /// „Speichern“ with an empty value: the field says so.
  var _valueEmpty = false;

  @override
  void dispose() {
    _value.dispose();
    _unit.dispose();
    super.dispose();
  }

  void _save() {
    final value = _value.text.trim();
    if (value.isEmpty) {
      setState(() => _valueEmpty = true);
      return;
    }
    final unitText = _unit.text.trim();
    final unit = unitText.isEmpty ? null : unitText;

    final valueChanged = value != widget.fact.value;
    final unitChanged = unit != widget.fact.unit;
    Navigator.pop(
      context,
      valueChanged || unitChanged
          ? FactPatch(
              widget.fact.id,
              value: valueChanged ? value : null,
              unit: unitChanged ? Value(unit) : null,
            )
          : null,
    );
  }

  @override
  Widget build(BuildContext context) {
    final valueCorrection = widget.valueCorrection;
    final unitCorrection = widget.unitCorrection;
    final l = context.l10n;
    return AlertDialog(
      scrollable: true, // large text, above the keyboard
      title: Text(l.correctionFact(widget.fact.name)),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _DialogTextField(
            controller: _value,
            label: l.correctionValue,
            error: _valueEmpty ? l.errorFieldFactValueEmpty : null,
            help: l.correctionValueHelp,
            clearTooltip: l.correctionClearValue,
          ),
          // Not if no value was recognized: a fact cannot be set to "".
          if (valueCorrection?.recognized case final recognized?
              when recognized.isNotEmpty)
            _UseRecognized(
              recognized: recognized,
              accept: () => _value.text = recognized,
            ),
          const SizedBox(height: 16),
          _DialogTextField(
            controller: _unit,
            label: l.correctionUnit,
            help: l.correctionUnitHelp,
            clearTooltip: l.correctionClearUnit,
          ),
          if (unitCorrection != null)
            _UseRecognized(
              recognized: unitCorrection.recognized,
              accept: () => _unit.text = unitCorrection.recognized ?? '',
            ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(l.commonCancel),
        ),
        FilledButton(onPressed: _save, child: Text(l.commonSave)),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Building blocks
// ---------------------------------------------------------------------------

/// Text field with a button to clear it.
class _DialogTextField extends StatelessWidget {
  const _DialogTextField({
    required this.controller,
    required this.label,
    required this.clearTooltip,
    this.help,
    this.error,
  });

  final TextEditingController controller;
  final String label;

  /// Tooltip of the clear button, e.g. „Wert leeren“: a sentence of its own
  /// per field, as other languages cannot always put the label in.
  final String clearTooltip;
  final String? help;
  final String? error;

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: controller,
      autofocus: false,
      decoration: InputDecoration(
        labelText: label,
        helperText: help,
        helperMaxLines: 2,
        errorText: error,
        suffixIcon: IconButton(
          icon: const Icon(Icons.clear),
          tooltip: clearTooltip,
          onPressed: controller.clear,
        ),
      ),
    );
  }
}

/// Button that puts the originally recognized value into the field.
class _UseRecognized extends StatelessWidget {
  const _UseRecognized({required this.recognized, required this.accept});

  final String? recognized;
  final VoidCallback accept;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return TextButton.icon(
      onPressed: accept,
      icon: const Icon(Icons.undo, size: 18),
      label: Text(switch (recognized) {
        final value? => l.correctionUseDetected(value),
        null => l.correctionUseDetectedEmpty,
      }),
    );
  }
}

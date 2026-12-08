import 'package:flutter/material.dart';

import '../api/api_client.dart';
import '../api/api_exception.dart';
import '../l10n/error_texts.dart';
import '../l10n/l10n.dart';
import '../l10n/routine_labels.dart';
import '../l10n/routine_texts.dart';
import '../model/plain_date.dart';
import '../model/routine.dart';
import '../model/routine_texts.dart';
import '../routines/log_occurrence.dart';
import 'routine_actions.dart';

/// One occurrence („Termin“) in a bottom sheet with large buttons: „Ja,
/// erledigt“, „Nein, ausgelassen“ and, for a routine with an amount, the
/// amount actually taken. Opened by „Andere Menge“, by a reminder and from
/// the routine's detail.
///
/// Returns a [LogResult] once something was logged (or the occurrence
/// turned out to be logged already), `null` if the sheet was closed.
Future<LogResult?> showOccurrenceSheet(
  BuildContext context, {
  required ApiClient api,
  required Routine routine,
  required Occurrence occurrence,
  required PlainDate today,
  LogSource source = LogSource.manual,
  bool focusAmount = false,
}) => showModalBottomSheet<LogResult>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  showDragHandle: true,
  builder: (_) => OccurrenceSheet(
    api: api,
    routine: routine,
    occurrence: occurrence,
    today: today,
    source: source,
    focusAmount: focusAmount,
  ),
);

class OccurrenceSheet extends StatefulWidget {
  const OccurrenceSheet({
    super.key,
    required this.api,
    required this.routine,
    required this.occurrence,
    required this.today,
    this.source = LogSource.manual,
    this.focusAmount = false,
  });

  final ApiClient api;
  final Routine routine;
  final Occurrence occurrence;

  /// Today in the user's time zone, from the backend.
  final PlainDate today;

  /// `notification` when a reminder opened the sheet (3.16 "Logs").
  final LogSource source;

  /// Put the cursor into the amount field („Andere Menge“).
  final bool focusAmount;

  @override
  State<OccurrenceSheet> createState() => _OccurrenceSheetState();
}

class _OccurrenceSheetState extends State<OccurrenceSheet> {
  late final _amount = TextEditingController(
    text: widget.routine.amount == null
        ? ''
        : formatAmount(widget.routine.amount!),
  );
  var _busy = false;
  String? _error;

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  Future<void> _send(LogStatus status, {double? amount}) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final result = await logOccurrence(
        widget.api,
        routineId: widget.routine.id,
        dueAt: widget.occurrence.dueAt,
        status: status,
        source: widget.source,
        amount: amount,
      );
      if (mounted) Navigator.pop(context, result);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = errorText(context.l10n, e);
      });
    }
  }

  void _saveAmount() {
    final amount = parseAmount(_amount.text);
    if (amount == null) {
      setState(() => _error = context.l10n.amountInvalid);
      return;
    }
    if (!(amount > 0) || amount > 100000) {
      // The same rule and text as the backend (3.16).
      setState(() => _error = context.l10n.errorFieldAmount);
      return;
    }
    _send(LogStatus.done, amount: amount);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = context.l10n;
    final routine = widget.routine;
    final occurrence = widget.occurrence;
    final open = occurrence.isOpen;
    final overdue = occurrence.isOverdue(DateTime.now().toUtc());
    final when = occurrenceWhen(l10n, occurrence, widget.today);
    return Padding(
      padding: EdgeInsets.fromLTRB(
        24,
        0,
        24,
        24 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(routine.name, style: theme.textTheme.headlineSmall),
          const SizedBox(height: 4),
          Text(
            open && overdue
                ? l10n.occurrenceDueOpen(when)
                : l10n.occurrenceDue(when),
            style: theme.textTheme.titleMedium,
          ),
          if (routine.amount != null)
            Text(
              l10n.routineAmountLine(
                amountWithUnit(l10n, routine.amount!, routine.unit),
              ),
              style: theme.textTheme.bodyLarge,
            ),
          const SizedBox(height: 20),
          if (!open) ...[
            Text(
              l10n.occurrenceAlreadyRecorded(occurrence.status.label(l10n)),
              style: theme.textTheme.titleMedium,
            ),
            const SizedBox(height: 16),
            OutlinedButton(
              style: largeOutlined(context),
              onPressed: () => Navigator.pop(context),
              child: Text(l10n.commonClose),
            ),
          ] else ...[
            if (routine.amount != null) ...[
              TextField(
                key: const ValueKey('occurrence-amount'),
                controller: _amount,
                autofocus: widget.focusAmount,
                enabled: !_busy,
                style: theme.textTheme.titleLarge,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => _saveAmount(),
                decoration: InputDecoration(
                  labelText: l10n.routineOtherAmount,
                  suffixText: routine.unit,
                  border: const OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              FilledButton.tonal(
                style: FilledButton.styleFrom(
                  minimumSize: largeButtonSize,
                  textStyle: theme.textTheme.titleMedium,
                ),
                onPressed: _busy ? null : _saveAmount,
                child: Text(l10n.occurrenceSaveAmount),
              ),
              const SizedBox(height: 20),
            ],
            FilledButton(
              style: largeFilled(context),
              onPressed: _busy ? null : () => _send(LogStatus.done),
              child: Text(l10n.occurrenceYesDone),
            ),
            const SizedBox(height: 12),
            OutlinedButton(
              style: largeOutlined(context),
              onPressed: _busy ? null : () => _send(LogStatus.skipped),
              child: Text(l10n.occurrenceNoSkipped),
            ),
          ],
          if (_error case final error?) ...[
            const SizedBox(height: 12),
            Text(
              error,
              style: theme.textTheme.bodyLarge?.copyWith(
                color: theme.colorScheme.error,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

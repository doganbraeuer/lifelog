import 'package:flutter/material.dart';

import '../api/api_client.dart';
import '../api/api_exception.dart';
import '../l10n/error_texts.dart';
import '../l10n/l10n.dart';
import '../l10n/routine_labels.dart';
import '../l10n/routine_texts.dart';
import '../model/plain_date.dart';
import '../model/routine.dart';
import '../reminders/routine_sync.dart';
import '../routines/log_occurrence.dart';
import '../widgets/amount_field.dart';
import '../widgets/navigation.dart';
import 'routine_actions.dart';

/// One occurrence („Termin“) in a bottom sheet with large buttons: „Ja,
/// erledigt“, „Nein, ausgelassen“ and, for a routine with an amount, the
/// amount actually taken. Opened by „Andere Menge“, by a reminder and from
/// the routine's detail.
///
/// [onLogged] gets the [LogResult] once something was logged (or the
/// occurrence turned out to be logged already), also if the sheet was closed
/// before the answer came. An error that comes so late goes to
/// [onLateError]; otherwise the sheet shows it itself.
Future<void> showOccurrenceSheet(
  BuildContext context, {
  required ApiClient api,
  required Routine routine,
  required Occurrence occurrence,
  required PlainDate today,
  required void Function(LogResult result) onLogged,
  required void Function(ApiException error) onLateError,
  LogSource source = LogSource.manual,
  bool focusAmount = false,
}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  showDragHandle: true,
  builder: (_) => OccurrenceSheet(
    api: api,
    routine: routine,
    occurrence: occurrence,
    today: today,
    onLogged: onLogged,
    onLateError: onLateError,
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
    required this.onLogged,
    required this.onLateError,
    this.source = LogSource.manual,
    this.focusAmount = false,
  });

  final ApiClient api;
  final Routine routine;
  final Occurrence occurrence;

  /// Today in the user's time zone, from the backend.
  final PlainDate today;

  /// See [showOccurrenceSheet].
  final void Function(LogResult result) onLogged;
  final void Function(ApiException error) onLateError;

  /// `notification` when a reminder opened the sheet (3.16 "Logs").
  final LogSource source;

  /// Put the cursor into the amount field („Andere Menge“).
  final bool focusAmount;

  @override
  State<OccurrenceSheet> createState() => _OccurrenceSheetState();
}

class _OccurrenceSheetState extends State<OccurrenceSheet> {
  late final _amount = AmountController(widget.routine.amount);
  var _busy = false;
  String? _error;
  final _errorKey = GlobalKey();

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  Future<void> _send(LogStatus status, {double? amount}) async {
    final sync = RoutineSyncScope.maybeOf(context);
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
      // At once, not only with the next plan: an alarm may be ringing.
      sync?.cancelReminderOf(widget.routine.id, widget.occurrence.dueAt);
      if (mounted) closePage(context);
      widget.onLogged(result);
    } on ApiException catch (e) {
      if (mounted && isPageOpen(context)) {
        _showError(errorText(context.l10n, e));
      } else {
        widget.onLateError(e);
      }
    }
  }

  /// The error is at the end of the sheet: with large text it can be out of
  /// sight, so the sheet scrolls to it.
  void _showError(String error) {
    setState(() {
      _busy = false;
      _error = error;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_errorKey.currentContext case final context?) {
        Scrollable.ensureVisible(context);
      }
    });
  }

  void _saveAmount() {
    if (_amount.problem case final problem?) {
      _showError(problem.text(context.l10n));
      return;
    }
    _send(LogStatus.done, amount: _amount.amount);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = context.l10n;
    final routine = widget.routine;
    final occurrence = widget.occurrence;
    final paused = occurrence.status == OccurrenceStatus.paused;
    final overdue = occurrence.isOverdue(DateTime.now().toUtc());
    final when = occurrenceWhen(l10n, occurrence, widget.today);
    // The keyboard's padding is outside of the scroll view, which therefore
    // ends above the keyboard and shows the field and every button.
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(routine.name, style: theme.textTheme.headlineSmall),
            const SizedBox(height: 4),
            Text(
              overdue ? l10n.occurrenceDueOpen(when) : l10n.occurrenceDue(when),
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
            if (!occurrence.isOpen && !paused) ...[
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
              if (paused) ...[
                Text(l10n.occurrencePaused, style: theme.textTheme.titleMedium),
                const SizedBox(height: 16),
              ],
              if (routine.amount != null) ...[
                AmountField(
                  fieldKey: const ValueKey('occurrence-amount'),
                  controller: _amount,
                  unit: routine.unit,
                  autofocus: widget.focusAmount,
                  enabled: !_busy,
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
                key: _errorKey,
                style: theme.textTheme.bodyLarge?.copyWith(
                  color: theme.colorScheme.error,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

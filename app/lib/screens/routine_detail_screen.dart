import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../api/api_client.dart';
import '../api/api_exception.dart';
import '../l10n/error_texts.dart';
import '../l10n/formats.dart';
import '../l10n/l10n.dart';
import '../l10n/language_rules.dart';
import '../l10n/routine_labels.dart';
import '../l10n/routine_texts.dart';
import '../model/plain_date.dart';
import '../model/routine.dart';
import '../widgets/amount_field.dart';
import '../widgets/error_view.dart';
import '../widgets/navigation.dart';
import 'occurrence_sheet.dart';
import 'routine_actions.dart';
import 'routine_form_screen.dart';

/// One routine: plan, progress (today, week, period), the occurrences of
/// the next days, the history, and the actions „Pausieren“/„Fortsetzen“,
/// „Bearbeiten“ and „Löschen“.
///
/// Returns `true` if the routine was deleted.
class RoutineDetailScreen extends StatefulWidget {
  const RoutineDetailScreen({
    super.key,
    required this.api,
    required this.routineId,
    required this.moduleId,
    this.onChanged,
    this.onLateAnswer,
  });

  final ApiClient api;
  final String routineId;
  final String moduleId;

  /// After every change, e.g. to plan the reminders again.
  final VoidCallback? onChanged;

  /// The answer to a change came after the user had left the page
  /// („Zurück“), with the message this page would have shown (`null`: none).
  /// Whoever opened the page shows it and loads its list again. [onChanged]
  /// comes first.
  final ValueChanged<String?>? onLateAnswer;

  @override
  State<RoutineDetailScreen> createState() => _RoutineDetailScreenState();
}

class _RoutineDetailScreenState extends State<RoutineDetailScreen> {
  Routine? _routine;
  OccurrenceList? _occurrences;
  List<RoutineLog>? _logs;
  ApiException? _error;

  /// A change of the routine is on its way. A tap on a reminder leaves the
  /// page open until its answer is here.
  bool get _busy => _busyNow;
  var _busyNow = false;
  set _busy(bool busy) {
    _busyNow = busy;
    setPageSaving(context, busy);
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final routine = await widget.api.getRoutine(widget.routineId);
      final occurrences = await widget.api.listOccurrences(
        module: widget.moduleId,
      );
      final logs = await widget.api.listRoutineLogs(widget.routineId);
      if (!mounted) return;
      setState(() {
        _routine = routine;
        _occurrences = occurrences;
        _logs = logs;
      });
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  PlainDate get _today => _occurrences!.from;

  void _show(String message, {SnackBarAction? action}) =>
      showRoutineSnackBar(context, message, action: action);

  /// Whether the user is still on this page. After „Zurück“ it is there
  /// until its animation is over, but nothing happens on it any more.
  bool get _open => mounted && isPageOpen(context);

  /// Runs an action, says [done] and reloads; errors show their text.
  Future<void> _run(Future<void> Function() action, {String? done}) async {
    final l10n = context.l10n;
    setState(() => _busy = true);
    String? message;
    try {
      await action();
      message = done;
      widget.onChanged?.call();
    } on ApiException catch (e) {
      message = errorText(l10n, e);
    }
    if (mounted) setState(() => _busy = false);
    _answered(message);
  }

  /// After the answer to a change: says [message] and loads again, here or,
  /// if this page was closed before, on the page below.
  void _answered(String? message) {
    if (!_open) {
      widget.onLateAnswer?.call(message);
      return;
    }
    if (message != null) _show(message);
    _load();
  }

  Future<bool> _confirm({
    required String title,
    required String content,
    required String action,
  }) async {
    final theme = Theme.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(content, style: theme.textTheme.bodyLarge),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(context.l10n.commonCancel),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: theme.colorScheme.error,
              foregroundColor: theme.colorScheme.onError,
            ),
            onPressed: () => Navigator.pop(context, true),
            child: Text(action),
          ),
        ],
      ),
    );
    return confirmed == true;
  }

  Future<void> _pause(Routine routine) async {
    final today = _today;
    final choice = await showDialog<_PauseChoice>(
      context: context,
      builder: (context) => SimpleDialog(
        title: Text(context.l10n.routinePauseTitle),
        children: [
          for (final (choice, label) in [
            (_PauseChoice.untilResumed, context.l10n.routinePauseOpen),
            (_PauseChoice.week, context.l10n.routinePauseWeek),
            (_PauseChoice.date, context.l10n.routinePauseDate),
          ])
            SimpleDialogOption(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
              onPressed: () => Navigator.pop(context, choice),
              child: Text(
                label,
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
        ],
      ),
    );
    if (choice == null || !mounted) return;
    PlainDate? until;
    switch (choice) {
      case _PauseChoice.untilResumed:
        until = null;
      case _PauseChoice.week:
        // Today and the six days after it.
        until = PlainDate.fromDateTime(
          DateTime.utc(today.year, today.month, today.day + 6),
        );
      case _PauseChoice.date:
        final picked = await showDatePicker(
          context: context,
          helpText: context.l10n.routinePauseDateHelp,
          initialDate: today.toDateTime(),
          firstDate: today.toDateTime(),
          lastDate: DateTime(2099, 12, 31),
        );
        if (picked == null || !mounted) return;
        until = PlainDate.fromDateTime(picked);
    }
    await _run(
      () => widget.api.pauseRoutine(routine.id, until: until),
      done: context.l10n.routineMessagePaused(routine.name),
    );
  }

  Future<void> _resume(Routine routine) => _run(
    () => widget.api.resumeRoutine(routine.id),
    done: context.l10n.routineMessageResumed(routine.name),
  );

  Future<void> _edit(Routine routine) async {
    final l10n = context.l10n;
    final saved = await openPage<Routine>(
      context,
      RoutineFormScreen(
        api: widget.api,
        moduleId: widget.moduleId,
        today: _today,
        routine: routine,
        onLateAnswer: (saved, error) {
          if (saved != null) widget.onChanged?.call();
          _answered(error ?? l10n.routineMessageSaved);
        },
      ),
      holdsInput: true,
    );
    if (saved == null || !mounted) return;
    widget.onChanged?.call();
    _show(l10n.routineMessageSaved);
    await _load();
  }

  Future<void> _delete(Routine routine) async {
    final confirmed = await _confirm(
      title: context.l10n.routineDeleteTitle,
      content: context.l10n.routineDeleteText(routine.name),
      action: context.l10n.commonDelete,
    );
    if (!confirmed || !mounted) return;
    final l10n = context.l10n;
    setState(() => _busy = true);
    try {
      await widget.api.deleteRoutine(routine.id);
      widget.onChanged?.call();
      if (mounted && isPageOpen(context)) {
        // The list says it.
        closePage(context, true);
      } else {
        widget.onLateAnswer?.call(l10n.routineMessageDeleted(routine.name));
      }
    } on ApiException catch (e) {
      final message = errorText(l10n, e);
      if (!_open) {
        widget.onLateAnswer?.call(message);
        return;
      }
      setState(() => _busy = false);
      _show(message);
    }
  }

  /// The answer counts also after the sheet was closed.
  Future<void> _openOccurrence(Routine routine, Occurrence occurrence) {
    final l10n = context.l10n;
    return showOccurrenceSheet(
      context,
      api: widget.api,
      routine: routine,
      occurrence: occurrence,
      today: _today,
      onLogged: (result) {
        widget.onChanged?.call();
        _answered(switch (result.alreadyLogged) {
          final error? => errorText(l10n, error),
          null => null,
        });
      },
      onLateError: (error) => _answered(errorText(l10n, error)),
    );
  }

  Future<void> _takeBack(Routine routine, Occurrence occurrence) async {
    final confirmed = await _confirm(
      title: context.l10n.routineTakeBackTitle,
      content: context.l10n.routineTakeBackText(occurrence.time),
      action: context.l10n.routineTakeBack,
    );
    if (!confirmed) return;
    await _run(
      () => widget.api.deleteRoutineLog(routine.id, occurrence.logId!),
    );
  }

  Future<void> _deleteLog(Routine routine, RoutineLog log) async {
    final confirmed = await _confirm(
      title: context.l10n.routineHistoryDeleteTitle,
      content: log.dueAt == null
          ? context.l10n.routineHistoryDeleteText
          : context.l10n.routineHistoryDeleteReopens,
      action: context.l10n.commonDelete,
    );
    if (!confirmed) return;
    await _run(() => widget.api.deleteRoutineLog(routine.id, log.id));
  }

  Future<void> _extraAmount(Routine routine) async {
    final amount = await showDialog<double>(
      context: context,
      builder: (_) => _ExtraAmountDialog(routine: routine),
    );
    if (amount == null || !mounted) return;
    final l10n = context.l10n;
    await _run(
      () => widget.api.addRoutineLog(
        routine.id,
        NewRoutineLog(
          status: LogStatus.done,
          source: LogSource.manual,
          amount: amount,
        ),
      ),
      done: l10n.routineMessageExtra(
        amountWithUnit(l10n, amount, routine.unit),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final routine = _routine;
    return Scaffold(
      appBar: AppBar(
        title: Text(routine?.name ?? context.l10n.routineDetailTitle),
      ),
      body: switch ((routine, _error)) {
        (null, final ApiException error) => ErrorView(
          error: error,
          onRetry: _load,
        ),
        (null, _) => const Center(child: CircularProgressIndicator()),
        (final Routine routine, _) => _content(routine),
      },
    );
  }

  /// „04.11.2026, 08:05 · erledigt (250 ml)“, the amount only if the routine
  /// (still) has one.
  String _historyLine(Routine routine, RoutineLog log) {
    final l10n = context.l10n;
    final when = formatDateTime(log.takenAt, context.appLocale);
    final status = switch (log.status) {
      LogStatus.done => l10n.statusOccurrenceDone,
      LogStatus.skipped => l10n.statusOccurrenceSkipped,
    };
    final amount = routine.hasAmount ? log.amount : null;
    return amount == null
        ? l10n.routineHistoryLine(when, status)
        : l10n.routineHistoryLineAmount(
            when,
            status,
            amountWithUnit(l10n, amount, routine.unit),
          );
  }

  Widget _content(Routine routine) {
    final theme = Theme.of(context);
    final l10n = context.l10n;
    final locale = context.appLocale;
    final today = _today;
    final occurrences = _occurrences!.of(routine.id);
    final todays = [
      for (final o in occurrences)
        if (o.date == today) o,
    ];
    final upcoming = occurrences
        .where((o) => o.date.compareTo(today) > 0)
        .take(3)
        .toList();
    final logs = _logs ?? const <RoutineLog>[];
    final progress = routine.progress;
    // A range without an occurrence is left out: before the start and after
    // the end, or a day that is not due. The day of the period counts on when
    // the whole period is paused, only without „0 von 0“; before the start
    // that would leave just „Tag 0 von 14“, so it is left out as well.
    final ranges = [
      if (!progress.today.isEmpty)
        (
          amountToday(l10n, progress.today, routine.unit) ??
              progressToday(l10n, progress.today),
          progress.today,
        ),
      if (!progress.week.isEmpty)
        (
          amountWeek(l10n, progress.week, routine.unit) ??
              progressWeek(l10n, progress.week),
          progress.week,
        ),
    ];
    final period = switch (progress.period) {
      final p? when (p.day ?? 0) > 0 || !p.isEmpty => p,
      _ => null,
    };
    final pause = routine.shownPause(today);
    final statusLabel = switch (pause) {
      null => routine.status.label(l10n),
      RoutinePause(until: final until?) => l10n.statusRoutinePausedUntil(
        formatDate(until, locale),
      ),
      _ => l10n.statusRoutinePaused,
    };

    Widget heading(String text) => Padding(
      padding: const EdgeInsets.only(top: 24, bottom: 8),
      child: Text(text, style: theme.textTheme.titleLarge),
    );

    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          if (_error case final error?)
            Text(
              errorText(l10n, error),
              style: theme.textTheme.bodyLarge?.copyWith(
                color: theme.colorScheme.error,
              ),
            ),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Measure the padding with the label so a wrapped date
                  // gets its full height. Chip defaults to one fading line.
                  Chip(
                    padding: EdgeInsets.zero,
                    labelPadding: EdgeInsets.zero,
                    label: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      child: DefaultTextStyle(
                        style: theme.textTheme.titleMedium!,
                        child: Text(statusLabel),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    capitalize(describeSchedule(l10n, routine.schedule)),
                    style: theme.textTheme.titleMedium,
                  ),
                  if (routine.amount != null)
                    Text(
                      l10n.routineAmountLine(
                        amountWithUnit(l10n, routine.amount!, routine.unit),
                      ),
                      style: theme.textTheme.bodyLarge,
                    ),
                  Text(
                    l10n.routineStartLine(
                      formatDate(routine.startDate, locale),
                    ),
                    style: theme.textTheme.bodyLarge,
                  ),
                  Text(
                    routine.endDate == null
                        ? l10n.routineEndNone
                        : l10n.routineEndLine(
                            formatDate(routine.endDate!, locale),
                          ),
                    style: theme.textTheme.bodyLarge,
                  ),
                  // The iPhone does not ring.
                  if (routine.alarm &&
                      defaultTargetPlatform != TargetPlatform.iOS)
                    Text(l10n.routineAlarmOn, style: theme.textTheme.bodyLarge),
                ],
              ),
            ),
          ),
          if (ranges.isNotEmpty || period != null) ...[
            heading(l10n.routineProgressTitle),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final (text, counts) in ranges) ...[
                      Text(text, style: theme.textTheme.titleMedium),
                      if (counts.amountDone != null)
                        Text(
                          l10n.routineProgressCount(counts.done, counts.due),
                          style: theme.textTheme.bodyLarge,
                        ),
                      const SizedBox(height: 8),
                    ],
                    if (period != null) ...[
                      Text(
                        periodDayText(l10n, period),
                        style: theme.textTheme.titleMedium,
                      ),
                      if (!period.isEmpty)
                        Text(
                          period.skipped > 0
                              ? l10n.routineProgressCountSkipped(
                                  period.done,
                                  period.due,
                                  period.skipped,
                                )
                              : l10n.routineProgressCount(
                                  period.done,
                                  period.due,
                                ),
                          style: theme.textTheme.bodyLarge,
                        ),
                    ],
                  ],
                ),
              ),
            ),
          ],
          // Today's occurrences, then at most three after today: an hourly
          // routine has 91 in seven days, too many to read.
          heading(l10n.routineDueToday),
          if (todays.isEmpty)
            Text(l10n.routineDueTodayNone, style: theme.textTheme.bodyLarge)
          else
            Card(
              child: Column(
                children: [
                  for (final o in todays)
                    _OccurrenceRow(
                      occurrence: o,
                      today: today,
                      busy: _busy,
                      onLog: () => _openOccurrence(routine, o),
                      onTakeBack: () => _takeBack(routine, o),
                    ),
                ],
              ),
            ),
          heading(l10n.routineComingUp),
          if (upcoming.isEmpty)
            Text(
              l10n.routineComingUpNone(formatDate(_occurrences!.to, locale)),
              style: theme.textTheme.bodyLarge,
            )
          else
            Card(
              child: Column(
                children: [
                  for (final o in upcoming)
                    _OccurrenceRow(
                      occurrence: o,
                      today: today,
                      busy: _busy,
                      onLog: () => _openOccurrence(routine, o),
                      onTakeBack: () => _takeBack(routine, o),
                    ),
                ],
              ),
            ),
          if (routine.hasAmount) ...[
            const SizedBox(height: 12),
            OutlinedButton.icon(
              style: largeOutlined(context),
              onPressed: _busy ? null : () => _extraAmount(routine),
              icon: const Icon(Icons.add),
              label: Text(l10n.routineAddExtra),
            ),
          ],
          heading(l10n.routineHistory),
          if (logs.isEmpty)
            Text(l10n.routineHistoryNone, style: theme.textTheme.bodyLarge)
          else
            Card(
              child: Column(
                children: [
                  for (final log in logs)
                    ListTile(
                      title: Text(
                        _historyLine(routine, log),
                        style: theme.textTheme.bodyLarge,
                      ),
                      subtitle: Text(switch (log.source) {
                        LogSource.manual =>
                          log.dueAt == null
                              ? l10n.routineSourceExtra
                              : l10n.routineSourceApp,
                        LogSource.notification => l10n.routineSourceReminder,
                        LogSource.entry => l10n.routineSourceDocument,
                      }),
                      trailing: IconButton(
                        tooltip: l10n.routineHistoryDelete,
                        icon: const Icon(Icons.delete_outline),
                        onPressed: _busy
                            ? null
                            : () => _deleteLog(routine, log),
                      ),
                    ),
                ],
              ),
            ),
          heading(l10n.routineActions),
          if (pause != null)
            FilledButton.icon(
              style: largeFilled(context),
              onPressed: _busy ? null : () => _resume(routine),
              icon: const Icon(Icons.play_arrow),
              label: Text(l10n.routineResume),
            )
          else if (routine.status != RoutineStatus.ended)
            OutlinedButton.icon(
              style: largeOutlined(context),
              onPressed: _busy ? null : () => _pause(routine),
              icon: const Icon(Icons.pause),
              label: Text(l10n.routinePause),
            ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            style: largeOutlined(context),
            onPressed: _busy ? null : () => _edit(routine),
            icon: const Icon(Icons.edit_outlined),
            label: Text(l10n.commonEdit),
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            style: largeOutlined(context).copyWith(
              foregroundColor: WidgetStatePropertyAll(theme.colorScheme.error),
            ),
            onPressed: _busy ? null : () => _delete(routine),
            icon: const Icon(Icons.delete_outline),
            label: Text(l10n.commonDelete),
          ),
        ],
      ),
    );
  }
}

enum _PauseChoice { untilResumed, week, date }

/// One occurrence in the detail: when, status, and „Eintragen“ (open or
/// paused, up to today) or „Zurücknehmen“ (done or skipped).
class _OccurrenceRow extends StatelessWidget {
  const _OccurrenceRow({
    required this.occurrence,
    required this.today,
    required this.busy,
    required this.onLog,
    required this.onTakeBack,
  });

  final Occurrence occurrence;
  final PlainDate today;
  final bool busy;
  final VoidCallback onLog;
  final VoidCallback onTakeBack;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final o = occurrence;
    final overdue = o.isOverdue(DateTime.now().toUtc());
    final (icon, color) = switch (o.status) {
      OccurrenceStatus.done => (Icons.check_circle, theme.colorScheme.primary),
      OccurrenceStatus.skipped => (Icons.remove_circle_outline, null),
      OccurrenceStatus.paused => (Icons.pause_circle_outline, null),
      OccurrenceStatus.open when overdue => (
        Icons.error_outline,
        theme.colorScheme.error,
      ),
      OccurrenceStatus.open => (Icons.radio_button_unchecked, null),
    };
    final canLog =
        (o.isOpen || o.status == OccurrenceStatus.paused) &&
        o.date.compareTo(today) <= 0;
    return ListTile(
      leading: Icon(icon, color: color, size: 32),
      title: Text(
        occurrenceWhen(context.l10n, o, today),
        style: theme.textTheme.titleMedium,
      ),
      subtitle: Text(
        o.isOpen && overdue
            ? context.l10n.routineStillToDo
            : o.status.label(context.l10n),
      ),
      trailing: canLog
          ? FilledButton.tonal(
              onPressed: busy ? null : onLog,
              child: Text(context.l10n.routineRecord),
            )
          : o.logId != null
          ? TextButton(
              onPressed: busy ? null : onTakeBack,
              child: Text(context.l10n.routineTakeBack),
            )
          : null,
    );
  }
}

/// „Zusätzlich eintragen“: an amount without an occurrence, e.g. an extra
/// glass of water or a portion (docs/API.md 3.16, „Eiweiß in Portionen“).
class _ExtraAmountDialog extends StatefulWidget {
  const _ExtraAmountDialog({required this.routine});

  final Routine routine;

  @override
  State<_ExtraAmountDialog> createState() => _ExtraAmountDialogState();
}

class _ExtraAmountDialogState extends State<_ExtraAmountDialog> {
  late final _amount = AmountController(widget.routine.amount);
  AmountProblem? _problem;

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  void _submit() {
    if (_amount.problem case final problem?) {
      setState(() => _problem = problem);
    } else {
      Navigator.pop(context, _amount.amount);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(context.l10n.routineAddExtra),
      content: AmountField(
        fieldKey: const ValueKey('extra-amount'),
        controller: _amount,
        unit: widget.routine.unit,
        autofocus: true,
        // Typing removes the error, which would hide how the amount is
        // read.
        onChanged: (_) => setState(() => _problem = null),
        onSubmitted: (_) => _submit(),
        decoration: InputDecoration(
          labelText: context.l10n.routineAmount,
          suffixText: widget.routine.unit,
          helperText: context.l10n.routineExtraHelper,
          errorText: _problem?.text(context.l10n),
          errorMaxLines: 3,
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(context.l10n.commonCancel),
        ),
        FilledButton(
          onPressed: _submit,
          child: Text(context.l10n.routineRecord),
        ),
      ],
    );
  }
}

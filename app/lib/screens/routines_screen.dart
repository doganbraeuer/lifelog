import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../api/api_client.dart';
import '../api/api_exception.dart';
import '../l10n/error_texts.dart';
import '../l10n/formats.dart';
import '../l10n/l10n.dart';
import '../l10n/language_rules.dart';
import '../l10n/routine_texts.dart';
import '../model/plain_date.dart';
import '../model/routine.dart';
import '../platform/reminders.dart';
import '../reminders/reminder_plan.dart';
import '../reminders/routine_sync.dart';
import '../routines/log_occurrence.dart';
import '../widgets/error_view.dart';
import '../widgets/mock_banner.dart';
import '../widgets/navigation.dart';
import 'occurrence_sheet.dart';
import 'reminder_notice.dart';
import 'routine_actions.dart';
import 'routine_detail_screen.dart';
import 'routine_form_screen.dart';

/// Tab „Routinen“ of a module: today's occurrences with large buttons „Ja“,
/// „Nein“ and „Andere Menge“, then the other routines with their status.
///
/// The backend computes occurrences, status and progress (docs/API.md
/// 3.16); this screen only shows them. "Today" is the `from` of
/// `GET /routines/occurrences` without parameters: today in the user's
/// time zone, from the server, not from the phone's clock.
///
/// Reminders: after every change the [RoutineSync] plans them again; a tap
/// on a reminder of this module opens its occurrence here; without the
/// permission a notice offers „Einschalten“.
class RoutinesScreen extends StatefulWidget {
  const RoutinesScreen({super.key, required this.api, required this.moduleId});

  final ApiClient api;
  final String moduleId;

  @override
  State<RoutinesScreen> createState() => RoutinesScreenState();
}

class RoutinesScreenState extends State<RoutinesScreen> {
  List<Routine>? _routines;
  OccurrenceList? _occurrences;
  ApiException? _error;
  var _loading = false;

  /// Only the last of several overlapping loads counts.
  var _requestNumber = 0;

  /// Routines with a request under way: their buttons are disabled, so a
  /// double tap cannot send twice.
  final _busy = <String>{};

  /// Reminders and time zone; `null` outside the app (screen tests).
  RoutineSync? _sync;

  /// Back in the foreground: a new day, or something logged elsewhere.
  late final _lifecycle = AppLifecycleListener(onResume: reload);

  @override
  void initState() {
    super.initState();
    _lifecycle; // create it
    reload();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final sync = RoutineSyncScope.maybeOf(context);
    if (sync != _sync) {
      _sync?.pendingTap.removeListener(_handlePendingTap);
      _sync?.dataChanged.removeListener(_reloadIfOpen);
      _sync = sync;
      sync?.pendingTap.addListener(_handlePendingTap);
      // Also a reminder button in the background while the app is open
      // (pulling the notifications down does not leave the app).
      sync?.dataChanged.addListener(_reloadIfOpen);
    }
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _sync?.pendingTap.removeListener(_handlePendingTap);
    _sync?.dataChanged.removeListener(_reloadIfOpen);
    super.dispose();
  }

  /// Not for the short time in which the module is closing.
  void _reloadIfOpen() {
    if (isPageOpen(context)) reload();
  }

  /// Loads routines and occurrences (today and six days). Public, so that
  /// the shell can refresh it.
  Future<void> reload() async {
    final number = ++_requestNumber;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      // One after the other: an error of the first never leaves the second
      // unhandled, and both are quick (no model call).
      final routines = await widget.api.listRoutines(module: widget.moduleId);
      final occurrences = await widget.api.listOccurrences(
        module: widget.moduleId,
      );
      if (!mounted || number != _requestNumber) return;
      setState(() {
        _routines = routines;
        _occurrences = occurrences;
        _loading = false;
      });
      _handlePendingTap();
    } on ApiException catch (error) {
      if (!mounted || number != _requestNumber) return;
      setState(() {
        _error = error;
        _loading = false;
      });
    }
  }

  PlainDate get _today => _occurrences!.from;

  /// After every change: the reminders are planned again, and every open
  /// list loads again. That can be the list of a module that was opened
  /// again after this page was left.
  void _changed() {
    if (_sync case final sync?) {
      sync.changed();
    } else if (mounted) {
      reload();
    }
  }

  /// A tap on a reminder of this module, once the routines are loaded. The
  /// tap is taken from the sync, so it is handled only once.
  void _handlePendingTap() {
    final sync = _sync;
    final tap = sync?.pendingTap.value;
    if (tap == null || tap.module != widget.moduleId || _routines == null) {
      return;
    }
    sync!.pendingTap.value = null;
    _openReminder(tap);
  }

  /// The occurrence of a reminder: the sheet (a tap on the reminder or
  /// „Andere Menge“), or logged at once („Ja“, „Nein“: they opened the app,
  /// path B). Logs from here have `source: notification` (3.16 "Logs").
  Future<void> _openReminder(ReminderTap tap) async {
    final routine = _routines!.where((r) => r.id == tap.routineId).firstOrNull;
    // The reminder of an alarm stays after a tap: it goes here if there is
    // nothing to answer.
    void removeReminder() => _sync?.cancelReminderOf(tap.routineId, tap.dueAt);
    if (routine == null) {
      removeReminder();
      _show(context.l10n.routinesGone);
      return;
    }
    bool sameOccurrence(Occurrence o) =>
        o.routineId == tap.routineId && o.dueAt.isAtSameMomentAs(tap.dueAt);
    var occurrence = _occurrences?.occurrences
        .where(sameOccurrence)
        .firstOrNull;
    if (occurrence == null) {
      // The account's day can be either side of the UTC date. The
      // phone's local day can be even farther away across the date line.
      final due = tap.dueAt.toUtc();
      PlainDate day(int offset) => PlainDate.fromDateTime(
        DateTime.utc(due.year, due.month, due.day + offset),
      );
      try {
        final list = await widget.api.listOccurrences(
          module: widget.moduleId,
          from: day(-1),
          to: day(1),
        );
        occurrence = list.occurrences.where(sameOccurrence).firstOrNull;
      } on ApiException catch (e) {
        if (mounted) _show(errorText(context.l10n, e));
        return;
      }
    }
    if (occurrence == null || !occurrence.isOpen) removeReminder();
    if (!mounted) return;
    if (occurrence == null) {
      _show(context.l10n.routinesOccurrenceGone);
      return;
    }
    final status = switch (tap.actionId) {
      reminderActionDone => LogStatus.done,
      reminderActionSkipped => LogStatus.skipped,
      _ => null,
    };
    if (status != null && occurrence.isOpen) {
      await _log(routine, occurrence, status, source: LogSource.notification);
      return;
    }
    await _openSheet(
      routine,
      occurrence,
      source: LogSource.notification,
      focusAmount: tap.actionId == reminderActionAmount,
    );
  }

  /// The occurrence in its sheet. The answer counts also after the sheet or
  /// the module was closed; it is told only as long as the module is open.
  Future<void> _openSheet(
    Routine routine,
    Occurrence occurrence, {
    LogSource source = LogSource.manual,
    required bool focusAmount,
  }) => showOccurrenceSheet(
    context,
    api: widget.api,
    routine: routine,
    occurrence: occurrence,
    today: _today,
    source: source,
    focusAmount: focusAmount,
    onLogged: (result) {
      _changed();
      if (mounted && isPageOpen(context)) _report(routine, result);
    },
    onLateError: (error) {
      _changed();
      if (!mounted || !isPageOpen(context)) return;
      _show(errorText(context.l10n, error));
    },
  );

  /// „Einschalten“ on the notice: asks again, or opens the settings if
  /// Android no longer asks.
  Future<void> _enableReminders() async {
    final sync = _sync;
    if (sync == null) return;
    final result = await sync.requestPermission(openSettings: true);
    if (result != ReminderPermission.granted && mounted) {
      _show(context.l10n.routinesAllowHint);
    }
  }

  /// After the first routine: why the permission is needed, then the
  /// system's question (asking at the start without a reason makes many
  /// people say no, and Android asks at most twice).
  Future<void> _askForReminders() async {
    final sync = _sync;
    if (sync == null || sync.permission == ReminderPermission.granted) return;
    final go = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(context.l10n.routinesPermissionTitle),
        content: Text(
          context.l10n.routinesPermissionText,
          style: Theme.of(context).textTheme.bodyLarge,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(context.l10n.commonLater),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(context.l10n.commonContinue),
          ),
        ],
      ),
    );
    if (go == true) await sync.requestPermission();
  }

  void _show(String message, {SnackBarAction? action}) =>
      showRoutineSnackBar(context, message, action: action);

  /// „Ja“ or „Nein“ on a card, or on a reminder. The answer counts also after
  /// the module was closed: an alarm must not ring on.
  Future<void> _log(
    Routine routine,
    Occurrence occurrence,
    LogStatus status, {
    LogSource source = LogSource.manual,
  }) async {
    setState(() => _busy.add(routine.id));
    try {
      final result = await logOccurrence(
        widget.api,
        routineId: routine.id,
        dueAt: occurrence.dueAt,
        status: status,
        source: source,
      );
      // Done now (or already): its reminder must not come any more.
      _sync?.cancelReminderOf(routine.id, occurrence.dueAt);
      if (mounted) _report(routine, result);
    } on ApiException catch (e) {
      if (mounted) _show(errorText(context.l10n, e));
    } finally {
      if (mounted) setState(() => _busy.remove(routine.id));
    }
    _changed();
  }

  /// „Andere Menge“: the occurrence in the sheet with the amount field.
  Future<void> _otherAmount(Routine routine, Occurrence occurrence) =>
      _openSheet(routine, occurrence, focusAmount: true);

  /// Confirms a log with „Rückgängig“, or shows that it was done already.
  void _report(Routine routine, LogResult result) {
    final l10n = context.l10n;
    final log = result.log;
    if (log == null) {
      _show(errorText(l10n, result.alreadyLogged!));
      return;
    }
    _show(
      switch (log.status) {
        LogStatus.done => l10n.routineMessageDone(routine.name),
        LogStatus.skipped => l10n.routineMessageSkipped(routine.name),
      },
      action: SnackBarAction(
        label: l10n.commonUndo,
        onPressed: () => _undo(routine, log),
      ),
    );
  }

  /// The routine's detail; reloads afterwards, since anything may have
  /// changed there.
  Future<void> _openDetail(Routine routine) async {
    final deleted = await openPage<bool>(
      context,
      RoutineDetailScreen(
        api: widget.api,
        routineId: routine.id,
        moduleId: widget.moduleId,
        onChanged: _changed,
        onLateAnswer: (message) {
          if (!mounted || !isPageOpen(context)) return;
          if (message != null) _show(message);
          reload();
        },
      ),
    );
    if (!mounted) return;
    if (deleted == true) {
      _show(context.l10n.routineMessageDeleted(routine.name));
    }
    reload();
  }

  /// „Neue Routine“ (wish of 2026-11-16: a button at the bottom).
  Future<void> _newRoutine() async {
    final first = _routines?.isEmpty ?? true;
    final created = await openPage<Routine>(
      context,
      RoutineFormScreen(
        api: widget.api,
        moduleId: widget.moduleId,
        today: _occurrences?.from ?? PlainDate.fromDateTime(DateTime.now()),
        onLateAnswer: (saved, error) {
          // Its reminders are planned also if the module was closed too.
          if (saved != null) _changed();
          if (!mounted || !isPageOpen(context)) return;
          if (saved != null) _created(saved, first: first);
          if (error != null) _show(error);
        },
      ),
      holdsInput: true,
    );
    if (created == null) return;
    _changed();
    if (mounted) await _created(created, first: first);
  }

  Future<void> _created(Routine routine, {required bool first}) async {
    _show(context.l10n.routineMessageCreated(routine.name));
    // The switch of an alarm has already asked.
    if (first && !routine.alarm) await _askForReminders();
  }

  /// „Rückgängig“ can still be tapped after the module was closed: the
  /// message stays for some seconds.
  Future<void> _undo(Routine routine, RoutineLog log) async {
    try {
      await widget.api.deleteRoutineLog(routine.id, log.id);
    } on ApiException catch (e) {
      if (mounted) _show(errorText(context.l10n, e));
    }
    _changed();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: moduleAppBar(
        context,
        title: context.l10n.navRoutines,
        actions: [MockBanner(visible: widget.api.isMock)],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(4),
          child: SizedBox(
            height: 4,
            child: _loading && _routines != null
                ? const LinearProgressIndicator()
                : null,
          ),
        ),
      ),
      body: _body(),
      floatingActionButton: _routines == null
          ? null
          : FloatingActionButton.extended(
              heroTag: null,
              onPressed: _newRoutine,
              icon: const Icon(Icons.add),
              label: Text(context.l10n.routineNew),
            ),
    );
  }

  Widget _body() {
    if (_error case final error? when _routines == null) {
      return ErrorView(error: error, onRetry: reload);
    }
    final routines = _routines;
    if (routines == null) {
      return const Center(child: CircularProgressIndicator());
    }
    if (routines.isEmpty) return const _EmptyRoutines();

    final today = _today;
    final occurrences = _occurrences!;
    final todays = <(Routine, List<Occurrence>)>[];
    final others = <Routine>[];
    for (final routine in routines) {
      final list = [
        for (final o in occurrences.of(routine.id))
          if (o.date == today) o,
      ];
      if (routine.status == RoutineStatus.active && list.isNotEmpty) {
        todays.add((routine, list));
      } else {
        others.add(routine);
      }
    }
    // Open ones first, by their next occurrence; finished ones after. At the
    // same time the backend's order stays (List.sort is not stable).
    int nextOpen((Routine, List<Occurrence>) item) {
      final open = item.$2.where((o) => o.isOpen);
      return open.isEmpty ? 1 << 62 : open.first.dueAt.millisecondsSinceEpoch;
    }

    final position = {for (final (i, r) in routines.indexed) r.id: i};
    todays.sort((a, b) {
      final byTime = nextOpen(a).compareTo(nextOpen(b));
      return byTime != 0
          ? byTime
          : position[a.$1.id]!.compareTo(position[b.$1.id]!);
    });

    final theme = Theme.of(context);
    final l10n = context.l10n;
    final notice = _sync?.permission == ReminderPermission.denied
        ? ReminderNotice(
            key: const ValueKey('reminders-off'),
            icon: Icons.notifications_off_outlined,
            text: l10n.routinesRemindersOff,
            action: l10n.routinesTurnOn,
            onPressed: _enableReminders,
          )
        // Only where an alarm is waiting to ring.
        : routines.any((r) => r.alarm && r.status != RoutineStatus.ended)
        ? ReminderNotice.forAlarm(
            l10n,
            _sync?.alarmState,
            key: const ValueKey('alarm-off'),
            onAllow: _sync?.requestAlarms,
            onOpenSettings: _sync?.reminders.openSettings,
          )
        : null;
    return RefreshIndicator(
      onRefresh: reload,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
        children: [
          // Reloading failed: the last list stays, with the error above it.
          if (_error case final error?)
            Card(
              margin: const EdgeInsets.only(bottom: 16),
              child: ListTile(
                leading: Icon(
                  Icons.error_outline,
                  color: theme.colorScheme.error,
                ),
                title: Text(errorText(l10n, error)),
                trailing: TextButton(
                  onPressed: reload,
                  child: Text(l10n.commonTryAgain),
                ),
              ),
            ),
          if (notice != null)
            Padding(padding: const EdgeInsets.only(bottom: 16), child: notice),
          if (todays.isNotEmpty) ...[
            Text(l10n.routinesToday, style: theme.textTheme.titleLarge),
            const SizedBox(height: 8),
            for (final (routine, list) in todays)
              _TodayCard(
                key: ValueKey('today-${routine.id}'),
                routine: routine,
                occurrences: list,
                busy: _busy.contains(routine.id),
                onLog: (o, status) => _log(routine, o, status),
                onOtherAmount: (o) => _otherAmount(routine, o),
                onOpen: () => _openDetail(routine),
              ),
          ],
          if (others.isNotEmpty) ...[
            const SizedBox(height: 16),
            Text(l10n.routinesOther, style: theme.textTheme.titleLarge),
            const SizedBox(height: 8),
            for (final routine in others)
              _OtherRoutineTile(
                key: ValueKey('other-${routine.id}'),
                routine: routine,
                today: today,
                next: occurrences
                    .of(routine.id)
                    .where((o) => o.isOpen && o.date != today)
                    .firstOrNull,
                until: occurrences.to,
                onOpen: () => _openDetail(routine),
              ),
          ],
        ],
      ),
    );
  }
}

class _EmptyRoutines extends StatelessWidget {
  const _EmptyRoutines();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: SingleChildScrollView(
        // As much as the list has at its end, so that large text scrolls out
        // from behind the button; above too, so that it stays in the middle.
        padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 96),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.alarm, size: 64, color: theme.colorScheme.primary),
            const SizedBox(height: 16),
            Text(
              context.l10n.routinesEmptyTitle,
              style: theme.textTheme.titleLarge,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(
              context.l10n.routinesEmptyText,
              style: theme.textTheme.bodyLarge,
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}

/// The name, and beside it whether the routine has an alarm (not on the
/// iPhone, where it does not ring).
class _RoutineName extends StatelessWidget {
  const _RoutineName(this.routine);

  final Routine routine;

  @override
  Widget build(BuildContext context) {
    final name = Text(
      routine.name,
      style: Theme.of(context).textTheme.titleLarge,
    );
    if (!routine.alarm || defaultTargetPlatform == TargetPlatform.iOS) {
      return name;
    }
    return Row(
      children: [
        Flexible(child: name),
        const SizedBox(width: 8),
        Icon(Icons.alarm, semanticLabel: context.l10n.routineWithAlarm),
      ],
    );
  }
}

/// A routine with occurrences today: progress, the next open occurrence and
/// the buttons.
class _TodayCard extends StatelessWidget {
  const _TodayCard({
    super.key,
    required this.routine,
    required this.occurrences,
    required this.busy,
    required this.onLog,
    required this.onOtherAmount,
    required this.onOpen,
  });

  final Routine routine;

  /// Today's occurrences of the routine, sorted by point in time.
  final List<Occurrence> occurrences;
  final bool busy;
  final void Function(Occurrence, LogStatus) onLog;
  final void Function(Occurrence) onOtherAmount;

  /// Tap on the card: the routine's detail.
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = context.l10n;
    final today = routine.progress.today;
    final amount = amountToday(l10n, today, routine.unit);
    final next = occurrences.where((o) => o.isOpen).firstOrNull;
    final overdue = next != null && next.isOverdue(DateTime.now().toUtc());
    final fraction = switch ((today.amountDone, today.amountTarget)) {
      (final done?, final target?) when target > 0 => done / target,
      _ => today.due == 0 ? 0.0 : today.done / today.due,
    };
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onOpen,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(child: _RoutineName(routine)),
                  const Icon(Icons.chevron_right),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                amount ?? progressToday(l10n, today),
                style: theme.textTheme.titleMedium,
              ),
              if (amount != null)
                Text(
                  l10n.routineProgressCount(today.done, today.due),
                  style: theme.textTheme.bodyMedium,
                ),
              const SizedBox(height: 8),
              // A screen reader would put the bare number of the bar in
              // front of the name; the line above says the same in words.
              ExcludeSemantics(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: fraction.clamp(0.0, 1.0),
                    minHeight: 8,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              if (next == null)
                Row(
                  children: [
                    Icon(Icons.check_circle, color: theme.colorScheme.primary),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        l10n.routinesDoneToday,
                        style: theme.textTheme.titleMedium,
                      ),
                    ),
                  ],
                )
              else ...[
                Text(
                  overdue
                      ? l10n.routinesOverdue(next.time)
                      : l10n.routinesNext(next.time),
                  style: theme.textTheme.titleMedium?.copyWith(
                    color: overdue ? theme.colorScheme.error : null,
                  ),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: [
                    FilledButton(
                      style: largeFilled(context),
                      onPressed: busy
                          ? null
                          : () => onLog(next, LogStatus.done),
                      child: Text(l10n.routineYes),
                    ),
                    OutlinedButton(
                      style: largeOutlined(context),
                      onPressed: busy
                          ? null
                          : () => onLog(next, LogStatus.skipped),
                      child: Text(l10n.routineNo),
                    ),
                    if (routine.hasAmount)
                      OutlinedButton(
                        style: largeOutlined(context),
                        onPressed: busy ? null : () => onOtherAmount(next),
                        child: Text(l10n.routineOtherAmount),
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// A routine without occurrences today: paused, upcoming, ended, or just
/// not due today.
class _OtherRoutineTile extends StatelessWidget {
  const _OtherRoutineTile({
    super.key,
    required this.routine,
    required this.today,
    required this.next,
    required this.until,
    required this.onOpen,
  });

  final Routine routine;
  final PlainDate today;

  /// The next open occurrence within the loaded days, if any.
  final Occurrence? next;

  /// The last of the loaded days.
  final PlainDate until;

  /// Tap: the routine's detail.
  final VoidCallback onOpen;

  String _state(BuildContext context) {
    final l10n = context.l10n;
    final locale = context.appLocale;
    // The same rule as in the detail: a pause it names is named here too.
    final pause = routine.shownPause(today);
    final until = switch (pause?.until) {
      null => null,
      final day => formatDate(day, locale),
    };
    String paused() =>
        until == null ? l10n.routinesPaused : l10n.routinesPausedUntil(until);
    switch (routine.status) {
      case RoutineStatus.paused:
        return paused();
      case RoutineStatus.upcoming:
        final start = formatDate(routine.startDate, locale);
        if (pause == null) return l10n.routinesStartsOn(start);
        return until == null
            ? l10n.routinesStartsOnPaused(start)
            : l10n.routinesStartsOnPausedUntil(start, until);
      case RoutineStatus.ended:
        final end = routine.endDate;
        // An ended routine always has an end.
        return l10n.routinesEndedOn(end == null ? '' : formatDate(end, locale));
      case RoutineStatus.active:
        if (pause != null) return paused();
        final next = this.next;
        return next == null
            ? l10n.routineComingUpNone(formatDate(this.until, locale))
            : l10n.routinesNext(occurrenceWhen(l10n, next, today));
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        title: _RoutineName(routine),
        subtitle: Text(
          '${_state(context)}\n'
          '${capitalize(describeSchedule(context.l10n, routine.schedule))}',
          style: theme.textTheme.bodyLarge,
        ),
        isThreeLine: true,
        trailing: const Icon(Icons.chevron_right),
        onTap: onOpen,
      ),
    );
  }
}

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../api/api_client.dart';
import '../api/api_exception.dart';
import '../l10n/error_texts.dart';
import '../l10n/formats.dart';
import '../l10n/l10n.dart';
import '../l10n/routine_labels.dart';
import '../l10n/routine_texts.dart';
import '../model/plain_date.dart';
import '../model/routine.dart';
import '../platform/reminders.dart';
import '../reminders/routine_sync.dart';
import '../widgets/amount_field.dart';
import '../widgets/code_point_limit.dart';
import '../widgets/navigation.dart';
import '../widgets/time_input_dialog.dart';
import 'reminder_notice.dart';
import 'routine_actions.dart';

/// Unit suggestions under the amount, in the app's language (only a help;
/// any unit is allowed). Once chosen, a unit is the user's own text.
List<String> unitSuggestions(AppLocalizations l) => [
  l.routineUnitPieces,
  l.routineUnitMl,
  l.routineUnitG,
  l.routineUnitMg,
  l.routineUnitDrops,
];

/// Largest interval per frequency (docs/API.md 3.16 "Schedule").
const maxIntervals = {
  Frequency.hourly: 23,
  Frequency.daily: 365,
  Frequency.weekly: 52,
};

/// Longest name of a routine (docs/API.md 3.16 "Limits and validation"), in
/// code points and without spaces around it.
const maxRoutineNameLength = 60;

/// „Neue Routine“ or „Routine bearbeiten“: name, optional amount and unit,
/// schedule (hourly in a window, daily, weekly on weekdays, each every N),
/// alarm (Android), start and optional end. Large controls, one preview
/// line, and the same checks and texts as the backend before anything is
/// sent; whatever the backend still refuses is shown at the field it names.
///
/// Returns the created or changed routine.
class RoutineFormScreen extends StatefulWidget {
  const RoutineFormScreen({
    super.key,
    required this.api,
    required this.moduleId,
    required this.today,
    this.routine,
    this.onLateAnswer,
  });

  final ApiClient api;
  final String moduleId;

  /// Today in the user's time zone, from the backend: the default start.
  final PlainDate today;

  /// The routine to change; `null` for a new one.
  final Routine? routine;

  /// The answer to „Speichern“ came after the user had left the form
  /// („Zurück“): the routine as saved, or the message of the error. Whoever
  /// opened the form shows it.
  final void Function(Routine? saved, String? error)? onLateAnswer;

  @override
  State<RoutineFormScreen> createState() => _RoutineFormScreenState();
}

/// Which part of the form an error belongs to.
enum _Part { name, amount, unit, schedule, alarm, start, end, general }

class _RoutineFormScreenState extends State<RoutineFormScreen> {
  late final Routine? _old = widget.routine;
  final _nameLimit = CodePointLimit(maxRoutineNameLength, trim: true);
  late final _name = TextEditingController(text: _old?.name ?? '');
  late var _withAmount = _old?.amount != null;
  late final _amount = AmountController(_old?.amount);
  late final _unit = TextEditingController(text: _old?.unit ?? '');
  late var _frequency = _old?.schedule.frequency ?? Frequency.daily;
  late var _interval = _old?.schedule.interval ?? 1;
  late var _times = _old == null || _old.schedule.times.isEmpty
      ? ['08:00']
      : [..._old.schedule.times];
  late var _windowStart = _old?.schedule.windowStart ?? '08:00';
  late var _windowEnd = _old?.schedule.windowEnd ?? '20:00';
  late var _weekdays = _old == null || _old.schedule.weekdays.isEmpty
      ? {_weekdayOf(widget.today)}
      : {..._old.schedule.weekdays};
  late var _alarm = _old?.alarm ?? false;
  late var _start = _old?.startDate ?? widget.today;
  late var _end = _old?.endDate;

  /// Looked up when shown, so that they follow a change of the language.
  final _errors = <_Part, String Function(AppLocalizations)>{};
  var _busy = false;

  /// `null` outside the app (e.g. the form tested on its own).
  RoutineSync? _sync;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync = RoutineSyncScope.maybeOf(context);
  }

  static Weekday _weekdayOf(PlainDate date) =>
      Weekday.values[DateTime.utc(date.year, date.month, date.day).weekday - 1];

  @override
  void dispose() {
    _name.dispose();
    _amount.dispose();
    _unit.dispose();
    super.dispose();
  }

  RoutineSchedule get _schedule => switch (_frequency) {
    Frequency.hourly => RoutineSchedule.hourly(
      interval: _interval,
      windowStart: _windowStart,
      windowEnd: _windowEnd,
    ),
    Frequency.daily => RoutineSchedule.daily(
      interval: _interval,
      times: [..._times]..sort(),
    ),
    Frequency.weekly => RoutineSchedule.weekly(
      interval: _interval,
      weekdays: [
        for (final day in Weekday.values)
          if (_weekdays.contains(day)) day,
      ],
      times: [..._times]..sort(),
    ),
  };

  /// The same rules and texts as the backend (3.16 "Limits and
  /// validation"). Returns the request, or `null` with [_errors] filled.
  NewRoutine? _check() {
    _errors.clear();
    final name = _name.text.trim();
    if (name.isEmpty ||
        _nameLimit.count(name) > maxRoutineNameLength ||
        RegExp(r'\p{Cc}', unicode: true).hasMatch(name)) {
      _errors[_Part.name] = (l) => l.errorFieldName;
    }
    double? amount;
    String? unit;
    if (_withAmount) {
      amount = _amount.amount;
      if (_amount.problem case final problem?) {
        _errors[_Part.amount] = problem.text;
      }
      final text = _unit.text.trim();
      unit = text.isEmpty ? null : text;
      if (text.runes.length > 20) {
        _errors[_Part.unit] = (l) => l.errorFieldUnitLength;
      }
    }
    if (_frequency == Frequency.weekly && _weekdays.isEmpty) {
      _errors[_Part.schedule] = (l) => l.errorFieldWeekdaysRequired;
    }
    if (_frequency == Frequency.hourly &&
        _windowEnd.compareTo(_windowStart) <= 0) {
      _errors[_Part.schedule] = (l) => l.errorFieldWindowOrder;
    }
    if (_end != null && _end!.compareTo(_start) < 0) {
      _errors[_Part.end] = (l) => l.errorFieldEndBeforeStart;
    }
    if (_errors.isNotEmpty) return null;
    return NewRoutine(
      module: widget.moduleId,
      name: name,
      amount: amount,
      unit: unit,
      schedule: _schedule,
      startDate: _start,
      endDate: _end,
      alarm: _alarm,
    );
  }

  Future<void> _save() async {
    final request = _check();
    if (request == null) {
      setState(() {});
      return;
    }
    final old = _old;
    if (old != null && RoutinePatch.between(old, request).isEmpty) {
      // Nothing changed: no request.
      Navigator.pop(context, old);
      return;
    }
    final l10n = context.l10n;
    setState(() => _busy = true);
    try {
      final saved = old == null
          ? await widget.api.createRoutine(request)
          : await widget.api.updateRoutine(
              old.id,
              RoutinePatch.between(old, request),
            );
      if (mounted && isPageOpen(context)) {
        closePage(context, saved);
      } else {
        widget.onLateAnswer?.call(saved, null);
      }
    } on ApiException catch (e) {
      if (!mounted || !isPageOpen(context)) {
        widget.onLateAnswer?.call(null, errorText(l10n, e));
        return;
      }
      setState(() {
        _busy = false;
        _errors[_partOf(e)] = (l) => errorText(l, e);
      });
    }
  }

  /// The backend names the field in `details.field` (3.18).
  static _Part _partOf(ApiException e) {
    if (e.code == ErrorCode.routineNameTaken) return _Part.name;
    final field = e.details['field'];
    return switch (field) {
      'name' => _Part.name,
      'amount' => _Part.amount,
      'unit' => _Part.unit,
      'startDate' => _Part.start,
      'endDate' => _Part.end,
      'alarm' => _Part.alarm,
      String() when field.startsWith('schedule') => _Part.schedule,
      _ => _Part.general,
    };
  }

  /// Switching the alarm on asks for what it needs. A „no“ leaves it on:
  /// the notice below says what happens instead.
  void _setAlarm(bool on) {
    setState(() {
      _alarm = on;
      _errors.remove(_Part.alarm);
    });
    if (on) _allowAlarm();
  }

  /// Asks for the permissions still missing: first notifications, then,
  /// after a sentence why, the system page for alarms. Returns whether the
  /// alarm may ring now.
  Future<bool> _allowAlarm() async {
    final sync = _sync;
    if (sync == null) return false;
    if (sync.permission != ReminderPermission.granted &&
        await sync.requestPermission() != ReminderPermission.granted) {
      return false;
    }
    if (sync.alarmState != AlarmState.notAllowed) {
      return sync.alarmState == AlarmState.ready;
    }
    if (!mounted) return false;
    final go = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(context.l10n.routineAlarm),
        content: Text(context.l10n.alarmPermissionText),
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
    return go == true && await sync.requestAlarms() == AlarmState.ready;
  }

  Future<void> _testAlarm() async {
    if (!await _allowAlarm()) return;
    await _sync?.reminders.testAlarm();
    if (mounted) showRoutineSnackBar(context, context.l10n.alarmTestStarted);
  }

  /// Below the switch while it is on: what can keep the alarm from ringing,
  /// and the „Probealarm“ to try it.
  List<Widget> _alarmDetails(AppLocalizations l10n, ThemeData theme) {
    final sync = _sync;
    final notice = sync?.permission == ReminderPermission.denied
        ? ReminderNotice(
            icon: Icons.notifications_off_outlined,
            text: l10n.routinesRemindersOff,
            action: l10n.routinesTurnOn,
            onPressed: _busy
                ? null
                : () => sync!.requestPermission(openSettings: true),
          )
        : ReminderNotice.forAlarm(
            l10n,
            sync?.alarmState,
            onAllow: _busy ? null : sync?.requestAlarms,
            onOpenSettings: _busy ? null : sync?.reminders.openSettings,
          );
    return [
      Text(l10n.alarmDoNotDisturb, style: theme.textTheme.bodyLarge),
      if (notice != null) ...[const SizedBox(height: 12), notice],
      const SizedBox(height: 16),
      OutlinedButton(
        style: largeOutlined(context),
        onPressed: _busy || sync == null ? null : _testAlarm,
        child: Text(l10n.alarmTest),
      ),
      const SizedBox(height: 8),
      Text(l10n.alarmBattery, style: theme.textTheme.bodyLarge),
    ];
  }

  /// Two large fields „Stunde“ and „Minute“ instead of the Material time
  /// picker (wish of 30 November): typing replaces the value.
  Future<String?> _pickTime(String initial) =>
      showTimeInput(context, initial: initial);

  Future<void> _addTime() async {
    final time = await _pickTime(_times.isEmpty ? '08:00' : _times.last);
    if (time == null || !mounted) return;
    setState(() {
      if (!_times.contains(time)) _times = [..._times, time]..sort();
      _errors.remove(_Part.schedule);
    });
  }

  Future<void> _changeTime(String old) async {
    final time = await _pickTime(old);
    if (time == null || !mounted) return;
    setState(() {
      _times = {..._times.where((t) => t != old), time}.toList()..sort();
    });
  }

  Future<PlainDate?> _pickDate(PlainDate initial) async {
    final picked = await showDatePicker(
      context: context,
      initialDate: initial.toDateTime(),
      firstDate: DateTime(2000),
      lastDate: DateTime(2099, 12, 31),
    );
    return picked == null ? null : PlainDate.fromDateTime(picked);
  }

  void _setFrequency(Frequency frequency) => setState(() {
    _frequency = frequency;
    _interval = _interval.clamp(1, maxIntervals[frequency]!);
    _errors.remove(_Part.schedule);
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = context.l10n;
    final bigText = theme.textTheme.titleMedium;
    Widget heading(String text) => Padding(
      padding: const EdgeInsets.only(top: 24, bottom: 8),
      child: Text(text, style: theme.textTheme.titleLarge),
    );
    String? errorOf(_Part part) => _errors[part]?.call(l10n);
    final nameLength = _nameLimit.count(_name.text);
    Widget? error(_Part part) => switch (errorOf(part)) {
      null => null,
      final text => Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Text(
          text,
          style: theme.textTheme.bodyLarge?.copyWith(
            color: theme.colorScheme.error,
          ),
        ),
      ),
    };

    return Scaffold(
      appBar: AppBar(
        title: FixedTitle(
          _old == null ? l10n.routineNew : l10n.routineFormEditTitle,
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          Semantics(
            // See CodePointLimit.
            maxValueLength: maxRoutineNameLength,
            child: TextField(
              key: const ValueKey('routine-name'),
              controller: _name,
              enabled: !_busy,
              style: theme.textTheme.titleLarge,
              inputFormatters: [_nameLimit],
              textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(
                labelText: l10n.routineFormName,
                counterText: '$nameLength/$maxRoutineNameLength',
                semanticCounterText: MaterialLocalizations.of(context)
                    .remainingTextFieldCharacterCount(
                      (maxRoutineNameLength - nameLength).clamp(
                        0,
                        maxRoutineNameLength,
                      ),
                    ),
                hintText: l10n.routineFormNameHint,
                border: const OutlineInputBorder(),
                errorText: errorOf(_Part.name),
                errorMaxLines: 2,
              ),
              onChanged: (_) => setState(() => _errors.remove(_Part.name)),
            ),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(l10n.routineFormWithAmount, style: bigText),
            subtitle: Text(l10n.routineFormWithAmountHint),
            value: _withAmount,
            onChanged: _busy ? null : (v) => setState(() => _withAmount = v),
          ),
          if (_withAmount) ...[
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  flex: 2,
                  child: AmountField(
                    fieldKey: const ValueKey('routine-amount'),
                    controller: _amount,
                    unit: _unit.text,
                    enabled: !_busy,
                    // Typing removes the error, which would hide how the
                    // amount is read.
                    onChanged: (_) =>
                        setState(() => _errors.remove(_Part.amount)),
                    decoration: InputDecoration(
                      labelText: l10n.routineAmount,
                      border: const OutlineInputBorder(),
                      errorText: errorOf(_Part.amount),
                      errorMaxLines: 3,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  flex: 3,
                  child: TextField(
                    key: const ValueKey('routine-unit'),
                    controller: _unit,
                    enabled: !_busy,
                    style: theme.textTheme.titleLarge,
                    decoration: InputDecoration(
                      labelText: l10n.routineUnit,
                      hintText: l10n.routineUnitHint,
                      border: const OutlineInputBorder(),
                      errorText: errorOf(_Part.unit),
                      errorMaxLines: 3,
                    ),
                    // The amount field shows the unit too.
                    onChanged: (_) =>
                        setState(() => _errors.remove(_Part.unit)),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final unit in unitSuggestions(l10n))
                  ActionChip(
                    label: Text(unit, style: bigText),
                    onPressed: _busy
                        ? null
                        : () => setState(() => _unit.text = unit),
                  ),
              ],
            ),
          ],
          heading(l10n.routineSchedule),
          SegmentedButton<Frequency>(
            style: SegmentedButton.styleFrom(
              minimumSize: largeButtonSize,
              textStyle: bigText,
              // Less than the default 12, so a long label („wöchentlich“)
              // keeps its size on more phones before _OneLine has to shrink
              // it.
              padding: const EdgeInsets.symmetric(horizontal: 8),
            ),
            showSelectedIcon: false,
            segments: [
              ButtonSegment(
                value: Frequency.hourly,
                label: _OneLine(l10n.routineFrequencyHourly),
              ),
              ButtonSegment(
                value: Frequency.daily,
                label: _OneLine(l10n.routineFrequencyDaily),
              ),
              ButtonSegment(
                value: Frequency.weekly,
                label: _OneLine(l10n.routineFrequencyWeekly),
              ),
            ],
            selected: {_frequency},
            onSelectionChanged: _busy ? null : (s) => _setFrequency(s.single),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              IconButton.outlined(
                iconSize: 32,
                tooltip: l10n.routineIntervalLess,
                icon: const Icon(Icons.remove),
                onPressed: _busy || _interval <= 1
                    ? null
                    : () => setState(() => _interval--),
              ),
              Expanded(
                child: Text(
                  intervalLabel(l10n, _frequency, _interval),
                  textAlign: TextAlign.center,
                  style: theme.textTheme.titleLarge,
                ),
              ),
              IconButton.outlined(
                iconSize: 32,
                tooltip: l10n.routineIntervalMore,
                icon: const Icon(Icons.add),
                onPressed: _busy || _interval >= maxIntervals[_frequency]!
                    ? null
                    : () => setState(() => _interval++),
              ),
            ],
          ),
          if (_frequency == Frequency.hourly) ...[
            heading(l10n.routineWindow),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    style: largeOutlined(context),
                    onPressed: _busy
                        ? null
                        : () async {
                            final t = await _pickTime(_windowStart);
                            if (t != null && mounted) {
                              setState(() {
                                _windowStart = t;
                                _errors.remove(_Part.schedule);
                              });
                            }
                          },
                    child: Text(l10n.routineWindowFrom(_windowStart)),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: OutlinedButton(
                    style: largeOutlined(context),
                    onPressed: _busy
                        ? null
                        : () async {
                            final t = await _pickTime(_windowEnd);
                            if (t != null && mounted) {
                              setState(() {
                                _windowEnd = t;
                                _errors.remove(_Part.schedule);
                              });
                            }
                          },
                    child: Text(l10n.routineWindowTo(_windowEnd)),
                  ),
                ),
              ],
            ),
          ] else ...[
            if (_frequency == Frequency.weekly) ...[
              heading(l10n.routineDays),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final day in Weekday.values)
                    FilterChip(
                      label: Text(
                        formatWeekdayShort(day, context.appLocale),
                        style: bigText,
                      ),
                      selected: _weekdays.contains(day),
                      onSelected: _busy
                          ? null
                          : (on) => setState(() {
                              _weekdays = on
                                  ? {..._weekdays, day}
                                  : ({..._weekdays}..remove(day));
                              _errors.remove(_Part.schedule);
                            }),
                    ),
                ],
              ),
            ],
            heading(l10n.routineTimes),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final time in _times)
                  InputChip(
                    label: Text(time, style: theme.textTheme.titleLarge),
                    onPressed: _busy ? null : () => _changeTime(time),
                    onDeleted: _busy || _times.length <= 1
                        ? null
                        : () => setState(
                            () => _times = [..._times]..remove(time),
                          ),
                    deleteButtonTooltipMessage: l10n.routineTimeRemove(time),
                  ),
                if (_times.length < 24)
                  ActionChip(
                    avatar: const Icon(Icons.add),
                    label: Text(l10n.routineTimeAdd, style: bigText),
                    onPressed: _busy ? null : _addTime,
                  ),
              ],
            ),
          ],
          ?error(_Part.schedule),
          // The iPhone cannot ring like this. The setting stays as it is.
          if (defaultTargetPlatform != TargetPlatform.iOS) ...[
            const SizedBox(height: 16),
            SwitchListTile(
              key: const ValueKey('routine-alarm'),
              contentPadding: EdgeInsets.zero,
              title: Text(l10n.routineAlarm, style: bigText),
              subtitle: Text(l10n.routineAlarmHint),
              value: _alarm,
              onChanged: _busy ? null : _setAlarm,
            ),
            ?error(_Part.alarm),
            if (_alarm) ..._alarmDetails(l10n, theme),
          ],
          heading(l10n.routinePeriod),
          OutlinedButton(
            style: largeOutlined(context),
            onPressed: _busy
                ? null
                : () async {
                    final d = await _pickDate(_start);
                    if (d != null && mounted) {
                      setState(() {
                        _start = d;
                        _errors.remove(_Part.start);
                      });
                    }
                  },
            child: Text(
              l10n.routineStartLine(formatDate(_start, context.appLocale)),
            ),
          ),
          ?error(_Part.start),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  style: largeOutlined(context),
                  onPressed: _busy
                      ? null
                      : () async {
                          final d = await _pickDate(
                            _end ??
                                (_start.compareTo(widget.today) > 0
                                    ? _start
                                    : widget.today),
                          );
                          if (d != null && mounted) {
                            setState(() {
                              _end = d;
                              _errors.remove(_Part.end);
                            });
                          }
                        },
                  child: Text(
                    _end == null
                        ? l10n.routineEndNone
                        : l10n.routineEndLine(
                            formatDate(_end!, context.appLocale),
                          ),
                  ),
                ),
              ),
              if (_end != null) ...[
                const SizedBox(width: 8),
                TextButton(
                  onPressed: _busy ? null : () => setState(() => _end = null),
                  child: Text(l10n.routineNoEnd),
                ),
              ],
            ],
          ),
          ?error(_Part.end),
          const SizedBox(height: 24),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                describeRoutinePlan(
                  l10n,
                  _schedule,
                  _start,
                  _end,
                  today: widget.today,
                ),
                key: const ValueKey('routine-preview'),
                style: bigText,
              ),
            ),
          ),
          ?error(_Part.general),
          const SizedBox(height: 24),
          FilledButton(
            style: largeFilled(context),
            onPressed: _busy ? null : _save,
            child: _busy
                ? const SizedBox(
                    width: 24,
                    height: 24,
                    child: CircularProgressIndicator(strokeWidth: 3),
                  )
                : Text(l10n.commonSave),
          ),
        ],
      ),
    );
  }
}

/// A label that never wraps: on a narrow phone or with a large font setting
/// it is shrunk to fit its segment instead of breaking into two lines.
class _OneLine extends StatelessWidget {
  const _OneLine(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => FittedBox(
    fit: BoxFit.scaleDown,
    child: Text(text, maxLines: 1, softWrap: false),
  );
}

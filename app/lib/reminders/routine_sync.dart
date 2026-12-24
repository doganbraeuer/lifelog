import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../api/api_exception.dart';
import '../l10n/app_localizations.dart';
import '../model/plain_date.dart';
import '../model/routine.dart';
import '../platform/device_time_zone.dart';
import '../platform/reminders.dart';
import '../session/session_controller.dart';
import 'alarm_rings.dart';
import 'reminder_plan.dart';
import 'replan_reminders.dart';

/// Keeps the routines of the logged-in user in step with the phone:
///
/// - the time zone: the phone's IANA name is compared with `timeZone` from
///   `GET /me`; if they differ, `PATCH /me` sends it (docs/API.md 3.13).
/// - the reminders: the occurrences of today and the next six days are
///   loaded and planned as local reminders (3.16, reminders, points 1–2).
///   If loading fails (no network), the planned reminders stay as they are.
///
/// [refresh] runs at the start of a session, when the app comes back to the
/// foreground, after every change of a routine and after a change of the
/// app's language. Calls never overlap: a call while one is running makes it
/// run once more afterwards.
///
/// Taps on reminders wait in [pendingTap] until the routines tab of the
/// module handles them.
class RoutineSync extends ChangeNotifier {
  RoutineSync({
    required this.session,
    required this.deviceTimeZone,
    required this.reminders,
    required this.texts,
    required this.modules,
    DateTime Function()? clock,
    bool? isIOS,
  }) : _clock = clock ?? (() => DateTime.now().toUtc()),
       _isIOS = isIOS ?? defaultTargetPlatform == TargetPlatform.iOS;

  final SessionController session;
  final DeviceTimeZone deviceTimeZone;
  final Reminders reminders;

  /// The app's texts in the language it uses right now, for the reminders.
  /// After a change of the language, [refresh] plans them in the new one.
  final AppLocalizations Function() texts;

  /// The active modules; each has its own routines.
  final List<String> modules;
  final DateTime Function() _clock;
  final bool _isIOS;

  Future<void>? _running;
  var _again = false;

  /// Zones the backend refused (e.g. `GMT` on some phones): not sent again
  /// in this session, so there is no loop; the server's zone stays.
  final _refused = <String>{};

  /// `null` until known.
  ReminderPermission? get permission => _permission;
  ReminderPermission? _permission;

  /// Whether the alarm of a routine may ring; `null` until known, and on
  /// iOS, where the app has no alarm.
  AlarmState? get alarmState => _alarmState;
  AlarmState? _alarmState;

  /// A tap on a reminder that is not handled yet.
  final pendingTap = ValueNotifier<ReminderTap?>(null);

  /// Counts the changes of routines and logs, wherever they were made (on a
  /// screen, by a reminder button in the background, a new time zone): the
  /// routines tab reloads when it changes.
  final dataChanged = ValueNotifier<int>(0);

  /// Modules whose shell is open, with how often (a shell registers
  /// itself). A tap on a reminder of an open module is handled there.
  final _openModules = <String, int>{};

  void moduleOpened(String module) =>
      _openModules[module] = (_openModules[module] ?? 0) + 1;

  void moduleClosed(String module) {
    final count = (_openModules[module] ?? 1) - 1;
    if (count <= 0) {
      _openModules.remove(module);
    } else {
      _openModules[module] = count;
    }
  }

  bool isModuleOpen(String module) => _openModules.containsKey(module);

  /// A routine or a log has changed: the lists that are open load again, and
  /// the reminders are planned again. Not left to the page that made the
  /// change: it can be closed before the server answers.
  void changed() {
    if (_disposed) return;
    dataChanged.value++;
    refresh();
  }

  var _disposed = false;

  /// Brings everything up to date. Errors (no network, …) are swallowed:
  /// the next refresh tries again.
  Future<void> refresh() {
    if (_running != null) {
      _again = true;
      return _running!;
    }
    return _running = _loop().whenComplete(() => _running = null);
  }

  Future<void> _loop() async {
    do {
      _again = false;
      await _once();
    } while (_again);
  }

  Future<void> _once() async {
    if (session.phase != SessionPhase.ready) return;
    await _syncTimeZone();
    await _updatePermission();
    if (_permission == ReminderPermission.granted) await _plan();
  }

  Future<void> _syncTimeZone() async {
    final phone = await deviceTimeZone.name();
    final user = session.user;
    if (phone == null ||
        phone.isEmpty ||
        user == null ||
        user.timeZone == phone ||
        _refused.contains(phone)) {
      return;
    }
    try {
      await session.updateTimeZone(phone);
      // Routines compute in the new zone: "today", the progress and the
      // occurrences change. A screen that loaded while the request ran
      // still shows the old zone, so it loads again.
      dataChanged.value++;
    } on ApiException catch (e) {
      if (e.code == ErrorCode.invalidRequest) _refused.add(phone);
    }
  }

  Future<void> _updatePermission() async {
    final now = await reminders.permission();
    final alarms = _isIOS ? null : await reminders.alarmState();
    if (now != _permission || alarms != _alarmState) {
      _permission = now;
      _alarmState = alarms;
      notifyListeners();
    }
  }

  Future<void> _plan() async {
    final known = await replanReminders(
      api: session.api,
      modules: modules,
      reminders: reminders,
      l10n: texts(),
      clock: _clock,
      isIOS: _isIOS,
      lastKnown: _lastKnown,
      // A session that ended while loading plans nothing more, and what was
      // loaded before a change is out of date: the next run loads again.
      proceed: () => session.phase == SessionPhase.ready && !_again,
    );
    if (known != null) _lastKnown = known;
  }

  /// Reminder ID → routine of every occurrence of the last run, to remove
  /// the shown reminders of a routine that was deleted since.
  var _lastKnown = <int, String>{};

  /// Asks for the permission; if Android no longer asks, opens the
  /// settings. Plans the reminders when it is granted.
  Future<ReminderPermission> requestPermission({
    bool openSettings = false,
  }) async {
    var result = await reminders.requestPermission();
    if (result != ReminderPermission.granted && openSettings) {
      await reminders.openSettings();
      result = await reminders.permission();
    }
    _permission = result;
    notifyListeners();
    if (result == ReminderPermission.granted) await refresh();
    return result;
  }

  /// Opens the system page on which the user allows alarms, and plans anew
  /// when the user is back.
  Future<AlarmState> requestAlarms() async {
    final result = await reminders.requestAlarms();
    await refresh();
    return result;
  }

  /// A tap on a reminder (also the one that started the app).
  void handleTap(ReminderTap tap) {
    if (tap.kind == ReminderKind.ring) unawaited(_keepOne(tap));
    pendingTap.value = tap;
  }

  /// The phone removes a ring with the tap on it. The occurrence of an alarm
  /// keeps a silent reminder until it is answered.
  Future<void> _keepOne(ReminderTap tap) async {
    try {
      await reminders.inTurn(() => keepOneReminder(reminders, tap));
    } on Exception {
      // The next one still planned comes.
    }
  }

  /// The reminders of an occurrence that was just logged in the app or that
  /// has nothing to answer any more, also the rings still to come.
  Future<void> cancelReminderOf(String routineId, DateTime dueAt) =>
      reminders.inTurn(() async {
        for (final id in reminderIdsOf(occurrenceKey(routineId, dueAt))) {
          await reminders.cancel(id);
        }
      });

  /// Shows the reminder of an open occurrence of today at once (debug only,
  /// see [reminderForToday]). Loads the occurrences itself, so the day is
  /// the user's today even after midnight. `false` if no occurrence of
  /// today is open; an [ApiException] reaches the caller.
  Future<bool> showNextNow() async {
    if (modules.isEmpty) return false;
    final routines = <Routine>[];
    final occurrences = <Occurrence>[];
    late PlainDate today;
    for (final module in modules) {
      routines.addAll(await session.api.listRoutines(module: module));
      final list = await session.api.listOccurrences(module: module);
      occurrences.addAll(list.occurrences);
      today = list.from; // without `from` in the request: the user's today
    }
    final reminder = reminderForToday(
      l10n: texts(),
      occurrences: occurrences,
      routines: routines,
      today: today,
      now: _clock(),
      isIOS: _isIOS,
    );
    if (reminder == null) return false;
    await reminders.showNow(reminder);
    return true;
  }

  /// At the end of a session: every reminder is removed, a tap not yet
  /// handled is dropped, and nothing of the previous user stays.
  ///
  /// A refresh under way is waited for first: otherwise its plan could go
  /// on after the reminders were removed, and the previous user's reminders
  /// would stay. A run queued after it plans nothing, because the session
  /// is no longer ready. A reminder that is just being shown is waited for
  /// too ([Reminders.inTurn]).
  Future<void> clear() async {
    pendingTap.value = null;
    if (_running case final running?) {
      try {
        await running;
      } on Object {
        // Its outcome no longer matters; everything is removed below.
      }
    }
    _refused.clear();
    _lastKnown = {};
    _permission = null;
    _alarmState = null;
    pendingTap.value = null;
    await reminders.inTurn(reminders.clear);
  }

  @override
  void dispose() {
    _disposed = true;
    pendingTap.dispose();
    dataChanged.dispose();
    super.dispose();
  }
}

/// Makes the [RoutineSync] available below the MaterialApp. Widgets that
/// use [of] rebuild when it changes (e.g. the permission).
class RoutineSyncScope extends InheritedNotifier<RoutineSync> {
  const RoutineSyncScope({
    super.key,
    required RoutineSync sync,
    required super.child,
  }) : super(notifier: sync);

  /// `null` outside the app (e.g. a screen tested on its own).
  static RoutineSync? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<RoutineSyncScope>()?.notifier;
}

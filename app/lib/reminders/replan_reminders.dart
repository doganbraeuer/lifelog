import '../api/api_client.dart';
import '../api/api_exception.dart';
import '../l10n/app_localizations.dart';
import '../model/plain_date.dart';
import '../model/routine.dart';
import '../platform/reminders.dart';
import 'alarm_rings.dart';
import 'reminder_plan.dart';

/// Plans the reminders anew from the server (docs/API.md 3.16, "Reminders
/// in the app", points 1–2): loads the routines and the occurrences of today
/// and the next six days of [modules] with [api], and replaces the planned
/// reminders by those of the open occurrences ([planReminders]), with the
/// texts of [l10n]. One that is due but not shown yet stays
/// ([staysPlanned]).
///
/// A routine with an alarm rings if the phone allows it
/// ([Reminders.alarmState]); otherwise it gets a normal reminder. The rings
/// still to come of an occurrence that is due stay as long as its routine
/// has an alarm that may ring; without them one silent reminder stays.
///
/// One more reminder asks to open the app before the plan ends
/// ([openAppAt]). Every new plan replaces it, also one already shown.
///
/// Shown reminders are removed if their occurrence is no longer open
/// (logged, skipped, paused), or if their routine is in [lastKnown] (the
/// occurrences of the last run) but no longer on the server (deleted). A
/// shown reminder of an open occurrence, or of an older day, stays.
///
/// Used by `RoutineSync` in the app and by the reminder buttons in the
/// background, so that the seven planned days move on even if the app is
/// never opened.
///
/// Returns reminder ID → routine of every occurrence loaded, the next
/// [lastKnown]. Returns `null` and changes nothing if loading fails (no
/// network, an error of the backend), or if [proceed] answers `false` after
/// loading (e.g. the session ended meanwhile).
Future<Map<int, String>?> replanReminders({
  required ApiClient api,
  required List<String> modules,
  required Reminders reminders,
  required AppLocalizations l10n,
  required DateTime now,
  required bool isIOS,
  Map<int, String> lastKnown = const {},
  bool Function()? proceed,
}) async {
  final routines = <Routine>[];
  final occurrences = <Occurrence>[];
  PlainDate? today;
  PlainDate? lastDay;
  try {
    for (final module in modules) {
      routines.addAll(await api.listRoutines(module: module));
      final list = await api.listOccurrences(module: module);
      occurrences.addAll(list.occurrences);
      today = list.from; // without `from` in the request: the user's today
      lastDay = list.to;
    }
  } on ApiException {
    return null; // keep the planned reminders
  }
  if (proceed != null && !proceed()) return null;
  List<int> idsOf(Occurrence o) =>
      reminderIdsOf(occurrenceKey(o.routineId, o.dueAt));
  final routineIds = {for (final r in routines) r.id};
  final remove = {
    for (final o in occurrences)
      if (!o.isOpen) ...idsOf(o),
    for (final MapEntry(key: id, value: routineId) in lastKnown.entries)
      if (!routineIds.contains(routineId)) id,
  };
  final withAlarm = {
    for (final r in routines)
      if (r.alarm) r.id,
  };

  /// `false`: the phone refused the rings.
  Future<bool> replan({required bool canRing}) async {
    final plan = planReminders(
      l10n: l10n,
      occurrences: occurrences,
      routines: routines,
      now: now,
      isIOS: isIOS,
      canRing: canRing,
    );
    final planned = {for (final r in plan) r.id};
    final cancel = <int>{};
    final silenced = <ReminderTap>[];
    for (final PendingReminder(:id, :tap) in await reminders.pending()) {
      if (planned.contains(id)) continue;
      if (id == testAlarmId || id == openAppReminderId) continue;
      final stays =
          tap != null &&
          today != null &&
          staysPlanned(
            tap,
            occurrences: occurrences,
            routines: routines,
            today: today,
            now: now,
          );
      final mayRing = canRing && withAlarm.contains(tap?.routineId);
      if (stays && (tap.kind != ReminderKind.ring || mayRing)) continue;
      cancel.add(id);
      if (stays) silenced.add(tap);
    }
    if (!await reminders.apply(plan, cancel: cancel, remove: remove)) {
      return false;
    }
    for (final tap in silenced) {
      await keepOneReminder(reminders, tap);
    }
    return true;
  }

  final canRing =
      withAlarm.isNotEmpty &&
      !isIOS &&
      await reminders.alarmState() == AlarmState.ready;
  if (!await replan(canRing: canRing)) await replan(canRing: false);
  await reminders.planOpenApp(
    lastDay == null
        ? null
        : openAppAt(
            occurrences: occurrences,
            routines: routines,
            lastDay: lastDay,
            now: now,
          ),
  );
  return {
    for (final o in occurrences)
      for (final id in idsOf(o)) id: o.routineId,
  };
}

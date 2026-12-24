import 'dart:convert';

import '../l10n/app_localizations.dart';
import '../l10n/routine_texts.dart';
import '../model/json_helpers.dart' show formatTimestamp;
import '../model/plain_date.dart';
import '../model/routine.dart';

// Which reminders the phone plans, as a pure function (docs/API.md 3.16,
// "Reminders in the app"). The platform part is in platform/reminders.dart.

/// At most this many planned reminders: iOS keeps only 64 per app, and
/// some Android phones limit alarms too. With many hourly routines the
/// window of seven days shrinks; every start of the app plans again.
const maxPlannedReminders = 60;

/// IDs of the buttons; the same values as the log's `status`.
const reminderActionDone = 'done';
const reminderActionSkipped = 'skipped';
const reminderActionAmount = 'amount';

/// A reminder to plan for one occurrence.
class PlannedReminder {
  const PlannedReminder({
    required this.id,
    required this.dueAt,
    required this.module,
    required this.routineId,
    required this.title,
    required this.body,
    required this.withAmountButton,
  });

  /// Stable for the occurrence, so that a reminder can be removed after a
  /// log without knowing the rest of the plan.
  final int id;

  /// When it should come (the occurrence's `dueAt`, UTC).
  final DateTime dueAt;
  final String module;
  final String routineId;
  final String title;
  final String body;

  /// „Andere Menge“ only for a routine with an amount.
  final bool withAmountButton;

  /// IDs and the point in time, never a name: Android stores the payload
  /// with the planned notification.
  String get payload => reminderPayload(module, routineId, dueAt);

  @override
  String toString() => 'PlannedReminder($id)';
}

/// A reminder the phone has planned, as the phone reports it.
class PendingReminder {
  const PendingReminder({required this.id, required this.tap});

  final int id;

  /// The occurrence it is about, or `null` if it belongs to none.
  final ReminderTap? tap;

  @override
  String toString() => 'PendingReminder($id)';
}

String reminderPayload(String module, String routineId, DateTime dueAt) =>
    jsonEncode({'m': module, 'r': routineId, 'd': formatTimestamp(dueAt)});

/// A tap on a reminder or one of its buttons.
class ReminderTap {
  const ReminderTap({
    required this.module,
    required this.routineId,
    required this.dueAt,
    this.actionId,
    this.notificationId,
  });

  /// `null` if the payload is not one of ours.
  static ReminderTap? fromPayload(
    String? payload, {
    String? actionId,
    int? notificationId,
  }) {
    if (payload == null) return null;
    try {
      final json = jsonDecode(payload);
      if (json case {
        'm': final String module,
        'r': final String routineId,
        'd': final String due,
      }) {
        final dueAt = DateTime.tryParse(due);
        if (dueAt == null) return null;
        return ReminderTap(
          module: module,
          routineId: routineId,
          dueAt: dueAt.toUtc(),
          actionId: actionId == null || actionId.isEmpty ? null : actionId,
          notificationId: notificationId,
        );
      }
    } on FormatException {
      // Not ours.
    }
    return null;
  }

  final String module;
  final String routineId;
  final DateTime dueAt;

  /// [reminderActionDone], [reminderActionSkipped], [reminderActionAmount],
  /// or `null` for a tap on the reminder itself.
  final String? actionId;
  final int? notificationId;

  /// The occurrence it is about, for comparing with the open ones.
  String get key => occurrenceKey(routineId, dueAt);

  @override
  String toString() => 'ReminderTap($routineId, ${actionId ?? 'open'})';
}

/// One occurrence: routine and point in time.
String occurrenceKey(String routineId, DateTime dueAt) =>
    '$routineId|${formatTimestamp(dueAt)}';

/// The ID of an occurrence's reminder: 31 bits of FNV-1a over [key].
int reminderId(String key) {
  var hash = 0x811c9dc5;
  for (final unit in utf8.encode(key)) {
    hash ^= unit;
    hash = (hash * 0x01000193) & 0xffffffff;
  }
  return hash & 0x7fffffff;
}

/// The reminders for [occurrences] (`GET /routines/occurrences`, today and
/// the next six days):
///
/// - only `open` occurrences whose `dueAt` lies after [now] (never `done`,
///   `skipped` or `paused`), of a routine in [routines];
/// - the nearest first (by `dueAt`, then routine), at most [max];
/// - Android: the routine's name as title and „08:00 · 2 Stück –
///   erledigt?“ as text, hidden on a locked screen by `visibility: private`;
///   iOS: no name at all („Zeit für deine Routine · 08:00“), because iOS
///   shows previews on the lock screen depending on the user's setting;
/// - the texts are those of [l10n]. The phone stores them with the planned
///   reminder, so a new language needs a new plan.
List<PlannedReminder> planReminders({
  required AppLocalizations l10n,
  required List<Occurrence> occurrences,
  required List<Routine> routines,
  required DateTime now,
  required bool isIOS,
  int max = maxPlannedReminders,
}) {
  final byId = {for (final r in routines) r.id: r};
  final candidates = [
    for (final o in occurrences)
      if (o.isOpen && o.dueAt.isAfter(now) && byId.containsKey(o.routineId)) o,
  ]..sort(_byTimeThenRoutine);
  final used = <int>{};
  final plan = <PlannedReminder>[];
  for (final o in candidates.take(max)) {
    var id = reminderId(occurrenceKey(o.routineId, o.dueAt));
    while (!used.add(id)) {
      id = (id + 1) & 0x7fffffff; // collision: the next free one
    }
    plan.add(_reminder(l10n, o, byId[o.routineId]!, id, isIOS));
  }
  return plan;
}

/// Whether a planned reminder of [occurrence] stays although no new plan
/// contains it: it is due ([now]), but Android still holds it back, and the
/// occurrence is still to be answered. [planReminders] takes only
/// occurrences to come, so without this rule opening the app in these
/// minutes would delete the reminder.
///
/// [occurrences] and [routines] are what the server answered, [today] its
/// first day (`from`). The occurrence must be `open` in it. One before
/// [today] is not in it (just after midnight): it stays while its routine
/// is active or ended. A later one that is missing no longer exists: its
/// routine was changed.
bool staysPlanned(
  ReminderTap occurrence, {
  required List<Occurrence> occurrences,
  required List<Routine> routines,
  required PlainDate today,
  required DateTime now,
}) {
  if (occurrence.dueAt.isAfter(now)) return false;
  for (final o in occurrences) {
    if (o.routineId == occurrence.routineId &&
        o.dueAt.isAtSameMomentAs(occurrence.dueAt)) {
      return o.isOpen;
    }
  }
  final start = _startOf(today, occurrences);
  if (start != null && !occurrence.dueAt.isBefore(start)) return false;
  return routines.any(
    (r) =>
        r.id == occurrence.routineId &&
        (r.status == RoutineStatus.active || r.status == RoutineStatus.ended),
  );
}

/// When [today] began in the user's time zone, computed from an occurrence,
/// whose `dueAt`, `date` and `time` the server sends; `null` without one.
/// On a day with a clock change it can be an hour off, which only matters
/// for an occurrence in that hour around midnight.
DateTime? _startOf(PlainDate today, List<Occurrence> occurrences) {
  if (occurrences.isEmpty) return null;
  final o = occurrences.reduce((a, b) => a.dueAt.isAfter(b.dueAt) ? b : a);
  final [hours, minutes] = [
    for (final part in o.time.split(':')) int.parse(part),
  ];
  return o.dueAt.subtract(
    Duration(days: _daysBetween(today, o.date), hours: hours, minutes: minutes),
  );
}

int _daysBetween(PlainDate from, PlainDate to) => DateTime.utc(
  to.year,
  to.month,
  to.day,
).difference(DateTime.utc(from.year, from.month, from.day)).inDays;

/// For „Nächste Erinnerung jetzt zeigen“ (debug builds only): the reminder
/// of an open occurrence of [today], with the same ID and text as a planned
/// one; `null` if no occurrence of today is open.
///
/// It is the next one still to come today, or, if none is left, the last
/// overdue one. Never one of a later day: the backend refuses a log for a
/// day after today (docs/API.md 3.26), so „Ja“ on it would fail.
///
/// [today] is the user's today as the server reports it (`from` of
/// `GET /routines/occurrences`), compared with each occurrence's `date`.
PlannedReminder? reminderForToday({
  required AppLocalizations l10n,
  required List<Occurrence> occurrences,
  required List<Routine> routines,
  required PlainDate today,
  required DateTime now,
  required bool isIOS,
}) {
  final byId = {for (final r in routines) r.id: r};
  final candidates = [
    for (final o in occurrences)
      if (o.isOpen && o.date == today && byId.containsKey(o.routineId)) o,
  ]..sort(_byTimeThenRoutine);
  if (candidates.isEmpty) return null;
  final o = candidates.firstWhere(
    (o) => o.dueAt.isAfter(now),
    orElse: () => candidates.last,
  );
  final id = reminderId(occurrenceKey(o.routineId, o.dueAt));
  return _reminder(l10n, o, byId[o.routineId]!, id, isIOS);
}

int _byTimeThenRoutine(Occurrence a, Occurrence b) {
  final byTime = a.dueAt.compareTo(b.dueAt);
  return byTime != 0 ? byTime : a.routineId.compareTo(b.routineId);
}

PlannedReminder _reminder(
  AppLocalizations l10n,
  Occurrence o,
  Routine routine,
  int id,
  bool isIOS,
) {
  final amount = routine.amount;
  return PlannedReminder(
    id: id,
    dueAt: o.dueAt,
    module: routine.module,
    routineId: routine.id,
    title: isIOS ? l10n.reminderPrivateTitle : routine.name,
    body: isIOS
        ? l10n.reminderPrivateText(o.time)
        : amount == null
        ? l10n.reminderText(o.time)
        : l10n.reminderTextAmount(
            o.time,
            amountWithUnit(l10n, amount, routine.unit),
          ),
    withAmountButton: amount != null,
  );
}

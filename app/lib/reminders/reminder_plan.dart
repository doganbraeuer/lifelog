import 'dart:convert';

import '../l10n/app_localizations.dart';
import '../l10n/routine_texts.dart';
import '../model/json_helpers.dart' show formatTimestamp;
import '../model/plain_date.dart';
import '../model/routine.dart';

// Which reminders the phone plans, as a pure function (docs/API.md 3.16,
// "Reminders in the app"). The platform part is in platform/reminders.dart.

/// Reminders for at most this many occurrences: iOS keeps only 64 per app,
/// and some Android phones limit alarms too. With many hourly routines the
/// window of seven days shrinks; every start of the app plans again.
const maxPlannedReminders = 60;

/// How a reminder comes.
enum ReminderKind {
  /// About at its time, with the sound of the phone's notifications.
  normal,

  /// „Wecker“: exactly at its time, with the alarm's sound, for
  /// [ringDuration] or until it is answered or silenced.
  ring,

  /// Without a sound, about at its time: what stays of an alarm to answer.
  silent,
}

/// When an alarm rings, counted from its start.
const ringTimes = [Duration.zero, Duration(minutes: 10), Duration(minutes: 20)];

/// A ring ends by itself after this time.
const ringDuration = Duration(minutes: 1);

/// When the [ReminderKind.silent] one is planned, counted from the start:
/// after the end of the last ring. Usually it is already shown then
/// (alarm_rings.dart). It is the net for a phone that lost the rings:
/// Android deletes exact alarms, and only these, when the permission for
/// them is taken away.
const silentAfter = Duration(minutes: 22);

/// „In 10 Minuten“: the alarm starts again this much later.
const snoozeDuration = Duration(minutes: 10);

/// How late a ring, or any other reminder, may still come after a restart,
/// an update of the app, a forced stop or a lost permission. An older one
/// never comes: its text names only a time, so the 08:00 of yesterday would
/// look like today's.
///
/// `ReminderBootReceiver.kt` has the same limits for the list the phone
/// plans again before the app has run (test/platform/boot_receiver_test.dart
/// compares them); [staysPlanned] has them for a new plan.
const ringLateAtMost = Duration(hours: 1);
const reminderLateAtMost = Duration(hours: 12);

/// Only the nearest occurrences with an alarm get every ring: three a day
/// for a week. A later one rings once until the next plan, which every start
/// of the app and every answer makes. So at most 60 occurrences with an
/// alarm need 60 × 2 + 21 × 2 = 162 planned reminders, and an alarm that is
/// under way ([planDueAlarms]) at most four more; Android allows an app 500.
const maxRepeatedAlarms = 21;

/// „Probealarm“ in the form: its ID, which no new plan touches, and when it
/// rings, so that there is time to lock the phone.
const testAlarmId = 2;
const testAlarmDelay = Duration(seconds: 10);

/// The reminder that asks to open the app before the plan ends
/// ([openAppAt]): its ID, how long after an appointment it comes, and the
/// latest time after a plan.
const openAppReminderId = 3;
const openAppAfter = Duration(minutes: 30);
const openAppWithin = Duration(days: 6);

/// IDs of the buttons; the same values as the log's `status`.
const reminderActionDone = 'done';
const reminderActionSkipped = 'skipped';
const reminderActionAmount = 'amount';

/// „In 10 Minuten“ of an alarm; nothing is logged.
const reminderActionSnooze = 'snooze';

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
    this.kind = ReminderKind.normal,
    DateTime? at,
    this.snoozedTo,
    this.quiet = false,
  }) : at = at ?? dueAt;

  /// Stable for the occurrence, so that a reminder can be removed after a
  /// log without knowing the rest of the plan.
  final int id;

  /// The occurrence's `dueAt`, UTC.
  final DateTime dueAt;

  /// When it should come: [dueAt], or later for the further rings of an
  /// alarm and the silent reminder after them.
  final DateTime at;
  final ReminderKind kind;

  /// See [ReminderTap.snoozedTo] and [ReminderTap.quiet].
  final DateTime? snoozedTo;
  final bool quiet;
  final String module;
  final String routineId;
  final String title;
  final String body;

  /// „Andere Menge“ only for a routine with an amount, and not with an
  /// alarm: Android shows at most three buttons.
  final bool withAmountButton;

  /// The occurrence it is about, see [occurrenceKey].
  String get key => occurrenceKey(routineId, dueAt);

  /// IDs and points in time, never a name: Android stores the payload with
  /// the planned notification.
  String get payload => reminderPayload(
    module,
    routineId,
    dueAt,
    kind: kind,
    at: at,
    snoozedTo: snoozedTo,
    quiet: quiet,
  );

  /// The same occurrence and text as [kind], under [id] at [at].
  PlannedReminder _as(
    ReminderKind kind, {
    required int id,
    required DateTime at,
    DateTime? snoozedTo,
    bool quiet = false,
  }) => PlannedReminder(
    id: id,
    dueAt: dueAt,
    module: module,
    routineId: routineId,
    title: title,
    body: body,
    withAmountButton: kind == ReminderKind.normal && withAmountButton,
    kind: kind,
    at: at,
    snoozedTo: snoozedTo,
    quiet: quiet,
  );

  @override
  String toString() => 'PlannedReminder($id)';
}

/// A reminder the phone has planned, as the phone reports it.
class PendingReminder {
  const PendingReminder({
    required this.id,
    required this.title,
    required this.body,
    required this.tap,
  });

  final int id;
  final String title;
  final String body;

  /// The occurrence it is about, or `null` if it belongs to none.
  final ReminderTap? tap;

  @override
  String toString() => 'PendingReminder($id)';
}

String reminderPayload(
  String module,
  String routineId,
  DateTime dueAt, {
  ReminderKind kind = ReminderKind.normal,
  DateTime? at,
  DateTime? snoozedTo,
  bool quiet = false,
}) => jsonEncode({
  'm': module,
  'r': routineId,
  'd': formatTimestamp(dueAt),
  if (kind != ReminderKind.normal) 'k': kind.name,
  if (at != null && at != dueAt) 't': formatTimestamp(at),
  if (snoozedTo != null) 's': formatTimestamp(snoozedTo),
  if (quiet) 'q': true,
});

/// A tap on a reminder or one of its buttons.
class ReminderTap {
  const ReminderTap({
    required this.module,
    required this.routineId,
    required this.dueAt,
    this.kind = ReminderKind.normal,
    DateTime? at,
    this.snoozedTo,
    this.quiet = false,
    this.actionId,
    this.notificationId,
  }) : at = at ?? dueAt;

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
        DateTime? time(Object? value) =>
            value is String ? DateTime.tryParse(value)?.toUtc() : null;
        return ReminderTap(
          module: module,
          routineId: routineId,
          dueAt: dueAt.toUtc(),
          kind:
              ReminderKind.values.asNameMap()[json['k']] ?? ReminderKind.normal,
          at: time(json['t']),
          snoozedTo: time(json['s']),
          quiet: json['q'] == true,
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

  /// What it was, or is planned as.
  final ReminderKind kind;

  /// When it was planned for: [dueAt], or later ([PlannedReminder.at]).
  final DateTime at;

  /// When the alarm starts again after „In 10 Minuten“; `null` for one that
  /// started at [dueAt]. With [quiet] it is what the user has changed about
  /// this alarm: the phone keeps it only here, and a new plan goes on from
  /// it ([planDueAlarms]).
  final DateTime? snoozedTo;

  /// The user has answered, but the server does not know it (no network): no
  /// further ring, only the silent reminder.
  final bool quiet;

  /// [reminderActionDone], [reminderActionSkipped], [reminderActionAmount],
  /// [reminderActionSnooze], or `null` for a tap on the reminder itself.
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

/// The IDs of every reminder an occurrence can have, by [occurrenceKey]:
/// one per ring in the order of [ringTimes], then the silent one. A normal
/// reminder has the first.
List<int> reminderIdsOf(String key) => [
  reminderId(key),
  for (var i = 2; i <= ringTimes.length + 1; i++) reminderId('$key|$i'),
];

/// The reminders of an alarm that starts at [start], with the occurrence and
/// the text of [reminder]: a ring at each of [ringTimes] (only the first
/// without [repeat], none if [quiet]), and the silent one after them. No
/// ring at or after [next], the routine's next occurrence, which rings
/// itself then. A [start] other than the occurrence's is a snoozed one.
List<PlannedReminder> alarmReminders(
  PlannedReminder reminder, {
  required DateTime start,
  required DateTime? next,
  bool repeat = true,
  bool quiet = false,
}) {
  final ids = reminderIdsOf(reminder.key);
  PlannedReminder planned(ReminderKind kind, int id, Duration after) =>
      reminder._as(
        kind,
        id: id,
        at: start.add(after),
        snoozedTo: start == reminder.dueAt ? null : start,
        quiet: quiet,
      );
  return [
    for (final (i, after) in ringTimes.indexed)
      if (!quiet &&
          (i == 0 || repeat) &&
          (next == null || start.add(after).isBefore(next)))
        planned(ReminderKind.ring, ids[i], after),
    planned(ReminderKind.silent, ids.last, silentAfter),
  ];
}

/// The reminders for [occurrences] (`GET /routines/occurrences`, today and
/// the next six days):
///
/// - only `open` occurrences whose `dueAt` lies after [now] (never `done`,
///   `skipped` or `paused`), of a routine in [routines];
/// - the nearest first (by `dueAt`, then routine), for at most [max]
///   occurrences;
/// - of a routine with an alarm, if the phone may ring ([canRing]): the
///   rings and the silent one of [alarmReminders]; otherwise a normal one,
///   as for every other routine;
/// - Android: the routine's name as title and „08:00 · 2 Stück –
///   erledigt?“ as text, hidden on a locked screen by `visibility: private`;
///   iOS: no name at all („Zeit für deine Routine · 08:00“), because iOS
///   shows previews on the lock screen depending on the user's setting;
/// - the texts are those of [l10n]. The phone stores them with the planned
///   reminder, so a new language needs a new plan.
///
/// [taken] are the IDs of the alarms already due ([planDueAlarms]).
List<PlannedReminder> planReminders({
  required AppLocalizations l10n,
  required List<Occurrence> occurrences,
  required List<Routine> routines,
  required DateTime now,
  required bool isIOS,
  bool canRing = false,
  int max = maxPlannedReminders,
  Set<int> taken = const {},
}) {
  final byId = {for (final r in routines) r.id: r};
  final candidates = _toCome(occurrences, routines, now);
  final used = {testAlarmId, openAppReminderId, ...taken};
  final plan = <PlannedReminder>[];
  var alarms = 0;
  for (final (i, o) in candidates.take(max).indexed) {
    final routine = byId[o.routineId]!;
    final reminder = _reminder(l10n, o, routine, isIOS);
    final reminders = routine.alarm && canRing
        ? alarmReminders(
            reminder,
            start: o.dueAt,
            next: candidates
                .skip(i + 1)
                .where((later) => later.routineId == o.routineId)
                .firstOrNull
                ?.dueAt,
            repeat: alarms++ < maxRepeatedAlarms,
          )
        : [reminder];
    for (final r in reminders) {
      var id = r.id;
      while (!used.add(id)) {
        id = (id + 1) & 0x7fffffff; // collision: the next free one
      }
      plan.add(id == r.id ? r : r._as(r.kind, id: id, at: r.at));
    }
  }
  return plan;
}

/// What is still to come after [now] of the alarms that are due and not
/// answered: every new plan plans it again, so an alarm rings on whatever
/// happened since it started (an answer taken back, a pause, a forced stop,
/// the permission away and back, …).
///
/// These are the open [occurrences] with an alarm that may ring, and those
/// of which [pending] still names something of an alarm: the phone's list,
/// only what [staysPlanned]. One from before today is only there; its text
/// is taken from there too. An occurrence from before its routine was made
/// is left out.
///
/// Two things go on as the user has chosen: a snoozed alarm from its new
/// start ([ReminderTap.snoozedTo]), and one answered without network with
/// the silent reminder only ([ReminderTap.quiet]). Both end with an answer
/// that arrives or a pause, because nothing of the alarm is planned then.
///
/// If the alarm may not ring any more ([canRing], or the user turned it
/// off), the silent reminder comes; for a snoozed one that has not started
/// again a normal one at that time, as [snoozeAlarm] plans it.
List<PlannedReminder> planDueAlarms({
  required AppLocalizations l10n,
  required List<Occurrence> occurrences,
  required List<Routine> routines,
  required List<PendingReminder> pending,
  required DateTime now,
  required bool canRing,
}) {
  final byId = {for (final r in routines) r.id: r};
  final left = <String, List<ReminderTap>>{};
  final due = <String, PlannedReminder>{};
  for (final PendingReminder(:title, :body, :tap) in pending) {
    if (tap == null ||
        tap.kind == ReminderKind.normal && tap.snoozedTo == null) {
      continue;
    }
    (left[tap.key] ??= []).add(tap);
    due[tap.key] = PlannedReminder(
      id: reminderId(tap.key),
      dueAt: tap.dueAt,
      module: tap.module,
      routineId: tap.routineId,
      title: title,
      body: body,
      withAmountButton: false,
    );
  }
  for (final o in occurrences) {
    final routine = byId[o.routineId];
    if (routine == null || !o.isOpen || o.dueAt.isAfter(now)) continue;
    // Made after that time: like an alarm clock, it starts with the next one.
    if (routine.createdAt.isAfter(o.dueAt)) continue;
    final reminder = _reminder(l10n, o, routine, false);
    due[reminder.key] = reminder;
  }
  return [
    for (final MapEntry(:key, value: reminder) in due.entries)
      ..._stillToCome(
        reminder,
        left: left[key] ?? const [],
        occurrences: occurrences,
        now: now,
        mayRing: canRing && (byId[reminder.routineId]?.alarm ?? false),
      ),
  ];
}

/// What is still to come after [now] of one alarm that is due, for
/// [planDueAlarms]; [left] is what the phone still has planned of it.
List<PlannedReminder> _stillToCome(
  PlannedReminder reminder, {
  required List<ReminderTap> left,
  required List<Occurrence> occurrences,
  required DateTime now,
  required bool mayRing,
}) {
  if (!mayRing && left.isEmpty) return const []; // never was an alarm
  final snoozedTo = left.map((tap) => tap.snoozedTo).nonNulls.firstOrNull;
  final start = snoozedTo ?? reminder.dueAt;
  if (!mayRing && start.isAfter(now)) {
    return [
      reminder._as(
        ReminderKind.normal,
        id: reminder.id,
        at: start,
        snoozedTo: start,
      ),
    ];
  }
  return [
    for (final r in alarmReminders(
      reminder,
      start: start,
      next: _nextOpenAfter(
        snoozedTo?.subtract(snoozeDuration) ?? reminder.dueAt,
        reminder.routineId,
        occurrences,
      ),
      quiet: left.any((tap) => tap.quiet),
    ))
      if (r.at.isAfter(now) && (mayRing || r.kind == ReminderKind.silent)) r,
  ];
}

/// When the first open occurrence of the routine after [time] is due: from
/// then on that one rings, and an earlier one no longer does.
///
/// For a snoozed alarm [time] is the tap on „In 10 Minuten“, not its
/// `dueAt`. At 13:30 the user can put off the reminder of 08:00 while that
/// of 13:00 is unanswered too: 13:00 has rung by then and must not end the
/// rings from 13:40 on.
DateTime? _nextOpenAfter(
  DateTime time,
  String routineId,
  List<Occurrence> occurrences,
) => occurrences
    .where((o) => o.isOpen && o.routineId == routineId && o.dueAt.isAfter(time))
    .map((o) => o.dueAt)
    .fold(null, (a, b) => a == null || b.isBefore(a) ? b : a);

/// When the reminder to open the app should come, or `null` if no routine
/// goes on after [lastDay], the last day of [occurrences]. Without it the
/// reminders of a user who neither opens the app nor answers one would just
/// stop: only a new plan moves them on.
///
/// Half an hour after the first planned occurrence, on the last day that is
/// within [openAppWithin] and not after the last planned one ([max], see
/// [planReminders]). So it comes at a time of day the user has chosen, and
/// an answer to that occurrence makes a new plan before. At that time of day
/// usually no alarm rings: Android would put the two together and hide the
/// buttons on a locked screen. If nothing is planned, after [openAppWithin].
DateTime? openAppAt({
  required List<Occurrence> occurrences,
  required List<Routine> routines,
  required PlainDate lastDay,
  required DateTime now,
  int max = maxPlannedReminders,
}) {
  if (!routines.any((r) => _goesOnAfter(r, lastDay))) return null;
  final open = _toCome(occurrences, routines, now);
  var latest = now.add(openAppWithin);
  if (open.isEmpty) return latest;
  if (open.length > max && open[max - 1].dueAt.isBefore(latest)) {
    latest = open[max - 1].dueAt;
  }
  var at = open.first.dueAt.add(openAppAfter);
  while (true) {
    final later = at.add(const Duration(days: 1));
    if (later.isAfter(latest)) return at;
    at = later;
  }
}

/// Whether [routine] can have occurrences after [day]: not if it ends by
/// then, or is paused until it is resumed or to its end.
bool _goesOnAfter(Routine routine, PlainDate day) {
  final end = routine.endDate;
  if (end != null && end.compareTo(day) <= 0) return false;
  return !routine.pauses.any(
    (p) => p.until == null || (end != null && p.until!.compareTo(end) >= 0),
  );
}

/// Whether a planned reminder of [occurrence] stays although no new plan
/// contains it: it is due ([now]), but Android still holds it back, and the
/// occurrence is still to be answered. A new plan has only reminders to
/// come, so without this rule opening the app in these minutes would delete
/// the reminder. One that is too old goes ([ringLateAtMost],
/// [reminderLateAtMost]).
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
  final lateAtMost = occurrence.kind == ReminderKind.ring
      ? ringLateAtMost
      : reminderLateAtMost;
  if (now.difference(occurrence.at) > lateAtMost) return false;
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
  return _reminder(l10n, o, byId[o.routineId]!, isIOS);
}

/// The open occurrences after [now] of a routine in [routines], the nearest
/// first.
List<Occurrence> _toCome(
  List<Occurrence> occurrences,
  List<Routine> routines,
  DateTime now,
) {
  final known = {for (final r in routines) r.id};
  return [
    for (final o in occurrences)
      if (o.isOpen && o.dueAt.isAfter(now) && known.contains(o.routineId)) o,
  ]..sort(_byTimeThenRoutine);
}

int _byTimeThenRoutine(Occurrence a, Occurrence b) {
  final byTime = a.dueAt.compareTo(b.dueAt);
  return byTime != 0 ? byTime : a.routineId.compareTo(b.routineId);
}

PlannedReminder _reminder(
  AppLocalizations l10n,
  Occurrence o,
  Routine routine,
  bool isIOS,
) {
  final amount = routine.amount;
  return PlannedReminder(
    id: reminderId(occurrenceKey(o.routineId, o.dueAt)),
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

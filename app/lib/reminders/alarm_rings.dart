import '../platform/reminders.dart';
import 'reminder_plan.dart';

// The alarm of a routine („Wecker“) between and after its rings.
//
// A ring removes itself after a minute, and the reminder with it. So that
// there is always one to answer, the app shows the silent one when Android
// tells it that a ring has ended, also while the app is closed
// (reminder_action.dart). There is only ever one per occurrence: the silent
// one takes the ID of the next ring, which then replaces it in the same
// place, and after the last ring the ID of the planned silent one. (Two
// reminders at once would become a group, whose buttons Android hides on the
// lock screen until the group is opened.)
//
// Each of these functions reads the phone's list and then changes it, so
// they run in turn with everything else that does ([Reminders.inTurn]).

/// Shows the silent reminder of an alarm's occurrence, unless one of its
/// reminders is shown already. Nothing is planned for it any more once it
/// was answered; then nothing is shown either, and neither if the alarm was
/// snoozed since: it is quiet until it starts again.
///
/// The ring [tap] comes from has ended, was tapped or may not come any more:
/// it does not count as shown.
Future<void> keepOneReminder(Reminders reminders, ReminderTap tap) async {
  final others = {...reminderIdsOf(tap.key)}..remove(tap.notificationId);
  if ((await reminders.shown()).any((r) => others.contains(r.id))) return;
  final next = await _nextAfter(reminders, tap);
  if (next == null || next.tap?.snoozedTo != tap.snoozedTo) return;
  await reminders.showNow(_silent(tap, next.id, next.title, next.body));
  // A logout or an answer in the app does not wait for the background.
  if (await _nextAfter(reminders, tap) == null) {
    await reminders.cancel(next.id);
  }
}

/// The planned reminder of the same occurrence that comes next after [tap].
Future<PendingReminder?> _nextAfter(
  Reminders reminders,
  ReminderTap tap,
) async {
  final later = [
    for (final r in await reminders.pending())
      if (r.tap case final other?
          when other.key == tap.key && other.at.isAfter(tap.at))
        (other.at, r),
  ]..sort((a, b) => a.$1.compareTo(b.$1));
  return later.firstOrNull?.$2;
}

/// After a new plan: what is shown of an alarm under way moves to the ID of
/// what comes next of it ([due], as just planned), which then replaces it.
/// It can stand elsewhere, or be a normal reminder, if the alarm was turned
/// on, or allowed again, only after the reminder came. A ring is left alone:
/// [keepOneReminder] follows when it ends.
Future<void> makeWayForNext(
  Reminders reminders,
  List<PlannedReminder> due,
) async {
  if (due.isEmpty) return;
  final shown = await reminders.shown();
  final alarms = <String, List<PlannedReminder>>{};
  for (final r in due) {
    (alarms[r.key] ??= []).add(r);
  }
  for (final MapEntry(:key, value: coming) in alarms.entries) {
    final next = coming.first;
    final ids = reminderIdsOf(key);
    final own = [
      for (final r in shown)
        if (ids.contains(r.id)) r,
    ];
    final elsewhere = {
      for (final r in own)
        if (r.id != next.id) r.id,
    };
    if (elsewhere.isEmpty || own.any((r) => r.rings)) continue;
    // Cancelling a shown reminder also cancels what is planned under its ID.
    for (final id in elsewhere) {
      await reminders.cancel(id);
    }
    await reminders.apply(
      [
        for (final r in coming)
          if (elsewhere.contains(r.id)) r,
      ],
      cancel: const {},
      remove: const {},
    );
    if (elsewhere.length < own.length) continue; // one is in place already
    await reminders.showNow(
      _silent(
        ReminderTap.fromPayload(next.payload)!,
        next.id,
        next.title,
        next.body,
      ),
    );
  }
}

/// Ends the ringing of an occurrence that is being answered: no further
/// ring comes, and one silent reminder stays until the answer has arrived.
/// The planned one says so ([ReminderTap.quiet]), so that no new plan lets
/// the alarm ring again.
Future<void> stopRinging(Reminders reminders, ReminderTap tap) async {
  final [...rings, last] = reminderIdsOf(tap.key);
  final text = await _textOf(reminders, tap);
  if (text case (final title, final body)) {
    await reminders.showNow(_silent(tap, last, title, body));
  }
  for (final r in await reminders.pending()) {
    if (r.tap case final planned? when r.id == last && planned.key == tap.key) {
      await reminders.apply(
        [
          _silent(
            planned,
            last,
            r.title,
            r.body,
            at: planned.at,
            snoozedTo: planned.snoozedTo,
            quiet: true,
          ),
        ],
        cancel: const {},
        remove: const {},
      );
    }
  }
  for (final id in rings) {
    await reminders.cancel(id);
  }
}

/// „In 10 Minuten“: the reminder goes, and the alarm starts again in
/// [snoozeDuration], with every ring and under the same IDs. The occurrence
/// stays open and keeps its `dueAt`. No network is needed.
///
/// If the routine's next occurrence rings before that, the silent reminder
/// stays instead. If the phone may not ring any more, a normal reminder
/// comes then. Nothing happens if the occurrence was answered meanwhile.
Future<void> snoozeAlarm(
  Reminders reminders,
  ReminderTap tap, {
  required DateTime now,
}) async {
  final text = await _textOf(reminders, tap);
  if (text == null) return;
  final start = now.add(snoozeDuration);
  final later = [
    for (final r in await reminders.pending())
      if (r.tap case final other?
          when other.routineId == tap.routineId &&
              other.dueAt.isAfter(tap.dueAt))
        other.dueAt,
  ]..sort();
  final next = later.firstOrNull;
  if (next != null && !start.isBefore(next)) {
    return stopRinging(reminders, tap);
  }
  final ids = reminderIdsOf(tap.key);
  final reminder = PlannedReminder(
    id: ids.first,
    dueAt: tap.dueAt,
    module: tap.module,
    routineId: tap.routineId,
    title: text.$1,
    body: text.$2,
    withAmountButton: false,
    at: start,
    snoozedTo: start,
  );
  final plan = await reminders.alarmState() == AlarmState.ready
      ? alarmReminders(reminder, start: start, next: next)
      : [reminder];
  // Cancelling a shown reminder also cancels what is planned under its ID,
  // so that one is planned last. Until then the others are there already:
  // nothing is lost if Android ends the app halfway.
  final shown = {for (final r in await reminders.shown()) r.id};
  await reminders.apply(
    [
      for (final r in plan)
        if (!shown.contains(r.id)) r,
    ],
    cancel: {
      ...ids.where(shown.contains),
      ...ids.toSet().difference({for (final r in plan) r.id}),
    },
    remove: const {},
  );
  await reminders.apply(
    [
      for (final r in plan)
        if (shown.contains(r.id)) r,
    ],
    cancel: const {},
    remove: const {},
  );
}

/// Title and text of an occurrence, as they were planned: the network is not
/// needed for them, and the routine's name is stored nowhere else.
Future<(String, String)?> _textOf(Reminders reminders, ReminderTap tap) async {
  for (final r in await reminders.pending()) {
    if (r.tap?.key == tap.key) return (r.title, r.body);
  }
  final ids = reminderIdsOf(tap.key);
  for (final r in await reminders.shown()) {
    if (ids.contains(r.id)) return (r.title, r.body);
  }
  return null;
}

PlannedReminder _silent(
  ReminderTap tap,
  int id,
  String title,
  String body, {
  DateTime? at,
  DateTime? snoozedTo,
  bool quiet = false,
}) => PlannedReminder(
  id: id,
  dueAt: tap.dueAt,
  module: tap.module,
  routineId: tap.routineId,
  title: title,
  body: body,
  withAmountButton: false,
  kind: ReminderKind.silent,
  at: at,
  snoozedTo: snoozedTo,
  quiet: quiet,
);

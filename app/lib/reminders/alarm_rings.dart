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

/// Shows the silent reminder of an alarm's occurrence, unless one of its
/// reminders is shown already. Nothing is planned for it any more once it
/// was answered; then nothing is shown either.
///
/// The reminder [tap] comes from has ended or was tapped: the phone removes
/// it, so it does not count as shown.
Future<void> keepOneReminder(Reminders reminders, ReminderTap tap) async {
  final ids = reminderIdsOf(tap.key);
  final others = {...ids}..remove(tap.notificationId);
  if ((await reminders.shown()).any((r) => others.contains(r.id))) return;
  final planned = {
    for (final r in await reminders.pending())
      if (r.tap?.key == tap.key) r.id: r,
  };
  final next = ids.where(planned.containsKey).firstOrNull;
  if (next == null) return;
  await reminders.showNow(
    _silent(tap, next, planned[next]!.title, planned[next]!.body),
  );
}

/// Ends the ringing of an occurrence that is being answered: no further
/// ring comes, and one silent reminder stays until the answer has arrived.
Future<void> stopRinging(Reminders reminders, ReminderTap tap) async {
  final [...rings, last] = reminderIdsOf(tap.key);
  final text = await _textOf(reminders, tap);
  if (text case (final title, final body)) {
    await reminders.showNow(_silent(tap, last, title, body));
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

PlannedReminder _silent(ReminderTap tap, int id, String title, String body) =>
    PlannedReminder(
      id: id,
      dueAt: tap.dueAt,
      module: tap.module,
      routineId: tap.routineId,
      title: title,
      body: body,
      withAmountButton: false,
      kind: ReminderKind.silent,
    );

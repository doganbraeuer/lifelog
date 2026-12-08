import '../model/plain_date.dart';
import '../model/routine.dart';
import 'app_language.dart';
import 'app_localizations.dart';
import 'formats.dart';
import 'language_rules.dart';

// The sentences about routines in the app's language (docs/GLOSSARY.md,
// "UI terms"): the schedule in one line, amounts with their unit, the
// progress, when an occurrence is. Pure functions with the texts as a
// parameter, without a BuildContext, because the reminders need them in the
// background isolate too. Screens pass `context.l10n`.
//
// Times and dates come from the backend in the user's time zone; nothing
// here converts a time zone. The examples are German.

/// The schedule in one line (3.16: „the app can explain it in one line“):
/// „täglich um 08:00 und 20:00“, „jeden 2. Tag um 08:00“, „stündlich von
/// 08:00 bis 20:00“, „alle 3 Stunden von 08:00 bis 20:00“, „wöchentlich am Di
/// und Fr um 07:00“, „jede 2. Woche am Di und Fr um 07:00“.
String describeSchedule(AppLocalizations l, RoutineSchedule schedule) {
  final times = joinList(l, schedule.times);
  return switch (schedule.frequency) {
    Frequency.hourly => l.routineScheduleHourly(
      schedule.interval,
      schedule.windowStart ?? '',
      schedule.windowEnd ?? '',
    ),
    Frequency.daily => l.routineScheduleDaily(schedule.interval, times),
    Frequency.weekly => l.routineScheduleWeekly(
      schedule.interval,
      joinList(l, [
        for (final day in schedule.weekdays) formatWeekdayShort(day, l.locale),
      ]),
      times,
    ),
  };
}

/// The schedule with start and end for the preview in the form, e.g.
/// „Täglich um 08:00 und 20:00, bis 01.12.2026“. The start is named only if
/// it is not [today].
String describeRoutinePlan(
  AppLocalizations l,
  RoutineSchedule schedule,
  PlainDate start,
  PlainDate? end, {
  required PlainDate today,
}) {
  final plan = capitalize(describeSchedule(l, schedule));
  final from = start == today ? null : formatDate(start, l.locale);
  final until = end == null ? null : formatDate(end, l.locale);
  return switch ((from, until)) {
    (null, null) => plan,
    (final from?, null) => l.routinePlanFrom(plan, from),
    (null, final until?) => l.routinePlanUntil(plan, until),
    (final from?, final until?) => l.routinePlanFromUntil(plan, from, until),
  };
}

/// The amount with its unit: „2 Stück“, „250 ml“, „1 Tablette“, „20“
/// without a unit.
String amountWithUnit(AppLocalizations l, double amount, String? unit) {
  final number = formatLocalizedAmount(amount, l.locale);
  return unit == null
      ? number
      : l.amountWithUnit(number, unitFor(amount, unit, l.locale));
}

/// „heute 1 von 2“.
String progressToday(AppLocalizations l, ProgressCounts counts) =>
    l.routineProgressToday(counts.done, counts.due);

/// „Woche 5 von 7“.
String progressWeek(AppLocalizations l, ProgressCounts counts) =>
    l.routineProgressWeek(counts.done, counts.due);

/// „heute 1.250 von 3.250 ml“; `null` if the routine has no amount. The
/// target decides singular or plural: „6 von 7 Tabletten“, „1 von 1
/// Tablette“.
String? amountToday(AppLocalizations l, ProgressCounts counts, String? unit) =>
    _amount(l, counts, unit, l.routineProgressTodayAmount);

/// „Woche 6 von 7 Tabletten“; `null` if the routine has no amount.
String? amountWeek(AppLocalizations l, ProgressCounts counts, String? unit) =>
    _amount(l, counts, unit, l.routineProgressWeekAmount);

String? _amount(
  AppLocalizations l,
  ProgressCounts counts,
  String? unit,
  String Function(String done, String target) sentence,
) => switch ((counts.amountDone, counts.amountTarget)) {
  (final done?, final target?) => sentence(
    formatLocalizedAmount(done, l.locale),
    amountWithUnit(l, target, unit),
  ),
  _ => null,
};

/// „Tag 6 von 14“ for the period.
String periodDayText(AppLocalizations l, ProgressCounts period) =>
    l.routineProgressDay(period.day ?? 0, period.days ?? 0);

/// A date with its weekday, „Fr, 27.11.“. The weekday of a plain date does
/// not depend on a time zone.
String weekdayDate(AppLocalizations l, PlainDate date) =>
    l.routineWeekdayDate(DateTime.utc(date.year, date.month, date.day));

/// When an occurrence is, relative to [today]: „08:00“ today, „morgen,
/// 08:00“, otherwise „Fr, 27.11., 08:00“.
String occurrenceWhen(
  AppLocalizations l,
  Occurrence occurrence,
  PlainDate today,
) {
  // DateTime.utc normalizes day 32 to the next month; no time zone involved.
  final tomorrow = PlainDate.fromDateTime(
    DateTime.utc(today.year, today.month, today.day + 1),
  );
  if (occurrence.date == today) return occurrence.time;
  if (occurrence.date == tomorrow) {
    return l.routineWhenTomorrow(occurrence.time);
  }
  return l.routineWhenDate(weekdayDate(l, occurrence.date), occurrence.time);
}

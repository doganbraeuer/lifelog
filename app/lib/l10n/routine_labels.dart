// Status and interval of routines in the app's language, from the ARB files.
// The other routine texts (schedule in one line, reminders) stay German in
// model/routine_texts.dart until i18n PR 4.
import '../model/routine.dart';
import 'app_localizations.dart';

extension RoutineStatusLabel on RoutineStatus {
  /// „geplant“, „aktiv“, „pausiert“, „beendet“.
  String label(AppLocalizations l) => switch (this) {
    RoutineStatus.upcoming => l.statusRoutineUpcoming,
    RoutineStatus.active => l.statusRoutineActive,
    RoutineStatus.paused => l.statusRoutinePaused,
    RoutineStatus.ended => l.statusRoutineEnded,
  };
}

extension OccurrenceStatusLabel on OccurrenceStatus {
  /// „offen“, „erledigt“, „ausgelassen“, „pausiert“.
  String label(AppLocalizations l) => switch (this) {
    OccurrenceStatus.open => l.statusOccurrenceOpen,
    OccurrenceStatus.done => l.statusOccurrenceDone,
    OccurrenceStatus.skipped => l.statusOccurrenceSkipped,
    OccurrenceStatus.paused => l.statusOccurrencePaused,
  };
}

/// The interval in words, for the form: „jede Stunde“, „alle 2 Stunden“,
/// „jeden Tag“, „jeden 2. Tag“, „jede Woche“, „jede 2. Woche“.
String intervalLabel(AppLocalizations l, Frequency frequency, int interval) =>
    switch (frequency) {
      Frequency.hourly => l.routineIntervalHourly(interval),
      Frequency.daily => l.routineIntervalDaily(interval),
      Frequency.weekly => l.routineIntervalWeekly(interval),
    };

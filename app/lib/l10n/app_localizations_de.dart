// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for German (`de`).
class AppLocalizationsDe extends AppLocalizations {
  AppLocalizationsDe([String locale = 'de']) : super(locale);

  @override
  String get languageNativeName => 'Deutsch';

  @override
  String get settingsLanguageTitle => 'Sprache';

  @override
  String get settingsLanguageSubtitle =>
      'Für alle Texte der App. Deine Dokumente werden nie übersetzt.';

  @override
  String settingsLanguageSystem(String language) {
    return 'Wie am Handy ($language)';
  }

  @override
  String settingsLanguageDraft(String language) {
    return '$language (Entwurf)';
  }

  @override
  String commonFileSizeBytes(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count Bytes',
    );
    return '$_temp0';
  }

  @override
  String get moduleHealth => 'Gesundheit';

  @override
  String get moduleHealthDescription => 'Befunde, Arztbriefe, Laborwerte';

  @override
  String get moduleNutrition => 'Ernährung';

  @override
  String get moduleNutritionDescription => 'Mahlzeiten und Nährwerte';

  @override
  String get moduleRecipes => 'Rezepte';

  @override
  String get moduleRecipesDescription => 'Kochrezepte sammeln';

  @override
  String get moduleSport => 'Sport';

  @override
  String get moduleSportDescription => 'Training und Wettkämpfe';

  @override
  String get typeDoctorLetter => 'Arztbrief';

  @override
  String get typeLabReport => 'Laborbefund';

  @override
  String get typePrescription => 'Rezept';

  @override
  String get typeOther => 'Sonstiges';

  @override
  String get entryTitleFallback => 'Dokument';

  @override
  String get settingsIconSizeNormal => 'Normal';

  @override
  String get settingsIconSizeLarge => 'Groß';

  @override
  String get settingsIconSizeExtraLarge => 'Sehr groß';

  @override
  String get statusEntryProcessing => 'Wird verarbeitet';

  @override
  String get statusEntryFailed => 'Fehlgeschlagen';

  @override
  String get statusEntryReview => 'Bitte prüfen';

  @override
  String get statusEntryOk => 'In Ordnung';

  @override
  String get statusRoutineUpcoming => 'geplant';

  @override
  String get statusRoutineActive => 'aktiv';

  @override
  String get statusRoutinePaused => 'pausiert';

  @override
  String statusRoutinePausedUntil(String date) {
    return 'pausiert bis $date';
  }

  @override
  String get statusRoutineEnded => 'beendet';

  @override
  String get statusOccurrenceOpen => 'offen';

  @override
  String get statusOccurrenceDone => 'erledigt';

  @override
  String get statusOccurrenceSkipped => 'ausgelassen';

  @override
  String get statusOccurrencePaused => 'pausiert';

  @override
  String get statusNotFoundInOriginal =>
      'Bitte prüfen: nicht im Original gefunden';

  @override
  String get statusNotFoundWithDate =>
      'Bitte prüfen: Wert oder Datum nicht im Original gefunden';

  @override
  String routineIntervalHourly(int interval) {
    String _temp0 = intl.Intl.pluralLogic(
      interval,
      locale: localeName,
      other: 'alle $interval Stunden',
      one: 'jede Stunde',
    );
    return '$_temp0';
  }

  @override
  String routineIntervalDaily(int interval) {
    String _temp0 = intl.Intl.pluralLogic(
      interval,
      locale: localeName,
      other: 'jeden $interval. Tag',
      one: 'jeden Tag',
    );
    return '$_temp0';
  }

  @override
  String routineIntervalWeekly(int interval) {
    String _temp0 = intl.Intl.pluralLogic(
      interval,
      locale: localeName,
      other: 'jede $interval. Woche',
      one: 'jede Woche',
    );
    return '$_temp0';
  }

  @override
  String listTwo(String first, String second) {
    return '$first und $second';
  }

  @override
  String listStart(String first, String second) {
    return '$first, $second';
  }

  @override
  String listMiddle(String first, String second) {
    return '$first, $second';
  }

  @override
  String listEnd(String first, String second) {
    return '$first und $second';
  }

  @override
  String amountWithUnit(String amount, String unit) {
    return '$amount $unit';
  }

  @override
  String routineScheduleHourly(int interval, String start, String end) {
    String _temp0 = intl.Intl.pluralLogic(
      interval,
      locale: localeName,
      other: 'alle $interval Stunden von $start bis $end',
      one: 'stündlich von $start bis $end',
    );
    return '$_temp0';
  }

  @override
  String routineScheduleDaily(int interval, String times) {
    String _temp0 = intl.Intl.pluralLogic(
      interval,
      locale: localeName,
      other: 'jeden $interval. Tag um $times',
      one: 'täglich um $times',
    );
    return '$_temp0';
  }

  @override
  String routineScheduleWeekly(int interval, String days, String times) {
    String _temp0 = intl.Intl.pluralLogic(
      interval,
      locale: localeName,
      other: 'jede $interval. Woche am $days um $times',
      one: 'wöchentlich am $days um $times',
    );
    return '$_temp0';
  }

  @override
  String routinePlanFrom(String plan, String date) {
    return '$plan, ab $date';
  }

  @override
  String routinePlanUntil(String plan, String date) {
    return '$plan, bis $date';
  }

  @override
  String routinePlanFromUntil(String plan, String start, String end) {
    return '$plan, ab $start, bis $end';
  }

  @override
  String routineProgressToday(int done, int total) {
    return 'heute $done von $total';
  }

  @override
  String routineProgressTodayAmount(String done, String target) {
    return 'heute $done von $target';
  }

  @override
  String routineProgressWeek(int done, int total) {
    return 'Woche $done von $total';
  }

  @override
  String routineProgressWeekAmount(String done, String target) {
    return 'Woche $done von $target';
  }

  @override
  String routineProgressDay(int day, int days) {
    return 'Tag $day von $days';
  }

  @override
  String routineWeekdayDate(DateTime date) {
    final intl.DateFormat dateDateFormat = intl.DateFormat(
      'ccc, dd.MM.',
      localeName,
    );
    final String dateString = dateDateFormat.format(date);

    return '$dateString';
  }

  @override
  String routineWhenTomorrow(String time) {
    return 'morgen, $time';
  }

  @override
  String routineWhenDate(String date, String time) {
    return '$date, $time';
  }

  @override
  String get routineNew => 'Neue Routine';

  @override
  String get routineYes => 'Ja';

  @override
  String get routineNo => 'Nein';

  @override
  String get routineOtherAmount => 'Andere Menge';

  @override
  String routineMessageDone(String name) {
    return '„$name“ erledigt.';
  }

  @override
  String routineMessageSkipped(String name) {
    return '„$name“ ausgelassen.';
  }

  @override
  String routineMessageCreated(String name) {
    return '„$name“ angelegt.';
  }

  @override
  String routineMessageDeleted(String name) {
    return '„$name“ gelöscht.';
  }

  @override
  String routineMessagePaused(String name) {
    return '„$name“ pausiert.';
  }

  @override
  String routineMessageResumed(String name) {
    return '„$name“ ist nicht mehr pausiert.';
  }

  @override
  String get routineMessageSaved => 'Änderungen gespeichert.';

  @override
  String routineMessageExtra(String amount) {
    return '$amount eingetragen.';
  }

  @override
  String routineProgressCount(int done, int due) {
    return '$done von $due Terminen erledigt';
  }

  @override
  String routineProgressCountSkipped(int done, int due, int skipped) {
    return '$done von $due Terminen erledigt, $skipped ausgelassen';
  }

  @override
  String get routineAmount => 'Menge';

  @override
  String routineAmountLine(String amount) {
    return 'Menge: $amount';
  }

  @override
  String routineStartLine(String date) {
    return 'Beginn: $date';
  }

  @override
  String routineEndLine(String date) {
    return 'Ende: $date';
  }

  @override
  String get routineEndNone => 'Ende: ohne';

  @override
  String get amountInvalid => 'Bitte eine Menge eingeben, z. B. 250 oder 0,5.';

  @override
  String amountReading(String amount) {
    return '= $amount';
  }

  @override
  String get routineDetailTitle => 'Routine';

  @override
  String get routineProgressTitle => 'Fortschritt';

  @override
  String get routineDueToday => 'Termine heute';

  @override
  String get routineDueTodayNone => 'Heute gibt es keinen Termin.';

  @override
  String get routineComingUp => 'Nächste Termine';

  @override
  String routineComingUpNone(String date) {
    return 'Bis $date gibt es keinen weiteren Termin.';
  }

  @override
  String get routineStillToDo => 'noch offen';

  @override
  String get routineRecord => 'Eintragen';

  @override
  String get routineTakeBack => 'Zurücknehmen';

  @override
  String get routineTakeBackTitle => 'Eintrag zurücknehmen?';

  @override
  String routineTakeBackText(String time) {
    return 'Der Termin um $time ist danach wieder offen.';
  }

  @override
  String get routineAddExtra => 'Zusätzlich eintragen';

  @override
  String get routineExtraHelper => 'Zählt für die Menge, nicht als Termin.';

  @override
  String get routineHistory => 'Verlauf';

  @override
  String get routineHistoryNone =>
      'In den letzten 30 Tagen gibt es keinen Verlaufseintrag.';

  @override
  String routineHistoryLine(String when, String status) {
    return '$when · $status';
  }

  @override
  String routineHistoryLineAmount(String when, String status, String amount) {
    return '$when · $status ($amount)';
  }

  @override
  String get routineHistoryDelete => 'Verlaufseintrag löschen';

  @override
  String get routineHistoryDeleteTitle => 'Verlaufseintrag löschen?';

  @override
  String get routineHistoryDeleteText => 'Der Eintrag wird gelöscht.';

  @override
  String get routineHistoryDeleteReopens =>
      'Der Eintrag wird gelöscht; sein Termin ist danach wieder offen.';

  @override
  String get routineSourceApp => 'in der App';

  @override
  String get routineSourceExtra => 'zusätzlich, in der App';

  @override
  String get routineSourceReminder => 'über die Erinnerung';

  @override
  String get routineSourceDocument => 'aus einem Dokument';

  @override
  String get routineActions => 'Aktionen';

  @override
  String get routinePause => 'Pausieren';

  @override
  String get routineResume => 'Fortsetzen';

  @override
  String get routinePauseTitle => 'Routine pausieren';

  @override
  String get routinePauseOpen => 'Bis ich fortsetze';

  @override
  String get routinePauseWeek => 'Für eine Woche';

  @override
  String get routinePauseDate => 'Bis zu einem Datum …';

  @override
  String get routinePauseDateHelp => 'Pausieren bis';

  @override
  String get routineDeleteTitle => 'Routine löschen?';

  @override
  String routineDeleteText(String name) {
    return '„$name“ und der ganze Verlauf werden gelöscht. Das lässt sich nicht rückgängig machen.';
  }

  @override
  String get routineFormEditTitle => 'Routine bearbeiten';

  @override
  String get routineFormName => 'Name';

  @override
  String get routineFormNameHint => 'z. B. Vitamin D';

  @override
  String get routineFormWithAmount => 'Mit Menge';

  @override
  String get routineFormWithAmountHint =>
      'z. B. 2 Stück oder 250 ml pro Termin';

  @override
  String get routineUnit => 'Einheit';

  @override
  String get routineUnitHint => 'z. B. Stück';

  @override
  String get routineUnitPieces => 'Stück';

  @override
  String get routineUnitMl => 'ml';

  @override
  String get routineUnitG => 'g';

  @override
  String get routineUnitMg => 'mg';

  @override
  String get routineUnitDrops => 'Tropfen';

  @override
  String get routineSchedule => 'Rhythmus';

  @override
  String get routineFrequencyHourly => 'stündlich';

  @override
  String get routineFrequencyDaily => 'täglich';

  @override
  String get routineFrequencyWeekly => 'wöchentlich';

  @override
  String get routineIntervalLess => 'Intervall kleiner';

  @override
  String get routineIntervalMore => 'Intervall größer';

  @override
  String get routineWindow => 'Zeitfenster';

  @override
  String routineWindowFrom(String time) {
    return 'von $time';
  }

  @override
  String routineWindowTo(String time) {
    return 'bis $time';
  }

  @override
  String get routineDays => 'Wochentage';

  @override
  String get routineTimes => 'Uhrzeiten';

  @override
  String routineTimeRemove(String time) {
    return '$time entfernen';
  }

  @override
  String get routineTimeAdd => 'Uhrzeit hinzufügen';

  @override
  String get routinePeriod => 'Zeitraum';

  @override
  String get routineNoEnd => 'Kein Ende';

  @override
  String get routinesGone => 'Diese Routine gibt es nicht mehr.';

  @override
  String get routinesOccurrenceGone => 'Diesen Termin gibt es nicht mehr.';

  @override
  String get routinesPermissionTitle => 'Erinnerungen';

  @override
  String get routinesPermissionText =>
      'Damit Lifelog dich an deine Routinen erinnern kann, braucht es die Erlaubnis für Mitteilungen.';

  @override
  String get routinesRemindersOff =>
      'Erinnerungen sind ausgeschaltet. Du kannst Routinen trotzdem eintragen.';

  @override
  String get routinesTurnOn => 'Einschalten';

  @override
  String get routinesAllowHint =>
      'Bitte erlaube Mitteilungen unter Einstellungen › Apps › Lifelog › Benachrichtigungen.';

  @override
  String get routinesToday => 'Heute';

  @override
  String get routinesOther => 'Weitere Routinen';

  @override
  String get routinesEmptyTitle => 'Noch keine Routinen';

  @override
  String get routinesEmptyText =>
      'Eine Routine erinnert dich an etwas, das du regelmäßig tun möchtest, zum Beispiel Vitamin D jeden Morgen. Tippe unten auf „Neue Routine“.';

  @override
  String get routinesDoneToday => 'Für heute erledigt';

  @override
  String routinesOverdue(String time) {
    return 'Termin um $time – noch offen';
  }

  @override
  String routinesNext(String when) {
    return 'Nächster Termin: $when';
  }

  @override
  String get routinesPaused => 'pausiert';

  @override
  String routinesPausedUntil(String date) {
    return 'pausiert bis $date';
  }

  @override
  String routinesStartsOn(String date) {
    return 'beginnt am $date';
  }

  @override
  String routinesStartsOnPaused(String date) {
    return 'beginnt am $date, pausiert';
  }

  @override
  String routinesStartsOnPausedUntil(String date, String until) {
    return 'beginnt am $date, pausiert bis $until';
  }

  @override
  String routinesEndedOn(String date) {
    return 'beendet am $date';
  }

  @override
  String reminderText(String time) {
    return '$time – erledigt?';
  }

  @override
  String reminderTextAmount(String time, String amount) {
    return '$time · $amount – erledigt?';
  }

  @override
  String get reminderPrivateTitle => 'Lifelog: Erinnerung';

  @override
  String reminderPrivateText(String time) {
    return 'Zeit für deine Routine · $time';
  }

  @override
  String get reminderOpenAppTitle => 'Deine Erinnerungen hören bald auf';

  @override
  String get reminderOpenAppText =>
      'Öffne Lifelog einmal, damit Erinnerungen und Wecker weiterlaufen. Die App plant höchstens 7 Tage voraus.';

  @override
  String get reminderChannelName => 'Erinnerungen an Routinen';

  @override
  String get reminderChannelDescription =>
      'Erinnert an die Termine deiner Routinen.';

  @override
  String get routineAlarm => 'Wecker';

  @override
  String get routineAlarmHint =>
      'Klingelt zum Termin bis zu 1 Minute, auch wenn das Handy stumm ist. Ohne Antwort noch einmal nach 10 und 20 Minuten.';

  @override
  String get routineAlarmOn => 'Wecker: an';

  @override
  String get routineWithAlarm => 'Mit Wecker';

  @override
  String get alarmDoNotDisturb =>
      'Bei „Nicht stören“ klingelt er nur, wenn dort Wecker erlaubt sind.';

  @override
  String get alarmBattery =>
      'Klingelt der Probealarm nicht, erlaube Lifelog in den Akku-Einstellungen des Handys die Aktivität im Hintergrund.';

  @override
  String get alarmPermissionText =>
      'Damit der Wecker pünktlich klingelt, erlaube Lifelog auf der nächsten Seite, Wecker zu stellen.';

  @override
  String get alarmNotAllowed =>
      'Der Wecker darf nicht klingeln. Stattdessen kommt eine normale Erinnerung, oft etwas später.';

  @override
  String get alarmAllow => 'Erlauben';

  @override
  String get alarmChannelOff =>
      'Der Wecker ist in den Einstellungen des Handys ausgeschaltet. Stattdessen kommt eine normale Erinnerung.';

  @override
  String get alarmOpenSettings => 'Einstellungen öffnen';

  @override
  String get alarmTest => 'Probealarm';

  @override
  String get alarmTestStarted =>
      'Der Probealarm klingelt in etwa 10 Sekunden. Du kannst das Handy jetzt sperren.';

  @override
  String get alarmTestText => 'So klingelt der Wecker.';

  @override
  String get alarmTestStop => 'Stopp';

  @override
  String get alarmSnooze => 'In 10 Minuten';

  @override
  String get alarmChannelName => 'Wecker für Routinen';

  @override
  String get alarmChannelDescription =>
      'Klingelt zu den Terminen von Routinen mit Wecker.';

  @override
  String occurrenceDue(String when) {
    return 'Termin: $when';
  }

  @override
  String occurrenceDueOpen(String when) {
    return 'Termin: $when (noch offen)';
  }

  @override
  String get occurrencePaused => 'An diesem Tag ist die Routine pausiert.';

  @override
  String occurrenceAlreadyRecorded(String status) {
    return 'Schon eingetragen: $status.';
  }

  @override
  String get occurrenceSaveAmount => 'Menge speichern';

  @override
  String get occurrenceYesDone => 'Ja, erledigt';

  @override
  String get occurrenceNoSkipped => 'Nein, ausgelassen';

  @override
  String get timeTitle => 'Uhrzeit';

  @override
  String get timeHour => 'Stunde';

  @override
  String get timeMinute => 'Minute';

  @override
  String get timeMissing => 'fehlt';

  @override
  String timeRange(int max) {
    return '00 bis $max';
  }

  @override
  String errorGeneric(String code) {
    return 'Da ist etwas schiefgegangen ($code). Bitte versuche es noch einmal.';
  }

  @override
  String get errorInvalidId => 'Diese ID ist ungültig.';

  @override
  String get errorFileMissing =>
      'Es wurde nichts mitgeschickt. Bitte versuche es noch einmal.';

  @override
  String errorFieldNotCorrectable(String field) {
    return 'Das Feld $field kann nicht korrigiert werden.';
  }

  @override
  String get errorQuestionMissing => 'Bitte stelle eine Frage.';

  @override
  String get errorQuestionTooLong =>
      'Die Frage ist zu lang. Erlaubt sind höchstens 500 Zeichen.';

  @override
  String get errorEntryNotFound => 'Diesen Eintrag gibt es nicht.';

  @override
  String get errorFactNotFound => 'Diese Info gibt es in dem Eintrag nicht.';

  @override
  String get errorDuplicate => 'Das ist schon vorhanden.';

  @override
  String get errorTextTooLong => 'Der Text ist länger als 100 000 Zeichen.';

  @override
  String get errorFileTooLarge => 'Die Datei ist größer als 10 MB.';

  @override
  String get errorUnsupportedFileType =>
      'Dieser Dateityp wird nicht unterstützt.';

  @override
  String get errorUnreadable =>
      'Das lässt sich nicht lesen. Bitte versuche es mit einem anderen Foto oder einer anderen Datei.';

  @override
  String get errorInternal =>
      'Da ist im Backend etwas schiefgegangen. Bitte versuche es später noch einmal.';

  @override
  String get errorExtractionFailed =>
      'Das Dokument konnte nicht ausgelesen werden. Bitte versuche es noch einmal.';

  @override
  String get errorModelUnavailable =>
      'Der Dienst ist gerade nicht erreichbar. Bitte versuche es später noch einmal.';

  @override
  String get errorUploadTimeout =>
      'Die Übertragung hat zu lange gedauert. Bitte noch einmal versuchen.';

  @override
  String get errorEntryUnreadable =>
      'Darauf ist kein lesbares Dokument zu erkennen. Versuche es mit einem schärferen Foto.';

  @override
  String get errorEntryModelUnavailable =>
      'Die Texterkennung ist gerade nicht erreichbar. Bitte versuche es später noch einmal.';

  @override
  String get errorEntryNotReadyProcessing =>
      'Dieser Eintrag wird noch verarbeitet.';

  @override
  String get errorEntryNotReadyFailed =>
      'Dieser Eintrag konnte nicht verarbeitet werden.';

  @override
  String get errorEntryNotFailed =>
      'Dieser Eintrag muss nicht erneut verarbeitet werden.';

  @override
  String get errorAudioTooLong =>
      'Die Aufnahme ist länger als 5 Minuten. Bitte kürzer sprechen oder aufteilen.';

  @override
  String get errorNoSpeech => 'In der Aufnahme ist keine Sprache zu hören.';

  @override
  String get errorUnauthorized => 'Bitte melde dich an.';

  @override
  String get errorPasswordChangeRequired =>
      'Bitte ändere zuerst dein Startpasswort.';

  @override
  String get errorInvalidCredentials =>
      'Benutzername oder Passwort stimmt nicht.';

  @override
  String get errorWrongPassword => 'Das bisherige Passwort stimmt nicht.';

  @override
  String get errorTooManyAttempts =>
      'Zu viele Fehlversuche. Bitte versuche es in einigen Minuten erneut.';

  @override
  String errorTooManyAttemptsWait(int minutes) {
    String _temp0 = intl.Intl.pluralLogic(
      minutes,
      locale: localeName,
      other: 'Zu viele Fehlversuche. Bitte warte etwa $minutes Minuten.',
      one: 'Zu viele Fehlversuche. Bitte warte etwa 1 Minute.',
    );
    return '$_temp0';
  }

  @override
  String get errorLimitReached =>
      'Du hast dein Tageslimit erreicht. Morgen geht es weiter.';

  @override
  String get errorRoutineNotFound => 'Diese Routine gibt es nicht.';

  @override
  String get errorRoutineLogNotFound => 'Diesen Verlaufseintrag gibt es nicht.';

  @override
  String get errorRoutineLogExists => 'Dieser Termin ist schon eingetragen.';

  @override
  String get errorRoutineNameTaken =>
      'Eine Routine mit diesem Namen gibt es schon.';

  @override
  String get errorRoutineLimitRoutines =>
      'Du hast schon 50 Routinen. Lösche eine, bevor du eine neue anlegst.';

  @override
  String get errorRoutineLimitPauses =>
      'Diese Routine wurde schon zu oft pausiert.';

  @override
  String get errorRoutineLimitLogs =>
      'Für heute sind bei dieser Routine keine weiteren Einträge möglich.';

  @override
  String get errorRoutineLimitOther => 'Das Limit für Routinen ist erreicht.';

  @override
  String get errorNetworkTimeout =>
      'Der Server antwortet nicht. Bitte später noch einmal versuchen.';

  @override
  String get errorNetworkOffline =>
      'Keine Verbindung zum Server. Bitte prüfe die Internetverbindung.';

  @override
  String get errorUploadPausedConnection =>
      'Keine Verbindung zum Server. Die übrigen Dateien warten, bis du es erneut versuchst.';

  @override
  String get errorUnexpectedIncomplete =>
      'Die Antwort des Servers ist unvollständig.';

  @override
  String errorUnexpectedStatus(int status) {
    return 'Unerwartete Antwort vom Server (Status $status).';
  }

  @override
  String get errorUnexpectedResponse => 'Unerwartete Antwort des Servers.';

  @override
  String get errorPickAccessDenied =>
      'Kein Zugriff auf Kamera oder Fotos. Bitte in den Einstellungen des Geräts erlauben.';

  @override
  String get errorPickFailed =>
      'Die Auswahl hat nicht geklappt. Bitte noch einmal versuchen.';

  @override
  String errorFilesTooLarge(int count, String fileNames) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          '$count Dateien sind größer als 10 MB und wurden nicht übernommen: $fileNames.',
      one: '$fileNames ist größer als 10 MB und wurde nicht übernommen.',
    );
    return '$_temp0';
  }

  @override
  String get errorMicrophoneDenied =>
      'Kein Zugriff auf das Mikrofon. Bitte in den Einstellungen des Geräts erlauben.';

  @override
  String get errorRecordingStart =>
      'Die Aufnahme konnte nicht gestartet werden. Bitte noch einmal versuchen.';

  @override
  String get errorRecordingSave =>
      'Die Aufnahme konnte nicht gespeichert werden. Bitte noch einmal aufnehmen.';

  @override
  String errorFieldUnknown(String field) {
    return 'Unbekanntes Feld: $field.';
  }

  @override
  String errorFieldReadOnly(String field) {
    return 'Das Feld $field kann nicht geändert werden.';
  }

  @override
  String get errorFieldMode =>
      'Unbekannter Modus. Erlaubt sind wait und background.';

  @override
  String get errorFieldTextEncoding => 'Der Text ist kein gültiges UTF-8.';

  @override
  String get errorFieldModule =>
      'Unbekanntes Modul. Im Prototyp gibt es nur health.';

  @override
  String get errorFieldAudio => 'Bitte genau eine Aufnahme mitschicken.';

  @override
  String get errorFieldType => 'Der Typ muss ein Text sein.';

  @override
  String get errorFieldTypeUnknown => 'Unbekannter Typ.';

  @override
  String get errorFieldDocumentDate =>
      'Das Dokumentdatum muss im Format JJJJ-MM-TT angegeben werden.';

  @override
  String get errorFieldDocumentDateCheck => 'Bitte das Dokumentdatum prüfen.';

  @override
  String get errorFieldIssuer => 'Die Quelle muss ein Text oder null sein.';

  @override
  String get errorFieldFactId => 'Jede Info braucht eine id.';

  @override
  String errorFieldFactDuplicate(String factId) {
    return 'Die Info $factId kommt mehrfach vor.';
  }

  @override
  String errorFieldFactNoChange(String factId) {
    return 'Die Info $factId enthält keine Änderung.';
  }

  @override
  String get errorFieldFacts => 'Bitte die erkannten Angaben prüfen.';

  @override
  String get errorFieldFactValueType => 'Der Wert muss ein Text sein.';

  @override
  String get errorFieldFactValueEmpty => 'Der Wert darf nicht leer sein.';

  @override
  String get errorFieldFactUnit => 'Die Einheit muss ein Text oder null sein.';

  @override
  String get errorFieldDisplayName =>
      'Der Anzeigename muss 1 bis 50 Zeichen lang sein.';

  @override
  String get errorFieldTimeZone => 'Unbekannte Zeitzone.';

  @override
  String get errorFieldConsentVersion =>
      'Bitte die Version des Hinweises schicken.';

  @override
  String get errorFieldPasswordTooShort =>
      'Das neue Passwort muss mindestens 10 Zeichen lang sein.';

  @override
  String get errorFieldPasswordTooLong =>
      'Das neue Passwort ist zu lang. Erlaubt sind höchstens 72 Byte, Umlaute zählen doppelt.';

  @override
  String get errorFieldPasswordNoChange =>
      'Das neue Passwort muss sich vom bisherigen unterscheiden.';

  @override
  String get errorFieldPassword => 'Das neue Passwort ist nicht sicher genug.';

  @override
  String get errorFieldName => 'Der Name muss 1 bis 60 Zeichen lang sein.';

  @override
  String get errorFieldAmount =>
      'Die Menge muss größer als 0 und höchstens 100.000 sein.';

  @override
  String get errorFieldAmountSkipped =>
      'Ausgelassene Termine haben keine Menge.';

  @override
  String get errorFieldUnitType => 'Die Einheit muss ein Text sein.';

  @override
  String get errorFieldUnitLength =>
      'Die Einheit darf höchstens 20 Zeichen lang sein.';

  @override
  String get errorFieldUnitNeedsAmount => 'Eine Einheit braucht eine Menge.';

  @override
  String get errorFieldUnit => 'Bitte die Einheit prüfen.';

  @override
  String get errorFieldSchedule => 'Bitte einen Rhythmus angeben.';

  @override
  String get errorFieldFrequency => 'Unbekannter Rhythmus.';

  @override
  String get errorFieldScheduleForeign =>
      'Dieses Feld passt nicht zum gewählten Rhythmus.';

  @override
  String errorFieldInterval(int min, int max) {
    return 'Das Intervall muss zwischen $min und $max liegen.';
  }

  @override
  String get errorFieldScheduleCheck => 'Bitte den Rhythmus prüfen.';

  @override
  String get errorFieldTimeFormat =>
      'Uhrzeiten bitte im Format HH:MM angeben, z. B. 08:00.';

  @override
  String get errorFieldWindowOrder =>
      'Das Ende des Zeitfensters muss nach dem Beginn liegen.';

  @override
  String get errorFieldTimesRequired =>
      'Bitte mindestens eine Uhrzeit angeben.';

  @override
  String get errorFieldTimesTooMany => 'Höchstens 24 Uhrzeiten pro Tag.';

  @override
  String get errorFieldTimesDuplicate => 'Jede Uhrzeit nur einmal.';

  @override
  String get errorFieldWeekdaysRequired =>
      'Bitte mindestens einen Wochentag wählen.';

  @override
  String get errorFieldWeekdayUnknown => 'Unbekannter Wochentag.';

  @override
  String get errorFieldWeekdayDuplicate => 'Jeden Wochentag nur einmal.';

  @override
  String get errorFieldDateFormat =>
      'Das Datum muss im Format JJJJ-MM-TT angegeben werden.';

  @override
  String get errorFieldDateRange =>
      'Das Datum muss zwischen 2000 und 2099 liegen.';

  @override
  String get errorFieldEndBeforeStart =>
      'Das Enddatum darf nicht vor dem Startdatum liegen.';

  @override
  String get errorFieldStartAfterEnd =>
      'Das Startdatum darf nicht nach dem Enddatum liegen.';

  @override
  String get errorFieldAlarm => 'Der Wecker muss an oder aus sein.';

  @override
  String get errorFieldPauseUntil =>
      'Das Ende der Pause darf nicht vor heute liegen.';

  @override
  String get errorFieldDate => 'Bitte das Datum prüfen.';

  @override
  String get errorFieldLogStatus => 'Unbekannter Status.';

  @override
  String get errorFieldLogSource => 'Unbekannte Herkunft.';

  @override
  String get errorFieldInstant => 'Bitte einen gültigen Zeitpunkt angeben.';

  @override
  String get errorFieldNoOccurrence =>
      'Zu diesem Zeitpunkt ist kein Termin der Routine geplant.';

  @override
  String get errorFieldFutureOccurrence =>
      'Termine in der Zukunft können noch nicht eingetragen werden.';

  @override
  String get errorFieldEarlyTakenAt =>
      'Der Zeitpunkt darf nicht vor dem Jahr 2000 liegen.';

  @override
  String get errorFieldFutureTakenAt =>
      'Der Zeitpunkt darf nicht in der Zukunft liegen.';

  @override
  String get commonCancel => 'Abbrechen';

  @override
  String get commonSave => 'Speichern';

  @override
  String get commonTryAgain => 'Erneut versuchen';

  @override
  String get commonLogOut => 'Abmelden';

  @override
  String get commonContinue => 'Weiter';

  @override
  String get commonLater => 'Später';

  @override
  String get commonUndo => 'Rückgängig';

  @override
  String get commonDelete => 'Löschen';

  @override
  String get commonEdit => 'Bearbeiten';

  @override
  String get commonClose => 'Schließen';

  @override
  String get commonOk => 'OK';

  @override
  String get commonLoading => 'Wird geladen';

  @override
  String get loginLogIn => 'Anmelden';

  @override
  String get loginWelcome => 'Willkommen bei Lifelog';

  @override
  String get loginUsername => 'Benutzername';

  @override
  String get loginPassword => 'Passwort';

  @override
  String get loginMissingFields => 'Bitte Benutzername und Passwort eingeben.';

  @override
  String get loginForgotPassword => 'Passwort vergessen? Melde dich bei uns.';

  @override
  String get loginNoticeRelogin => 'Bitte melde dich erneut an.';

  @override
  String loginMockAccounts(String start, String admin) {
    return 'Mock-Zugänge: tester01 / $start oder admin / $admin';
  }

  @override
  String get mockBadge => 'Mock';

  @override
  String get mockTooltip =>
      'Die App zeigt Beispieldaten, kein Backend verbunden.';

  @override
  String get passwordShow => 'Passwort anzeigen';

  @override
  String get passwordHide => 'Passwort verbergen';

  @override
  String get passwordChooseTitle => 'Eigenes Passwort festlegen';

  @override
  String get passwordChangeTitle => 'Passwort ändern';

  @override
  String get passwordMandatoryIntro =>
      'Du hast dich mit einem Startpasswort angemeldet. Bitte lege jetzt ein eigenes Passwort fest.';

  @override
  String get passwordCurrent => 'Bisheriges Passwort';

  @override
  String get passwordNew => 'Neues Passwort';

  @override
  String passwordNewHelper(int min, int max) {
    return 'Mindestens $min Zeichen, höchstens $max Byte (Umlaute zählen doppelt).';
  }

  @override
  String get passwordRepeat => 'Neues Passwort wiederholen';

  @override
  String get passwordSave => 'Passwort speichern';

  @override
  String get passwordChanged =>
      'Passwort geändert. Andere Geräte wurden abgemeldet.';

  @override
  String get passwordErrorCurrentMissing =>
      'Bitte gib dein bisheriges Passwort ein.';

  @override
  String get passwordErrorMismatch =>
      'Die beiden neuen Passwörter stimmen nicht überein.';

  @override
  String get consentTitle => 'Bevor du startest';

  @override
  String get consentPrivacyNotice => 'Hinweis zum Datenschutz';

  @override
  String get consentNotNow => 'Nicht jetzt';

  @override
  String get consentAgree => 'Zustimmen';

  @override
  String consentVersionLabel(String version) {
    return 'Version $version';
  }

  @override
  String get consentP1 =>
      'Lifelog ist eine Testversion aus einem Softwarepraktikum an der Universität Salzburg (Dylan Müller und Dogan Bräuer, betreut von Prof. Pree). Es kann Fehler geben. Die Antworten der KI können falsch sein und sind kein ärztlicher Rat.';

  @override
  String get consentP2 =>
      'Was mit deinen Dokumenten passiert: Was du hochlädst, eintippst oder einsprichst, wird auf unserem Server beim Anbieter netcup in Deutschland verarbeitet. Die Originaldateien (Fotos, PDFs) speichern wir dort verschlüsselt, alles andere (erkannter Text, Werte, Routinen) in einer Datenbank bei MongoDB Atlas in Frankfurt. Zum Auslesen und für Antworten schicken wir den Inhalt an Google Gemini, bei Sprachnotizen auch die Tonaufnahme selbst, damit sie in Text umgewandelt wird; die Aufnahme speichern wir nicht. Fotos und eingescannte Seiten lesen wir zur Kontrolle zusätzlich mit Claude von Anthropic aus; ist Google Gemini überlastet, liest Claude ein Dokument stattdessen. Wir nutzen bei beiden die bezahlte Version: Google und Anthropic verwenden die Inhalte dort nicht zum Verbessern ihrer Produkte, speichern sie aber für begrenzte Zeit.';

  @override
  String get consentP3 =>
      'Routinen und Erinnerungen: Deine Routinen und was du dazu einträgst (erledigt, ausgelassen, Mengen) speichern wir ebenfalls bei MongoDB Atlas in Frankfurt. Sie gehen nicht an Google Gemini. Erinnerungen plant die App nur auf deinem Handy; dort kann der Name einer Routine in der Mitteilung stehen.';

  @override
  String get consentP4 =>
      'Wer deine Daten sehen kann: Deine Dokumente und Routinen sind nur für dich sichtbar, andere Nutzer haben keinen Zugriff. Auf Server und Datenbank haben nur die für den Betrieb Verantwortlichen und die genannten Dienstleister Zugriff. Deine Inhalte sehen wir uns nur an, wenn es zur Fehlerbehebung nötig ist und du vorher zugestimmt hast.';

  @override
  String get consentP5 =>
      'Wie lange: Nach der Testphase löschen wir alles, außer du möchtest dein Konto behalten. Damit bei einem technischen Fehler nichts verloren geht, sichern wir die Datenbank und die Originaldateien jede Nacht verschlüsselt auf unserem Server in Deutschland. Jede Sicherung wird nach 14 Tagen gelöscht. Was du löschst, ist also spätestens nach 14 Tagen auch aus den Sicherungen verschwunden.';

  @override
  String consentP6(String email) {
    return 'Widerruf: Du kannst jederzeit widerrufen. Schreib an $email, dann löschen wir dein Konto mit allen Daten.';
  }

  @override
  String get consentP7 =>
      'Gesundheitsdaten sind besonders geschützt. Mit „Zustimmen“ willigst du ausdrücklich ein, dass wir sie für diesen Test so verarbeiten.';

  @override
  String get settingsTitle => 'Einstellungen';

  @override
  String settingsLoggedInAs(String name, String username) {
    return 'Angemeldet als $name ($username)';
  }

  @override
  String get settingsChangeName => 'Anzeigename ändern';

  @override
  String get settingsNameLabel => 'Anzeigename';

  @override
  String settingsNameHelper(int max) {
    return '1 bis $max Zeichen';
  }

  @override
  String get settingsNameChanged => 'Anzeigename geändert.';

  @override
  String get settingsIconSizeTitle => 'Symbolgröße';

  @override
  String get settingsIconSizeSubtitle =>
      'Für die Status-Symbole in der Zeitleiste und bei den Einträgen.';

  @override
  String get settingsShowNextReminder => 'Nächste Erinnerung jetzt zeigen';

  @override
  String get settingsDebugOnly => 'Nur in der Entwicklerversion';

  @override
  String get settingsNoReminderLeft => 'Heute ist kein Termin mehr offen.';

  @override
  String get settingsLogoutTitle => 'Abmelden?';

  @override
  String get settingsLogoutMessage =>
      'Zum nächsten Öffnen brauchst du wieder Benutzername und Passwort.';

  @override
  String get modulesComingSoon => 'Bald verfügbar';

  @override
  String modulesComingSoonLabel(String module) {
    return '$module, bald verfügbar';
  }

  @override
  String get navHome => 'Übersicht';

  @override
  String get navTimeline => 'Zeitleiste';

  @override
  String get navRoutines => 'Routinen';

  @override
  String get navUpload => 'Hochladen';

  @override
  String get navUploadTab => 'Upload';

  @override
  String get navAsk => 'Fragen';

  @override
  String get navSeries => 'Werte';

  @override
  String get seriesTitle => 'Werte im Verlauf';

  @override
  String get seriesEmptyTitle => 'Noch kein Verlauf';

  @override
  String get seriesEmptyText =>
      'Hier erscheinen Werte, die in mindestens zwei Dokumenten mit Datum stehen und durch den Abgleich bestätigt oder von dir geprüft sind. Rezepte zählen nicht mit.';

  @override
  String seriesCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count Werte',
      one: '1 Wert',
    );
    return '$_temp0';
  }

  @override
  String seriesLatest(String value, String date) {
    return 'zuletzt $value am $date';
  }

  @override
  String get seriesNoAssessment =>
      'Nur was in deinen Dokumenten steht, ohne Bewertung.';

  @override
  String get seriesNoChart =>
      'Zu wenige Zahlen für ein Diagramm. Die Werte stehen unten.';

  @override
  String seriesChartSemantics(String name, int count) {
    return 'Diagramm von $name mit $count Werten. Die Werte stehen unten.';
  }

  @override
  String get seriesBandLegend =>
      'Fläche: Referenzbereich laut dem jeweiligen Befund';

  @override
  String get seriesPairLegend =>
      'Durchgezogen: oberer Wert, gestrichelt: unterer Wert (z. B. 135/85)';

  @override
  String get seriesFlagLegend => 'Roter Punkt: vom Labor markiert';

  @override
  String get seriesValues => 'Werte';

  @override
  String seriesReference(String reference) {
    return 'Referenz $reference';
  }

  @override
  String seriesConverted(String value) {
    return 'umgerechnet: $value';
  }

  @override
  String seriesFlag(String flag) {
    return 'Vom Labor markiert: $flag';
  }

  @override
  String get timelineSortBy => 'Sortieren nach';

  @override
  String get timelineSortDocumentDate => 'Nach Dokumentdatum';

  @override
  String get timelineSortImportedAt => 'Nach Importdatum';

  @override
  String get timelineOrderDescTooltip =>
      'Neueste zuerst (tippen: älteste zuerst)';

  @override
  String get timelineOrderAscTooltip =>
      'Älteste zuerst (tippen: neueste zuerst)';

  @override
  String timelineSortLine(String sort, String order) {
    String _temp0 = intl.Intl.selectLogic(sort, {
      'documentDate': 'Dokumentdatum',
      'other': 'Importdatum',
    });
    String _temp1 = intl.Intl.selectLogic(order, {
      'desc': 'neueste zuerst',
      'other': 'älteste zuerst',
    });
    return '$_temp0 · $_temp1';
  }

  @override
  String timelineReviewAll(int count) {
    return 'Alle prüfen ($count)';
  }

  @override
  String timelineRetryAll(int count) {
    return 'Alle erneut versuchen ($count)';
  }

  @override
  String get timelineAllTypes => 'Alle Typen';

  @override
  String get timelineFilterTitle => 'Nach Typ filtern';

  @override
  String timelineTypeCount(String type, int count) {
    return '$type ($count)';
  }

  @override
  String timelineFilterRemove(String type) {
    return 'Filter „$type“ entfernen';
  }

  @override
  String timelineRetried(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count Einträge werden erneut verarbeitet.',
      one: '1 Eintrag wird erneut verarbeitet.',
    );
    return '$_temp0';
  }

  @override
  String timelineRetriedStopped(int count, String error) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count Einträge werden erneut verarbeitet.',
      one: '1 Eintrag wird erneut verarbeitet.',
    );
    return '$_temp0 $error';
  }

  @override
  String get timelineFailedFallback => 'Das Lesen hat nicht geklappt.';

  @override
  String get timelineIssuerUnknown => 'Quelle unbekannt';

  @override
  String timelineImportedAt(String dateTime) {
    return 'Importiert: $dateTime';
  }

  @override
  String get timelineNoDate => 'ohne Datum';

  @override
  String get timelineGroupNotReady => 'Noch nicht fertig';

  @override
  String get timelineGroupNoDate => 'Ohne Datum';

  @override
  String get timelineEmptyTitle => 'Noch keine Dokumente.';

  @override
  String get timelineEmptyText =>
      'Lade ein Foto, ein PDF oder einen Text hoch. Es erscheint dann hier in der Zeitleiste.';

  @override
  String get timelineEmptyUpload => 'Dokument hochladen';

  @override
  String get entryLoadingTitle => 'Eintrag';

  @override
  String entrySeriesPosition(int number, int count) {
    return '$number von $count';
  }

  @override
  String get entryDelete => 'Eintrag löschen';

  @override
  String get entryDeleteTitle => 'Eintrag löschen?';

  @override
  String get entryDeleteText =>
      'Eintrag, Originaldatei und Suchabschnitte werden endgültig gelöscht.';

  @override
  String get entryMessageCorrected => 'Korrektur gespeichert.';

  @override
  String get entryMessageDeleted => 'Eintrag gelöscht.';

  @override
  String get entryMessageSaved => 'Gespeichert.';

  @override
  String entryMessageSavedNotReviewed(String error) {
    return 'Gespeichert, aber nicht als geprüft markiert: $error';
  }

  @override
  String get entryMessageDiscarded => 'Verworfen.';

  @override
  String get entryMessageRetrying => 'Wird erneut verarbeitet.';

  @override
  String get entryMessageReviewed => 'Als geprüft markiert.';

  @override
  String get entryMarkReviewed => 'Geprüft';

  @override
  String get entrySkip => 'Überspringen';

  @override
  String get entryDiscard => 'Verwerfen';

  @override
  String get entryReviewNotice =>
      'Bitte die erkannten Angaben prüfen und bei Bedarf mit dem Stift korrigieren. Dann speichern oder verwerfen.';

  @override
  String get entryProcessingText =>
      'Das Lesen dauert etwa 20 bis 60 Sekunden. Du kannst die App schließen.';

  @override
  String get entryFailedFallback => 'Das Dokument konnte nicht gelesen werden.';

  @override
  String get entrySectionDocument => 'Angaben';

  @override
  String get entrySectionFacts => 'Erkannte Angaben';

  @override
  String get entrySectionFullText => 'Volltext';

  @override
  String get entryFieldType => 'Typ';

  @override
  String get entryFieldDocumentDate => 'Dokumentdatum';

  @override
  String get entryFieldIssuer => 'Quelle';

  @override
  String get entryFieldImportedAt => 'Importiert';

  @override
  String get entryNotDetected => 'nicht erkannt';

  @override
  String entryImportDateValue(String date) {
    return '$date (Importdatum)';
  }

  @override
  String entryImportDateNote(String time) {
    return 'Im Text stand kein Datum. Importiert um $time Uhr.';
  }

  @override
  String get entryNoFacts => 'Keine Angaben erkannt.';

  @override
  String entryRowTitle(int number) {
    return 'Zeile $number';
  }

  @override
  String entryOwnDate(String date) {
    return 'Datum: $date';
  }

  @override
  String entryOwnDateAll(String date) {
    return 'Alle Angaben vom $date';
  }

  @override
  String get entryMoreFacts => 'Weitere Angaben';

  @override
  String entryEmptyFields(String fields) {
    return 'Noch leer: $fields';
  }

  @override
  String get entryAdded => 'Von dir ergänzt';

  @override
  String get entryFullTextNote =>
      'Der Volltext kann im Prototyp nicht korrigiert werden.';

  @override
  String entryCorrected(String field, String recognized) {
    String _temp0 = intl.Intl.selectLogic(field, {
      'value': 'Wert korrigiert, erkannt: $recognized',
      'unit': 'Einheit korrigiert, erkannt: $recognized',
      'other': 'korrigiert, erkannt: $recognized',
    });
    return '$_temp0';
  }

  @override
  String entryCorrectedNothing(String field) {
    String _temp0 = intl.Intl.selectLogic(field, {
      'value': 'Wert korrigiert, erkannt: nichts',
      'unit': 'Einheit korrigiert, erkannt: nichts',
      'other': 'korrigiert, erkannt: nichts',
    });
    return '$_temp0';
  }

  @override
  String entryCorrectedFound(String hint) {
    return '$hint · im Original gefunden';
  }

  @override
  String entryCorrectedNotFound(String hint) {
    return '$hint · nicht im Original gefunden';
  }

  @override
  String get correctionType => 'Typ korrigieren';

  @override
  String get correctionDocumentDate => 'Dokumentdatum korrigieren';

  @override
  String get correctionIssuer => 'Quelle korrigieren';

  @override
  String correctionFact(String name) {
    return '$name korrigieren';
  }

  @override
  String get entryFileKindPdf => 'PDF';

  @override
  String get entryFileKindText => 'Text';

  @override
  String get entryFileKindImage => 'Bild';

  @override
  String entryFileLine(String size, String kind) {
    return '$size · $kind';
  }

  @override
  String get entryFileLoadFailed =>
      'Originaldatei konnte nicht geladen werden.';

  @override
  String get entryOpenOriginal => 'Originaldatei öffnen';

  @override
  String get verificationNotChecked => 'Nicht mit dem Original abgeglichen';

  @override
  String get verificationNoValues => 'Keine Werte zum Abgleichen';

  @override
  String verificationAllFound(int total) {
    String _temp0 = intl.Intl.pluralLogic(
      total,
      locale: localeName,
      other: 'Alle $total Werte im Original gefunden',
      one: 'Der Wert wurde im Original gefunden',
    );
    return '$_temp0';
  }

  @override
  String verificationSomeFound(int found, int total) {
    String _temp0 = intl.Intl.pluralLogic(
      total,
      locale: localeName,
      other: '$found von $total Werten im Original gefunden',
      one: '$found von $total Wert im Original gefunden',
    );
    return '$_temp0';
  }

  @override
  String verificationWithPercent(String sentence, String percent) {
    return '$sentence ($percent)';
  }

  @override
  String verificationModelCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count weitere Werte von zwei KI-Modellen gleich gelesen',
      one: '1 weiterer Wert von zwei KI-Modellen gleich gelesen',
    );
    return '$_temp0';
  }

  @override
  String get verificationModelLabel => 'Von zwei KI-Modellen gleich gelesen';

  @override
  String verificationReviewedAt(String date) {
    return 'Von dir geprüft am $date';
  }

  @override
  String get verificationNotFoundReviewed => 'Nicht im Original gefunden';

  @override
  String get verificationNotFoundWithDateReviewed =>
      'Wert oder Datum nicht im Original gefunden';

  @override
  String get verificationReadDifferentlyLabel =>
      'Bitte prüfen: von zwei KI-Modellen nicht gleich gelesen';

  @override
  String get reviewReasonMoreValues =>
      'Ein zweites KI-Modell hat noch weitere Werte gelesen. Bitte vergleiche mit dem Original, ob etwas fehlt.';

  @override
  String get reviewReasonNoSecondReading =>
      'Bei Fotos und Scans bitte die Werte selbst mit dem Original vergleichen.';

  @override
  String get reviewReasonOlderCheck =>
      'Dieser Eintrag wurde nach älteren Regeln abgeglichen. Bitte vergleiche die Werte mit dem Original.';

  @override
  String get reviewReasonNothingRecognized =>
      'Es wurden keine Angaben erkannt. Bitte vergleiche mit dem Original.';

  @override
  String get reviewReasonNotChecked =>
      'Bitte vergleiche die Werte selbst mit dem Original.';

  @override
  String get reviewReasonGeneral =>
      'Bitte vergleiche die Werte mit dem Original.';

  @override
  String verificationSourceCorrected(String source, int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count Werte korrigiert',
      one: '1 Wert korrigiert',
    );
    return '$source · $_temp0';
  }

  @override
  String get verificationSourcePdfText => 'Abgleich mit der Textebene des PDF';

  @override
  String get verificationSourceOcrPdf =>
      'Abgleich per Texterkennung im gescannten PDF';

  @override
  String get verificationSourceOcrPhoto => 'Abgleich per Texterkennung im Foto';

  @override
  String get verificationSourceOcr => 'Abgleich per Texterkennung';

  @override
  String get verificationSourceText => 'Abgleich mit dem eingegebenen Text';

  @override
  String get verificationSourceMixed =>
      'Abgleich mit Textebene und Texterkennung im PDF';

  @override
  String get verificationSourceUnknown => 'Abgleich mit dem Original';

  @override
  String get verificationReasonOcrUnavailable =>
      'Der automatische Abgleich ist auf diesem Server nicht eingerichtet.';

  @override
  String get verificationReasonOcrFailed =>
      'Das Original konnte beim Abgleich nicht gelesen werden.';

  @override
  String get verificationReasonUnsupportedFileType =>
      'Dieser Dateityp kann nicht automatisch abgeglichen werden.';

  @override
  String get verificationReasonTooManyPages =>
      'Das PDF hat mehr als 10 Seiten und wird deshalb nicht automatisch abgeglichen.';

  @override
  String get verificationReasonImageTooLarge =>
      'Das Bild ist zu groß für den automatischen Abgleich.';

  @override
  String get verificationReasonNoText =>
      'Im Original wurde kein lesbarer Text gefunden.';

  @override
  String get verificationReasonNotRun =>
      'Dieser Eintrag wurde noch nicht automatisch abgeglichen.';

  @override
  String get verificationExplanationTooltip => 'Was bedeutet der Abgleich?';

  @override
  String get verificationExplanationTitle => 'So gleicht Lifelog die Werte ab';

  @override
  String get verificationExplanationIntro =>
      'Lifelog liest das Original ein zweites Mal, unabhängig von der Auswertung: bei PDFs die Textebene, bei Fotos und Scans mit Texterkennung, bei eingegebenem Text den Text selbst. Dann sucht es Dokumentdatum, Quelle und jede erkannte Angabe darin.';

  @override
  String get verificationFoundLabel => 'Ohne Markierung: im Original gefunden';

  @override
  String get verificationFoundText => 'Der Wert steht so im Original.';

  @override
  String get verificationNotFoundText =>
      'Der Wert ließ sich im Original nicht wiederfinden. Das heißt nicht, dass er falsch ist, zum Beispiel bei einem unscharfen Foto oder einer anders gelesenen Einheit. Vergleiche ihn mit dem Original und korrigiere ihn bei Bedarf.';

  @override
  String get verificationNotFoundWithDateText =>
      'Dieser Wert hat ein eigenes Datum, und eines von beiden ließ sich im Original nicht wiederfinden. Vergleiche beide mit dem Original.';

  @override
  String get verificationReadDifferentlyText =>
      'Der Wert wurde im Original gefunden, aber ein zweites KI-Modell hat ihn anders oder gar nicht gelesen. Vergleiche ihn mit dem Original und korrigiere ihn bei Bedarf.';

  @override
  String get verificationModelTitle =>
      'Grau: von zwei KI-Modellen gleich gelesen';

  @override
  String get verificationModelText =>
      'Die Texterkennung hat den Wert im Original nicht gefunden. Zwei verschiedene KI-Modelle haben aber genau diesen Wert gelesen. Das spricht für den Wert, ist aber kein Fund im Original.';

  @override
  String get verificationAfterCorrection =>
      'Nach einer Korrektur wird der neue Wert im Original gesucht. Typ und Importdatum werden nicht abgeglichen.';

  @override
  String get verificationNotMedical =>
      'Der Abgleich sagt nichts darüber aus, ob ein Wert medizinisch in Ordnung ist.';

  @override
  String get verificationShowInOriginal => 'Im Original zeigen';

  @override
  String verificationEngine(String engine) {
    return 'Programm: $engine';
  }

  @override
  String verificationCheckedAt(String dateTime) {
    return 'Abgeglichen: $dateTime';
  }

  @override
  String verificationEngineCheckedAt(String engine, String dateTime) {
    return 'Programm: $engine · Abgeglichen: $dateTime';
  }

  @override
  String correctionDetected(String type) {
    return '$type (erkannt)';
  }

  @override
  String get correctionPickDate => 'Datum wählen';

  @override
  String get correctionRemoveDate => 'Datum entfernen';

  @override
  String correctionRestoreDate(String date) {
    return 'Erkanntes Datum wiederherstellen: $date';
  }

  @override
  String get correctionRestoreNoDate =>
      'Erkanntes Datum wiederherstellen: kein Datum';

  @override
  String get correctionPickDocumentDate => 'Dokumentdatum wählen';

  @override
  String get correctionIssuerHelp => 'Leer lassen, um die Quelle zu entfernen.';

  @override
  String get correctionValue => 'Wert';

  @override
  String get correctionUnit => 'Einheit';

  @override
  String get correctionValueHelp => 'Genau wie auf dem Dokument, z. B. „<0,5“.';

  @override
  String get correctionUnitHelp => 'Leer lassen, wenn es keine Einheit gibt.';

  @override
  String get correctionClearIssuer => 'Quelle leeren';

  @override
  String get correctionClearValue => 'Wert leeren';

  @override
  String get correctionClearUnit => 'Einheit leeren';

  @override
  String correctionUseDetected(String value) {
    return 'Erkannten Wert übernehmen: $value';
  }

  @override
  String get correctionUseDetectedEmpty => 'Erkannten Wert übernehmen: leer';

  @override
  String reviewSeriesResult(int reviewed, int skipped) {
    return '$reviewed geprüft, $skipped übersprungen.';
  }

  @override
  String get uploadCloudNotice =>
      'Dokumente und Sprachnotizen werden zur Auswertung an Google Gemini gesendet, Fotos und Scans zur Kontrolle auch an Claude von Anthropic (jeweils bezahlte Version). Mehr dazu in der Einwilligung unter Einstellungen.';

  @override
  String get uploadTakePhoto => 'Foto aufnehmen';

  @override
  String get uploadChoosePhotos => 'Bilder auswählen';

  @override
  String get uploadChoosePdfs => 'PDFs auswählen';

  @override
  String get uploadTypeText => 'Text eingeben';

  @override
  String get uploadAllowed =>
      'Erlaubt sind JPEG, PNG, HEIC, WebP und PDF bis 10 MB oder Text bis 100 000 Zeichen.';

  @override
  String get uploadAllowedWithDictation =>
      'Erlaubt sind JPEG, PNG, HEIC, WebP und PDF bis 10 MB oder Text bis 100 000 Zeichen. Unter „Text eingeben“ kannst du den Text auch diktieren (bis 5 Minuten).';

  @override
  String get uploadPreparingPhotos => 'Bilder werden vorbereitet …';

  @override
  String get uploadTextLabel => 'Dokumentinhalt';

  @override
  String get uploadTextHint => 'Text des Dokuments eingeben oder einfügen';

  @override
  String get uploadTextHintDictation =>
      'Text des Dokuments eingeben, einfügen oder diktieren';

  @override
  String get uploadRecordVoiceNote => 'Sprachnotiz aufnehmen';

  @override
  String get uploadSpeechUnavailable =>
      'Sprachnotizen sind gerade nicht verfügbar.';

  @override
  String get uploadCheckAgain => 'Erneut prüfen';

  @override
  String get uploadImport => 'Importieren';

  @override
  String get uploadRemoveFile => 'Datei entfernen';

  @override
  String get uploadAnotherPhoto => 'Weiteres Foto';

  @override
  String get uploadAddPhotos => 'Bilder hinzufügen';

  @override
  String get uploadAddPdfs => 'PDFs hinzufügen';

  @override
  String uploadSelection(int count) {
    return 'Hochladen ($count)';
  }

  @override
  String get uploadDiscardAll => 'Auswahl verwerfen';

  @override
  String uploadLongBatch(int count, int from, int to) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          '$count Dateien: Das Lesen dauert etwa $from bis $to Minuten. Zum Senden muss die App offen bleiben, das Lesen läuft auf dem Server weiter.',
    );
    return '$_temp0';
  }

  @override
  String uploadProgress(int sent, int total) {
    return '$sent von $total gesendet';
  }

  @override
  String uploadDone(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          '$count Dateien gesendet. Sie werden jetzt im Hintergrund gelesen. Den Stand siehst du in der Zeitleiste.',
      one: '1 Datei gesendet. Sie wird jetzt im Hintergrund gelesen. Den Stand siehst du in der Zeitleiste.',
      zero: 'Keine neue Datei gesendet.',
    );
    return '$_temp0';
  }

  @override
  String get uploadCheckNewEntries =>
      'Bitte prüfe die neuen Einträge in der Zeitleiste.';

  @override
  String get uploadGoToTimeline => 'Zur Zeitleiste';

  @override
  String uploadDuplicates(int count) {
    return '$count schon vorhanden';
  }

  @override
  String uploadNotPossible(int count) {
    return '$count nicht möglich';
  }

  @override
  String get uploadOpenExisting => 'Vorhandenen Eintrag öffnen';

  @override
  String get uploadProcessing =>
      'Das Dokument wird ausgewertet.\nDas kann bis zu einer Minute dauern.';

  @override
  String get uploadReadingDocument => 'Dokument wird ausgewertet';

  @override
  String get uploadTranscriptNotice =>
      'Erkannter Text aus deiner Sprachnotiz. Bitte prüfen und bei Bedarf korrigieren, bevor du speicherst.';

  @override
  String get uploadTranscriptNumbers =>
      'Zahlen und Einheiten sind markiert. Bitte besonders genau prüfen.';

  @override
  String uploadNoticeNotPossible(String fileName, String reason) {
    return 'nicht möglich: $fileName – $reason';
  }

  @override
  String get uploadReasonFileMissing => 'Datei nicht mehr vorhanden';

  @override
  String get uploadReasonTooLarge => 'größer als 10 MB';

  @override
  String get uploadReasonNotStored => 'konnte nicht zwischengespeichert werden';

  @override
  String uploadNoticeDuplicate(String fileName) {
    return '$fileName: schon hochgeladen';
  }

  @override
  String uploadNoticeDuplicateProcessing(String fileName) {
    return '$fileName: schon hochgeladen, wird noch verarbeitet';
  }

  @override
  String uploadNoticeDuplicateFailed(String fileName) {
    return '$fileName: schon hochgeladen, fehlgeschlagen – in der Zeitleiste erneut versuchen';
  }

  @override
  String uploadNoticeListLost(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          'Die Liste der wartenden Dateien war beschädigt. $count Dateien wurden nicht gesendet. Bitte noch einmal auswählen.',
      one: 'Die Liste der wartenden Dateien war beschädigt. 1 Datei wurde nicht gesendet. Bitte noch einmal auswählen.',
    );
    return '$_temp0';
  }

  @override
  String get voiceRecordingLimit => 'Aufnahme läuft · höchstens 5 Minuten';

  @override
  String get voiceStarting => 'Aufnahme startet …';

  @override
  String get voiceStop => 'Stopp';

  @override
  String get voiceDiscard => 'Verwerfen';

  @override
  String get voiceTranscribing =>
      'Die Sprachnotiz wird in Text umgewandelt.\nDas kann bis zu zwei Minuten dauern.';

  @override
  String get voiceRecording => 'Aufnahme läuft';

  @override
  String get questionLabel => 'Deine Frage';

  @override
  String get questionHint =>
      'z. B. Welchen Hämoglobinwert hatte ich im Oktober?';

  @override
  String get questionSend => 'Frage senden';

  @override
  String get questionIntro =>
      'Die Antwort stützt sich nur auf deine hochgeladenen Dokumente und nennt die Stellen, aus denen sie stammt.';

  @override
  String questionAsked(String question) {
    return '„$question“';
  }

  @override
  String get questionSearching => 'Suche in deinen Dokumenten …';

  @override
  String get questionNotFound => 'Dazu finde ich nichts in deinen Dokumenten.';

  @override
  String get questionSources => 'Quellen';

  @override
  String questionShowSource(int number) {
    return 'Quelle $number anzeigen';
  }

  @override
  String get questionNoDate => 'ohne Datum';

  @override
  String get questionIssuerUnknown => 'Quelle unbekannt';

  @override
  String questionSourceLabel(
    int number,
    String type,
    String date,
    String issuer,
  ) {
    return 'Quelle $number: $type, $date, $issuer';
  }

  @override
  String get questionOpenEntry => 'Eintrag öffnen';

  @override
  String questionShowPassageOf(int number) {
    return 'Textstelle von Quelle $number anzeigen';
  }

  @override
  String questionHidePassageOf(int number) {
    return 'Textstelle von Quelle $number ausblenden';
  }

  @override
  String get questionShowPassage => 'Textstelle anzeigen';

  @override
  String get questionHidePassage => 'Textstelle ausblenden';

  @override
  String get questionLoadingText => 'Text wird geladen';

  @override
  String questionExcerpt(String excerpt) {
    return '„$excerpt“';
  }

  @override
  String get questionEntryGone => 'Der Eintrag ist nicht mehr vorhanden.';

  @override
  String get questionTextUnavailable =>
      'Der ganze Text kann gerade nicht geladen werden.';

  @override
  String get originalImageUnavailable =>
      'Das Bild kann auf diesem Gerät nicht angezeigt werden.';

  @override
  String originalTypeUnavailable(String mimeType) {
    return 'Dieser Dateityp ($mimeType) kann nicht angezeigt werden.';
  }

  @override
  String get originalTextEmpty => 'Die Textdatei ist leer.';

  @override
  String get originalOpenWhole => 'Ganzes Original öffnen';

  @override
  String originalLocationLabel(String value) {
    return 'Stelle im Original: $value';
  }

  @override
  String originalMatch(int index, int count) {
    return 'Fundstelle $index von $count';
  }

  @override
  String originalPage(int page) {
    return 'Seite $page';
  }

  @override
  String get originalPreviousMatch => 'Vorherige Fundstelle';

  @override
  String get originalNextMatch => 'Nächste Fundstelle';

  @override
  String get originalLocationUnavailable =>
      'Diese Stelle kann nicht angezeigt werden.';

  @override
  String get originalPdfUnavailable =>
      'Das PDF kann nicht angezeigt werden. Möglicherweise ist die Datei beschädigt oder geschützt.';

  @override
  String originalPdfPageOf(int page, int count) {
    return 'Seite $page von $count';
  }
}

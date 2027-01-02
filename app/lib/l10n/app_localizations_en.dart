// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get languageNativeName => 'English';

  @override
  String get settingsLanguageTitle => 'Language';

  @override
  String get settingsLanguageSubtitle =>
      'For all texts in the app. Your documents are never translated.';

  @override
  String settingsLanguageSystem(String language) {
    return 'Same as phone ($language)';
  }

  @override
  String settingsLanguageDraft(String language) {
    return '$language (draft)';
  }

  @override
  String commonFileSizeBytes(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count bytes',
      one: '1 byte',
    );
    return '$_temp0';
  }

  @override
  String get moduleHealth => 'Health';

  @override
  String get moduleHealthDescription => 'Reports, letters, lab results';

  @override
  String get moduleNutrition => 'Nutrition';

  @override
  String get moduleNutritionDescription => 'Meals and nutrients';

  @override
  String get moduleRecipes => 'Recipes';

  @override
  String get moduleRecipesDescription => 'Collect cooking recipes';

  @override
  String get moduleSport => 'Sport';

  @override
  String get moduleSportDescription => 'Training and competitions';

  @override
  String get typeDoctorLetter => 'Doctor\'s letter';

  @override
  String get typeLabReport => 'Lab report';

  @override
  String get typePrescription => 'Prescription';

  @override
  String get typeOther => 'Other';

  @override
  String get entryTitleFallback => 'Document';

  @override
  String get settingsIconSizeNormal => 'Normal';

  @override
  String get settingsIconSizeLarge => 'Large';

  @override
  String get settingsIconSizeExtraLarge => 'Extra large';

  @override
  String get statusEntryProcessing => 'Processing';

  @override
  String get statusEntryFailed => 'Failed';

  @override
  String get statusEntryReview => 'Please check';

  @override
  String get statusEntryOk => 'OK';

  @override
  String get statusRoutineUpcoming => 'planned';

  @override
  String get statusRoutineActive => 'active';

  @override
  String get statusRoutinePaused => 'paused';

  @override
  String statusRoutinePausedUntil(String date) {
    return 'paused until $date';
  }

  @override
  String get statusRoutineEnded => 'ended';

  @override
  String get statusOccurrenceOpen => 'to do';

  @override
  String get statusOccurrenceDone => 'done';

  @override
  String get statusOccurrenceSkipped => 'skipped';

  @override
  String get statusOccurrencePaused => 'paused';

  @override
  String get statusNotFoundInOriginal => 'Please check: not found in original';

  @override
  String get statusNotFoundWithDate =>
      'Please check: value or date not found in the original';

  @override
  String routineIntervalHourly(int interval) {
    String _temp0 = intl.Intl.pluralLogic(
      interval,
      locale: localeName,
      other: 'every $interval hours',
      one: 'every hour',
    );
    return '$_temp0';
  }

  @override
  String routineIntervalDaily(int interval) {
    String _temp0 = intl.Intl.pluralLogic(
      interval,
      locale: localeName,
      other: 'every $interval days',
      one: 'every day',
    );
    return '$_temp0';
  }

  @override
  String routineIntervalWeekly(int interval) {
    String _temp0 = intl.Intl.pluralLogic(
      interval,
      locale: localeName,
      other: 'every $interval weeks',
      one: 'every week',
    );
    return '$_temp0';
  }

  @override
  String listTwo(String first, String second) {
    return '$first and $second';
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
    return '$first, and $second';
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
      other: 'every $interval hours from $start to $end',
      one: 'hourly from $start to $end',
    );
    return '$_temp0';
  }

  @override
  String routineScheduleDaily(int interval, String times) {
    String _temp0 = intl.Intl.pluralLogic(
      interval,
      locale: localeName,
      other: 'every $interval days at $times',
      one: 'daily at $times',
    );
    return '$_temp0';
  }

  @override
  String routineScheduleWeekly(int interval, String days, String times) {
    String _temp0 = intl.Intl.pluralLogic(
      interval,
      locale: localeName,
      other: 'every $interval weeks on $days at $times',
      one: 'weekly on $days at $times',
    );
    return '$_temp0';
  }

  @override
  String routinePlanFrom(String plan, String date) {
    return '$plan, from $date';
  }

  @override
  String routinePlanUntil(String plan, String date) {
    return '$plan, until $date';
  }

  @override
  String routinePlanFromUntil(String plan, String start, String end) {
    return '$plan, from $start until $end';
  }

  @override
  String routineProgressToday(int done, int total) {
    return 'Today: $done of $total';
  }

  @override
  String routineProgressTodayAmount(String done, String target) {
    return 'Today: $done of $target';
  }

  @override
  String routineProgressWeek(int done, int total) {
    return 'This week: $done of $total';
  }

  @override
  String routineProgressWeekAmount(String done, String target) {
    return 'This week: $done of $target';
  }

  @override
  String routineProgressDay(int day, int days) {
    return 'Day $day of $days';
  }

  @override
  String routineWeekdayDate(DateTime date) {
    final intl.DateFormat dateDateFormat = intl.DateFormat(
      'EEE, MMM d',
      localeName,
    );
    final String dateString = dateDateFormat.format(date);

    return '$dateString';
  }

  @override
  String routineWhenTomorrow(String time) {
    return 'tomorrow, $time';
  }

  @override
  String routineWhenDate(String date, String time) {
    return '$date, $time';
  }

  @override
  String get routineNew => 'New routine';

  @override
  String get routineYes => 'Yes';

  @override
  String get routineNo => 'No';

  @override
  String get routineOtherAmount => 'Other amount';

  @override
  String routineMessageDone(String name) {
    return '“$name” done.';
  }

  @override
  String routineMessageSkipped(String name) {
    return '“$name” skipped.';
  }

  @override
  String routineMessageCreated(String name) {
    return '“$name” created.';
  }

  @override
  String routineMessageDeleted(String name) {
    return '“$name” deleted.';
  }

  @override
  String routineMessagePaused(String name) {
    return '“$name” paused.';
  }

  @override
  String routineMessageResumed(String name) {
    return '“$name” is no longer paused.';
  }

  @override
  String get routineMessageSaved => 'Changes saved.';

  @override
  String routineMessageExtra(String amount) {
    return '$amount added.';
  }

  @override
  String routineProgressCount(int done, int due) {
    return '$done of $due done';
  }

  @override
  String routineProgressCountSkipped(int done, int due, int skipped) {
    return '$done of $due done, $skipped skipped';
  }

  @override
  String get routineAmount => 'Amount';

  @override
  String routineAmountLine(String amount) {
    return 'Amount: $amount';
  }

  @override
  String routineStartLine(String date) {
    return 'Start: $date';
  }

  @override
  String routineEndLine(String date) {
    return 'End: $date';
  }

  @override
  String get routineEndNone => 'End: none';

  @override
  String get amountInvalid => 'Please enter an amount, e.g. 250 or 0.5.';

  @override
  String amountReading(String amount) {
    return '= $amount';
  }

  @override
  String get routineDetailTitle => 'Routine';

  @override
  String get routineProgressTitle => 'Progress';

  @override
  String get routineDueToday => 'Due today';

  @override
  String get routineDueTodayNone => 'Nothing is due today.';

  @override
  String get routineComingUp => 'Coming up';

  @override
  String routineComingUpNone(String date) {
    return 'Nothing else is due up to $date.';
  }

  @override
  String get routineStillToDo => 'still to do';

  @override
  String get routineRecord => 'Record';

  @override
  String get routineTakeBack => 'Undo';

  @override
  String get routineTakeBackTitle => 'Undo this?';

  @override
  String routineTakeBackText(String time) {
    return 'Then $time will be to do again.';
  }

  @override
  String get routineAddExtra => 'Add extra';

  @override
  String get routineExtraHelper =>
      'Counts towards the amount, not as a scheduled time.';

  @override
  String get routineHistory => 'History';

  @override
  String get routineHistoryNone => 'No history in the last 30 days.';

  @override
  String routineHistoryLine(String when, String status) {
    return '$when · $status';
  }

  @override
  String routineHistoryLineAmount(String when, String status, String amount) {
    return '$when · $status ($amount)';
  }

  @override
  String get routineHistoryDelete => 'Delete history entry';

  @override
  String get routineHistoryDeleteTitle => 'Delete history entry?';

  @override
  String get routineHistoryDeleteText => 'The history entry will be deleted.';

  @override
  String get routineHistoryDeleteReopens =>
      'The history entry will be deleted, and its scheduled time will be to do again.';

  @override
  String get routineSourceApp => 'in the app';

  @override
  String get routineSourceExtra => 'extra, in the app';

  @override
  String get routineSourceReminder => 'from the reminder';

  @override
  String get routineSourceDocument => 'from a document';

  @override
  String get routineActions => 'Actions';

  @override
  String get routinePause => 'Pause';

  @override
  String get routineResume => 'Resume';

  @override
  String get routinePauseTitle => 'Pause routine';

  @override
  String get routinePauseOpen => 'Until I resume';

  @override
  String get routinePauseWeek => 'For one week';

  @override
  String get routinePauseDate => 'Until a date …';

  @override
  String get routinePauseDateHelp => 'Pause until';

  @override
  String get routineDeleteTitle => 'Delete routine?';

  @override
  String routineDeleteText(String name) {
    return '“$name” and its whole history will be deleted. This can\'t be undone.';
  }

  @override
  String get routineFormEditTitle => 'Edit routine';

  @override
  String get routineFormName => 'Name';

  @override
  String get routineFormNameHint => 'e.g. Vitamin D';

  @override
  String get routineFormWithAmount => 'With amount';

  @override
  String get routineFormWithAmountHint => 'e.g. 2 tablets or 250 ml each time';

  @override
  String get routineUnit => 'Unit';

  @override
  String get routineUnitHint => 'e.g. tablets';

  @override
  String get routineUnitPieces => 'pieces';

  @override
  String get routineUnitMl => 'ml';

  @override
  String get routineUnitG => 'g';

  @override
  String get routineUnitMg => 'mg';

  @override
  String get routineUnitDrops => 'drops';

  @override
  String get routineSchedule => 'Schedule';

  @override
  String get routineFrequencyHourly => 'hourly';

  @override
  String get routineFrequencyDaily => 'daily';

  @override
  String get routineFrequencyWeekly => 'weekly';

  @override
  String get routineIntervalLess => 'Shorter interval';

  @override
  String get routineIntervalMore => 'Longer interval';

  @override
  String get routineWindow => 'Time window';

  @override
  String routineWindowFrom(String time) {
    return 'from $time';
  }

  @override
  String routineWindowTo(String time) {
    return 'to $time';
  }

  @override
  String get routineDays => 'Days';

  @override
  String get routineTimes => 'Times';

  @override
  String routineTimeRemove(String time) {
    return 'Remove $time';
  }

  @override
  String get routineTimeAdd => 'Add time';

  @override
  String get routinePeriod => 'Period';

  @override
  String get routineNoEnd => 'No end';

  @override
  String get routinesGone => 'This routine no longer exists.';

  @override
  String get routinesOccurrenceGone => 'This scheduled time no longer exists.';

  @override
  String get routinesPermissionTitle => 'Reminders';

  @override
  String get routinesPermissionText =>
      'Lifelog needs your permission to show notifications, so it can remind you of your routines.';

  @override
  String get routinesRemindersOff =>
      'Reminders are off. You can still record your routines.';

  @override
  String get routinesTurnOn => 'Turn on';

  @override
  String get routinesAllowHint =>
      'Please allow notifications under Settings › Apps › Lifelog › Notifications.';

  @override
  String get routinesToday => 'Today';

  @override
  String get routinesOther => 'Other routines';

  @override
  String get routinesEmptyTitle => 'No routines yet';

  @override
  String get routinesEmptyText =>
      'A routine reminds you of something you want to do regularly, for example taking vitamin D every morning. Tap “New routine” below.';

  @override
  String get routinesDoneToday => 'Done for today';

  @override
  String routinesOverdue(String time) {
    return 'Due at $time – still to do';
  }

  @override
  String routinesNext(String when) {
    return 'Next: $when';
  }

  @override
  String get routinesPaused => 'Paused';

  @override
  String routinesPausedUntil(String date) {
    return 'Paused until $date';
  }

  @override
  String routinesStartsOn(String date) {
    return 'Starts on $date';
  }

  @override
  String routinesStartsOnPaused(String date) {
    return 'Starts on $date, paused';
  }

  @override
  String routinesStartsOnPausedUntil(String date, String until) {
    return 'Starts on $date, paused until $until';
  }

  @override
  String routinesEndedOn(String date) {
    return 'Ended on $date';
  }

  @override
  String reminderText(String time) {
    return '$time – done?';
  }

  @override
  String reminderTextAmount(String time, String amount) {
    return '$time · $amount – done?';
  }

  @override
  String get reminderPrivateTitle => 'Lifelog: Reminder';

  @override
  String reminderPrivateText(String time) {
    return 'Time for your routine · $time';
  }

  @override
  String get reminderOpenAppTitle => 'Your reminders will stop soon';

  @override
  String get reminderOpenAppText =>
      'Open Lifelog once to keep your reminders and alarms going. The app plans at most 7 days ahead.';

  @override
  String get reminderChannelName => 'Routine reminders';

  @override
  String get reminderChannelDescription =>
      'Reminds you when your routines are due.';

  @override
  String get routineAlarm => 'Alarm';

  @override
  String get routineAlarmHint =>
      'Rings for up to 1 minute when it is due, even on silent. Without an answer it rings again after 10 and 20 minutes.';

  @override
  String get routineAlarmOn => 'Alarm: on';

  @override
  String get routineWithAlarm => 'With alarm';

  @override
  String get alarmDoNotDisturb =>
      'In Do Not Disturb it only rings if alarms are allowed there.';

  @override
  String get alarmBattery =>
      'If the test alarm does not ring, allow background activity for Lifelog in the phone\'s battery settings.';

  @override
  String get alarmPermissionText =>
      'So that the alarm rings on time, allow Lifelog to set alarms on the next page.';

  @override
  String get alarmNotAllowed =>
      'The alarm is not allowed to ring. You get a normal reminder instead, often a little later.';

  @override
  String get alarmAllow => 'Allow';

  @override
  String get alarmChannelOff =>
      'The alarm is turned off in the phone\'s settings. You get a normal reminder instead.';

  @override
  String get alarmOpenSettings => 'Open settings';

  @override
  String get alarmTest => 'Test alarm';

  @override
  String get alarmTestStarted =>
      'The test alarm rings in about 10 seconds. You can lock the phone now.';

  @override
  String get alarmTestText => 'This is how the alarm rings.';

  @override
  String get alarmTestStop => 'Stop';

  @override
  String get alarmSnooze => 'In 10 minutes';

  @override
  String get alarmChannelName => 'Routine alarms';

  @override
  String get alarmChannelDescription =>
      'Rings when a routine with an alarm is due.';

  @override
  String occurrenceDue(String when) {
    return 'Due: $when';
  }

  @override
  String occurrenceDueOpen(String when) {
    return 'Due: $when (still to do)';
  }

  @override
  String get occurrencePaused => 'The routine is paused on this day.';

  @override
  String occurrenceAlreadyRecorded(String status) {
    return 'Already recorded: $status.';
  }

  @override
  String get occurrenceSaveAmount => 'Save amount';

  @override
  String get occurrenceYesDone => 'Yes, done';

  @override
  String get occurrenceNoSkipped => 'No, skipped';

  @override
  String get timeTitle => 'Time';

  @override
  String get timeHour => 'Hour';

  @override
  String get timeMinute => 'Minute';

  @override
  String get timeMissing => 'missing';

  @override
  String timeRange(int max) {
    return '00 to $max';
  }

  @override
  String errorGeneric(String code) {
    return 'Something went wrong ($code). Please try again.';
  }

  @override
  String get errorInvalidId => 'This ID is not valid.';

  @override
  String get errorFileMissing => 'Nothing was sent. Please try again.';

  @override
  String errorFieldNotCorrectable(String field) {
    return 'The field $field can\'t be corrected.';
  }

  @override
  String get errorQuestionMissing => 'Please type a question.';

  @override
  String get errorQuestionTooLong =>
      'The question is too long. It can have at most 500 characters.';

  @override
  String get errorEntryNotFound => 'This entry doesn\'t exist.';

  @override
  String get errorFactNotFound => 'This detail isn\'t in the entry.';

  @override
  String get errorDuplicate => 'You\'ve already added this.';

  @override
  String get errorTextTooLong => 'The text is longer than 100,000 characters.';

  @override
  String get errorFileTooLarge => 'The file is larger than 10 MB.';

  @override
  String get errorUnsupportedFileType => 'This file type isn\'t supported.';

  @override
  String get errorUnreadable =>
      'This can\'t be read. Please try another photo or file.';

  @override
  String get errorInternal =>
      'Something went wrong on the server. Please try again later.';

  @override
  String get errorExtractionFailed =>
      'The document couldn\'t be read. Please try again.';

  @override
  String get errorModelUnavailable =>
      'This service isn\'t available right now. Please try again later.';

  @override
  String get errorUploadTimeout => 'Sending took too long. Please try again.';

  @override
  String get errorEntryUnreadable =>
      'No readable document found. Try a sharper photo.';

  @override
  String get errorEntryModelUnavailable =>
      'Text recognition isn\'t available right now. Please try again later.';

  @override
  String get errorEntryNotReadyProcessing =>
      'This entry is still being processed.';

  @override
  String get errorEntryNotReadyFailed => 'This entry could not be processed.';

  @override
  String get errorEntryNotFailed =>
      'This entry doesn\'t need to be processed again.';

  @override
  String get errorAudioTooLong =>
      'The recording is longer than 5 minutes. Please speak for less time or split it up.';

  @override
  String get errorNoSpeech => 'No speech can be heard in the recording.';

  @override
  String get errorUnauthorized => 'Please log in.';

  @override
  String get errorPasswordChangeRequired =>
      'Please change your start password first.';

  @override
  String get errorInvalidCredentials => 'Username or password is wrong.';

  @override
  String get errorWrongPassword => 'Your current password is wrong.';

  @override
  String get errorTooManyAttempts =>
      'Too many failed tries. Please try again in a few minutes.';

  @override
  String errorTooManyAttemptsWait(int minutes) {
    String _temp0 = intl.Intl.pluralLogic(
      minutes,
      locale: localeName,
      other: 'Too many failed tries. Please wait about $minutes minutes.',
      one: 'Too many failed tries. Please wait about 1 minute.',
    );
    return '$_temp0';
  }

  @override
  String get errorLimitReached =>
      'You\'ve reached your daily limit. You can continue tomorrow.';

  @override
  String get errorRoutineNotFound => 'This routine doesn\'t exist.';

  @override
  String get errorRoutineLogNotFound => 'This history entry doesn\'t exist.';

  @override
  String get errorRoutineLogExists =>
      'This scheduled time is already recorded.';

  @override
  String get errorRoutineNameTaken =>
      'You already have a routine with this name.';

  @override
  String get errorRoutineLimitRoutines =>
      'You already have 50 routines. Delete one before you add a new one.';

  @override
  String get errorRoutineLimitPauses =>
      'This routine has been paused too often.';

  @override
  String get errorRoutineLimitLogs =>
      'No more history entries are possible for this routine today.';

  @override
  String get errorRoutineLimitOther => 'The limit for routines is reached.';

  @override
  String get errorNetworkTimeout =>
      'The server is not answering. Please try again later.';

  @override
  String get errorNetworkOffline =>
      'No connection to the server. Please check your internet connection.';

  @override
  String get errorUploadPausedConnection =>
      'No connection to the server. The other files wait until you try again.';

  @override
  String get errorUnexpectedIncomplete => 'The server\'s answer is incomplete.';

  @override
  String errorUnexpectedStatus(int status) {
    return 'Unexpected answer from the server (status $status).';
  }

  @override
  String get errorUnexpectedResponse => 'Unexpected answer from the server.';

  @override
  String get errorPickAccessDenied =>
      'No access to the camera or photos. Please allow it in the phone\'s settings.';

  @override
  String get errorPickFailed => 'Choosing didn\'t work. Please try again.';

  @override
  String errorFilesTooLarge(int count, String fileNames) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          '$count files are larger than 10 MB and were not added: $fileNames.',
      one: '$fileNames is larger than 10 MB and was not added.',
    );
    return '$_temp0';
  }

  @override
  String get errorMicrophoneDenied =>
      'No access to the microphone. Please allow it in the phone\'s settings.';

  @override
  String get errorRecordingStart =>
      'The recording couldn\'t start. Please try again.';

  @override
  String get errorRecordingSave =>
      'The recording couldn\'t be saved. Please record again.';

  @override
  String errorFieldUnknown(String field) {
    return 'Unknown field: $field.';
  }

  @override
  String errorFieldReadOnly(String field) {
    return 'The field $field can\'t be changed.';
  }

  @override
  String get errorFieldMode => 'Unknown mode. Allowed are wait and background.';

  @override
  String get errorFieldTextEncoding => 'The text is not valid UTF-8.';

  @override
  String get errorFieldModule => 'Unknown module. So far there is only health.';

  @override
  String get errorFieldAudio => 'Please send exactly one recording.';

  @override
  String get errorFieldType => 'The type must be a text.';

  @override
  String get errorFieldTypeUnknown => 'Unknown type.';

  @override
  String get errorFieldDocumentDate =>
      'Please enter the document date as YYYY-MM-DD.';

  @override
  String get errorFieldDocumentDateCheck => 'Please check the document date.';

  @override
  String get errorFieldIssuer => 'The issuer must be a text or empty.';

  @override
  String get errorFieldFactId => 'Each detail needs an id.';

  @override
  String errorFieldFactDuplicate(String factId) {
    return 'The detail $factId appears more than once.';
  }

  @override
  String errorFieldFactNoChange(String factId) {
    return 'The detail $factId has no change.';
  }

  @override
  String get errorFieldFacts => 'Please check the details.';

  @override
  String get errorFieldFactValueType => 'The value must be a text.';

  @override
  String get errorFieldFactValueEmpty => 'The value can\'t be empty.';

  @override
  String get errorFieldFactUnit => 'The unit must be a text or empty.';

  @override
  String get errorFieldDisplayName =>
      'Your name must be 1 to 50 characters long.';

  @override
  String get errorFieldTimeZone => 'Unknown time zone.';

  @override
  String get errorFieldConsentVersion =>
      'Please send the version of the notice.';

  @override
  String get errorFieldPasswordTooShort =>
      'The new password must have at least 10 characters.';

  @override
  String get errorFieldPasswordTooLong =>
      'The new password is too long. It can have at most 72 bytes; letters like ä count twice.';

  @override
  String get errorFieldPasswordNoChange =>
      'The new password must be different from the current one.';

  @override
  String get errorFieldPassword => 'Please choose a different new password.';

  @override
  String get errorFieldName => 'The name must be 1 to 60 characters long.';

  @override
  String get errorFieldAmount =>
      'The amount must be more than 0 and at most 100,000.';

  @override
  String get errorFieldAmountSkipped => 'Skipped times have no amount.';

  @override
  String get errorFieldUnitType => 'The unit must be a text.';

  @override
  String get errorFieldUnitLength => 'The unit can have at most 20 characters.';

  @override
  String get errorFieldUnitNeedsAmount => 'A unit needs an amount.';

  @override
  String get errorFieldUnit => 'Please check the unit.';

  @override
  String get errorFieldSchedule => 'Please choose a schedule.';

  @override
  String get errorFieldFrequency => 'Unknown schedule.';

  @override
  String get errorFieldScheduleForeign =>
      'This field doesn\'t fit the chosen schedule.';

  @override
  String errorFieldInterval(int min, int max) {
    return 'The interval must be between $min and $max.';
  }

  @override
  String get errorFieldScheduleCheck => 'Please check the schedule.';

  @override
  String get errorFieldTimeFormat => 'Please enter times as HH:MM, e.g. 08:00.';

  @override
  String get errorFieldWindowOrder =>
      'The time window must end after it starts.';

  @override
  String get errorFieldTimesRequired => 'Please add at least one time.';

  @override
  String get errorFieldTimesTooMany => 'At most 24 times per day.';

  @override
  String get errorFieldTimesDuplicate => 'Each time only once.';

  @override
  String get errorFieldWeekdaysRequired => 'Please choose at least one day.';

  @override
  String get errorFieldWeekdayUnknown => 'Unknown day.';

  @override
  String get errorFieldWeekdayDuplicate => 'Each day only once.';

  @override
  String get errorFieldDateFormat => 'Please enter the date as YYYY-MM-DD.';

  @override
  String get errorFieldDateRange => 'The date must be between 2000 and 2099.';

  @override
  String get errorFieldEndBeforeStart =>
      'The end date can\'t be before the start date.';

  @override
  String get errorFieldStartAfterEnd =>
      'The start date can\'t be after the end date.';

  @override
  String get errorFieldAlarm => 'The alarm must be on or off.';

  @override
  String get errorFieldPauseUntil => 'The pause can\'t end before today.';

  @override
  String get errorFieldDate => 'Please check the date.';

  @override
  String get errorFieldLogStatus => 'Unknown status.';

  @override
  String get errorFieldLogSource => 'Unknown source.';

  @override
  String get errorFieldInstant => 'Please enter a valid time.';

  @override
  String get errorFieldNoOccurrence =>
      'Nothing is scheduled for this routine at this time.';

  @override
  String get errorFieldFutureOccurrence =>
      'Future times can\'t be recorded yet.';

  @override
  String get errorFieldEarlyTakenAt =>
      'The time can\'t be before the year 2000.';

  @override
  String get errorFieldFutureTakenAt => 'The time can\'t be in the future.';

  @override
  String get commonCancel => 'Cancel';

  @override
  String get commonSave => 'Save';

  @override
  String get commonTryAgain => 'Try again';

  @override
  String get commonLogOut => 'Log out';

  @override
  String get commonContinue => 'Continue';

  @override
  String get commonLater => 'Later';

  @override
  String get commonUndo => 'Undo';

  @override
  String get commonDelete => 'Delete';

  @override
  String get commonEdit => 'Edit';

  @override
  String get commonClose => 'Close';

  @override
  String get commonOk => 'OK';

  @override
  String get commonLoading => 'Loading';

  @override
  String get loginLogIn => 'Log in';

  @override
  String get loginWelcome => 'Welcome to Lifelog';

  @override
  String get loginUsername => 'Username';

  @override
  String get loginPassword => 'Password';

  @override
  String get loginMissingFields => 'Please enter your username and password.';

  @override
  String get loginForgotPassword =>
      'Forgot your password? Get in touch with us.';

  @override
  String get loginNoticeRelogin => 'Please log in again.';

  @override
  String loginMockAccounts(String start, String admin) {
    return 'Mock accounts: tester01 / $start or admin / $admin';
  }

  @override
  String get mockBadge => 'Mock';

  @override
  String get mockTooltip => 'The app shows sample data, no backend connected.';

  @override
  String get passwordShow => 'Show password';

  @override
  String get passwordHide => 'Hide password';

  @override
  String get passwordChooseTitle => 'Choose your password';

  @override
  String get passwordChangeTitle => 'Change password';

  @override
  String get passwordMandatoryIntro =>
      'You logged in with a start password. Please choose your own password now.';

  @override
  String get passwordCurrent => 'Current password';

  @override
  String get passwordNew => 'New password';

  @override
  String passwordNewHelper(int min, int max) {
    return 'At least $min characters, at most $max bytes (letters like ä count twice).';
  }

  @override
  String get passwordRepeat => 'Repeat new password';

  @override
  String get passwordSave => 'Save password';

  @override
  String get passwordChanged =>
      'Password changed. Other devices have been logged out.';

  @override
  String get passwordErrorCurrentMissing =>
      'Please enter your current password.';

  @override
  String get passwordErrorMismatch => 'The two new passwords do not match.';

  @override
  String get consentTitle => 'Before you start';

  @override
  String get consentPrivacyNotice => 'Privacy notice';

  @override
  String get consentNotNow => 'Not now';

  @override
  String get consentAgree => 'Agree';

  @override
  String consentVersionLabel(String version) {
    return 'Version $version';
  }

  @override
  String get consentP1 =>
      'Lifelog is a test version from a software practical course at the University of Salzburg (Dylan Müller and Dogan Bräuer, supervised by Prof. Pree). There may be errors. The AI\'s answers can be wrong and are not medical advice.';

  @override
  String get consentP2 =>
      'What happens to your documents: What you upload, type or record is processed on our server at the provider netcup in Germany. We store the original files (photos, PDFs) there, encrypted, and everything else (recognized text, values, routines) in a database at MongoDB Atlas in Frankfurt. To read it and to answer your questions, we send the content to Google Gemini, and for voice notes also the recording itself, so that it can be turned into text; we do not keep the recording. Photos and scanned pages are also read by Claude from Anthropic, as a check; if Google Gemini is overloaded, Claude reads a document instead. We use the paid version of both: there, Google and Anthropic do not use the content to improve their products, but store it for a limited time.';

  @override
  String get consentP3 =>
      'Routines and reminders: Your routines and what you log for them (done, skipped, amounts) are also stored at MongoDB Atlas in Frankfurt. They are not sent to Google Gemini. Reminders are planned by the app on your phone only; a routine\'s name can appear in the notification there.';

  @override
  String get consentP4 =>
      'Who can see your data: Your documents and routines are visible only to you; other users have no access. Only the people responsible for running Lifelog and the providers named above have access to the server and the database. We only look at your content if it is needed to fix a problem and you have agreed beforehand.';

  @override
  String get consentP5 =>
      'How long: After the test phase we delete everything, unless you want to keep your account. So that nothing is lost if a technical error occurs, we back up the database and the original files every night, encrypted, on our server in Germany. Each backup is deleted after 14 days. So whatever you delete is also gone from the backups after 14 days at the latest.';

  @override
  String consentP6(String email) {
    return 'Withdrawing consent: You can withdraw your consent at any time. Write to $email and we will delete your account with all your data.';
  }

  @override
  String get consentP7 =>
      'Health data is specially protected. By tapping “Agree”, you explicitly consent to us processing it in this way for this test.';

  @override
  String get settingsTitle => 'Settings';

  @override
  String settingsLoggedInAs(String name, String username) {
    return 'Logged in as $name ($username)';
  }

  @override
  String get settingsChangeName => 'Change name';

  @override
  String get settingsNameLabel => 'Your name';

  @override
  String settingsNameHelper(int max) {
    return '1 to $max characters';
  }

  @override
  String get settingsNameChanged => 'Name changed.';

  @override
  String get settingsIconSizeTitle => 'Icon size';

  @override
  String get settingsIconSizeSubtitle =>
      'For the status icons in the timeline and in entries.';

  @override
  String get settingsShowNextReminder => 'Show next reminder now';

  @override
  String get settingsDebugOnly => 'Developer version only';

  @override
  String get settingsNoReminderLeft => 'Nothing else is due today.';

  @override
  String get settingsLogoutTitle => 'Log out?';

  @override
  String get settingsLogoutMessage =>
      'Next time you open the app, you will need your username and password again.';

  @override
  String get modulesComingSoon => 'Coming soon';

  @override
  String modulesComingSoonLabel(String module) {
    return '$module, coming soon';
  }

  @override
  String get navHome => 'Home';

  @override
  String get navTimeline => 'Timeline';

  @override
  String get navRoutines => 'Routines';

  @override
  String get navUpload => 'Upload';

  @override
  String get navUploadTab => 'Upload';

  @override
  String get navAsk => 'Ask';

  @override
  String get navSeries => 'Values';

  @override
  String get seriesTitle => 'Values over time';

  @override
  String get seriesEmptyTitle => 'No values over time yet';

  @override
  String get seriesEmptyText =>
      'Values appear here once they are in at least two documents with a date and are confirmed by the comparison or checked by you. Prescriptions do not count.';

  @override
  String seriesCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count values',
      one: '1 value',
    );
    return '$_temp0';
  }

  @override
  String seriesLatest(String value, String date) {
    return 'latest $value on $date';
  }

  @override
  String get seriesNoAssessment =>
      'Only what is printed in your documents, without any assessment.';

  @override
  String get seriesNoChart =>
      'Not enough numbers for a chart. The values are listed below.';

  @override
  String seriesChartSemantics(String name, int count) {
    return 'Chart of $name with $count values. The values are listed below.';
  }

  @override
  String get seriesBandLegend =>
      'Shaded: the reference range printed on each document';

  @override
  String get seriesPairLegend =>
      'Solid line: upper value, dashed line: lower value (e.g. 135/85)';

  @override
  String get seriesFlagLegend => 'Red dot: marked by the lab';

  @override
  String get seriesValues => 'Values';

  @override
  String seriesReference(String reference) {
    return 'reference $reference';
  }

  @override
  String seriesConverted(String value) {
    return 'converted: $value';
  }

  @override
  String seriesFlag(String flag) {
    return 'Marked by the lab: $flag';
  }

  @override
  String get timelineSortBy => 'Sort by';

  @override
  String get timelineSortDocumentDate => 'By document date';

  @override
  String get timelineSortImportedAt => 'By date added';

  @override
  String get timelineOrderDescTooltip => 'Newest first (tap: oldest first)';

  @override
  String get timelineOrderAscTooltip => 'Oldest first (tap: newest first)';

  @override
  String timelineSortLine(String sort, String order) {
    String _temp0 = intl.Intl.selectLogic(sort, {
      'documentDate': 'Document date',
      'other': 'Date added',
    });
    String _temp1 = intl.Intl.selectLogic(order, {
      'desc': 'newest first',
      'other': 'oldest first',
    });
    return '$_temp0 · $_temp1';
  }

  @override
  String timelineReviewAll(int count) {
    return 'Check all ($count)';
  }

  @override
  String timelineRetryAll(int count) {
    return 'Try all again ($count)';
  }

  @override
  String get timelineAllTypes => 'All types';

  @override
  String get timelineFilterTitle => 'Filter by type';

  @override
  String timelineTypeCount(String type, int count) {
    return '$type ($count)';
  }

  @override
  String timelineFilterRemove(String type) {
    return 'Remove filter “$type”';
  }

  @override
  String timelineRetried(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count entries are being processed again.',
      one: '1 entry is being processed again.',
    );
    return '$_temp0';
  }

  @override
  String timelineRetriedStopped(int count, String error) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count entries are being processed again.',
      one: '1 entry is being processed again.',
    );
    return '$_temp0 $error';
  }

  @override
  String get timelineFailedFallback => 'Reading didn\'t work.';

  @override
  String get timelineIssuerUnknown => 'Issuer unknown';

  @override
  String timelineImportedAt(String dateTime) {
    return 'Added: $dateTime';
  }

  @override
  String get timelineNoDate => 'no date';

  @override
  String get timelineGroupNotReady => 'Not ready yet';

  @override
  String get timelineGroupNoDate => 'No date';

  @override
  String get timelineEmptyTitle => 'No documents yet.';

  @override
  String get timelineEmptyText =>
      'Upload a photo, a PDF or a text. It will then show up here in the timeline.';

  @override
  String get timelineEmptyUpload => 'Upload document';

  @override
  String get entryLoadingTitle => 'Entry';

  @override
  String entrySeriesPosition(int number, int count) {
    return '$number of $count';
  }

  @override
  String get entryDelete => 'Delete entry';

  @override
  String get entryDeleteTitle => 'Delete entry?';

  @override
  String get entryDeleteText =>
      'The entry, its original file and its search data will be deleted for good.';

  @override
  String get entryMessageCorrected => 'Change saved.';

  @override
  String get entryMessageDeleted => 'Entry deleted.';

  @override
  String get entryMessageSaved => 'Saved.';

  @override
  String entryMessageSavedNotReviewed(String error) {
    return 'Saved, but not marked as checked: $error';
  }

  @override
  String get entryMessageDiscarded => 'Discarded.';

  @override
  String get entryMessageRetrying => 'Processing again.';

  @override
  String get entryMessageReviewed => 'Marked as checked.';

  @override
  String get entryMarkReviewed => 'Checked';

  @override
  String get entrySkip => 'Skip';

  @override
  String get entryDiscard => 'Discard';

  @override
  String get entryReviewNotice =>
      'Please check the details found and change them with the pencil if needed. Then save or discard.';

  @override
  String get entryProcessingText =>
      'Reading takes about 20 to 60 seconds. You can close the app.';

  @override
  String get entryFailedFallback => 'The document couldn\'t be read.';

  @override
  String get entrySectionDocument => 'Document';

  @override
  String get entrySectionFacts => 'Details found';

  @override
  String get entrySectionFullText => 'Full text';

  @override
  String get entryFieldType => 'Type';

  @override
  String get entryFieldDocumentDate => 'Document date';

  @override
  String get entryFieldIssuer => 'Issued by';

  @override
  String get entryFieldImportedAt => 'Added';

  @override
  String get entryNotDetected => 'not detected';

  @override
  String entryImportDateValue(String date) {
    return '$date (date added)';
  }

  @override
  String entryImportDateNote(String time) {
    return 'The text had no date. Added at $time.';
  }

  @override
  String get entryNoFacts => 'No details found.';

  @override
  String entryRowTitle(int number) {
    return 'Row $number';
  }

  @override
  String entryOwnDate(String date) {
    return 'Date: $date';
  }

  @override
  String entryOwnDateAll(String date) {
    return 'All details from $date';
  }

  @override
  String get entryMoreFacts => 'More details';

  @override
  String entryEmptyFields(String fields) {
    return 'Still empty: $fields';
  }

  @override
  String get entryAdded => 'Added by you';

  @override
  String get entryFullTextNote =>
      'The full text can\'t be changed in the prototype.';

  @override
  String entryCorrected(String field, String recognized) {
    String _temp0 = intl.Intl.selectLogic(field, {
      'value': 'Value changed (detected: $recognized)',
      'unit': 'Unit changed (detected: $recognized)',
      'other': 'Changed (detected: $recognized)',
    });
    return '$_temp0';
  }

  @override
  String entryCorrectedNothing(String field) {
    String _temp0 = intl.Intl.selectLogic(field, {
      'value': 'Value changed (nothing detected)',
      'unit': 'Unit changed (nothing detected)',
      'other': 'Changed (nothing detected)',
    });
    return '$_temp0';
  }

  @override
  String entryCorrectedFound(String hint) {
    return '$hint · found in original';
  }

  @override
  String entryCorrectedNotFound(String hint) {
    return '$hint · not found in original';
  }

  @override
  String get correctionType => 'Change type';

  @override
  String get correctionDocumentDate => 'Change document date';

  @override
  String get correctionIssuer => 'Change issuer';

  @override
  String correctionFact(String name) {
    return 'Change $name';
  }

  @override
  String get entryFileKindPdf => 'PDF';

  @override
  String get entryFileKindText => 'Text';

  @override
  String get entryFileKindImage => 'Photo';

  @override
  String entryFileLine(String size, String kind) {
    return '$size · $kind';
  }

  @override
  String get entryFileLoadFailed => 'The original file couldn\'t be loaded.';

  @override
  String get entryOpenOriginal => 'Open original';

  @override
  String get verificationNotChecked => 'Not compared with the original';

  @override
  String get verificationNoValues => 'No values to compare';

  @override
  String verificationAllFound(int total) {
    String _temp0 = intl.Intl.pluralLogic(
      total,
      locale: localeName,
      other: 'All $total values found in the original',
      one: 'The value was found in the original',
    );
    return '$_temp0';
  }

  @override
  String verificationSomeFound(int found, int total) {
    String _temp0 = intl.Intl.pluralLogic(
      total,
      locale: localeName,
      other: '$found of $total values found in the original',
      one: '$found of $total value found in the original',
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
      other: '$count more values read the same by two AI models',
      one: '1 more value read the same by two AI models',
    );
    return '$_temp0';
  }

  @override
  String get verificationModelLabel => 'Read the same by two AI models';

  @override
  String verificationReviewedAt(String date) {
    return 'Checked by you on $date';
  }

  @override
  String get verificationNotFoundReviewed => 'Not found in original';

  @override
  String get verificationNotFoundWithDateReviewed =>
      'Value or date not found in the original';

  @override
  String get verificationReadDifferentlyLabel =>
      'Please check: not read the same by two AI models';

  @override
  String get reviewReasonMoreValues =>
      'A second AI model read more values. Please compare with the original to see if something is missing.';

  @override
  String get reviewReasonNoSecondReading =>
      'For photos and scans, please compare the values with the original yourself.';

  @override
  String get reviewReasonOlderCheck =>
      'This entry was compared using older rules. Please compare the values with the original.';

  @override
  String get reviewReasonNothingRecognized =>
      'No details were found. Please compare with the original.';

  @override
  String get reviewReasonNotChecked =>
      'Please compare the values with the original yourself.';

  @override
  String get reviewReasonGeneral =>
      'Please compare the values with the original.';

  @override
  String verificationSourceCorrected(String source, int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count values changed',
      one: '1 value changed',
    );
    return '$source · $_temp0';
  }

  @override
  String get verificationSourcePdfText => 'Compared with the PDF\'s text layer';

  @override
  String get verificationSourceOcrPdf =>
      'Compared using text recognition in the scanned PDF';

  @override
  String get verificationSourceOcrPhoto =>
      'Compared using text recognition in the photo';

  @override
  String get verificationSourceOcr => 'Compared using text recognition';

  @override
  String get verificationSourceText => 'Compared with the typed text';

  @override
  String get verificationSourceMixed =>
      'Compared with text layer and text recognition in the PDF';

  @override
  String get verificationSourceUnknown => 'Compared with the original';

  @override
  String get verificationReasonOcrUnavailable =>
      'The automatic comparison isn\'t set up on this server.';

  @override
  String get verificationReasonOcrFailed =>
      'The original couldn\'t be read for the comparison.';

  @override
  String get verificationReasonUnsupportedFileType =>
      'This file type can\'t be compared automatically.';

  @override
  String get verificationReasonTooManyPages =>
      'The PDF has more than 10 pages, so it isn\'t compared automatically.';

  @override
  String get verificationReasonImageTooLarge =>
      'The image is too large for the automatic comparison.';

  @override
  String get verificationReasonNoText =>
      'No readable text was found in the original.';

  @override
  String get verificationReasonNotRun =>
      'This entry hasn\'t been compared automatically yet.';

  @override
  String get verificationExplanationTooltip => 'What does the comparison mean?';

  @override
  String get verificationExplanationTitle => 'How Lifelog compares the values';

  @override
  String get verificationExplanationIntro =>
      'Lifelog reads the original a second time, separately from the analysis: the text layer of a PDF, text recognition for photos and scans, and typed text as it is. Then it looks for the document date, the issuer and each detail found in it.';

  @override
  String get verificationFoundLabel => 'No mark: found in original';

  @override
  String get verificationFoundText =>
      'The value is in the original just like this.';

  @override
  String get verificationNotFoundText =>
      'The value couldn\'t be found in the original. That doesn\'t mean it is wrong, for example with a blurry photo or a unit read differently. Compare it with the original and change it if needed.';

  @override
  String get verificationNotFoundWithDateText =>
      'This value has a date of its own, and one of the two couldn\'t be found in the original. Compare both with the original.';

  @override
  String get verificationReadDifferentlyText =>
      'The value was found in the original, but a second AI model read it differently or didn\'t read it. Compare it with the original and change it if needed.';

  @override
  String get verificationModelTitle => 'Grey: read the same by two AI models';

  @override
  String get verificationModelText =>
      'Text recognition didn\'t find the value in the original, but two different AI models read exactly this value. That supports the value, but it isn\'t a match in the original.';

  @override
  String get verificationAfterCorrection =>
      'After a change, Lifelog looks for the new value in the original. Type and date added are not compared.';

  @override
  String get verificationNotMedical =>
      'The comparison says nothing about whether a value is medically fine.';

  @override
  String get verificationShowInOriginal => 'Show in original';

  @override
  String verificationEngine(String engine) {
    return 'Program: $engine';
  }

  @override
  String verificationCheckedAt(String dateTime) {
    return 'Compared: $dateTime';
  }

  @override
  String verificationEngineCheckedAt(String engine, String dateTime) {
    return 'Program: $engine · Compared: $dateTime';
  }

  @override
  String correctionDetected(String type) {
    return '$type (detected)';
  }

  @override
  String get correctionPickDate => 'Choose date';

  @override
  String get correctionRemoveDate => 'Remove date';

  @override
  String correctionRestoreDate(String date) {
    return 'Restore detected date: $date';
  }

  @override
  String get correctionRestoreNoDate => 'Restore detected date: no date';

  @override
  String get correctionPickDocumentDate => 'Choose document date';

  @override
  String get correctionIssuerHelp => 'Leave empty to remove the issuer.';

  @override
  String get correctionValue => 'Value';

  @override
  String get correctionUnit => 'Unit';

  @override
  String get correctionValueHelp => 'Exactly as on the document, e.g. “<0.5”.';

  @override
  String get correctionUnitHelp => 'Leave empty if there is no unit.';

  @override
  String get correctionClearIssuer => 'Clear issuer';

  @override
  String get correctionClearValue => 'Clear value';

  @override
  String get correctionClearUnit => 'Clear unit';

  @override
  String correctionUseDetected(String value) {
    return 'Use detected value: $value';
  }

  @override
  String get correctionUseDetectedEmpty => 'Use detected value: empty';

  @override
  String reviewSeriesResult(int reviewed, int skipped) {
    String _temp0 = intl.Intl.pluralLogic(
      reviewed,
      locale: localeName,
      other: '$reviewed entries checked',
      one: '1 entry checked',
    );
    return '$_temp0, $skipped skipped.';
  }

  @override
  String get uploadCloudNotice =>
      'Documents and voice notes are sent to Google Gemini to be read, photos and scans also to Claude from Anthropic as a check (paid version of both). More about this in the privacy notice under Settings.';

  @override
  String get uploadTakePhoto => 'Take photo';

  @override
  String get uploadChoosePhotos => 'Choose photos';

  @override
  String get uploadChoosePdfs => 'Choose PDFs';

  @override
  String get uploadTypeText => 'Type text';

  @override
  String get uploadAllowed =>
      'You can add JPEG, PNG, HEIC, WebP and PDF up to 10 MB, or text up to 100,000 characters.';

  @override
  String get uploadAllowedWithDictation =>
      'You can add JPEG, PNG, HEIC, WebP and PDF up to 10 MB, or text up to 100,000 characters. Under “Type text” you can also dictate the text (up to 5 minutes).';

  @override
  String get uploadPreparingPhotos => 'Preparing photos …';

  @override
  String get uploadTextLabel => 'Document text';

  @override
  String get uploadTextHint => 'Type or paste the document\'s text';

  @override
  String get uploadTextHintDictation =>
      'Type, paste or dictate the document\'s text';

  @override
  String get uploadRecordVoiceNote => 'Record voice note';

  @override
  String get uploadSpeechUnavailable =>
      'Voice notes aren\'t available right now.';

  @override
  String get uploadCheckAgain => 'Check again';

  @override
  String get uploadImport => 'Add';

  @override
  String get uploadRemoveFile => 'Remove file';

  @override
  String get uploadAnotherPhoto => 'Another photo';

  @override
  String get uploadAddPhotos => 'Add photos';

  @override
  String get uploadAddPdfs => 'Add PDFs';

  @override
  String uploadSelection(int count) {
    return 'Upload ($count)';
  }

  @override
  String get uploadDiscardAll => 'Discard all';

  @override
  String uploadLongBatch(int count, int from, int to) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          '$count files: Reading takes about $from to $to minutes. The app has to stay open while they are sent; reading goes on on the server.',
    );
    return '$_temp0';
  }

  @override
  String uploadProgress(int sent, int total) {
    return '$sent of $total sent';
  }

  @override
  String uploadDone(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          '$count files sent. They are now being read in the background. You can follow them in the timeline.',
      one: '1 file sent. It is now being read in the background. You can follow it in the timeline.',
      zero: 'No new file sent.',
    );
    return '$_temp0';
  }

  @override
  String get uploadCheckNewEntries =>
      'Please check the new entries in the timeline.';

  @override
  String get uploadGoToTimeline => 'Go to timeline';

  @override
  String uploadDuplicates(int count) {
    return '$count already uploaded';
  }

  @override
  String uploadNotPossible(int count) {
    return '$count not possible';
  }

  @override
  String get uploadOpenExisting => 'Open existing entry';

  @override
  String get uploadProcessing =>
      'The document is being read.\nThis can take up to a minute.';

  @override
  String get uploadReadingDocument => 'Document is being read';

  @override
  String get uploadTranscriptNotice =>
      'Text recognized from your voice note. Please check it and change it if needed before you save.';

  @override
  String get uploadTranscriptNumbers =>
      'Numbers and units are marked. Please check them especially carefully.';

  @override
  String uploadNoticeNotPossible(String fileName, String reason) {
    return 'Not possible: $fileName – $reason';
  }

  @override
  String get uploadReasonFileMissing => 'file no longer there';

  @override
  String get uploadReasonTooLarge => 'larger than 10 MB';

  @override
  String get uploadReasonNotStored => 'couldn\'t be stored on the phone';

  @override
  String uploadNoticeDuplicate(String fileName) {
    return '$fileName: already uploaded';
  }

  @override
  String uploadNoticeDuplicateProcessing(String fileName) {
    return '$fileName: already uploaded, still being processed';
  }

  @override
  String uploadNoticeDuplicateFailed(String fileName) {
    return '$fileName: already uploaded, failed – try again in the timeline';
  }

  @override
  String uploadNoticeListLost(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          'The list of waiting files was damaged. $count files weren\'t sent. Please choose them again.',
      one: 'The list of waiting files was damaged. 1 file wasn\'t sent. Please choose it again.',
    );
    return '$_temp0';
  }

  @override
  String get voiceRecordingLimit => 'Recording · at most 5 minutes';

  @override
  String get voiceStarting => 'Starting recording …';

  @override
  String get voiceStop => 'Stop';

  @override
  String get voiceDiscard => 'Discard';

  @override
  String get voiceTranscribing =>
      'Your voice note is being turned into text.\nThis can take up to two minutes.';

  @override
  String get voiceRecording => 'Recording';

  @override
  String get questionLabel => 'Your question';

  @override
  String get questionHint => 'e.g. What was my hemoglobin level in October?';

  @override
  String get questionSend => 'Send question';

  @override
  String get questionIntro =>
      'The answer is based only on the documents you uploaded and names the passages it comes from.';

  @override
  String questionAsked(String question) {
    return '“$question”';
  }

  @override
  String get questionSearching => 'Searching your documents …';

  @override
  String get questionNotFound =>
      'I can\'t find anything about that in your documents.';

  @override
  String get questionSources => 'Sources';

  @override
  String questionShowSource(int number) {
    return 'Show source $number';
  }

  @override
  String get questionNoDate => 'no date';

  @override
  String get questionIssuerUnknown => 'Issuer unknown';

  @override
  String questionSourceLabel(
    int number,
    String type,
    String date,
    String issuer,
  ) {
    return 'Source $number: $type, $date, $issuer';
  }

  @override
  String get questionOpenEntry => 'Open entry';

  @override
  String questionShowPassageOf(int number) {
    return 'Show passage of source $number';
  }

  @override
  String questionHidePassageOf(int number) {
    return 'Hide passage of source $number';
  }

  @override
  String get questionShowPassage => 'Show passage';

  @override
  String get questionHidePassage => 'Hide passage';

  @override
  String get questionLoadingText => 'Loading text';

  @override
  String questionExcerpt(String excerpt) {
    return '“$excerpt”';
  }

  @override
  String get questionEntryGone => 'This entry no longer exists.';

  @override
  String get questionTextUnavailable =>
      'The full text can\'t be loaded right now.';

  @override
  String get originalImageUnavailable =>
      'This image can\'t be shown on this device.';

  @override
  String originalTypeUnavailable(String mimeType) {
    return 'This file type ($mimeType) can\'t be shown.';
  }

  @override
  String get originalTextEmpty => 'The text file is empty.';

  @override
  String get originalOpenWhole => 'Open full original';

  @override
  String originalLocationLabel(String value) {
    return 'Place in original: $value';
  }

  @override
  String originalMatch(int index, int count) {
    return 'Match $index of $count';
  }

  @override
  String originalPage(int page) {
    return 'Page $page';
  }

  @override
  String get originalPreviousMatch => 'Previous match';

  @override
  String get originalNextMatch => 'Next match';

  @override
  String get originalLocationUnavailable => 'This place can\'t be shown.';

  @override
  String get originalPdfUnavailable =>
      'This PDF can\'t be shown. The file may be damaged or protected.';

  @override
  String originalPdfPageOf(int page, int count) {
    return 'Page $page of $count';
  }
}

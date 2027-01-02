import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart' as intl;

import 'app_localizations_de.dart';
import 'app_localizations_en.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of AppLocalizations
/// returned by `AppLocalizations.of(context)`.
///
/// Applications need to include `AppLocalizations.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'l10n/app_localizations.dart';
///
/// return MaterialApp(
///   localizationsDelegates: AppLocalizations.localizationsDelegates,
///   supportedLocales: AppLocalizations.supportedLocales,
///   home: MyApplicationHome(),
/// );
/// ```
///
/// ## Update pubspec.yaml
///
/// Please make sure to update your pubspec.yaml to include the following
/// packages:
///
/// ```yaml
/// dependencies:
///   # Internationalization support.
///   flutter_localizations:
///     sdk: flutter
///   intl: any # Use the pinned version from flutter_localizations
///
///   # Rest of dependencies
/// ```
///
/// ## iOS Applications
///
/// iOS applications define key application metadata, including supported
/// locales, in an Info.plist file that is built into the application bundle.
/// To configure the locales supported by your app, you’ll need to edit this
/// file.
///
/// First, open your project’s ios/Runner.xcworkspace Xcode workspace file.
/// Then, in the Project Navigator, open the Info.plist file under the Runner
/// project’s Runner folder.
///
/// Next, select the Information Property List item, select Add Item from the
/// Editor menu, then select Localizations from the pop-up menu.
///
/// Select and expand the newly-created Localizations item then, for each
/// locale your application supports, add a new item and select the locale
/// you wish to add from the pop-up menu in the Value field. This list should
/// be consistent with the languages listed in the AppLocalizations.supportedLocales
/// property.
abstract class AppLocalizations {
  AppLocalizations(String locale)
    : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static AppLocalizations of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations)!;
  }

  static const LocalizationsDelegate<AppLocalizations> delegate =
      _AppLocalizationsDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegate, GlobalCupertinoLocalizations.delegate,
  /// and GlobalWidgetsLocalizations.delegate.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates =
      <LocalizationsDelegate<dynamic>>[
        delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
      ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[
    Locale('de'),
    Locale('en'),
  ];

  /// Name of this language in this language itself (not translated into the app language), e.g. 'Deutsch' in app_de.arb. Shown in the language list under Settings > Language and in 'Same as phone (...)'. At most about 20 characters.
  ///
  /// In en, this message translates to:
  /// **'English'**
  String get languageNativeName;

  /// Settings screen: title of the language setting, below 'Icon size'. List tile title, at most about 20 characters.
  ///
  /// In en, this message translates to:
  /// **'Language'**
  String get settingsLanguageTitle;

  /// Settings screen: subtitle below 'Language'. Says that the choice changes the texts of the app, but never the content of the user's documents. One or two lines, at most about 80 characters.
  ///
  /// In en, this message translates to:
  /// **'For all texts in the app. Your documents are never translated.'**
  String get settingsLanguageSubtitle;

  /// Settings > Language: first option, the app follows the phone's language (the default). At most about 30 characters plus the language name.
  ///
  /// In en, this message translates to:
  /// **'Same as phone ({language})'**
  String settingsLanguageSystem(String language);

  /// Settings > Language: an option for a language whose texts have not been reviewed by a native speaker yet. At most about 10 characters plus the language name.
  ///
  /// In en, this message translates to:
  /// **'{language} (draft)'**
  String settingsLanguageDraft(String language);

  /// A file size below 1 KB, e.g. under a chosen file on the upload screen or under the original file of an entry ('512 bytes · PDF'). Larger sizes use the fixed units KB and MB. At most about 12 characters.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 byte} other{{count} bytes}}'**
  String commonFileSizeBytes(int count);

  /// Name of the health module: tile on the 'Home' screen (module overview), title of the module. At most about 20 characters.
  ///
  /// In en, this message translates to:
  /// **'Health'**
  String get moduleHealth;

  /// Short text below 'Health' on its tile on the 'Home' screen (module overview): what kind of documents belong there. At most about 40 characters.
  ///
  /// In en, this message translates to:
  /// **'Reports, letters, lab results'**
  String get moduleHealthDescription;

  /// Name of the nutrition module (not available yet): tile on the 'Home' screen (module overview). At most about 20 characters.
  ///
  /// In en, this message translates to:
  /// **'Nutrition'**
  String get moduleNutrition;

  /// Short text below 'Nutrition' on its tile on the 'Home' screen (module overview). At most about 40 characters.
  ///
  /// In en, this message translates to:
  /// **'Meals and nutrients'**
  String get moduleNutritionDescription;

  /// Name of the recipes module (cooking recipes, not available yet): tile on the 'Home' screen (module overview). Not a medical prescription. At most about 20 characters.
  ///
  /// In en, this message translates to:
  /// **'Recipes'**
  String get moduleRecipes;

  /// Short text below 'Recipes' on its tile on the 'Home' screen (module overview). At most about 40 characters.
  ///
  /// In en, this message translates to:
  /// **'Collect cooking recipes'**
  String get moduleRecipesDescription;

  /// Name of the sport module (not available yet): tile on the 'Home' screen (module overview). At most about 20 characters.
  ///
  /// In en, this message translates to:
  /// **'Sport'**
  String get moduleSport;

  /// Short text below 'Sport' on its tile on the 'Home' screen (module overview). At most about 40 characters.
  ///
  /// In en, this message translates to:
  /// **'Training and competitions'**
  String get moduleSportDescription;

  /// Document type doctor_letter of the health module: title of an entry in the timeline and the entry view, choice when correcting the type. At most about 20 characters.
  ///
  /// In en, this message translates to:
  /// **'Doctor\'s letter'**
  String get typeDoctorLetter;

  /// Document type lab_report of the health module (lab results): title of an entry in the timeline and the entry view, choice when correcting the type. At most about 20 characters.
  ///
  /// In en, this message translates to:
  /// **'Lab report'**
  String get typeLabReport;

  /// Document type prescription of the health module (a medical prescription): title of an entry in the timeline and the entry view, choice when correcting the type. At most about 20 characters.
  ///
  /// In en, this message translates to:
  /// **'Prescription'**
  String get typePrescription;

  /// Document type other of the health module (any other document): title of an entry in the timeline and the entry view, choice when correcting the type. At most about 20 characters.
  ///
  /// In en, this message translates to:
  /// **'Other'**
  String get typeOther;

  /// Title of an entry that is not read yet and has no file name (e.g. in the timeline). At most about 20 characters.
  ///
  /// In en, this message translates to:
  /// **'Document'**
  String get entryTitleFallback;

  /// Choice under 'Icon size' in the settings: the status icons in the timeline at their normal size. At most about 15 characters.
  ///
  /// In en, this message translates to:
  /// **'Normal'**
  String get settingsIconSizeNormal;

  /// Choice under 'Icon size' in the settings: larger status icons. At most about 15 characters.
  ///
  /// In en, this message translates to:
  /// **'Large'**
  String get settingsIconSizeLarge;

  /// Choice under 'Icon size' in the settings: the largest status icons. At most about 15 characters.
  ///
  /// In en, this message translates to:
  /// **'Extra large'**
  String get settingsIconSizeExtraLarge;

  /// Status of an entry that is still being read: next to its icon in the timeline and the entry view, screen reader text of the icon, example in the settings. At most about 20 characters.
  ///
  /// In en, this message translates to:
  /// **'Processing'**
  String get statusEntryProcessing;

  /// Status of an entry that could not be read: screen reader text of its icon in the timeline, example in the settings. At most about 20 characters.
  ///
  /// In en, this message translates to:
  /// **'Failed'**
  String get statusEntryFailed;

  /// Status of an entry whose recognized details the user should still check: screen reader text of its icon in the timeline, example in the settings. At most about 20 characters.
  ///
  /// In en, this message translates to:
  /// **'Please check'**
  String get statusEntryReview;

  /// Status of an entry that is read and checked: screen reader text of its icon in the timeline, example in the settings. At most about 20 characters.
  ///
  /// In en, this message translates to:
  /// **'OK'**
  String get statusEntryOk;

  /// Status of a routine that starts on a later day, on the routine detail screen. Lower case, as it follows other text. At most about 15 characters.
  ///
  /// In en, this message translates to:
  /// **'planned'**
  String get statusRoutineUpcoming;

  /// Status of a running routine, on the routine detail screen. Lower case. At most about 15 characters.
  ///
  /// In en, this message translates to:
  /// **'active'**
  String get statusRoutineActive;

  /// Status of a paused routine, on the routine detail screen. Lower case. At most about 15 characters.
  ///
  /// In en, this message translates to:
  /// **'paused'**
  String get statusRoutinePaused;

  /// Status of a routine that is paused up to and including a day, instead of statusRoutinePaused (chip on the routine detail screen). Lower case. At most about 30 characters.
  ///
  /// In en, this message translates to:
  /// **'paused until {date}'**
  String statusRoutinePausedUntil(String date);

  /// Status of a routine whose end date has passed, on the routine detail screen. Lower case. At most about 15 characters.
  ///
  /// In en, this message translates to:
  /// **'ended'**
  String get statusRoutineEnded;

  /// Status of a scheduled time of a routine that is not recorded yet: in the list of scheduled times on the routine detail screen and in the occurrence sheet. Lower case. At most about 15 characters.
  ///
  /// In en, this message translates to:
  /// **'to do'**
  String get statusOccurrenceOpen;

  /// Status of a scheduled time of a routine that is recorded as done (routine detail screen, occurrence sheet). Lower case. At most about 15 characters.
  ///
  /// In en, this message translates to:
  /// **'done'**
  String get statusOccurrenceDone;

  /// Status of a scheduled time of a routine that is recorded as skipped (routine detail screen, occurrence sheet). Lower case. At most about 15 characters.
  ///
  /// In en, this message translates to:
  /// **'skipped'**
  String get statusOccurrenceSkipped;

  /// Status of a scheduled time that falls into a pause of the routine (routine detail screen, occurrence sheet). Lower case. At most about 15 characters.
  ///
  /// In en, this message translates to:
  /// **'paused'**
  String get statusOccurrencePaused;

  /// Line in the verification view and the entry view: a recognized detail could not be found in the text of the original file. At most about 45 characters.
  ///
  /// In en, this message translates to:
  /// **'Please check: not found in original'**
  String get statusNotFoundInOriginal;

  /// Like statusNotFoundInOriginal, for a detail with a date of its own: the value and the date are searched together, so either of them may be what was not found.
  ///
  /// In en, this message translates to:
  /// **'Please check: value or date not found in the original'**
  String get statusNotFoundWithDate;

  /// Interval of an hourly routine in the routine form, e.g. 'every 2 hours'. Lower case. At most about 20 characters.
  ///
  /// In en, this message translates to:
  /// **'{interval, plural, =1{every hour} other{every {interval} hours}}'**
  String routineIntervalHourly(int interval);

  /// Interval of a daily routine in the routine form, e.g. 'every 3 days'. Lower case. At most about 20 characters.
  ///
  /// In en, this message translates to:
  /// **'{interval, plural, =1{every day} other{every {interval} days}}'**
  String routineIntervalDaily(int interval);

  /// Interval of a weekly routine in the routine form, e.g. 'every 2 weeks'. Lower case. At most about 20 characters.
  ///
  /// In en, this message translates to:
  /// **'{interval, plural, =1{every week} other{every {interval} weeks}}'**
  String routineIntervalWeekly(int interval);

  /// A list of exactly two parts in a sentence, e.g. the times or days of a routine: '08:00 and 20:00'. CLDR list pattern 'two'.
  ///
  /// In en, this message translates to:
  /// **'{first} and {second}'**
  String listTwo(String first, String second);

  /// The beginning of a list of three or more parts: joins the first part with the rest, e.g. 'Mon, ' in 'Mon, Wed, and Sun'. CLDR list pattern 'start'.
  ///
  /// In en, this message translates to:
  /// **'{first}, {second}'**
  String listStart(String first, String second);

  /// The middle of a list of four or more parts: joins one part with the rest after it. CLDR list pattern 'middle'.
  ///
  /// In en, this message translates to:
  /// **'{first}, {second}'**
  String listMiddle(String first, String second);

  /// The end of a list of three or more parts: joins the last two, e.g. 'Wed, and Sun' in 'Mon, Wed, and Sun'. CLDR list pattern 'end'.
  ///
  /// In en, this message translates to:
  /// **'{first}, and {second}'**
  String listEnd(String first, String second);

  /// An amount with its unit, e.g. '250 ml' or '2 tablets'. Used on every screen of the routines and in the reminders. Keep both placeholders; change only their order or what stands between them.
  ///
  /// In en, this message translates to:
  /// **'{amount} {unit}'**
  String amountWithUnit(String amount, String unit);

  /// The plan of an hourly routine in one line (routines list, routine detail, preview in the form). Starts in lower case; the app capitalizes the first letter.
  ///
  /// In en, this message translates to:
  /// **'{interval, plural, =1{hourly from {start} to {end}} other{every {interval} hours from {start} to {end}}}'**
  String routineScheduleHourly(int interval, String start, String end);

  /// The plan of a daily routine in one line (routines list, routine detail, preview in the form). Starts in lower case; the app capitalizes the first letter.
  ///
  /// In en, this message translates to:
  /// **'{interval, plural, =1{daily at {times}} other{every {interval} days at {times}}}'**
  String routineScheduleDaily(int interval, String times);

  /// The plan of a weekly routine in one line (routines list, routine detail, preview in the form). Starts in lower case; the app capitalizes the first letter.
  ///
  /// In en, this message translates to:
  /// **'{interval, plural, =1{weekly on {days} at {times}} other{every {interval} weeks on {days} at {times}}}'**
  String routineScheduleWeekly(int interval, String days, String times);

  /// Preview in the routine form: the plan of a routine that starts on another day than today and has no end.
  ///
  /// In en, this message translates to:
  /// **'{plan}, from {date}'**
  String routinePlanFrom(String plan, String date);

  /// Preview in the routine form: the plan of a routine that starts today and has an end.
  ///
  /// In en, this message translates to:
  /// **'{plan}, until {date}'**
  String routinePlanUntil(String plan, String date);

  /// Preview in the routine form: the plan of a routine that starts on another day than today and has an end.
  ///
  /// In en, this message translates to:
  /// **'{plan}, from {start} until {end}'**
  String routinePlanFromUntil(String plan, String start, String end);

  /// Progress of a routine without an amount today (routines list, routine detail). One line, at most about 25 characters.
  ///
  /// In en, this message translates to:
  /// **'Today: {done} of {total}'**
  String routineProgressToday(int done, int total);

  /// Progress of a routine with an amount today (routines list, routine detail), e.g. 'Today: 1,250 of 3,250 ml'.
  ///
  /// In en, this message translates to:
  /// **'Today: {done} of {target}'**
  String routineProgressTodayAmount(String done, String target);

  /// Progress of a routine without an amount in this week (routine detail). One line, at most about 30 characters.
  ///
  /// In en, this message translates to:
  /// **'This week: {done} of {total}'**
  String routineProgressWeek(int done, int total);

  /// Progress of a routine with an amount in this week (routine detail), e.g. 'This week: 6 of 7 tablets'.
  ///
  /// In en, this message translates to:
  /// **'This week: {done} of {target}'**
  String routineProgressWeekAmount(String done, String target);

  /// Routine detail: which day of its period a routine with an end date has reached. One line, at most about 25 characters.
  ///
  /// In en, this message translates to:
  /// **'Day {day} of {days}'**
  String routineProgressDay(int day, int days);

  /// A short date with its weekday and without the year, e.g. 'Fri, Nov 27' for a scheduled time within the next days. Every language sets its own pattern as 'format' in its own file (see app_de.arb); without one it gets the English pattern. 'ccc' or 'EEE' is the short weekday, 'MMM d' or 'dd.MM.' the day.
  ///
  /// In en, this message translates to:
  /// **'{date}'**
  String routineWeekdayDate(DateTime date);

  /// When a scheduled time is: tomorrow. Stands alone or after a colon ('Next: tomorrow, 08:00'). Lower case.
  ///
  /// In en, this message translates to:
  /// **'tomorrow, {time}'**
  String routineWhenTomorrow(String time);

  /// When a scheduled time is: on a day after tomorrow. Stands alone or after a colon ('Next: Fri, Nov 27, 08:00').
  ///
  /// In en, this message translates to:
  /// **'{date}, {time}'**
  String routineWhenDate(String date, String time);

  /// Large button at the bottom of the routines list, and title of the form it opens. App bar, at most about 20 characters.
  ///
  /// In en, this message translates to:
  /// **'New routine'**
  String get routineNew;

  /// Button on a routine's card and on its reminder: the routine is done. Very short; it stands next to routineNo and routineOtherAmount.
  ///
  /// In en, this message translates to:
  /// **'Yes'**
  String get routineYes;

  /// Button on a routine's card and on its reminder: the routine is skipped this time. Very short.
  ///
  /// In en, this message translates to:
  /// **'No'**
  String get routineNo;

  /// Button on a routine's card and on its reminder: done, but with another amount than planned. Also the label of the field for that amount. Very short, at most about 15 characters.
  ///
  /// In en, this message translates to:
  /// **'Other amount'**
  String get routineOtherAmount;

  /// Message at the bottom after a routine was marked as done, with the button commonUndo.
  ///
  /// In en, this message translates to:
  /// **'“{name}” done.'**
  String routineMessageDone(String name);

  /// Message at the bottom after a routine was marked as skipped, with the button commonUndo.
  ///
  /// In en, this message translates to:
  /// **'“{name}” skipped.'**
  String routineMessageSkipped(String name);

  /// Message at the bottom after a new routine was saved.
  ///
  /// In en, this message translates to:
  /// **'“{name}” created.'**
  String routineMessageCreated(String name);

  /// Message at the bottom after a routine was deleted.
  ///
  /// In en, this message translates to:
  /// **'“{name}” deleted.'**
  String routineMessageDeleted(String name);

  /// Message at the bottom after a routine was paused.
  ///
  /// In en, this message translates to:
  /// **'“{name}” paused.'**
  String routineMessagePaused(String name);

  /// Message at the bottom after the pause of a routine was ended. The routine may not have started yet, so never say that it is running.
  ///
  /// In en, this message translates to:
  /// **'“{name}” is no longer paused.'**
  String routineMessageResumed(String name);

  /// Message at the bottom after a routine was changed.
  ///
  /// In en, this message translates to:
  /// **'Changes saved.'**
  String get routineMessageSaved;

  /// Message at the bottom after an extra amount was recorded (routineAddExtra).
  ///
  /// In en, this message translates to:
  /// **'{amount} added.'**
  String routineMessageExtra(String amount);

  /// How many scheduled times are done (routines list, routine detail), below the amount reached. One line, at most about 35 characters.
  ///
  /// In en, this message translates to:
  /// **'{done} of {due} done'**
  String routineProgressCount(int done, int due);

  /// Routine detail: like routineProgressCount, if some scheduled times of the period were skipped.
  ///
  /// In en, this message translates to:
  /// **'{done} of {due} done, {skipped} skipped'**
  String routineProgressCountSkipped(int done, int due, int skipped);

  /// Label of the field for the amount of a routine. At most about 15 characters.
  ///
  /// In en, this message translates to:
  /// **'Amount'**
  String get routineAmount;

  /// Line with the amount planned for each time of a routine (routine detail, occurrence sheet).
  ///
  /// In en, this message translates to:
  /// **'Amount: {amount}'**
  String routineAmountLine(String amount);

  /// Line with the first day of a routine (routine detail), and the button that changes it (routine form).
  ///
  /// In en, this message translates to:
  /// **'Start: {date}'**
  String routineStartLine(String date);

  /// Line with the last day of a routine (routine detail), and the button that changes it (routine form).
  ///
  /// In en, this message translates to:
  /// **'End: {date}'**
  String routineEndLine(String date);

  /// Line instead of routineEndLine for a routine without a last day.
  ///
  /// In en, this message translates to:
  /// **'End: none'**
  String get routineEndNone;

  /// Error below a field for an amount that is not a number. Write the second example with the decimal separator of the language.
  ///
  /// In en, this message translates to:
  /// **'Please enter an amount, e.g. 250 or 0.5.'**
  String get amountInvalid;

  /// Help text below a field for an amount while a number with '.' or ',' is typed: how the app reads it, e.g. '= 1500 ml' after typing '1,500'. Short, the field is narrow.
  ///
  /// In en, this message translates to:
  /// **'= {amount}'**
  String amountReading(String amount);

  /// Title of the routine detail screen until the name of the routine is loaded. App bar, at most about 20 characters.
  ///
  /// In en, this message translates to:
  /// **'Routine'**
  String get routineDetailTitle;

  /// Heading on the routine detail screen above how much is done today, this week and in the whole period.
  ///
  /// In en, this message translates to:
  /// **'Progress'**
  String get routineProgressTitle;

  /// Heading on the routine detail screen above the scheduled times of today.
  ///
  /// In en, this message translates to:
  /// **'Due today'**
  String get routineDueToday;

  /// Text below routineDueToday if there are none.
  ///
  /// In en, this message translates to:
  /// **'Nothing is due today.'**
  String get routineDueTodayNone;

  /// Heading on the routine detail screen above the next scheduled times after today.
  ///
  /// In en, this message translates to:
  /// **'Coming up'**
  String get routineComingUp;

  /// Text below routineComingUp if there are none. Also in the routines list, below the name of a routine that is active but not due soon.
  ///
  /// In en, this message translates to:
  /// **'Nothing else is due up to {date}.'**
  String routineComingUpNone(String date);

  /// Status of a scheduled time that has passed and is neither done nor skipped (routine detail). Lower case, like statusOccurrenceOpen. At most about 15 characters.
  ///
  /// In en, this message translates to:
  /// **'still to do'**
  String get routineStillToDo;

  /// Button next to a scheduled time of today: opens the choice between done and skipped. Also the button that saves an extra amount. At most about 15 characters.
  ///
  /// In en, this message translates to:
  /// **'Record'**
  String get routineRecord;

  /// Button next to a scheduled time that is done or skipped: makes it open again. Also the button of the dialog routineTakeBackTitle. At most about 15 characters.
  ///
  /// In en, this message translates to:
  /// **'Undo'**
  String get routineTakeBack;

  /// Title of the dialog after routineTakeBack. Its buttons are commonCancel and routineTakeBack.
  ///
  /// In en, this message translates to:
  /// **'Undo this?'**
  String get routineTakeBackTitle;

  /// Text of the dialog routineTakeBackTitle: what happens to the scheduled time.
  ///
  /// In en, this message translates to:
  /// **'Then {time} will be to do again.'**
  String routineTakeBackText(String time);

  /// Button on the routine detail screen, and title of the dialog it opens: records an amount outside the plan, e.g. an extra glass of water. At most about 25 characters.
  ///
  /// In en, this message translates to:
  /// **'Add extra'**
  String get routineAddExtra;

  /// Help text below the amount field in the dialog routineAddExtra.
  ///
  /// In en, this message translates to:
  /// **'Counts towards the amount, not as a scheduled time.'**
  String get routineExtraHelper;

  /// Heading on the routine detail screen above what was done or skipped in the last 30 days.
  ///
  /// In en, this message translates to:
  /// **'History'**
  String get routineHistory;

  /// Text below routineHistory if there is nothing.
  ///
  /// In en, this message translates to:
  /// **'No history in the last 30 days.'**
  String get routineHistoryNone;

  /// A line of the history: when, and done or skipped.
  ///
  /// In en, this message translates to:
  /// **'{when} · {status}'**
  String routineHistoryLine(String when, String status);

  /// A line of the history of a routine with an amount: when, done or skipped, and how much.
  ///
  /// In en, this message translates to:
  /// **'{when} · {status} ({amount})'**
  String routineHistoryLineAmount(String when, String status, String amount);

  /// Tooltip and screen reader text of the bin next to a line of the history.
  ///
  /// In en, this message translates to:
  /// **'Delete history entry'**
  String get routineHistoryDelete;

  /// Title of the dialog after routineHistoryDelete. Its buttons are commonCancel and commonDelete.
  ///
  /// In en, this message translates to:
  /// **'Delete history entry?'**
  String get routineHistoryDeleteTitle;

  /// Text of the dialog routineHistoryDeleteTitle for an extra amount, which belongs to no scheduled time.
  ///
  /// In en, this message translates to:
  /// **'The history entry will be deleted.'**
  String get routineHistoryDeleteText;

  /// Text of the dialog routineHistoryDeleteTitle for a scheduled time that was done or skipped.
  ///
  /// In en, this message translates to:
  /// **'The history entry will be deleted, and its scheduled time will be to do again.'**
  String get routineHistoryDeleteReopens;

  /// Below a line of the history: it was recorded in the app. Lower case.
  ///
  /// In en, this message translates to:
  /// **'in the app'**
  String get routineSourceApp;

  /// Below a line of the history: an extra amount, recorded in the app (routineAddExtra). Lower case.
  ///
  /// In en, this message translates to:
  /// **'extra, in the app'**
  String get routineSourceExtra;

  /// Below a line of the history: it was recorded with a button on the reminder. Lower case.
  ///
  /// In en, this message translates to:
  /// **'from the reminder'**
  String get routineSourceReminder;

  /// Below a line of the history: it was taken over from a document of the user. Lower case.
  ///
  /// In en, this message translates to:
  /// **'from a document'**
  String get routineSourceDocument;

  /// Heading on the routine detail screen above the buttons for pausing, editing and deleting.
  ///
  /// In en, this message translates to:
  /// **'Actions'**
  String get routineActions;

  /// Button on the routine detail screen. A verb. At most about 20 characters.
  ///
  /// In en, this message translates to:
  /// **'Pause'**
  String get routinePause;

  /// Button on the detail screen of a paused routine. At most about 20 characters.
  ///
  /// In en, this message translates to:
  /// **'Resume'**
  String get routineResume;

  /// Title of the dialog after routinePause, with the three choices routinePauseOpen, routinePauseWeek and routinePauseDate.
  ///
  /// In en, this message translates to:
  /// **'Pause routine'**
  String get routinePauseTitle;

  /// Choice in the dialog routinePauseTitle: no end; the user resumes the routine with routineResume.
  ///
  /// In en, this message translates to:
  /// **'Until I resume'**
  String get routinePauseOpen;

  /// Choice in the dialog routinePauseTitle.
  ///
  /// In en, this message translates to:
  /// **'For one week'**
  String get routinePauseWeek;

  /// Choice in the dialog routinePauseTitle: opens a calendar.
  ///
  /// In en, this message translates to:
  /// **'Until a date …'**
  String get routinePauseDate;

  /// Title of the calendar after routinePauseDate. At most about 25 characters.
  ///
  /// In en, this message translates to:
  /// **'Pause until'**
  String get routinePauseDateHelp;

  /// Title of the dialog that asks before deleting a routine. Its buttons are commonCancel and commonDelete.
  ///
  /// In en, this message translates to:
  /// **'Delete routine?'**
  String get routineDeleteTitle;

  /// Text of the dialog routineDeleteTitle.
  ///
  /// In en, this message translates to:
  /// **'“{name}” and its whole history will be deleted. This can\'t be undone.'**
  String routineDeleteText(String name);

  /// Title of the form that changes a routine; the form for a new one is called routineNew. App bar, at most about 20 characters.
  ///
  /// In en, this message translates to:
  /// **'Edit routine'**
  String get routineFormEditTitle;

  /// Label of the field for the name of a routine in the routine form.
  ///
  /// In en, this message translates to:
  /// **'Name'**
  String get routineFormName;

  /// Example in the empty field routineFormName.
  ///
  /// In en, this message translates to:
  /// **'e.g. Vitamin D'**
  String get routineFormNameHint;

  /// Switch in the routine form: the routine has an amount for each time. At most about 25 characters.
  ///
  /// In en, this message translates to:
  /// **'With amount'**
  String get routineFormWithAmount;

  /// Explanation below the switch routineFormWithAmount: what an amount can be.
  ///
  /// In en, this message translates to:
  /// **'e.g. 2 tablets or 250 ml each time'**
  String get routineFormWithAmountHint;

  /// Label of the field for the unit of the amount in the routine form. At most about 15 characters.
  ///
  /// In en, this message translates to:
  /// **'Unit'**
  String get routineUnit;

  /// Example in the empty field routineUnit. The field is narrow, at most about 15 characters.
  ///
  /// In en, this message translates to:
  /// **'e.g. tablets'**
  String get routineUnitHint;

  /// Suggestion for the unit in the routine form. A tap puts it into the field routineUnit; from then on it is the text of the user and is never translated. Plural. At most about 10 characters.
  ///
  /// In en, this message translates to:
  /// **'pieces'**
  String get routineUnitPieces;

  /// Like routineUnitPieces: milliliters, abbreviated.
  ///
  /// In en, this message translates to:
  /// **'ml'**
  String get routineUnitMl;

  /// Like routineUnitPieces: grams, abbreviated.
  ///
  /// In en, this message translates to:
  /// **'g'**
  String get routineUnitG;

  /// Like routineUnitPieces: milligrams, abbreviated.
  ///
  /// In en, this message translates to:
  /// **'mg'**
  String get routineUnitMg;

  /// Like routineUnitPieces: drops of a medicine.
  ///
  /// In en, this message translates to:
  /// **'drops'**
  String get routineUnitDrops;

  /// Heading in the routine form above how often the routine takes place.
  ///
  /// In en, this message translates to:
  /// **'Schedule'**
  String get routineSchedule;

  /// One of three choices side by side in the routine form: several times a day, every few hours. Lower case. At most about 12 characters, longer ones are drawn smaller.
  ///
  /// In en, this message translates to:
  /// **'hourly'**
  String get routineFrequencyHourly;

  /// Like routineFrequencyHourly: every day, or every few days.
  ///
  /// In en, this message translates to:
  /// **'daily'**
  String get routineFrequencyDaily;

  /// Like routineFrequencyHourly: on certain days of the week.
  ///
  /// In en, this message translates to:
  /// **'weekly'**
  String get routineFrequencyWeekly;

  /// Tooltip and screen reader text of the minus button next to the interval, e.g. from 'every 3 days' to 'every 2 days'.
  ///
  /// In en, this message translates to:
  /// **'Shorter interval'**
  String get routineIntervalLess;

  /// Tooltip and screen reader text of the plus button next to the interval, e.g. from 'every 2 days' to 'every 3 days'.
  ///
  /// In en, this message translates to:
  /// **'Longer interval'**
  String get routineIntervalMore;

  /// Heading in the routine form above routineWindowFrom and routineWindowTo: between which times of the day an hourly routine takes place.
  ///
  /// In en, this message translates to:
  /// **'Time window'**
  String get routineWindow;

  /// Button with the first time of the time window (routineWindow). At most about 10 characters.
  ///
  /// In en, this message translates to:
  /// **'from {time}'**
  String routineWindowFrom(String time);

  /// Button with the last time of the time window (routineWindow). At most about 10 characters.
  ///
  /// In en, this message translates to:
  /// **'to {time}'**
  String routineWindowTo(String time);

  /// Heading in the routine form above the days of the week of a weekly routine.
  ///
  /// In en, this message translates to:
  /// **'Days'**
  String get routineDays;

  /// Heading in the routine form above the times of the day.
  ///
  /// In en, this message translates to:
  /// **'Times'**
  String get routineTimes;

  /// Tooltip and screen reader text of the cross that removes a time from the routine form.
  ///
  /// In en, this message translates to:
  /// **'Remove {time}'**
  String routineTimeRemove(String time);

  /// Button in the routine form that adds a time of the day. At most about 20 characters.
  ///
  /// In en, this message translates to:
  /// **'Add time'**
  String get routineTimeAdd;

  /// Heading in the routine form above the first and the last day of the routine (routineStartLine, routineEndLine).
  ///
  /// In en, this message translates to:
  /// **'Period'**
  String get routinePeriod;

  /// Button next to the last day in the routine form: removes it, so that the routine goes on until it is deleted. At most about 15 characters.
  ///
  /// In en, this message translates to:
  /// **'No end'**
  String get routineNoEnd;

  /// Message at the bottom after a tap on a reminder whose routine was deleted.
  ///
  /// In en, this message translates to:
  /// **'This routine no longer exists.'**
  String get routinesGone;

  /// Message at the bottom after a tap on a reminder whose time is no longer part of the routine's plan.
  ///
  /// In en, this message translates to:
  /// **'This scheduled time no longer exists.'**
  String get routinesOccurrenceGone;

  /// Title of the dialog after the first routine, before the phone asks for the permission to show notifications.
  ///
  /// In en, this message translates to:
  /// **'Reminders'**
  String get routinesPermissionTitle;

  /// Text of the dialog routinesPermissionTitle. Its buttons are commonLater and commonContinue.
  ///
  /// In en, this message translates to:
  /// **'Lifelog needs your permission to show notifications, so it can remind you of your routines.'**
  String get routinesPermissionText;

  /// Card at the top of the routines list when the app may not show notifications. Below it stands the button routinesTurnOn.
  ///
  /// In en, this message translates to:
  /// **'Reminders are off. You can still record your routines.'**
  String get routinesRemindersOff;

  /// Button below routinesRemindersOff: asks for the permission to show notifications. At most about 20 characters.
  ///
  /// In en, this message translates to:
  /// **'Turn on'**
  String get routinesTurnOn;

  /// Message at the bottom when the phone no longer asks for the permission and the app opens the phone's settings instead. Use the words of the phone's own settings in this language.
  ///
  /// In en, this message translates to:
  /// **'Please allow notifications under Settings › Apps › Lifelog › Notifications.'**
  String get routinesAllowHint;

  /// Heading in the routines list above the routines that are due today.
  ///
  /// In en, this message translates to:
  /// **'Today'**
  String get routinesToday;

  /// Heading in the routines list above the routines that are not due today.
  ///
  /// In en, this message translates to:
  /// **'Other routines'**
  String get routinesOther;

  /// Title on the routines tab when there are no routines.
  ///
  /// In en, this message translates to:
  /// **'No routines yet'**
  String get routinesEmptyTitle;

  /// Explanation below routinesEmptyTitle. The words in quotation marks are the button routineNew.
  ///
  /// In en, this message translates to:
  /// **'A routine reminds you of something you want to do regularly, for example taking vitamin D every morning. Tap “New routine” below.'**
  String get routinesEmptyText;

  /// Card of a routine whose scheduled times of today are all done or skipped. One line, at most about 25 characters.
  ///
  /// In en, this message translates to:
  /// **'Done for today'**
  String get routinesDoneToday;

  /// Card of a routine: a scheduled time of today has passed and is neither done nor skipped. Red.
  ///
  /// In en, this message translates to:
  /// **'Due at {time} – still to do'**
  String routinesOverdue(String time);

  /// Routines list: when the routine is due next.
  ///
  /// In en, this message translates to:
  /// **'Next: {when}'**
  String routinesNext(String when);

  /// Routines list, below the name of a routine that is paused until the user resumes it.
  ///
  /// In en, this message translates to:
  /// **'Paused'**
  String get routinesPaused;

  /// Routines list, below the name of a routine that is paused up to and including a day.
  ///
  /// In en, this message translates to:
  /// **'Paused until {date}'**
  String routinesPausedUntil(String date);

  /// Routines list, below the name of a routine that has not started yet.
  ///
  /// In en, this message translates to:
  /// **'Starts on {date}'**
  String routinesStartsOn(String date);

  /// Routines list, below the name of a routine that has not started yet and is paused until the user resumes it: there will be no reminders from the start on.
  ///
  /// In en, this message translates to:
  /// **'Starts on {date}, paused'**
  String routinesStartsOnPaused(String date);

  /// Routines list, below the name of a routine that has not started yet and is paused up to and including a day.
  ///
  /// In en, this message translates to:
  /// **'Starts on {date}, paused until {until}'**
  String routinesStartsOnPausedUntil(String date, String until);

  /// Routines list, below the name of a routine that is over.
  ///
  /// In en, this message translates to:
  /// **'Ended on {date}'**
  String routinesEndedOn(String date);

  /// Notification that reminds of a routine: the text below the routine's name. The buttons routineYes and routineNo answer the question. Short, one line.
  ///
  /// In en, this message translates to:
  /// **'{time} – done?'**
  String reminderText(String time);

  /// Like reminderText, for a routine with an amount; it also has the button routineOtherAmount.
  ///
  /// In en, this message translates to:
  /// **'{time} · {amount} – done?'**
  String reminderTextAmount(String time, String amount);

  /// Notification that reminds of a routine on the iPhone: the title. It must not name the routine, because it can be seen on the locked phone. Lifelog is the app's name.
  ///
  /// In en, this message translates to:
  /// **'Lifelog: Reminder'**
  String get reminderPrivateTitle;

  /// Text below reminderPrivateTitle. It must not name the routine either.
  ///
  /// In en, this message translates to:
  /// **'Time for your routine · {time}'**
  String reminderPrivateText(String time);

  /// Notification on the sixth day without opening the app: the title. It must not name a routine.
  ///
  /// In en, this message translates to:
  /// **'Your reminders will stop soon'**
  String get reminderOpenAppTitle;

  /// Text below reminderOpenAppTitle: what to do, and why. Shown in full when the notification is opened.
  ///
  /// In en, this message translates to:
  /// **'Open Lifelog once to keep your reminders and alarms going. The app plans at most 7 days ahead.'**
  String get reminderOpenAppText;

  /// Name of one of the app's two kinds of notification in the notification settings of Android: every reminder except the rings of an alarm (alarmChannelName). At most about 40 characters.
  ///
  /// In en, this message translates to:
  /// **'Routine reminders'**
  String get reminderChannelName;

  /// Explanation of reminderChannelName in the notification settings of Android. One sentence.
  ///
  /// In en, this message translates to:
  /// **'Reminds you when your routines are due.'**
  String get reminderChannelDescription;

  /// Switch in the routine form: the phone rings like an alarm clock when the routine is due. Also the title of the dialog with alarmPermissionText.
  ///
  /// In en, this message translates to:
  /// **'Alarm'**
  String get routineAlarm;

  /// Routine form, below the switch routineAlarm: what it does.
  ///
  /// In en, this message translates to:
  /// **'Rings for up to 1 minute when it is due, even on silent. Without an answer it rings again after 10 and 20 minutes.'**
  String get routineAlarmHint;

  /// Line on the routine's page, below its schedule, start and end: the switch routineAlarm is on.
  ///
  /// In en, this message translates to:
  /// **'Alarm: on'**
  String get routineAlarmOn;

  /// Routines list, for the screen reader: the alarm clock icon beside the routine's name.
  ///
  /// In en, this message translates to:
  /// **'With alarm'**
  String get routineWithAlarm;

  /// Routine form, below the switch routineAlarm while it is on. Use Android's own name for Do Not Disturb.
  ///
  /// In en, this message translates to:
  /// **'In Do Not Disturb it only rings if alarms are allowed there.'**
  String get alarmDoNotDisturb;

  /// Routine form, below the button alarmTest: many phones stop apps in the background to save power.
  ///
  /// In en, this message translates to:
  /// **'If the test alarm does not ring, allow background activity for Lifelog in the phone\'s battery settings.'**
  String get alarmBattery;

  /// Dialog after the switch routineAlarm was turned on, before a page of the phone's settings opens. Buttons: commonLater, commonContinue.
  ///
  /// In en, this message translates to:
  /// **'So that the alarm rings on time, allow Lifelog to set alarms on the next page.'**
  String get alarmPermissionText;

  /// Notice in the routine form and at the top of the routines list: the phone does not let the app set alarms. Below it stands the button alarmAllow.
  ///
  /// In en, this message translates to:
  /// **'The alarm is not allowed to ring. You get a normal reminder instead, often a little later.'**
  String get alarmNotAllowed;

  /// Button below alarmNotAllowed: opens the page of the phone's settings on which alarms are allowed. At most about 20 characters.
  ///
  /// In en, this message translates to:
  /// **'Allow'**
  String get alarmAllow;

  /// Like alarmNotAllowed: the user turned off the app's kind of notification alarmChannelName. Below it stands the button alarmOpenSettings.
  ///
  /// In en, this message translates to:
  /// **'The alarm is turned off in the phone\'s settings. You get a normal reminder instead.'**
  String get alarmChannelOff;

  /// Button below alarmChannelOff: opens the phone's settings for the app's notifications. At most about 25 characters.
  ///
  /// In en, this message translates to:
  /// **'Open settings'**
  String get alarmOpenSettings;

  /// Button in the routine form: the alarm rings once in 10 seconds, to try it. Also the title of that reminder.
  ///
  /// In en, this message translates to:
  /// **'Test alarm'**
  String get alarmTest;

  /// Message at the bottom after a tap on alarmTest.
  ///
  /// In en, this message translates to:
  /// **'The test alarm rings in about 10 seconds. You can lock the phone now.'**
  String get alarmTestStarted;

  /// Text of the reminder that rings after a tap on alarmTest.
  ///
  /// In en, this message translates to:
  /// **'This is how the alarm rings.'**
  String get alarmTestText;

  /// The only button on the reminder of alarmTest: ends the ringing.
  ///
  /// In en, this message translates to:
  /// **'Stop'**
  String get alarmTestStop;

  /// Button on the reminder of a routine with an alarm, beside routineYes and routineNo: the alarm rings again in 10 minutes. Three buttons share one row, at most about 14 characters.
  ///
  /// In en, this message translates to:
  /// **'In 10 minutes'**
  String get alarmSnooze;

  /// Like reminderChannelName, for the routines with an alarm: in the notification settings of Android the user can choose another sound for them or turn them off.
  ///
  /// In en, this message translates to:
  /// **'Routine alarms'**
  String get alarmChannelName;

  /// Explanation of alarmChannelName in the notification settings of Android. One sentence.
  ///
  /// In en, this message translates to:
  /// **'Rings when a routine with an alarm is due.'**
  String get alarmChannelDescription;

  /// Occurrence sheet (opened by a reminder or from the routine detail): when the routine is due.
  ///
  /// In en, this message translates to:
  /// **'Due: {when}'**
  String occurrenceDue(String when);

  /// Occurrence sheet, instead of occurrenceDue if the time has passed and is still open.
  ///
  /// In en, this message translates to:
  /// **'Due: {when} (still to do)'**
  String occurrenceDueOpen(String when);

  /// Occurrence sheet, above the recording buttons on a paused day.
  ///
  /// In en, this message translates to:
  /// **'The routine is paused on this day.'**
  String get occurrencePaused;

  /// Occurrence sheet, instead of the buttons if the scheduled time already has a log.
  ///
  /// In en, this message translates to:
  /// **'Already recorded: {status}.'**
  String occurrenceAlreadyRecorded(String status);

  /// Button in the occurrence sheet below the field for another amount. At most about 25 characters.
  ///
  /// In en, this message translates to:
  /// **'Save amount'**
  String get occurrenceSaveAmount;

  /// Large button in the occurrence sheet: done, with the planned amount. At most about 25 characters.
  ///
  /// In en, this message translates to:
  /// **'Yes, done'**
  String get occurrenceYesDone;

  /// Large button in the occurrence sheet: skipped this time. At most about 25 characters.
  ///
  /// In en, this message translates to:
  /// **'No, skipped'**
  String get occurrenceNoSkipped;

  /// Title of the dialog for a time of day, e.g. of a routine.
  ///
  /// In en, this message translates to:
  /// **'Time'**
  String get timeTitle;

  /// Label of the field for the hour in the dialog timeTitle. The field is narrow, at most about 10 characters.
  ///
  /// In en, this message translates to:
  /// **'Hour'**
  String get timeHour;

  /// Label of the field for the minute in the dialog timeTitle. The field is narrow, at most about 10 characters.
  ///
  /// In en, this message translates to:
  /// **'Minute'**
  String get timeMinute;

  /// Error below the field for the hour or the minute: it is empty. The field is narrow, at most about 10 characters.
  ///
  /// In en, this message translates to:
  /// **'missing'**
  String get timeMissing;

  /// Error below the field for the hour or the minute: the number is too large. The field is narrow, at most about 10 characters.
  ///
  /// In en, this message translates to:
  /// **'00 to {max}'**
  String timeRange(int max);

  /// Error message for an error the app has no own text for (an unknown error code, or a request the server refused as a whole). Shown in a snack bar or an error card.
  ///
  /// In en, this message translates to:
  /// **'Something went wrong ({code}). Please try again.'**
  String errorGeneric(String code);

  /// Error message: the ID of an entry, routine or history entry is not valid (usually a broken link inside the app).
  ///
  /// In en, this message translates to:
  /// **'This ID is not valid.'**
  String get errorInvalidId;

  /// Error message when uploading: the server got no file, no text or no recording.
  ///
  /// In en, this message translates to:
  /// **'Nothing was sent. Please try again.'**
  String get errorFileMissing;

  /// Error message when correcting an entry: this field cannot be changed.
  ///
  /// In en, this message translates to:
  /// **'The field {field} can\'t be corrected.'**
  String errorFieldNotCorrectable(String field);

  /// Error message on the 'Ask' screen: the question is empty.
  ///
  /// In en, this message translates to:
  /// **'Please type a question.'**
  String get errorQuestionMissing;

  /// Error message on the 'Ask' screen: the question has more than 500 characters.
  ///
  /// In en, this message translates to:
  /// **'The question is too long. It can have at most 500 characters.'**
  String get errorQuestionTooLong;

  /// Error message: the entry was deleted or never existed.
  ///
  /// In en, this message translates to:
  /// **'This entry doesn\'t exist.'**
  String get errorEntryNotFound;

  /// Error message when correcting a recognized detail (fact) that is no longer in the entry.
  ///
  /// In en, this message translates to:
  /// **'This detail isn\'t in the entry.'**
  String get errorFactNotFound;

  /// Error message when uploading a file or text that is already in the timeline.
  ///
  /// In en, this message translates to:
  /// **'You\'ve already added this.'**
  String get errorDuplicate;

  /// Error message when adding a typed text that is longer than 100,000 characters.
  ///
  /// In en, this message translates to:
  /// **'The text is longer than 100,000 characters.'**
  String get errorTextTooLong;

  /// Error message when uploading a file or recording larger than 10 MB.
  ///
  /// In en, this message translates to:
  /// **'The file is larger than 10 MB.'**
  String get errorFileTooLarge;

  /// Error message when uploading a file or recording of a type the server cannot read.
  ///
  /// In en, this message translates to:
  /// **'This file type isn\'t supported.'**
  String get errorUnsupportedFileType;

  /// Error message when the server finds no readable document in an upload, or cannot play a recording.
  ///
  /// In en, this message translates to:
  /// **'This can\'t be read. Please try another photo or file.'**
  String get errorUnreadable;

  /// Error message for an internal error of the server; also the reason of an entry that failed for this.
  ///
  /// In en, this message translates to:
  /// **'Something went wrong on the server. Please try again later.'**
  String get errorInternal;

  /// Error message when reading a document failed; also the reason of an entry that failed for this.
  ///
  /// In en, this message translates to:
  /// **'The document couldn\'t be read. Please try again.'**
  String get errorExtractionFailed;

  /// Error message when text recognition, search or speech recognition of the server is not available for the moment.
  ///
  /// In en, this message translates to:
  /// **'This service isn\'t available right now. Please try again later.'**
  String get errorModelUnavailable;

  /// Error message when a file, a text or a recording did not reach the server in time because the connection is slow.
  ///
  /// In en, this message translates to:
  /// **'Sending took too long. Please try again.'**
  String get errorUploadTimeout;

  /// Reason of a failed entry in the timeline and the entry view: no readable document on the photo or in the file.
  ///
  /// In en, this message translates to:
  /// **'No readable document found. Try a sharper photo.'**
  String get errorEntryUnreadable;

  /// Reason of a failed entry in the timeline and the entry view: the text recognition was not available.
  ///
  /// In en, this message translates to:
  /// **'Text recognition isn\'t available right now. Please try again later.'**
  String get errorEntryModelUnavailable;

  /// Error message when correcting or checking an entry that is still being read.
  ///
  /// In en, this message translates to:
  /// **'This entry is still being processed.'**
  String get errorEntryNotReadyProcessing;

  /// Error message when correcting or checking an entry whose reading failed.
  ///
  /// In en, this message translates to:
  /// **'This entry could not be processed.'**
  String get errorEntryNotReadyFailed;

  /// Error message after 'Try again' on an entry that did not fail (e.g. it was read in the meantime).
  ///
  /// In en, this message translates to:
  /// **'This entry doesn\'t need to be processed again.'**
  String get errorEntryNotFailed;

  /// Error message for a voice note longer than 5 minutes.
  ///
  /// In en, this message translates to:
  /// **'The recording is longer than 5 minutes. Please speak for less time or split it up.'**
  String get errorAudioTooLong;

  /// Error message for a voice note with only silence or noise.
  ///
  /// In en, this message translates to:
  /// **'No speech can be heard in the recording.'**
  String get errorNoSpeech;

  /// Error message when the login has expired; the app then shows the login screen.
  ///
  /// In en, this message translates to:
  /// **'Please log in.'**
  String get errorUnauthorized;

  /// Error message when the user still has to replace the start password with an own one.
  ///
  /// In en, this message translates to:
  /// **'Please change your start password first.'**
  String get errorPasswordChangeRequired;

  /// Error message on the login screen. Always the same sentence, so it does not reveal which of the two is wrong.
  ///
  /// In en, this message translates to:
  /// **'Username or password is wrong.'**
  String get errorInvalidCredentials;

  /// Error message on the password screen: the current password does not match.
  ///
  /// In en, this message translates to:
  /// **'Your current password is wrong.'**
  String get errorWrongPassword;

  /// Error message after too many wrong passwords, if the server does not say how long to wait.
  ///
  /// In en, this message translates to:
  /// **'Too many failed tries. Please try again in a few minutes.'**
  String get errorTooManyAttempts;

  /// Error message after too many wrong passwords, with the wait the server names, in whole minutes rounded up.
  ///
  /// In en, this message translates to:
  /// **'{minutes, plural, =1{Too many failed tries. Please wait about 1 minute.} other{Too many failed tries. Please wait about {minutes} minutes.}}'**
  String errorTooManyAttemptsWait(int minutes);

  /// Error message when a daily limit (uploads, questions, voice notes) is used up.
  ///
  /// In en, this message translates to:
  /// **'You\'ve reached your daily limit. You can continue tomorrow.'**
  String get errorLimitReached;

  /// Error message: the routine was deleted or never existed.
  ///
  /// In en, this message translates to:
  /// **'This routine doesn\'t exist.'**
  String get errorRoutineNotFound;

  /// Error message: the history entry of a routine was deleted or never existed. 'History entry' as in the glossary, never 'entry'.
  ///
  /// In en, this message translates to:
  /// **'This history entry doesn\'t exist.'**
  String get errorRoutineLogNotFound;

  /// Error message when a scheduled time of a routine already has a history entry.
  ///
  /// In en, this message translates to:
  /// **'This scheduled time is already recorded.'**
  String get errorRoutineLogExists;

  /// Error message in the routine form: the name is already used by another routine.
  ///
  /// In en, this message translates to:
  /// **'You already have a routine with this name.'**
  String get errorRoutineNameTaken;

  /// Error message when adding a routine beyond the limit of 50.
  ///
  /// In en, this message translates to:
  /// **'You already have 50 routines. Delete one before you add a new one.'**
  String get errorRoutineLimitRoutines;

  /// Error message when pausing a routine that has reached its limit of pauses.
  ///
  /// In en, this message translates to:
  /// **'This routine has been paused too often.'**
  String get errorRoutineLimitPauses;

  /// Error message when a routine has reached its limit of history entries for the day.
  ///
  /// In en, this message translates to:
  /// **'No more history entries are possible for this routine today.'**
  String get errorRoutineLimitLogs;

  /// Error message for a limit of routines the app does not know by name.
  ///
  /// In en, this message translates to:
  /// **'The limit for routines is reached.'**
  String get errorRoutineLimitOther;

  /// Error message when the server did not answer in time.
  ///
  /// In en, this message translates to:
  /// **'The server is not answering. Please try again later.'**
  String get errorNetworkTimeout;

  /// Error message when the phone cannot reach the server.
  ///
  /// In en, this message translates to:
  /// **'No connection to the server. Please check your internet connection.'**
  String get errorNetworkOffline;

  /// Upload screen, under the upload progress: sending stopped after several tries without a connection; the remaining files stay in the queue until the user taps 'Try again'.
  ///
  /// In en, this message translates to:
  /// **'No connection to the server. The other files wait until you try again.'**
  String get errorUploadPausedConnection;

  /// Error message when the server's answer is missing something the app needs.
  ///
  /// In en, this message translates to:
  /// **'The server\'s answer is incomplete.'**
  String get errorUnexpectedIncomplete;

  /// Error message when the server answers with an error the app cannot read (e.g. an error page of a proxy).
  ///
  /// In en, this message translates to:
  /// **'Unexpected answer from the server (status {status}).'**
  String errorUnexpectedStatus(int status);

  /// Error message when the server's answer does not fit, without more details.
  ///
  /// In en, this message translates to:
  /// **'Unexpected answer from the server.'**
  String get errorUnexpectedResponse;

  /// Error message on the upload screen: the phone does not allow the app to use the camera or the photos.
  ///
  /// In en, this message translates to:
  /// **'No access to the camera or photos. Please allow it in the phone\'s settings.'**
  String get errorPickAccessDenied;

  /// Error message on the upload screen: taking a photo or choosing a file failed for another reason.
  ///
  /// In en, this message translates to:
  /// **'Choosing didn\'t work. Please try again.'**
  String get errorPickFailed;

  /// Error message on the upload screen: chosen photos or PDFs over 10 MB were not put into the list of files to upload; the others were. One file: its name starts the sentence. Several: how many, then their names. '10 MB' is the limit of the server; keep the number as it is.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{{fileNames} is larger than 10 MB and was not added.} other{{count} files are larger than 10 MB and were not added: {fileNames}.}}'**
  String errorFilesTooLarge(int count, String fileNames);

  /// Error message on the upload screen: the phone does not allow the app to use the microphone for a voice note.
  ///
  /// In en, this message translates to:
  /// **'No access to the microphone. Please allow it in the phone\'s settings.'**
  String get errorMicrophoneDenied;

  /// Error message: a voice note could not be started on the phone.
  ///
  /// In en, this message translates to:
  /// **'The recording couldn\'t start. Please try again.'**
  String get errorRecordingStart;

  /// Error message: a voice note could not be saved on the phone.
  ///
  /// In en, this message translates to:
  /// **'The recording couldn\'t be saved. Please record again.'**
  String get errorRecordingSave;

  /// Error message when the server does not know a field the app sent (usually an app that is too old or too new for the server).
  ///
  /// In en, this message translates to:
  /// **'Unknown field: {field}.'**
  String errorFieldUnknown(String field);

  /// Error message when the app tried to change a field that cannot be changed.
  ///
  /// In en, this message translates to:
  /// **'The field {field} can\'t be changed.'**
  String errorFieldReadOnly(String field);

  /// Error message when uploading with an unknown mode. 'wait' and 'background' are technical values; never translated.
  ///
  /// In en, this message translates to:
  /// **'Unknown mode. Allowed are wait and background.'**
  String get errorFieldMode;

  /// Error message when adding a typed text whose characters the server cannot read.
  ///
  /// In en, this message translates to:
  /// **'The text is not valid UTF-8.'**
  String get errorFieldTextEncoding;

  /// Error message when the server does not know the module. 'health' is the technical code of the module; never translated.
  ///
  /// In en, this message translates to:
  /// **'Unknown module. So far there is only health.'**
  String get errorFieldModule;

  /// Error message when the app sent more than one recording for a voice note.
  ///
  /// In en, this message translates to:
  /// **'Please send exactly one recording.'**
  String get errorFieldAudio;

  /// Error message in 'Change type' when the type sent is empty or not a text.
  ///
  /// In en, this message translates to:
  /// **'The type must be a text.'**
  String get errorFieldType;

  /// Error message in 'Change type' when the server does not know the type.
  ///
  /// In en, this message translates to:
  /// **'Unknown type.'**
  String get errorFieldTypeUnknown;

  /// Error message when correcting the document date: not a date in the format the server expects. 'YYYY-MM-DD' may be adapted to the letters of the language.
  ///
  /// In en, this message translates to:
  /// **'Please enter the document date as YYYY-MM-DD.'**
  String get errorFieldDocumentDate;

  /// Error message when correcting the document date: the date is not valid (e.g. a day that does not exist).
  ///
  /// In en, this message translates to:
  /// **'Please check the document date.'**
  String get errorFieldDocumentDateCheck;

  /// Error message in 'Change issuer' when the value sent is not a text.
  ///
  /// In en, this message translates to:
  /// **'The issuer must be a text or empty.'**
  String get errorFieldIssuer;

  /// Error message when correcting recognized details (facts): one of them has no id. 'id' is technical; never translated.
  ///
  /// In en, this message translates to:
  /// **'Each detail needs an id.'**
  String get errorFieldFactId;

  /// Error message when correcting recognized details: the same detail was sent twice.
  ///
  /// In en, this message translates to:
  /// **'The detail {factId} appears more than once.'**
  String errorFieldFactDuplicate(String factId);

  /// Error message when correcting a recognized detail without changing anything.
  ///
  /// In en, this message translates to:
  /// **'The detail {factId} has no change.'**
  String errorFieldFactNoChange(String factId);

  /// Error message when the server refuses the corrected recognized details as a whole.
  ///
  /// In en, this message translates to:
  /// **'Please check the details.'**
  String get errorFieldFacts;

  /// Error message when correcting the value of a recognized detail: the value is missing or not a text.
  ///
  /// In en, this message translates to:
  /// **'The value must be a text.'**
  String get errorFieldFactValueType;

  /// Error message when correcting the value of a recognized detail: the value is empty.
  ///
  /// In en, this message translates to:
  /// **'The value can\'t be empty.'**
  String get errorFieldFactValueEmpty;

  /// Error message when correcting the unit of a recognized detail: the unit is not a text.
  ///
  /// In en, this message translates to:
  /// **'The unit must be a text or empty.'**
  String get errorFieldFactUnit;

  /// Error message in 'Change name' (the display name) in the settings, from the server or the app's own check before sending. The number must stay the app's maximum (maxDisplayNameLength, a test checks it).
  ///
  /// In en, this message translates to:
  /// **'Your name must be 1 to 50 characters long.'**
  String get errorFieldDisplayName;

  /// Error message when the server does not accept the phone's time zone.
  ///
  /// In en, this message translates to:
  /// **'Unknown time zone.'**
  String get errorFieldTimeZone;

  /// Error message after 'Agree' on the privacy notice when the server does not accept the version of the notice.
  ///
  /// In en, this message translates to:
  /// **'Please send the version of the notice.'**
  String get errorFieldConsentVersion;

  /// Error message on the password screen, from the server or the app's own check before sending. The number must stay the app's minimum (minPasswordLength, a test checks it).
  ///
  /// In en, this message translates to:
  /// **'The new password must have at least 10 characters.'**
  String get errorFieldPasswordTooShort;

  /// Error message on the password screen, from the server or the app's own check before sending. The limit is in bytes: letters outside A–Z (like ä) take two bytes. The number must stay the app's maximum (maxPasswordBytes, a test checks it).
  ///
  /// In en, this message translates to:
  /// **'The new password is too long. It can have at most 72 bytes; letters like ä count twice.'**
  String get errorFieldPasswordTooLong;

  /// Error message on the password screen, from the server or the app's own check before sending.
  ///
  /// In en, this message translates to:
  /// **'The new password must be different from the current one.'**
  String get errorFieldPasswordNoChange;

  /// Error message on the password screen when the server refuses the new password for another reason.
  ///
  /// In en, this message translates to:
  /// **'Please choose a different new password.'**
  String get errorFieldPassword;

  /// Error message below the name in the routine form.
  ///
  /// In en, this message translates to:
  /// **'The name must be 1 to 60 characters long.'**
  String get errorFieldName;

  /// Error message below the amount in the routine form or when recording an amount.
  ///
  /// In en, this message translates to:
  /// **'The amount must be more than 0 and at most 100,000.'**
  String get errorFieldAmount;

  /// Error message when a scheduled time recorded as skipped was sent with an amount.
  ///
  /// In en, this message translates to:
  /// **'Skipped times have no amount.'**
  String get errorFieldAmountSkipped;

  /// Error message below the unit in the routine form.
  ///
  /// In en, this message translates to:
  /// **'The unit must be a text.'**
  String get errorFieldUnitType;

  /// Error message below the unit in the routine form.
  ///
  /// In en, this message translates to:
  /// **'The unit can have at most 20 characters.'**
  String get errorFieldUnitLength;

  /// Error message in the routine form: a unit was given without an amount.
  ///
  /// In en, this message translates to:
  /// **'A unit needs an amount.'**
  String get errorFieldUnitNeedsAmount;

  /// Error message below the unit in the routine form when the server gives no more details.
  ///
  /// In en, this message translates to:
  /// **'Please check the unit.'**
  String get errorFieldUnit;

  /// Error message in the routine form: no schedule.
  ///
  /// In en, this message translates to:
  /// **'Please choose a schedule.'**
  String get errorFieldSchedule;

  /// Error message in the routine form: the server does not know the frequency (hourly, daily, weekly).
  ///
  /// In en, this message translates to:
  /// **'Unknown schedule.'**
  String get errorFieldFrequency;

  /// Error message in the routine form: a setting that belongs to another frequency was sent.
  ///
  /// In en, this message translates to:
  /// **'This field doesn\'t fit the chosen schedule.'**
  String get errorFieldScheduleForeign;

  /// Error message in the routine form: the number of hours, days or weeks between two scheduled times is outside the limits.
  ///
  /// In en, this message translates to:
  /// **'The interval must be between {min} and {max}.'**
  String errorFieldInterval(int min, int max);

  /// Error message in the routine form when the server refuses the schedule without more details.
  ///
  /// In en, this message translates to:
  /// **'Please check the schedule.'**
  String get errorFieldScheduleCheck;

  /// Error message in the routine form: a time is not in 24-hour format. 'HH:MM' may be adapted to the letters of the language.
  ///
  /// In en, this message translates to:
  /// **'Please enter times as HH:MM, e.g. 08:00.'**
  String get errorFieldTimeFormat;

  /// Error message in the routine form (hourly routines): the end of the time window is not after its start.
  ///
  /// In en, this message translates to:
  /// **'The time window must end after it starts.'**
  String get errorFieldWindowOrder;

  /// Error message in the routine form: no time of day.
  ///
  /// In en, this message translates to:
  /// **'Please add at least one time.'**
  String get errorFieldTimesRequired;

  /// Error message in the routine form: more than 24 times of day.
  ///
  /// In en, this message translates to:
  /// **'At most 24 times per day.'**
  String get errorFieldTimesTooMany;

  /// Error message in the routine form: the same time of day twice.
  ///
  /// In en, this message translates to:
  /// **'Each time only once.'**
  String get errorFieldTimesDuplicate;

  /// Error message in the routine form (weekly routines): no day of the week.
  ///
  /// In en, this message translates to:
  /// **'Please choose at least one day.'**
  String get errorFieldWeekdaysRequired;

  /// Error message in the routine form: the server does not know a day of the week.
  ///
  /// In en, this message translates to:
  /// **'Unknown day.'**
  String get errorFieldWeekdayUnknown;

  /// Error message in the routine form: the same day of the week twice.
  ///
  /// In en, this message translates to:
  /// **'Each day only once.'**
  String get errorFieldWeekdayDuplicate;

  /// Error message in the routine form or when pausing: not a date in the format the server expects. 'YYYY-MM-DD' may be adapted to the letters of the language.
  ///
  /// In en, this message translates to:
  /// **'Please enter the date as YYYY-MM-DD.'**
  String get errorFieldDateFormat;

  /// Error message in the routine form or when pausing: the year is outside 2000 to 2099.
  ///
  /// In en, this message translates to:
  /// **'The date must be between 2000 and 2099.'**
  String get errorFieldDateRange;

  /// Error message in the routine form.
  ///
  /// In en, this message translates to:
  /// **'The end date can\'t be before the start date.'**
  String get errorFieldEndBeforeStart;

  /// Error message in the routine form.
  ///
  /// In en, this message translates to:
  /// **'The start date can\'t be after the end date.'**
  String get errorFieldStartAfterEnd;

  /// Error message in the routine form: the setting „Wecker“ (an alarm at every scheduled time) was neither on nor off.
  ///
  /// In en, this message translates to:
  /// **'The alarm must be on or off.'**
  String get errorFieldAlarm;

  /// Error message when pausing a routine until a day in the past.
  ///
  /// In en, this message translates to:
  /// **'The pause can\'t end before today.'**
  String get errorFieldPauseUntil;

  /// Error message for a date of a routine or a pause when the server gives no more details.
  ///
  /// In en, this message translates to:
  /// **'Please check the date.'**
  String get errorFieldDate;

  /// Error message when recording a scheduled time: the server does not know the status (done, skipped).
  ///
  /// In en, this message translates to:
  /// **'Unknown status.'**
  String get errorFieldLogStatus;

  /// Error message when recording a scheduled time: the server does not know where the record comes from (app, reminder).
  ///
  /// In en, this message translates to:
  /// **'Unknown source.'**
  String get errorFieldLogSource;

  /// Error message when recording a scheduled time: the point in time is not valid.
  ///
  /// In en, this message translates to:
  /// **'Please enter a valid time.'**
  String get errorFieldInstant;

  /// Error message when recording a scheduled time that the routine does not have.
  ///
  /// In en, this message translates to:
  /// **'Nothing is scheduled for this routine at this time.'**
  String get errorFieldNoOccurrence;

  /// Error message when recording a scheduled time that is still in the future.
  ///
  /// In en, this message translates to:
  /// **'Future times can\'t be recorded yet.'**
  String get errorFieldFutureOccurrence;

  /// Error when the local date of a routine log is before 2000.
  ///
  /// In en, this message translates to:
  /// **'The time can\'t be before the year 2000.'**
  String get errorFieldEarlyTakenAt;

  /// Error message when recording with a point in time in the future.
  ///
  /// In en, this message translates to:
  /// **'The time can\'t be in the future.'**
  String get errorFieldFutureTakenAt;

  /// Button in dialogs that closes them without changing anything, e.g. 'Change name' and 'Log out?' in the settings, or 'Delete entry?'. Dialog button, at most about 15 characters.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get commonCancel;

  /// Button in dialogs that saves the input, e.g. 'Change name' in the settings, and below the routine form. Also the button at the bottom of an entry right after an upload that keeps it (next to entryDiscard, half the width of the screen). Dialog button, at most about 15 characters.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get commonSave;

  /// Button below an error message that repeats what failed, e.g. loading a screen or reaching the server at the start; also on an entry whose reading failed, where it sends the document to be read again. At most about 20 characters.
  ///
  /// In en, this message translates to:
  /// **'Try again'**
  String get commonTryAgain;

  /// Ends the login on this phone: list tile in the settings, button in the 'Log out?' dialog, and the button below 'Choose your password'. Dialog button, at most about 15 characters.
  ///
  /// In en, this message translates to:
  /// **'Log out'**
  String get commonLogOut;

  /// Button in a dialog that explains something and goes on to the next step, e.g. before the phone asks for the permission for reminders. Dialog button, at most about 15 characters.
  ///
  /// In en, this message translates to:
  /// **'Continue'**
  String get commonContinue;

  /// Button in a dialog that closes it without doing anything now, next to commonContinue. Dialog button, at most about 15 characters.
  ///
  /// In en, this message translates to:
  /// **'Later'**
  String get commonLater;

  /// Button in a message at the bottom of the screen that takes back what the message reports, e.g. 'Vitamin D done.' At most about 12 characters.
  ///
  /// In en, this message translates to:
  /// **'Undo'**
  String get commonUndo;

  /// Button that deletes something, e.g. a routine or an entry whose reading failed; also the button of the dialog that asks whether to. Dialog button, at most about 15 characters.
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get commonDelete;

  /// Button that opens something for changing it, e.g. a routine. At most about 20 characters.
  ///
  /// In en, this message translates to:
  /// **'Edit'**
  String get commonEdit;

  /// Button that closes a page or a sheet without changing anything. At most about 15 characters.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get commonClose;

  /// Button that confirms the input of a dialog, e.g. a time. Dialog button, at most about 15 characters.
  ///
  /// In en, this message translates to:
  /// **'OK'**
  String get commonOk;

  /// Screen reader only: grey placeholder shapes while a screen loads for the first time, e.g. the timeline or an answer. Never shown as text.
  ///
  /// In en, this message translates to:
  /// **'Loading'**
  String get commonLoading;

  /// Login screen: title in the app bar and the button that sends username and password. App bar, at most about 20 characters.
  ///
  /// In en, this message translates to:
  /// **'Log in'**
  String get loginLogIn;

  /// Login screen: heading above the fields. 'Lifelog' is the name of the app; never translate it. At most about 30 characters.
  ///
  /// In en, this message translates to:
  /// **'Welcome to Lifelog'**
  String get loginWelcome;

  /// Login screen: label of the field for the username (the account name we give out, lowercase letters and digits). At most about 20 characters.
  ///
  /// In en, this message translates to:
  /// **'Username'**
  String get loginUsername;

  /// Login screen: label of the password field. At most about 20 characters.
  ///
  /// In en, this message translates to:
  /// **'Password'**
  String get loginPassword;

  /// Login screen: error below the fields when the username or the password is empty.
  ///
  /// In en, this message translates to:
  /// **'Please enter your username and password.'**
  String get loginMissingFields;

  /// Login screen: small hint below the button. There is no reset in the app; users contact the team, who give out the accounts. One or two lines.
  ///
  /// In en, this message translates to:
  /// **'Forgot your password? Get in touch with us.'**
  String get loginForgotPassword;

  /// Login screen: notice above the fields after the login ended without 'Log out' (it expired, or the server no longer accepts it).
  ///
  /// In en, this message translates to:
  /// **'Please log in again.'**
  String get loginNoticeRelogin;

  /// Login screen, only while the app runs with sample data (mock) instead of a server: the test accounts to log in with. 'tester01' and 'admin' are usernames; never translate them.
  ///
  /// In en, this message translates to:
  /// **'Mock accounts: tester01 / {start} or admin / {admin}'**
  String loginMockAccounts(String start, String admin);

  /// Small badge in the app bar while the app shows sample data instead of a server ('mock' as in a test double). Very little room: at most about 6 characters.
  ///
  /// In en, this message translates to:
  /// **'Mock'**
  String get mockBadge;

  /// Tooltip of the 'Mock' badge in the app bar: the data on the screens are samples, not from a server.
  ///
  /// In en, this message translates to:
  /// **'The app shows sample data, no backend connected.'**
  String get mockTooltip;

  /// Tooltip and screen reader text of the eye icon in a password field (login and password screen) while the password is hidden.
  ///
  /// In en, this message translates to:
  /// **'Show password'**
  String get passwordShow;

  /// Tooltip and screen reader text of the eye icon in a password field while the password is visible.
  ///
  /// In en, this message translates to:
  /// **'Hide password'**
  String get passwordHide;

  /// Password screen after the first login with a start password (the app cannot be used before): title in the app bar. App bar, at most about 20 characters; longer titles are cut off.
  ///
  /// In en, this message translates to:
  /// **'Choose your password'**
  String get passwordChooseTitle;

  /// Password screen opened from the settings: title in the app bar; also the list tile in the settings that opens it. App bar, at most about 20 characters.
  ///
  /// In en, this message translates to:
  /// **'Change password'**
  String get passwordChangeTitle;

  /// Password screen after the first login: text above the fields. A start password is the one we gave out with the account.
  ///
  /// In en, this message translates to:
  /// **'You logged in with a start password. Please choose your own password now.'**
  String get passwordMandatoryIntro;

  /// Password screen: label of the field for the password used so far (for a new account the start password). At most about 25 characters.
  ///
  /// In en, this message translates to:
  /// **'Current password'**
  String get passwordCurrent;

  /// Password screen: label of the field for the new password. At most about 25 characters.
  ///
  /// In en, this message translates to:
  /// **'New password'**
  String get passwordNew;

  /// Password screen: help text below 'New password'. The upper limit is in bytes: letters outside A–Z (like ä) take two bytes. At most two lines.
  ///
  /// In en, this message translates to:
  /// **'At least {min} characters, at most {max} bytes (letters like ä count twice).'**
  String passwordNewHelper(int min, int max);

  /// Password screen: label of the field where the new password is typed a second time. At most about 25 characters.
  ///
  /// In en, this message translates to:
  /// **'Repeat new password'**
  String get passwordRepeat;

  /// Password screen: button that sends the new password. At most about 25 characters.
  ///
  /// In en, this message translates to:
  /// **'Save password'**
  String get passwordSave;

  /// Snack bar after the new password was saved. The login on every other phone of this account has ended; this phone stays logged in.
  ///
  /// In en, this message translates to:
  /// **'Password changed. Other devices have been logged out.'**
  String get passwordChanged;

  /// Password screen: error below the fields when 'Current password' is empty (the app's own check before sending).
  ///
  /// In en, this message translates to:
  /// **'Please enter your current password.'**
  String get passwordErrorCurrentMissing;

  /// Password screen: error below the fields when 'New password' and 'Repeat new password' differ (the app's own check before sending).
  ///
  /// In en, this message translates to:
  /// **'The two new passwords do not match.'**
  String get passwordErrorMismatch;

  /// Consent screen before the app can be used: title in the app bar. Also the heading above the text when it is opened from the settings. App bar, at most about 20 characters; longer titles are cut off. Placeholder translation, not reviewed yet. Must be reviewed before a real release, then a new consentVersion.
  ///
  /// In en, this message translates to:
  /// **'Before you start'**
  String get consentTitle;

  /// The consent notice opened from the settings, only for reading: title in the app bar; also the list tile in the settings that opens it. App bar, at most about 25 characters. Placeholder translation, not reviewed yet. Must be reviewed before a real release, then a new consentVersion.
  ///
  /// In en, this message translates to:
  /// **'Privacy notice'**
  String get consentPrivacyNotice;

  /// Consent screen: left button; the user does not agree and is logged out. Two buttons share one row, at most about 12 characters. Placeholder translation, not reviewed yet. Must be reviewed before a real release, then a new consentVersion.
  ///
  /// In en, this message translates to:
  /// **'Not now'**
  String get consentNotNow;

  /// Consent screen: right button; the user agrees to the notice. consentP7 quotes this text. Two buttons share one row, at most about 12 characters. Placeholder translation, not reviewed yet. Must be reviewed before a real release, then a new consentVersion.
  ///
  /// In en, this message translates to:
  /// **'Agree'**
  String get consentAgree;

  /// Consent notice: small line below the text. Placeholder translation, not reviewed yet. Must be reviewed before a real release, then a new consentVersion.
  ///
  /// In en, this message translates to:
  /// **'Version {version}'**
  String consentVersionLabel(String version);

  /// Consent notice (screen before the app can be used, and 'Privacy notice' in the settings): paragraph 1 of 7. No colon with a space within the first 40 characters, otherwise the beginning would be shown in bold. Placeholder translation, not reviewed yet. Must be reviewed before a real release, then a new consentVersion.
  ///
  /// In en, this message translates to:
  /// **'Lifelog is a test version from a software practical course at the University of Salzburg (Dylan Müller and Dogan Bräuer, supervised by Prof. Pree). There may be errors. The AI\'s answers can be wrong and are not medical advice.'**
  String get consentP1;

  /// Consent notice (screen before the app can be used, and 'Privacy notice' in the settings): paragraph 2 of 7. Must begin with a lead-in that ends with a colon and a space, at most 40 characters before the colon; the app shows the lead-in in bold. Keep the product names. Placeholder translation, not reviewed yet. Must be reviewed before a real release, then a new consentVersion.
  ///
  /// In en, this message translates to:
  /// **'What happens to your documents: What you upload, type or record is processed on our server at the provider netcup in Germany. We store the original files (photos, PDFs) there, encrypted, and everything else (recognized text, values, routines) in a database at MongoDB Atlas in Frankfurt. To read it and to answer your questions, we send the content to Google Gemini, and for voice notes also the recording itself, so that it can be turned into text; we do not keep the recording. Photos and scanned pages are also read by Claude from Anthropic, as a check; if Google Gemini is overloaded, Claude reads a document instead. We use the paid version of both: there, Google and Anthropic do not use the content to improve their products, but store it for a limited time.'**
  String get consentP2;

  /// Consent notice (screen before the app can be used, and 'Privacy notice' in the settings): paragraph 3 of 7. Must begin with a lead-in that ends with a colon and a space, at most 40 characters before the colon; the app shows the lead-in in bold. Keep the product names. Placeholder translation, not reviewed yet. Must be reviewed before a real release, then a new consentVersion.
  ///
  /// In en, this message translates to:
  /// **'Routines and reminders: Your routines and what you log for them (done, skipped, amounts) are also stored at MongoDB Atlas in Frankfurt. They are not sent to Google Gemini. Reminders are planned by the app on your phone only; a routine\'s name can appear in the notification there.'**
  String get consentP3;

  /// Consent notice (screen before the app can be used, and 'Privacy notice' in the settings): paragraph 4 of 7. Must begin with a lead-in that ends with a colon and a space, at most 40 characters before the colon; the app shows the lead-in in bold. Placeholder translation, not reviewed yet. Must be reviewed before a real release, then a new consentVersion.
  ///
  /// In en, this message translates to:
  /// **'Who can see your data: Your documents and routines are visible only to you; other users have no access. Only the people responsible for running Lifelog and the providers named above have access to the server and the database. We only look at your content if it is needed to fix a problem and you have agreed beforehand.'**
  String get consentP4;

  /// Consent notice (screen before the app can be used, and 'Privacy notice' in the settings): paragraph 5 of 7. Must begin with a lead-in that ends with a colon and a space, at most 40 characters before the colon; the app shows the lead-in in bold. Placeholder translation, not reviewed yet. Must be reviewed before a real release, then a new consentVersion.
  ///
  /// In en, this message translates to:
  /// **'How long: After the test phase we delete everything, unless you want to keep your account. So that nothing is lost if a technical error occurs, we back up the database and the original files every night, encrypted, on our server in Germany. Each backup is deleted after 14 days. So whatever you delete is also gone from the backups after 14 days at the latest.'**
  String get consentP5;

  /// Consent notice (screen before the app can be used, and 'Privacy notice' in the settings): paragraph 6 of 7. Must begin with a lead-in that ends with a colon and a space, at most 40 characters before the colon; the app shows the lead-in in bold. Placeholder translation, not reviewed yet. Must be reviewed before a real release, then a new consentVersion.
  ///
  /// In en, this message translates to:
  /// **'Withdrawing consent: You can withdraw your consent at any time. Write to {email} and we will delete your account with all your data.'**
  String consentP6(String email);

  /// Consent notice (screen before the app can be used, and 'Privacy notice' in the settings): paragraph 7 of 7. No colon with a space within the first 40 characters, otherwise the beginning would be shown in bold. Must quote the button exactly as in consentAgree. Placeholder translation, not reviewed yet. Must be reviewed before a real release, then a new consentVersion.
  ///
  /// In en, this message translates to:
  /// **'Health data is specially protected. By tapping “Agree”, you explicitly consent to us processing it in this way for this test.'**
  String get consentP7;

  /// Settings screen: title in the app bar; also the tooltip and screen reader text of the large gear button on the home screen that opens it. App bar, at most about 20 characters.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get settingsTitle;

  /// Settings screen: first line, who is logged in on this phone.
  ///
  /// In en, this message translates to:
  /// **'Logged in as {name} ({username})'**
  String settingsLoggedInAs(String name, String username);

  /// Settings screen: list tile that opens the dialog for the display name; also the title of that dialog. At most about 25 characters.
  ///
  /// In en, this message translates to:
  /// **'Change name'**
  String get settingsChangeName;

  /// 'Change name' dialog: label of the text field, the name the app shows for the user (not the username for the login). At most about 25 characters.
  ///
  /// In en, this message translates to:
  /// **'Your name'**
  String get settingsNameLabel;

  /// 'Change name' dialog: help text below the field. At most about 30 characters.
  ///
  /// In en, this message translates to:
  /// **'1 to {max} characters'**
  String settingsNameHelper(int max);

  /// Snack bar after the new display name was saved.
  ///
  /// In en, this message translates to:
  /// **'Name changed.'**
  String get settingsNameChanged;

  /// Settings screen: heading of the choice Normal, Large or Extra large for the status icons. At most about 25 characters.
  ///
  /// In en, this message translates to:
  /// **'Icon size'**
  String get settingsIconSizeTitle;

  /// Settings screen: explanation below 'Icon size'. At most two lines.
  ///
  /// In en, this message translates to:
  /// **'For the status icons in the timeline and in entries.'**
  String get settingsIconSizeSubtitle;

  /// Settings screen, only in debug builds: list tile that shows the next reminder of today at once, for trying it out. At most about 35 characters.
  ///
  /// In en, this message translates to:
  /// **'Show next reminder now'**
  String get settingsShowNextReminder;

  /// Settings screen, only in debug builds: second line of 'Show next reminder now'. At most about 35 characters.
  ///
  /// In en, this message translates to:
  /// **'Developer version only'**
  String get settingsDebugOnly;

  /// Snack bar after 'Show next reminder now' (only in debug builds) when no routine is due today anymore.
  ///
  /// In en, this message translates to:
  /// **'Nothing else is due today.'**
  String get settingsNoReminderLeft;

  /// Title of the dialog that asks before logging out. At most about 20 characters.
  ///
  /// In en, this message translates to:
  /// **'Log out?'**
  String get settingsLogoutTitle;

  /// Text of the 'Log out?' dialog. Its buttons are commonCancel and commonLogOut.
  ///
  /// In en, this message translates to:
  /// **'Next time you open the app, you will need your username and password again.'**
  String get settingsLogoutMessage;

  /// Home screen: small label on the tile of a module that cannot be used yet. One line, at most about 18 characters; longer texts are cut off.
  ///
  /// In en, this message translates to:
  /// **'Coming soon'**
  String get modulesComingSoon;

  /// Home screen: screen reader text of the tile of a module that cannot be used yet.
  ///
  /// In en, this message translates to:
  /// **'{module}, coming soon'**
  String modulesComingSoonLabel(String module);

  /// Large button with an arrow on the left in the app bar of a module, back to the home screen with all modules. At most about 8 characters; longer texts get smaller.
  ///
  /// In en, this message translates to:
  /// **'Home'**
  String get navHome;

  /// Tab in the bar at the bottom of a module; also its tooltip and screen reader text, and the title of the page it opens: the list of all entries by date. Five tabs share one row, at most about 9 characters.
  ///
  /// In en, this message translates to:
  /// **'Timeline'**
  String get navTimeline;

  /// Tab in the bar at the bottom of a module; also its tooltip and screen reader text, and the title of the page it opens: the routines with their reminders. Five tabs share one row, at most about 9 characters.
  ///
  /// In en, this message translates to:
  /// **'Routines'**
  String get navRoutines;

  /// Tab in the bar at the bottom of a module; also its tooltip and screen reader text, and the title of the page it opens: the page for adding photos, PDFs, text and voice notes. Five tabs share one row, at most about 9 characters. A verb.
  ///
  /// In en, this message translates to:
  /// **'Upload'**
  String get navUpload;

  /// Tab in the bar at the bottom of a module that opens the page 'Upload' (navUpload, which stays the title of that page); also its tooltip and screen reader text. Shorter than navUpload where needed: five tabs share one row, and on a small phone with large text a label has room for about 7 characters (German „Upload“ instead of „Hochladen“, which was cut off; nav_labels_test.dart).
  ///
  /// In en, this message translates to:
  /// **'Upload'**
  String get navUploadTab;

  /// Tab in the bar at the bottom of a module; also its tooltip and screen reader text, and the title of the page it opens: the page for questions about the user's documents. Five tabs share one row, at most about 9 characters. A verb.
  ///
  /// In en, this message translates to:
  /// **'Ask'**
  String get navAsk;

  /// Tab in the bar at the bottom of a module; also its tooltip and screen reader text: lab values over time as charts (statistics). Five tabs share one row, at most about 9 characters. Does not suggest an assessment (not 'Trends'). Not the same word as the 30-day history of a routine (routine detail).
  ///
  /// In en, this message translates to:
  /// **'Values'**
  String get navSeries;

  /// Title of the page the tab 'Values' opens: lab values over time as charts. At most about 20 characters.
  ///
  /// In en, this message translates to:
  /// **'Values over time'**
  String get seriesTitle;

  /// Page 'Charts' without any series: title of the notice. At most about 30 characters.
  ///
  /// In en, this message translates to:
  /// **'No values over time yet'**
  String get seriesEmptyTitle;

  /// Page 'Charts' without any series: why it is empty. Comparison: the automatic one with the original; it also confirms a value that two AI models read the same. Checked by you: the entry was marked with 'Checked'. Prescriptions: the document type, never recipes; their values are doses.
  ///
  /// In en, this message translates to:
  /// **'Values appear here once they are in at least two documents with a date and are confirmed by the comparison or checked by you. Prescriptions do not count.'**
  String get seriesEmptyText;

  /// Page 'Charts': how many values a series has, in its row.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 value} other{{count} values}}'**
  String seriesCount(int count);

  /// Page 'Charts': the newest value of a series as printed with its unit, and its document date, in its row after the count.
  ///
  /// In en, this message translates to:
  /// **'latest {value} on {date}'**
  String seriesLatest(String value, String date);

  /// Page 'Charts' and the chart of a value: note at the end. The app never assesses values (no trend, no 'too high').
  ///
  /// In en, this message translates to:
  /// **'Only what is printed in your documents, without any assessment.'**
  String get seriesNoAssessment;

  /// Chart of a value: shown instead of the chart when fewer than two values are plain numbers (e.g. '<0,5', 'negative').
  ///
  /// In en, this message translates to:
  /// **'Not enough numbers for a chart. The values are listed below.'**
  String get seriesNoChart;

  /// Screen reader text of the chart of a value.
  ///
  /// In en, this message translates to:
  /// **'Chart of {name} with {count} values. The values are listed below.'**
  String seriesChartSemantics(String name, int count);

  /// Chart of a value: legend of the shaded band. Each point has the range of its own document.
  ///
  /// In en, this message translates to:
  /// **'Shaded: the reference range printed on each document'**
  String get seriesBandLegend;

  /// Chart of a value printed as a pair such as a blood pressure 135/85 mmHg: legend of the two lines.
  ///
  /// In en, this message translates to:
  /// **'Solid line: upper value, dashed line: lower value (e.g. 135/85)'**
  String get seriesPairLegend;

  /// Chart of a value: legend of the larger red dots, values the lab marked on the document (e.g. H or L).
  ///
  /// In en, this message translates to:
  /// **'Red dot: marked by the lab'**
  String get seriesFlagLegend;

  /// Chart of a value: heading of the list of all values, newest first.
  ///
  /// In en, this message translates to:
  /// **'Values'**
  String get seriesValues;

  /// Chart of a value: the reference range as printed, in the row of a value after its date.
  ///
  /// In en, this message translates to:
  /// **'reference {reference}'**
  String seriesReference(String reference);

  /// Chart of a value: the value converted into the unit of the series (only between prefixes, e.g. g/l to g/dl), in the row of a value printed in another unit.
  ///
  /// In en, this message translates to:
  /// **'converted: {value}'**
  String seriesConverted(String value);

  /// Chart of a value: screen reader text of the lab's mark next to a value, as printed.
  ///
  /// In en, this message translates to:
  /// **'Marked by the lab: {flag}'**
  String seriesFlag(String flag);

  /// Timeline: tooltip and screen reader text of the sort button in the app bar. It opens a menu with timelineSortDocumentDate and timelineSortImportedAt. At most about 20 characters.
  ///
  /// In en, this message translates to:
  /// **'Sort by'**
  String get timelineSortBy;

  /// Timeline, menu of the sort button: sort the entries by the date written on the document. Menu item, at most about 25 characters.
  ///
  /// In en, this message translates to:
  /// **'By document date'**
  String get timelineSortDocumentDate;

  /// Timeline, menu of the sort button: sort the entries by the day and time they were added to the app (uploaded, typed or spoken). Menu item, at most about 25 characters.
  ///
  /// In en, this message translates to:
  /// **'By date added'**
  String get timelineSortImportedAt;

  /// Timeline: tooltip and screen reader text of the arrow button in the app bar while the newest entries come first. In brackets what a tap does. At most about 40 characters.
  ///
  /// In en, this message translates to:
  /// **'Newest first (tap: oldest first)'**
  String get timelineOrderDescTooltip;

  /// Timeline: tooltip and screen reader text of the arrow button in the app bar while the oldest entries come first. In brackets what a tap does. At most about 40 characters.
  ///
  /// In en, this message translates to:
  /// **'Oldest first (tap: newest first)'**
  String get timelineOrderAscTooltip;

  /// Timeline: small line below the title in the app bar that says how the entries are sorted, e.g. 'Document date · newest first'. Wraps with large text; should fit in one line of about 35 characters.
  ///
  /// In en, this message translates to:
  /// **'{sort, select, documentDate{Document date} other{Date added}} · {order, select, desc{newest first} other{oldest first}}'**
  String timelineSortLine(String sort, String order);

  /// Timeline: button above the list. Opens the entries whose details the user should still check, one after another. Button, at most about 20 characters plus the number.
  ///
  /// In en, this message translates to:
  /// **'Check all ({count})'**
  String timelineReviewAll(int count);

  /// Timeline: button above the list, shown from 2 entries whose reading failed. Sends all of them to be read again. Button, at most about 25 characters plus the number.
  ///
  /// In en, this message translates to:
  /// **'Try all again ({count})'**
  String timelineRetryAll(int count);

  /// Timeline: button above the list while it shows the entries of all types; opens the sheet timelineFilterTitle. Also the first item of that sheet. At most about 15 characters.
  ///
  /// In en, this message translates to:
  /// **'All types'**
  String get timelineAllTypes;

  /// Timeline: title of the sheet with the types to choose from, e.g. Lab report or Prescription. After choosing one, the list shows only its entries.
  ///
  /// In en, this message translates to:
  /// **'Filter by type'**
  String get timelineFilterTitle;

  /// Timeline, sheet timelineFilterTitle: a type and how many entries of it there are.
  ///
  /// In en, this message translates to:
  /// **'{type} ({count})'**
  String timelineTypeCount(String type, int count);

  /// Timeline, screen reader only: button above the list that shows the name of the chosen type and a cross. It shows all entries again.
  ///
  /// In en, this message translates to:
  /// **'Remove filter “{type}”'**
  String timelineFilterRemove(String type);

  /// Timeline: message at the bottom after timelineRetryAll: how many failed entries are being read again.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 entry is being processed again.} other{{count} entries are being processed again.}}'**
  String timelineRetried(int count);

  /// Timeline: like timelineRetried, if sending them again stopped early, e.g. at the daily limit. The message of the error follows.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 entry is being processed again.} other{{count} entries are being processed again.}} {error}'**
  String timelineRetriedStopped(int count, String error);

  /// Timeline: line below the title of an entry whose reading failed, if the server gives no reason (older server). Red, at most two lines.
  ///
  /// In en, this message translates to:
  /// **'Reading didn\'t work.'**
  String get timelineFailedFallback;

  /// Timeline: line below the title of a read entry if no issuer (doctor, lab, hospital) was found on the document. At most about 25 characters.
  ///
  /// In en, this message translates to:
  /// **'Issuer unknown'**
  String get timelineIssuerUnknown;

  /// Timeline, when sorted by date added: line below the issuer with the day and time the entry was added to the app.
  ///
  /// In en, this message translates to:
  /// **'Added: {dateTime}'**
  String timelineImportedAt(String dateTime);

  /// Timeline: in place of the date of a read entry without a document date, in italics on the right of its title. Lower case, at most about 12 characters.
  ///
  /// In en, this message translates to:
  /// **'no date'**
  String get timelineNoDate;

  /// Timeline: header of the group at the top with the entries that are still being read or whose reading failed. At most about 25 characters.
  ///
  /// In en, this message translates to:
  /// **'Not ready yet'**
  String get timelineGroupNotReady;

  /// Timeline, sorted by document date: header of the group at the end with the entries without a document date. At most about 25 characters.
  ///
  /// In en, this message translates to:
  /// **'No date'**
  String get timelineGroupNoDate;

  /// Timeline: title below a large icon when the module has no entries yet.
  ///
  /// In en, this message translates to:
  /// **'No documents yet.'**
  String get timelineEmptyTitle;

  /// Timeline: explanation below timelineEmptyTitle.
  ///
  /// In en, this message translates to:
  /// **'Upload a photo, a PDF or a text. It will then show up here in the timeline.'**
  String get timelineEmptyText;

  /// Timeline: button below timelineEmptyText that opens the upload page. Button, at most about 25 characters.
  ///
  /// In en, this message translates to:
  /// **'Upload document'**
  String get timelineEmptyUpload;

  /// Entry view: title in the app bar while the entry is loading. App bar, at most about 20 characters.
  ///
  /// In en, this message translates to:
  /// **'Entry'**
  String get entryLoadingTitle;

  /// Entry view in the series of timelineReviewAll: small line below the title, which entry of how many it is.
  ///
  /// In en, this message translates to:
  /// **'{number} of {count}'**
  String entrySeriesPosition(int number, int count);

  /// Entry view: tooltip and screen reader text of the bin icon in the app bar. At most about 20 characters.
  ///
  /// In en, this message translates to:
  /// **'Delete entry'**
  String get entryDelete;

  /// Title of the dialog that asks before an entry is deleted, with the buttons commonCancel and commonDelete. At most about 25 characters.
  ///
  /// In en, this message translates to:
  /// **'Delete entry?'**
  String get entryDeleteTitle;

  /// Text of the dialog entryDeleteTitle: what deleting removes. 'Search data' are the sections of the text that questions are answered from.
  ///
  /// In en, this message translates to:
  /// **'The entry, its original file and its search data will be deleted for good.'**
  String get entryDeleteText;

  /// Entry view: message at the bottom after a changed value (type, date, issuer or a detail) was saved.
  ///
  /// In en, this message translates to:
  /// **'Change saved.'**
  String get entryMessageCorrected;

  /// Message at the bottom of the timeline after an entry was deleted.
  ///
  /// In en, this message translates to:
  /// **'Entry deleted.'**
  String get entryMessageDeleted;

  /// Message at the bottom of the timeline after commonSave kept a new entry right after its upload.
  ///
  /// In en, this message translates to:
  /// **'Saved.'**
  String get entryMessageSaved;

  /// Like entryMessageSaved, if marking the entry as checked at the same time failed. The message of the error follows.
  ///
  /// In en, this message translates to:
  /// **'Saved, but not marked as checked: {error}'**
  String entryMessageSavedNotReviewed(String error);

  /// Message at the bottom of the timeline after entryDiscard deleted a new entry right after its upload.
  ///
  /// In en, this message translates to:
  /// **'Discarded.'**
  String get entryMessageDiscarded;

  /// Entry view: message at the bottom after commonTryAgain sent an entry whose reading failed to be read again.
  ///
  /// In en, this message translates to:
  /// **'Processing again.'**
  String get entryMessageRetrying;

  /// Entry view: message at the bottom after entryMarkReviewed.
  ///
  /// In en, this message translates to:
  /// **'Marked as checked.'**
  String get entryMessageReviewed;

  /// Entry view: button in the bar at the bottom of an entry whose details the user should check; the user says they have checked them. In the series of timelineReviewAll next to entrySkip, half the width of the screen. Button, at most about 15 characters.
  ///
  /// In en, this message translates to:
  /// **'Checked'**
  String get entryMarkReviewed;

  /// Entry view in the series of timelineReviewAll: button at the bottom that goes on to the next entry without marking this one. Half the width of the screen, at most about 15 characters.
  ///
  /// In en, this message translates to:
  /// **'Skip'**
  String get entrySkip;

  /// Entry view right after an upload: button at the bottom next to commonSave that deletes the new entry at once. Half the width of the screen, at most about 15 characters.
  ///
  /// In en, this message translates to:
  /// **'Discard'**
  String get entryDiscard;

  /// Entry view right after an upload: note at the top. The pencil is the edit button next to each value; save and discard are the buttons commonSave and entryDiscard at the bottom.
  ///
  /// In en, this message translates to:
  /// **'Please check the details found and change them with the pencil if needed. Then save or discard.'**
  String get entryReviewNotice;

  /// Entry view of an entry that is still being read: text below statusEntryProcessing.
  ///
  /// In en, this message translates to:
  /// **'Reading takes about 20 to 60 seconds. You can close the app.'**
  String get entryProcessingText;

  /// Entry view of an entry whose reading failed, if the server gives no reason (older server).
  ///
  /// In en, this message translates to:
  /// **'The document couldn\'t be read.'**
  String get entryFailedFallback;

  /// Entry view: header of the first section with type, document date, issuer and when it was added. At most about 25 characters.
  ///
  /// In en, this message translates to:
  /// **'Document'**
  String get entrySectionDocument;

  /// Entry view: header of the section with the details read from the document (name, value, unit, e.g. a lab value). At most about 25 characters.
  ///
  /// In en, this message translates to:
  /// **'Details found'**
  String get entrySectionFacts;

  /// Entry view: header of the section with the whole text of the document. At most about 25 characters.
  ///
  /// In en, this message translates to:
  /// **'Full text'**
  String get entrySectionFullText;

  /// Entry view: name of the field with the kind of document (e.g. Lab report); also the label of the field in the dialog correctionType. At most about 20 characters.
  ///
  /// In en, this message translates to:
  /// **'Type'**
  String get entryFieldType;

  /// Entry view: name of the field with the date written on the document; also the title of the view that shows it in the original. At most about 20 characters.
  ///
  /// In en, this message translates to:
  /// **'Document date'**
  String get entryFieldDocumentDate;

  /// Entry view: name of the field with who issued the document (doctor, lab, hospital); also the label of the field in the dialog correctionIssuer and the title of the view that shows it in the original. At most about 20 characters.
  ///
  /// In en, this message translates to:
  /// **'Issued by'**
  String get entryFieldIssuer;

  /// Entry view: name of the field with the day and time the entry was added to the app (uploaded, typed or spoken). Cannot be changed. At most about 20 characters.
  ///
  /// In en, this message translates to:
  /// **'Added'**
  String get entryFieldImportedAt;

  /// Entry view: value of the document date or the issuer if none was found on the document. Lower case, at most about 20 characters.
  ///
  /// In en, this message translates to:
  /// **'not detected'**
  String get entryNotDetected;

  /// Entry view: value of the document date of a typed or spoken text without a date; the app took the day it was added.
  ///
  /// In en, this message translates to:
  /// **'{date} (date added)'**
  String entryImportDateValue(String date);

  /// Entry view: grey note below entryImportDateValue.
  ///
  /// In en, this message translates to:
  /// **'The text had no date. Added at {time}.'**
  String entryImportDateNote(String time);

  /// Entry view: in the section entrySectionFacts if no details were found on the document.
  ///
  /// In en, this message translates to:
  /// **'No details found.'**
  String get entryNoFacts;

  /// Entry view: heading above the details of one row of a table or card, e.g. one medicine of a plan, if the row has no date of its own. With a date the heading is the date.
  ///
  /// In en, this message translates to:
  /// **'Row {number}'**
  String entryRowTitle(int number);

  /// Entry view: small line below a detail whose date differs from the date of the document.
  ///
  /// In en, this message translates to:
  /// **'Date: {date}'**
  String entryOwnDate(String date);

  /// Entry view: small line above all details, if they have the same date and it differs from the date of the document, e.g. the day a blood sample was taken.
  ///
  /// In en, this message translates to:
  /// **'All details from {date}'**
  String entryOwnDateAll(String date);

  /// Entry view: heading above the details that belong to no field of this type of entry, below those that do.
  ///
  /// In en, this message translates to:
  /// **'More details'**
  String get entryMoreFacts;

  /// Entry view: one quiet line below the details with the names of the fields for which the document has no value. Not a warning, nothing has to be filled in.
  ///
  /// In en, this message translates to:
  /// **'Still empty: {fields}'**
  String entryEmptyFields(String fields);

  /// Entry view: note below a detail that is not from the document: the user added it. In the place of entryCorrected, also in entryCorrectedFound.
  ///
  /// In en, this message translates to:
  /// **'Added by you'**
  String get entryAdded;

  /// Entry view: small note below the full text. The prototype is this test version of the app.
  ///
  /// In en, this message translates to:
  /// **'The full text can\'t be changed in the prototype.'**
  String get entryFullTextNote;

  /// Entry view: note below a value the user changed, with what Lifelog detected at first.
  ///
  /// In en, this message translates to:
  /// **'{field, select, value{Value changed (detected: {recognized})} unit{Unit changed (detected: {recognized})} other{Changed (detected: {recognized})}}'**
  String entryCorrected(String field, String recognized);

  /// Entry view: like entryCorrected, if Lifelog detected nothing there at first.
  ///
  /// In en, this message translates to:
  /// **'{field, select, value{Value changed (nothing detected)} unit{Unit changed (nothing detected)} other{Changed (nothing detected)}}'**
  String entryCorrectedNothing(String field);

  /// Entry view: entryCorrected or entryCorrectedNothing when the changed value was found in the original file.
  ///
  /// In en, this message translates to:
  /// **'{hint} · found in original'**
  String entryCorrectedFound(String hint);

  /// Entry view: entryCorrected or entryCorrectedNothing when the changed value could not be found in the original file, once the user has marked the entry as checked. Before that the note stands alone, with statusNotFoundInOriginal on a line below it. Careful: not found does not mean wrong.
  ///
  /// In en, this message translates to:
  /// **'{hint} · not found in original'**
  String entryCorrectedNotFound(String hint);

  /// Entry view: tooltip and screen reader text of the pencil next to entryFieldType; also the title of the dialog that changes it. At most about 25 characters.
  ///
  /// In en, this message translates to:
  /// **'Change type'**
  String get correctionType;

  /// Entry view: tooltip and screen reader text of the pencil next to entryFieldDocumentDate. At most about 30 characters.
  ///
  /// In en, this message translates to:
  /// **'Change document date'**
  String get correctionDocumentDate;

  /// Entry view: tooltip and screen reader text of the pencil next to entryFieldIssuer; also the title of the dialog that changes it. At most about 25 characters.
  ///
  /// In en, this message translates to:
  /// **'Change issuer'**
  String get correctionIssuer;

  /// Entry view: tooltip and screen reader text of the pencil next to a detail; also the title of the dialog that changes its value and unit.
  ///
  /// In en, this message translates to:
  /// **'Change {name}'**
  String correctionFact(String name);

  /// Entry view, card of the original file: the kind of file, after its size ('340 KB · PDF'). At most about 10 characters.
  ///
  /// In en, this message translates to:
  /// **'PDF'**
  String get entryFileKindPdf;

  /// Entry view, card of the original file: the kind of file of a typed or spoken text, after its size. At most about 10 characters.
  ///
  /// In en, this message translates to:
  /// **'Text'**
  String get entryFileKindText;

  /// Entry view, card of the original file: the kind of file of a photo or other image, after its size. At most about 10 characters.
  ///
  /// In en, this message translates to:
  /// **'Photo'**
  String get entryFileKindImage;

  /// Entry view, card of the original file: the line below the file name.
  ///
  /// In en, this message translates to:
  /// **'{size} · {kind}'**
  String entryFileLine(String size, String kind);

  /// Entry view, card of the original file: in place of the preview of a photo that could not be loaded.
  ///
  /// In en, this message translates to:
  /// **'The original file couldn\'t be loaded.'**
  String get entryFileLoadFailed;

  /// Entry view, card of the original file: button that shows the original file (photo, PDF or text) on its own page. Button, at most about 25 characters.
  ///
  /// In en, this message translates to:
  /// **'Open original'**
  String get entryOpenOriginal;

  /// Entry view, summary of the automatic comparison at the top: Lifelog has not compared the values with the original (the reason is in the line below). Neutral, not an error. Never use the word for the user's own check (entryMarkReviewed) for the automatic comparison: an entry can be checked by the user and not compared.
  ///
  /// In en, this message translates to:
  /// **'Not compared with the original'**
  String get verificationNotChecked;

  /// Entry view, summary of the comparison: the entry has no date, issuer or details found that could be looked for in the original.
  ///
  /// In en, this message translates to:
  /// **'No values to compare'**
  String get verificationNoValues;

  /// Entry view, summary of the comparison: every value (document date, issuer, details found) was found in the original file.
  ///
  /// In en, this message translates to:
  /// **'{total, plural, =1{The value was found in the original} other{All {total} values found in the original}}'**
  String verificationAllFound(int total);

  /// Entry view, summary of the comparison: some values were not found in the original file. Careful wording: not found does not mean wrong.
  ///
  /// In en, this message translates to:
  /// **'{total, plural, =1{{found} of {total} value found in the original} other{{found} of {total} values found in the original}}'**
  String verificationSomeFound(int found, int total);

  /// Entry view, summary of the comparison: verificationSomeFound with the share the backend computed.
  ///
  /// In en, this message translates to:
  /// **'{sentence} ({percent})'**
  String verificationWithPercent(String sentence, String percent);

  /// Entry view, summary of the comparison: line below the title (verificationSomeFound). These values were not found in the original, but two different AI models read exactly the same; they come on top of the values found. Never say that they were found, confirmed or correct.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 more value read the same by two AI models} other{{count} more values read the same by two AI models}}'**
  String verificationModelCount(int count);

  /// Entry view: neutral grey line below a value that was not found in the original but read the same by two different AI models. Not a warning, and it must not mention the original. At most about 45 characters.
  ///
  /// In en, this message translates to:
  /// **'Read the same by two AI models'**
  String get verificationModelLabel;

  /// Entry view, line below the headline of the summary, with a check icon: the user marked the entry as checked (entryMarkReviewed) on this day. Only what the user did, not the automatic comparison.
  ///
  /// In en, this message translates to:
  /// **'Checked by you on {date}'**
  String verificationReviewedAt(String date);

  /// Entry view: neutral grey line below a value that was not found in the original, once the user has marked the entry as checked. Before that it is statusNotFoundInOriginal, which asks for a check. Not a warning.
  ///
  /// In en, this message translates to:
  /// **'Not found in original'**
  String get verificationNotFoundReviewed;

  /// Like verificationNotFoundReviewed, for a detail with a date of its own. Before the user has marked the entry as checked it is statusNotFoundWithDate.
  ///
  /// In en, this message translates to:
  /// **'Value or date not found in the original'**
  String get verificationNotFoundWithDateReviewed;

  /// Entry view: red line below a value that was found in the original, but that a second AI model read differently or not at all; shown until the user marks the entry as checked. Also the title of its paragraph in the explanation of the comparison. Same form as statusNotFoundInOriginal.
  ///
  /// In en, this message translates to:
  /// **'Please check: not read the same by two AI models'**
  String get verificationReadDifferentlyLabel;

  /// Entry view, sentence in the summary while the entry waits for the user's check: the second AI model found values the first one did not.
  ///
  /// In en, this message translates to:
  /// **'A second AI model read more values. Please compare with the original to see if something is missing.'**
  String get reviewReasonMoreValues;

  /// Entry view, sentence in the summary while the entry waits for the user's check: a photo or scan that no second AI model has read.
  ///
  /// In en, this message translates to:
  /// **'For photos and scans, please compare the values with the original yourself.'**
  String get reviewReasonNoSecondReading;

  /// Entry view, sentence in the summary while the entry waits for the user's check: the automatic comparison ran before it became stricter.
  ///
  /// In en, this message translates to:
  /// **'This entry was compared using older rules. Please compare the values with the original.'**
  String get reviewReasonOlderCheck;

  /// Entry view, sentence in the summary while the entry waits for the user's check: nothing was recognized in the file.
  ///
  /// In en, this message translates to:
  /// **'No details were found. Please compare with the original.'**
  String get reviewReasonNothingRecognized;

  /// Entry view, last sentence in the summary while the entry waits for the user's check; it follows the reason why the values were not compared automatically (verificationReason texts).
  ///
  /// In en, this message translates to:
  /// **'Please compare the values with the original yourself.'**
  String get reviewReasonNotChecked;

  /// Entry view, sentence in the summary while the entry waits for the user's check and the app does not know why (an older or a newer server).
  ///
  /// In en, this message translates to:
  /// **'Please compare the values with the original.'**
  String get reviewReasonGeneral;

  /// Entry view, second line of the summary of the comparison: what Lifelog compared against, and how many values the user changed.
  ///
  /// In en, this message translates to:
  /// **'{source} · {count, plural, =1{1 value changed} other{{count} values changed}}'**
  String verificationSourceCorrected(String source, int count);

  /// Entry view, second line of the summary of the comparison: the values were looked for in the text stored inside the PDF.
  ///
  /// In en, this message translates to:
  /// **'Compared with the PDF\'s text layer'**
  String get verificationSourcePdfText;

  /// Entry view, second line of the summary of the comparison: the PDF is a scan; its text was read with text recognition (OCR).
  ///
  /// In en, this message translates to:
  /// **'Compared using text recognition in the scanned PDF'**
  String get verificationSourceOcrPdf;

  /// Entry view, second line of the summary of the comparison: the text of the photo was read with text recognition (OCR).
  ///
  /// In en, this message translates to:
  /// **'Compared using text recognition in the photo'**
  String get verificationSourceOcrPhoto;

  /// Entry view, second line of the summary of the comparison: text recognition (OCR) for a file that is neither PDF nor photo.
  ///
  /// In en, this message translates to:
  /// **'Compared using text recognition'**
  String get verificationSourceOcr;

  /// Entry view, second line of the summary of the comparison: the entry is a typed or spoken text, and the values were looked for in it.
  ///
  /// In en, this message translates to:
  /// **'Compared with the typed text'**
  String get verificationSourceText;

  /// Entry view, second line of the summary of the comparison: some pages of the PDF had a text layer, others were read with text recognition.
  ///
  /// In en, this message translates to:
  /// **'Compared with text layer and text recognition in the PDF'**
  String get verificationSourceMixed;

  /// Entry view, second line of the summary of the comparison: the backend did not say how it read the original.
  ///
  /// In en, this message translates to:
  /// **'Compared with the original'**
  String get verificationSourceUnknown;

  /// Entry view, second line of verificationNotChecked: the server has no text recognition. Neutral, not an error.
  ///
  /// In en, this message translates to:
  /// **'The automatic comparison isn\'t set up on this server.'**
  String get verificationReasonOcrUnavailable;

  /// Entry view, second line of verificationNotChecked: reading the original for the comparison failed.
  ///
  /// In en, this message translates to:
  /// **'The original couldn\'t be read for the comparison.'**
  String get verificationReasonOcrFailed;

  /// Entry view, second line of verificationNotChecked: the comparison cannot read this kind of file.
  ///
  /// In en, this message translates to:
  /// **'This file type can\'t be compared automatically.'**
  String get verificationReasonUnsupportedFileType;

  /// Entry view, second line of verificationNotChecked: long PDFs are not compared.
  ///
  /// In en, this message translates to:
  /// **'The PDF has more than 10 pages, so it isn\'t compared automatically.'**
  String get verificationReasonTooManyPages;

  /// Entry view, second line of verificationNotChecked: the photo is too large for text recognition.
  ///
  /// In en, this message translates to:
  /// **'The image is too large for the automatic comparison.'**
  String get verificationReasonImageTooLarge;

  /// Entry view, second line of verificationNotChecked: the original has no text that could be read, e.g. a photo of a vaccination card.
  ///
  /// In en, this message translates to:
  /// **'No readable text was found in the original.'**
  String get verificationReasonNoText;

  /// Entry view, second line of verificationNotChecked: the comparison has not run, or the backend gave a reason the app does not know.
  ///
  /// In en, this message translates to:
  /// **'This entry hasn\'t been compared automatically yet.'**
  String get verificationReasonNotRun;

  /// Entry view: tooltip and screen reader label of the info button next to the summary of the comparison; it opens the explanation.
  ///
  /// In en, this message translates to:
  /// **'What does the comparison mean?'**
  String get verificationExplanationTooltip;

  /// Explanation of the comparison (bottom sheet): title.
  ///
  /// In en, this message translates to:
  /// **'How Lifelog compares the values'**
  String get verificationExplanationTitle;

  /// Explanation of the comparison: how the second reading works.
  ///
  /// In en, this message translates to:
  /// **'Lifelog reads the original a second time, separately from the analysis: the text layer of a PDF, text recognition for photos and scans, and typed text as it is. Then it looks for the document date, the issuer and each detail found in it.'**
  String get verificationExplanationIntro;

  /// Explanation of the comparison: what a value without a mark means. Title of a short paragraph.
  ///
  /// In en, this message translates to:
  /// **'No mark: found in original'**
  String get verificationFoundLabel;

  /// Explanation of the comparison: text below verificationFoundLabel.
  ///
  /// In en, this message translates to:
  /// **'The value is in the original just like this.'**
  String get verificationFoundText;

  /// Explanation of the comparison: text below statusNotFoundInOriginal. Careful wording: not found does not mean wrong.
  ///
  /// In en, this message translates to:
  /// **'The value couldn\'t be found in the original. That doesn\'t mean it is wrong, for example with a blurry photo or a unit read differently. Compare it with the original and change it if needed.'**
  String get verificationNotFoundText;

  /// Explanation of the comparison: text below statusNotFoundWithDate. Careful wording: not found does not mean wrong.
  ///
  /// In en, this message translates to:
  /// **'This value has a date of its own, and one of the two couldn\'t be found in the original. Compare both with the original.'**
  String get verificationNotFoundWithDateText;

  /// Explanation of the comparison: text below verificationReadDifferentlyLabel; only shown if the entry has such a value. Careful wording: it does not say which reading is right, nor how the value was found (text recognition, or the text layer of a page in a PDF).
  ///
  /// In en, this message translates to:
  /// **'The value was found in the original, but a second AI model read it differently or didn\'t read it. Compare it with the original and change it if needed.'**
  String get verificationReadDifferentlyText;

  /// Explanation of the comparison: what the grey line verificationModelLabel means. Title of a short paragraph; only shown if the entry has such values.
  ///
  /// In en, this message translates to:
  /// **'Grey: read the same by two AI models'**
  String get verificationModelTitle;

  /// Explanation of the comparison: text below verificationModelTitle. Careful wording: it supports the value but does not prove it.
  ///
  /// In en, this message translates to:
  /// **'Text recognition didn\'t find the value in the original, but two different AI models read exactly this value. That supports the value, but it isn\'t a match in the original.'**
  String get verificationModelText;

  /// Explanation of the comparison: what happens after the user changes a value.
  ///
  /// In en, this message translates to:
  /// **'After a change, Lifelog looks for the new value in the original. Type and date added are not compared.'**
  String get verificationAfterCorrection;

  /// Explanation of the comparison: the app gives no medical assessment.
  ///
  /// In en, this message translates to:
  /// **'The comparison says nothing about whether a value is medically fine.'**
  String get verificationNotMedical;

  /// Entry view: screen reader hint of a value with a known place in the original file; a double tap shows that place.
  ///
  /// In en, this message translates to:
  /// **'Show in original'**
  String get verificationShowInOriginal;

  /// Explanation of the comparison, small line at the end: the program that read the original.
  ///
  /// In en, this message translates to:
  /// **'Program: {engine}'**
  String verificationEngine(String engine);

  /// Explanation of the comparison, small line at the end: when the comparison ran.
  ///
  /// In en, this message translates to:
  /// **'Compared: {dateTime}'**
  String verificationCheckedAt(String dateTime);

  /// Explanation of the comparison, small line at the end: verificationEngine and verificationCheckedAt together.
  ///
  /// In en, this message translates to:
  /// **'Program: {engine} · Compared: {dateTime}'**
  String verificationEngineCheckedAt(String engine, String dateTime);

  /// Dialog correctionType: the type in the list that Lifelog detected at first, if the user changed the type before.
  ///
  /// In en, this message translates to:
  /// **'{type} (detected)'**
  String correctionDetected(String type);

  /// Choice after correctionDocumentDate (bottom sheet): opens the date picker.
  ///
  /// In en, this message translates to:
  /// **'Choose date'**
  String get correctionPickDate;

  /// Choice after correctionDocumentDate: the entry gets no document date.
  ///
  /// In en, this message translates to:
  /// **'Remove date'**
  String get correctionRemoveDate;

  /// Choice after correctionDocumentDate: back to the date Lifelog detected at first.
  ///
  /// In en, this message translates to:
  /// **'Restore detected date: {date}'**
  String correctionRestoreDate(String date);

  /// Choice after correctionDocumentDate: like correctionRestoreDate, if Lifelog detected no date at first.
  ///
  /// In en, this message translates to:
  /// **'Restore detected date: no date'**
  String get correctionRestoreNoDate;

  /// Date picker after correctionPickDate: its title.
  ///
  /// In en, this message translates to:
  /// **'Choose document date'**
  String get correctionPickDocumentDate;

  /// Dialog correctionIssuer: help below the text field.
  ///
  /// In en, this message translates to:
  /// **'Leave empty to remove the issuer.'**
  String get correctionIssuerHelp;

  /// Dialog correctionFact: label of the text field for the value of a detail found.
  ///
  /// In en, this message translates to:
  /// **'Value'**
  String get correctionValue;

  /// Dialog correctionFact: label of the text field for the unit of a detail found.
  ///
  /// In en, this message translates to:
  /// **'Unit'**
  String get correctionUnit;

  /// Dialog correctionFact: help below the value field. The example is how a value is written on a document in this language.
  ///
  /// In en, this message translates to:
  /// **'Exactly as on the document, e.g. “<0.5”.'**
  String get correctionValueHelp;

  /// Dialog correctionFact: help below the unit field.
  ///
  /// In en, this message translates to:
  /// **'Leave empty if there is no unit.'**
  String get correctionUnitHelp;

  /// Dialog correctionIssuer: tooltip of the button that empties the text field.
  ///
  /// In en, this message translates to:
  /// **'Clear issuer'**
  String get correctionClearIssuer;

  /// Dialog correctionFact: tooltip of the button that empties the value field.
  ///
  /// In en, this message translates to:
  /// **'Clear value'**
  String get correctionClearValue;

  /// Dialog correctionFact: tooltip of the button that empties the unit field.
  ///
  /// In en, this message translates to:
  /// **'Clear unit'**
  String get correctionClearUnit;

  /// Correction dialogs: button below a field the user changed before; puts back what Lifelog detected at first.
  ///
  /// In en, this message translates to:
  /// **'Use detected value: {value}'**
  String correctionUseDetected(String value);

  /// Correction dialogs: like correctionUseDetected, if Lifelog detected nothing there.
  ///
  /// In en, this message translates to:
  /// **'Use detected value: empty'**
  String get correctionUseDetectedEmpty;

  /// Timeline: message at the bottom after the series of timelineReviewAll ends: how many entries were marked as checked and how many skipped.
  ///
  /// In en, this message translates to:
  /// **'{reviewed, plural, =1{1 entry checked} other{{reviewed} entries checked}}, {skipped} skipped.'**
  String reviewSeriesResult(int reviewed, int skipped);

  /// Upload page: privacy notice in a card at the top, always shown. Says where documents and voice notes go. 'Google Gemini' is a product name, never translated. The privacy notice is the item consentPrivacyNotice in the settings; Settings is settingsTitle.
  ///
  /// In en, this message translates to:
  /// **'Documents and voice notes are sent to Google Gemini to be read, photos and scans also to Claude from Anthropic as a check (paid version of both). More about this in the privacy notice under Settings.'**
  String get uploadCloudNotice;

  /// Upload page: first button, opens the camera. Button, at most about 25 characters.
  ///
  /// In en, this message translates to:
  /// **'Take photo'**
  String get uploadTakePhoto;

  /// Upload page: button that opens the phone's photo gallery to choose one or more pictures of documents. Button, at most about 25 characters.
  ///
  /// In en, this message translates to:
  /// **'Choose photos'**
  String get uploadChoosePhotos;

  /// Upload page: button that opens the phone's files to choose one or more PDF files. Button, at most about 25 characters.
  ///
  /// In en, this message translates to:
  /// **'Choose PDFs'**
  String get uploadChoosePdfs;

  /// Upload page: button that opens a field to type, paste or dictate the content of a document instead of a photo. Button, at most about 25 characters. uploadAllowedWithDictation names this button; keep both the same.
  ///
  /// In en, this message translates to:
  /// **'Type text'**
  String get uploadTypeText;

  /// Upload page: small line below the buttons, when voice notes do not work right now. The file types are names, never translated. '10 MB' and '100,000' are limits of the server; keep the numbers, written as numbers are written in this language.
  ///
  /// In en, this message translates to:
  /// **'You can add JPEG, PNG, HEIC, WebP and PDF up to 10 MB, or text up to 100,000 characters.'**
  String get uploadAllowed;

  /// Upload page: like uploadAllowed, when voice notes work: the second sentence says that the text can also be spoken after tapping the button uploadTypeText (quoted with its exact text). '5 minutes' is the longest recording; keep the number.
  ///
  /// In en, this message translates to:
  /// **'You can add JPEG, PNG, HEIC, WebP and PDF up to 10 MB, or text up to 100,000 characters. Under “Type text” you can also dictate the text (up to 5 minutes).'**
  String get uploadAllowedWithDictation;

  /// Upload page: next to a spinner while the gallery makes the chosen pictures smaller, which takes a while for many photos.
  ///
  /// In en, this message translates to:
  /// **'Preparing photos …'**
  String get uploadPreparingPhotos;

  /// Upload page, after uploadTypeText: label of the large text field for the content of a document. At most about 25 characters.
  ///
  /// In en, this message translates to:
  /// **'Document text'**
  String get uploadTextLabel;

  /// Upload page: grey hint inside the empty field uploadTextLabel, when voice notes do not work right now.
  ///
  /// In en, this message translates to:
  /// **'Type or paste the document\'s text'**
  String get uploadTextHint;

  /// Upload page: grey hint inside the empty field uploadTextLabel, when the text can also be spoken (microphone button in the field).
  ///
  /// In en, this message translates to:
  /// **'Type, paste or dictate the document\'s text'**
  String get uploadTextHintDictation;

  /// Upload page: tooltip and screen reader text of the microphone button in the text field. Starts a recording that is turned into text.
  ///
  /// In en, this message translates to:
  /// **'Record voice note'**
  String get uploadRecordVoiceNote;

  /// Upload page: small grey line below the text field when the server can't turn speech into text right now. uploadCheckAgain is next to it.
  ///
  /// In en, this message translates to:
  /// **'Voice notes aren\'t available right now.'**
  String get uploadSpeechUnavailable;

  /// Upload page: text button next to uploadSpeechUnavailable; asks the server again whether voice notes work. Button, at most about 15 characters.
  ///
  /// In en, this message translates to:
  /// **'Check again'**
  String get uploadCheckAgain;

  /// Upload page: main button in the bar below the text field; sends the typed text, which then opens as a new entry. Button, at most about 15 characters.
  ///
  /// In en, this message translates to:
  /// **'Add'**
  String get uploadImport;

  /// Upload page, list of chosen files: tooltip and screen reader text of the X next to a file; takes it out of the list (nothing was sent yet).
  ///
  /// In en, this message translates to:
  /// **'Remove file'**
  String get uploadRemoveFile;

  /// Upload page, below the list of chosen files: button that opens the camera to add one more photo. Three buttons share a row and wrap; at most about 20 characters.
  ///
  /// In en, this message translates to:
  /// **'Another photo'**
  String get uploadAnotherPhoto;

  /// Upload page, below the list of chosen files: button that opens the gallery to add more pictures. Three buttons share a row and wrap; at most about 20 characters.
  ///
  /// In en, this message translates to:
  /// **'Add photos'**
  String get uploadAddPhotos;

  /// Upload page, below the list of chosen files: button that adds more PDF files. Three buttons share a row and wrap; at most about 20 characters.
  ///
  /// In en, this message translates to:
  /// **'Add PDFs'**
  String get uploadAddPdfs;

  /// Upload page, below the list of chosen files: main button that sends all of them. Button, at most about 20 characters plus the number.
  ///
  /// In en, this message translates to:
  /// **'Upload ({count})'**
  String uploadSelection(int count);

  /// Upload page, below the list of chosen files: text button that empties the list without asking (nothing was sent yet). Button, at most about 20 characters.
  ///
  /// In en, this message translates to:
  /// **'Discard all'**
  String get uploadDiscardAll;

  /// Upload page: card below the list of chosen files from 50 files on. How long the server will take to read them, and that the app must stay open while it sends them (reading on the server goes on without the app). Only one branch, because count is always 50 or more; add branches if this language needs them.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, other{{count} files: Reading takes about {from} to {to} minutes. The app has to stay open while they are sent; reading goes on on the server.}}'**
  String uploadLongBatch(int count, int from, int to);

  /// Upload page: title of the card while the chosen files are sent one after another, above a progress bar. 'Sent' only: the server reads them later.
  ///
  /// In en, this message translates to:
  /// **'{sent} of {total} sent'**
  String uploadProgress(int sent, int total);

  /// Upload page: title of the card once every chosen file has been sent. 0: none was new or possible (the lines below say why).
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{No new file sent.} =1{1 file sent. It is now being read in the background. You can follow it in the timeline.} other{{count} files sent. They are now being read in the background. You can follow them in the timeline.}}'**
  String uploadDone(int count);

  /// Upload page, card after sending several files to an older server that read them at once: asks to check what was read.
  ///
  /// In en, this message translates to:
  /// **'Please check the new entries in the timeline.'**
  String get uploadCheckNewEntries;

  /// Upload page, card after sending: text button that switches to the timeline. Button, at most about 20 characters.
  ///
  /// In en, this message translates to:
  /// **'Go to timeline'**
  String get uploadGoToTimeline;

  /// Upload page, card after sending: small heading above the lines of files that were uploaded before and so were not added again (not an error).
  ///
  /// In en, this message translates to:
  /// **'{count} already uploaded'**
  String uploadDuplicates(int count);

  /// Upload page, card after sending: small heading above the lines of files that could not be uploaded, each with the reason.
  ///
  /// In en, this message translates to:
  /// **'{count} not possible'**
  String uploadNotPossible(int count);

  /// Upload page: text button below a file or text that was uploaded before; opens the entry that already exists. Button, at most about 25 characters.
  ///
  /// In en, this message translates to:
  /// **'Open existing entry'**
  String get uploadOpenExisting;

  /// Upload page: below a calm animation while a typed text is being read on the server. Two lines.
  ///
  /// In en, this message translates to:
  /// **'The document is being read.\nThis can take up to a minute.'**
  String get uploadProcessing;

  /// Upload page, screen reader only: the calm animation above uploadProcessing while a typed text is being read on the server. Never shown as text.
  ///
  /// In en, this message translates to:
  /// **'Document is being read'**
  String get uploadReadingDocument;

  /// Upload page: card above the text field after a voice note was turned into text. The text is a machine's guess and must be checked before saving.
  ///
  /// In en, this message translates to:
  /// **'Text recognized from your voice note. Please check it and change it if needed before you save.'**
  String get uploadTranscriptNotice;

  /// Upload page: bold second line of the card uploadTranscriptNotice; numbers and units are highlighted in the field.
  ///
  /// In en, this message translates to:
  /// **'Numbers and units are marked. Please check them especially carefully.'**
  String get uploadTranscriptNumbers;

  /// Upload page, card after sending, below uploadNotPossible: one line per file that could not be uploaded, with the reason.
  ///
  /// In en, this message translates to:
  /// **'Not possible: {fileName} – {reason}'**
  String uploadNoticeNotPossible(String fileName, String reason);

  /// Upload page: the reason in uploadNoticeNotPossible when a chosen file was deleted (or the phone cleared the app's copy) before it could be sent. A short phrase, lower case, no full stop.
  ///
  /// In en, this message translates to:
  /// **'file no longer there'**
  String get uploadReasonFileMissing;

  /// Upload page: the reason in uploadNoticeNotPossible when a file is larger than the server accepts. A short phrase, lower case, no full stop. '10 MB' is the limit of the server; keep the number.
  ///
  /// In en, this message translates to:
  /// **'larger than 10 MB'**
  String get uploadReasonTooLarge;

  /// Upload page: the reason in uploadNoticeNotPossible when the app could not keep its own copy of the file on the phone until sending (e.g. the phone's storage is full). A short phrase, lower case, no full stop.
  ///
  /// In en, this message translates to:
  /// **'couldn\'t be stored on the phone'**
  String get uploadReasonNotStored;

  /// Upload page, card after sending, below uploadDuplicates: a file that was uploaded before and has been read; uploadOpenExisting follows. Not an error.
  ///
  /// In en, this message translates to:
  /// **'{fileName}: already uploaded'**
  String uploadNoticeDuplicate(String fileName);

  /// Upload page, card after sending, below uploadDuplicates: a file that was uploaded before and is still being read on the server.
  ///
  /// In en, this message translates to:
  /// **'{fileName}: already uploaded, still being processed'**
  String uploadNoticeDuplicateProcessing(String fileName);

  /// Upload page, card after sending, below uploadDuplicates: a file that was uploaded before but could not be read; it can be sent to be read again from its row in the timeline.
  ///
  /// In en, this message translates to:
  /// **'{fileName}: already uploaded, failed – try again in the timeline'**
  String uploadNoticeDuplicateFailed(String fileName);

  /// Upload page, a line on the card of the files being sent: files were waiting on the phone to be sent, but the list that names them cannot be read any more, so they were deleted without being sent. Their names are not known.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{The list of waiting files was damaged. 1 file wasn\'t sent. Please choose it again.} other{The list of waiting files was damaged. {count} files weren\'t sent. Please choose them again.}}'**
  String uploadNoticeListLost(int count);

  /// Upload page, voice note: one line below the running time while the microphone records. The 5 is the fixed limit of a recording (maxRecordingSeconds in the code); a test checks it. Keep the middle dot or use the separator usual in your language.
  ///
  /// In en, this message translates to:
  /// **'Recording · at most 5 minutes'**
  String get voiceRecordingLimit;

  /// Upload page, voice note: the same line as voiceRecordingLimit for the moment before the microphone is ready. Short.
  ///
  /// In en, this message translates to:
  /// **'Starting recording …'**
  String get voiceStarting;

  /// Upload page, voice note: button that ends the recording and sends it to be turned into text. One short word.
  ///
  /// In en, this message translates to:
  /// **'Stop'**
  String get voiceStop;

  /// Upload page, voice note: button after a failed attempt to turn the recording into text; deletes the recording and closes the voice note. Next to commonTryAgain. One short word.
  ///
  /// In en, this message translates to:
  /// **'Discard'**
  String get voiceDiscard;

  /// Upload page, voice note: two lines below a progress indicator while the server turns the recording into text. Keep the line break.
  ///
  /// In en, this message translates to:
  /// **'Your voice note is being turned into text.\nThis can take up to two minutes.'**
  String get voiceTranscribing;

  /// Upload page, voice note: screen reader label of the pulsing microphone while it records. Short.
  ///
  /// In en, this message translates to:
  /// **'Recording'**
  String get voiceRecording;

  /// Ask page: label of the text field for the question. Short.
  ///
  /// In en, this message translates to:
  /// **'Your question'**
  String get questionLabel;

  /// Ask page: example inside the empty question field. A typical question about a lab value; one line on a phone if possible.
  ///
  /// In en, this message translates to:
  /// **'e.g. What was my hemoglobin level in October?'**
  String get questionHint;

  /// Ask page: tooltip and screen reader text of the send icon at the end of the question field. Short.
  ///
  /// In en, this message translates to:
  /// **'Send question'**
  String get questionSend;

  /// Ask page: small text below the field before the first question. The app gives no medical advice; it only shows what the documents say.
  ///
  /// In en, this message translates to:
  /// **'The answer is based only on the documents you uploaded and names the passages it comes from.'**
  String get questionIntro;

  /// Ask page: the question asked last, as a title above the answer, in the quotation marks of the language.
  ///
  /// In en, this message translates to:
  /// **'“{question}”'**
  String questionAsked(String question);

  /// Ask page: one line above a placeholder of the answer while the server searches and answers. Short.
  ///
  /// In en, this message translates to:
  /// **'Searching your documents …'**
  String get questionSearching;

  /// Ask page: the whole answer when the server finds nothing that fits the question (found: false). The app's own fixed sentence, shown instead of the server's text, without sources. The assistant speaks in the first person.
  ///
  /// In en, this message translates to:
  /// **'I can\'t find anything about that in your documents.'**
  String get questionNotFound;

  /// Ask page: heading above the numbered sources of an answer, the passages of the documents the answer comes from. Not the issuer of a document. One word.
  ///
  /// In en, this message translates to:
  /// **'Sources'**
  String get questionSources;

  /// Ask page: screen reader text of a reference like [1] in the answer text; a tap opens the source with that number below the answer.
  ///
  /// In en, this message translates to:
  /// **'Show source {number}'**
  String questionShowSource(int number);

  /// Ask page, a source: in place of the document date when the document has none; after the type, e.g. 'Lab report · no date'. Lower case inside the row.
  ///
  /// In en, this message translates to:
  /// **'no date'**
  String get questionNoDate;

  /// Ask page, a source: in place of the issuer (who issued the document, e.g. a lab or a practice) when it is not known. Not a source of the answer.
  ///
  /// In en, this message translates to:
  /// **'Issuer unknown'**
  String get questionIssuerUnknown;

  /// Ask page: screen reader text of the row of one source, read instead of its single texts. A double tap opens the entry.
  ///
  /// In en, this message translates to:
  /// **'Source {number}: {type}, {date}, {issuer}'**
  String questionSourceLabel(
    int number,
    String type,
    String date,
    String issuer,
  );

  /// Ask page: screen reader hint of a source row, what a double tap does: it opens the entry of the document. Short.
  ///
  /// In en, this message translates to:
  /// **'Open entry'**
  String get questionOpenEntry;

  /// Ask page: screen reader text of the arrow button of a source while its text is hidden. Names the number, so that the buttons of several sources differ.
  ///
  /// In en, this message translates to:
  /// **'Show passage of source {number}'**
  String questionShowPassageOf(int number);

  /// Ask page: screen reader text of the arrow button of a source while its text is shown.
  ///
  /// In en, this message translates to:
  /// **'Hide passage of source {number}'**
  String questionHidePassageOf(int number);

  /// Ask page: tooltip of the arrow button of a source while its text is hidden. Short.
  ///
  /// In en, this message translates to:
  /// **'Show passage'**
  String get questionShowPassage;

  /// Ask page: tooltip of the arrow button of a source while its text is shown. Short.
  ///
  /// In en, this message translates to:
  /// **'Hide passage'**
  String get questionHidePassage;

  /// Ask page: screen reader text of the progress indicator while the full text of a source loads. Short.
  ///
  /// In en, this message translates to:
  /// **'Loading text'**
  String get questionLoadingText;

  /// Ask page, an opened source: the passage of the document the answer is based on, in the quotation marks of the language. Shown when the full text can't be loaded or the passage isn't found in it.
  ///
  /// In en, this message translates to:
  /// **'“{excerpt}”'**
  String questionExcerpt(String excerpt);

  /// Ask page, an opened source: one small line above the passage when the entry was deleted after the answer. No button follows.
  ///
  /// In en, this message translates to:
  /// **'This entry no longer exists.'**
  String get questionEntryGone;

  /// Ask page, an opened source: one small line above the passage when the full text of the entry can't be loaded; commonTryAgain follows on the same row.
  ///
  /// In en, this message translates to:
  /// **'The full text can\'t be loaded right now.'**
  String get questionTextUnavailable;

  /// Original and place in original: shown instead of a photo the phone can't decode (e.g. HEIC on an older phone).
  ///
  /// In en, this message translates to:
  /// **'This image can\'t be shown on this device.'**
  String get originalImageUnavailable;

  /// Original: shown instead of a file the app can't display.
  ///
  /// In en, this message translates to:
  /// **'This file type ({mimeType}) can\'t be shown.'**
  String originalTypeUnavailable(String mimeType);

  /// Original of a text import: shown when the stored text has no characters.
  ///
  /// In en, this message translates to:
  /// **'The text file is empty.'**
  String get originalTextEmpty;

  /// Place in original: tooltip of the icon in the title bar, and button below originalLocationUnavailable or originalImageUnavailable. Opens the whole original file, not only the place of the value. Short.
  ///
  /// In en, this message translates to:
  /// **'Open full original'**
  String get originalOpenWhole;

  /// Place in original: screen reader text of the page or text with the place of a value marked.
  ///
  /// In en, this message translates to:
  /// **'Place in original: {value}'**
  String originalLocationLabel(String value);

  /// Place in original: bar at the bottom when a value was found in several places of the original; between two arrow buttons, followed by ' · ' and originalPage for a PDF. At most about 20 characters.
  ///
  /// In en, this message translates to:
  /// **'Match {index} of {count}'**
  String originalMatch(int index, int count);

  /// Place in original: the page of the PDF in the bar at the bottom, alone or after originalMatch. Short.
  ///
  /// In en, this message translates to:
  /// **'Page {page}'**
  String originalPage(int page);

  /// Place in original: tooltip of the left arrow in the bar at the bottom; shows the place found before. Short.
  ///
  /// In en, this message translates to:
  /// **'Previous match'**
  String get originalPreviousMatch;

  /// Place in original: tooltip of the right arrow in the bar at the bottom; shows the next place found. Short.
  ///
  /// In en, this message translates to:
  /// **'Next match'**
  String get originalNextMatch;

  /// Place in original: shown when the page of a value can't be shown (page missing, the PDF can't be drawn, unknown file type); originalOpenWhole follows as a button.
  ///
  /// In en, this message translates to:
  /// **'This place can\'t be shown.'**
  String get originalLocationUnavailable;

  /// Original of a PDF: shown in the middle of the screen instead of the pages when the phone can't draw the PDF.
  ///
  /// In en, this message translates to:
  /// **'This PDF can\'t be shown. The file may be damaged or protected.'**
  String get originalPdfUnavailable;

  /// Original of a PDF: small label at the bottom of the screen while scrolling through the pages. Short.
  ///
  /// In en, this message translates to:
  /// **'Page {page} of {count}'**
  String originalPdfPageOf(int page, int count);
}

class _AppLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  Future<AppLocalizations> load(Locale locale) {
    return SynchronousFuture<AppLocalizations>(lookupAppLocalizations(locale));
  }

  @override
  bool isSupported(Locale locale) =>
      <String>['de', 'en'].contains(locale.languageCode);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

AppLocalizations lookupAppLocalizations(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'de':
      return AppLocalizationsDe();
    case 'en':
      return AppLocalizationsEn();
  }

  throw FlutterError(
    'AppLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
    'an issue with the localizations generation tool. Please file an issue '
    'on GitHub with a reproducible sample app and the gen-l10n configuration '
    'that was used.',
  );
}

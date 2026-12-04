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

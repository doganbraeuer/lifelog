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
}

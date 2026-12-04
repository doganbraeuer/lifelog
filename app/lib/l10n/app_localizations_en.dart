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
}

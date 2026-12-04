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
}

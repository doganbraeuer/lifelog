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
}

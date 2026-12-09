import 'dart:ui';

import 'package:flutter/widgets.dart';

import '../settings/display_settings.dart';
import 'app_localizations.dart';

// Which language the app uses, as pure functions without widgets: the
// MaterialApp, the header Accept-Language, the language setting and the
// background isolate of the reminder buttons all decide the same way.

/// Languages whose texts a native speaker has reviewed. Every other shipped
/// language shows „(Entwurf)“ in the language setting, in every build.
///
/// The entries are tags in the form of [Locale.toLanguageTag] (e.g.
/// `'pt-BR'`, not `'pt_BR'` as in the .arb file name): the language setting
/// compares them with `toLanguageTag()` of the shipped locales.
const reviewedLanguages = {'de'};

/// The language of the app.
///
/// 1. [chosen] (the tag from „Sprache“, e.g. `de`) if the app ships it.
///    `null`, or a tag of a language the app no longer ships, means „Wie am
///    Handy“.
/// 2. Otherwise the phone's languages in their order: for each first an
///    exact match (e.g. `pt-BR` if there is an `app_pt_BR.arb`), then its
///    base language (`de-AT` → `de`). The first match wins.
/// 3. Otherwise English.
///
/// [supported] is only replaced in tests.
Locale resolveAppLocale(
  String? chosen,
  List<Locale> deviceLocales, {
  Iterable<Locale> supported = AppLocalizations.supportedLocales,
}) {
  if (shippedLocale(chosen, supported: supported) case final locale?) {
    return locale;
  }
  for (final device in deviceLocales) {
    final tag = device.toLanguageTag();
    for (final locale in supported) {
      if (locale.toLanguageTag() == tag) return locale;
    }
    for (final locale in supported) {
      if (locale.languageCode == device.languageCode &&
          locale.scriptCode == null &&
          locale.countryCode == null) {
        return locale;
      }
    }
  }
  return const Locale('en');
}

/// The shipped language with the tag [tag] (`pt_BR` and `pt-BR` alike), or
/// `null` if [tag] is `null` or not shipped.
Locale? shippedLocale(
  String? tag, {
  Iterable<Locale> supported = AppLocalizations.supportedLocales,
}) {
  if (tag == null) return null;
  final wanted = tag.trim().replaceAll('_', '-').toLowerCase();
  for (final locale in supported) {
    if (locale.toLanguageTag().toLowerCase() == wanted) return locale;
  }
  return null;
}

/// The texts of [locale] for code without a BuildContext. [locale] must be
/// shipped, e.g. a result of [resolveAppLocale].
AppLocalizations appLocalizationsFor(Locale locale) =>
    lookupAppLocalizations(locale);

extension AppLocalizationsLocale on AppLocalizations {
  /// The language of these texts, for the functions of `formats.dart` where
  /// there is no BuildContext: `formatDate(date, l.locale)`.
  Locale get locale => shippedLocale(localeName)!;
}

/// The language the app uses right now: the chosen one, otherwise the
/// phone's. The same as the MaterialApp resolves.
Locale currentAppLocale(DisplaySettings settings) => resolveAppLocale(
  settings.language,
  WidgetsBinding.instance.platformDispatcher.locales,
);

/// The language of the app for code that has no running app, e.g. the
/// reminder buttons in the background isolate: reads the stored setting
/// from [store] and takes the phone's languages from [deviceLocales]. If
/// the setting cannot be read, the phone's language.
Future<Locale> loadAppLocale({
  DisplaySettingsStore? store,
  List<Locale>? deviceLocales,
}) async {
  final settings = DisplaySettings(store ?? FileDisplaySettingsStore());
  await settings.load();
  final language = settings.language;
  settings.dispose();
  return resolveAppLocale(
    language,
    deviceLocales ?? PlatformDispatcher.instance.locales,
  );
}

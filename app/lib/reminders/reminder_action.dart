import 'dart:async';
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:http/http.dart' as http;

import '../api/api_client.dart';
import '../api/api_client_factory.dart';
import '../api/api_exception.dart';
import '../api/http_api_client.dart';
import '../l10n/app_language.dart';
import '../l10n/app_localizations.dart';
import '../model/routine.dart';
import '../module/module_catalog.dart';
import '../platform/reminders.dart';
import '../routines/log_occurrence.dart';
import '../session/session_store.dart';
import '../settings/display_settings.dart';
import 'alarm_rings.dart';
import 'reminder_plan.dart';
import 'replan_reminders.dart';

// „Ja“ and „Nein“ on a reminder without opening the app (path A, docs/API.md
// 3.16, reminders, point 6). Android and iOS run the handler below in an
// isolate of its own, also when the app is closed; it has no access to the
// app's memory, only to the secure storage and the network. Android also
// runs it when a ring of an alarm has ended without an answer.

/// The logic of a reminder button, testable without a phone: reads the
/// token from [store], sends the log with `source: notification`, and on
/// `201` or `409 ROUTINE_LOG_EXISTS` (already done, e.g. in the app)
/// removes the reminder. Returns `true` on success.
///
/// After a success it plans the reminders of [modules] anew with the same
/// token and the texts of [l10n] ([replanReminders]): the app plans only
/// seven days ahead, and someone who answers only reminders and never opens
/// the app would get none after a week. If that fails, the old plan stays
/// and the result is still `true`.
///
/// On any other outcome (no token, expired, no network, an error of the
/// backend) nothing is changed: the reminder stays, and a tap on it opens
/// the app at the occurrence, where the error is visible.
///
/// An alarm stops ringing in any case, also without network: the user has
/// answered. Its silent reminder stays until the log worked
/// ([stopRinging]).
///
/// [clock] is asked again after the network, which can take its time.
Future<bool> logFromReminderButton(
  ReminderTap tap, {
  required SessionStore store,
  required ApiClient Function() createApi,
  required Reminders reminders,
  required AppLocalizations l10n,
  required List<String> modules,
  required DateTime Function() clock,
  required bool isIOS,
}) async {
  final status = switch (tap.actionId) {
    reminderActionDone => LogStatus.done,
    reminderActionSkipped => LogStatus.skipped,
    _ => null,
  };
  if (status == null) return false;
  if (tap.kind != ReminderKind.normal) {
    try {
      await reminders.inTurn(() => stopRinging(reminders, tap));
    } on Exception {
      // Sending the answer matters more.
    }
  }
  final stored = await store.read();
  if (stored == null || stored.isExpired(clock())) return false;
  final api = createApi()..useToken(stored.token);
  try {
    try {
      await logOccurrence(
        api,
        routineId: tap.routineId,
        dueAt: tap.dueAt,
        status: status,
        source: LogSource.notification,
      );
    } on ApiException {
      // Only the code would be worth logging; nothing of the routine.
      return false;
    }
    await reminders.inTurn(() async {
      for (final id in {
        ?tap.notificationId,
        if (tap.kind != ReminderKind.normal) ...reminderIdsOf(tap.key),
      }) {
        await reminders.cancel(id);
      }
    });
    try {
      await replanReminders(
        api: api,
        modules: modules,
        reminders: reminders,
        l10n: l10n,
        clock: clock,
        isIOS: isIOS,
      );
    } on Exception {
      // The old plan stays; nothing of the routines is logged.
    }
    return true;
  } finally {
    api.close();
  }
}

/// Name of the port through which the background tells a running app that
/// a reminder button logged something (dart:ui IsolateNameServer).
const reminderPortName = 'lifelog_reminder_logged';

/// [logFromReminderButton] in the background isolate, which has no running
/// app: the app's language is read once from the stored setting
/// ([displayStore]) and the phone's languages ([deviceLocales]), as the app
/// would resolve it ([loadAppLocale]). It counts for the header
/// `Accept-Language` and for the reminders planned anew, so that they read
/// as if the app had planned them.
///
/// [displayStore], [deviceLocales] and [client] only exist for tests.
Future<bool> logInBackground(
  ReminderTap tap, {
  required String baseUrl,
  required SessionStore store,
  required Reminders Function(AppLocalizations l10n) createReminders,
  required List<String> modules,
  required DateTime Function() clock,
  required bool isIOS,
  DisplaySettingsStore? displayStore,
  List<Locale>? deviceLocales,
  http.Client? client,
}) async {
  final locale = await loadAppLocale(
    store: displayStore,
    deviceLocales: deviceLocales,
  );
  final tag = locale.toLanguageTag();
  final l10n = appLocalizationsFor(locale);
  return logFromReminderButton(
    tap,
    store: store,
    createApi: () =>
        HttpApiClient(baseUrl: baseUrl, client: client, language: () => tag),
    reminders: createReminders(l10n),
    l10n: l10n,
    modules: modules,
    clock: clock,
    isIOS: isIOS,
  );
}

/// A ring of an alarm ended without an answer, after its minute or because
/// the user swiped it away: the silent reminder takes its place
/// ([keepOneReminder]), in the app's language as in [logInBackground]. No
/// login and no network are needed.
Future<void> ringEnded(
  ReminderTap tap, {
  required Reminders Function(AppLocalizations l10n) createReminders,
  DisplaySettingsStore? displayStore,
  List<Locale>? deviceLocales,
}) async {
  final locale = await loadAppLocale(
    store: displayStore,
    deviceLocales: deviceLocales,
  );
  final reminders = createReminders(appLocalizationsFor(locale));
  await reminders.inTurn(() => keepOneReminder(reminders, tap));
}

/// „In 10 Minuten“ on the reminder of an alarm ([snoozeAlarm]), in the
/// language and without a login as in [ringEnded].
Future<void> snoozeInBackground(
  ReminderTap tap, {
  required Reminders Function(AppLocalizations l10n) createReminders,
  required DateTime now,
  DisplaySettingsStore? displayStore,
  List<Locale>? deviceLocales,
}) async {
  final locale = await loadAppLocale(
    store: displayStore,
    deviceLocales: deviceLocales,
  );
  final reminders = createReminders(appLocalizationsFor(locale));
  await reminders.inTurn(() => snoozeAlarm(reminders, tap, now: now));
}

/// Entry point of the reminder buttons in the background, and of a ring that
/// has ended. Top level and marked, so that the compiler keeps it for the
/// isolate.
@pragma('vm:entry-point')
void reminderButtonInBackground(NotificationResponse response) {
  // Plugins (secure storage, notifications) in this isolate too.
  DartPluginRegistrant.ensureInitialized();
  final tap = ReminderTap.fromPayload(
    response.payload,
    actionId: response.actionId,
    notificationId: response.id,
  );
  if (tap == null) return;
  if (response.notificationResponseType ==
      NotificationResponseType.notificationDismissed) {
    unawaited(ringEnded(tap, createReminders: _backgroundReminders));
  } else if (tap.actionId == reminderActionSnooze) {
    unawaited(
      snoozeInBackground(
        tap,
        createReminders: _backgroundReminders,
        now: DateTime.now().toUtc(),
      ),
    );
  } else if (apiBaseUrl.trim().isNotEmpty) {
    unawaited(_logInBackground(tap));
  }
}

/// With the handler above, so that the reminders planned or shown here also
/// send „Ja“ and „Nein“ in the background (path A), as in the app. With the
/// mock they open the app, as there.
Reminders _backgroundReminders(AppLocalizations l10n) => PluginReminders(
  texts: () => l10n,
  backgroundButtons: reminderButtonInBackground,
  answersInBackground: apiBaseUrl.trim().isNotEmpty,
);

Future<void> _logInBackground(ReminderTap tap) async {
  final logged = await logInBackground(
    tap,
    baseUrl: apiBaseUrl,
    store: SecureSessionStore(),
    createReminders: _backgroundReminders,
    modules: ModuleCatalog.defaults().activeIds,
    clock: () => DateTime.now().toUtc(),
    isIOS: defaultTargetPlatform == TargetPlatform.iOS,
  );
  // Only after planning anew: if the app is running, its screens reload,
  // and it plans once more (which settles any overlap).
  if (logged) {
    IsolateNameServer.lookupPortByName(reminderPortName)?.send('logged');
  }
}

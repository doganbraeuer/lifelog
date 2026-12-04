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
import '../model/routine.dart';
import '../module/module_catalog.dart';
import '../platform/reminders.dart';
import '../routines/log_occurrence.dart';
import '../session/session_store.dart';
import '../settings/display_settings.dart';
import 'reminder_plan.dart';
import 'replan_reminders.dart';

// „Ja“ and „Nein“ on a reminder without opening the app (path A, docs/API.md
// 3.16, reminders, point 6). Android and iOS run the handler below in an
// isolate of its own, also when the app is closed; it has no access to the
// app's memory, only to the secure storage and the network.

/// The logic of a reminder button, testable without a phone: reads the
/// token from [store], sends the log with `source: notification`, and on
/// `201` or `409 ROUTINE_LOG_EXISTS` (already done, e.g. in the app)
/// removes the reminder. Returns `true` on success.
///
/// After a success it plans the reminders of [modules] anew with the same
/// token ([replanReminders]): the app plans only seven days ahead, and
/// someone who answers only reminders and never opens the app would get
/// none after a week. If that fails, the old plan stays and the result is
/// still `true`.
///
/// On any other outcome (no token, expired, no network, an error of the
/// backend) nothing is changed: the reminder stays, and a tap on it opens
/// the app at the occurrence, where the error is visible.
Future<bool> logFromReminderButton(
  ReminderTap tap, {
  required SessionStore store,
  required ApiClient Function() createApi,
  required Reminders reminders,
  required List<String> modules,
  required DateTime now,
  required bool isIOS,
}) async {
  final status = switch (tap.actionId) {
    reminderActionDone => LogStatus.done,
    reminderActionSkipped => LogStatus.skipped,
    _ => null,
  };
  if (status == null) return false;
  final stored = await store.read();
  if (stored == null || stored.isExpired(now)) return false;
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
    if (tap.notificationId case final id?) await reminders.cancel(id);
    try {
      await replanReminders(
        api: api,
        modules: modules,
        reminders: reminders,
        now: now,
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

/// The clients of the background isolate, which has no running app: the
/// language for `Accept-Language` is read once from the stored setting
/// ([store]) and the phone's languages ([deviceLocales]), as the app would
/// resolve it ([loadAppLocale]). [client] only exists for tests.
Future<ApiClient Function()> backgroundApiFactory({
  required String baseUrl,
  DisplaySettingsStore? store,
  List<Locale>? deviceLocales,
  http.Client? client,
}) async {
  final tag = (await loadAppLocale(
    store: store,
    deviceLocales: deviceLocales,
  )).toLanguageTag();
  return () =>
      HttpApiClient(baseUrl: baseUrl, client: client, language: () => tag);
}

/// Entry point of the reminder buttons in the background. Top level and
/// marked, so that the compiler keeps it for the isolate.
@pragma('vm:entry-point')
void reminderButtonInBackground(NotificationResponse response) {
  // Plugins (secure storage, notifications) in this isolate too.
  DartPluginRegistrant.ensureInitialized();
  final tap = ReminderTap.fromPayload(
    response.payload,
    actionId: response.actionId,
    notificationId: response.id,
  );
  if (tap == null || apiBaseUrl.trim().isEmpty) return;
  unawaited(_logInBackground(tap));
}

Future<void> _logInBackground(ReminderTap tap) async {
  final logged = await logFromReminderButton(
    tap,
    store: SecureSessionStore(),
    // With the app's language, as in the app; if the setting cannot be
    // read here, the phone's language.
    createApi: await backgroundApiFactory(baseUrl: apiBaseUrl),
    // With this handler, so that the reminders planned anew here also
    // send „Ja“ and „Nein“ in the background (path A), as in the app.
    reminders: PluginReminders(backgroundButtons: reminderButtonInBackground),
    modules: ModuleCatalog.defaults().activeIds,
    now: DateTime.now().toUtc(),
    isIOS: defaultTargetPlatform == TargetPlatform.iOS,
  );
  // Only after planning anew: if the app is running, its screens reload,
  // and it plans once more (which settles any overlap).
  if (logged) {
    IsolateNameServer.lookupPortByName(reminderPortName)?.send('logged');
  }
}

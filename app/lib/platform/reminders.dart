import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/timezone.dart' as tz;

import '../l10n/app_localizations.dart';
import '../reminders/reminder_plan.dart';

/// Whether the app may show reminders.
enum ReminderPermission { granted, denied }

/// Local reminders on the phone (docs/API.md 3.16, "Reminders in the app").
/// Behind an interface so that tests can use a fake.
abstract interface class Reminders {
  /// Registers what happens when the user taps a reminder or a button.
  Future<void> initialize({required void Function(ReminderTap) onTap});

  /// The reminder that started the app, if any.
  Future<ReminderTap?> launchTap();

  Future<ReminderPermission> permission();

  /// Asks the system (Android 13 and later, iOS). Android asks at most
  /// twice; after that the answer stays „denied“ without a dialog.
  Future<ReminderPermission> requestPermission();

  /// Opens the app's notification settings, for a permission Android no
  /// longer asks for.
  Future<void> openSettings();

  /// The reminders the phone still has planned, also one that is due but
  /// held back by the system.
  Future<List<PendingReminder>> pending();

  /// Plans [plan], then cancels the planned reminders whose ID is in
  /// [cancel], and removes the reminders already shown whose ID is in
  /// [remove] (their occurrence is done, skipped or paused, or the routine
  /// was deleted). All others stay as they are.
  ///
  /// In this order: if the system ends the app halfway, nothing planned
  /// before is lost. A reminder that cannot be planned does not stop the
  /// others.
  Future<void> apply(
    List<PlannedReminder> plan, {
    required Set<int> cancel,
    required Set<int> remove,
  });

  Future<void> cancel(int id);

  /// Removes every planned and shown reminder (logout).
  Future<void> clear();

  /// Shows a reminder at once (debug only, for trying it out).
  Future<void> showNow(PlannedReminder reminder);
}

/// [Reminders] with the package flutter_local_notifications.
///
/// - Approximate, not exact (`AndroidScheduleMode.inexactAllowWhileIdle`):
///   since Android 14 exact alarms are reserved for alarm clock and
///   calendar apps. A reminder can come some minutes late; the occurrence
///   keeps its `dueAt` (3.16, reminders, point 5).
/// - Planned with the point in time from the server in UTC; the phone
///   converts nothing.
/// - `visibility: private`: on a locked screen Android hides the content
///   (and with it the routine's name) if the phone is set to hide
///   sensitive content. The package has no `publicVersion`.
/// - After a restart the package's boot receiver plans the last list again
///   (AndroidManifest.xml); the next start of the app plans anew anyway.
/// - In the app's language ([texts]). Android keeps the buttons with every
///   planned reminder and the name of the channel until it is created again:
///   [apply] and [showNow] set both. iOS takes the buttons from [initialize],
///   so a new language reaches them at the next start of the app.
class PluginReminders implements Reminders {
  PluginReminders({
    FlutterLocalNotificationsPlugin? plugin,
    required this.texts,
    this.backgroundButtons,
  }) : _plugin = plugin ?? FlutterLocalNotificationsPlugin();

  final FlutterLocalNotificationsPlugin _plugin;

  /// The app's texts in the language it uses right now.
  final AppLocalizations Function() texts;

  /// Path A: „Ja“ and „Nein“ send the log in the background, without
  /// opening the app; the reminder stays until it worked. `null` (the
  /// mock, whose data lives only in the app's memory): path B, the buttons
  /// open the app, which sends the log.
  final DidReceiveBackgroundNotificationResponseCallback? backgroundButtons;

  bool get _inBackground => backgroundButtons != null;

  static bool get _iOS => defaultTargetPlatform == TargetPlatform.iOS;

  AndroidFlutterLocalNotificationsPlugin? get _android => _plugin
      .resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin
      >();

  IOSFlutterLocalNotificationsPlugin? get _ios => _plugin
      .resolvePlatformSpecificImplementation<
        IOSFlutterLocalNotificationsPlugin
      >();

  @override
  Future<void> initialize({required void Function(ReminderTap) onTap}) async {
    await _plugin.initialize(
      settings: InitializationSettings(
        android: const AndroidInitializationSettings('ic_stat_lifelog'),
        iOS: DarwinInitializationSettings(
          // The app asks itself, after the first routine.
          requestAlertPermission: false,
          requestSoundPermission: false,
          requestBadgePermission: false,
          notificationCategories: reminderCategories(
            texts(),
            inBackground: _inBackground,
          ),
        ),
      ),
      onDidReceiveNotificationResponse: (response) {
        final tap = ReminderTap.fromPayload(
          response.payload,
          actionId: response.actionId,
          notificationId: response.id,
        );
        if (tap != null) onTap(tap);
      },
      onDidReceiveBackgroundNotificationResponse: backgroundButtons,
    );
  }

  @override
  Future<ReminderTap?> launchTap() async {
    final details = await _plugin.getNotificationAppLaunchDetails();
    final response = details?.notificationResponse;
    if (details?.didNotificationLaunchApp != true || response == null) {
      return null;
    }
    return ReminderTap.fromPayload(
      response.payload,
      actionId: response.actionId,
      notificationId: response.id,
    );
  }

  @override
  Future<ReminderPermission> permission() async {
    final bool? enabled;
    if (_iOS) {
      enabled = (await _ios?.checkPermissions())?.isEnabled;
    } else {
      enabled = await _android?.areNotificationsEnabled();
    }
    return enabled == true
        ? ReminderPermission.granted
        : ReminderPermission.denied;
  }

  @override
  Future<ReminderPermission> requestPermission() async {
    final bool? granted;
    if (_iOS) {
      granted = await _ios?.requestPermissions(alert: true, sound: true);
    } else {
      granted = await _android?.requestNotificationsPermission();
    }
    return granted == true
        ? ReminderPermission.granted
        : ReminderPermission.denied;
  }

  @override
  Future<void> openSettings() async {
    try {
      await _plugin.openAppNotificationSettings();
    } on PlatformException {
      // No settings screen: the hint in the app names the way.
    }
  }

  NotificationDetails _details(AppLocalizations l, PlannedReminder reminder) =>
      reminderDetails(
        l,
        withAmountButton: reminder.withAmountButton,
        inBackground: _inBackground,
      );

  /// Creates the channel, or gives the existing one the name and the
  /// description in the language of [l]. What the user changed in the
  /// phone's settings (sound, off, …) stays.
  Future<void> _nameChannel(AppLocalizations l) async =>
      _android?.createNotificationChannel(reminderChannel(l));

  @override
  Future<List<PendingReminder>> pending() async => [
    for (final planned in await _plugin.pendingNotificationRequests())
      PendingReminder(
        id: planned.id,
        tap: ReminderTap.fromPayload(planned.payload),
      ),
  ];

  @override
  Future<void> apply(
    List<PlannedReminder> plan, {
    required Set<int> cancel,
    required Set<int> remove,
  }) async {
    final l = texts();
    await _nameChannel(l);
    for (final reminder in plan) {
      await _schedule(l, reminder);
    }
    for (final id in cancel) {
      await _plugin.cancel(id: id);
    }
    // Shown reminders are found by ID: on Android the plugin reports no
    // payload for them (getActiveNotifications in its Java code).
    if (remove.isNotEmpty) {
      try {
        for (final shown in await _plugin.getActiveNotifications()) {
          final id = shown.id;
          if (id != null && remove.contains(id)) await _plugin.cancel(id: id);
        }
      } on PlatformException {
        // Older systems cannot list shown notifications; they stay.
      }
    }
  }

  /// Plans [reminder]; the same ID replaces what was planned under it.
  Future<void> _schedule(AppLocalizations l, PlannedReminder reminder) async {
    try {
      await _plugin.zonedSchedule(
        id: reminder.id,
        scheduledDate: tz.TZDateTime.from(reminder.dueAt, tz.UTC),
        notificationDetails: _details(l, reminder),
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        title: reminder.title,
        body: reminder.body,
        payload: reminder.payload,
      );
    } on ArgumentError {
      // Became due while the plan was made: the package refuses it.
    } on PlatformException {
      // The system refused this one; the others are still planned.
    }
  }

  @override
  Future<void> cancel(int id) => _plugin.cancel(id: id);

  @override
  Future<void> clear() => _plugin.cancelAll();

  @override
  Future<void> showNow(PlannedReminder reminder) async {
    final l = texts();
    await _nameChannel(l);
    await _plugin.show(
      id: reminder.id,
      title: reminder.title,
      body: reminder.body,
      notificationDetails: _details(l, reminder),
      payload: reminder.payload,
    );
  }
}

// What the phone shows around a reminder, in the language of [l]: pure
// functions, testable without a phone.

/// The channel's ID; it never changes, so that Android renames the channel
/// instead of creating a second one.
const reminderChannelId = 'routine_reminders';

const _category = 'routine_reminder';
const _categoryWithAmount = 'routine_reminder_amount';

/// Android's channel: the name and the description in the phone's settings.
AndroidNotificationChannel reminderChannel(AppLocalizations l) =>
    AndroidNotificationChannel(
      reminderChannelId,
      l.reminderChannelName,
      description: l.reminderChannelDescription,
      importance: _importance,
    );

/// The same for the channel and for a reminder, which creates the channel if
/// it is missing.
const _importance = Importance.high;

/// How a reminder looks, with its buttons „Ja“, „Nein“ and, for a routine
/// with an amount, „Andere Menge“.
NotificationDetails reminderDetails(
  AppLocalizations l, {
  required bool withAmountButton,
  required bool inBackground,
}) => NotificationDetails(
  android: AndroidNotificationDetails(
    reminderChannelId,
    l.reminderChannelName,
    channelDescription: l.reminderChannelDescription,
    icon: 'ic_stat_lifelog',
    importance: _importance,
    priority: Priority.high,
    category: AndroidNotificationCategory.reminder,
    visibility: NotificationVisibility.private,
    actions: [
      // Path A: sent in the background; the reminder stays until the log
      // worked (the handler removes it). Path B: the app opens and sends it.
      AndroidNotificationAction(
        reminderActionDone,
        l.routineYes,
        showsUserInterface: !inBackground,
        cancelNotification: !inBackground,
      ),
      AndroidNotificationAction(
        reminderActionSkipped,
        l.routineNo,
        showsUserInterface: !inBackground,
        cancelNotification: !inBackground,
      ),
      if (withAmountButton)
        AndroidNotificationAction(
          reminderActionAmount,
          l.routineOtherAmount,
          showsUserInterface: true,
        ),
    ],
  ),
  iOS: DarwinNotificationDetails(
    categoryIdentifier: withAmountButton ? _categoryWithAmount : _category,
  ),
);

/// The buttons on iOS, registered once when the app starts: one category
/// without and one with „Andere Menge“.
List<DarwinNotificationCategory> reminderCategories(
  AppLocalizations l, {
  required bool inBackground,
}) {
  const open = {DarwinNotificationActionOption.foreground};
  // Without `foreground` iOS runs the button in the background.
  final options = inBackground
      ? const <DarwinNotificationActionOption>{}
      : open;
  final actions = [
    DarwinNotificationAction.plain(
      reminderActionDone,
      l.routineYes,
      options: options,
    ),
    DarwinNotificationAction.plain(
      reminderActionSkipped,
      l.routineNo,
      options: options,
    ),
  ];
  return [
    DarwinNotificationCategory(_category, actions: actions),
    DarwinNotificationCategory(
      _categoryWithAmount,
      actions: [
        ...actions,
        DarwinNotificationAction.plain(
          reminderActionAmount,
          l.routineOtherAmount,
          options: open,
        ),
      ],
    ),
  ];
}

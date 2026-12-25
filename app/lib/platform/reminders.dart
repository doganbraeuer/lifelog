import 'dart:async';
import 'dart:collection';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/timezone.dart' as tz;

import '../l10n/app_localizations.dart';
import '../reminders/reminder_plan.dart';

/// Whether the app may show reminders.
enum ReminderPermission { granted, denied }

/// Whether an alarm („Wecker“ of a routine) may ring.
enum AlarmState {
  ready,

  /// Android does not let the app set exact alarms. Granted by default only
  /// up to Android 13; the user can take it away at any time.
  notAllowed,

  /// The user turned the alarm's channel off in the phone's settings.
  channelOff,
}

/// Local reminders on the phone (docs/API.md 3.16, "Reminders in the app").
/// Behind an interface so that tests can use a fake.
abstract interface class Reminders {
  /// Runs [steps] when those given before have finished. Whatever reads what
  /// is planned or shown and then changes it goes through here: a ring that
  /// ends, a button, a new plan and the logout can come at the same moment.
  ///
  /// Never the network in [steps], which would hold up the others, and never
  /// [inTurn] again, which would wait for itself. It holds for one isolate:
  /// the buttons in the background and the app do not wait for each other.
  /// The app plans anew after an answer that was stored, but not after one
  /// without network.
  Future<T> inTurn<T>(Future<T> Function() steps);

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

  Future<AlarmState> alarmState();

  /// Opens the system page on which the user allows exact alarms, and
  /// answers when the user is back.
  Future<AlarmState> requestAlarms();

  /// „Probealarm“: one ring in ten seconds, as an alarm rings, about no
  /// occurrence.
  Future<void> testAlarm();

  /// The reminders the phone still has planned, also one that is due but
  /// held back by the system.
  Future<List<PendingReminder>> pending();

  /// The reminders shown right now. Empty if the phone cannot list them.
  Future<List<ShownReminder>> shown();

  /// Plans [plan], then cancels the planned reminders whose ID is in
  /// [cancel], and removes the reminders already shown whose ID is in
  /// [remove] (their occurrence is done, skipped or paused, or the routine
  /// was deleted). All others stay as they are.
  ///
  /// In this order: if the system ends the app halfway, nothing planned
  /// before is lost. A reminder that cannot be planned does not stop the
  /// others. `false`: the phone refused a ring because the app may not set
  /// exact alarms.
  Future<bool> apply(
    List<PlannedReminder> plan, {
    required Set<int> cancel,
    required Set<int> remove,
  });

  /// Plans the reminder to open the app at [at] (`null`: none), in place of
  /// the one planned or shown before.
  Future<void> planOpenApp(DateTime? at);

  Future<void> cancel(int id);

  /// Removes every planned and shown reminder (logout).
  Future<void> clear();

  /// Shows a reminder at once, in place of a shown one with the same ID.
  Future<void> showNow(PlannedReminder reminder);
}

/// A reminder shown on the phone. Android does not say which occurrence it
/// is about, only the ID and the text.
class ShownReminder {
  const ShownReminder({
    required this.id,
    required this.title,
    required this.body,
    this.rings = false,
  });

  final int id;
  final String title;
  final String body;

  /// It is a ring of an alarm, or can be one: Android 7 does not say it.
  final bool rings;

  @override
  String toString() => 'ShownReminder($id)';
}

/// [Reminders] with the package flutter_local_notifications.
///
/// - Approximate (`AndroidScheduleMode.inexactAllowWhileIdle`): a reminder
///   can come some minutes late; the occurrence keeps its `dueAt` (3.16,
///   reminders, point 5). Only the rings of an alarm are exact, for which
///   the user has to give the permission since Android 14. Not as
///   `alarmClock`: Android would show every one of them as the next alarm
///   in the status bar, in place of the user's own.
/// - Planned with the point in time from the server in UTC; the phone
///   converts nothing.
/// - `visibility: private`: on a locked screen Android hides the content
///   (and with it the routine's name) if the phone is set to hide
///   sensitive content. The package has no `publicVersion`.
/// - After a restart or an update of the app its list is planned again
///   without what is too old by then (`ReminderBootReceiver.kt`), before the
///   app has run; the next start of the app plans anew anyway.
/// - In the app's language ([texts]). Android keeps the buttons with every
///   planned reminder and the name of the channel until it is created again:
///   [apply] and [showNow] set both. iOS takes the buttons from [initialize],
///   so a new language reaches them at the next start of the app.
class PluginReminders implements Reminders {
  PluginReminders({
    FlutterLocalNotificationsPlugin? plugin,
    required this.texts,
    this.backgroundButtons,
    this.answersInBackground = true,
  }) : _plugin = plugin ?? FlutterLocalNotificationsPlugin();

  final FlutterLocalNotificationsPlugin _plugin;

  /// Static: the background creates a [PluginReminders] for every button.
  static var _turns = _Turns();

  /// A test can end in the middle of a turn, which then never does.
  @visibleForTesting
  static void resetTurns() => _turns = _Turns();

  @override
  Future<T> inTurn<T>(Future<T> Function() steps) => _turns.run(steps);

  /// The app's texts in the language it uses right now.
  final AppLocalizations Function() texts;

  /// Runs in an isolate of its own, also when the app is closed: for the
  /// buttons that do not open it, and when a ring has ended.
  final DidReceiveBackgroundNotificationResponseCallback? backgroundButtons;

  /// Path A: „Ja“ and „Nein“ send the log in the background, without
  /// opening the app; the reminder stays until it worked. `false` (the
  /// mock, whose data lives only in the app's memory), or without
  /// [backgroundButtons]: path B, the buttons open the app, which sends the
  /// log.
  final bool answersInBackground;

  bool get _inBackground => backgroundButtons != null && answersInBackground;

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
      switch (reminder.kind) {
        ReminderKind.normal => reminderDetails(
          l,
          withAmountButton: reminder.withAmountButton,
          inBackground: _inBackground,
        ),
        ReminderKind.ring => ringDetails(l, inBackground: _inBackground),
        ReminderKind.silent => silentDetails(l, inBackground: _inBackground),
      };

  /// Creates the channels of [reminders], or gives the existing ones the
  /// name and the description in the language of [l]. What the user changed
  /// in the phone's settings (sound, off, …) stays.
  Future<void> _nameChannels(
    AppLocalizations l,
    List<PlannedReminder> reminders,
  ) async {
    await _android?.createNotificationChannel(reminderChannel(l));
    if (reminders.any((r) => r.kind == ReminderKind.ring)) {
      await _android?.createNotificationChannel(alarmChannel(l));
    }
  }

  @override
  Future<AlarmState> alarmState() async {
    if (await _android?.canScheduleExactNotifications() != true) {
      return AlarmState.notAllowed;
    }
    final channels = await _android?.getNotificationChannels() ?? const [];
    final off = channels.any(
      (c) => c.id == alarmTone.channelId && c.importance == Importance.none,
    );
    return off ? AlarmState.channelOff : AlarmState.ready;
  }

  @override
  Future<AlarmState> requestAlarms() async {
    try {
      await _android?.requestExactAlarmsPermission();
    } on PlatformException {
      // No such page: the notice in the app stays.
    }
    return alarmState();
  }

  @override
  Future<void> testAlarm() async {
    final l = texts();
    await _android?.createNotificationChannel(alarmChannel(l));
    await _plugin.zonedSchedule(
      id: testAlarmId,
      scheduledDate: tz.TZDateTime.now(tz.UTC).add(testAlarmDelay),
      notificationDetails: testAlarmDetails(l),
      androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
      title: l.alarmTest,
      body: l.alarmTestText,
    );
  }

  @override
  Future<List<PendingReminder>> pending() async => [
    for (final planned in await _plugin.pendingNotificationRequests())
      PendingReminder(
        id: planned.id,
        title: planned.title ?? '',
        body: planned.body ?? '',
        tap: ReminderTap.fromPayload(planned.payload),
      ),
  ];

  @override
  Future<List<ShownReminder>> shown() async {
    try {
      return [
        for (final shown in await _plugin.getActiveNotifications())
          if (shown.id case final id?)
            ShownReminder(
              id: id,
              title: shown.title ?? '',
              body: shown.body ?? '',
              rings: switch (shown.channelId) {
                null => !_iOS,
                final channel => channel == alarmTone.channelId,
              },
            ),
      ];
    } on PlatformException {
      return const []; // older systems
    }
  }

  @override
  Future<bool> apply(
    List<PlannedReminder> plan, {
    required Set<int> cancel,
    required Set<int> remove,
  }) async {
    final l = texts();
    await _nameChannels(l, plan);
    var ringsAllowed = true;
    for (final reminder in plan) {
      if (!await _schedule(l, reminder)) ringsAllowed = false;
    }
    for (final id in cancel) {
      await _plugin.cancel(id: id);
    }
    // Shown reminders are found by ID: on Android the plugin reports no
    // payload for them (getActiveNotifications in its Java code).
    if (remove.isNotEmpty) {
      for (final ShownReminder(:id) in await shown()) {
        if (remove.contains(id)) await _plugin.cancel(id: id);
      }
    }
    return ringsAllowed;
  }

  /// Plans [reminder]; the same ID replaces what was planned under it.
  /// `false`: it is a ring, and the app may not set exact alarms.
  Future<bool> _schedule(AppLocalizations l, PlannedReminder reminder) async {
    try {
      await _plugin.zonedSchedule(
        id: reminder.id,
        scheduledDate: tz.TZDateTime.from(reminder.at, tz.UTC),
        notificationDetails: _details(l, reminder),
        androidScheduleMode: reminder.kind == ReminderKind.ring
            ? AndroidScheduleMode.exactAllowWhileIdle
            : AndroidScheduleMode.inexactAllowWhileIdle,
        title: reminder.title,
        body: reminder.body,
        payload: reminder.payload,
      );
    } on ArgumentError {
      // Became due while the plan was made: the package refuses it.
    } on PlatformException catch (e) {
      // The system refused this one; the others are still planned.
      if (e.code == _exactNotPermitted) return false;
    }
    return true;
  }

  /// The package's code when Android lets the app set no exact alarms.
  static const _exactNotPermitted = 'exact_alarms_not_permitted';

  @override
  Future<void> planOpenApp(DateTime? at) async {
    await cancel(openAppReminderId);
    if (at == null) return;
    final l = texts();
    try {
      await _plugin.zonedSchedule(
        id: openAppReminderId,
        scheduledDate: tz.TZDateTime.from(at, tz.UTC),
        notificationDetails: openAppDetails(l),
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        title: l.reminderOpenAppTitle,
        body: l.reminderOpenAppText,
      );
    } on PlatformException {
      // The system refused it; the reminders themselves are planned.
    }
  }

  @override
  Future<void> cancel(int id) => _plugin.cancel(id: id);

  @override
  Future<void> clear() => _plugin.cancelAll();

  @override
  Future<void> showNow(PlannedReminder reminder) async {
    final l = texts();
    await _nameChannels(l, [reminder]);
    await _plugin.show(
      id: reminder.id,
      title: reminder.title,
      body: reminder.body,
      notificationDetails: _details(l, reminder),
      payload: reminder.payload,
    );
  }
}

/// See [Reminders.inTurn]. With a flag instead of a chain of futures: after a
/// widget test its fake clock would hold back every later one.
class _Turns {
  var _busy = false;
  final _waiting = Queue<Completer<void>>();

  Future<T> run<T>(Future<T> Function() steps) async {
    if (_busy) {
      final turn = Completer<void>();
      _waiting.add(turn);
      await turn.future;
    }
    _busy = true;
    try {
      return await steps();
    } finally {
      if (_waiting.isEmpty) {
        _busy = false;
      } else {
        _waiting.removeFirst().complete();
      }
    }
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

/// The same for a channel and for its reminders, which create the channel if
/// it is missing.
const _importance = Importance.high;

/// The channel of the rings and its sound: the phone's own alarm tone, as
/// the user has set it for the alarm clock. If that is „none“, the alarm is
/// silent; the user can choose another tone for this channel in the phone's
/// settings.
///
/// The two belong together: Android fixes the sound when it creates the
/// channel, so another sound under the same ID changes nothing on a phone
/// that has the channel. A new sound needs a new ID, and `_nameChannels`
/// then deletes the old channel (`deleteNotificationChannel`).
const alarmTone = (
  channelId: 'routine_alarm',
  sound: UriAndroidNotificationSound('content://settings/system/alarm_alert'),
);

/// Android's channel of the rings, in the language of [l].
AndroidNotificationChannel alarmChannel(AppLocalizations l) =>
    AndroidNotificationChannel(
      alarmTone.channelId,
      l.alarmChannelName,
      description: l.alarmChannelDescription,
      importance: _importance,
      sound: alarmTone.sound,
      audioAttributesUsage: AudioAttributesUsage.alarm,
    );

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

/// Android's flag `FLAG_INSISTENT`: the sound repeats until the reminder is
/// answered, removed or silenced (a key, the open notification shade). The
/// phone's alarm tone can be only some seconds long.
const _insistent = 4;

/// How a ring of an alarm looks and sounds. It is gone after [ringDuration]
/// or with its first button, and the sound with it. When it ends without an
/// answer, Android tells the app in the background, which then shows the
/// silent reminder ([silentDetails]) in its place.
NotificationDetails ringDetails(
  AppLocalizations l, {
  required bool inBackground,
}) => _ringing(
  l,
  buttons: _alarmButtons(l, inBackground: inBackground, ringing: true),
  tellsWhenEnded: true,
);

/// The „Probealarm“ sounds like a ring; its only button ends it.
NotificationDetails testAlarmDetails(AppLocalizations l) => _ringing(
  l,
  buttons: [AndroidNotificationAction('stop', l.alarmTestStop)],
  tellsWhenEnded: false,
);

NotificationDetails _ringing(
  AppLocalizations l, {
  required List<AndroidNotificationAction> buttons,
  required bool tellsWhenEnded,
}) => NotificationDetails(
  android: AndroidNotificationDetails(
    alarmTone.channelId,
    l.alarmChannelName,
    channelDescription: l.alarmChannelDescription,
    icon: 'ic_stat_lifelog',
    importance: _importance,
    priority: Priority.high,
    sound: alarmTone.sound,
    audioAttributesUsage: AudioAttributesUsage.alarm,
    category: AndroidNotificationCategory.alarm,
    visibility: NotificationVisibility.private,
    additionalFlags: Int32List.fromList([_insistent]),
    timeoutAfter: ringDuration.inMilliseconds,
    dismissIsolate: tellsWhenEnded
        ? NotificationDismissedIsolate.background
        : null,
    actions: buttons,
  ),
);

/// The reminder of an alarm between its rings and after them: the normal
/// one without a sound, with the buttons of the alarm. It is the only one
/// left to answer, so neither a tap nor a button removes it: the app does
/// when the occurrence is answered or gone.
NotificationDetails silentDetails(
  AppLocalizations l, {
  required bool inBackground,
}) => NotificationDetails(
  android: AndroidNotificationDetails(
    reminderChannelId,
    l.reminderChannelName,
    channelDescription: l.reminderChannelDescription,
    icon: 'ic_stat_lifelog',
    importance: _importance,
    priority: Priority.high,
    silent: true,
    autoCancel: false,
    category: AndroidNotificationCategory.reminder,
    visibility: NotificationVisibility.private,
    actions: _alarmButtons(l, inBackground: inBackground, ringing: false),
  ),
);

/// The reminder to open the app: its text is longer than a line, so it can
/// be opened to read all of it. No routine, no button: a tap opens the app.
NotificationDetails openAppDetails(AppLocalizations l) => NotificationDetails(
  android: AndroidNotificationDetails(
    reminderChannelId,
    l.reminderChannelName,
    channelDescription: l.reminderChannelDescription,
    icon: 'ic_stat_lifelog',
    importance: _importance,
    priority: Priority.high,
    category: AndroidNotificationCategory.reminder,
    visibility: NotificationVisibility.public,
    styleInformation: BigTextStyleInformation(l.reminderOpenAppText),
  ),
  iOS: const DarwinNotificationDetails(),
);

/// While it is [ringing], every button removes the reminder at once: the
/// sound must not wait until the app has started in the background.
List<AndroidNotificationAction> _alarmButtons(
  AppLocalizations l, {
  required bool inBackground,
  required bool ringing,
}) => [
  for (final (id, label) in [
    (reminderActionDone, l.routineYes),
    (reminderActionSkipped, l.routineNo),
  ])
    AndroidNotificationAction(
      id,
      label,
      showsUserInterface: !inBackground,
      cancelNotification: ringing,
    ),
  // Never opens the app: nothing is sent for it.
  AndroidNotificationAction(
    reminderActionSnooze,
    l.alarmSnooze,
    cancelNotification: ringing,
  ),
];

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

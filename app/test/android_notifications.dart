import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifelog/platform/reminders.dart';
import 'package:lifelog/reminders/reminder_plan.dart';

/// Android's side of the package flutter_local_notifications: the list of
/// planned reminders and the shown ones, behind the package's method
/// channel. With it a test uses the real `PluginReminders` and looks at what
/// is planned, shown and heard.
///
/// The package compares with the real clock and refuses a time that has
/// passed, so the tests using this play in 2090. Time passes here only with
/// [passTo].
class AndroidNotifications {
  AndroidNotifications() {
    AndroidFlutterLocalNotificationsPlugin.registerWith();
    PluginReminders.resetTurns();
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(_channel, _answer);
    addTearDown(() => messenger.setMockMethodCallHandler(_channel, null));
  }

  static const _channel = MethodChannel(
    'dexterous.com/flutter/local_notifications',
  );

  final calls = <MethodCall>[];

  /// The methods called, without the calls about the reminder to open the
  /// app.
  List<String> get methods => [
    for (final call in calls)
      if (switch (call.arguments) {
        {'id': openAppReminderId} => false,
        _ => true,
      })
        call.method,
  ];

  /// The package's list of planned reminders.
  final _pending = <int, Map<Object?, Object?>>{};

  /// Those of them that Android will really fire.
  final _alarms = <int>{};
  final _shown = <int, _Shown>{};

  /// IDs still planned, also those that are due and held back; without the
  /// reminder to open the app ([openAppAt]).
  Set<int> get pending => _pending.keys.toSet()..remove(openAppReminderId);

  /// When the reminder to open the app is planned, or `null`.
  DateTime? get openAppAt => switch (_pending[openAppReminderId]) {
    final planned? => _dueAt(planned),
    null => null,
  };

  /// Those of [pending] that Android will really bring.
  Set<int> get armed => {..._alarms}..remove(openAppReminderId);

  /// When a planned reminder is due.
  DateTime dueAtOf(int id) => _dueAt(_pending[id]!);

  /// The payload of a planned or shown reminder.
  String? payloadOf(int id) =>
      (_pending[id] ?? _shown[id]?.arguments)?['payload'] as String?;

  Set<int> get shown => _shown.keys.toSet();

  /// Whether a shown reminder is making a sound that repeats.
  bool get ringing => _shown.values.any((s) => s.rings);

  /// The text of the shown reminders, with their buttons.
  List<String> get shownTexts => [
    for (final s in _shown.values)
      [
        s.arguments['title'],
        s.arguments['body'],
        for (final action in s.details['actions'] as List<Object?>? ?? const [])
          (action! as Map<Object?, Object?>)['title'],
      ].join(' | '),
  ];

  /// What the user saw and heard, in the order of time: `ring`, `silent`
  /// (without a sound) or `normal`.
  final history = <(DateTime, String)>[];

  /// The most reminders ever shown at the same time.
  var mostShown = 0;

  /// The user gave the permission for exact alarms.
  var exactAllowed = true;

  /// The user turned the channel with this ID off.
  String? channelOff;

  /// Android 15 and later: opening the app after a forced stop counts as a
  /// restart of the phone for it (`BOOT_COMPLETED`).
  var bootAfterForcedStop = true;
  var _stopped = false;

  /// How late each reminder was, in the order of [history].
  final delays = <Duration>[];

  /// Runs the app's code for the background when a reminder has ended or a
  /// button was tapped.
  Future<void> Function(NotificationResponse)? inBackground;

  /// The error of planning the n-th reminder from now on (1 is the next).
  final planningFails = <int, PlatformException>{};
  var _planned = 0;

  /// Time passes until [time]: planned reminders are shown, a ring ends
  /// after its `timeoutAfter`.
  Future<void> passTo(DateTime time) async {
    while (true) {
      DateTime? next;
      Future<void> Function()? event;
      for (final id in _alarms) {
        final at = _dueAt(_pending[id]!);
        if (!at.isAfter(time) && (next == null || at.isBefore(next))) {
          next = at;
          event = () async => _fire(id, at);
        }
      }
      for (final MapEntry(key: id, value: shown) in _shown.entries) {
        final end = shown.end;
        if (end == null || end.isAfter(time)) continue;
        if (next == null || end.isBefore(next)) {
          next = end;
          _now = end;
          event = () => swipe(id);
        }
      }
      if (event == null) break;
      _now = next!;
      await event();
    }
    _now = time;
  }

  var _now = DateTime.utc(2090);

  /// Shows what is due at [time] and was held back, like [passTo] but
  /// without a ring ending.
  void showDue(DateTime time) {
    for (final id in [..._alarms]) {
      if (!_dueAt(_pending[id]!).isAfter(time)) _fire(id, time);
    }
  }

  void _fire(int id, DateTime at) {
    _alarms.remove(id);
    final planned = _pending.remove(id)!;
    _show(planned, at, late: at.difference(_dueAt(planned)));
  }

  void _show(
    Map<Object?, Object?> arguments,
    DateTime at, {
    Duration late = Duration.zero,
  }) {
    final shown = _shown[arguments['id']! as int] = _Shown(arguments, at);
    history.add((
      at,
      shown.rings
          ? 'ring'
          : shown.details['silent'] == true
          ? 'silent'
          : 'normal',
    ));
    delays.add(late);
    if (_shown.length > mostShown) mostShown = _shown.length;
  }

  /// The user swipes a reminder away, or its time is up.
  Future<void> swipe(int id) async {
    final shown = _shown.remove(id)!;
    if (shown.details['dismissIsolate'] == null) return;
    await inBackground?.call(
      NotificationResponse(
        notificationResponseType:
            NotificationResponseType.notificationDismissed,
        id: id,
        payload: shown.arguments['payload'] as String?,
      ),
    );
  }

  /// The user taps the button [actionId] of the shown reminder [id].
  Future<void> tapButton(int id, String actionId) async {
    final shown = _shown[id]!;
    final action = (shown.details['actions']! as List<Object?>)
        .cast<Map<Object?, Object?>>()
        .singleWhere((action) => action['id'] == actionId);
    if (action['cancelNotification'] == true) _shown.remove(id);
    await inBackground?.call(
      NotificationResponse(
        notificationResponseType:
            NotificationResponseType.selectedNotificationAction,
        id: id,
        actionId: actionId,
        payload: shown.arguments['payload'] as String?,
      ),
    );
  }

  /// The user taps the reminder itself, which removes it unless it is not
  /// `autoCancel`; the app opens.
  NotificationResponse tap(int id) {
    final shown = _shown[id]!;
    if (shown.details['autoCancel'] != false) _shown.remove(id);
    return NotificationResponse(
      notificationResponseType: NotificationResponseType.selectedNotification,
      id: id,
      payload: shown.arguments['payload'] as String?,
    );
  }

  /// The user takes the permission for exact alarms away: Android deletes
  /// these alarms without telling the app, and the package's list still
  /// names them.
  void takeExactAlarmsAway() {
    exactAllowed = false;
    _alarms.removeWhere((id) => _isExact(_pending[id]!));
  }

  /// The phone is off until [time], or the app is updated then: afterwards
  /// the package plans its list again, except what it may not, and what is
  /// due comes at once. The app's own receiver comes before it.
  Future<void> restartedAt(DateTime time) async {
    _shown.clear();
    _stopped = false;
    if (_ownReceiver) _dropOld(time);
    if (!exactAllowed) _pending.removeWhere((_, planned) => _isExact(planned));
    _alarms
      ..clear()
      ..addAll(_pending.keys);
    _now = time;
    showDue(time);
  }

  /// The user, or a battery saver, stops the app by force: Android deletes
  /// its alarms and its shown reminders; the package's list stays.
  void forceStop() {
    _stopped = true;
    _alarms.clear();
    _shown.clear();
  }

  /// The app is opened at [time]. To be called before it plans anew.
  Future<void> openedAt(DateTime time) async {
    _now = time;
    if (_stopped && bootAfterForcedStop) return restartedAt(time);
    _stopped = false;
  }

  /// `ReminderBootReceiver` stands in the manifest in place of the package's
  /// receiver. It takes what is too old out of the list
  /// (test/platform/boot_receiver_test.dart compares the limits).
  static final _ownReceiver = File('android/app/src/main/AndroidManifest.xml')
      .readAsStringSync()
      .contains('.ReminderBootReceiver');

  void _dropOld(DateTime time) => _pending.removeWhere((_, planned) {
    final late = time.difference(_dueAt(planned));
    return late >
        (_details(planned)['channelId'] == 'routine_alarm'
            ? const Duration(hours: 1)
            : const Duration(hours: 12));
  });

  static Map<Object?, Object?> _details(Map<Object?, Object?> arguments) =>
      arguments['platformSpecifics']! as Map<Object?, Object?>;

  static bool _isExact(Map<Object?, Object?> planned) =>
      _details(planned)['scheduleMode'] == 'exactAllowWhileIdle';

  static DateTime _dueAt(Map<Object?, Object?> planned) =>
      DateTime.parse('${planned['scheduledDateTime']}Z');

  /// Every call to the package waits this many turns of the event loop, so
  /// that things that happen at the same time interleave.
  int Function()? turns;

  Future<Object?> _answer(MethodCall call) async {
    for (var i = turns?.call() ?? 0; i > 0; i--) {
      await Future<void>.delayed(Duration.zero);
    }
    calls.add(call);
    switch (call.method) {
      case 'zonedSchedule':
        if (planningFails[++_planned] case final error?) throw error;
        final planned = call.arguments as Map<Object?, Object?>;
        if (_isExact(planned) && !exactAllowed) {
          throw PlatformException(code: 'exact_alarms_not_permitted');
        }
        final id = planned['id']! as int;
        _pending[id] = planned;
        _alarms.add(id);
      case 'show':
        _show(call.arguments as Map<Object?, Object?>, _now);
      case 'cancel':
        final id = (call.arguments as Map<Object?, Object?>)['id'];
        _pending.remove(id);
        _alarms.remove(id);
        _shown.remove(id);
      case 'cancelAll':
        _pending.clear();
        _alarms.clear();
        _shown.clear();
      case 'cancelAllPendingNotifications':
        _pending.clear();
        _alarms.clear();
      case 'pendingNotificationRequests':
        return [
          for (final planned in _pending.values)
            {
              for (final key in ['id', 'title', 'body', 'payload'])
                key: planned[key],
            },
        ];
      case 'getActiveNotifications':
        // Without the payload, as on Android.
        return [
          for (final shown in _shown.values)
            {
              'channelId': shown.details['channelId'],
              for (final key in ['id', 'title', 'body'])
                key: shown.arguments[key],
            },
        ];
      case 'initialize' ||
          'areNotificationsEnabled' ||
          'requestNotificationsPermission':
        return true;
      case 'canScheduleExactNotifications':
        return exactAllowed;
      case 'getNotificationChannels':
        return [
          if (channelOff case final id?)
            {
              'id': id,
              'name': id,
              'showBadge': true,
              'importance': 0,
              'bypassDnd': false,
              'playSound': true,
              'enableVibration': true,
              'enableLights': false,
              'ledColor': 0,
              'audioAttributesUsage': 4,
            },
        ];
    }
    return null;
  }
}

class _Shown {
  _Shown(this.arguments, this.since);

  final Map<Object?, Object?> arguments;
  final DateTime since;

  Map<Object?, Object?> get details => AndroidNotifications._details(arguments);

  /// `FLAG_INSISTENT`: the sound repeats as long as it is shown.
  bool get rings =>
      details['silent'] != true &&
      (details['additionalFlags'] as List<Object?>? ?? const []).contains(4);

  DateTime? get end => switch (details['timeoutAfter']) {
    final int ms => since.add(Duration(milliseconds: ms)),
    _ => null,
  };
}

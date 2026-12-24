import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';

/// Android's side of the package flutter_local_notifications: the list of
/// planned reminders and the shown ones, behind the package's method
/// channel. With it a test uses the real `PluginReminders` and looks at what
/// is planned and shown.
///
/// The package compares with the real clock and refuses a time that has
/// passed, so the tests using this play in 2090.
class AndroidNotifications {
  AndroidNotifications() {
    AndroidFlutterLocalNotificationsPlugin.registerWith();
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(_channel, _answer);
    addTearDown(() => messenger.setMockMethodCallHandler(_channel, null));
  }

  static const _channel = MethodChannel(
    'dexterous.com/flutter/local_notifications',
  );

  final calls = <MethodCall>[];
  final _pending = <int, Map<Object?, Object?>>{};
  final _shown = <int, Map<Object?, Object?>>{};

  /// IDs still planned, also those that are due and held back.
  Set<int> get pending => _pending.keys.toSet();
  Set<int> get shown => _shown.keys.toSet();

  /// The error of planning the n-th reminder from now on (1 is the next).
  final planningFails = <int, PlatformException>{};
  var _planned = 0;

  /// Android shows what it had held back until [time].
  void showDue(DateTime time) {
    for (final id in [..._pending.keys]) {
      final planned = _pending[id]!;
      if (_dueAt(planned).isAfter(time)) continue;
      _pending.remove(id);
      _shown[id] = planned;
    }
  }

  static DateTime _dueAt(Map<Object?, Object?> planned) =>
      DateTime.parse('${planned['scheduledDateTime']}Z');

  Future<Object?> _answer(MethodCall call) async {
    calls.add(call);
    switch (call.method) {
      case 'zonedSchedule':
        if (planningFails[++_planned] case final error?) throw error;
        final planned = call.arguments as Map<Object?, Object?>;
        _pending[planned['id']! as int] = planned;
      case 'show':
        final shown = call.arguments as Map<Object?, Object?>;
        _shown[shown['id']! as int] = shown;
      case 'cancel':
        final id = (call.arguments as Map<Object?, Object?>)['id'];
        _pending.remove(id);
        _shown.remove(id);
      case 'cancelAll':
        _pending.clear();
        _shown.clear();
      case 'cancelAllPendingNotifications':
        _pending.clear();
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
              for (final key in ['id', 'title', 'body']) key: shown[key],
            },
        ];
    }
    return null;
  }
}

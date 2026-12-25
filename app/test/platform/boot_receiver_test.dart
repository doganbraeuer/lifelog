// The boot receiver of the app (ReminderBootReceiver.kt) takes the place of
// the one of flutter_local_notifications and changes the list the package
// stores. No Android runs here: these tests hold together what is written
// down in several places.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lifelog/platform/reminders.dart';
import 'package:lifelog/reminders/reminder_plan.dart';

void main() {
  const source = 'android/app/src/main';
  final receiver = File(
    '$source/kotlin/at/ac/plus/lifelog/ReminderBootReceiver.kt',
  ).readAsStringSync();

  test('flutter_local_notifications is the version it was written for', () {
    final lock = File('pubspec.lock').readAsLinesSync();
    final package = lock.indexOf('  flutter_local_notifications:');
    final version = lock
        .skip(package)
        .firstWhere((line) => line.trim().startsWith('version:'));
    expect(
      version.trim(),
      'version: "23.0.4"',
      reason:
          'ReminderBootReceiver.kt relies on what the package keeps to '
          'itself. In the Java code of the new version look at '
          'ScheduledNotificationBootReceiver (still public and not final, '
          'the same four actions in its README) and at '
          'FlutterLocalNotificationsPlugin (the list is still in the '
          'preferences "scheduled_notifications" under the same key, as a '
          'JSON list) and NotificationDetails (scheduledDateTime, '
          'timeZoneName, channelId and the fields of a repeated one have '
          'the same names). Then restart a phone with reminders ahead and '
          'with one of the day before: the first ones come, the old one '
          'does not. Only then change the version here and in the comment '
          'of the receiver.',
    );
    expect(receiver, contains('version 23.0.4'));
  });

  test('the manifest names it, and the one of the package no more', () {
    final manifest = File('$source/AndroidManifest.xml').readAsStringSync();
    final receivers = [
      for (final match in RegExp(
        r'<receiver[^>]*/>|<receiver.*?</receiver>',
        dotAll: true,
      ).allMatches(manifest))
        match[0]!,
    ];
    String? named(String name) =>
        receivers.where((r) => r.contains('android:name="$name"')).firstOrNull;
    final own = named('.ReminderBootReceiver');
    expect(own, isNotNull);
    for (final action in [
      'android.intent.action.BOOT_COMPLETED',
      'android.intent.action.MY_PACKAGE_REPLACED',
      'android.intent.action.QUICKBOOT_POWERON',
      'com.htc.intent.action.QUICKBOOT_POWERON',
    ]) {
      expect(own, contains('<action android:name="$action"/>'));
    }
    expect(
      named(
        'com.dexterous.flutterlocalnotifications.'
        'ScheduledNotificationBootReceiver',
      ),
      isNull,
    );
  });

  test('it has the limits and the channel of the plan', () {
    expect(
      receiver,
      contains(
        'RING_LATE_AT_MOST = Duration.ofHours(${ringLateAtMost.inHours})',
      ),
    );
    expect(
      receiver,
      contains(
        'REMINDER_LATE_AT_MOST = '
        'Duration.ofHours(${reminderLateAtMost.inHours})',
      ),
    );
    expect(receiver, contains('RING_CHANNEL = "${alarmTone.channelId}"'));
  });
}

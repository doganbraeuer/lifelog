// What the phone gets around a reminder, in the app's language: Android's
// channel, the buttons, the categories of iOS. The plugin's method channel
// is replaced, so nothing here needs a phone.
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifelog/l10n/app_localizations.dart';
import 'package:lifelog/platform/reminders.dart';
import 'package:lifelog/reminders/reminder_plan.dart';

import '../helpers.dart';

/// Far ahead, because the plugin compares with the phone's clock.
PlannedReminder reminder({bool withAmountButton = false}) => PlannedReminder(
  id: 4711,
  dueAt: DateTime.utc(2090, 11, 23, 19),
  module: 'health',
  routineId: '6742c5d7e8f9a0b1c2d3e4f5',
  title: 'Wasser',
  body: '20:00',
  withAmountButton: withAmountButton,
);

void main() {
  group('Android\'s buttons', () {
    List<AndroidNotificationAction> actions(
      AppLocalizations l, {
      bool withAmountButton = true,
      bool inBackground = true,
    }) => reminderDetails(
      l,
      withAmountButton: withAmountButton,
      inBackground: inBackground,
    ).android!.actions!;

    List<(String, String)> labels(List<AndroidNotificationAction> actions) => [
      for (final action in actions) (action.id, action.title),
    ];

    test('in every language, the same IDs', () {
      expect(labels(actions(de)), [
        ('done', 'Ja'),
        ('skipped', 'Nein'),
        ('amount', 'Andere Menge'),
      ]);
      expect(labels(actions(en)), [
        ('done', 'Yes'),
        ('skipped', 'No'),
        ('amount', 'Other amount'),
      ]);
    });

    test('without an amount: only „Yes“ and „No“', () {
      expect(labels(actions(en, withAmountButton: false)), [
        ('done', 'Yes'),
        ('skipped', 'No'),
      ]);
    });

    test('„Yes“ and „No“ open the app only without the background', () {
      for (final l in [de, en]) {
        expect(
          [for (final a in actions(l)) a.showsUserInterface],
          [false, false, true],
        );
        expect(
          [for (final a in actions(l)) a.cancelNotification],
          [false, false, true],
        );
        expect(
          [
            for (final a in actions(l, inBackground: false))
              a.showsUserInterface && a.cancelNotification,
          ],
          [true, true, true],
        );
      }
    });
  });

  test('Android\'s channel: the language changes only its name', () {
    final german = reminderChannel(de);
    final english = reminderChannel(en);
    expect(german.name, 'Erinnerungen an Routinen');
    expect(german.description, 'Erinnert an die Termine deiner Routinen.');
    expect(english.name, 'Routine reminders');
    expect(english.description, 'Reminds you when your routines are due.');
    // Phones already have a channel with this ID.
    expect(german.id, 'routine_reminders');
    expect(english.id, german.id);
    expect(english.importance, german.importance);

    // A reminder creates the same channel if it is missing.
    final android = reminderDetails(
      en,
      withAmountButton: false,
      inBackground: true,
    ).android!;
    expect(android.channelId, english.id);
    expect(android.channelName, english.name);
    expect(android.channelDescription, english.description);
    expect(android.importance, english.importance);
    expect(android.playSound, english.playSound);
    expect(android.enableVibration, english.enableVibration);
    expect(android.channelShowBadge, english.showBadge);
  });

  test('the categories of iOS', () {
    List<List<(String, String)>> labels(
      AppLocalizations l, {
      bool inBackground = true,
    }) => [
      for (final category in reminderCategories(l, inBackground: inBackground))
        [
          for (final action in category.actions)
            (
              action.title,
              action.options.contains(DarwinNotificationActionOption.foreground)
                  ? 'app'
                  : 'background',
            ),
        ],
    ];

    expect(labels(de), [
      [('Ja', 'background'), ('Nein', 'background')],
      [('Ja', 'background'), ('Nein', 'background'), ('Andere Menge', 'app')],
    ]);
    expect(labels(en, inBackground: false), [
      [('Yes', 'app'), ('No', 'app')],
      [('Yes', 'app'), ('No', 'app'), ('Other amount', 'app')],
    ]);
    // A reminder names one of them.
    for (final withAmountButton in [false, true]) {
      expect(
        reminderDetails(
          en,
          withAmountButton: withAmountButton,
          inBackground: true,
        ).iOS!.categoryIdentifier,
        reminderCategories(
          en,
          inBackground: true,
        )[withAmountButton ? 1 : 0].identifier,
      );
    }
  });

  group('the plugin on Android', () {
    const channel = MethodChannel('dexterous.com/flutter/local_notifications');
    late List<MethodCall> calls;
    late AppLocalizations language;
    late PluginReminders reminders;

    setUp(() {
      calls = [];
      language = de;
      reminders = PluginReminders(texts: () => language);
      AndroidFlutterLocalNotificationsPlugin.registerWith();
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    });

    Map<Object?, Object?> argumentsOf(String method) =>
        calls.singleWhere((call) => call.method == method).arguments
            as Map<Object?, Object?>;

    /// The name of the channel and of the buttons sent by [method].
    void expectTexts(String method, AppLocalizations l) {
      final created = argumentsOf('createNotificationChannel');
      expect(created['id'], 'routine_reminders');
      expect(created['name'], l.reminderChannelName);
      expect(created['description'], l.reminderChannelDescription);
      final details =
          argumentsOf(method)['platformSpecifics']! as Map<Object?, Object?>;
      expect(details['channelName'], l.reminderChannelName);
      expect(
        [
          for (final action in details['actions']! as List<Object?>)
            (action! as Map<Object?, Object?>)['title'],
        ],
        [l.routineYes, l.routineNo, l.routineOtherAmount],
      );
    }

    test('a plan names the channel and the buttons in the language of '
        'now', () async {
      final plan = [reminder(withAmountButton: true)];
      await reminders.apply(plan, cancel: const {}, remove: const {});
      expectTexts('zonedSchedule', de);

      calls.clear();
      language = en;
      await reminders.apply(plan, cancel: const {}, remove: const {});
      expectTexts('zonedSchedule', en);
      // First, so that a failure keeps the old plan.
      expect(calls.first.method, 'createNotificationChannel');
    });

    test('a plan without reminders names the channel too', () async {
      language = en;
      await reminders.apply(const [], cancel: const {}, remove: const {});
      expect(
        argumentsOf('createNotificationChannel')['name'],
        'Routine reminders',
      );
    });

    test('a reminder shown at once (debug) too', () async {
      language = en;
      await reminders.showNow(reminder(withAmountButton: true));
      expectTexts('show', en);
    });
  });
}

// The reminders in the app's language, planned by the app and by the
// reminder buttons in the background, and planned anew when the language
// changes. Buttons and Android's channel: platform/reminders_test. The German
// texts word for word: routine_german_test. The name and the unit of a
// routine are what the user typed and stay German.
import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:lifelog/api/mock_api_client.dart';
import 'package:lifelog/l10n/app_localizations.dart';
import 'package:lifelog/main.dart';
import 'package:lifelog/model/plain_date.dart';
import 'package:lifelog/model/routine.dart';
import 'package:lifelog/platform/reminders.dart';
import 'package:lifelog/reminders/reminder_action.dart';
import 'package:lifelog/reminders/reminder_plan.dart';
import 'package:lifelog/session/session_store.dart';
import 'package:lifelog/settings/display_settings.dart';

import '../api/http_api_client_test.dart' show jsonResponse, testBase;
import '../api/http_auth_test.dart' show anyEndpoint, dummyToken;
import '../helpers.dart';
import '../model/routine_test.dart' show bloodPressureJson, waterJson;
import 'frame_language_test.dart' show usePhoneInEnglish;

/// Water with [amount] ml, and the blood pressure without an amount.
Routine water([double amount = 250]) => Routine.fromJson(
  (jsonDecode(waterJson) as Map<String, dynamic>)..['amount'] = amount,
);
final pressure = Routine.fromJson(
  jsonDecode(bloodPressureJson) as Map<String, dynamic>,
);

/// Open on 23 November 2026, 20:00 in Vienna.
Occurrence tonight(Routine routine) => Occurrence(
  routineId: routine.id,
  dueAt: DateTime.utc(2026, 11, 23, 19),
  date: PlainDate(2026, 11, 23),
  time: '20:00',
  status: OccurrenceStatus.open,
  logId: null,
);

final now = DateTime.utc(2026, 11, 23, 9, 30);

/// Reminders whose [apply] can be held, like the plugin that plans one
/// reminder after the other.
class _HeldReminders extends FakeReminders {
  Completer<void>? gate;

  @override
  Future<bool> apply(
    List<PlannedReminder> plan, {
    required Set<int> cancel,
    required Set<int> remove,
  }) async {
    await gate?.future;
    return super.apply(plan, cancel: cancel, remove: remove);
  }
}

void main() {
  group('the text', () {
    PlannedReminder plan(
      AppLocalizations l10n,
      Routine routine, {
      bool isIOS = false,
    }) => planReminders(
      l10n: l10n,
      occurrences: [tonight(routine)],
      routines: [routine],
      now: now,
      isIOS: isIOS,
    ).single;

    test('Android: the name as the user typed it, time and question', () {
      expect(plan(en, pressure).title, 'Blutdruck messen');
      expect(plan(en, pressure).body, '20:00 – done?');
      expect(plan(de, pressure).title, 'Blutdruck messen');
      expect(plan(de, pressure).body, '20:00 – erledigt?');
    });

    test('with an amount, written as in the language', () {
      expect(plan(en, water()).body, '20:00 · 250 ml – done?');
      expect(plan(en, water(1250)).body, '20:00 · 1,250 ml – done?');
      expect(plan(en, water(0.5)).body, '20:00 · 0.5 ml – done?');
      expect(plan(de, water()).body, '20:00 · 250 ml – erledigt?');
      expect(plan(de, water(1250)).body, '20:00 · 1.250 ml – erledigt?');
      expect(plan(de, water(0.5)).body, '20:00 · 0,5 ml – erledigt?');
    });

    test('iPhone: no name', () {
      final english = plan(en, water(), isIOS: true);
      expect(english.title, 'Lifelog: Reminder');
      expect(english.body, 'Time for your routine · 20:00');
      final german = plan(de, water(), isIOS: true);
      expect(german.title, 'Lifelog: Erinnerung');
      expect(german.body, 'Zeit für deine Routine · 20:00');
    });

    test('the language changes nothing else', () {
      for (final routine in [water(), pressure]) {
        final english = plan(en, routine);
        final german = plan(de, routine);
        expect(english.id, german.id);
        expect(english.dueAt, german.dueAt);
        expect(english.payload, german.payload);
        expect(english.withAmountButton, german.withAmountButton);
      }
    });

    test('„Show next reminder now“ (debug)', () {
      PlannedReminder next(AppLocalizations l10n) => reminderForToday(
        l10n: l10n,
        occurrences: [tonight(pressure)],
        routines: [pressure],
        today: PlainDate(2026, 11, 23),
        now: now,
        isIOS: false,
      )!;
      expect(next(en).body, '20:00 – done?');
      expect(next(de).body, '20:00 – erledigt?');
    });
  });

  group('the app', () {
    testWidgets('plans in the phone\'s language', (tester) async {
      usePhoneInEnglish(tester);
      final reminders = FakeReminders();
      await tester.pumpWidget(testApp(fastMock(), reminders: reminders));
      await tester.pumpAndSettle();

      expect(reminders.plans, hasLength(1));
      expect(reminders.planned.first.title, 'Wasser');
      expect(reminders.planned.first.body, '11:00 · 250 ml – done?');
      for (final reminder in reminders.planned) {
        expect(reminder.body, endsWith(' – done?'));
      }
    });

    testWidgets('plans in the chosen language, not the phone\'s', (
      tester,
    ) async {
      usePhoneInEnglish(tester);
      final reminders = FakeReminders();
      await tester.pumpWidget(
        testApp(
          fastMock(),
          reminders: reminders,
          displaySettingsStore: MemoryDisplaySettingsStore(
            jsonEncode({'iconSize': 'normal', 'language': 'de'}),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(reminders.planned.first.body, '11:00 · 250 ml – erledigt?');
    });

    testWidgets('„Show next reminder now“ in the settings', (tester) async {
      usePhoneInEnglish(tester);
      final reminders = FakeReminders();
      await tester.pumpWidget(testApp(fastMock(), reminders: reminders));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Settings'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Show next reminder now'));
      await tester.pumpAndSettle();

      expect(reminders.shownNow.single.body, '11:00 · 250 ml – done?');
    });
  });

  group('another language while the app runs', () {
    late FakeReminders reminders;

    /// The app on a German phone, with the first plan in German, unless
    /// [stored] chooses another language.
    Future<void> start(
      WidgetTester tester, {
      MockApiClient? mock,
      SessionStore? session,
      String? stored,
      FakeReminders? fake,
    }) async {
      reminders = fake ?? FakeReminders();
      useLargeScreen(tester);
      await tester.pumpWidget(
        testApp(
          mock ?? fastMock(),
          store: session,
          reminders: reminders,
          displaySettingsStore: MemoryDisplaySettingsStore(
            stored == null ? null : jsonEncode({'language': stored}),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    DisplaySettings settings(WidgetTester tester) =>
        tester.widget<LifelogApp>(find.byType(LifelogApp)).displaySettings;

    Future<void> choose(WidgetTester tester, String? language) async {
      await settings(tester).setLanguage(language);
      await tester.pumpAndSettle();
    }

    Future<void> switchPhone(WidgetTester tester, Locale locale) async {
      tester.platformDispatcher.localesTestValue = [locale];
      await tester.pumpAndSettle();
    }

    const german = '11:00 · 250 ml – erledigt?';
    const english = '11:00 · 250 ml – done?';

    /// The text of the next reminder in every plan so far.
    List<String> bodies() => [
      for (final plan in reminders.plans) plan.first.body,
    ];

    testWidgets('in the settings: planned anew each time', (tester) async {
      await start(tester);
      expect(bodies(), [german]);
      await choose(tester, 'en');
      expect(bodies(), [german, english]);
      await choose(tester, null); // „Wie am Handy“, German
      expect(bodies(), [german, english, german]);
      // All of them, and the same ones.
      expect(reminders.plans[1], hasLength(reminders.plans[0].length));
      expect(
        [for (final r in reminders.plans[1]) r.id],
        [for (final r in reminders.plans[0]) r.id],
      );
    });

    testWidgets('by a tap in the settings', (tester) async {
      await start(tester);
      await tester.tap(find.byTooltip('Einstellungen'));
      await tester.pumpAndSettle();
      final choice = find.byKey(const ValueKey('language-en'));
      await tester.ensureVisible(choice);
      await tester.pumpAndSettle();
      await tester.tap(choice);
      await tester.pumpAndSettle();
      expect(bodies(), [german, english]);
    });

    testWidgets('on the phone, with „Wie am Handy“', (tester) async {
      await start(tester);
      await switchPhone(tester, const Locale('en', 'GB'));
      expect(bodies(), [german, english]);
      await switchPhone(tester, const Locale('de', 'DE'));
      expect(bodies(), [german, english, german]);
    });

    testWidgets('on the phone, with a chosen language: no new plan', (
      tester,
    ) async {
      await start(tester, stored: 'de');
      await switchPhone(tester, const Locale('en', 'US'));
      expect(bodies(), [german]);
    });

    testWidgets('the same language in other words: no new plan', (
      tester,
    ) async {
      await start(tester);
      await choose(tester, 'de'); // „Deutsch“ instead of „Wie am Handy“
      await choose(tester, null);
      await switchPhone(tester, const Locale('de', 'CH'));
      expect(bodies(), [german]);
      // Two languages the app does not ship: English both times.
      await switchPhone(tester, const Locale('fr', 'FR'));
      await switchPhone(tester, const Locale('it', 'IT'));
      expect(bodies(), [german, english]);
    });

    testWidgets('the icon size: no new plan', (tester) async {
      await start(tester);
      await settings(tester).setIconSize(IconSize.large);
      await tester.pumpAndSettle();
      expect(bodies(), [german]);
    });

    testWidgets('logged out: no plan', (tester) async {
      await start(
        tester,
        mock: fastMock(signedIn: false),
        session: FakeSessionStore(),
      );
      reminders.plans.clear();
      await choose(tester, 'en');
      await switchPhone(tester, const Locale('fr', 'FR'));
      expect(reminders.plans, isEmpty);
    });

    testWidgets('without the permission: no plan', (tester) async {
      await start(
        tester,
        fake: FakeReminders(permissionAnswer: ReminderPermission.denied),
      );
      await choose(tester, 'en');
      expect(reminders.plans, isEmpty);
    });

    testWidgets('without network: the old plan stays, the next sync plans in '
        'the new language', (tester) async {
      final mock = fastMock();
      await start(tester, mock: mock);
      mock.simulateError = true;
      await choose(tester, 'en');
      expect(bodies(), [german]);

      mock.simulateError = false;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(bodies(), [german, english]);
    });

    testWidgets('while a plan is being applied: once more afterwards', (
      tester,
    ) async {
      final held = _HeldReminders();
      await start(tester, fake: held);
      held.gate = Completer<void>();
      await choose(tester, 'en'); // waits in the middle of the English plan
      expect(bodies(), [german]);
      await choose(tester, 'de');
      held.gate!.complete();
      await tester.pumpAndSettle();
      expect(bodies(), [german, english, german]);
    });

    testWidgets('after the app is closed: nothing happens', (tester) async {
      await start(tester);
      final display = settings(tester);
      await tester.pumpWidget(const SizedBox.shrink());
      await display.setLanguage('en');
      await switchPhone(tester, const Locale('en', 'US'));
      expect(bodies(), [german]);
    });
  });

  group('a reminder button in the background', () {
    /// Presses „Yes“ on the blood pressure in the morning, and returns the
    /// reminders planned anew and the texts the plugin would get.
    Future<(FakeReminders, AppLocalizations)> press({
      String? stored,
      required Locale phone,
    }) async {
      final reminders = FakeReminders();
      late AppLocalizations texts;
      final logged = await logInBackground(
        ReminderTap(
          module: 'health',
          routineId: pressure.id,
          dueAt: DateTime.utc(2026, 11, 23, 7),
          actionId: reminderActionDone,
          notificationId: 4711,
        ),
        baseUrl: testBase,
        store: FakeSessionStore(
          StoredSession(token: dummyToken, expiresAt: farFuture),
        ),
        createReminders: (l10n) {
          texts = l10n;
          return reminders;
        },
        modules: const ['health'],
        clock: () => now,
        isIOS: false,
        displayStore: MemoryDisplaySettingsStore(
          stored == null ? null : jsonEncode({'language': stored}),
        ),
        deviceLocales: [phone],
        // Open tonight according to occurrencesJson.
        client: MockClient((request) async {
          final path = request.url.path;
          return request.method == 'GET' && path.endsWith('/routines')
              ? jsonResponse({
                  'routines': [jsonDecode(bloodPressureJson)],
                  'count': 1,
                })
              : await anyEndpoint(request);
        }),
      );
      expect(logged, isTrue);
      expect(reminders.plans, hasLength(1));
      return (reminders, texts);
    }

    for (final (name, stored, phone, texts) in [
      ('the chosen language', 'en', const Locale('de', 'AT'), en),
      ('the chosen language', 'de', const Locale('en', 'US'), de),
      ('the phone\'s language', null, const Locale('de', 'AT'), de),
      ('the phone\'s language', null, const Locale('en', 'US'), en),
      ('a language the app does not ship', null, const Locale('fr'), en),
    ]) {
      test('plans anew as the app would: $name, $stored, $phone', () async {
        final (reminders, l10n) = await press(stored: stored, phone: phone);
        expect(l10n.localeName, texts.localeName);
        final inTheApp = planReminders(
          l10n: texts,
          occurrences: [tonight(pressure)],
          routines: [pressure],
          now: now,
          isIOS: false,
        ).single;
        expect(reminders.planned.single.title, inTheApp.title);
        expect(reminders.planned.single.body, inTheApp.body);
        expect(
          reminders.planned.single.body,
          texts == en ? '20:00 – done?' : '20:00 – erledigt?',
        );
      });
    }
  });
}

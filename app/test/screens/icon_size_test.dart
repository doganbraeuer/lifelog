// „Symbolgröße“ under „Einstellungen“: Normal, Groß, Sehr groß for the
// status icons in the timeline, the entry screen and the review series.
// Stored on the device, kept after logout; nothing overflows at 360 dp.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifelog/api/api_client.dart';
import 'package:lifelog/api/mock_api_client.dart';
import 'package:lifelog/screens/login_screen.dart';
import 'package:lifelog/screens/timeline_screen.dart';
import 'package:lifelog/settings/display_settings.dart';
import 'package:lifelog/widgets/status_icon.dart';

import '../helpers.dart';

/// The mock with a clock the test moves, signed in as admin.
class ClockMock extends MockApiClient {
  ClockMock()
    : super(
        delay: Duration.zero,
        uploadDelay: Duration.zero,
        transcriptionDelay: Duration.zero,
        backgroundDelay: const Duration(seconds: 20),
        clock: () => _now,
      ) {
    _now = mockNow;
    useToken(signInForTest('admin'));
  }

  static var _now = mockNow;

  void advance(Duration duration) => _now = _now.add(duration);
}

const failedName = 'unreadable_scan_befund.pdf';
const processingName = 'neu_arztbrief_2026-12-03.pdf';

/// Entries in all four states: a failed and a processing one besides the
/// sample entries (to check and in order).
Future<ClockMock> mockWithAllStates() async {
  final mock = ClockMock();
  await mock.upload(
    testPdf(failedName, 'failed').bytes,
    failedName,
    module: 'health',
    background: true,
  );
  mock.advance(const Duration(minutes: 1));
  await mock.upload(
    testPdf(processingName, 'processing').bytes,
    processingName,
    module: 'health',
    background: true,
  );
  return mock;
}

String storedAs(IconSize size) => jsonEncode({'iconSize': size.name});

/// 360 dp wide, tall enough for the whole timeline; font size [scale]. With
/// large text the line below the app bar may take two lines.
void usePhone(WidgetTester tester, {double scale = 1.0}) {
  tester.view.physicalSize = const Size(360, 2800);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  tester.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
}

Future<void> openSettings(WidgetTester tester) async {
  await tester.tap(find.byTooltip('Einstellungen'));
  await tester.pumpAndSettle();
}

Future<void> chooseIconSize(WidgetTester tester, IconSize size) async {
  final option = find.byKey(ValueKey('iconSize-${size.name}'));
  await tester.ensureVisible(option);
  await tester.pumpAndSettle();
  await tester.tap(option);
  await tester.pumpAndSettle();
}

/// Sizes of the four icons in the preview of the settings.
List<Size> previewSizes(WidgetTester tester) => [
  for (final element
      in find
          .descendant(
            of: find.byKey(const Key('iconSizePreview')),
            matching: find.byType(EntryStatusIcon),
          )
          .evaluate())
    tester.getSize(find.byWidget(element.widget)),
];

/// Every status slot of the timeline.
Finder statusSlots() => find.byWidgetPredicate(
  (w) =>
      w.key is ValueKey<String> &&
      (w.key! as ValueKey<String>).value.startsWith('status-'),
);

void main() {
  group('the setting', () {
    testWidgets('„Normal“ by default; the preview shows the four icons; '
        '„Groß“ and „Sehr groß“ change it at once and are stored', (
      tester,
    ) async {
      useLargeScreen(tester);
      final store = MemoryDisplaySettingsStore();
      await tester.pumpWidget(testApp(fastMock(), displaySettingsStore: store));
      await tester.pumpAndSettle();
      await openSettings(tester);

      expect(find.text('Symbolgröße'), findsOneWidget);
      for (final size in IconSize.values) {
        expect(find.text(size.label(de)), findsOneWidget);
      }
      final radios = find.byType(RadioListTile<IconSize>);
      expect(radios, findsNWidgets(3));
      expect(
        tester
            .widget<RadioGroup<IconSize>>(find.byType(RadioGroup<IconSize>))
            .groupValue,
        IconSize.normal,
      );
      for (final label in [
        'Wird verarbeitet',
        'Fehlgeschlagen',
        'Bitte prüfen',
        'In Ordnung',
      ]) {
        expect(find.text(label), findsOneWidget, reason: label);
      }
      expect(previewSizes(tester), List.filled(4, const Size(24, 24)));
      // Still: the preview does not spin (the test could not settle).
      expect(tester.binding.hasScheduledFrame, isFalse);

      await chooseIconSize(tester, IconSize.large);
      expect(previewSizes(tester), List.filled(4, const Size(32, 32)));
      expect(store.json, storedAs(IconSize.large));

      await chooseIconSize(tester, IconSize.extraLarge);
      expect(previewSizes(tester), List.filled(4, const Size(40, 40)));
      expect(store.json, storedAs(IconSize.extraLarge));
    });

    testWidgets('a stored size applies from the start; the check is two '
        'thirds of it', (tester) async {
      usePhone(tester);
      turnOffAnimations(tester);
      final mock = await mockWithAllStates();
      await tester.pumpWidget(
        testApp(
          mock,
          displaySettingsStore: MemoryDisplaySettingsStore(
            storedAs(IconSize.extraLarge),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await openHealth(tester);

      for (final element in statusSlots().evaluate()) {
        expect(
          tester.getSize(find.byWidget(element.widget)),
          const Size(40, 40),
        );
      }
      final check = tester.widget<Icon>(
        find
            .descendant(of: statusSlots(), matching: find.byIcon(Icons.check))
            .first,
      );
      expect(check.size, closeTo(40 * 2 / 3, 0.01));
    });

    testWidgets('a broken file: „Normal“', (tester) async {
      usePhone(tester);
      turnOffAnimations(tester);
      await tester.pumpWidget(
        testApp(
          await mockWithAllStates(),
          displaySettingsStore: MemoryDisplaySettingsStore('{kaputt'),
        ),
      );
      await tester.pumpAndSettle();
      await openHealth(tester);

      expect(tester.getSize(statusSlots().first), const Size(24, 24));
    });

    testWidgets('a change applies at once on an open timeline', (tester) async {
      usePhone(tester);
      turnOffAnimations(tester);
      await tester.pumpWidget(testApp(await mockWithAllStates()));
      await tester.pumpAndSettle();
      await openHealth(tester);
      expect(tester.getSize(statusSlots().first), const Size(24, 24));

      DisplaySettingsScope.maybeOf(tester.element(find.byType(TimelineScreen)))!
          .setIconSize(IconSize.large);
      await tester.pump();
      expect(tester.getSize(statusSlots().first), const Size(32, 32));
    });

    testWidgets('kept after logout: a display preference of the device', (
      tester,
    ) async {
      useLargeScreen(tester);
      final store = MemoryDisplaySettingsStore();
      final localData = FakeLocalData();
      await tester.pumpWidget(
        testApp(fastMock(), displaySettingsStore: store, localData: localData),
      );
      await tester.pumpAndSettle();
      await openSettings(tester);
      await chooseIconSize(tester, IconSize.large);

      await tester.tap(find.text('Abmelden'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Abmelden'));
      await tester.pumpAndSettle();

      expect(find.byType(LoginScreen), findsOneWidget);
      expect(localData.clears, 1);
      expect(store.json, storedAs(IconSize.large));
      expect(
        DisplaySettingsScope.maybeOf(tester.element(find.byType(LoginScreen)))!
            .iconSize,
        IconSize.large,
      );
    });
  });

  group('360 dp wide, nothing overflows', () {
    for (final size in IconSize.values) {
      for (final scale in [1.0, 1.5]) {
        testWidgets('${size.label(de)}, font size $scale: timeline, entries, '
            'series and settings', (tester) async {
          usePhone(tester, scale: scale);
          turnOffAnimations(tester);
          final mock = await mockWithAllStates();
          await tester.pumpWidget(
            testApp(
              mock,
              displaySettingsStore: MemoryDisplaySettingsStore(storedAs(size)),
            ),
          );
          await tester.pumpAndSettle();
          // „Bereiche“ with the preview first.
          await openSettings(tester);
          expect(
            previewSizes(tester),
            List.filled(4, Size.square(size.status)),
          );
          await tapBack(tester);
          await openHealth(tester);

          // Timeline: every slot as large as set, below the title line and
          // inside the screen.
          final entries = await mock.listEntries(
            module: 'health',
            status: ListStatus.all,
          );
          expect(entries.map(EntryStatusKind.of).toSet(), hasLength(4));
          for (final entry in entries) {
            final slot = find.byKey(ValueKey('status-${entry.id}'));
            final rect = tester.getRect(slot);
            expect(rect.size, Size.square(size.status), reason: entry.id);
            expect(rect.right, lessThanOrEqualTo(360), reason: entry.id);
            expect(
              rect.top,
              greaterThanOrEqualTo(
                tester
                    .getRect(find.byKey(ValueKey('titleLine-${entry.id}')))
                    .bottom,
              ),
              reason: entry.id,
            );
          }

          // Entry screen: processing and failed in their card.
          for (final name in [processingName, failedName]) {
            await tester.tap(findFileName(name));
            await tester.pumpAndSettle();
            expect(
              tester.getSize(find.byType(EntryStatusIcon)),
              Size.square(size.status),
              reason: name,
            );
            await tapBack(tester);
          }

          // Review series: the orange ! in the app bar.
          await tester.tap(find.byKey(const Key('reviewAll')));
          await tester.pumpAndSettle();
          final status = find.descendant(
            of: find.byKey(const Key('entryStatus')),
            matching: find.byType(EntryStatusIcon),
          );
          expect(tester.getSize(status), Size.square(size.status));
          expect(find.byIcon(Icons.priority_high), findsOneWidget);
          expect(tester.getRect(status).right, lessThanOrEqualTo(360));
          await tapBack(tester);

          // A read entry without anything to check: the check in the bar.
          final ok = entries.firstWhere(
            (e) => EntryStatusKind.of(e) == EntryStatusKind.ok,
          );
          final okRow = find.byKey(ValueKey('entry-${ok.id}'));
          await tester.ensureVisible(okRow);
          await tester.pumpAndSettle();
          await tester.tap(okRow);
          await tester.pumpAndSettle();
          final okStatus = find.descendant(
            of: find.byKey(const Key('entryStatus')),
            matching: find.byType(EntryStatusIcon),
          );
          expect(tester.getSize(okStatus), Size.square(size.status));
          expect(
            find.descendant(of: okStatus, matching: find.byIcon(Icons.check)),
            findsOneWidget,
          );
          expect(tester.takeException(), isNull);
        });
      }
    }
  });

  test('the three sizes: 24, 32 and 40 dp', () {
    expect(IconSize.values.map((s) => s.status), [24, 32, 40]);
    expect(IconSize.values.map((s) => s.label(de)), [
      'Normal',
      'Groß',
      'Sehr groß',
    ]);
  });

  test('unknown or missing names: none', () {
    expect(IconSize.byName('large'), IconSize.large);
    expect(IconSize.byName('huge'), isNull);
    expect(IconSize.byName(null), isNull);
  });
}

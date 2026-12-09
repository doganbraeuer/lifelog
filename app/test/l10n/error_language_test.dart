// Error texts on the screens in the app's language (error_texts.dart): a
// screen error, the reason of a failed entry, a field error in the routine
// form and the pause of the upload queue. German stays as before
// (routines_screen_test, background_timeline_test, routine_form_test,
// limits_test).
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifelog/api/api_client.dart';
import 'package:lifelog/api/api_exception.dart';
import 'package:lifelog/model/plain_date.dart';
import 'package:lifelog/model/routine.dart';
import 'package:lifelog/screens/routine_form_screen.dart';
import 'package:lifelog/session/guarded_api_client.dart';

import '../helpers.dart';
import '../screens/routines_screen_test.dart' show inCard, navItem;

/// Refuses every new routine the way an older backend refuses an invalid
/// name: `400 INVALID_REQUEST` with `details.field` and without
/// `details.reason`.
/// The form checks the name itself, so the mock's own check never comes
/// into play there.
class NameRejectingApi extends GuardedApiClient {
  NameRejectingApi(super.inner)
    : super(onUnauthorized: () {}, onPasswordChangeRequired: () {});

  @override
  Future<Routine> createRoutine(NewRoutine routine) async =>
      throw const ApiException(
        httpStatus: 400,
        code: ErrorCode.invalidRequest,
        message: 'Der Name muss 1 bis 60 Zeichen lang sein.',
        details: {'field': 'name'},
      );
}

/// The app with the phone in English, on [tab] of „Health“.
Future<void> openInEnglish(
  WidgetTester tester,
  ApiClient api, {
  String? tab,
  FakeFileChooser? chooser,
}) async {
  tester.platformDispatcher.localesTestValue = const [Locale('en', 'US')];
  addTearDown(tester.platformDispatcher.clearLocalesTestValue);
  useLargeScreen(tester);
  await tester.pumpWidget(testApp(api, chooser: chooser));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Health'));
  await tester.pumpAndSettle();
  if (tab != null) {
    await tester.tap(navItem(tab));
    await tester.pumpAndSettle();
  }
}

void main() {
  testWidgets('routines: an error of the backend', (tester) async {
    final mock = fastMock();
    await openInEnglish(tester, mock, tab: 'Routines');
    mock.simulateError = true;
    await tester.tap(inCard('Blutdruck messen', find.text('Yes')));
    await tester.pumpAndSettle();

    expect(
      find.text('Something went wrong on the server. Please try again later.'),
      findsWidgets,
    );
    expect(find.textContaining('Im Backend'), findsNothing);
  });

  testWidgets('timeline: the reason of a failed entry', (tester) async {
    final mock = fastMock();
    final entry = await mock.upload(
      testPdf('unreadable.pdf').bytes,
      'unreadable.pdf',
      module: 'health',
      background: true,
    );
    turnOffAnimations(tester);
    await openInEnglish(tester, mock);

    final row = find.byKey(ValueKey('entry-${entry.id}'));
    expect(
      find.descendant(
        of: row,
        matching: find.text('No readable document found. Try a sharper photo.'),
      ),
      findsOneWidget,
    );
    final failed = await mock.getEntry(entry.id);
    expect(find.text(failed.error!.message), findsNothing);
  });

  testWidgets('routine form: a field error of the server without reason', (
    tester,
  ) async {
    useLargeScreen(tester);
    await tester.pumpWidget(
      localizedApp(
        RoutineFormScreen(
          api: NameRejectingApi(fastMock(withSampleData: false)),
          moduleId: 'health',
          today: PlainDate(2026, 11, 4),
        ),
        locale: const Locale('en'),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('routine-name')), 'Tee');
    await tester.ensureVisible(find.text('Save'));
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(
      find.text('The name must be 1 to 60 characters long.'),
      findsOneWidget,
    );
    expect(
      find.text('Der Name muss 1 bis 60 Zeichen lang sein.'),
      findsNothing,
    );
  });

  testWidgets('upload: the daily limit pauses the queue', (tester) async {
    final chooser = FakeFileChooser()
      ..pdfs = [testPdf('limitreached.pdf'), testPdf('b.pdf')];
    await openInEnglish(tester, fastMock(), tab: 'Upload', chooser: chooser);
    // The upload page is English since i18n PR 6.
    await tester.tap(find.text('Choose PDFs'));
    await tester.pumpAndSettle();
    final upload = find.widgetWithText(FilledButton, 'Upload (2)');
    await tester.ensureVisible(upload);
    await tester.pumpAndSettle();
    await tester.tap(upload);
    await tester.pumpAndSettle();

    final card = find.byKey(const Key('queueCard'));
    expect(
      find.descendant(
        of: card,
        matching: find.text(
          "You've reached your daily limit. You can continue tomorrow.",
        ),
      ),
      findsOneWidget,
    );
    expect(find.textContaining('Tageslimit'), findsNothing);
  });
}

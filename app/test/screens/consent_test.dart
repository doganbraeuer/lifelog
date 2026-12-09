// Consent notice (docs/API.md 3.15).
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifelog/api/mock_api_client.dart';
import 'package:lifelog/session/consent_text.dart';

import '../helpers.dart';

void main() {
  testWidgets('shows the whole text, scrollable, with the version', (
    tester,
  ) async {
    final mock = fastMock();
    await tester.pumpWidget(
      testApp(mock, store: signedInStore(mock, consent: false)),
    );
    await tester.pumpAndSettle();

    expect(find.text('Bevor du startest'), findsOneWidget);
    expect(find.byType(Scrollable), findsWidgets);
    await tester.scrollUntilVisible(find.text('Version $consentVersion'), 200);
    expect(find.textContaining('dylan.mueller@stud.plus.ac.at'), findsOne);
  });

  testWidgets('„Zustimmen“ sends the version and opens the app', (
    tester,
  ) async {
    final mock = fastMock();
    await tester.pumpWidget(
      testApp(mock, store: signedInStore(mock, consent: false)),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(FilledButton, 'Zustimmen'));
    await tester.pumpAndSettle();

    expect(mock.userForTest('admin').consentVersion, consentVersion);
    expect(find.text('Gesundheit'), findsOneWidget);
  });

  testWidgets('„Nicht jetzt“ logs out', (tester) async {
    final mock = fastMock(signedIn: false);
    final store = await startSignedOut(tester, mock);
    await logIn(tester, 'admin', MockApiClient.mockAdminPassword);

    await tester.tap(find.widgetWithText(OutlinedButton, 'Nicht jetzt'));
    await tester.pumpAndSettle();

    expect(store.session, isNull);
    expect(usernameField(), findsOneWidget);
    expect(mock.userForTest('admin').consentVersion, isNull);
  });

  testWidgets('version 2026-12-09: who agreed to 2026-11-26 agrees again', (
    tester,
  ) async {
    expect(consentVersion, '2026-12-09');
    final mock = fastMock(signedIn: false);
    mock.setConsentVersion('admin', '2026-11-26');
    await startSignedOut(tester, mock);
    await logIn(tester, 'admin', MockApiClient.mockAdminPassword);

    // After the login the notice comes again, with the new paragraph.
    expect(find.text('Bevor du startest'), findsOneWidget);
    expect(find.text('Gesundheit'), findsNothing);
    expect(find.textContaining('netcup in Deutschland'), findsOneWidget);
    expect(find.textContaining('Routinen und Erinnerungen'), findsOneWidget);
    expect(
      find.textContaining('jede Nacht verschlüsselt', skipOffstage: false),
      findsOneWidget,
    );

    await tester.tap(find.widgetWithText(FilledButton, 'Zustimmen'));
    await tester.pumpAndSettle();

    expect(mock.userForTest('admin').consentVersion, '2026-12-09');
    expect(find.text('Gesundheit'), findsOneWidget);
  });

  testWidgets('an old version shows the notice again', (tester) async {
    final mock = fastMock();
    final store = signedInStore(mock);
    mock.setConsentVersion('admin', '2026-01-01');
    await tester.pumpWidget(testApp(mock, store: store));
    await tester.pumpAndSettle();

    expect(find.text('Bevor du startest'), findsOneWidget);
    expect(find.text('Gesundheit'), findsNothing);
  });
}

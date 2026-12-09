# lifelog

A new Flutter project.

## Getting Started

This project is a starting point for a Flutter application.

A few resources to get you started if this is your first Flutter project:

- [Learn Flutter](https://docs.flutter.dev/get-started/learn-flutter)
- [Write your first Flutter app](https://docs.flutter.dev/get-started/codelab)
- [Flutter learning resources](https://docs.flutter.dev/reference/learning-resources)

For help getting started with Flutter development, view the
[online documentation](https://docs.flutter.dev/), which offers tutorials,
samples, guidance on mobile development, and a full API reference.

## Texts and languages

Every text the user sees comes from `lib/l10n/app_<language>.arb`, never
from a string in the code. The template is `app_en.arb` (English): every
key has an `@` entry with a description (where it appears, its
placeholders, how long it may be). Wording follows `docs/GLOSSARY.md`,
section "UI terms". Document contents and what users type are never
translated.

- In the code: `context.l10n.settingsLanguageTitle` (`lib/l10n/l10n.dart`);
  without a `BuildContext`: `appLocalizationsFor(locale)`. Dates and numbers:
  `lib/l10n/formats.dart`.
- A new text: add the key with its `@` description to `app_en.arb` and the
  translation to every other `.arb` file.
- A new language is a new file, e.g. `app_fr.arb` with `"@@locale": "fr"`
  and every key of the template; no code changes. It appears in the
  settings under „Sprache“, marked „(Entwurf)“ until a native speaker has
  reviewed it and it is added to `reviewedLanguages`
  (`lib/l10n/app_language.dart`). `test/l10n/arb_test.dart` checks keys,
  placeholders and the language name; the tests must be green.
- Errors: the `message` of an `ApiException` or `EntryError` is never
  shown directly. `lib/l10n/error_texts.dart` gives the text in the app's
  language: `errorText(context.l10n, error)`, `entryErrorText` for a failed
  entry, `fieldErrorText` for `details.field` and `details.reason`. Codes
  with one fixed text come from the ARB files. Where backend and mock word
  the same thing differently, and for field errors without a known
  `reason`, German shows the server's `message` and other languages get
  their own sentence; an unknown code gets `errorGeneric` with the code.
  The app's own codes (`NETWORK_ERROR`, `UNEXPECTED_RESPONSE`,
  `PICK_FAILED`, `RECORDING_FAILED`) name their case in `details.cause`
  (`ErrorCause`). A new code needs a case there and in
  `test/l10n/error_texts_test.dart`.
  Where the app itself refuses something, it gives the details the text
  needs: chosen files over 10 MB carry their names in `details.fileNames`
  (`errorFilesTooLarge`).
- Logic returns enums, not sentences: `checkNewPassword` returns a
  `NewPasswordProblem`, the session a `SessionNotice`, a line of the upload
  queue a `QueueNotice` with a `QueueNoticeReason` (`textIn(l)` builds the
  sentence when it is shown; the server's reason goes through
  `errorText`). The text comes from the screen or from
  `lib/l10n/error_texts.dart` (`newPasswordProblemText`).
- Punctuation that differs between languages is part of the ARB text, not
  the code: the quotation marks around a question or an excerpt
  (`questionAsked`, `questionExcerpt`: „…“ in German, “…” in English).
  Only separators without letters stay in the code (` · `, ` / `).
- Fixed limits in a text („bis 10 MB“, „100 000 Zeichen“, „5 Minuten“)
  are written out in every ARB file, not formatted by the code;
  `test/l10n/upload_numbers_test.dart` checks them in every language
  against `maxFileSize`, `maxTextLength`, `maxRecordingSeconds` and
  `maxQuestionLength`. A changed limit means changing every `.arb` file.
- When the server finds nothing for a question (`found: false`), the app
  shows its own sentence (`questionNotFound`), not the server's `answer`.
- Routines: the sentences are in `lib/l10n/routine_texts.dart`, rules that
  are more than a text with placeholders (lists, singular and plural of a
  unit) in `lib/l10n/language_rules.dart`. A field for an amount is an
  `AmountField` (`lib/widgets/amount_field.dart`): it writes and reads the
  number in the app's language.
- Reminders: the phone keeps the text of a planned reminder, so a new
  language plans them again (`lib/main.dart`). The reminder buttons run in
  a background isolate without the app; `logInBackground`
  (`lib/reminders/reminder_action.dart`) reads the language there with
  `loadAppLocale`.
- Whole sentences, not glued words: a number goes into a plural message
  (`verificationSomeFound`, `timelineRetried`), a choice into a select
  (`entryCorrected` for value, unit or another field, `timelineSortLine`
  with two). A tooltip or button that names a field is a key of its own
  per field, because not every language can put the label in
  (`correctionIssuer`, `correctionClearValue`); only a detail's name, which
  is document content, is a placeholder (`correctionFact`). A percentage
  comes from `formatPercent`.
- Long words: `frame_overflow_test`, `routine_overflow_test`,
  `timeline_overflow_test` and `upload_overflow_test` (upload, voice note,
  questions, original) in `test/screens` lay the screens out in every
  language on a phone of 360 dp with large text. They run with animations
  off; an `AnimatedSize` there must be a `GlidingSize`
  (`lib/widgets/motion.dart`), because one with `Duration.zero` fails in
  its own layout.
- German stays word for word: for every screen moved to the ARB files, a
  `*_german_test` in `test/l10n` compares the German texts with the
  strings the code had before, and a `*_language_test` checks the screen
  in English with no German left.
- The consent notice (`consentP1` to `consentP7`): every change in
  substance, in any language, needs a new `consentVersion`
  (`lib/session/consent_text.dart`). The English text is not reviewed yet;
  it has to be before a real release.
- The generated `lib/l10n/app_localizations*.dart` are committed. After
  changing an `.arb` file run `flutter gen-l10n` (`flutter pub get` and
  `flutter run` do it too) and commit the result; CI fails if they are
  out of date.
- The app uses the language chosen under „Sprache“, otherwise the phone's
  (`de-AT` → `de`), otherwise English, and sends it to the backend as
  `Accept-Language`. Tests run on a phone set to `de-AT`
  (`test/flutter_test_config.dart`); `localizedApp` in `test/helpers.dart`
  wraps a single screen.

## Release key („Release-Schlüssel“)

Release APKs are signed with a fixed key, so that a new APK installs over
the old one. `android/app/build.gradle.kts` reads it from
`android/key.properties` at build time. That file and the keystore hold
passwords: they are git-ignored (`key.properties`, `*.jks`, `*.keystore`)
and must never be committed or shared in chat.

`android/key.properties` (placeholders, not real values):

```properties
storePassword=<keystore password>
keyPassword=<key password>
keyAlias=<key alias>
storeFile=<absolute path to the .jks file, outside the repository>
```

Build:

```sh
flutter build apk --release --dart-define=API_BASE_URL=https://lifelog-test.duckdns.org
```

Check the signature (`apksigner` is in the Android SDK under
`build-tools/<version>/`):

```sh
apksigner verify --print-certs build/app/outputs/flutter-apk/app-release.apk
```

The signer must be the release key (`CN=Lifelog Softwarepraktikum`), not
`CN=Android Debug`. If `key.properties` is missing, Gradle prints a warning
and signs with the debug key; do not hand out such an APK.

**Keep the keystore safe.** Android only installs an update if it is signed
with the same key. With another key (or the debug key) testers have to
uninstall the app first, which deletes its local data. An APK that was
signed with the debug key before the release key existed has to be
uninstalled once.

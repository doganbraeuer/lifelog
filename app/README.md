# Lifelog app (Flutter)

The app for Android and iOS. What it does, screen by screen:
[docs/FEATURES.md](../docs/FEATURES.md). It only talks to our backend
([docs/API.md](../docs/API.md)), never to a model.

## Start the app

Flutter in the version CI uses (`flutter-version` in
[`.github/workflows/ci.yml`](../.github/workflows/ci.yml)); all commands in
the folder `app/`.

**With sample data, without a backend.** Without `API_BASE_URL` the app
uses a built-in mock:

```sh
flutter pub get
flutter run
```

The badge „Mock“ shows that no backend is connected. The login screen names
two accounts, `tester01` and `admin`, with their passwords. The mock starts
with sample documents and routines and keeps everything in memory: after a
restart of the app the sample data is back. It knows all ten types of entries
(`GET /kinds`), also those a server does not offer yet, and has the infusion
card of [docs/examples](../docs/examples/). In tests it has both only with
`withKinds: true`; otherwise it is like a server that does not know `/kinds`.

`lib/api/mock/mock_examples.dart` holds copies of `docs/examples/`;
`test/api/contract_examples_test.dart` compares them and reads every example
with the client for the real backend. When an example changes, copy it.

**With a backend.** Start it first ([backend/README.md](../backend/README.md))
and create an account there. Its address goes in with `API_BASE_URL`,
without `/api/v1`; it is never fixed in the code:

```sh
# Android emulator: 10.0.2.2 is the computer
flutter run --dart-define=API_BASE_URL=http://10.0.2.2:8080

# Android phone on a USB cable: port 8080 of the phone leads to the computer
adb reverse tcp:8080 tcp:8080
flutter run --dart-define=API_BASE_URL=http://127.0.0.1:8080
```

`adb reverse` is gone after a restart of the phone or when the cable was
pulled; run it again. With several devices, `flutter devices` lists them and
`-d <id>` chooses one (for `adb`: `-s <id>`). An app for other people needs
the release key and the address of the test server: see
[Release key](#release-key-release-schlüssel).

Checks, as in CI: `flutter analyze` and `flutter test`.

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
- A new language is a new file, e.g. `app_fr.arb`, with no changes to the
  app's code: see [Add a language](#add-a-language). Before a language
  written right to left, see [Right to left](#right-to-left).
- No text may be fixed in the code; CI checks it: see
  [Check for UI texts in the code](#check-for-ui-texts-in-the-code).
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

### Add a language

A new language needs no change to the app's code: `flutter gen-l10n` adds
it to `AppLocalizations.supportedLocales`, and the settings list it under
„Sprache“, named in itself and marked „(Entwurf)“. Material's own texts
(date picker, „OK“, „Abbrechen“) and the date and number formats come from
`flutter_localizations` and `intl`, which know most languages. Steps, e.g.
for French:

1. Copy `lib/l10n/app_en.arb` to `app_fr.arb`; set `"@@locale": "fr"` and
   `languageNativeName` to the name in the language itself („Français“).
   Like `app_de.arb`, a translation needs no `@` entries, except for its
   own date patterns (step 3).
2. Translate every text, the consent notice `consentP1` to `consentP7`
   included. Terms as in `docs/GLOSSARY.md`, "UI terms".
3. Check the date patterns marked `isCustomDateFormat` (today
   `routineWeekdayDate`): every language sets its own pattern as `format`
   in its own file (see `app_de.arb`); without one it gets the English
   pattern.
4. Write the fixed limits in the texts in this language
   (`test/l10n/upload_numbers_test.dart` checks them).
5. Optional: a table for the language in `_unitPlurals` in
   `lib/l10n/language_rules.dart`, for units whose plural differs. Without
   one, units typed in this language stay as typed.
   Also optional, for documents and answers in this language: one entry in
   `_languages` of `lib/model/source_marks.dart` (month names, date forms,
   filler words), and the month names and function words of the language in
   `lib/widgets/quantity_highlight.dart`, and its units in
   `lib/model/known_units.dart`. All count whatever language the app has.
6. Some tests use `fr` as an example of a language the app does not ship
   (`app_language_test`, `app_locale_test`, `reminder_language_test` in
   `test/l10n`, `http_language_test` in `test/api`), and
   `settings_language_test` expects exactly the shipped languages in the
   list under „Sprache“. Adapt them: another language as the example, the
   new one in the list.
7. Run `flutter gen-l10n`, `flutter test` and
   `dart run tool/check_ui_literals.dart`. `test/l10n/arb_test.dart` checks
   keys, placeholders and the language name; the `*_overflow_test`s lay the
   screens out in the new language too.
8. Look at every screen on the emulator with large text
   (`adb shell settings put system font_scale 1.5`, back to `1.0` after).
9. Have a native speaker read it; only then add the language to
   `reviewedLanguages` (`lib/l10n/app_language.dart`), which removes
   „(Entwurf)“.
10. Before a real release with the language, a new `consentVersion`
    (`lib/session/consent_text.dart`), so everybody agrees to the text in
    the new language.

### Right to left

Arabic, Hebrew and other languages written right to left need a review of
the layout first; nothing is built for them yet. Flutter mirrors most
widgets by itself, but not what the code fixes to one side:
`EdgeInsets.only(left: …)` and `fromLTRB`, `Alignment.centerLeft` and its
siblings, `Positioned(left: …)`. Those become start and end
(`EdgeInsetsDirectional`, `AlignmentDirectional`, `PositionedDirectional`)
where they follow the reading direction. On 2026-12-10 there were 52 such
lines in 19 files:

```
git grep -nE '\b(left|right)\s*:|Alignment\.(top|center|bottom)(Left|Right)|TextAlign\.(left|right)|fromLTRB|TextDirection\.ltr' -- 'lib/*.dart' ':!lib/l10n/app_localizations*'
```

What lies on the document itself stays left to right, because the
document does not change its direction: the marks in the original
(`original_location_screen.dart`, `location_overlay.dart`), the PDF view
(`lib/platform/pdf_viewer.dart`) and the scan animation.

### Check for UI texts in the code

`tool/check_ui_literals.dart` finds texts fixed in the code of `lib/`. Run
it before a commit; CI runs it too ("Check for UI texts in the code"):

```
cd app
dart run tool/check_ui_literals.dart
```

It reads the syntax tree, so comments never count, and has two rules:

- A. A string with letters where the user sees or hears it: the first
  argument of `Text`, `SelectableText` and `announce`; named arguments such
  as `label`, `tooltip`, `title`, `hintText`, `semanticsLabel`; `message`
  of a `Tooltip`, `hint` and `value` of `Semantics`, `text` of a
  `TextSpan`, the texts of notifications. Only the fixed parts of an
  interpolation count, so `'$count'` or `'${l.a} · $b'` pass.
- B. Any string with „ “ ä ö ü Ä Ö Ü ß, wherever it is.

Skipped by design: the generated `lib/l10n/app_localizations*.dart`, the
mock (`lib/api/mock/`, `lib/api/mock_api_client.dart`, which imitates the
backend's German `message`) and `lib/widgets/quantity_highlight.dart`,
which reads German and English text.

A finding is a text for the ARB files. If it really is none (the app's
name, a German `message` that is never shown, document text), add the line
the check prints to `tool/ui_literals_allow.txt` with a reason:
`<file> | <literal> | <reason>`. A line that matches nothing any more
fails the check, so remove it when the code changes. Exit code 0 means
nothing found, 1 findings or stale lines, 2 a broken list or file.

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

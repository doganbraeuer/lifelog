# Lifelog features

Status: 2026-12-26 · prototype

This document describes what Lifelog can do today: the screens of the app
and every function of app and platform, each with the same sections. The
contract between app and backend is [API.md](API.md); names follow
[GLOSSARY.md](GLOSSARY.md). If this document and API.md disagree, API.md
wins.

Each function has these sections:

- **What it does**: the function in one or two sentences.
- **Where**: where to find it in the app.
- **How to use**: the steps for the user.
- **Behind the scenes**: what app and backend do.
- **Limits**: what it does not do (yet), and known weaknesses.
- **Status**: done or open.

Status values: **Done** (backend and app), **Open** (planned or proposed,
not built).

All examples use synthetic data. The app speaks German and English; its
texts are quoted here in German, as they appear („Hochladen“).

## Contents

- [The app at a glance](#the-app-at-a-glance)
- Functions
  1. [Modules](#1-modules)
  2. [Take a photo](#2-take-a-photo)
  3. [Image and PDF upload](#3-image-and-pdf-upload)
  4. [Text import](#4-text-import)
  5. [Voice note](#5-voice-note)
  6. [Duplicate detection](#6-duplicate-detection)
  7. [Reading with Gemini](#7-reading-with-gemini)
  8. [Checking values with OCR (verification)](#8-checking-values-with-ocr-verification)
  9. [Correction](#9-correction)
  10. [Timeline with sorting](#10-timeline-with-sorting)
  11. [Entry](#11-entry)
  12. [Original](#12-original)
  13. [Delete](#13-delete)
  14. [Questions with sources](#14-questions-with-sources)
  15. [Login and account](#15-login-and-account)
  16. [Routines](#16-routines)
  17. [Values over time](#17-values-over-time)
  18. [Several files at once](#18-several-files-at-once)
  19. [Reviewing entries](#19-reviewing-entries)
  20. [The second reading model](#20-the-second-reading-model)
- [Privacy](#privacy)
- [Reliability](#reliability)
- [Measurements](#measurements)

---

## The app at a glance

The app is built with Flutter for iOS and Android and speaks German and
English ([settings](#154-settings)). After the
[login](#15-login-and-account) it opens on the module overview; each module
has the same five tabs.

```
Lifelog (module overview) ── „Einstellungen“
└── Module, e.g. „Gesundheit“ (own color scheme)
    ├── Tab „Zeitleiste“ (timeline) ──────────┐
    │     „Alle prüfen“, one after another    │
    ├── Tab „Routinen“ (routines)             │
    │     „Neue Routine“, routine detail      ├── Entry
    ├── Tab „Upload“                          │     ├── Original
    │     photo, images, PDFs, text, voice    │     ├── Location of a value
    ├── Tab „Fragen“ (questions) ─ source ────┤     ├── correction dialogs
    └── Tab „Werte“ (values) ─ point ─────────┘     └── delete dialog
```

| Screen | Title in the app | Reached from | Shows |
|---|---|---|---|
| Module overview | „Lifelog“ | App start, after login | One tile per module; inactive modules marked „Bald verfügbar“. A „Mock“ badge if the app runs without a backend. The large „Einstellungen“ icon. |
| Settings | „Einstellungen“ | The large gear icon in the module overview | Who is logged in, display name, password, privacy notice, icon size, language, logout |
| Timeline | „Zeitleiste“ | Tab 1 of a module | All entries of the module on a time axis, grouped by month, each with the icon of its status; „Noch nicht fertig“ at the top for what is still being read or has failed; sort menu and order button; „Alle prüfen (n)“ and „Alle erneut versuchen (n)“ |
| Review one after another | „2 von 5“ | „Alle prüfen (n)“ in the timeline | The entries that wait for a review, with „Überspringen“ and „Geprüft“ |
| Routines | „Routinen“ | Tab 2 of a module | „Heute“: one card per routine due today with its progress, „Nächster Termin: 08:00“ and the buttons „Ja“, „Nein“, „Andere Menge“; „Weitere Routinen“ (paused, not started, ended, or not due today); the button „Neue Routine“ |
| Routine form | „Neue Routine“, „Routine bearbeiten“ | „Neue Routine“, or „Bearbeiten“ in the routine detail | Name, amount, rhythm, times, alarm, period, and the plan in one sentence |
| Routine detail | name of the routine | A card in „Routinen“ | Plan, „Fortschritt“, „Termine heute“, „Nächste Termine“, „Verlauf“ (30 days), „Aktionen“ |
| Occurrence | „Termin: 08:00“ | „Andere Menge“, „Eintragen“ in the detail, a tap on a reminder | „Ja, erledigt“, „Nein, ausgelassen“, or an amount with „Menge speichern“ |
| Upload | „Hochladen“ (the tab says „Upload“) | Tab 3, or the button in the empty timeline | Buttons „Foto aufnehmen“, „Bilder auswählen“, „PDFs auswählen“, „Text eingeben“ (field with a microphone to dictate); the chosen files; how many are sent; errors |
| Questions | „Fragen“ | Tab 4 | Question field, answer with tappable references, sources that expand to the full text with the passage marked |
| Values over time | „Werte im Verlauf“ (the tab says „Werte“) | Tab 5 | Every value that is in at least two documents, with its latest number |
| One value over time | name and unit, e.g. „Hämoglobin (g/dl)“ | A row in „Werte im Verlauf“ | Line chart, and below it the values with date, issuer and reference |
| Entry | type name, e.g. „Laborbefund“ | A row in the timeline, a source of an answer, a point or row of a value over time, a duplicate; a text import opens it by itself | Original preview, „Angaben“, „Erkannte Angaben“, „Volltext“; correction and delete. While it is being read or after a failure: the state and the original |
| Original | file name | „Originaldatei öffnen“ or a tap on the preview in the entry | Image (zoomable), PDF (pages), or text |
| Location in the original | name of the field, value below | A value with the small grey icon in the entry | The PDF page or photo with the value framed, or the text with it highlighted; „Fundstelle 1 von 2“; „Ganzes Original öffnen“ |
| Dialogs | „Typ korrigieren“, „Dokumentdatum korrigieren“, „Quelle korrigieren“, „<Fact> korrigieren“, „Eintrag löschen?“ | Pencil and trash buttons in the entry | Correct one value, or confirm deleting |

The tabs can also be switched by swiping. All five tabs stay alive while
the module is open: sorting, scroll position, chosen files, a running
upload and the last answer are kept when switching.

**Mock mode:** without `--dart-define=API_BASE_URL=…` the app uses built-in
sample data (`MockApiClient`) and shows a „Mock“ badge, so nobody mistakes
sample data for real results. Its answers to questions come in the
app's language (since 2026-12-22); the sample documents and the sample
recording stay German. With `API_BASE_URL` it talks to the backend (e.g.
`http://10.0.2.2:8080` from the Android emulator).

---

## 1. Modules

### What it does

Lifelog is split into areas („Bereiche“) such as health, nutrition, recipes
and sport. Every entry belongs to exactly one module; timeline, upload and
questions only ever work within the open module.

### Where

Module overview („Lifelog“, start screen): one tile per module. The large
button „Übersicht“ (arrow) in the top left of a module leads back, as do
the system back button and the back gesture.

### How to use

Tap the tile „Gesundheit“. The module opens in its own color scheme with
the tabs „Zeitleiste“, „Routinen“, „Upload“, „Fragen“ and „Werte“. Tiles
marked „Bald verfügbar“ cannot be opened yet.

### Behind the scenes

- **App:** the modules are defined in `app/lib/module/module_catalog.dart`:
  ID, name, description, icon, color, allowed types, active or not. All
  modules use the same screens; a new module is a new item in that list.
  Each type has a display name, an icon and a color for its dot on the
  timeline (only to tell types apart, never to rate a value).
- **Types from the backend:** the app asks `GET /kinds`
  ([API.md 3.33](API.md#333-kinds-and-their-fields)) when a session starts
  and after a change of its language, and again when it comes back to the
  foreground if that failed or the answer is older than a day. Order, names,
  icons and fields of the types come from the answer. The last one is kept
  on the phone. With a backend that does not know `/kinds` the four types of
  the catalog apply. A type without a name is a „Dokument“ with a neutral
  icon.
- **API:** upload, list and question take an optional `module` (default
  `health`); every entry stores it. The app always sends it explicitly.
- **Backend:** knows only `health`; its types are `doctor_letter`
  („Arztbrief“), `lab_report` („Laborbefund“), `prescription` („Rezept“)
  and `other` („Sonstiges“). The vision LLM may only choose a type of the
  module. Search only looks at chunks of the module.

### Limits

- Only `health` is usable. `nutrition`, `recipes` and `sport` are shown as
  „Bald verfügbar“; the backend answers other modules with `400`. Their IDs
  and types are not agreed yet.
- The module list is built into the app; later it could come from the
  backend.
- An entry's `module` cannot be corrected.
- Duplicate detection works across the modules of one user (the same file
  cannot be in two of their modules).

### Status

**Done** for `health`. Further modules: **Open**.

---

## 2. Take a photo

### What it does

Photographs paper documents with the phone camera and uploads them.

### Where

Tab „Upload“ → „Foto aufnehmen“.

### How to use

1. Tap „Foto aufnehmen“; the camera app opens.
2. Take the photo and confirm it.
3. Check the picture in the list of chosen files (name and size beside it).
   The X („Datei entfernen“) takes it out again, „Weiteres Foto“ takes the
   next one, „Auswahl verwerfen“ drops all of them.
4. Tap „Hochladen (1)“. The rest is as in
   [image and PDF upload](#3-image-and-pdf-upload).

### Behind the scenes

- **App:** `image_picker` with the system camera. The photo is scaled to at
  most 3000 pixels on the long side and saved as JPEG with quality 85: small
  print stays readable and the file stays well below 10 MB. Android can end
  the app while the camera is open (low memory); the photo is recovered
  after the restart. If camera access is denied, the app says so („Kein
  Zugriff auf Kamera oder Fotos …“).
- **Backend:** like every image upload: the vision LLM reads it, OCR and, if
  set up, a [second model](#20-the-second-reading-model) check the values.
  Before OCR the photo is turned upright using its stored orientation
  (iPhones store portrait photos lying on the side plus the note to turn
  them).

### Limits

- Every photo becomes an entry of its own. A document with several pages is
  better uploaded as PDF.
- No cropping or perspective correction in the app. A photo showing much of
  the table around the sheet is read worse by OCR (measured in
  [docs/ocr](ocr/README.md), 2026-11-12: 71 % instead of 86 %).
- The photo keeps its EXIF data, possibly including the GPS position; see
  [privacy](#privacy).
- Photos of a screen work but are not the intended use (moiré; measured in
  [docs/ocr](ocr/README.md)).

### Status

**Done.**

---

## 3. Image and PDF upload

### What it does

Uploads existing images or PDFs, one or
[many at once](#18-several-files-at-once). The backend takes each file at
once and reads it in the background; it becomes an entry on the timeline.

### Where

Tab „Upload“ → „Bilder auswählen“ (photo library) or „PDFs auswählen“
(files). The empty timeline also has a button „Dokument hochladen“.

### How to use

1. Choose images or PDFs.
2. Check the list: images as a thumbnail, PDFs with an icon, name and size.
   The list prevents the wrong file from going to the cloud. The X takes one
   out, „Bilder hinzufügen“, „PDFs hinzufügen“ and „Weiteres Foto“ add more,
   „Auswahl verwerfen“ drops all.
3. Tap „Hochladen (1)“ (the number of files). When everything is sent, the
   card says „1 Datei gesendet. Sie wird jetzt im Hintergrund gelesen. Den
   Stand siehst du in der Zeitleiste.“ with „Zur Zeitleiste“.
4. In the timeline the entry stands under „Noch nicht fertig“ until it is
   read, about 20 to 60 seconds. If something in it should be compared with
   the document, it then has the sign for „Bitte prüfen“
   ([reviewing entries](#19-reviewing-entries)).

What happens on errors, without a connection and with files that are there
already: [several files at once](#18-several-files-at-once). It is the same
for one file.

The note at the top of the screen is always visible: „Dokumente und
Sprachnotizen werden zur Auswertung an Google Gemini gesendet, Fotos und
Scans zur Kontrolle auch an Claude von Anthropic (jeweils bezahlte Version).
Mehr dazu in der Einwilligung unter Einstellungen.“

### Behind the scenes

- **App:** `image_picker` (library, same 3000 px / JPEG 85 as the camera)
  and `file_picker` (only `.pdf`). Files over 10 MB are not taken; the
  message names them. Like the backend, the app recognizes the type from the
  first bytes (`api/mime_type.dart`): JPEG, PNG, HEIC, WebP (`RIFF` …
  `WEBP`) and PDF. `POST /api/v1/entries` as multipart with `file`, `module`
  and `mode=background`, one request per file. On a slow connection the app
  goes on as long as something goes out; when it gives up, it ends the
  request before it sends the file again ([time limits](#time-limits)).
- **Backend, while the app waits**
  ([API.md 3.1](API.md#31-upload-and-extract-a-file-or-text)):
  1. Check size (10 MB) and type from the content, not the file name: JPEG,
     PNG, HEIC, WebP, PDF.
  2. SHA-256 hash → [duplicate detection](#6-duplicate-detection), before any
     model call.
  3. Store the original and an entry with the status `processing`, and
     answer `202`.
- **Backend, in the background:** one worker reads the entries one after
  another, for all users in the order of their upload:
  1. [Reading with Gemini](#7-reading-with-gemini) and, at the same time,
     [reading the original locally](#8-checking-values-with-ocr-verification)
     (text layer or OCR); for photos and scans also the
     [second reading model](#20-the-second-reading-model).
  2. Check the extraction; drop facts without a name.
  3. Split the full text into chunks of at most 500 characters and compute
     their embeddings.
  4. Compare the values with the original.
  5. Store the words of the original and the chunks, and set the entry to
     `ready` last. If reading fails, the entry becomes `failed` with a
     reason and keeps its original.

### Limits

- 10 MB per file.
- The app's hint names JPEG, PNG, HEIC, WebP and PDF („Erlaubt sind JPEG,
  PNG, HEIC, WebP und PDF bis 10 MB …“). The photo library usually returns
  JPEG or HEIC. Whether a WebP from the library arrives as WebP is not yet
  checked on the phone: `image_picker` scales and compresses the image
  (3000 px, quality 85) and may hand it over as JPEG. A WebP that arrives as
  WebP gets an image preview and is uploaded as `image/webp` (widget test).
- PDFs with more than 10 pages are stored and read, but not checked by OCR
  (`too_many_pages`).
- Android may not be able to show a HEIC preview; the app then shows an
  icon instead.

### Status

**Done.**

---

## 4. Text import

### What it does

Imports a document as text instead of a file, e.g. a note or text copied
from an e-mail. It becomes an ordinary entry.

### Where

Tab „Upload“ → „Text eingeben“.

### How to use

1. Tap „Text eingeben“; the field „Dokumentinhalt“ opens.
2. Type or paste the text (at most 100,000 characters; from 90,000 on a
   counter under the field shows the length, „95.000 / 100.000“). The
   microphone in the top right corner of the field dictates text instead
   ([voice note](#5-voice-note)).
3. Tap „Importieren“. „Abbrechen“ closes the field. The text is read at
   once: „Das Dokument wird ausgewertet. Das kann bis zu einer Minute
   dauern.“
4. On success the app switches to the timeline and opens the new entry for
   a review: a card „Bitte die erkannten Angaben prüfen und bei Bedarf mit
   dem Stift korrigieren. Dann speichern oder verwerfen.“ and a bar with
   „Verwerfen“ and „Speichern“ ([reviewing entries](#19-reviewing-entries)).
   After an error the text stays, so it can be changed or sent again.

### Behind the scenes

- **App:** `POST /api/v1/entries` with the field `text` instead of `file`.
  Unlike a file, a text is sent and read in one request (`201`), without the
  queue.
- **Backend:** the text is taken exactly as it arrives (not even trimmed)
  and becomes `fullText`. A language model call returns date, issuer, type
  and facts (no `fullText`; the text is the full text). A text is always
  readable: if no type fits, it becomes `other`. It is stored as the
  original file `text.txt` (`text/plain; charset=utf-8`), so fetching the
  original and deleting work as for a file; the same text is a
  [duplicate](#6-duplicate-detection) only on the same day. The values are
  checked against the text itself (verification source `text`).
- **Date** (since 2026-11-23, also for [voice notes](#5-voice-note)): the
  model gets today's date in Europe/Vienna, so „heute“, „gestern“ or
  „letzten Montag“ in a note become a date. If the text names no date at
  all, the backend takes the day of the import (`documentDateSource:
  "import"`); the entry shows „23.11.2026 (Importdatum)“ with „Im Text
  stand kein Datum. Importiert um 10:46 Uhr.“, and the timeline shows the
  date with the time („23.11.2026, 10:46“) instead of „ohne Datum“. Such a
  date is not in the text and is therefore not checked, so it is never
  marked red; „gestern“ in the text confirms the date resolved from it, and
  so do English dates (since 2026-12-22: “yesterday”, “October 14, 2026”).

### Limits

- 100,000 characters.
- One extra space makes a different hash, so a nearly identical text is not
  a duplicate.
- The full text cannot be corrected later (as for files).

### Status

**Done.**

---

## 5. Voice note

### What it does

Speak a note, e.g. a „spoken doctor's letter“ after a visit. The backend
turns the recording into text; the user checks and edits the text, and only
then is it saved as a [text import](#4-text-import).

### Where

Tab „Upload“ → „Text eingeben“ → the microphone (tooltip „Sprachnotiz
aufnehmen“) in the top right corner of the field „Dokumentinhalt“. There
is no button of its own in the upload choice and there are no extra
screens: the recording and then the waiting view take the place of the
field, and the recognized text comes back into it for checking.

The microphone follows `GET /status` (field `speech`), asked when the tab
opens:

- `ok`: the microphone works. The hint in the upload choice says „Unter
  „Text eingeben“ kannst du den Text auch diktieren (bis 5 Minuten).“, and
  the empty field says „Text des Dokuments eingeben, einfügen oder
  diktieren“.
- `unavailable`, or `/status` cannot be reached: the microphone is greyed
  out, below the field „Sprachnotizen sind gerade nicht verfügbar.“ and
  „Erneut prüfen“.
- `off`: no microphone.

<img src="features/voice-note-mic.png" width="260" alt="Text screen: the field „Dokumentinhalt“ with typed text and the microphone in its top right corner, buttons „Abbrechen“ and „Importieren“ below">

### How to use

1. Tap „Text eingeben“, type something first if you like, and put the
   cursor where the dictated text should go.
2. Tap the microphone. The first time, the phone asks for the microphone
   (Android: „Lifelog erlauben, Audioaufnahmen zu machen?“). If access is
   denied, a card says „Kein Zugriff auf das Mikrofon. Bitte in den
   Einstellungen des Geräts erlauben.“
3. The recording starts at once in place of the field: a pulsing
   microphone, the running time and „Aufnahme läuft · höchstens 5
   Minuten“. The bar with „Importieren“ is hidden meanwhile. Speak the
   note.
4. Tap „Stopp“. „Abbrechen“ throws the recording away and goes back to the
   field, whose text stays as it was. The recording also stops by itself at
   4:58, just under the limit, and when the phone interrupts it (a call) or
   the app goes to the background; it then goes on as after „Stopp“.
5. Wait: „Die Sprachnotiz wird in Text umgewandelt. Das kann bis zu zwei
   Minuten dauern.“
6. Check the text. It is in the field „Dokumentinhalt“:
   - at the cursor, separated by a space (a selection is replaced, as
     typing would); a space after it only if a letter or digit follows;
   - without a cursor (the field was never tapped) at the end, on a new
     line;
   - in an empty field, on its own.

   Above the field is the card „Erkannter Text aus deiner Sprachnotiz.
   Bitte prüfen und bei Bedarf korrigieren, bevor du speicherst.“ and
   „Zahlen und Einheiten sind markiert. Bitte besonders genau prüfen.“ Every
   number and the word right after it are marked (bold on a light
   background), e.g. „400 Milligramm“, „2,5 Milliunits pro Liter“, „130/85
   mmHg“, because a real but wrong unit („mL pro Liter“) is the mistake no
   check catches. Function words such as „nach“, „bis“ or „und“ are not
   taken as units („12.11.2026 nach …“ marks only the date), and neither is
   the word after a year that follows a month name („im Juni 2029 fällig“
   marks only „2029“). English text is read by the same rules (since
   2026-12-22): “2.5 milliunits per liter” is marked as a whole,
   “October 14, 2026 fasting” only at the numbers. With a unit after it the
   last number is an amount (“October 14, 2000 ml”).
   The marks follow the editing: a number typed in is marked at once. Once
   something is dictated, the marks cover the whole field, typed text too.
   Text typed without dictating is not marked.
7. Dictate again if needed; each text goes in at the cursor.
8. Correct what is wrong, then tap „Speichern“. From here on it is a
   [text import](#4-text-import): the new entry opens for the review. The
   same text a second time on the same day gives „Diesen Text hast du schon
   importiert.“ with „Vorhandenen Eintrag öffnen“. „Abbrechen“ throws the
   text away; nothing is saved.

<img src="features/voice-note-recording.png" width="260" alt="Recording in place of the field: pulsing microphone, running time, buttons „Stopp“ and „Abbrechen“"> <img src="features/voice-note-check.png" width="260" alt="Typed text with the recognized text added at the cursor in the field „Dokumentinhalt“, numbers and units marked, button „Speichern“">

**Errors.** A card shows the message from the backend.

- No speech (`NO_SPEECH`: silence, only noise, or too short): „In der
  Aufnahme ist keine Sprache zu hören.“ The recording is deleted and the
  field comes back with its text unchanged; record again.
- Too long, too large, unreadable or an unknown format
  (`AUDIO_TOO_LONG`, `FILE_TOO_LARGE`, `UNREADABLE`,
  `UNSUPPORTED_FILE_TYPE`): the backend's message, e.g. „Die Aufnahme ist
  länger als 5 Minuten. Bitte kürzer sprechen oder aufteilen.“ The
  recording is deleted, as a second try would fail the same way, and the
  field comes back.
- Temporary errors (no connection, sending took too long, server error,
  speech recognition not reachable, unexpected answer): the message plus
  „Erneut versuchen“, which sends the same recording again without speaking
  again, and „Verwerfen“.
- Daily limit (`LIMIT_REACHED`): „Du hast dein Tageslimit erreicht. Morgen
  geht es weiter.“ with the same two buttons. The recording waits only as
  long as the view is open.
- The phone cannot start or save the recording (`RECORDING_FAILED`): „Die
  Aufnahme konnte nicht gestartet werden. Bitte noch einmal versuchen.“ or
  „Die Aufnahme konnte nicht gespeichert werden. Bitte noch einmal
  aufnehmen.“

**The recording on the phone** lies in the app's temporary folder only as
long as it is needed: it is deleted as soon as the text has arrived, after
an error a retry cannot fix, on „Abbrechen“ and „Verwerfen“, when the module
is closed, and before each new recording.

In mock mode the text is always the same sample with numbers and units,
after about 3 seconds; what was said is not evaluated.

### Behind the scenes

- **API** ([API.md 3.9](API.md#39-transcribe-a-recording)):
  `POST /api/v1/transcriptions` with one recording in the field `audio`.
  The answer is only the text (`text`, `durationSeconds`, `language`: the
  app's language, `engine`). **Nothing is stored**: no entry, no recording,
  no duplicate check. The app then sends the (edited) text with
  `POST /entries` and `text`, and deletes the local recording. It waits up
  to 190 s for the answer, counted from the end of sending
  ([time limits](#time-limits)).
- **Formats:** M4A/MP4 (AAC, what iOS and the Flutter package `record`
  produce), 3GP, AMR, WAV, OGG, WebM, MP3, FLAC, recognized from the
  content. The app records with `record` in AAC-LC, mono, 16 kHz, 32 kbit/s
  (about 240 KB per minute).
- **Backend pipeline** (`internal/speech`):
  1. Check size and format.
  2. `ffmpeg` converts to 16 kHz mono PCM. The recording lies in one
     temporary file (mode 0600) for these seconds and is deleted right
     after, also on errors.
  3. Check the length and the loudness: with less than 0.3 s of sound above
     the noise floor the answer is `NO_SPEECH`, and no model is asked at
     all.
  4. Recognize the text, with one of two engines (setting `SPEECH_ENGINE`):
     - `whisper` (the default): **whisper.cpp** with the model
       **large-v3-turbo**, running **locally** as its own server on
       `127.0.0.1:8178` (open source, no cloud, no costs): temperature 0,
       voice activity detection (only parts with speech are decoded). With
       the app in German, the language is fixed to German and a list of 45
       general medical terms goes along as prompt (`whisper.Vocabulary`), so
       it writes „1-0-1“ instead of „101“ and knows terms like
       „Gonarthrose“. With another app language Whisper detects the language
       itself.
     - `gemini`: **the recording is sent to Google Gemini**, with the
       language and the same list of terms as hints. The test server uses
       this, because Whisper without a graphics card needs about 40 s for
       every 30 seconds of speech ([docs/speech](speech/README.md)).
  5. Remove known invented sentences („Untertitel im Auftrag des ZDF“) and
     repeated segments; if nothing is left, `NO_SPEECH`.
- whisper-server is started with `backend/scripts/whisper-server.sh` (macOS,
  Linux) or `.ps1` (Windows), which download and verify the models, warm the
  server up and restart it after a crash ([reliability](#reliability)).
- `GET /status` reports `speech`: `ok`, `unavailable` or `off`; the app
  shows no microphone when it is `off`.

### Limits

- At most 10 MB and 5 minutes per recording; shorter than 0.5 s counts as no
  speech. Longer notes would need an asynchronous call.
- Measured is only German, and only with Whisper. For another app language
  Whisper needs a whisper-server newer than 1.9.5 (backend/README.md).
- **The text must be checked by the user.** Measured on 2026-11-12
  ([docs/speech](speech/README.md)): every number, value and date was
  right, but only 90 % of the key terms with a real voice (target 95 %),
  e.g. „plus 64“ for „Puls 64“, „keiner Guss“ for „kein Erguss“. The
  vocabulary prompt can also produce a plausible wrong unit („mL pro Liter“
  for „Milliunits pro Liter“).
- A saved voice note looks like any text import; it is not marked as spoken.
  It gets its date like a text import: a spoken „gestern“ becomes the
  date, and without any date it is the day of the import, shown as
  „(Importdatum)“ ([text import](#4-text-import)).
- Speed of Whisper: 3 minutes of speech take about 7 s on an M3 Pro with
  GPU; without a graphics card it is too slow for longer notes (above).
- Silence and noise give `NO_SPEECH` (5 of 5 in the measurement), but this
  was tested with one speaker, one phone and synthetic noise.

### Status

**Done**.

---

## 6. Duplicate detection

### What it does

Prevents the same file (or the same text on the same day) from being stored
twice, and leads to the existing entry instead. The same short note on
another day, e.g. „Blutdruck 130/85“, is a new entry (since 2026-12-25).

### Where

Tab „Upload“: for files in the card of the queue, for a text on an error
card after „Importieren“ or „Speichern“.

### How to use

- **Files:** upload one that is already stored. The queue goes on with the
  others and lists it under „1 schon vorhanden“: „befund.pdf: schon
  hochgeladen“ with „Vorhandenen Eintrag öffnen“. If the earlier one is not
  read yet, the line says „…: schon hochgeladen, wird noch verarbeitet“; if
  reading it failed, „…: schon hochgeladen, fehlgeschlagen – in der
  Zeitleiste erneut versuchen“.
- **Text:** the card says „Diesen Text hast du schon importiert.“ and offers
  „Vorhandenen Eintrag öffnen“.

### Behind the scenes

- The backend computes the SHA-256 hash of the file content (for a text: of
  the day of the import in Europe/Vienna and its UTF-8 bytes) and looks it
  up **before** calling a model, so a duplicate costs no model call.
- A unique index on `(userId, file.sha256)` in MongoDB also catches the same
  file uploaded twice at the same moment.
- Answer `409 DUPLICATE` with `details.entryId` and `details.status`; the
  app uses them for the button and the line.

### Limits

- Only identical bytes count. A new photo of the same document, a scan
  instead of the PDF, or a text with one extra space is a new entry.
- Applies across all modules of the same user. Another user uploading the
  same file gets a new entry, so a duplicate never reveals someone else's
  file.
- After deleting an entry, the same file can be uploaded again.

### Status

**Done.**

---

## 7. Reading with Gemini

### What it does

Reads an uploaded document and extracts its document date, issuer, type,
full text and the facts in it: name, value and unit, e.g. „Hämoglobin“,
„14,2“, „g/dl“, and, if they are printed, the reference range and the lab's
own mark.

### Where

Not a screen of its own: it runs after every [upload](#3-image-and-pdf-upload)
in the background, and during a [text import](#4-text-import). The results
are shown in the [entry](#11-entry).

### How to use

Nothing to do; upload a document.

### Behind the scenes

- **Model:** `gemini-3.8-flash` by default (setting `GEMINI_MODEL`; the test
  server uses `gemini-3.1-flash-lite`, [SERVER.md](SERVER.md)). It gets the
  file itself (image or PDF) and an English prompt, and answers with JSON
  that follows a fixed schema. For a text import, the same model classifies
  the text.
- **Rules in the prompt:** read only what is on the document; values exactly
  as written (`„<0,5“` stays a string); **no medical assessments,
  interpretations or recommendations**; the type must be one of the module.
- **Reference and mark** (since 2026-12-03): the reference range („13,5 -
  17,5“) and the lab's mark („H“, „L“, „+“, „*“) are copied as printed. If
  the document marks nothing, neither does Lifelog. The entry does not show
  them; the [values over time](#17-values-over-time) do.
- **Blood or urine** (since 2026-12-26): in „Gesundheit“ the model also says
  for every value what it refers to, from a fixed list: blood, urine,
  another material, or that the document does not say it. The backend puts
  the answer behind the name: „Kreatinin (Urin)“, „Kreatinin (anderes
  Material)“. A blood value keeps the bare name, and so does a name that
  says it already („Kreatinin im Harn“). So the two values of one report
  can be told apart in the entry, and they are two series in the
  [values over time](#17-values-over-time).
  The list belongs to the settings of the module (`core.RulesFor`); for a
  module without one the model is not asked.
- **Checks in the backend** (`core.CheckExtraction`): required fields,
  allowed type. One gap does not reject the upload: a fact without a name is
  dropped, and (since 2026-12-25) one without a value stays without it and
  a date that is no valid day is left out. The log then names the field,
  never the value. Facts get IDs `f1`, `f2`, … without gaps. If the model
  recognizes no document (e.g. a blurry photo), the answer is
  `422 UNREADABLE`; an answer that does not match the schema gives
  `502 EXTRACTION_FAILED`.
- **Search preparation:** the full text is split into chunks of at most 500
  characters (paragraphs first, then lines, then words), each embedded with
  `gemini-embedding-2` (768 dimensions) and stored for [questions](#14-questions-with-sources).
- **Retries and fallback:** on 429 (limit) or 503 (overloaded) the call is
  repeated with growing waits (1, 2, 4, then 8 s) as long as its time
  allows, at most 10 times; then, if set, a fallback model
  (`GEMINI_FALLBACK_MODEL`) is asked in the same way. Reading has 110 s in
  total (since 2026-12-25; 50 s for a text import), 20 s of which are
  reserved for the fallback, so a hanging main model cannot use up the
  time. Embeddings are retried but never switch model
  (vectors of different models are not comparable).
- **If Gemini stays unavailable**, the
  [second reading model](#20-the-second-reading-model) reads a file instead,
  if it may. Otherwise the entry waits and is tried again after 2, 10 and 30
  minutes; only then it is „Fehlgeschlagen“.
- **Replaceable:** the backend calls models only through the interfaces in
  `internal/llm` (`Reader`, `Embedder`, `Answerer`); another provider is a
  new implementation. The app never calls a model.

### Limits

- The vision LLM can misread or invent a value. That is why the values are
  [checked against the original](#8-checking-values-with-ocr-verification)
  and can be [corrected](#9-correction).
- The label behind a name („Urin“, „anderes Material“) is German, also in an
  English document. If the model chose the wrong one, it cannot be
  corrected: names are not correctable. An entry from before 2026-12-26 has
  no labels, so its urine values stay in the series of the blood values.
- For local development a key of Gemini's free tier is enough. With it
  Google may use the inputs to improve its products, so there **only
  synthetic documents** may be uploaded; it also has request limits and is
  often overloaded (503). The test server for real testers uses the paid
  tier (see [privacy](#privacy)).
- The number of uploads per user and day is not limited by default
  (`LIMIT_UPLOADS_PER_DAY`, 0 = off); questions (60) and voice notes (30)
  are.
- Changing the embedding model requires embedding all chunks again;
  otherwise search finds nothing useful.

### Status

**Done.**

---

## 8. Checking values with OCR (verification)

### What it does

A second, independent reader checks every value the vision LLM recognized
against the original: is this date, this issuer, this value with its unit
really on the document, and where? The user sees which values are
confirmed and can jump to their place in the original.

### Where

Only in the [entry](#11-entry): a card right under the original sums up
the check, and „Dokumentdatum“, „Quelle“ and every fact in „Erkannte
Angaben“ carry their result. The [timeline](#10-timeline-with-sorting)
shows by an icon whether the entry as a whole waits for a review.
„Typ“ and „Importiert“ are never checked.

Two things have two words (since 2026-12-22): „Abgleich“ is this automatic
comparison, „geprüft“ is only what the user did with „Geprüft“. Before, both
were called „geprüft“.

Since 2026-11-22 (wish of Prof. Pree, 16.11.) only what does not match is
marked:

- **Confirmed** (`confirmed`): no mark. If all values are confirmed, the
  card says „Alle 6 Werte im Original gefunden“ („Der Wert wurde im
  Original gefunden“ for one).
- **Unconfirmed** (`unconfirmed`): a red line „Bitte prüfen: nicht im
  Original gefunden“ under the value, and the card's icon turns red. The
  wording stays careful: the value could not be found in the original,
  which does not mean it is wrong. (Until 2026-11-22: a check mark per
  found value and a grey line without warning color.) If the model named a
  fact but read no value for it (since 2026-12-25), „nicht erkannt“ stands
  in place of the value, with the same red line; the pencil enters it.
- **Read differently** (`read_differently` in `reviewReasons`, since
  2026-12-22; only photos and scans): the value was found, but the
  [second reading model](#20-the-second-reading-model) did not read the
  same. A red line „Bitte prüfen: von zwei KI-Modellen nicht gleich gelesen“
  under the value. The app would also show
  corrected values out.
- **Read the same by two AI models** (`confirmed` with `source: model`,
  since 2026-12-13; only photos and scans): text recognition did not find
  the value, but Gemini and Claude read exactly the same
  ([API.md, verification](API.md#verification), "Second reading model").
  A neutral grey line „Von zwei KI-Modellen gleich gelesen“ under the
  value: no warning, but also no match in the original, so there is no
  jump either. The card counts only what is in the original and gives
  these values a line of their own: „4 von 6 Werten im Original
  gefunden“, then „2 weitere Werte von zwei KI-Modellen gleich gelesen“
  („1 weiterer Wert …“ for one). It leaves out the percentage, because
  `matchPercent` includes them. Such a value alone does not turn the card's
  icon red.
- **Corrected and found** (`corrected_confirmed`): no second mark; the
  result is added to the existing correction hint, e.g. „Wert korrigiert,
  erkannt: 6,3 · im Original gefunden“.
- **Corrected and not found** (`corrected_unconfirmed`): the entry waits
  for a review because of it, so the row says it like every other one (since
  2026-12-22): the hint „Wert korrigiert, erkannt: 2“ and below it the red
  line „Bitte prüfen: nicht im Original gefunden“. After „Geprüft“ it is
  one hint: „Wert korrigiert, erkannt: 2 · nicht im Original gefunden“.
- **Unchecked entry** (`unchecked`): the card says „Nicht mit dem Original
  abgeglichen“ with one neutral sentence for the `reason`, and no value has
  a mark. An entry without `verification` (older backend) counts as
  `not_run`.

| `reason` | Sentence in the card |
|---|---|
| `ocr_unavailable` | „Der automatische Abgleich ist auf diesem Server nicht eingerichtet.“ |
| `ocr_failed` | „Das Original konnte beim Abgleich nicht gelesen werden.“ |
| `unsupported_file_type` | „Dieser Dateityp kann nicht automatisch abgeglichen werden.“ |
| `too_many_pages` | „Das PDF hat mehr als 10 Seiten und wird deshalb nicht automatisch abgeglichen.“ |
| `image_too_large` | „Das Bild ist zu groß für den automatischen Abgleich.“ |
| `no_text` | „Im Original wurde kein lesbarer Text gefunden.“ |
| `not_run` or unknown | „Dieser Eintrag wurde noch nicht automatisch abgeglichen.“ |

**While the entry waits for a review** (`needsReview`, until „Geprüft“) the
card's icon is red, and the app says why, from `reviewReasons`
([API.md, section 2](API.md#processing-status-and-review)).
`not_found` and `read_differently` are the red lines at their values; the
others are sentences in the card:

| `reason` | Sentence in the card |
|---|---|
| `more_values` | „Ein zweites KI-Modell hat noch weitere Werte gelesen. Bitte vergleiche mit dem Original, ob etwas fehlt.“ |
| `no_second_reading` | „Bei Fotos und Scans bitte die Werte selbst mit dem Original vergleichen.“ |
| `older_check` | „Dieser Eintrag wurde nach älteren Regeln abgeglichen. Bitte vergleiche die Werte mit dem Original.“ |
| `nothing_recognized` | „Es wurden keine Angaben erkannt. Bitte vergleiche mit dem Original.“ |
| `not_checked` | after the sentence of the table above: „Bitte vergleiche die Werte selbst mit dem Original.“ |
| unknown, or an older backend without the field | „Bitte vergleiche die Werte mit dem Original.“ |

**After „Geprüft“** (`reviewedAt`) nothing asks for a check any more: the
card says „Von dir geprüft am 03.11.2026“ with a check and loses the red
icon and these sentences, and a value that was not found keeps a neutral
grey line „Nicht im Original gefunden“, a corrected one „… · nicht im
Original gefunden“ in its hint. The count in the card stays.

<img src="features/verification-summary.png" width="260" alt="Entry „Laborbefund“: card „5 von 6 Werten im Original gefunden (83 %)“, „Von dir geprüft am 03.11.2026“, „Abgleich mit der Textebene des PDF · 1 Wert korrigiert“, info button; small grey icons at date, issuer and values"> <img src="features/verification-marks.png" width="260" alt="Doctor's letter: „Puls 72 /min“ with the red line „Bitte prüfen: nicht im Original gefunden“, the other values without a mark, „Geprüft“ at the bottom"> <img src="features/verification-unchecked.png" width="260" alt="Entry of a photo with the card „Nicht mit dem Original abgeglichen“, „Der automatische Abgleich ist auf diesem Server nicht eingerichtet.“ and „Geprüft“ at the bottom">

### How to use

1. Open an entry. The card under the original shows how many values were
   found, e.g. „5 von 6 Werten im Original gefunden (83 %)“, and what they
   were compared against: „Abgleich mit der Textebene des PDF“, „Abgleich per
   Texterkennung im Foto“ (or „… im gescannten PDF“), „Abgleich mit dem
   eingegebenen Text“ or, for a PDF with digital and scanned pages,
   „Abgleich mit Textebene und Texterkennung im PDF“. If the user corrected
   values, „· 1 Wert korrigiert“ follows.
2. The info button („Was bedeutet der Abgleich?“) opens a short
   explanation, „So gleicht Lifelog die Werte ab“: what found and not found
   mean (and, if the entry has them, the red line of a value read
   differently and the grey line „Grau: von zwei KI-Modellen gleich
   gelesen“), that type and import date are not compared, that the
   comparison is no medical assessment, and which program ran when.
3. Look at the values marked „Bitte prüfen“ in the original („Originaldatei
   öffnen“). If one is wrong, correct it with the pencil
   ([Correction](#9-correction)). The app shows the check from the
   backend's response right away: the card and the mark of the value
   change, e.g. to „4 von 6 Werten im Original gefunden (67 %)“. Then
   „Geprüft“ at the bottom.
4. Tap a value with the small grey icon to see its place in the original
   ([Original](#12-original), „Jump to a value in the original“).

### Behind the scenes

- **API:** every full entry carries `verification`
  ([API.md, verification](API.md#verification)): `status` `checked` or
  `unchecked` (with a `reason`), `source`, `engine`, `confirmed`,
  `corrected`, `total`, `matchPercent`, and per field its `status`
  (`confirmed`, `unconfirmed`, `corrected_confirmed`,
  `corrected_unconfirmed`), its `source` (how it was confirmed; `model`
  for a value only a second model read the same), the OCR `confidence` and
  up to three `locations`: rectangles on a page as fractions of width and
  height (for a text import, a range in `fullText`). Next to it
  `needsReview` and `reviewReasons`: both come from the same rules in the
  backend (`core.ReviewReasons`).
- **Three sources, all local, open source, no model call:**
  - `pdf_text`: PDF pages with a text layer: words and positions straight
    from the PDF (`pdftotext`, Poppler). Exact.
  - `ocr`: photos and scanned PDF pages: Tesseract (`deu`) at 300 dpi; PDF
    pages are rendered with `pdftoppm`. Photos are turned upright and scaled
    to a long side between 2500 and 4096 pixels first. Every page is read
    three times (since 2026-12-30): as it is, and twice cleaned (white paper,
    level lines, no ruled or dotted lines). A value counts if one reading
    shows it and the others do not contradict it. A scan whose PDF has a text
    layer of the scanner is read this way too.
  - `text`: a text import is compared with the entered text.
  A page counts as having a text layer from 20 characters; this is decided
  per page.
- **Runs in parallel** to the vision LLM, so it adds no waiting time; limit
  30 s, in the background 2 minutes. The further readings only use the time the
  models need anyway. A failed check never fails the upload:
  the entry is stored `unchecked` with a reason (`ocr_failed`, `too_many_pages`, `no_text`, …).
- **Comparison** (deterministic, tested): normalized words (case, dashes,
  punctuation at the edges, decimal comma = point), whole words only (`4`
  is not found inside `14`), in a file a number as a whole (`245` is not
  the value of „245 000“; since 2026-12-25), the date in all common German
  forms (also „Jänner“), the issuer as a whole or each comma-separated
  part, the value with its unit in the same visual line, a short value only
  in the line of its name. A tilted photo or scan is compared as if it
  stood straight (since 2026-12-25).
- The words with positions are stored (collection `ocr`), so after a
  [correction](#9-correction) the entry is checked again without a new OCR
  run.
- `go run ./cmd/ocrcheck` fills in old entries (`-write`), rechecks all
  (`-recheck -write`) and says how many values are really open, lists the units
  that were not found (`-units`) and measures OCR on `demo/`.

### Limits

- **Strict:** a fact only counts with value **and** unit. On photos and
  scans a common misreading of the unit counts as the unit (`mgj/dl` for
  `mg/dl`, `Hg/l` for `µg/l`; since 2026-12-30). If the unit is misread in
  another way, the fact is `unconfirmed` although its value is right.
- Measured ([docs/ocr](ocr/README.md)): PDFs with a text layer 100 %; the
  synthetic demo photos 93 % after scaling up; the first real photo of
  paper 86 % with every value right (one unit misread).
- „Confirmed“ means the value is on the document, not that the vision LLM
  assigned it to the right name in every case.
- A report with blood and urine: if it prints a name twice („Kreatinin“ in
  both parts) with two results, the check confirms neither, although the
  model's name has the label „(Urin)“.
- A PDF with more than 10 pages is not checked at all; images up to 50
  megapixels.
- Lab marks that the OCR cannot read (thin arrows) and italics are still often
  lost. Rotated PDF pages are not tested.
- Entries from before 2026-11-11 are `unchecked`/`not_run` until
  `cmd/ocrcheck -write` runs.

### Status

**Done**: the app shows the check and jumps to the place. The jump was
tested with the mock on Android; a test against the real backend is
**open**.

---

## 9. Correction

### What it does

Lets the user fix a wrongly recognized value. The originally recognized
value is kept and stays visible.

### Where

[Entry](#11-entry): the pencil button next to „Typ“, „Dokumentdatum“,
„Quelle“ and every fact in „Erkannte Angaben“.

### How to use

1. Tap the pencil next to the value.
2. Change it in the dialog:
   - **Typ:** pick from the types of the module; the one recognized at
     first says „(erkannt)“. With large text the field shows one line,
     shortened if needed, and the open list each type in full.
   - **Dokumentdatum:** „Datum wählen“ (date picker), „Datum entfernen“, or
     „Erkanntes Datum wiederherstellen“. If the date is the day of the
     import („(Importdatum)“), choosing this same day is a correction too:
     it is then the date of the document.
   - **Quelle:** edit the text; an empty field removes the issuer.
   - **Fact:** value („Genau wie auf dem Dokument, z. B. „<0,5““; must not
     be empty) and unit (empty = no unit). „Erkannten Wert übernehmen“ puts
     the recognized value back.
3. „Speichern“. The app shows „Korrektur gespeichert.“; under the value it
   says e.g. „korrigiert, erkannt: 6,3“.

### Behind the scenes

- **App:** one `PATCH /api/v1/entries/{id}` per dialog with only the changed
  fields; afterwards it shows exactly the entry the backend returns.
- **Backend** ([API.md 3.5](API.md#35-correct-recognized-values)):
  - The fields always hold the current value; `corrections` holds at most
    one item per field with the originally `recognized` value, the
    `corrected` value and `correctedAt`.
  - Setting a field back to the recognized value removes its correction.
  - A request whose values already apply changes nothing.
  - After a change the [verification](#8-checking-values-with-ocr-verification)
    runs again against the stored words: a corrected value that is on the
    document becomes `corrected_confirmed`, otherwise
    `corrected_unconfirmed`.
  - These rules are deterministic and tested.

### Limits

- The full text cannot be corrected („Der Volltext kann im Prototyp nicht
  korrigiert werden.“). Search and answers use the full text, so a corrected
  fact does not change answers.
- Facts cannot be added, deleted or renamed; `module` cannot be changed.
- Two corrections of the same entry at the same moment are both kept if
  they change different fields; for the same field the later one wins. The
  backend notices that the entry has changed since it read it and applies
  the correction again to the current state.
- No length limit per field, only 64 KiB for the whole request.

### Status

**Done.** Correcting the full text: **Open** (planned in API.md, section 4).

---

## 10. Timeline with sorting

### What it does

Shows all of the user's own entries of a module on a time axis, newest
first by default, grouped by month, each with the state it is in.

### Where

Tab „Zeitleiste“ (first tab of a module).

### How to use

- Each row shows the type (icon and colored dot on the axis), the issuer
  („Quelle unbekannt“ if none) and, on the right in the line of the type,
  the date in larger type („ohne Datum“ if none; a date from the import
  day with the time of the import). With large text, when both do not fit
  next to each other, the date stands below the type; it never breaks
  inside. Tap a row to open the [entry](#11-entry).
- The title bars of the module's pages have the light module color. A fixed
  title gets smaller instead of being cut off, here and on every other page.
- Sort menu: „Nach Dokumentdatum“ or „Nach Importdatum“. With the import
  date, the row also shows „Importiert: …“.
- The order button switches between „Neueste zuerst“ and „Älteste zuerst“.
- A line below the app bar says both, e.g. „Dokumentdatum · neueste
  zuerst“. With large text it wraps, and the bar grows with it.
- Pull down to reload.
- Entries without a document date are collected under „Ohne Datum“ at the
  end.
- **Status:** every row has an icon at the end of its second line. A small
  muted green check („In Ordnung“): nothing to do. An orange „!“ („Bitte
  prüfen“): the entry waits for a review. A spinner („Wird verarbeitet“): it
  is being read. A red cross („Fehlgeschlagen“): reading failed. The names in
  brackets are what a screen reader says.
- **„Noch nicht fertig“** at the top holds what is being read (dimmed, „Wird
  verarbeitet“) and what has failed (the reason in red). Without a type and a
  date yet, the row shows the file name and, in italics, the time of the
  upload. While something is being read and the app is open, the list reloads
  by itself.
- **„Alle prüfen (n)“** opens the entries that wait for a review one after
  another ([reviewing entries](#19-reviewing-entries)). **„Alle erneut
  versuchen (n)“** appears from two failed entries on and has all of them
  read again; it stops when the daily limit is reached.
- **„Alle Typen“** above the list opens „Nach Typ filtern“: the types that
  occur, each with its number, e.g. „Infusion (1)“; all types without a name
  are one item „Dokument“. After choosing one, the list shows only its
  entries, and „Infusion ✕“ stands above it and does not scroll away; one tap
  on it shows all again. „Alle prüfen (n)“ then counts and opens only what is
  shown. What is being read or has failed has no type yet and is hidden
  meanwhile. Opening an entry or sorting keeps the filter; an import ends it,
  so that the new entry is visible, and so does the last entry of the type
  when it is deleted or gets another type. It is not stored. With one type in
  the list there is no button.
- Empty module: „Noch keine Dokumente.“ with a button „Dokument hochladen“.

<img src="features/timeline.png" width="260" alt="Timeline: „Alle prüfen (6)“ at the top; per month the entries with type, date and issuer, the Laborbefund with a small green check, the others with an orange „!“">

### Behind the scenes

- **App:** `GET /api/v1/entries?module=…&status=all&sort=…&order=…`. The app
  never sorts itself; it only groups the received order into months (document
  date as a plain date, import time in local time) and puts what is not
  `ready` at the top. If the sort is changed quickly, only the latest
  response counts. After an upload or a deletion the list reloads; while an
  entry is `processing` and the app is in the foreground, every 5 seconds
  (after errors 10, 20 and 30).
- **Filter:** the app filters the list it has (`module/type_choices.dart`) and
  does not use the parameter `type`. The list always holds all entries, so
  this needs no second request, and polling still sees when an entry that is
  hidden is ready. It works with a backend that does not know `/kinds` too.
- **Backend** ([API.md 3.2](API.md#32-list-entries-for-the-timeline)):
  the short form (`id`, `module`, `type`, `documentDate`,
  `documentDateSource`, `importedAt`, `issuer`, `fileName`, `status`,
  `error`, `needsReview`, `reviewedAt`), sorted by the chosen field; with
  `documentDate`, entries without a date always come last; ties are broken by
  `importedAt`, then `id`, so the order is always the same. Tested.
- `documentDate` is a plain date without a time zone, so a report from
  14 October is always shown on 14 October.

### Limits

- No pagination: the list always holds all of the user's entries of the
  module.
- One type at a time in the filter. No text search in the timeline (use
  [questions](#14-questions-with-sources)); the filter does not apply to
  questions.
- The timeline says that an entry waits for a review, not why; the reasons
  are in the [entry](#11-entry).

### Status

**Done.**

---

## 11. Entry

### What it does

Shows everything Lifelog knows about one document: the original, the
recognized details, the facts and the full text.

### Where

Tap a row in the timeline, a source of an answer, a point or a row of a
[value over time](#17-values-over-time), or „Vorhandenen Eintrag öffnen“
after a duplicate. A text import opens it by itself.

### How to use

From top to bottom:

- **Original:** a preview for images (tap to enlarge), name and size for
  PDFs and texts, and „Originaldatei öffnen“ ([Original](#12-original)). A
  screen reader gets only the button, not the preview.
- **„Angaben“:** „Typ“, „Dokumentdatum“, „Quelle“, „Importiert“.
- **„Erkannte Angaben“:** every fact with „Wert“ and „Einheit“, or „Keine
  Angaben erkannt.“ If a fact has a field of the type, in groups:
  - the values of the fields, with the names and in the order of the type;
  - the rows of a card or table, each below its own date, or below „Zeile
    2“ without one;
  - „Weitere Angaben“: all other facts;
  - one grey line with the fields without a value, e.g. „Noch leer:
    Nächster Termin“. Nothing has to be filled in.

  A date of its own stands below a value („Datum: 12.01.2026“) only if it is
  not already above it or the date of the document. If all facts of an entry
  without fields share one, it stands once above them: „Alle Angaben vom
  12.01.2026“. A value that a person added says „Von dir ergänzt“.
- **„Volltext“:** the full text, selectable.
- Pencil buttons to [correct](#9-correction), the trash button in the app
  bar to [delete](#13-delete).
- „Geprüft“ at the bottom, while the entry waits for a review.
- After a [text import](#4-text-import) a card asks to check the recognized
  details, and the bar at the bottom has „Speichern“ and „Verwerfen“
  (deletes the entry).
- The app bar shows the same status icon as the timeline.
- „Zurück“ leads to where the entry was opened from (timeline or answer).

**Not read yet:** while the backend reads the document, the entry shows „Wird
verarbeitet“ with „Das Lesen dauert etwa 20 bis 60 Sekunden. Du kannst die
App schließen.“ and the original; it changes by itself when the values are
there. After a failure it shows the reason, „Erneut versuchen“ and
„Löschen“.

How the entries that wait for a review follow one after another:
[reviewing entries](#19-reviewing-entries).

**Verification marks** ([section 8](#8-checking-values-with-ocr-verification)):
between the original and „Angaben“ a card sums up the comparison („5 von 6
Werten im Original gefunden (83 %)“, or „Nicht mit dem Original abgeglichen“
with the reason) and has an info button for the explanation. While the entry
waits for a review, its icon is red and it says why; after „Geprüft“ it says
„Von dir geprüft am 03.11.2026“. „Dokumentdatum“, „Quelle“ and every
fact found in the original carries no mark (since 2026-11-22); one not
found gets the red line „Bitte prüfen: nicht im Original gefunden“ (after
„Geprüft“ a grey „Nicht im Original gefunden“), or „Bitte prüfen: Wert oder
Datum nicht im Original gefunden“ if it has a date of its own, because the
comparison searches both together; one a second AI model read
differently „Bitte prüfen: von zwei KI-Modellen nicht gleich gelesen“. A value
text recognition did not find but two AI models read the same (`source:
model`, since 2026-12-13) gets the neutral grey line „Von zwei KI-Modellen
gleich gelesen“, without a jump; the card then counts only the values in the
original and names the others in a line of its own (section 8). A corrected value shows
the result in its correction hint („… · im Original gefunden“); if it was not
found, the red line stands below the hint until „Geprüft“. After a
correction all of this comes from the backend's response.

**Jump to the original:** a value with a location carries a small grey
icon after it; tapping the row (not the pencil) shows the value in the
original ([Original](#12-original)).

### Behind the scenes

- `GET /api/v1/entries/{id}` returns the full entry (API.md section 2),
  including `corrections`, `verification` and `reviewReasons`. The app
  shows the current values as they come and marks corrected fields from
  `corrections`; it computes nothing itself.
- For images the original is loaded once for the preview and reused when
  it is opened.

### Limits

- Read-only except for the correctable fields (see [correction](#9-correction)).
- An empty field cannot be filled in yet, and the own date of a value cannot
  be corrected, also if the date is what was misread.
- No sharing or exporting of an entry.

### Status

**Done**, including the verification marks and the jump to the original.

---

## 12. Original

### What it does

Shows the uploaded original file, so the recognized values can be compared
with the document itself.

### Where

[Entry](#11-entry) → „Originaldatei öffnen“, or a tap on the image preview.
At one value: a tap on a value with the small grey icon in the entry.

### How to use

- **Image:** pinch to zoom, drag to move.
- **PDF:** the pages one below the other, zoomable.
- **Text import:** the text, selectable and scrollable.

**Jump to a value in the original:**

- **Where it starts:** in the [entry](#11-entry), every value with at
  least one location (`documentDate`, `issuer`, any fact; also a corrected
  value that was found) can be tapped. A small grey icon after the value
  shows this; screen readers read the row with „Im Original zeigen“. Values
  without a location look and behave as before. The pencil stays a button of
  its own, so correcting is not
  affected. „Typ“ and „Importiert“ are never checked and never tappable.
- **How the place is shown:** a screen with the name of the field as
  title and the value below it, e.g. „Hämoglobin“ / „14,2 g/dl“:
  - **PDF:** only the page of the location, zoomed in on it; the rectangle
    has a light fill and a thin frame in the color of the module. Other
    rectangles of the same value on this page are filled more lightly. The
    bar at the bottom says „Seite 2“.
  - **Photo:** the photo upright, with the rectangle over it, zoomed in.
  - **Text import:** the full text with the range highlighted, scrolled so
    that it is in the upper third.
  - Pinch to zoom, drag to move, as in the original.
- **Several locations** (at most 3, best first): „Fundstelle 1 von 2“ with
  the buttons „Vorherige Fundstelle“ and „Nächste Fundstelle“; a location
  on another page switches the page („Fundstelle 2 von 2 · Seite 2“).
- **Whole original:** the button „Ganzes Original öffnen“ (top right) opens
  the file as above.
- **Back** leads into the entry (from the whole original first back to the
  location).
- If a location cannot be shown (page missing, image not decodable), the
  screen says „Diese Stelle kann nicht angezeigt werden.“ or „Das Bild kann
  auf diesem Gerät nicht angezeigt werden.“ and offers „Ganzes Original
  öffnen“.

<img src="features/jump-entry.png" width="260" alt="Entry „Laborbefund“: date, issuer and facts, each with a small grey icon; CRP („Nicht im Original gefunden“) without the icon"> <img src="features/jump-pdf.png" width="260" alt="Location of „Ramipril 5 mg“ on page 2 of a PDF: the value framed, bar „Fundstelle 2 von 2 · Seite 2“ with arrows"> <img src="features/jump-text.png" width="260" alt="Location of „Blutdruck“ in a text import: „135/85 mmHg“ highlighted in the full text">

### Behind the scenes

- `GET /api/v1/entries/{id}/file` returns the file exactly as uploaded
  (from the encrypted files on the server's disk if the backend is set up
  with `FILES_DIR`, otherwise from MongoDB GridFS), with
  `Content-Disposition` (RFC 6266),
  `X-Content-Type-Options: nosniff` and `Cache-Control: private, no-store`,
  so the original does not end up in any cache.
- **App:** images with Flutter's `Image` in an `InteractiveViewer`, PDFs
  with `pdfx` (the PDF functions of Android and iOS), texts decoded as
  UTF-8 (a broken byte becomes „�“ instead of an error; a BOM is removed).
- **For the jump:** `verification.fields[].locations` give the page and a
  rectangle as fractions of the page (0–1, origin top left), independent of
  the resolution. For photos they refer to the photo shown upright (EXIF or
  HEIC rotation applied), which is also how Flutter shows it. For a text
  import a location is a range `start`/`end` in `fullText` (Unicode code
  points).
- **App, jump** (`OriginalLocationScreen`, `LocationOverlay`):
  - PDF: the one page is rendered as an image with `pdfx` (2000 px wide)
    instead of drawing over the PDF viewer, whose page position and zoom
    are not available. Rendered pages are kept while the screen is open.
  - Photo: the size comes from the decoded image. Flutter applies the EXIF
    orientation while decoding (the platform the HEIC rotation), so it is
    already the upright size the fractions refer to; the size in the file
    header would be swapped for a portrait photo. A test decodes a JPEG
    with orientation 6 (8×4 raw, 4×8 upright).
  - Page and photo are fitted into the screen (`BoxFit.contain`); each
    rectangle is offset plus fraction × shown size. The start zoom (1× to
    3×) centers the location and never shows area beside the page.
  - Text import: code points are converted to Dart string indices
    (`TextLocation.utf16Range`), so emojis before the value do not shift
    the highlight. Shown is `fullText`, not the decoded file.
  - The image of an entry is loaded once and reused for the preview, the
    location and the whole original.

### Limits

- Android may not be able to show HEIC; the app then says „Das Bild kann
  auf diesem Gerät nicht angezeigt werden.“
- The file is loaded again every time (no offline copy, on purpose).
- No download or sharing of the original.
- References `[n]` of an answer do not lead to a place in the original yet;
  a design is proposed in API.md, section 4.
- Jump: the locations do not say whether two rectangles are two lines of
  one value or two separate matches, so „Fundstelle 1 von 2“ steps through
  rectangles, and a value spanning two lines counts as two locations.
- Jump: rotated PDF pages (`/Rotate`) are not handled (the backend does
  not test them either).
- Jump in mock mode: the rectangles of the sample data are computed from
  the layout of the mock files. For a photo or PDF uploaded in mock mode
  they do not match the real file; only the real backend measures them.

### Status

Showing the original: **Done.** Jumping to a value: **Done**; tested with
the mock on Android, a test against the real backend is **open**.

---

## 13. Delete

### What it does

Deletes an entry completely: entry, original file, search chunks and the
stored words of the original.

### Where

[Entry](#11-entry) → trash button in the app bar („Eintrag löschen“).

### How to use

1. Tap the trash button.
2. Confirm „Eintrag löschen?“ („Eintrag, Originaldatei und Suchabschnitte
   werden endgültig gelöscht.“) with „Löschen“, or „Abbrechen“.
3. The app says „Eintrag gelöscht.“, closes the entry and reloads the
   timeline.

### Behind the scenes

- `DELETE /api/v1/entries/{id}` → `204`.
- The backend deletes in this order: chunks with embeddings, the words of
  the original (collection `ocr`), the original file, **the entry last**.
  If a step fails, the answer is `500` and the entry stays visible; deleting
  again removes the rest. If the app drops the connection after deleting has
  started, it still runs to the end (own time limit of 30 s).
- Afterwards the same file can be uploaded again.

### Limits

- No undo, no recycle bin.
- One entry at a time.
- Deleting the same entry twice gives `404`.

### Status

**Done.**

---

## 14. Questions with sources

### What it does

Answers a question about the user's own documents, only from what is in
them, always with the sources. If nothing matches, the answer is always
„Dazu finde ich nichts in deinen Dokumenten.“ (in English „I can't find
anything about that in your documents.“), in the app's language.

### Where

Tab „Fragen“.

### How to use

1. Type the question in „Deine Frage“ (at most 500 characters) and send it.
   If it is longer, the field says so and it cannot be sent.
   The hint below says that the answer is based only on the uploaded
   documents.
2. While searching: „Suche in deinen Dokumenten …“.
3. The answer appears with references like [1]; below it „Quellen“: one
   compact card per source (see below).
4. Tap a reference in the answer text to jump to its source (see below), or
   tap a source to open its entry; „Zurück“ leads back to the answer.
5. On an error: „Erneut versuchen“.

**References in the answer text:**

- Every reference with a matching source (`sources[].number`) is a link:
  in the primary color, bold, lightly underlined. In a list like [1, 3]
  each number is a link of its own. A reference without a source stays
  plain text.
- Tapping it scrolls to that source card, expands it and highlights it
  briefly (a light background that fades out after about a second).
- The answer text can still be selected and copied (long press); a short
  tap follows the link. The copied text is unchanged, with the references.
- Screen reader: a reference reads „Quelle 1 anzeigen“ and expands
  source 1.

**Compact sources:**

- Each source is one line: the number as in the answer text, the type
  icon, „Typ · Datum“ (e.g. „Laborbefund · 14.10.2026“) and the issuer
  below it. A long issuer is shortened with „…“. The text is hidden.
- The card has two separate tap targets, divided by a thin vertical line:
  - **Left part:** opens the entry.
  - **Arrow on the right** (tooltip „Textstelle anzeigen“): shows the
    whole text of the entry (`fullText`) below the line, in a box of fixed
    height that scrolls by itself to the first marked line (see below).
    The arrow turns up („Textstelle ausblenden“) and hides it again.
    Expanding never opens the entry.
- **What is marked:** not the whole passage (in a short document that is
  often the whole text), only up to 3 lines of it that match the answer
  sentence citing this source: lines with a number from that sentence
  (`2,1` and `2.1` count as equal), or with at least two of its rarer
  words. A unit or word that is on many lines counts little; the question
  counts half; a date alone (often also in the header) marks a line only
  if the sentence has nothing else. Long lines are split into sentences.
- **When nothing is marked:** for a general answer (e.g. to „Was steht in
  meinen Befunden?“), when no line matches clearly, or when the marks would
  cover more than 35 % of the text. The text is still shown, scrolled to
  the start of the passage.
- If several sources of the answer come from the same entry, the box also
  marks the lines of the others, lightly; those of this card are stronger.
  Light marks are left out if all marks together would pass 35 %.
- The entry is loaded when a card is first expanded (`GET /entries/{id}`),
  once per entry and answer, also when two cards show the same entry.
  While it loads, the box shows a spinner.
- The passage is found even when the excerpt differs from the full text in
  spaces and line breaks (the backend trims paragraphs and lines when it
  builds chunks). If it is still not found, the card shows only the
  excerpt in italics and quotation marks, as before.
- If the entry cannot be loaded, a quiet line says „Der ganze Text kann
  gerade nicht geladen werden.“ with „Erneut versuchen“, and the excerpt
  is shown below it. For an entry deleted in the meantime the line says
  „Der Eintrag ist nicht mehr vorhanden.“, without retry.
- Every card expands on its own. A new answer starts with all cards
  collapsed; after „Zurück“ from an entry the cards stay as they were.
- The number always comes from the backend, so gaps (e.g. only 1 and 3)
  stay correct.
- Screen reader: the left part reads e.g. „Quelle 1: Laborbefund,
  14.10.2026, Labor Muster GmbH, Salzburg“ with the hint „Eintrag
  öffnen“; the arrow reads „Textstelle von Quelle 1 anzeigen“ (or
  „… ausblenden“) and reports whether it is expanded.

<img src="features/sources-compact.png" width="260" alt="Answer with references [1] and [2] as links and two collapsed sources from the same Laborbefund, each with an arrow on the right"> <img src="features/sources-expanded.png" width="260" alt="Source 2 expanded after tapping [2]: the full text of the Laborbefund in a box, „Befundart: Blutbild klein“ strongly and „Leukozyten 6,8 G/l“ lightly highlighted">

### Behind the scenes

- `POST /api/v1/questions` with `question` and `module`
  ([API.md 3.6](API.md#36-ask-a-question)), HTTP timeout 60 s.
- **Retrieval (RAG):**
  1. Embed the question (`gemini-embedding-2`).
  2. Atlas Vector Search finds the 5 best chunks of the module.
  3. **First layer:** chunks with a score below **0.82** are dropped, as are
     chunks whose entry no longer exists. If none is left, the backend
     answers with the fixed sentence **without** calling the language model.
  4. The language model gets the question and only these chunks. It must
     answer only from them, in the language of the request (German or
     English, the app's language), with references `[n]`, and gives no
     medical assessments (no „normal“, „erhöht“, no advice). Values, units
     and names stay as they are in the document.
  5. **Second layer:** an answer without a valid reference counts as
     nothing found (fixed sentence, `found: false`). An answer without
     sources never reaches the app.
- `sources` only lists the chunks the answer cites; the numbers match the
  references (they can have gaps, e.g. 1 and 3). Date and issuer of a source
  show the current, corrected values.
- **Nothing found in the app:** with `found: false` the app shows its own
  sentence from the ARB file (`questionNotFound`) in the app's language,
  whatever the server's `answer` says, and no sources, even if some came
  along (since i18n PR 6, 2026-12-09). So an English app never shows the
  backend's German sentence. The quotation marks around the question and
  the excerpt are part of the ARB text too („…“ in German, “…” in
  English).
- The threshold 0.82 was calibrated with `cmd/calibrate` on the demo data
  (45 questions): relevant questions scored 0.830–0.902, unrelated ones up
  to 0.808 ([docs/calibration](calibration/)).
- Answering has 45 s; retries and fallback as for
  [reading](#7-reading-with-gemini). The second reading model never answers
  questions.

### Limits

- Answers come from the full text, not from corrected facts.
- One question at a time, no follow-up questions with context.
- The threshold was calibrated on synthetic data with a margin of 0.012;
  letterheads and addresses in chunks can make unrelated questions score
  close to it (e.g. questions mentioning „Salzburg“).
- A source shows its passage in the full text, not on the page of the PDF
  or photo. The passage is found by its words; if the same excerpt occurs
  twice in the text, the first occurrence is used.
- The marks compare terms, not meanings: an answer that rephrases
  („Ferritinwert“ instead of „Ferritin“, „Oktober“ instead of a date
  without a day) may leave a line unmarked. Rather nothing than too much.
- The question and the matching chunks are sent to Gemini (see
  [privacy](#privacy)).

### Status

**Done**, including compact sources, the full text with the matching lines
marked (nothing rather than too much) and tappable references.

---

## 15. Login and account

Since 2026-11-18 every user has an account (docs/API.md, section 1 "Login
and tokens", 3.10–3.15). The app shows the modules only after login,
password change and consent. Four parts: [login](#151-login),
[own password](#152-own-password), [consent](#153-consent) and
[settings](#154-settings).

```
App start
├── no token / expired ───────────────► „Anmelden“
├── token → GET /me
│     ├── 401 ────────────────────────► „Anmelden“ + „Bitte melde dich erneut an.“
│     ├── no network / 5xx ───────────► error with „Erneut versuchen“ (token kept)
│     ├── mustChangePassword ─────────► „Eigenes Passwort festlegen“
│     ├── consentVersion ≠ 2026-12-12 ► „Bevor du startest“
│     └── otherwise ──────────────────► „Lifelog“ (modules), ⚙ „Einstellungen“
```

### 15.1 Login

#### What it does

Logs in with username and password and keeps the token on the phone, so the
user stays logged in for 180 days (since 2026-12-25, before 30).

#### Where

The first screen while there is no valid token: „Anmelden“.

#### How to use

1. Type „Benutzername“ and „Passwort“. The eye icon shows or hides the
   password.
2. Tap „Anmelden“.
3. Wrong data: „Benutzername oder Passwort stimmt nicht.“ After 5 failed
   attempts the server locks for a while: „Zu viele Fehlversuche. Bitte warte
   etwa 1 Minute.“ (or „… 3 Minuten.“, rounded up).
4. „Passwort vergessen? Melde dich bei uns.“: there is no reset in the app
   during the test phase.

#### Behind the scenes

- `POST /api/v1/auth/login`; the response has the token, `expiresAt`,
  `mustChangePassword` and the user.
- The token and `expiresAt` go into the secure storage
  (`SecureSessionStore`, package flutter_secure_storage 11.2.0): on Android
  encrypted with a key in the Android Keystore, on iOS in the Keychain with
  „this device only“. Never into normal settings. **The password is never
  stored**; it lives only in the text field.
- From then on every request carries `Authorization: Bearer <token>`: JSON
  calls, uploads, text import, transcription and the original file. Only
  `/status` and the login go without. The token is never logged and never
  part of an error message.
- The username field has no autocorrect, no suggestions and no capital
  letter at the start; the backend lowercases it anyway.
- Android: `allowBackup="false"` and data extraction rules keep the app's
  data out of cloud backups and device transfers.
- At start the app checks a stored token with `GET /me`. Expired (by
  `expiresAt`) or `401`: token deleted, login with „Bitte melde dich erneut
  an.“ No network: the token stays and the app offers „Erneut versuchen“.
- If any call answers `401` while the app is in use, one central place
  (`GuardedApiClient` → `SessionController`) deletes the token and the local
  data, closes every page and shows the login with the same notice.

#### Limits

- No „Passwort vergessen“; a new password comes from us (`cmd/users
  reset-password`).
- No biometric unlock; the token stays valid for 180 days unless the user
  logs out, changes the password on another device, or we revoke it.
- Mock mode: test accounts `tester01` (start password) and `admin`; the
  login screen names them. Every account sees the same sample data.

#### Status

**Done.**

### 15.2 Own password

#### What it does

Replaces the start password after the first login, and changes the
password later from the settings.

#### Where

„Eigenes Passwort festlegen“ right after the first login (no way back, only
„Abmelden“); „Einstellungen“ → „Passwort ändern“.

#### How to use

1. Type „Bisheriges Passwort“, „Neues Passwort“ and „Neues Passwort
   wiederholen“.
2. Tap „Passwort speichern“.
3. Success: „Passwort geändert. Andere Geräte wurden abgemeldet.“

#### Behind the scenes

- The app checks first: at least 10 characters, at most 72 bytes (umlauts
  count twice, emojis four times), not the current password, both new ones
  equal. Then `POST /api/v1/me/password` (`204`).
- A refusal by the server is shown in the app's own words: „Das bisherige
  Passwort stimmt nicht.“ (`WRONG_PASSWORD`), what is wrong with the new one
  (`WEAK_PASSWORD`), or the wait after too many attempts
  (`TOO_MANY_ATTEMPTS`). A wrong current password counts as a failed attempt.
- The backend ends all other tokens of the account; this phone stays logged
  in.
- If the server asks for a password change while the app is open (`403
  PASSWORD_CHANGE_REQUIRED`, e.g. after a reset), the app closes every page
  and shows this screen.

#### Limits

- No strength meter and no rules beyond length; long passphrases are
  encouraged by the hint text.

#### Status

**Done.**

### 15.3 Consent

#### What it does

Shows what happens with the user's data and asks for explicit consent to
process health data for the test.

#### Where

„Bevor du startest“ after the password change, and whenever the text has a
new version. Read-only under „Einstellungen“ → „Hinweis zum Datenschutz“.

#### How to use

1. Read the notice (scrollable): who runs the test, where the data goes
   (our server at netcup in Germany, MongoDB Atlas in Frankfurt, Google
   Gemini, for voice notes also the recording itself, Claude from Anthropic
   for photos and scanned pages), what happens with routines and reminders,
   who can see it, how long it is kept, how to withdraw.
2. „Zustimmen“ opens the app. „Nicht jetzt“ logs out.

#### Behind the scenes

- The text is in the ARB files (`app/lib/l10n/app_<language>.arb`,
  `consentP1` to `consentP7`), its version (`consentVersion =
  "2026-12-12"`) in `app/lib/session/consent_text.dart`.
- Version 2026-12-12 (until then 2026-12-09): „Was mit deinen Dokumenten
  passiert“ names Claude from Anthropic: it reads photos and scanned pages
  as a check, and any document when Google Gemini is overloaded (paid
  version, no use for improving products). The upload page says the same
  in one sentence. The backend lets Claude read only for users who agreed
  to this version (`SECOND_MODEL_CONSENT`, docs/API.md „Second reading
  model“); everybody else keeps Gemini alone until they agree.
- Version 2026-12-09 (until then 2026-11-26): „Was mit deinen Dokumenten
  passiert“ says that the original files are stored encrypted on our
  server at netcup, the rest at MongoDB Atlas (point K, docs/SERVER.md
  „Original files on disk“). „Wie lange“ names the nightly encrypted
  backup of both on the server in Germany (kept 14 days) instead of „Es
  gibt keine Sicherungskopie“, and that deleted data is gone from the
  backups after 14 days at the latest. Everybody agrees once more.
- Version 2026-11-26 (until then 2026-11-23) adds [routines](#16-routines)
  (API.md §5, 2026-11-23, point 13): routines and their logs (done,
  skipped, amounts) are stored in MongoDB Atlas in Frankfurt and do not go
  to Google Gemini; reminders are planned only on the phone, where a
  reminder can show a routine's name. „Wer deine Daten sehen kann“ now
  names documents and routines.
- Version 2026-11-23 (until then 2026-11-18) names the places precisely: the
  server at netcup in Germany instead of "in the EU", MongoDB Atlas in
  Frankfurt, and that voice notes send the recording itself to Google
  Gemini (since PR #29 Gemini transcribes on servers without a GPU); the
  recording is not stored. With each new version everyone who agreed to an
  older one sees the notice once more after the update. The backend accepts
  any version (API.md 3.15), so an older APK keeps working.
- „Zustimmen“ sends `PUT /api/v1/me/consent` with the version. The backend
  stores it with the time; `GET /me` returns `consentVersion`.
- If the stored version differs from the app's, the notice comes again. A
  new version of the text therefore only needs a new constant.

#### Limits

- Withdrawing works by e-mail to us, not in the app.
- The text is in German and English; no native speaker has reviewed the
  English one yet.

#### Status

**Done.**

### 15.4 Settings

#### What it does

Shows who is logged in and offers display name, password, privacy notice,
icon size, language and logout.

#### Where

The large gear icon („Einstellungen“) at the top right of the module
overview.

#### How to use

- „Angemeldet als Erika (tester01)“ at the top.
- „Anzeigename ändern“: 1 to 50 characters; „Anzeigename geändert.“
- „Passwort ändern“: see [own password](#152-own-password).
- „Hinweis zum Datenschutz“: the consent text, read-only.
- „Symbolgröße“: „Normal“, „Groß“ or „Sehr groß“ for the status icons, with a preview.
- „Sprache“: „Wie am Handy (Deutsch)“ (the default: the phone's language,
  English if the app does not have it) or one of the app's languages, each
  named in itself; a language no native speaker has reviewed yet shows
  „(Entwurf)“. Applies at once; documents and what you type are never
  translated. Every screen of the app is translated (since i18n PR 6,
  2026-12-09): login, password, consent, settings, modules screen, tab
  bar, routines with their reminders, timeline, entry with its
  verification, correction dialogs, upload with the upload queue and the
  voice note, questions and the original. Answers come in the app's
  language, and errors of the backend are shown in it.
- „Abmelden“ → „Abmelden?“ → „Abmelden“.
- Only in debug builds („Nur in der Entwicklerversion“): „Nächste
  Erinnerung jetzt zeigen“ shows the reminder of a routine at once: the
  next open occurrence of today, or the last overdue one if none is left;
  otherwise „Heute ist kein Termin mehr offen.“ For trying reminders out,
  and as a fallback in a demo, since reminders are approximate.

#### Behind the scenes

- Display name: `PATCH /api/v1/me`; the app checks the length first and
  shows an error in its own language if the server still refuses.
- Logout: `POST /api/v1/auth/logout` (errors ignored), then the app deletes
  the token, empties its temporary folder (recordings, copies of photos and
  PDFs) and the image cache, removes every planned and shown reminder,
  closes every page and shows the login. The MaterialApp gets a new key, so
  no data of the previous user stays in memory. The same happens whenever
  a session ends (`401`, „Nicht jetzt“ on the consent notice).
- Icon size and language are stored on the device (`display_settings.json`,
  read before the first frame) and stay after logout.
- A new language plans the [reminders](#16-routines) again, because the
  phone keeps their text.
- Every request carries `Accept-Language` with the app's language (`de`,
  `en`), also from the reminder buttons in the background; the backend
  answers questions, the sentence for "nothing found" included, in that
  language and passes it to the transcription as a hint (docs/API.md,
  "Language of a request").
- A new language is a new ARB file, with no change to the app's code
  (app/README, "Add a language"). So that it stays that way, CI runs
  `dart run tool/check_ui_literals.dart` (since i18n PR 8): it fails on a
  text the user sees that is fixed in the code of `app/lib/`, and on any
  string with German characters. What is no UI text on purpose (the app's
  name, a German `message` that is never shown, document text) stands with
  a reason in `app/tool/ui_literals_allow.txt` (app/README, "Check for UI
  texts in the code").

#### Limits

- The username cannot be changed; deleting the account goes through us.
- Other devices stay logged in after a logout here (only a password change
  ends them).

#### Status

**Done.**

---

## 16. Routines

### What it does

Routines are like alarm clocks for things the user wants to do regularly:
take vitamin D every morning, measure blood pressure twice a day for two
weeks, drink a glass of water every hour. The user marks each occurrence
as done or skipped and sees the progress („heute 1 von 2“, „Tag 6 von
14“, „heute 1.250 von 3.250 ml“). The phone reminds of each occurrence
with a notification that has the buttons „Ja“, „Nein“ and „Andere Menge“.
A routine can also have an alarm („Wecker“): then the phone rings at the
time, even on silent (Android only).
Wish of Prof. Pree (meeting of 2026-11-16); stage 1 of the concept
(API.md 3.16–3.27).

### Where

- Tab „Routinen“ in every module, between „Zeitleiste“ and „Upload“
  (usable in `health`). The button „Neue Routine“ is at the bottom right.
- A tap on a routine opens its detail page, titled with its name.
- Reminders appear in the phone's notifications: the routine's name as
  title, „08:00 · 2 Stück – erledigt?“ as text („08:00 – erledigt?“
  without an amount).
- Debug builds only: „Einstellungen“ → „Nächste Erinnerung jetzt zeigen“
  ([settings](#154-settings)).

### How to use

**Create a routine**

1. „Neue Routine“ opens the form.
2. „Name“, e.g. „Vitamin D“ (1 to 60 characters, unique in the module; the
   field counts Unicode code points, like the backend).
3. Optional „Mit Menge“: „Menge“ per occurrence (e.g. 2 or 0,5) and
   „Einheit“ (suggestions „Stück“, „ml“, „g“, „mg“, „Tropfen“; any unit
   up to 20 characters). The number is read in the app's language: „1.500“
   is 1500 in German and 1.5 in English. While it contains a „.“ or „,“,
   the field shows how it is read („= 1500 ml“), also in „Andere Menge“ and
   „Zusätzlich eintragen“. Common units are shown in singular or plural to
   fit the amount, whichever form was typed: „1 Tablette“, „2 Tabletten“;
   in the progress the target decides („heute 6 von 7 Tabletten“, „heute
   1 von 1 Tablette“). Other units stay as typed.
4. „Rhythmus“: „stündlich“ (every N hours within a „Zeitfenster“, „von
   08:00 bis 20:00“), „täglich“ (every N days at the „Uhrzeiten“) or
   „wöchentlich“ (on the chosen „Wochentage“ every N weeks, at the
   „Uhrzeiten“). The buttons beside the interval change N; „Uhrzeit
   hinzufügen“ adds a time, a tap on a time changes it. The dialog
   „Uhrzeit“ has two large fields „Stunde“ and „Minute“ with a number
   keyboard: the value is selected, so typing replaces it; a complete hour
   moves on to the minutes (two digits, or a single 3 to 9, since no hour
   starts with those; after 0, 1 or 2 a second digit may follow); „OK“
   only accepts 00–23 and 00–59
   („00 bis 23“, „00 bis 59“ otherwise), „Abbrechen“ changes nothing.
5. Optional „Wecker“, see „Alarm“ below.
6. „Zeitraum“: „Beginn“ (default today) and „Ende“, or „Kein Ende“.
7. The card at the bottom states the plan in one sentence. „Speichern“:
   „„Vitamin D“ angelegt.“
8. After the first routine the app explains why it needs notifications
   („Damit Lifelog dich an deine Routinen erinnern kann, braucht es die
   Erlaubnis für Mitteilungen.“, „Später“ / „Weiter“); „Weiter“ opens the
   system dialog.

**Alarm** (Android; the switch „Wecker“ in the form, off by default)

- The phone rings at the time for up to 60 seconds, also on silent, with
  the tone the user has set for the phone's alarm clock and at the volume
  of alarms. „Ja“ or „Nein“ ends it at once.
- Without an answer the ringing ends by itself, and a silent reminder with
  the same buttons stays. The phone rings again after 10 and after 20
  minutes, then only the silent reminder is left. A tap on it opens the
  app; it stays until the occurrence is answered.
- An answer taken back with „Rückgängig“ in these 20 minutes lets the
  phone ring again; the same after a pause, or after the alarm was off.
- „In 10 Minuten“ (in place of „Andere Menge“): the phone rings again 10
  minutes later, with everything that follows. Nothing is logged. The
  amount can be entered after a tap on the reminder.
- Switching it on asks for what is missing: notifications, then (after
  „Damit der Wecker pünktlich klingelt, erlaube Lifelog auf der nächsten
  Seite, Wecker zu stellen.“) the phone's page for alarms. „Später“ leaves
  the switch on.
- As long as alarms are not allowed, the routine gets normal reminders. A
  notice says so in the form and above the list, with „Erlauben“; the same
  with „Einstellungen öffnen“ if the user turned off „Wecker für Routinen“
  in the phone's settings.
- „Probealarm“ rings once after about 10 seconds, so that the phone can be
  locked before; „Stopp“ ends it. It shows whether this phone lets the
  alarm through. If the phone's alarm clock is set to no tone, nothing is
  heard, here too. Another tone only for these alarms: in the phone's
  settings, in the notifications of Lifelog, „Wecker für Routinen“, sound.
- With „Nicht stören“ it rings if the phone allows alarms there.
- The list shows an alarm clock beside the name, the detail page
  „Wecker: an“.

**Log an occurrence**

- On the card under „Heute“: „Ja“ (done, with the target amount), „Nein“
  (skipped) or „Andere Menge“ (the occurrence opens with the amount field;
  „Menge speichern“). The snackbar „„Vitamin D“ erledigt.“ offers
  „Rückgängig“ for 8 seconds. An occurrence that is past and still open
  shows „Termin um 08:00 – noch offen“ in red. When all are logged: „Für
  heute erledigt“.
- In the reminder: „Ja“ and „Nein“ send the log without opening the app;
  the reminder disappears once it worked. „Andere Menge“, or a tap on the
  reminder itself, opens the app at the occurrence. An entry, an original
  or a detail that is open closes for it; a dialog, a sheet and the form of
  a routine stay open, because something typed could be lost, and the
  occurrence is there after closing them. An entry or a routine that is
  just being saved stays open too, so that its message appears and the
  lists show the change.
- If the occurrence was logged already (e.g. on another device): „Dieser
  Termin ist schon eingetragen.“ as information, not as an error.

**Detail page** (tap on a routine)

- The status, the plan, „Menge“, „Beginn“, „Ende“, „Wecker: an“. A pause
  is named here and in the list, also before the start („beginnt am
  30.12.2026, pausiert bis 05.01.2027“).
- „Fortschritt“ for „heute“, „Woche“ and, with an end date, the day of the
  period („Tag 6 von 14“). A line without an occurrence and without anything
  done is left out, and the whole section if no line is left. From the
  start on, the day of the period stays, also when the whole period is
  paused.
- „Termine heute“ with „Eintragen“ or „Zurücknehmen“; „Nächste Termine“ (up
  to 3 on the six days after today; if there are none: „Bis 10.11.2026
  gibt es keinen weiteren Termin.“, also in the list).
- „Zusätzlich eintragen“ (routines with an amount): an extra amount
  without an occurrence, e.g. an extra glass; it counts for the amount,
  not as an occurrence.
- „Verlauf“: the logs of the last 30 days with time, status, amount and
  where they came from („in der App“, „über die Erinnerung“,
  „zusätzlich, in der App“); the bin deletes one.
- „Aktionen“: „Pausieren“ („Bis ich fortsetze“, „Für eine Woche“, „Bis zu
  einem Datum …“) or „Fortsetzen“; „Bearbeiten“ (the form, „Routine
  bearbeiten“); „Löschen“ („Routine löschen?“: the routine and its whole
  history).

**Reminders off**

Without the permission the tab shows „Erinnerungen sind ausgeschaltet. Du
kannst Routinen trotzdem eintragen.“ „Einschalten“ asks again; if Android
no longer asks, it opens the app's notification settings, with the hint
„Bitte erlaube Mitteilungen unter Einstellungen › Apps › Lifelog ›
Benachrichtigungen.“

**Reminders for more than 7 days**

The app plans 7 days. Who neither opens it nor answers a reminder gets
„Deine Erinnerungen hören bald auf“ on the sixth day, with „Öffne Lifelog
einmal, damit Erinnerungen und Wecker weiterlaufen. Die App plant höchstens
7 Tage voraus.“

### Behind the scenes

- Endpoints: `GET/POST /api/v1/routines`, `GET/PATCH/DELETE
  /api/v1/routines/{id}`, `POST …/pause`, `POST …/resume`,
  `GET /api/v1/routines/occurrences`, `GET/POST …/logs`,
  `DELETE …/logs/{logId}` (API.md 3.17–3.27).
- **The backend computes** occurrences, status and progress, so app and
  backend never disagree about an occurrence; the app shows them and plans
  local reminders from `GET /routines/occurrences`. No push messages from
  the server.
- **Time zone:** every wall-clock time and date counts in the user's time
  zone (`timeZone` on the account, `PATCH /me`, default Europe/Vienna). The
  app sends the phone's zone. Daylight saving time: a time that does not
  exist moves forward by the gap (02:30 → 03:30), a time that exists twice
  takes the earlier one. Points in time are UTC and come from the server
  clock.
- **One log per occurrence**, secured by a unique index, so a reminder
  button sent twice cannot create two logs (`409 ROUTINE_LOG_EXISTS` with
  the existing log). After a change of the time zone a log stays with its
  occurrence: the same local date and time.
- **Deleting a routine:** its logs, the routine last, then the logs once
  more; it runs to the end even if the app drops the connection.
- No model call: routines cost no Gemini requests and have no daily limit.

**In the app** (`app/lib/screens/routines_screen.dart`,
`routine_form_screen.dart`, `routine_detail_screen.dart`,
`occurrence_sheet.dart`; `app/lib/reminders/`):

- **"Today" comes from the server:** the tab loads `GET /routines` and
  `GET /routines/occurrences` without `from`/`to` (today and six days in
  the user's time zone) and takes today from `from`, never from the
  phone's clock. It reloads after every change, when the app comes back to
  the foreground, and when pulled down. Logs from the app never send
  `takenAt`; the server sets the time.
- **Time zone:** at the start of a session and on every return to the
  foreground the app compares the phone's IANA name (package
  flutter_timezone 5.1.1) with `timeZone` from `GET /me` and sends
  `PATCH /me` if they differ. Then the tab loads again, because today, the
  progress and the occurrences change with the zone. A name the backend
  refuses is not sent again in this session.
- **Reminders** (package flutter_local_notifications 23.0.4, as API.md
  3.16 "Reminders in the app"; `RoutineSync`, `planReminders`):
  - Planning horizon 7 days: from the occurrences of today and the next
    six days, every `open` one whose `dueAt` lies ahead gets a reminder;
    never `done`, `skipped` or `paused`. The nearest first, at most 60
    (iOS keeps 64 per app).
  - Planned with `dueAt` in UTC as it comes from the server; the phone
    converts no time zone. Approximate (`inexactAllowWhileIdle`), except
    the rings of an alarm (see below).
  - One that is due but still held back by Android stays planned when the
    app plans anew (`staysPlanned`), as long as its occurrence is open and
    it is not too old (see the restart below).
  - Planned again at the start of a session, on every return to the
    foreground, after every log, pause, resume, change, deletion or new
    routine, after a new time zone or a new language of the app, and after
    every answer to a reminder („Ja“, „Nein“), also in the background with
    the app closed. If loading
    fails (no network), the planned reminders stay as they are. Runs in
    the app never overlap; logging out waits for a run under way, so that
    it cannot plan on after the reminders were removed. A change counts
    wherever the user is when the server answers: the reminders are planned
    and the open list loads again also if the page or the module was left
    meanwhile (`RoutineSync.changed`).
  - The steps on the phone (a new plan, a ring that has ended, a button,
    the logout) run one after the other (`Reminders.inTurn`); none of them
    waits for the network of another.
  - Reminders already shown are removed when their occurrence is no longer
    open (logged, paused) or their routine is deleted; one of an open
    occurrence stays.
  - Each reminder has a stable ID from routine and `dueAt` (31-bit FNV-1a),
    so the app can remove exactly that one after a log. The payload holds
    only module, routine ID, `dueAt` and, for an alarm, what it is and
    where it stands, never the name.
  - „Ja“ and „Nein“ run in a background isolate: it reads the token from
    the secure storage and sends `POST …/logs` with `source:
    notification`. `201`, or `409` (already logged), removes the reminder;
    on any other outcome (no network, expired token, `5xx`) it stays, and
    a tap on it opens the app at the occurrence, where an error is visible.
    After a success it plans the reminders anew with the same token
    (`replanReminders`), so the seven days move on for someone who only
    answers reminders; if that fails, the old plan stays. If the app is
    open, its tab reloads and it plans once more.
  - After a restart or an update of the app a receiver plans the last list
    again without opening the app (`RECEIVE_BOOT_COMPLETED`); the next
    start of the app plans anew anyway. Android 15 and later also starts it
    when the app is opened after a forced stop. The package would bring
    everything that is overdue at once, however old, so the app has a
    receiver of its own in its place (`ReminderBootReceiver.kt`): it first
    takes out of the list what is too old, a ring after 1 hour and any
    other reminder after 12 hours. A new plan has the same limits
    (`ringLateAtMost`, `reminderLateAtMost`). A test fails when the version
    of the package changes, because the receiver relies on how the package
    stores its list.
  - Text, buttons and the name of the channel are in the app's language,
    the same from the app and from the background: the isolate reads the
    stored setting and the phone's languages once. A new language (in the
    settings, or on the phone with „Wie am Handy“) plans again and renames
    the channel under its old ID. iOS takes the words on the buttons at the
    next start of the app.
  - Android: channel „Erinnerungen an Routinen“ (`routine_reminders`), high
    importance, category reminder, `visibility: private`, own icon
    `ic_stat_lifelog`. iOS (prepared, not built): no name at all, title
    „Lifelog: Erinnerung“, text „Zeit für deine Routine · 08:00“.
  - **Alarm** (`alarmReminders`, `alarm_rings.dart`): for each occurrence
    up to three rings (0, 10, 20 minutes) with `exactAllowWhileIdle`, and
    a silent reminder after 22 minutes, inexact. A ring at or after the
    routine's next occurrence is left out. Only the nearest 21 occurrences
    get the second and third ring: with 60 alarms that is 162 planned
    entries, plus at most four for each alarm that is under way (ringing,
    or put off with „In 10 Minuten“), the one on the sixth day and
    „Probealarm“, of the 500 Android allows an app. Not `alarmClock`:
    Android would show each of them as the next alarm in the status bar.
  - **An alarm that is due** (`planDueAlarms`): every new plan plans again
    what is still to come of it, so it rings on whatever happened before.
    Two things go on as the user has chosen, and stand in the payload for
    it: the new start after „In 10 Minuten“, and „Ja“ or „Nein“ without
    network, after which only the silent reminder is left. An answer that
    arrives, or a pause, ends both.
  - **The ring** repeats its tone (`FLAG_INSISTENT`) until `timeoutAfter`
    removes it after 60 seconds. Android tells the app when it is gone, also
    after a swipe; the app's background code then shows the silent reminder
    in its place, under the ID of the next ring. So there is only one
    reminder of it at a time. This is deliberate: Android puts two of one
    app together, and a locked screen then hides their buttons until the
    group is opened. If the phone does not start the background code, the
    planned silent reminder comes after 22 minutes, or later, since it is
    inexact.
  - **Buttons:** a tap ends the ringing first. „Ja“ and „Nein“ then send the
    log as above; without network the silent reminder stays. „In 10
    Minuten“ works without network, and with an expired login until the app
    is opened (the logout removes everything). If the routine's next
    occurrence rings before that, the silent reminder stays instead.
  - **Permission** `SCHEDULE_EXACT_ALARM`, which Android 14 and later does
    not give by itself. The app checks it with every plan. If the user takes
    it away, Android ends the app and deletes the rings; the silent
    reminders stay planned, and the next plan has normal reminders.
  - **Tone:** channel „Wecker für Routinen“ (`routine_alarm`), usage alarm,
    sound `content://settings/system/alarm_alert`. Android fixes the sound
    when it creates the channel: another one needs a new channel ID
    (`alarmTone`).
  - **Sixth day** (`openAppAt`): half an hour after an appointment, at most
    6 days after the plan, earlier if the 60 reminders end before. In the
    normal channel, with a text that opens in full. Not planned if no
    routine goes on after the planned days.
- **Mock mode:** sample routines („Vitamin D“, „Blutdruck messen“,
  „Wasser“); occurrences, status and progress are computed in Dart by the
  backend's rules, checked against the cases of
  `backend/internal/core/testdata/routine_occurrences.json`. Reminder
  buttons always open the app there, because the mock's data lives only in
  the app's memory.

### Limits

- At most 50 routines per user, 24 occurrences per day, 100 pauses per
  routine, 100 logs per routine and day; dates from 2000 to 2099.
- A change of the schedule also applies to past days (no plan versions); a
  log whose occurrence no longer exists only counts for the amount.
- No categories, no statistics, no flexible goals („2× pro Woche“), no
  pauses that start in the future (API.md, section 4).
- **Reminders without an alarm are approximate:** Android may deliver them
  later, the more so the earlier they were planned. On the test phone
  (charging) a reminder planned 4 to 5 minutes ahead came 3.3 to 3.5 minutes
  late, about three quarters of the lead time. For reminders planned hours
  ahead Android allows up to about an hour, and in Doze (phone idle on
  battery) more. A demo can use „Nächste Erinnerung jetzt zeigen“.
- **OnePlus and other phones with strict battery savers** can delay or stop
  reminders, also the rings of an alarm. Swiping the app away from the
  recent apps kept them on the test phone; a forced stop removes them until
  the app is opened again. If reminders do not come, allow background
  activity for Lifelog in its battery settings; „Probealarm“ shows whether
  the alarm rings, but only for the next seconds, not for a whole night.
- **An alarm rings on every phone** of the account and does not know what
  was logged elsewhere until the app plans anew: a ring is no proof that
  something was not done. The reminder asks „erledigt?“. Just after
  midnight even a new plan does not know it for an alarm of the evening
  before, because it only loads from today on; for the same reason such an
  alarm does not ring on after „Rückgängig“.
- **An alarm can stay silent:** if the phone's alarm clock is set to no
  tone, the alarm volume is at zero, „Wecker für Routinen“ is set to silent
  in the phone's settings, „Nicht stören“ allows no alarms, or during a
  call. The reminder is there all the same.
- If only „Erinnerungen an Routinen“ is turned off in the phone's settings,
  an alarm rings, but no silent reminder comes between the rings and after
  them, and no notice says so.
- If the phone was off at the time of an alarm, its rings of the last hour
  come together right after unlocking, for up to a minute. After more than
  12 hours nothing comes; the occurrence stays open in the app. An alarm
  that Android itself delivers late is not held back.
- An alarm made after its time starts with the next one, but one whose time
  is changed to one of the last 20 minutes still rings for it.
- An update of the app removes the reminders that are shown (Android does);
  only what is planned comes again.
- For a phone in Doze Android names a limit of one exact alarm per app
  every 9 minutes, which would delay the second of two alarms a few minutes
  apart; on the emulator with Android 17 it did not show.
- If the permission for alarms is taken away between two rings, there can
  be two silent reminders of the same occurrence until the app is opened;
  one answer removes both.
- The iPhone does not ring: the switch is hidden there, and a routine with
  an alarm gets normal reminders.
- After a restart reminders come back only once the phone has been
  unlocked (Android sends `BOOT_COMPLETED` then): a phone that restarted in
  the night and was not unlocked since does not ring in the morning.
- **Planning horizon 7 days:** someone who neither opens the app nor
  answers a reminder, not even the one on the sixth day, gets no reminders
  after 7 days. A phone that was off at the time of that one and for 12
  hours after it does not show it any more. A later solution is a periodic
  background job (e.g. WorkManager) that plans anew.
- After a change of the language, reminders already shown keep theirs; so
  do the planned ones without network, until the app loads them again.
- The lock screen hides a routine's name only if the phone is set to hide
  sensitive content; the package has no `publicVersion` for a neutral text
  (API.md 3.16, reminders, point 7). A hidden reminder shows its buttons
  only after unlocking; an alarm still rings. Checked on the emulator
  (Android 17), not on a phone (see the phone test below).
- Android puts reminders of several routines that are open at the same time
  together on the lock screen: one tap opens the group, a second one shows
  the buttons of a reminder.
- „Andere Menge“ in a reminder removes the reminder at once; if the sheet
  is closed without saving, the occurrence stays open in the app but the
  reminder does not come back.
- The app cannot log afterwards with an entered time, although the backend
  allows it (`takenAt`).
- Stage 2, routine suggestions from uploaded documents, is still a
  proposal.

### Status

**Done** for Android (PR D, tested on the OnePlus 8T); iOS is prepared
(`AppDelegate.swift`, categories for the buttons) but not built yet.

Phone test (OnePlus 8T, debug build against a local backend, 2026-11-26
and 2026-11-27):

| Step | Result |
|---|---|
| Consent 2026-11-26 after the update | shown, „Zustimmen“ works |
| Permission after the first routine | own sentence, then the system dialog; without it the notice and „Einschalten“ |
| Reminder at 21:05 | came at 21:05:27 with name, „21:05 – erledigt?“ and the buttons |
| „Ja“ / „Nein“ in the reminder | log `201` with `source: notification`, reminder gone, app stays closed |
| „Ja“ on an occurrence logged elsewhere | `409`, reminder gone without an error |
| „Andere Menge“ | the app opens at the occurrence; 1 entered → „heute 1 von 2 Stück“ |
| Pause / resume | shown and planned reminders removed / planned again (checked with `dumpsys alarm`) |
| Time zone Lisbon and back | `PATCH /me`, reminders at the new local times, the tab reloads |
| App swiped from the recent apps | alarms stay; the reminder came 3.5 min late |
| Restart, app not opened | reminders back after unlocking; the reminder came 3.3 min late |
| Notifications turned off in the phone's settings | the notice appears, „Ja“ still logs (`201`); „Einschalten“ shows the system dialog again, then the reminders are planned anew |
| „Nächste Erinnerung jetzt zeigen“ | shows the reminder of today; with none open „Heute ist kein Termin mehr offen.“ |
| Lock screen | the test phone's profile shows no notifications on the lock screen at all; the choice „Nur App anzeigen“ (hide content) had no effect on that guest profile, so `visibility: private` could not be checked |
| Logout | `POST /auth/logout` `204`; 0 planned and 0 shown reminders, the package's stored list empty |
| Backend log | no routine names, amounts or units: only method, path with IDs, status, duration |

Alarm, tested on the emulator (Android 17, release build against the
repo's router with stores in memory, 2026-12-24). Loudness and tone need an
ear, and other makers' battery savers a phone: both not tested yet.

| Step | Result |
|---|---|
| Phone silent, locked, app closed, on battery in Doze | rings at the time, after 10 and after 20 minutes, 60 seconds each; the silent reminder is there 1 to 2 seconds later, never two |
| „Ja“ on the locked phone | silent in under half a second, `201`, the phone stays locked, the other rings of the occurrence are gone |
| „In 10 Minuten“ | also without network; rings 10 minutes later, with the app opened in between |
| „Ja“ without network | quiet, the silent reminder stays; „Ja“ again with network → `201` |
| „Nicht stören“ | rings if alarms are allowed; with „no interruptions“ only the reminder |
| During a call | no ringing; the next ring comes 10 minutes later |
| Sensitive content hidden, locked | rings without the routine's name; the buttons work after unlocking |
| Alarm tone of the phone set to none | the reminder comes without a sound |
| Permission taken away, app not opened | the rings are gone, the silent reminder still comes, also after a restart; „Ja“ `201`. After opening: normal reminders and the notice |
| „Wecker für Routinen“ turned off | the notice, normal reminders; back on: the rings are planned again |
| Restart, app not opened | every planned entry is there again after unlocking |
| Update of the app, not opened | every planned entry is there again |
| Phone off from before 08:00 until 08:30 | the rings come together after unlocking, for a minute; then one silent reminder is left |
| Off until 10:00 / until 21:00 | only the silent reminder / nothing |
| Forced stop, opened 3 days later | nothing rings; of these days only the silent reminder of the same morning comes, also while the server takes 10 seconds to answer. An update and a restart after it bring nothing old either |
| Permission for alarms away, 3 days later given back, opened, then an update and a restart | nothing old rings or comes |
| „Ja“, then „Rückgängig“ while the alarm is due | rings again 10 and 20 minutes after `dueAt`, also with the page left before „Rückgängig“ |
| Tap on the silent reminder, back without an answer | it is still there |
| Sixth day (clock moved) | the reminder with its full text when opened; a tap opens the app, which plans anew |
| 60 occurrences with an alarm | 163 planned entries in about 1.5 seconds; scrolling is less smooth in that time |
| Logout | nothing planned, not even a ring from „In 10 Minuten“ |

---

## 17. Values over time

### What it does

Shows how a value developed: every value that appears in at least two
documents, e.g. haemoglobin or blood pressure, as a line chart and as a
list, exactly as the documents print it.

### Where

Tab „Werte“ of a module, page title „Werte im Verlauf“.

### How to use

- The page lists one row per value with its unit, the number of values and
  the latest one: „Blutdruck (mmHg)“, „2 Werte · zuletzt 135/85 mmHg am
  05.11.2026“. Below the list: „Nur was in deinen Dokumenten steht, ohne
  Bewertung.“
- A row opens the chart. Below it, under „Werte“, are the same values,
  newest first, with date, issuer, the reference range printed beside it
  („Referenz …“) and the lab's own mark if there is one.
- A tap on a point or on a row opens the [entry](#11-entry) it comes from.
- Blood pressure has two lines: „Durchgezogen: oberer Wert, gestrichelt:
  unterer Wert (z. B. 135/85)“.
- The colored band is the reference range printed in each report („Fläche:
  Referenzbereich laut dem jeweiligen Befund“). It is only drawn if every
  point has one with both limits.
- A red point has a mark of the lab („Roter Punkt: vom Labor markiert“). The
  app never marks a value by itself.
- Nothing to show: „Noch kein Verlauf“ with „Hier erscheinen Werte, die in
  mindestens zwei Dokumenten mit Datum stehen und durch den Abgleich
  bestätigt oder von dir geprüft sind. Rezepte zählen nicht mit.“

<img src="features/values-chart.png" width="260" alt="„Blutdruck (mmHg)“: chart with a solid and a dashed line from 02.09.2026 to 05.11.2026, below it „Werte“ with 135/85 mmHg and 128/82 mmHg, each with date and issuer">

### Behind the scenes

- `GET /api/v1/series?module=…`
  ([API.md 3.32](API.md#332-values-over-time)). The backend builds the
  series from the entries on every request, by fixed rules; no model call,
  and nothing extra is stored.
- **Which values count:** those of entries that are read and have a document
  date, except prescriptions (a dose is no measurement). The value must be
  found in the original, read the same by two models, or belong to an entry
  the user marked with „Geprüft“. A value two models read differently does
  not count before that.
- **What belongs together:** the same name, or a spelling from a fixed list
  („Hb“ and „Hämoglobin“), and the same unit. Units that differ only by a
  prefix are converted (g/l to g/dl) and the row says so („umgerechnet: …“).
  mg/dl and mmol/l stay two values, because converting them depends on the
  substance.
- **Blood and urine are two values:** „Kreatinin“ and „Kreatinin (Urin)“
  (since 2026-12-26).
- What is no plain number („<0,5“, „negativ“) stands in the list and is not
  drawn. With fewer than two numbers the page says „Zu wenige Zahlen für ein
  Diagramm. Die Werte stehen unten.“

### Limits

- No trend, no average, no assessment, on purpose.
- If one document has two values for the same row, neither is shown: which
  one belongs there is not clear.
- An entry from before 2026-12-26 keeps its names, so an old urine value can
  still stand among the blood values.
- One value per chart; several in one chart, a selection to print, and
  values from routines are not built.
- [Questions](#14-questions-with-sources) are answered from the texts, not
  from these charts.

### Status

**Done.**

---

## 18. Several files at once

### What it does

Uploads many photos and PDFs in one go. The app sends them one after
another, the backend reads them in the background, and the timeline shows
how far each one is.

### Where

Tab „Upload“, for „Foto aufnehmen“, „Bilder auswählen“ and „PDFs
auswählen“. A single file goes the same way.

### How to use

1. Choose as many files as you like, from both sources if needed. Each
   stands in the list with a thumbnail or icon, name and size; the X takes
   one out. Files over 10 MB are not taken, and the app names them.
2. „Hochladen (12)“. From 50 files on a card says before that how long it
   will take, and: „Zum Senden muss die App offen bleiben, das Lesen läuft
   auf dem Server weiter.“
3. A bar shows „3 von 12 gesendet“. The user can go on using the app, and
   add further files.
4. At the end: „12 Dateien gesendet. Sie werden jetzt im Hintergrund gelesen.
   Den Stand siehst du in der Zeitleiste.“ with „Zur Zeitleiste“.
5. The [timeline](#10-timeline-with-sorting) shows each file: „Wird
   verarbeitet“, then the finished entry, or „Fehlgeschlagen“ with the
   reason.

<img src="features/upload.png" width="260" alt="Page „Hochladen“: the note about Google Gemini and Claude, below it the buttons „Foto aufnehmen“, „Bilder auswählen“, „PDFs auswählen“ and „Text eingeben“">

**What can happen on the way**

- **No connection, or a disturbance on the server:** the app tries again
  after 5, 15 and 45 seconds. Then: „Keine Verbindung zum Server. Die übrigen
  Dateien warten, bis du es erneut versuchst.“ with „Erneut versuchen“.
- **Already there:** „1 schon vorhanden“, with the names and „Vorhandenen
  Eintrag öffnen“ ([duplicate detection](#6-duplicate-detection)).
- **Not possible:** „1 nicht möglich“ with the name and the reason, e.g.
  „größer als 10 MB“. The other files go on.
- **Daily limit** (only if the server has one): the rest waits.
- **The app is closed or ended:** the files that were not sent yet are kept
  on the phone, and sending goes on when the app is open again.
- **Reading failed:** the entry stays with its original and offers „Erneut
  versuchen“, in the timeline also for all of them at once („Alle erneut
  versuchen (n)“).

### Behind the scenes

- **App:** each chosen file is copied into a folder of the app
  (`upload_queue/`) with a list of what is still to send. One request per
  file, `POST /api/v1/entries` with `mode=background`. A copy is deleted when
  its file is sent; logging out deletes all copies and the list.
- **Backend:** answers `202` as soon as the original is stored. One worker
  reads the entries one after another, in the order of their upload, for all
  users ([API.md 3.1](API.md#31-upload-and-extract-a-file-or-text)). The
  steps are in [image and PDF upload](#3-image-and-pdf-upload).
- **If the model cannot be reached,** the entry waits and is tried again
  after 2, 10 and 30 minutes; only then it is `failed`.
- **If the backend is restarted while it reads,** the entry is read again
  from the start, at the latest after 7 minutes. After three interrupted
  tries it is `failed`.
- „Erneut versuchen“ is `POST /api/v1/entries/{id}/retry`
  ([API.md 3.30](API.md#330-read-a-failed-entry-again)). Since 2027-01-01 it
  also [reads a `ready` entry again](API.md#reading-a-ready-entry-again); the
  app does not offer that yet.

### Limits

- Sending needs the app: if Android or iOS ends it, sending goes on only when
  it is opened again. Reading does not need it.
- One document after another: many files of one user keep the others waiting.
- No message on the phone when reading is finished.

### Status

**Done.**

---

## 19. Reviewing entries

### What it does

Names the entries that a person should compare with the document, says why,
and leads through them one after another.

### Where

The orange „!“ („Bitte prüfen“) in the timeline and in the app bar of the
[entry](#11-entry); „Alle prüfen (n)“ at the top of the timeline.

### How to use

1. Tap „Alle prüfen (6)“. The first entry opens; the title says „1 von 6“.
2. The card under the original and red lines under single values say what to
   look at. Compare with „Originaldatei öffnen“ or a tap on the value, and
   correct with the pencil ([correction](#9-correction)).
3. „Geprüft“ marks the entry and shows the next one, „Überspringen“ leaves it
   as it is. After the last one: „4 geprüft, 2 übersprungen.“ „Zurück“ ends
   the series earlier; what was marked stays marked.

A single entry has „Geprüft“ at its bottom, too.

<img src="features/review.png" width="260" alt="Review, „1 von 6“: the entry with its card „4 von 5 Werten im Original gefunden (80 %)“, the recognized details with pencils, at the bottom „Überspringen“ and „Geprüft“">

**Why an entry waits**

| Reason | Meaning |
|---|---|
| `not_checked` | The entry was not compared with the original at all, e.g. because no text could be read in the photo. Stands alone. |
| `not_found` | A value was not found in the original. |
| `read_differently` | Two models read a value differently (photos and scans). |
| `more_values` | The second model read more values than the first. |
| `no_second_reading` | A photo or scan that no second model has read. |
| `older_check` | The entry was compared by older rules. |
| `nothing_recognized` | No values were recognized at all. |

The sentences the app shows for them are in
[section 8](#8-checking-values-with-ocr-verification).

### Behind the scenes

- `needsReview` and `reviewReasons` come from the backend, computed by fixed
  rules on every request
  ([API.md](API.md#processing-status-and-review)); only for entries that are
  read and not yet reviewed.
- „Geprüft“ is `PUT /api/v1/entries/{id}/review`
  ([API.md 3.31](API.md#331-mark-an-entry-as-reviewed)): it stores the time
  (`reviewedAt`). A reviewed entry counts for the
  [values over time](#17-values-over-time) with all its values.
- In the series an entry that is still loading or cannot be loaded (no
  connection, deleted meanwhile) can be skipped; „Geprüft“ is off there.
  „Überspringen“ works once the entry or its error is on screen, or after one
  second of loading. For half a second after an entry appeared both buttons
  ignore a tap, and so does the timeline after the last one: a second quick
  tap never marks or opens anything the user has not seen.

### Limits

- „Geprüft“ is for the whole entry, not for one value, and cannot be taken
  back.
- „Prüfen“ means: does it say the same as the document. It is no medical
  check.
- Deleting is not possible in the series, only in the entry itself.

### Status

**Done.**

---

## 20. The second reading model

### What it does

Photos and scans are where reading goes wrong most easily. A second AI
model, Claude from Anthropic, reads them independently of Gemini, and only
what both read the same counts as confirmed without the original. If Gemini
cannot be reached, Claude reads the document in its place.

### Where

Not a screen of its own. It is named in the note on the upload page, in the
[consent](#153-consent), and in the result: „Von zwei KI-Modellen gleich
gelesen“ (grey) or „Bitte prüfen: von zwei KI-Modellen nicht gleich
gelesen“ (red) under a value.

### How to use

Nothing to do. Who has not agreed to the consent text of 2026-12-12 or later
goes on with Gemini alone.

### Behind the scenes

- **As a check:** for photos at the same time as Gemini, for a PDF with a
  page without a text layer after the OCR. It gets the file and returns the
  recognized details without the full text. PDFs with a text layer do not
  need it: there the comparison is exact.
- **As a stand-in:** if Gemini stays unavailable, Claude reads the whole
  document, also a PDF with a text layer. A photo or scan then has only one
  reading and waits for a review (`no_second_reading`).
- **The comparison** is done by fixed rules, not by a model: values are the
  same only if number, sign, comparison sign and unit agree. A space after
  „<“ makes no difference.
- **Setting:** `SECOND_MODEL` (default `claude-sonnet-5-5`), on only with
  `ANTHROPIC_API_KEY`; `SECOND_MODEL_CONSENT` names the first consent version
  that covers it ([SERVER.md](SERVER.md)).
- It has up to 120 seconds and is asked once. If it does not answer, the
  entry is stored all the same and waits for a review.
- Measured on synthetic lab reports ([docs/ocr](ocr/README.md)).

### Limits

- Not for text imports, voice notes and questions.
- No HEIC, and no images over about 7.5 MB: Anthropic does not take them.
- Two models can make the same mistake. The original stays what counts.

### Status

**Done**; it works only on a server with a key for Anthropic.

---

## Privacy

Lifelog is meant for health documents, so privacy rules apply to every
function. Development, tests, measurements and demos use **only synthetic
documents**. Who uses the test server with documents of their own agrees to
the [consent notice](#153-consent) first.

This section says what the app and the backend do. It is no legal
assessment.

### Who gets what

| Recipient | What | When |
|---|---|---|
| **Google Gemini** (reading) | The uploaded file, or the text of a text import or a corrected voice note | Every upload |
| **Google Gemini** (embeddings) | The full text of the document in sections of at most 500 characters; the question | After every reading; every question |
| **Google Gemini** (answers) | The question and the matching sections (at most 5) | A question for which the search found something |
| **Google Gemini** (speech) | The voice recording itself | Every voice note, if the server uses `SPEECH_ENGINE=gemini`, as the test server does |
| **Anthropic** (Claude) | The uploaded file | As a [second reading](#20-the-second-reading-model) of photos and of PDFs with scanned pages, and instead of Gemini when that is unavailable. Only for users who agreed to the consent text of 2026-12-12 or later, and only if the server has a key for Anthropic. Never texts, questions or voice recordings |
| **MongoDB Atlas** (Frankfurt) | Everything that is stored: recognized text and values, sections with their vectors, routines and their logs, accounts, sessions. The original files too, if the server does not keep them itself | Always |
| **The server** (netcup, Germany) | Everything passes through it. It keeps the original files, encrypted, if `FILES_DIR` is set, and the nightly backup | Always |

That is the test server ([SERVER.md](SERVER.md)). It uses the paid versions
of Gemini and Claude. According to the consent notice, Google and Anthropic
do not use the contents there to improve their products, but store them for a
limited time.

**Local development** is something else: the backend runs on the
developer's computer and speech recognition can run there with Whisper, so no
recording leaves it. With a key of Gemini's free tier Google may use the
inputs to improve its products. Therefore only synthetic documents are used
there.

The upload page always says what goes where: „Dokumente und Sprachnotizen
werden zur Auswertung an Google Gemini gesendet, Fotos und Scans zur
Kontrolle auch an Claude von Anthropic (jeweils bezahlte Version). Mehr dazu
in der Einwilligung unter Einstellungen.“

### What stays local

- **OCR / verification:** Poppler and Tesseract run on the backend machine;
  no model call.
- **Speech recognition with Whisper** (`SPEECH_ENGINE=whisper`): whisper.cpp
  runs on the backend machine, reachable only on `127.0.0.1`.
- **Voice recordings** are **never stored**, with either engine: they exist
  in memory and, for a few seconds, in one temporary file (mode 0600) that is
  deleted right after. The app is asked to delete its local recording too.
- The app never calls a model directly; every call goes through the backend.
- **On the phone:** the login token and its expiry are kept only in the
  secure storage (flutter_secure_storage: Android Keystore, iOS Keychain for
  this device only), never the password. The app allows no backup and no
  transfer to a new device. Logging out (or a session that ends) deletes the
  token, the app's temporary files (recordings, copies of photos and PDFs),
  the [upload queue](#18-several-files-at-once) with its copies,
  the image cache and every reminder ([login and account](#15-login-and-account)).
- **Reminders** of [routines](#16-routines) are planned only on the phone;
  the server sends no push messages. On Android the title is the routine's
  name, and the package keeps the planned reminders (title, text, and a
  payload with IDs and the time, no name) in the app's private storage, so
  that it can plan them again after a restart. On the lock screen Android
  hides the content only if the phone is set to hide sensitive content
  (`visibility: private`). On iOS a reminder never contains the name. The
  consent notice (version 2026-11-26) says that a reminder can show a
  routine's name on the phone.

### What is stored, and deleting

MongoDB: the entry (`entries`), its chunks with embeddings (`chunks`) and the
words of the original with positions (`ocr`). The original file: on the disk
of the server, encrypted with AES-256-GCM, if the backend is set up with
`FILES_DIR` and `FILES_KEY`, otherwise in MongoDB (GridFS bucket
`originals`). [Deleting](#13-delete) removes all four. Corrections
keep the originally recognized value inside the entry; it is deleted with
it. Every one of them belongs to the user who uploaded it; other users never
see it (API.md, section 1 "Per-user data").

[Routines](#16-routines) (`routines`) and their logs (`routineLogs`) are
health data too and stored per user in the same way. They stay in Atlas
and go to no model in stage 1. Deleting a routine deletes its logs.
Deleting an account (`cmd/users delete`) deletes routines and logs as well
and checks that nothing of the account is left.

**Backup:** the test server backs up the database every night, encrypted
with a public key whose private key is not on the server. After a backup
that succeeded it deletes those older than 14 days
([SERVER.md](SERVER.md), "Backup and restore"), so what a user deletes
leaves the backups after about two weeks.

### Logs

The backend logs method, path, status, duration, sizes, counts and error
kinds, **never values or text**: no fact values, no full text, no
questions or answers, no transcripts. A field the model did not read is
logged by its name only (`facts[2].value`). whisper-server logs only the
fixed file name `audio.wav` and the length, never the text (checked). For
routines only IDs, counts and the names of changed fields, never a
routine's name, amount, unit or the time of a log (checked by a test, and
in the backend log of the phone test on 2026-11-27). The app's reminder
buttons in the background log nothing.

### Secrets

API keys and database access are only in `.env` (git-ignored, never
committed); `.env.example` lists the variables without values. The keys
are masked as `***` in error messages (`config.Mask`). The repository is
public.

### Network

- Every request except `/status` and the login needs a token (since
  2026-11-18, PRs #25, #26 and the app login).
- The backend listens on `127.0.0.1:8080` by default. Locally the phone
  reaches it over plain HTTP through `adb reverse`. It can also listen on
  all interfaces (`ADDRESS=0.0.0.0`), only for testing, because the backend
  itself has no TLS. On the test server HTTPS comes from Caddy in front of
  the backend ([SERVER.md](SERVER.md)).
- The original file is sent with `Cache-Control: private, no-store` and
  `nosniff`.

### No medical assessments

Read and answer prompts forbid medical assessments, interpretations and
recommendations; the app only shows what is in the documents.

### Limits and open points

- **Photo metadata:** photos keep their EXIF data, possibly including the
  GPS position; it goes to Gemini, to Claude for the second reading, and is
  stored. Proposed: the backend removes it before storing (API.md, section
  4).
- **Original files on the disk of the test server:** the backend can do it,
  and the consent notice says so. Whether it is switched on there is not
  noted in [SERVER.md](SERVER.md), which still calls it planned: **open**.
- iOS voice memos contain Apple's own transcript and a UUID inside the file
  ([docs/speech](speech/README.md)); the backend ignores them and stores
  nothing, but the file on the phone keeps them.
- What is in MongoDB is protected by what Atlas provides; the backend does
  not encrypt it in addition.
- The backups are on the same server; a second place is open.

### Status

Rules above, login, per-user data, HTTPS on the test server and the nightly
backup: **Done.** Removing photo metadata: **Open.**

---

## Reliability

What happens when something fails, and how Lifelog avoids half or wrong
states.

### No half entries

- **Upload in the background** (photos, PDFs): the original first, then an
  entry with the status `processing`; only then the backend answers. The
  worker stores chunks and words and sets the entry to `ready` last. If
  reading fails, the entry is `failed` with a reason and keeps its original;
  „Erneut versuchen“ reads it again. An interrupted attempt is cleaned up
  before the next one, so nothing is stored twice.
- **Text import** (and a file sent without `mode=background`): file → chunks
  → words → entry; the entry comes last. If a step fails, the parts already
  stored are removed (with their own 10 s time limit). If the database gives
  no clear answer whether it stored the entry, the backend asks for it first;
  without an answer it removes nothing. If the app loses the connection,
  either a complete entry exists or nothing.
- Once storing has begun, it runs to its end even if the app disconnects, for
  at most 30 s.
- **Delete:** entry last; a repeated delete cleans up the rest; deleting
  continues if the app disconnects.
- **Duplicates:** the unique index on the hash also holds for two uploads at
  the same moment.

### Model failures

- Gemini on 429/503: repeated with growing waits as long as its time allows
  (at most 10 attempts), then the same with the optional fallback model,
  which has a reserved share of the time limit (reading 110 s, for a text
  import 50 s; answering 45 s).
- If all of that fails for a file, the
  [second reading model](#20-the-second-reading-model) reads it, if it may.
  Otherwise the entry waits and is tried again after 2, 10 and 30 minutes;
  then it is `failed`. A text import or a question gets
  `503 MODEL_UNAVAILABLE`, and the app offers „Erneut versuchen“ with the
  same text or question.
- An answer of the vision LLM that does not match the schema
  (`EXTRACTION_FAILED`): the entry is `failed`; for a text import the answer
  is `502` and nothing is stored.
- Questions: two layers (score threshold, then valid references) make sure
  an answer without sources never reaches the user.

### Verification never blocks

OCR runs in parallel with its own limit (30 s, in the background 2 minutes).
If it fails or a program is missing, the entry is stored `unchecked` with a
reason; reading goes on.

### Speech recognition

- The backend starts even if `ffmpeg` or whisper-server is missing; then
  `/status` says `speech: "unavailable"` and transcriptions answer 503.
- The start scripts warm whisper-server up after the start and start it
  again after a crash (2 s, doubling up to 60 s). A crash during a
  transcription gives that request 503; afterwards the status returns to
  `ok` by itself (tested with `kill -9`, 2026-11-12).
- Known bug of whisper.cpp 1.9.5: a fresh server crashed on a silent first
  recording ([#4156](https://github.com/ggml-org/whisper.cpp/issues/4156),
  fixed upstream after 1.9.5). The backend avoids it with
  `no_language_probabilities=true`.

### Health check

`GET /api/v1/status` checks the database (HTTP 503 if unreachable) and
reports `speech` separately, without any model call.

### Time limits

| Where | Limit |
|---|---|
| Server: reading a request / writing a response | 60 s / 150 s |
| Server: receiving the form of an upload, a text import or a transcription | 5 min |
| Reading with Gemini (incl. fallback reserve), in the background / while the app waits (text import) | 110 s / 50 s |
| Reading by the second model | 120 s |
| Reading in the background, one entry in all | 5 min |
| Answering a question | 45 s |
| OCR of the original, while the app waits / in the background | 30 s / 2 min |
| Transcription | 120 s |
| Delete | 30 s |
| App: list, entry, correction / question, file | 20 s / 60 s |
| App: text import, sending and answer together | 90 s |
| App: sending an upload or a recording | 90 s without progress |
| App: answer to an upload / a transcription, after sending | 150 s / 190 s |
| App: upload / transcription in all | 5 min for sending plus the time for the answer |

The API asks the app to wait at least 90 s for an upload and 130 s for a
transcription. The app adds 60 s, because the phone takes the last part of
a file before it has sent it.

### In the app

- Temporary errors (no connection, 500, 502, 503, unexpected response) keep
  the chosen file or text and offer „Erneut versuchen“; a typed text is
  never lost after an error.
- Files that wait for sending survive an end of the app
  ([several files at once](#18-several-files-at-once)).
- All five tabs keep their state; a photo taken while Android ended the app
  is recovered.
- Routines: if reloading fails, the last list stays with the error and
  „Erneut versuchen“ above it. Reminders are only replaced after the
  occurrences have loaded, so without a network the planned ones stay. A
  reminder button that fails in the background leaves the reminder, and a
  tap on it opens the app at the occurrence. A log sent twice (button and
  app, two devices) is answered with `409` and counts as done.
- When the sort changes quickly, only the last response is shown.
- A response that does not match the contract becomes a clear error
  (`UNEXPECTED_RESPONSE`) instead of a crash.

### Limits

- A text import, a recording and a question block one request until the
  answer is there.
- One backend instance and one worker: documents are read one after another.
  whisper-server runs on the same machine.
- Gemini can be overloaded or limited; the retries help but cannot guarantee
  an answer.
- The nightly backup of the test server ([SERVER.md](SERVER.md), "Backup and
  restore") is on the same server: it does not help if the server is lost.
- The Windows start script for whisper-server is not tested.

### Status

**Done** as described. A second place for the backups: **Open.**

---

## Measurements

| Topic | Command | Reports |
|---|---|---|
| OCR (verification) | `go run ./cmd/ocrcheck` | [docs/ocr/README.md](ocr/README.md) and the dated reports there |
| Kinds of entries (free exam, no model) | `go run ./cmd/kindcheck` | [docs/ocr/README.md](ocr/README.md#2026-12-30-the-free-exam-of-the-kinds) |
| Reading models (Gemini, Claude) | `go run ./cmd/readcheck` | [docs/ocr/README.md](ocr/README.md), "Reading models"; the latest is [2026-12-26-blood-urine.md](ocr/2026-12-26-blood-urine.md) |
| Speech recognition | `go run ./cmd/speechcheck` | [docs/speech/README.md](speech/README.md) and the dated reports there |
| Search threshold | `go run ./cmd/calibrate` | [docs/calibration/](calibration/) |

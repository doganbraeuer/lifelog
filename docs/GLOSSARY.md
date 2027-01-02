# Glossary: German → English

Status: 2026-12-26. Prof. Pree requires all code in English. This table maps
every German name used so far to its English replacement, so that the
backend (Dogan) and the app (Dylan) use the same names. docs/API.md is the
contract; this glossary only lists names.

Names marked "proposed" (routine suggestions, stage 2, 2026-11-23; kinds of
entries and their fields, 2026-12-26) are proposals that are not built yet;
the routine names of stage 1 are binding since 2026-11-23. See
[Routines](#routines-2026-11-23) and
[Kinds and their fields](#kinds-and-their-fields-proposed-2026-12-26).

Everything else is built: also the uploads in the background and the review
by the user (since 2026-12-03, see
[Background uploads](#background-uploads-2026-12-03)) and the multilingual
app (`details.reason` since 2026-12-04, `Accept-Language` since 2026-12-09;
the wording of user-visible terms is in [UI terms](#ui-terms-2026-12-04)).

## Conventions

- JSON keys, BSON fields, query parameters: camelCase (`documentDate`).
- Code values (modules, types, sort values): lowercase, snake_case if more
  than one word (`lab_report`).
- Error codes: UPPER_SNAKE_CASE (`ENTRY_NOT_FOUND`).
- User-visible texts (since 2026-12-04): the app is multilingual. Its
  texts live in `app/lib/l10n/app_<language>.arb`; English (`app_en.arb`)
  is the template, German is the language of the current users; the
  wording of each term is in [UI terms](#ui-terms-2026-12-04). Never
  translated: document content and user input (full texts, values, units,
  names, quotes, routine names, notes), and sample data, test documents
  and calibration questions. The API field `message` stays German for now
  (older APKs show it directly); the app shows its own text per `code`.
  Model answers and the fixed sentence follow `Accept-Language` (German
  without the header).

## Domain terms

| German | English | Go / Dart type |
|---|---|---|
| Eintrag / Einträge | entry / entries | `Entry` |
| Eintrag (Kurzform, Zeitleiste) | entry summary | `EntrySummary` |
| Modul | module | `Module` |
| Typ (Dokumenttyp) | type (document type) | `Type` |
| Dokumentdatum | document date | `DocumentDate` |
| Herkunft des Dokumentdatums: aus dem Dokument / Tag des Imports (since 2026-11-23) | document date source: `document` / `import` | `DocumentDateSource`; Go `core.DateSourceDocument`, `core.DateSourceImport`; Dart `DocumentDateSource.document`, `.importDay` (`import` is no valid name in Dart), `EntrySummary.hasImportDate`, time of the import `formatLocalTime`; app text „(Importdatum)“ |
| Importtag einsetzen (Textimport ohne Datum) | import date | `core.ImportDate`; day in Europe/Vienna: `core.LocalDay`, `core.LocalTime` |
| relatives Datumswort („heute“, „gestern“, „vorgestern“, Wochentag) | relative date word | `core.RelativeDateWords` (verification of text imports); the English ones (“today”, “yesterday”, “the day before yesterday”, weekday; since 2026-12-22): `englishRelativeWords` |
| Importdatum | imported at | `ImportedAt` |
| Quelle (ausstellende Stelle) | issuer | `Issuer` |
| Volltext | full text | `FullText` |
| Info / Infos | fact / facts | `Fact` |
| Name, Wert, Einheit | name, value, unit | |
| Datei, Originaldatei | file, original file | `File` |
| Dateiname, MIME-Typ, Größe | file name, MIME type, size | |
| erlaubte Dateitypen beim Upload | `image/jpeg`, `image/png`, `image/heic`, `image/webp` (since 2026-11-11), `application/pdf` | `MimeJPEG`, `MimePNG`, `MimeHEIC`, `MimeWebP`, `MimePDF` |
| Korrektur / Korrekturen | correction / corrections | `Correction` |
| Feld, erkannt, korrigiert, Zeitpunkt | field, recognized, corrected, corrected at | |
| Erkennung (Ergebnis des Lesens) | extraction | `Extraction` |
| erkannte Info | extracted fact | `ExtractedFact` |
| Abschnitt / Abschnitte | chunk / chunks | `Chunk` |
| Frage | question | |
| Antwort | answer | `Answer` |
| Fundstelle (zitierte Quelle) | source | `Source` |
| Auszug | excerpt | |
| Treffer (Vektorsuche) | hit | `Hit` |
| fester Satz | not-found answer | `core.NotFoundText(lang)`, `core.NoHit(lang)` |
| Schwelle | threshold | `MinScore` (unchanged) |
| Zeitleiste | timeline | |
| Hochladen / Text-Import | upload / text import | |
| Korrigieren / Löschen | correct / delete | |
| Duplikat | duplicate | |
| Sortierung / Richtung | sort / order | `Sort` / `SortOrder` |
| absteigend / aufsteigend | descending (`desc`) / ascending (`asc`) | |

## REST API

Base path stays `/api/v1`.

### Endpoints

| German | English |
|---|---|
| `POST /eintraege` | `POST /entries` |
| `GET /eintraege` | `GET /entries` |
| `GET /eintraege/{id}` | `GET /entries/{id}` |
| `GET /eintraege/{id}/datei` | `GET /entries/{id}/file` |
| `PATCH /eintraege/{id}` | `PATCH /entries/{id}` |
| `DELETE /eintraege/{id}` | `DELETE /entries/{id}` |
| `POST /fragen` | `POST /questions` |
| `GET /status` | `GET /status` (unchanged) |
| – | `POST /transcriptions` (since 2026-11-12, see "Speech") |
| – | `POST /auth/login`, `POST /auth/logout` (since 2026-11-18, see "Accounts and login") |
| – | `GET /me`, `PATCH /me`, `POST /me/password` (since 2026-11-18) |
| – | `PUT /me/consent` (since 2026-11-18) |
| – | `GET /routines`, `POST /routines`, `GET /routines/{id}`, `PATCH /routines/{id}`, `DELETE /routines/{id}` (since 2026-11-23, see "Routines") |
| – | `POST /routines/{id}/pause`, `POST /routines/{id}/resume` (since 2026-11-23) |
| – | `GET /routines/occurrences` (since 2026-11-23) |
| – | `GET /routines/{id}/logs`, `POST /routines/{id}/logs`, `DELETE /routines/{id}/logs/{logId}` (since 2026-11-23) |
| – | `POST /entries/{id}/routine-suggestions/{suggestionId}/confirm`, `DELETE /entries/{id}/routine-suggestions/{suggestionId}` (proposed, stage 2) |
| – | `POST /entries/{id}/retry`, `PUT /entries/{id}/review` (since 2026-12-03) |
| – | `GET /series` (since 2026-12-10, see "Values over time") |
| – | `GET /kinds` (since 2027-01-01, see "Kinds and their fields") |

### Upload (multipart form fields)

| German | English |
|---|---|
| `datei` | `file` |
| `text` | `text` (unchanged) |
| `modul` | `module` |
| – | `mode`: `wait`, `background` (since 2026-12-03) |

The stored file name for a text import stays `text.txt`.

### List query parameters

| German | English |
|---|---|
| `modul` | `module` |
| `sortierung=dokumentdatum` / `importdatum` | `sort=documentDate` / `importedAt` |
| `richtung=absteigend` / `aufsteigend` | `order=desc` / `asc` |
| – | `status=ready` / `all` (since 2026-12-03) |
| – | `type=<kind>,<kind>` (since 2027-01-01) |

### Entry JSON

| German | English |
|---|---|
| `id` | `id` |
| `modul` | `module` |
| `typ` | `type` |
| `dokumentdatum` | `documentDate` |
| `importdatum` | `importedAt` |
| `quelle` | `issuer` |
| `volltext` | `fullText` |
| `infos` | `facts` |
| `infos[].id` (`i1`, `i2`, …) | `facts[].id` (`f1`, `f2`, …) |
| `infos[].name` / `wert` / `einheit` | `facts[].name` / `value` / `unit` |
| `datei` | `file` |
| `datei.id` / `dateiname` / `mimeTyp` / `groesse` / `sha256` | `file.id` / `fileName` / `mimeType` / `size` / `sha256` |
| `korrekturen` | `corrections` |
| `korrekturen[].feld` / `erkannt` / `korrigiert` / `zeitpunkt` | `corrections[].field` / `recognized` / `corrected` / `correctedAt` |
| – | `documentDateSource`: `document`, `import` (since 2026-11-23; full entry and short form; BSON field of the same name, missing in older entries = `document`) |
| – | `routineSuggestions` (proposed, stage 2, 2026-11-23, see "Routines") |
| – | `status`: `processing`, `ready`, `failed`; `error` (`code`, `message`); `needsReview`; `reviewedAt` (since 2026-12-03; full entry and short form) |
| – | `fileName` in the short form (since 2026-12-03; same value as `file.fileName`) |
| – | `facts[].field`, `row`, `date`, `context` (since 2027-01-01, see "Kinds and their fields") |

List response: `eintraege` → `entries`, `anzahl` → `count`.

### Correction field paths (`corrections[].field`, `details.field`)

| German | English |
|---|---|
| `typ` | `type` |
| `dokumentdatum` | `documentDate` |
| `quelle` | `issuer` |
| `infos.<id>.wert` | `facts.<id>.value` |
| `infos.<id>.einheit` | `facts.<id>.unit` |
| `infos.<id>.name` | `facts.<id>.name` |
| – | `facts.<id>.context`, `facts.<id>.date`, `facts.<id>.remove`; of a value being added `facts.field`, `facts.name`, `facts.value`, `facts.row`, `facts.date`, `facts.context` (since 2027-01-01) |
| `volltext` | `fullText` |

The PATCH body uses the same keys as the entry JSON (`type`,
`documentDate`, `issuer`, `facts[].id/value/unit`).

### Question and answer JSON

| German | English |
|---|---|
| `frage` | `question` |
| `modul` | `module` |
| `antwort` | `answer` |
| `gefunden` | `found` |
| `quellen` | `sources` |
| `quellen[].nr` | `sources[].number` |
| `quellen[].eintragId` | `sources[].entryId` |
| `quellen[].modul` / `typ` / `quelle` / `dokumentdatum` | `sources[].module` / `type` / `issuer` / `documentDate` |
| `quellen[].auszug` | `sources[].excerpt` |

### Language of a request (2026-12-09)

docs/API.md, section 1 "Language of a request".

| German | English |
|---|---|
| Sprache der Anfrage (Sprache der App) | request language; header `Accept-Language` (base language, e.g. `de`, `en`; without the header `de`, unknown `en`, `de-AT` → `de`) |
| Antwortsprache, fester Satz in der Sprache der Anfrage | answer language; `answer` of `POST /questions`, `core.NotFoundText` per language |
| Sprachhinweis der Transkription | language hint; Whisper parameter `language`, a hint in the Gemini prompt; response field `language` of `POST /transcriptions` (the hint used) |

### Error format

| German | English |
|---|---|
| `fehler` | `error` |
| `fehler.code` | `error.code` |
| `fehler.nachricht` | `error.message` (German fallback text; since 2026-12-04 the app shows its own text per `code`) |
| `fehler.details` | `error.details` |
| `details.feld` | `details.field` |
| `details.wert` | `details.value` |
| `details.parameter` | `details.parameter` |
| `details.infoId` | `details.factId` |
| `details.eintragId` | `details.entryId` |
| `details.maxZeichen` | `details.maxChars` |
| – | `details.maxSeconds` (since 2026-11-12, for `AUDIO_TOO_LONG`) |
| – | `details.retryAfterSeconds` (since 2026-11-18, for `TOO_MANY_ATTEMPTS`; same value as the header `Retry-After`) |
| – | `details.limit` (since 2026-11-18, for `LIMIT_REACHED`: `uploads`, `questions`, `transcriptions`; since 2026-11-23 also for `ROUTINE_LIMIT_REACHED`: `routines`, `pauses`, `logs`) |
| – | `details.max` (since 2026-11-23, for `ROUTINE_LIMIT_REACHED`: the maximum; since 2026-12-04 also the inclusive upper limit of a field error with `details.reason`) |
| – | `details.min` (since 2026-12-04: the inclusive lower limit of a field error with `details.reason`; none for an exclusive limit such as `amount` > 0) |
| – | `details.reason` (since 2026-12-04; only together with `details.field`, for `INVALID_REQUEST` and `WEAK_PASSWORD`): `required`, `wrong_type`, `too_short`, `too_long`, `too_many`, `out_of_range`, `invalid_format`, `unknown_value`, `unknown_field`, `not_allowed`, `duplicate`, `before_start`, `requires_amount`, `control_characters`, `no_change`, `in_future`. Not the `verification.reason` of an entry, and not `details.cause` of the app's own codes |
| – | `details.cause` (app only, since i18n PR 2, 2026-12-04; never sent by the backend): which case of an app-only code, so that the app picks its text: `NETWORK_ERROR` `timeout`/`offline`, `PICK_FAILED` `access_denied`/`failed`, `RECORDING_FAILED` `microphone_denied`/`start`/`save`; for `UNEXPECTED_RESPONSE` the free debug text of an incomplete answer. Dart: `ErrorCause`, `ApiException.cause` (`api/api_exception.dart`) |
| – | `details.fileNames` (app only, since i18n PR 6, 2026-12-09; never sent by the backend): for `FILE_TOO_LARGE` from the selection list of the upload page, the names of the chosen files over 10 MB, so that the app names them in its language (ARB key `errorFilesTooLarge`; the German `message` lists them as before) |
| – | `details.routineId` (since 2026-11-23, for `ROUTINE_NAME_TAKEN`) |
| – | `details.logId` (since 2026-11-23, for `ROUTINE_LOG_EXISTS`) |
| – | `details.suggestionId` (proposed, stage 2, for `ROUTINE_SUGGESTION_NOT_FOUND`) |
| – | `details.status` (since 2026-12-03; for `ENTRY_NOT_READY`, `ENTRY_NOT_FAILED` and `DUPLICATE`: the status of the entry) |
| – | `details.count` (proposed, 2026-12-26, for `ENTRY_HAS_CORRECTIONS`: the number of items in `corrections`) |

### Error codes

| HTTP | German | English |
|---|---|---|
| 400 | `UNGUELTIGE_ANFRAGE` | `INVALID_REQUEST` |
| 400 | `UNGUELTIGER_PARAMETER` | `INVALID_PARAMETER` |
| 400 | `UNGUELTIGE_ID` | `INVALID_ID` |
| 400 | `DATEI_FEHLT` | `FILE_MISSING` |
| 400 | `FELD_NICHT_KORRIGIERBAR` | `FIELD_NOT_CORRECTABLE` |
| 400 | `FRAGE_FEHLT` | `QUESTION_MISSING` |
| 400 | `FRAGE_ZU_LANG` | `QUESTION_TOO_LONG` |
| 404 | `EINTRAG_NICHT_GEFUNDEN` | `ENTRY_NOT_FOUND` |
| 404 | `INFO_NICHT_GEFUNDEN` | `FACT_NOT_FOUND` |
| 409 | `DUPLIKAT` | `DUPLICATE` |
| 413 | `DATEI_ZU_GROSS` | `FILE_TOO_LARGE` |
| 415 | `DATEITYP_NICHT_UNTERSTUETZT` | `UNSUPPORTED_FILE_TYPE` |
| 422 | `NICHT_LESBAR` | `UNREADABLE` |
| 500 | `INTERNER_FEHLER` | `INTERNAL_ERROR` |
| 502 | `AUSLESEN_FEHLGESCHLAGEN` | `EXTRACTION_FAILED` |
| 503 | `MODELL_NICHT_ERREICHBAR` | `MODEL_UNAVAILABLE` |
| 413 | – | `AUDIO_TOO_LONG` (since 2026-11-12) |
| 422 | – | `NO_SPEECH` (since 2026-11-12) |
| 400 | – | `WRONG_PASSWORD` (since 2026-11-18) |
| 400 | – | `WEAK_PASSWORD` (since 2026-11-18) |
| 401 | – | `INVALID_CREDENTIALS` (since 2026-11-18) |
| 401 | – | `UNAUTHORIZED` (since 2026-11-18) |
| 403 | – | `PASSWORD_CHANGE_REQUIRED` (since 2026-11-18) |
| 429 | – | `TOO_MANY_ATTEMPTS` (since 2026-11-18) |
| 429 | – | `LIMIT_REACHED` (since 2026-11-18) |
| 404 | – | `ROUTINE_NOT_FOUND` (since 2026-11-23) |
| 404 | – | `ROUTINE_LOG_NOT_FOUND` (since 2026-11-23) |
| 404 | – | `ROUTINE_SUGGESTION_NOT_FOUND` (proposed, stage 2) |
| 404 | – | `NOT_FOUND` (since 2026-12-22; no endpoint has this path) |
| 405 | – | `METHOD_NOT_ALLOWED` (since 2026-12-22) |
| 409 | – | `ROUTINE_LOG_EXISTS` (since 2026-11-23) |
| 409 | – | `ROUTINE_NAME_TAKEN` (since 2026-11-23) |
| 409 | – | `ROUTINE_LIMIT_REACHED` (since 2026-11-23) |
| 409 | – | `ENTRY_NOT_READY` (since 2026-12-03) |
| 409 | – | `ENTRY_NOT_FAILED` (since 2026-12-03) |
| 409 | – | `ENTRY_HAS_CORRECTIONS` (since 2027-01-01; `details.count`) |
| 409 | – | `ENTRY_HAS_CORRECTIONS` (proposed, 2026-12-26) |
| 503 | – | `UPLOAD_TIMEOUT` (since 2026-12-17) |

### App-only error codes

The backend never sends these; the app sets them itself in an
`ApiException` and shows its own text from the ARB files.

| German (until 2026-11-09) | English | When | Where in app/lib |
|---|---|---|---|
| `NETZWERK_FEHLER` | `NETWORK_ERROR` | No connection or timeout | `api/api_exception.dart` (`ErrorCode.networkError`) |
| `UNBEKANNTE_ANTWORT` | `UNEXPECTED_RESPONSE` | The response does not match the contract | `api/api_exception.dart` (`ErrorCode.unexpectedResponse`) |
| – | `PICK_FAILED` | Choosing a photo or file failed (camera, photo library or file picker), e.g. access denied | `api/api_exception.dart` (`ErrorCode.pickFailed`), `screens/upload_screen.dart` |
| – | `RECORDING_FAILED` | Recording a spoken note failed: microphone access denied, or the recording could not be started or saved | `api/api_exception.dart` (`ErrorCode.recordingFailed`), `screens/upload_screen.dart`, `screens/voice_note_view.dart` |

### Status

| German | English |
|---|---|
| `"status": "ok"` / `"fehler"` | `"status": "ok"` / `"error"` |
| `"datenbank": "ok"` / `"nicht erreichbar"` | `"database": "ok"` / `"unreachable"` |
| – | `"speech": "ok"` / `"unavailable"` / `"off"` (since 2026-11-12) |
| – | Dart: `ServerStatus` (response of `GET /status`), `SpeechStatus` (`ok`, `unavailable`, `off`); `app/lib/model/server_status.dart` |

## Module and type codes

Display names come from the app's ARB files; German and English are in
[UI terms](#ui-terms-2026-12-04).

| Module (German code) | English code | Display name (German) |
|---|---|---|
| `gesundheit` | `health` | Gesundheit |
| `ernaehrung` | `nutrition` | Ernährung |
| `rezepte` | `recipes` | Rezepte |
| `sport` | `sport` | Sport |

| Type in `health` (German code) | English code | Display name (German) |
|---|---|---|
| `arztbrief` | `doctor_letter` | Arztbrief |
| `laborbefund` | `lab_report` | Laborbefund |
| `rezept` | `prescription` | Rezept |
| `sonstiges` | `other` | Sonstiges |

### Kinds and their fields (proposed, 2026-12-26)

docs/API.md, section 2 "Kinds, rows and own dates" and 3.33. Built
since 2027-01-01: `GET /kinds`, the filter, the keys of a fact, the charts, adding and
removing a value, and since 2027-01-02 the check; the rest is proposed. The app gets these names from `GET /kinds`, not from its ARB files
(only the four types from before have a name there too, for a backend without
`/kinds`).
The answer has only the kinds that are switched on.

| German | English | Code | Note |
|---|---|---|---|
| Art (eines Eintrags) | kind | value of `type` | exactly one per entry; the four types above are four of the ten |
| Arztbesuch | Doctor's visit | `doctor_visit` | the person tells about it; the letter is `doctor_letter` |
| Infusion | Infusion | `infusion` | |
| Impfung | Vaccination | `vaccination` | |
| Messwerte | Measurements | `measurement` | measured by the person, not by a laboratory |
| Befinden | Wellbeing | `wellbeing` | |
| Untersuchung | Examination | `examination` | e.g. MRI, X-ray |
| Feld (einer Art) | field | `facts[].field`, `kinds[].fields` | what to look for in a kind |
| Zeile | row | `facts[].row` | values that belong together, e.g. one infusion of a card |
| eigenes Datum (eines Werts) | date | `facts[].date` | not `documentDate` |
| Bezug (Blut, Urin, anderes Material) | context (Blood, Urine, other material) | `facts[].context`: `blood`, `urine`, `other`; the list with names: `contexts` | what a laboratory value refers to; the list belongs to the module; stored since 2026-12-26, see [MongoDB](#mongodb) |
| Symbol (einer Art) | icon | `kinds[].icon` | a short key, the app maps it to a picture; unknown: the neutral one |
| Typ (eines Felds) | field type | `kinds[].fields[].type`: `text`, `number`, `date` | for the keyboard; not the `type` of an entry |
| eingeschaltet | switched on | – | the server offers the kind to the model and the app |
| Wert ergänzen | add a value | item of `facts` without `id` | `corrections[].recognized` is `null` |
| ergänzten Wert entfernen | remove an added value | `"remove": true` in an item of `facts` | a recognized value cannot be removed |
| erneut lesen (ein gelesener Eintrag) | read again | `POST /entries/{id}/retry` for a `ready` entry; `discardCorrections` | discards corrections only after the user agreed; built since 2027-01-01 |

| Kind | Code | Icon |
|---|---|---|
| Arztbrief | `doctor_letter` | `letter` |
| Laborbefund | `lab_report` | `lab` |
| Rezept | `prescription` | `pill` |
| Arztbesuch | `doctor_visit` | `visit` |
| Infusion | `infusion` | `drip` |
| Impfung | `vaccination` | `syringe` |
| Messwerte | `measurement` | `gauge` |
| Befinden | `wellbeing` | `mood` |
| Untersuchung | `examination` | `scan` |
| Sonstiges | `other` | `file` |

| Field, German | Field, English | Code |
|---|---|---|
| Grund | Reason | `reason` |
| Ergebnis | Result | `result` |
| Behandlung | Treatment | `treatment` |
| Nächster Termin | Next appointment | `next` |
| Medikament | Medicine | `medicine` |
| Stärke | Strength | `strength` |
| Einnahme | Intake | `intake` |
| Packung | Pack | `pack` |
| Präparat | Preparation | `preparation` |
| Menge | Amount | `amount` |
| Ort | Place | `place` |
| Beschwerden | Symptoms | `symptoms` |
| Impfung gegen | Vaccination against | `against` |
| Impfstoff | Vaccine | `vaccine` |
| Charge | Batch | `batch` |
| Blutdruck | Blood pressure | `blood_pressure` |
| Puls | Pulse | `pulse` |
| Gewicht | Weight | `weight` |
| Schlaf | Sleep | `sleep` |
| Stimmung | Mood | `mood` |
| Art (der Untersuchung) | Kind of examination | `what` |
| Körperteil | Body part | `part` |

## App checklist (Dylan)

Every place where the app talks to the backend:

| What | Where in app/lib (today) | Change |
|---|---|---|
| Paths `/eintraege`, `/eintraege/{id}/datei`, `/fragen` | `api/http_api_client.dart`, `api/api_client.dart` (doc comments), `api/mock_api_client.dart` | `/entries`, `/entries/{id}/file`, `/questions` |
| Multipart fields `datei`, `text`, `modul` | `api/http_api_client.dart` | `file`, `text`, `module` |
| Query `modul`, `sortierung`, `richtung` | `api/http_api_client.dart` | `module`, `sort`, `order` |
| Enum values sent as query (`Sortierung.name`, `Richtung.name`) | `api/api_client.dart` | `documentDate`/`importedAt`, `desc`/`asc` |
| List keys `eintraege`, `anzahl` | `api/http_api_client.dart`, mock | `entries`, `count` |
| Entry keys | `model/eintrag.dart`, mock data | see "Entry JSON" |
| Correction prefix check `infos.$infoId.` | `model/eintrag.dart` | `facts.$factId.` |
| PATCH body keys | `model/eintrag_aenderung.dart` | `type`, `documentDate`, `issuer`, `facts`, `id`/`value`/`unit` |
| Question body `frage`, `modul` | `api/http_api_client.dart` | `question`, `module` |
| Answer keys | `model/antwort.dart` | see "Question and answer JSON" |
| Error envelope `fehler`/`code`/`nachricht`/`details` | `api/http_api_client.dart` | `error`/`code`/`message`/`details` |
| `details['eintragId']` (duplicate) | `screens/upload_screen.dart` | `details['entryId']` |
| Error code constants | `api/api_fehler.dart`, mock | see "Error codes" |
| App-only codes `NETZWERK_FEHLER`, `UNBEKANNTE_ANTWORT`, `details.grund` | `api/api_fehler.dart`, `api/http_api_client.dart` | `NETWORK_ERROR`, `UNEXPECTED_RESPONSE`, `details.reason` (renamed to `details.cause` in i18n PR 2, 2026-12-04) |
| Module and type codes | `module/modul_katalog.dart`, tests | see "Module and type codes" |
| Fixed sentence | `api/mock_api_client.dart` | unchanged (German) |
| `--dart-define=API_BASE_URL` | `api/api_client_auswahl.dart` | unchanged |

## UI terms (2026-12-04)

The app is multilingual since 2026-12-04 (docs/API.md, "Language of a
request"). This table keeps the translation of each term the same
everywhere and is the basis for the `@` descriptions in the ARB files
(`app/lib/l10n/app_<language>.arb`). Both languages are in the app.
English: short, simple words (many users are older), sentence case,
informal. Document content and user input are never translated (see
[Conventions](#conventions)).

Tight places: tab labels about 10 characters, the large button
„Übersicht“ about 8, app bar titles about 20, buttons in dialogs about
15.

| German | English | Where / note |
|---|---|---|
| Lifelog | Lifelog | app name, never translated |
| Gesundheit | Health | module `health`; tile on „Übersicht“ |
| Befunde, Arztbriefe, Laborwerte | Reports, letters, lab results | description of `health` |
| Ernährung / Rezepte / Sport | Nutrition / Recipes / Sport | modules; „Rezepte“ are cooking recipes, never `prescription` |
| Bald verfügbar | Coming soon | module tile |
| Arztbrief | Doctor's letter | type `doctor_letter` |
| Laborbefund | Lab report | type `lab_report` |
| Rezept | Prescription | type `prescription` (medical) |
| Sonstiges | Other | type `other` |
| Dokument | Document | entry title without type and file name, and for a type the app has no name for |
| Übersicht | Home | large button back to the modules; about 8 characters |
| Zeitleiste | Timeline | tab; about 10 characters |
| Routinen | Routines | tab |
| Hochladen | Upload | page and button |
| Upload | Upload | tab of the page „Hochladen“: five tabs leave no room for the longer word |
| Fragen | Ask | tab; a verb like „Hochladen“, „Questions“ is too long |
| Werte | Values | tab of the page „Werte im Verlauf“; also the list of the values below a chart |
| Werte im Verlauf | Values over time | page |
| umgerechnet: 13,6 g/dl | converted: 13.6 g/dl | below a value printed in another unit of the same series |
| Vom Labor markiert: H | Marked by the lab: H | a mark printed in the document, on the page of a value; never „zu hoch“ / “too high” |
| Einstellungen | Settings | app bar, icon button |
| Eintrag | Entry | a document in the timeline; never for a routine log |
| Sortieren nach | Sort by | timeline |
| Nach Dokumentdatum / Nach Importdatum | By document date / By date added | sort |
| Neueste zuerst / Älteste zuerst | Newest first / Oldest first | sort order |
| Dokumentdatum · neueste zuerst | Document date · newest first | line below the timeline's app bar; „Importdatum · älteste zuerst“ → „Date added · oldest first“ |
| Dokumentdatum | Document date | entry |
| Importdatum | Date added | entry; „(Importdatum)“ → „(date added)“; „Importiert“ → „Added“, also „Importiert: 03.11.2026, 19:42“ in the timeline |
| Ohne Datum | No date | timeline group; „ohne Datum“ in a row → „no date“ |
| Noch keine Dokumente. / Dokument hochladen | No documents yet. / Upload document | empty timeline |
| Noch nicht fertig | Not ready yet | timeline group |
| Wird verarbeitet | Processing | entry status, also screen reader |
| Fehlgeschlagen | Failed | entry status |
| Bitte prüfen | Please check | entry status |
| In Ordnung | OK | entry status, screen reader |
| Geprüft | Checked | only what the user did: the review button, „Als geprüft markiert.“ → „Marked as checked.“; the automatic one is „Abgleich“ |
| Von dir geprüft am 03.11.2026 | Checked by you on Nov 3, 2026 | card of the comparison, once the user has checked the entry |
| Alle prüfen (n) | Check all (n) | timeline button |
| Überspringen | Skip | review series |
| 2 von 5 | 2 of 5 | title in the review series |
| 3 geprüft, 2 übersprungen. | 3 entries checked, 2 skipped. | after the review series; English counts entries, „1 entry checked“ |
| Speichern / Verwerfen | Save / Discard | entry right after an upload; „Gespeichert.“, „Verworfen.“ → „Saved.“, „Discarded.“ |
| Erneut versuchen | Try again | failed entry, errors |
| Alle erneut versuchen (n) | Try all again (n) | timeline |
| Alle Typen | All types | timeline, button above the list and first item of its sheet |
| Nach Typ filtern / Infusion (4) | Filter by type / Infusion (4) | timeline, sheet with the types that occur and how many entries of each there are |
| Filter „Infusion“ entfernen | Remove filter “Infusion” | screen reader of the button „Infusion ✕“ above the filtered timeline |
| 3 von 12 gesendet | 3 of 12 sent | upload progress |
| Typ | Type | entry |
| Quelle | Issued by | the `issuer`; not „Quellen“ of an answer |
| Quelle unbekannt | Issuer unknown | entry; also a source of an answer without an issuer |
| Volltext | Full text | entry |
| Erkannte Angaben | Details found | the `facts`; „Keine Angaben erkannt.“ → „No details found.“ |
| Zeile 2 | Row 2 | heading of a row without a date of its own; with one the heading is the date |
| Datum: 12.01.2026 | Date: Jan 12, 2026 | below a value with a date of its own |
| Alle Angaben vom 12.01.2026 | All details from Jan 12, 2026 | above all details that share one date |
| Weitere Angaben | More details | heading of the details that belong to no field |
| Noch leer: Ort, Nächster Termin | Still empty: Place, Next appointment | fields without a value; nothing has to be filled in |
| Von dir ergänzt | Added by you | below a value a person added, in the place of „korrigiert“ |
| Angaben | Document | entry, section with type, document date and issuer |
| nicht erkannt | not detected | entry, a field without a value |
| Wert / Einheit | Value / Unit | fact; the value and unit themselves are never translated |
| Typ korrigieren / Quelle korrigieren | Change type / Change issuer | correction dialogs; a detail: „Hämoglobin korrigieren“ → „Change Hämoglobin“. „korrigieren“ is always „change“, never „correct“ |
| Korrektur gespeichert. | Change saved. | message after a correction |
| korrigiert, erkannt: 6,3 | Changed (detected: 6,3) | note below a changed value; „Wert korrigiert …“ / „Einheit korrigiert …“ → „Value changed …“ / „Unit changed …“; „erkannt: nichts“ → „(nothing detected)“ |
| im Original gefunden / nicht im Original gefunden | found in original / not found in original | after a correction note: „Changed (detected: 6,3) · found in original“; “not found” only once the user has checked the entry, before that the red line below the note |
| Bitte prüfen: nicht im Original gefunden | Please check: not found in original | red line below a value, also below the note of a corrected one, until the user has checked the entry |
| Nicht im Original gefunden | Not found in original | the same value afterwards, if it is not corrected: a neutral grey line |
| Bitte prüfen: Wert oder Datum nicht im Original gefunden | Please check: value or date not found in the original | the same line for a value with a date of its own; afterwards „Wert oder Datum nicht im Original gefunden“ → “Value or date not found in the original” |
| Bitte prüfen: von zwei KI-Modellen nicht gleich gelesen | Please check: not read the same by two AI models | red line below a value (`read_differently`), until the user has checked the entry |
| Bitte vergleiche die Werte mit dem Original. | Please compare the values with the original. | card of the comparison while the entry waits for a check; the sentence of each reason: ARB keys `reviewReason…` |
| durch den Abgleich bestätigt oder von dir geprüft | confirmed by the comparison or checked by you | empty page „Werte im Verlauf“: which values count there. „bestätigt“ covers values read the same by two AI models too; it is said only of this rule, never of a single value. „Rezepte zählen nicht mit.“ → „Prescriptions do not count.“ |
| Erkannten Wert übernehmen: 6,3 | Use detected value: 6,3 | correction dialogs; „leer“ → „empty“ |
| (erkannt) | (detected) | the detected type in the type dialog |
| Datum wählen / Datum entfernen | Choose date / Remove date | document date; „Erkanntes Datum wiederherstellen“ → „Restore detected date“ |
| Wert leeren / Einheit leeren / Quelle leeren | Clear value / Clear unit / Clear issuer | button in a text field of a correction dialog |
| Originaldatei öffnen | Open original | entry |
| Im Original zeigen | Show in original | verification |
| Abgleich, abgeglichen | comparison, compared | the automatic second reading of the original (`verification`): „Was bedeutet der Abgleich?“ → „What does the comparison mean?“, „So gleicht Lifelog die Werte ab“ → „How Lifelog compares the values“, „Nicht mit dem Original abgeglichen“ → „Not compared with the original“; since 2026-12-22, before „Prüfung“ / “check”. Never „geprüft“ / “checked”: that is the user |
| 5 von 6 Werten im Original gefunden (83 %) | 5 of 6 values found in the original (83%) | verification title; „Alle 6 Werte …“ → „All 6 values …“ |
| Abgleich mit dem Original | Compared with the original | verification; „Abgleich mit der Textebene des PDF“ → „Compared with the PDF's text layer“ |
| Texterkennung | text recognition | verification: „Abgleich per Texterkennung im Foto“ → „Compared using text recognition in the photo“; never „OCR“ in the app |
| Ohne Markierung: im Original gefunden | No mark: found in original | explanation of the comparison |
| KI-Modell | AI model | the models that read a document (Gemini, Claude); in the texts of the comparison |
| Von zwei KI-Modellen gleich gelesen | Read the same by two AI models | neutral grey line below a value that is not found in the original (`source: model`); never „gefunden“, „bestätigt“ or „richtig“ / “found”, “confirmed” or “correct” |
| 2 weitere Werte von zwei KI-Modellen gleich gelesen | 2 more values read the same by two AI models | line below the verification title; one: „1 weiterer Wert …“ → „1 more value …“ |
| Grau: von zwei KI-Modellen gleich gelesen | Grey: read the same by two AI models | explanation of the comparison; only if the entry has such values |
| Programm: … · Abgeglichen: … | Program: … · Compared: … | explanation of the comparison, small line; the program's name is never translated |
| Eintrag löschen | Delete entry | entry |
| Eintrag, Originaldatei und Suchabschnitte werden endgültig gelöscht. | The entry, its original file and its search data will be deleted for good. | „Eintrag löschen?“; „Suchabschnitte“ → „search data“, never „chunks“ |
| Foto aufnehmen | Take photo | upload |
| Bilder auswählen / PDFs auswählen | Choose photos / Choose PDFs | upload |
| Text eingeben | Type text | upload |
| Erlaubt sind … bis 10 MB oder Text bis 100 000 Zeichen. | You can add … up to 10 MB, or text up to 100,000 characters. | upload; the numbers are text in every ARB file, `upload_numbers_test` checks them against the limits |
| Dokumentinhalt | Document text | label of the text field |
| Sprachnotiz | voice note | a spoken note turned into text; „Sprachnotizen sind gerade nicht verfügbar.“ → „Voice notes aren't available right now.“ |
| Sprachnotiz aufnehmen | Record voice note | upload |
| Aufnahme läuft / Stopp | Recording / Stop | voice note; „Aufnahme läuft · höchstens 5 Minuten“ → „Recording · at most 5 minutes“ |
| Importieren | Add | saves a typed or spoken text |
| Hochladen (n) | Upload (n) | selection list |
| Weiteres Foto / Datei entfernen / Auswahl verwerfen | Another photo / Remove file / Discard all | selection list |
| Bilder hinzufügen / PDFs hinzufügen | Add photos / Add PDFs | selection list |
| 3 von 12 gesendet | 3 of 12 sent | upload queue; „sent“ only, the server reads them later |
| schon vorhanden | already uploaded | count of duplicates in the upload queue: „1 schon vorhanden“ → „1 already uploaded“ (before i18n PR 6 proposed as „already added“) |
| schon hochgeladen | already uploaded | a line of the upload queue: „befund.pdf: schon hochgeladen“ → „befund.pdf: already uploaded“ |
| nicht möglich | not possible | upload queue: „1 nicht möglich“ → „1 not possible“; a line „nicht möglich: befund.pdf – Datei nicht mehr vorhanden“ → „Not possible: befund.pdf – file no longer there“ |
| Liste der wartenden Dateien | list of waiting files | upload queue: files the user chose that are not sent yet; the line when that list is damaged |
| Vorhandenen Eintrag öffnen | Open existing entry | duplicate in the upload queue or the text import |
| Zur Zeitleiste | Go to timeline | after uploading |
| Dokument wird ausgewertet | Document is being read | screen reader of the animation while a typed text is read; „auswerten“ is „read“, as in „Das Dokument wird ausgewertet.“ → „The document is being read.“ |
| Deine Frage | Your question | question field |
| Frage senden | Send question | tooltip and screen reader of the send icon (before i18n PR 6 proposed as „Send“) |
| „…“ um Frage und Textstelle | “…” | question above the answer and an excerpt; the quotation marks are part of the ARB text, so each language uses its own |
| Suche in deinen Dokumenten … | Searching your documents … | while the answer is prepared |
| Wird geladen | Loading | screen reader of the grey placeholders while the timeline or an answer loads for the first time |
| Quellen | Sources | the `sources` of an answer |
| Quelle 2 anzeigen | Show source 2 | screen reader of a reference [2] in the answer text; „Quelle“ here is a source of the answer, never the issuer |
| Textstelle anzeigen / ausblenden | Show passage / Hide passage | source |
| Textstelle von Quelle 1 anzeigen / ausblenden | Show passage of source 1 / Hide passage of source 1 | screen reader of the arrow of a source |
| Dazu finde ich nichts in deinen Dokumenten. | I can't find anything about that in your documents. | the app's own sentence for `found: false`; the app shows it instead of the server's `answer` (since i18n PR 6) |
| Stelle im Original | place in original | the place of a value, screen reader: „Stelle im Original: 14,2 g/dl“ → „Place in original: 14,2 g/dl“; „Diese Stelle kann nicht angezeigt werden.“ → „This place can't be shown.“ |
| Fundstelle 1 von 2 · Seite 1 | Match 1 of 2 · Page 1 | bar of the place in original; „Vorherige / Nächste Fundstelle“ → „Previous / Next match“. In the UI „Fundstelle“ is a match in the original, not the `source` of an answer and not the code name `Location` |
| Ganzes Original öffnen | Open full original | place in original: the whole file instead of the place |
| Seite 2 von 5 | Page 2 of 5 | page counter of the PDF view of the original |
| Routine / Neue Routine / Routine bearbeiten | Routine / New routine / Edit routine | routines |
| Heute / Weitere Routinen | Today / Other routines | routines list |
| Noch keine Routinen | No routines yet | routines list |
| Für heute erledigt | Done for today | card of a routine, everything of today recorded |
| Nächster Termin: 20:00 | Next: 20:00 | card of a routine |
| noch offen | still to do | a scheduled time that has passed: „Termin um 08:00 – noch offen“ → „Due at 08:00 – still to do“; „offen“ alone is „to do“ |
| Rhythmus | Schedule | routine form |
| stündlich / täglich / wöchentlich | hourly / daily / weekly | frequency |
| jede Stunde / jeden 2. Tag / jede 2. Woche | every hour / every 2 days / every 2 weeks | interval |
| Uhrzeit / Uhrzeiten / Zeitfenster | Time / Times / Time window | schedule |
| Uhrzeit hinzufügen | Add time | routine form |
| Stunde / Minute | Hour / Minute | time dialog; „00 bis 23“ → „00 to 23“, „fehlt“ → „missing“ |
| Wochentage; Mo Di Mi Do Fr Sa So | Days; Mon Tue Wed Thu Fri Sat Sun | schedule; short forms in chips |
| Zeitraum | Period | routine form |
| Beginn / Ende / Kein Ende | Start / End / No end | routine dates |
| Menge / Einheit | Amount / Unit | routine; suggestions „Stück“, „Tablette“ … are translated, a stored unit is user input |
| Mit Menge / Menge speichern | With amount / Save amount | routine form, occurrence sheet |
| Stück / Tropfen | pieces / drops | suggested units („ml“, „g“, „mg“ stay) |
| = 1500 ml | = 1500 ml | below an amount with „.“ or „,“: how the app reads it |
| Termin | Scheduled time | an occurrence; „Termin: 08:00“ → „Due: 08:00“ |
| Termine heute / Nächste Termine | Due today / Coming up | routine detail |
| Eintragen / Zurücknehmen | Record / Undo | a scheduled time in the routine detail; „Schon eingetragen“ → „Already recorded“ |
| Erinnerung / Erinnerungen | Reminder / Reminders | notifications |
| Wecker | Alarm | setting of a routine: the phone rings when it is due; „Wecker: an“ → „Alarm: on“ |
| In 10 Minuten | In 10 minutes | button on the reminder of a routine with an alarm; very short |
| Probealarm | Test alarm | routine form; its button „Stopp“ → „Stop“ |
| Nicht stören | Do Not Disturb | Android's name |
| 08:00 · 250 ml – erledigt? | 08:00 · 250 ml – done? | text of a reminder; the title is the routine's name |
| Lifelog: Erinnerung | Lifelog: Reminder | title of a reminder on the iPhone, with „Zeit für deine Routine · 08:00“ → „Time for your routine · 08:00“; never the routine's name |
| Erinnerungen an Routinen | Routine reminders | the kind of notification in Android's settings for every reminder except the rings of an alarm |
| Deine Erinnerungen hören bald auf | Your reminders will stop soon | title of the reminder on the sixth day without opening the app |
| Erinnerungen sind ausgeschaltet / Einschalten | Reminders are off / Turn on | routines list without the permission |
| offen / erledigt / ausgelassen / pausiert | to do / done / skipped / paused | occurrence status |
| geplant / aktiv / beendet | planned / active / ended | routine status („pausiert“ as above) |
| beginnt am 30.12.2026, pausiert bis 05.01.2027 | Starts on Dec 30, 2026, paused until Jan 5, 2027 | routines list, a routine paused before its start; without an end of the pause „…, pausiert“ → „…, paused“ |
| „Vitamin D“ ist nicht mehr pausiert. | “Vitamin D” is no longer paused. | message after „Fortsetzen“; also before the start, so never „läuft wieder“ / “resumed” |
| Bis 10.11.2026 gibt es keinen weiteren Termin. | Nothing else is due up to Nov 10, 2026. | routine detail; the last day that was looked at, inclusive |
| Ja, erledigt / Nein, ausgelassen | Yes, done / No, skipped | occurrence sheet |
| Ja / Nein / Andere Menge | Yes / No / Other amount | card of a routine and reminder buttons; very short |
| Aktionen | Actions | routine detail |
| Pausieren / Fortsetzen | Pause / Resume | routine actions |
| Bis ich fortsetze / Für eine Woche / Bis zu einem Datum … | Until I resume / For one week / Until a date … | „Pausieren“ |
| Fortschritt | Progress | routine detail |
| heute 1 von 2 / Woche 5 von 7 / Tag 6 von 14 | Today: 1 of 2 / This week: 5 of 7 / Day 6 of 14 | progress; „1 von 2 Terminen erledigt“ → „1 of 2 done“ |
| Verlauf / Verlaufseintrag | History / History entry | routine logs; never „Entry“ |
| in der App / zusätzlich, in der App / über die Erinnerung / aus einem Dokument | in the app / extra, in the app / from the reminder / from a document | where a history entry comes from |
| Zusätzlich eintragen | Add extra | log without an occurrence |
| Rückgängig | Undo | snack bar |
| Symbolgröße | Icon size | settings |
| Normal / Groß / Sehr groß | Normal / Large / Extra large | icon size |
| Sprache | Language | settings; new |
| Wie am Handy | Same as phone | language follows the phone; new |
| (Entwurf) | (draft) | after a language whose texts are not reviewed yet; new |
| Anzeigename / Anzeigename ändern | Your name / Change name | settings |
| Angemeldet als … | Logged in as … | settings |
| Nächste Erinnerung jetzt zeigen | Show next reminder now | settings, debug builds only |
| Nur in der Entwicklerversion | Developer version only | settings, debug builds only |
| Willkommen bei Lifelog | Welcome to Lifelog | login |
| Benutzername / Passwort | Username / Password | login |
| Passwort vergessen? | Forgot your password? | login |
| Anmelden / Abmelden | Log in / Log out | login, settings |
| Startpasswort | start password | the password given out with the account; password screen |
| Eigenes Passwort festlegen | Choose your password | password screen after a start password |
| Passwort ändern / Bisheriges Passwort / Neues Passwort | Change password / Current password / New password | password screen |
| Neues Passwort wiederholen | Repeat new password | password screen |
| Passwort speichern | Save password | password screen |
| Passwort anzeigen / Passwort verbergen | Show password / Hide password | eye icon, screen reader |
| Bevor du startest | Before you start | consent |
| Hinweis zum Datenschutz | Privacy notice | consent, settings |
| Zustimmen / Nicht jetzt | Agree / Not now | consent |
| Mock | Mock | badge in the app bar when no backend is connected |
| Speichern / Abbrechen / Löschen / Bearbeiten | Save / Cancel / Delete / Edit | buttons |
| Verwerfen / Schließen / Weiter / Später | Discard / Close / Continue / Later | buttons |

## MongoDB

| German | English |
|---|---|
| collection `eintraege` | `entries` |
| collection `abschnitte` | `chunks` |
| GridFS bucket `dateien` (`dateien.files`, `dateien.chunks`) | `originals` (`originals.files`, `originals.chunks`) — not `files`, to avoid `files.chunks` next to `chunks` |
| GridFS metadata `mimeTyp` | `mimeType` |
| entry fields | same as entry JSON (`_id` stays) |
| chunk `eintragId` / `modul` / `nr` / `text` / `embedding` | `entryId` / `module` / `position` / `text` / `embedding` |
| index `datei_sha256_eindeutig` on `datei.sha256` | `file_sha256_unique` on `file.sha256`; replaced on 2026-11-18 by `user_file_sha256_unique` on `(userId, file.sha256)` and dropped on start |
| index `modul` | `module` |
| index `eintragId` | `entryId` |
| vector index `abschnitte_vektor` (filter `modul`) | `chunks_vector` (filter `module`; since 2026-11-18 also `userId`) |
| file `abschnitte_vektor.json` | `chunks_vector.json` |
| integration test database `<MONGODB_DB>_integrationstest` | `<MONGODB_DB>_integration_test` |
| – | collections `users`, `sessions`, `auditLog` (since 2026-11-18, fields see "Accounts and login") |
| – | index `username_unique` on `users.username` |
| – | index `token_hash_unique` on `sessions.tokenHash` |
| – | TTL index `expires_at_ttl` on `sessions.expiresAt` (`expireAfterSeconds: 0`: MongoDB deletes a session once it has expired) |
| – | index `userId` on `sessions.userId` |
| – | field `userId` (owner, ObjectId) on `entries`, `chunks`, `ocr`, and `metadata.userId` on `originals.files` (since 2026-11-18, see "Accounts and login") |
| – | index `user_module` on `entries` `(userId, module)`, `user_entry` on `chunks` `(userId, entryId)`, `userId` on `ocr`, `metadata_userId` on `originals.files` |
| – | collection `usage` (daily limits): `userId`, `day`, `kind`, `count`, `expiresAt`; index `usage_unique` on `(userId, day, kind)`, TTL index `expires_at_ttl` on `expiresAt` |
| – | collections `routines` and `routineLogs` (since 2026-11-23, fields see "Routines") |
| – | `routines`: index `user_module` on `(userId, module)`; unique index `user_module_name_unique` on `(userId, module, nameKey)` (`nameKey`: the name in lower case, for the uniqueness check) (since 2026-11-23) |
| – | `routineLogs`: unique index `routine_due_unique` on `(userId, routineId, dueLocal)`, partial `{dueLocal: {$type: "string"}}` (only logs with an occurrence; a log without one has no `dueLocal` at all; `dueLocal`: local date and time of the occurrence in the log's `timeZone`, e.g. `2026-11-23T08:00`); index `user_routine_taken` on `(userId, routineId, takenAt)` (since 2026-11-23); index `user_entry` on `(userId, entryId)` (deleting an entry; proposed, comes with stage 2) |
| – | field `timeZone` on `users` (since 2026-11-23; missing = `Europe/Vienna`) |
| – | fields `status`, `error`, `reviewedAt` on `entries` (since 2026-12-03; missing `status` = `ready`); internal only: `attempts` (how often the worker started the entry), `queuedAt` (place in the queue), `lockedUntil` (the entry being read is reserved until then, 7 minutes, so no second backend reads it), `rereading` (a `ready` entry is being read again, since 2027-01-01: the values in the document are still the old ones, the API shows the `processing` form); index `status_queued` on `(status, queuedAt)` for the worker |
| – | field `revision` on `entries` (internal only, since 2026-12-17; `core.Entry.Revision`): raised by every write of the values or the verification (`SaveCorrection`, `SaveCheck`, `CompleteEntry`); a correction and `cmd/ocrcheck -write` store only if the entry still has the revision they read; missing = 0, no migration (API.md 4, concurrent corrections) |
| – | field `facts.context` on `entries` (since 2026-12-26; `core.Fact.Context`): what the value refers to, an ID from the list of the module (`core.Context`, `core.RulesFor`); for `health` `blood`, `urine`, `other` (only if the document names such a material, `core.Context.Named`), `none`; missing = no answer, also in every entry from before; no migration. The API returns it since 2027-01-01, `none` like no answer (`core.Fact.SaidContext`) |
| – | fields `facts.field`, `facts.row`, `facts.date` on `entries` (since 2027-01-01; `core.Fact`): the same as in the API; missing = none, also in every entry from before; no migration |
| – | field `reading` on `entries` (internal only, since 2027-01-01; `core.Reading`): how the entry was read: `model` (the one that answered, also a stand-in), `instruction` (the first 12 characters of the hash of instruction and schema, `reading.Version`, `reading.TextVersion`), `at`; missing = read before |

## Environment variables

| German | English |
|---|---|
| `MONGODB_URI`, `MONGODB_DB`, `GEMINI_API_KEY`, `PORT` | unchanged |
| `ADRESSE` | `ADDRESS` |
| `GEMINI_MODELL` | `GEMINI_MODEL` |
| `GEMINI_EMBEDDING_MODELL` | `GEMINI_EMBEDDING_MODEL` |
| `GEMINI_MODELL_ERSATZ` | `GEMINI_FALLBACK_MODEL` |
| `GEMINI_ERSATZ_RESERVE_SEKUNDEN` | `GEMINI_FALLBACK_RESERVE_SECONDS` |
| `LIFELOG_LIVE`, `LIFELOG_MONGO_TEST`, `LIFELOG_DIAGNOSE`, `LIFELOG_DIAGNOSE_THINKING` | unchanged |
| `LIFELOG_DIAGNOSE_DATEI` / `_MODELL` / `_VARIANTE` | `LIFELOG_DIAGNOSE_FILE` / `_MODEL` / `_VARIANT` |
| `API_BASE_URL` (app) | unchanged |
| – | `SPEECH_ENGINE`, `WHISPER_URL` (since 2026-11-12, see "Speech"; value `gemini` since 2026-11-20) |
| – | `FILES_DIR`, `FILES_KEY` (since 2026-12-03: folder and key for the encrypted original files; both or neither; empty = the originals stay in MongoDB) |
| – | `ANTHROPIC_API_KEY`, `SECOND_MODEL`, `SECOND_MODEL_CONSENT` (since 2026-12-12, see "Second reading model") |
| – | `TRUSTED_PROXIES` (since 2026-11-18, see "Accounts and login") |
| – | `LIFELOG_TOKEN` (since 2026-11-18, `demo/upload.sh` only: the token it sends) |
| – | `LIMIT_UPLOADS_PER_DAY`, `LIMIT_QUESTIONS_PER_DAY`, `LIMIT_TRANSCRIPTIONS_PER_DAY` (since 2026-11-18, daily limits, defaults 0, 60, 30; `0` = off; until 2026-12-03 the default of the uploads was 30) |

## Commands (backend/cmd)

| German | English |
|---|---|
| `cmd/server` | unchanged |
| `cmd/kalibrieren`, flag `-schwelle` | `cmd/calibrate`, flag `-threshold` |
| `cmd/modelle` | `cmd/models` |
| `cmd/testdaten` | `cmd/seed` (not `testdata`: Go skips folders with that name) |
| `-entfernen` / `-ohne-abschnitte` / `-wegwerf` | `-remove` / `-no-chunks` / `-throwaway` |
| calibration groups `passend` / `nah` / `fachfremd` | `relevant` / `near` / `unrelated` |
| – | `cmd/speechcheck` (since 2026-11-12, see "Speech") |
| – | `cmd/users` (since 2026-11-18, see "Accounts and login") |
| – | `cmd/ocrcheck` (see "Verification") |
| – | `cmd/readcheck` (compares reading models on synthetic documents and texts whose content is known; see "Second reading model") |
| – | `cmd/kindcheck` (the free exam of the kinds of entries; see "Verification", Backend) |
| – | `cmd/files` (moves the original files from MongoDB to `FILES_DIR`; `-remove` deletes each one there after its copy was checked) |
| – | `cmd/seed --username`, `cmd/calibrate --username` (since 2026-11-18: required, the account whose entries they use) |

## Backend packages and folders

| German | English |
|---|---|
| `internal/kern` | `internal/core` |
| `internal/konfig` | `internal/config` |
| `internal/dienst` | `internal/service` |
| `internal/speicher` | `internal/store` |
| `internal/modell` | `internal/llm` |
| `internal/modell/attrappe` | `internal/llm/fake` |
| `internal/modell/gemini` | `internal/llm/gemini` |
| `internal/beispieldaten` | `internal/sampledata` |
| `internal/api` | unchanged |
| – | `internal/auth` (since 2026-11-18: passwords, tokens, failed attempts, client IP) |
| `backend/testdaten` (`laborbefund.*`) | `backend/testdata` (`lab_report.*`) |

## Demo data (demo/)

Until 2026-11-11 outside the repository in `lifelog-demo` and
`lifelog-live`. Content unchanged, file names English; `fotos/` → `photos/`,
`texte/` → `texts/`, suffix `_foto` → `_photo`.

| German | English |
|---|---|
| `hochladen.sh` | `demo/upload.sh` (also runs `cmd/seed`) |
| `LIESMICH.txt` (both folders) | `demo/README.md` |
| `01_laborbefund_2026-01-20` | `01_lab_report_2026-01-20` |
| `02_arztbrief_orthopaedie_2026-03-05` | `02_doctor_letter_orthopedics_2026-03-05` |
| `03_ueberweisung_physiotherapie_2026-03-05` | `03_referral_physiotherapy_2026-03-05` |
| `04_rezept_2026-05-18` | `04_prescription_2026-05-18` |
| `05_impfbestaetigung_fsme_2026-06-10` | `05_vaccination_tbe_2026-06-10` |
| `06_laborbefund_kontrolle_2026-07-22` | `06_lab_report_followup_2026-07-22` |
| `07_notiz_physiotherapie_2026-08-12.txt` | `07_note_physiotherapy_2026-08-12.txt` |
| `08_notiz_blutdruck_2026-09-23.txt` | `08_note_blood_pressure_2026-09-23.txt` |
| `lifelog_live_demo/` | `demo/live/` |
| `L1_laborbefund_2026-10-28` | `L1_lab_report_2026-10-28` |
| `L2_arztbrief_kontrolle_2026-04-30` | `L2_doctor_letter_followup_2026-04-30` |
| `L3_sehtest_2026-09-15_foto` | `L3_eye_test_2026-09-15_photo` |
| app uploads `image_picker_….png` (2026-11-09) | `demo/live/*_app.png` |

## Model interface (internal/llm)

| German | English |
|---|---|
| `Leser`, `DokumentLesen`, `TextLesen` | `Reader`, `ReadDocument`, `ReadText` |
| `Einbetter`, `AbschnitteEinbetten`, `FrageEinbetten` | `Embedder`, `EmbedChunks`, `EmbedQuestion` |
| `Antworter`, `Antworten` | `Answerer`, `Answer` |
| `ErrNichtErreichbar`, `ErrAntwortUngueltig` | `ErrUnavailable`, `ErrInvalidResponse` |
| Ersatzmodell, Reserve | fallback model, fallback reserve |
| Wiederholung | retry |
| Lese-, Text-, Antwort-Anweisung | read, text, answer instruction (prompt) |
| `lesbar` (schema field) | `readable` |
| heutiges Datum im Text-Prompt (since 2026-11-23) | today in the text instruction | `textInstruction(rules, now)`; `Reader.ReadText(…, now)` |
| Schutz des kalibrierten Datei-Prompts | read prompt guard | `readPromptSHA256`, `TestReadPrompt_Unchanged` (`internal/llm/reading/prompt_guard_test.go`) |

## Verification (OCR)

Added 2026-11-11. A second, independent reader (local OCR) checks the
values the vision LLM extracted (docs/API.md, section 2, `verification`):
the text layer of a PDF, or OCR for photos and scans.

| German | English | Go / Dart type |
|---|---|---|
| Texterkennung | OCR (optical character recognition) | package `internal/ocr` |
| OCR-Schnittstelle (ganzes Dokument), erkennen | recognizer, recognize | `ocr.Recognizer`, `Recognize` |
| OCR-Programm für ein Bild (Tesseract, später PaddleOCR) | engine | `ocr.Engine`, `RecognizeImage` |
| Ablauf Textebene → Rastern → OCR | pipeline | `ocr.Pipeline` |
| Textebene (PDF) | text layer | `poppler.TextLayer` |
| OCR-Ergebnis | OCR result | `OCRResult` |
| erkanntes Wort | OCR word | `OCRWord` |
| Lesung (einmal Lesen einer Seite; ein Foto oder Scan wird mehrmals gelesen, since 2026-12-30) | reading | `ocr.Reading` (engine, scale), `Pipeline.Again`; further readings: `OCRResult.More`; `core.readings` |
| bereinigte Seite (Papier weiß, Zeilen gerade, Linien, Punktlinien und gefüllte Balken entfernt) | cleaned page | `ocr.cleanPage` |
| Seite, die nur ein Bild ihres Texts ist (Textebene vom Scanner) | scanned page | `PDF.ScannedPages` |
| Seite / Zeile | page / line | `OCRPage`, `Page`, `Line` |
| sichtbare Zeile (aus Positionen gebildet) | row | `arrangeRows` |
| Rechteck (Wortposition, Pixel-unabhängig) | box | `Box` |
| Konfidenz | confidence (0–100) | `Confidence` |
| Fundstelle im Original | location | `Location` |
| Prüfung (Abgleich LLM ↔ OCR) | verification | `Verification` |
| Prüfung eines Felds | field check | `FieldCheck` |
| Status der Prüfung (App) | verification status | Dart `VerificationStatus` (`checked`, `unchecked`); `app/lib/model/verification.dart` |
| Prüfquelle (App) | verification source | Dart `VerificationSource` (`pdfText`, `ocr`, `text`, `mixed`, `model`, `unknown`) |
| nur von zwei Modellen gleich gelesen, nicht im Original gefunden (App) | model confirmed | Dart `FieldCheck.isModelConfirmed`, `Verification.modelConfirmed` (how many) |
| wirklich im Original gefunden (App) | found in original | Dart `FieldCheck.isFoundInOriginal`, `Verification.foundInOriginal` (how many: `confirmed` without those of the models) |
| Grund, warum nicht abgeglichen (App) | verification reason | Dart `VerificationReason` (one value per `reason`, plus `unknown`) |
| Status eines Felds (App) | field check status | Dart `FieldCheckStatus` (`confirmed`, `unconfirmed`, `correctedConfirmed`, `correctedUnconfirmed`, `unknown`) |
| Fundstelle in einer Datei / in einem Text-Import (App) | page location / text location | Dart `PageLocation`, `TextLocation` (both a `Location`) |
| Fundstelle im Original zeigen, Sprung ins Original (App) | show in original | Dart `OriginalLocationScreen`; `app/lib/screens/original_location_screen.dart`; screen reader hint from the ARB key `verificationShowInOriginal` („Im Original zeigen“; before: `showInOriginalHint`); the button and tooltip „Ganzes Original öffnen“ from the ARB key `originalOpenWhole` (before: the constant `openWholeOriginalLabel`) |
| Foto bzw. Text-Import mit markierter Fundstelle (App) | photo location view / text location view | Dart `PhotoLocationView`, `TextLocationView` |
| Markierung der Fundstellen auf einer Seite oder einem Foto (App) | location overlay | Dart `LocationOverlay`, `LocationMarksPainter`, `fittedPageRect`, `locationRect`, `focusTransform`; `app/lib/widgets/location_overlay.dart` |
| als Bild gerenderte PDF-Seite (App) | rendered PDF page | Dart `RenderedPdfPage`, `PdfViewer.renderPage` |
| Codepoint-Bereich als UTF-16-Bereich (App) | UTF-16 range | Dart `TextLocation.utf16Range` |
| Auszug einer Quelle im Volltext finden (App) | locate excerpt | Dart `locateExcerpt`; `app/lib/model/excerpt_location.dart` |
| Verweis [n] im Antworttext (App) | citation | Dart `Citation`, `findCitations`; `app/lib/model/citations.dart` |
| Markierung einer Quelle im Volltext: eigene Zeilen stark, die anderer Quellen desselben Eintrags schwach (App) | source marks, mark sources, mark passage | Dart `SourceMarks`, `markSources`, `markPassage`; `app/lib/model/source_marks.dart` |
| Anker: die Antwortsätze, die eine Quelle mit [n] zitieren (App) | anchor | Dart `anchorText` |
| Text in Sätze teilen (App) | split sentences | Dart `splitSentences` |
| Markierabschnitt: Zeile, lange Zeile als Satz (App) | segment | Dart `splitSegments`, `maxSegmentLength` |
| Begriff (Zahl, Datum, Einheit, Fachwort) (App) | term, term kind | Dart `Term`, `TermKind` (`number`, `date`, `unit`, `word`), `findTerms`, `Term.baseWeight` |
| Seltenheit eines Begriffs (1 / Zahl der Abschnitte mit ihm) (App) | rarity | Dart `minRarity` |
| Grenzen der Markierung (App) | — | Dart `maxMarkedSegments`, `minScoreShare`, `maxMarkedShare` |
| stark markierte Fundstellen in der Textansicht (App) | strong locations | Dart `TextLocationView.strongLocations` |
| Mock-Foto mit Wortblöcken, Layout einer Mock-Seite (App) | mock photo, mock layout | Dart `createMockPhoto`, `MockLayout` (`pdfA4`, `photo`) |
| abgeglichen / nicht abgeglichen | `checked` / `unchecked` | `verification.status`; not the review by the user (`reviewedAt`) |
| bestätigt / unbestätigt | `confirmed` / `unconfirmed` | |
| korrigiert und bestätigt / korrigiert und unbestätigt | `corrected_confirmed` / `corrected_unconfirmed` | |
| Grund (warum nicht abgeglichen) | reason | |
| Übereinstimmung in Prozent | match percent | `matchPercent` |
| Prüfquelle | source: `pdf_text` (text layer), `ocr`, `text` (text import), `mixed` (entry only), `model` (field only, since 2026-12-12: not in the original, but a second reading model read the same) | `Source` |
| Programme mit Version und Sprache (Anzeige) | engine | `OCRResult.Engine` |
| Rastern (PDF-Seite → Bild) | render | `poppler.RenderPage` |
| Bild für OCR aufbereiten (einlesen, aufrichten, Größe anpassen, als RGB-PNG an das OCR-Programm) | prepare image | `ocr.PrepareImage`, `ocr.ImageOptions`, `DefaultImageOptions` |
| Auflösung, die Tesseract mitgeteilt wird | dpi | `tesseract.DPI` (300, `--dpi`) |
| Ausrichtung (EXIF bei JPEG, Drehung in der HEIC-Datei) | orientation | `ocr.Orientation`, `exifOrientation` |
| Hochskalieren kleiner Bilder vor OCR | upscale | `ImageOptions.MinLongSide`, `DefaultMinLongSide`; `cmd/ocrcheck -upscale` |
| Verkleinern großer Bilder vor OCR | downscale | `ImageOptions.MaxLongSide`, `DefaultMaxLongSide`; `cmd/ocrcheck -downscale` |
| Bild zu groß zum Einlesen (Pixelzahl) | image too large | `ImageOptions.MaxPixels`, `ocr.ErrImageTooLarge`, reason `image_too_large` |
| echtes Handyfoto eines Demo-Dokuments auf Papier | phone photo of paper, suffix `_paper` | `demo/phone/`, `cmd/ocrcheck -extra`, kind `Phone photo of paper (real)` |
| echtes Handyfoto eines Demo-Dokuments auf dem Bildschirm | phone photo of a screen, suffix `_phone` | `demo/phone/`, kind `Phone photo of a screen (real)` |

### API (entry JSON)

| Field | Values |
|---|---|
| `verification.status` | `checked`, `unchecked` |
| `verification.reason` | `null`, `ocr_unavailable`, `ocr_failed`, `unsupported_file_type`, `too_many_pages`, `image_too_large`, `no_text`, `not_run` |
| `verification.source` | `pdf_text`, `ocr`, `text`, `mixed`, `null` |
| `verification.fields[].source` | `pdf_text`, `ocr`, `text`, `model`, `null` |
| `verification.engine`, `checkedAt`, `confirmed`, `corrected`, `total`, `matchPercent` | |
| `verification.fields[].status` | `confirmed`, `unconfirmed`, `corrected_confirmed`, `corrected_unconfirmed` |
| `verification.fields[].field` | `documentDate`, `issuer`, `facts.<id>` |
| `verification.fields[].confidence` / `locations` | |
| location in a file | `page`, `x`, `y`, `width`, `height` (fractions of the page) |
| location in a text import | `start`, `end` (code point offsets in `fullText`) |

### Backend

| German | English |
|---|---|
| collection mit den gelesenen Wörtern (Textebene oder OCR) | `ocr` (`_id` = entry ID; `engine`, `pages`, `words`; `more`: the words of the further readings, since 2026-12-30, missing if the file was read once) |
| entry field in MongoDB | `verification` (missing in old entries → `unchecked`/`not_run`) |
| Prüfung suchte jeden Wert nur in der Zeile seines Namens (since 2026-12-03) | `verification.nameRowRule` (BSON only, see [Background uploads](#background-uploads-2026-12-03)) |
| gängige Verlesung einer Einheit durch die OCR („Hg/l“ für „µg/l“; since 2026-12-30) | misread unit; `core.ocrUnit`, `readUnit`, `readsUnit` |
| Form einer Einheit, in der ähnliche Striche gleich sind (since 2026-12-30) | unit shape; `core.unitShape`, `looksLikeUnit` |
| Definition einer Art von Einträgen (since 2026-12-30) | definition, a file in `backend/internal/core/catalog/<module>/`; `core.Kind`, `core.Field`; all of them: catalog, `core.Kinds`, `core.KindOf` |
| Einstellungen eines Moduls für die Prüfung (Einheiten, Schreibweisen, Referenzwörter; since 2026-12-30) | check settings; `core.checkSettings`, `check_settings` in `area.json` |
| Messwert mit seinen Namen und den Einheiten, die er üblicherweise hat (since 2027-01-01) | usual units; `core.usualValue` in `usual_units.json` of the module, `core.forName`, `usualAt` |
| Prüfung einer Art von Einträgen an erfundenen Dokumenten (since 2026-12-30) | exam of a kind; without a model: free exam, `cmd/kindcheck`, `TestExam`; with one: reading exam, `cmd/readcheck` |
| Text, aus dem ein Testdokument entsteht, mit markierten richtigen Antworten (since 2026-12-30) | case, a file in `backend/testdata/kinds/cases/<module>/<kind>/`; `kinddoc.Case`; a marked answer: detail, `kinddoc.Detail` |
| Aussehen eines Testdokuments (since 2026-12-30) | look: `clean`, `scan`, `photo`, `note` (`looks` in a case); how it is printed: `ruled`, `dotted`, `leaders` (`print`) |
| Anteil, den eine Art in der Prüfung mindestens erreicht (since 2026-12-30) | `reached` in `cmd/kindcheck` (tests); may only go up |
| Einheit, die nicht in der Zeile ihres Werts gefunden wurde, und was dort steht (since 2026-12-30) | missed unit; `core.MissedUnit`, `core.MissedUnits`; `cmd/ocrcheck -units` (stores nothing) |
| Prüfung des erkannten Werts, aufbewahrt, solange eine Korrektur ohne die gelesenen Wörter nicht geprüft werden konnte (since 2026-12-16) | `verification.fields[].recognized` (BSON only, omitempty; not in the API response); Go `core.FieldCheck.Recognized`, `core.VerifyWithoutWords` |
| Messung der OCR-Qualität, Prüfung nachtragen | `cmd/ocrcheck` (`-write`, `-values`, `-out`, `-demo`, `-upscale`, `-downscale`, `-extra`) |
| alle Einträge neu prüfen | recheck | `cmd/ocrcheck -recheck` (stores only with `-write`) |
| Prüfung nachtragen (Service) | verifier | `service.Verifier`, `Check`, `Save`, `NeedsCheck` |
| Messergebnisse | `docs/ocr/` |
| OCR wählen / ausschalten | env `OCR_ENGINE` (`tesseract`, `none`) |
| Sprachpaket für Tesseract | env `TESSERACT_LANG` (default `deu`) |
| Sprachpaket der zweiten Lesung, das genauere Modell (since 2026-12-30) | env `TESSERACT_SECOND_LANG` (e.g. `deu_best`; default: `TESSERACT_LANG`) |

## Speech (transcription)

Added 2026-11-12. Spoken notes become text: the app uploads a recording,
the backend returns only the recognized text (nothing is stored), the
user checks and edits it, and the app then sends it through the normal
text import (docs/API.md, 3.9).

| German | English | Go / Dart type |
|---|---|---|
| Spracherkennung | speech recognition | package `internal/speech` |
| Transkription, transkribieren | transcription, transcribe | `speech.Transcriber`, `Transcribe`; endpoint `POST /transcriptions` |
| Aufnahme | recording | form field `audio` |
| erkannter Text | text | `text`, `core.Transcript` |
| Dauer der Aufnahme | duration | `durationSeconds` |
| Sprachhinweis (welche Sprache die Erkennung erwarten soll; nie eine Übersetzung) | language hint | `language` (response); from `Accept-Language` (`core.LanguageOf`), without the header `de` |
| Abschnitt der Erkennung (mit Start und Ende) | segment | `core.Segment` |
| Umwandeln in 16 kHz mono PCM | convert | `speech.Converter` (ffmpeg) |
| Spracherkennungsprogramm (whisper.cpp) | engine | `speech.Engine`, `Recognize` |
| Spracherkennung durch das Sprachmodell | LLM engine | `SPEECH_ENGINE=gemini` (since 2026-11-20); `llm.AudioTranscriber`, `TranscribeAudio`; package `internal/speech/llmengine` |
| Ablauf Umwandeln → Prüfen → Erkennen → Bereinigen | pipeline | `speech.Pipeline` |
| Sprachaktivitätserkennung | voice activity detection (VAD) | whisper.cpp `--vad` (Silero) |
| hörbarer Anteil (Pegelprüfung) | speech seconds | `core.SpeechSeconds` |
| keine Sprache, Stille | no speech | `NO_SPEECH`, `speech.ErrNoSpeech` |
| zu lange Aufnahme | too long | `AUDIO_TOO_LONG`, `speech.ErrTooLong`, `core.MaxAudioSeconds` (300) |
| erfundener Satz der Erkennung | hallucination | `core.CleanTranscript` |
| Fachwortliste (Prompt für Whisper) | vocabulary | `whisper.Vocabulary`, `whisper.VocabularyTerms`; form field `prompt`; `cmd/speechcheck -vocabulary=false` measures without it. German on purpose: sample text, not an instruction |
| Schlüsselbegriff (Messung) | key term | `cmd/speechcheck`, compared with `core.TextContains` |
| Wortfehlerrate (Messung) | word error rate (WER) | `core.WordErrorRate` |
| Audioformat erkennen | detect audio type | `core.DetectAudioType`, `core.CheckAudio` |
| Aufnahmegerät (Schnittstelle der App) | voice recorder | Dart `VoiceRecorder`; `app/lib/platform/voice_recorder.dart` |
| Aufnahme mit dem Paket `record` | plugin voice recorder | Dart `PluginVoiceRecorder` |
| fertige Aufnahme einer Sprachnotiz (App) | recording | Dart `Recording` |
| Ordner der Aufnahmen, Aufräumen (App) | recording files | Dart `RecordingFiles` |
| Aufnahme nicht möglich (App) | recorder exception | Dart `RecorderException`, shown as `RECORDING_FAILED` |
| Ergebnis der Transkription (App) | transcript | Dart `Transcript`; `app/lib/model/transcript.dart` |
| Zahlen und Einheiten im erkannten Text markieren | quantity highlight | Dart `QuantityHighlightController`; `app/lib/widgets/quantity_highlight.dart` |
| erkannten Text an der Cursorposition einfügen (App) | insert transcript | Dart `insertTranscript`; `app/lib/screens/voice_note_view.dart` |

| Item | Value |
|---|---|
| allowed MIME types | `audio/mp4`, `audio/3gpp`, `audio/amr`, `audio/wav`, `audio/ogg`, `audio/webm`, `audio/mpeg`, `audio/flac` |
| response fields | `text`, `durationSeconds`, `language` (the language hint used, from `Accept-Language`; without the header `de`), `engine` |
| status field | `speech`: `ok`, `unavailable`, `off` |
| env | `SPEECH_ENGINE` (`whisper` default, `gemini`, `none`), `WHISPER_URL` (default `http://127.0.0.1:8178`) |
| start script | `backend/scripts/whisper-server.sh` / `.ps1` (`download` fetches and verifies the models; without it: start, warm up with `scripts/warmup.wav`, start again after a crash); its env: `WHISPER_MODEL_DIR`, `WHISPER_PORT`, `WHISPER_SERVER` (Windows) |
| local server | `whisper-server` (whisper.cpp), model `ggml-large-v3-turbo.bin`, VAD model `ggml-silero-*.bin` |
| measurement | `cmd/speechcheck`, results in `docs/speech/`, reference texts in `demo/speech/` |

### App checklist (speech)

| What | Note |
|---|---|
| Recording | package `record`, `AudioEncoder.aacLc` (M4A), mono, 16 kHz, about 32 kbit/s |
| Permissions | iOS `NSMicrophoneUsageDescription` in `Info.plist`; Android `RECORD_AUDIO` |
| Upload | `POST /transcriptions`, form field `audio`, timeout at least 130 s |
| Result | show `text` editable; save only on confirmation via `POST /entries` with `text` |
| Microphone button | hide or disable when `/status` says `speech` is not `ok` |
| Clean up | delete the local recording after the transcription |
| New codes | `AUDIO_TOO_LONG`, `NO_SPEECH` (constants in `api/api_exception.dart`) |

## Accounts and login

Added 2026-11-18. Every user has an account and logs in with username and
password; every request except `/status` and the login carries a token
(docs/API.md, section 1 "Login and tokens" and 3.10–3.15). Accounts are
created by an administrator with `cmd/users`; there is no registration
through the API.

| German | English | Go type / field |
|---|---|---|
| Benutzer, Nutzer, Konto | user, account | `core.User`; collection `users` |
| Sitzung (Anmeldung auf einem Gerät) | session | `core.Session`; collection `sessions` |
| Benutzername | username | `username` (3–32 characters, `a-z` and `0-9`, stored lowercase) |
| Anzeigename | display name | `displayName` |
| Passwort-Hash (bcrypt) | password hash | `passwordHash` (never in the API, never in the log) |
| Rolle: Nutzer, Administrator | role: `user`, `admin` | `core.Role` (`core.RoleUser`, `core.RoleAdmin`); `role` |
| Passwort muss geändert werden | must change password | `mustChangePassword` |
| gesperrt (Konto) | disabled | `disabled` |
| Version der Einwilligung | consent version | `consentVersion` |
| Zeitpunkt der Einwilligung | consent at | `consentAt` |
| Einwilligung | consent | `PUT /me/consent`, field `version`; `Accounts.RecordConsent` |
| Zugangsschlüssel nach dem Login | token | `token`; `auth.NewToken` |
| Hash des Tokens (SHA-256, hex) | token hash | `tokenHash`; `auth.HashToken` |
| Ablaufzeitpunkt | expires at | `expiresAt` |
| Anlegezeitpunkt | created at | `createdAt` |
| Protokoll der Verwaltungsaktionen | audit log | collection `auditLog` |
| wer `cmd/users` ausführt (Betriebssystem-Nutzer und Rechner) | operator | `operator` (`"<os user>@<host>"`) |
| betroffener Benutzername | target username | `targetUsername` |
| Anmelden / Abmelden | log in / log out (nouns: login / logout) | `POST /auth/login`, `POST /auth/logout` |
| eigenes Konto | the logged-in user ("me") | `GET /me`, `PATCH /me`; `auth.UserFrom` (user from the request context) |
| Startpasswort | start password | generated by `cmd/users`; the account has `mustChangePassword: true` |
| Passwort ändern: bisheriges, neues Passwort | change the password: current password, new password | `POST /me/password`; `currentPassword`, `newPassword` |
| Fehlversuch | failed attempt | |
| Sperre nach Fehlversuchen, Wartezeit | lockout, retry after | `auth.Limiter`; header `Retry-After`, `details.retryAfterSeconds` |
| Passwort-Version (zählt jedes neue Passwort) | password version | `passwordVersion` on `users` and `sessions` (missing = 0); `core.User.AcceptsSession` |
| Sitzung, die das Passwort zuletzt geändert hat | password session | `passwordSessionId` on `users`; stays logged in after the change |
| vertrauenswürdiger Proxy (z. B. Caddy) | trusted proxy | env `TRUSTED_PROXIES` |
| IP-Adresse des Clients | client IP | `auth.ClientIP` |
| Daten pro Nutzer, Eigentümer eines Eintrags | per-user data, owner | `userId` (ObjectId) on `entries`, `chunks`, `ocr`, `metadata.userId` on `originals.files`; Go `core.Entry.UserID` |
| fehlender Nutzer (Programmierfehler) | no user | `core.ErrNoUser` |
| Altdaten ohne Eigentümer | orphaned data (orphans) | documents without `userId`; visible to nobody |
| Altdaten einem Konto zuordnen | assign orphans | `cmd/users assign-orphans`; `store.AssignOrphans` |
| Tageslimit | daily limit | `core.LimitKind` (`uploads`, `questions`, `transcriptions`), `core.LimitReachedError`; `429 LIMIT_REACHED`, `details.limit` |
| Verbrauch, Zähler pro Tag | usage | collection `usage`; `service.Usage`, `store.IncrementUsage` |
| Kalendertag (Europe/Vienna) | day | `day` (`YYYY-MM-DD`); `core.UsageDay` |
| Art des Limits (Feld im Zähler) | kind | `kind` (same values as `details.limit`) |
| Suchindex wird neu gebaut | search index updating | `core.ErrSearchUpdating`; `503 MODEL_UNAVAILABLE` |

| Item | Value |
|---|---|
| login request | `username`, `password` |
| login response | `token`, `expiresAt`, `mustChangePassword`, `user` (`id`, `username`, `displayName`, `consentVersion`) |
| `GET /me` and `PATCH /me` response | `id`, `username`, `displayName`, `mustChangePassword`, `consentVersion`, `timeZone` |
| `PATCH /me` request | `displayName`, `timeZone` |
| `POST /me/password` request | `currentPassword`, `newPassword` |
| `PUT /me/consent` request | `version` |
| headers | `Authorization: Bearer <token>`, `WWW-Authenticate: Bearer`, `Retry-After`, `Cache-Control: no-store` (login); `Accept-Language` on every request (since 2026-12-09, see "Language of a request") |
| error codes | `WRONG_PASSWORD`, `WEAK_PASSWORD`, `INVALID_CREDENTIALS`, `UNAUTHORIZED`, `PASSWORD_CHANGE_REQUIRED`, `TOO_MANY_ATTEMPTS`, `LIMIT_REACHED` |
| `details.limit` values | `uploads`, `questions`, `transcriptions` |
| `users` fields | `_id`, `username`, `displayName`, `passwordHash`, `role`, `mustChangePassword`, `disabled`, `createdAt`, `consentVersion`, `consentAt`; since 2026-12-22 `passwordVersion` and `passwordSessionId`, both missing until the first new password |
| `sessions` fields | `_id`, `tokenHash`, `userId`, `createdAt`, `expiresAt` (the token itself is never stored); since 2026-12-22 `passwordVersion`, missing = 0 |
| `auditLog` fields | `_id`, `time`, `action`, `targetUsername`, `operator` (never passwords or tokens) |
| `auditLog.action` values | `add`, `reset_password`, `disable`, `enable`, `revoke_sessions`, `revoke_all_sessions`, `list`, `delete`, `assign_orphans` |
| `usage` fields | `_id`, `userId`, `day`, `kind`, `count`, `expiresAt` |
| env | `TRUSTED_PROXIES` (default empty: the client IP is the address of the connection; behind Caddy on the same machine `127.0.0.1,::1`); `LIMIT_UPLOADS_PER_DAY` (0), `LIMIT_QUESTIONS_PER_DAY` (60), `LIMIT_TRANSCRIPTIONS_PER_DAY` (30); `0` = off |

### Commands (cmd/users)

| Command | Flags | Note |
|---|---|---|
| `add` | `--username`, `--display-name`, `--role` (`user` default, `admin`), `--password-stdin` | `user`: generated start password (12 characters), `mustChangePassword: true`; `admin`: generated password (24 characters), `mustChangePassword: false` |
| `add-batch` | `--prefix`, `--count` | e.g. `--prefix tester --count 10` creates `tester01` … `tester10` |
| `reset-password` | `--username`, `--password-stdin` | new password like `add`; also ends all sessions of older passwords |
| `disable`, `enable` | `--username` | `disable` also ends all sessions |
| `revoke-sessions` | `--username` or `--all` | |
| `list` | – | never shows hashes; column `entries` with the number of entries |
| `delete` | `--username` | disables the account first, then deletes its sessions, all its data (routines and their logs, entries, chunks, OCR words, originals, usage) and the account; stop the backend before it |
| `assign-orphans` | `--username` | gives every entry, chunk, OCR document and original without an owner to this account; can be run again |

`--password-stdin` reads the password from standard input. A password is
never accepted as a command argument, so it does not end up in the shell
history.

### App (login)

Added 2026-11-18. Names in the app (`app/lib/`), all app-internal. Display
texts are quoted in German as they appear in today's app; the English
wording is in [UI terms](#ui-terms-2026-12-04).

| German | English | Dart type / file |
|---|---|---|
| Anmeldung, Sitzung der App | session | `SessionController`, `SessionScope`; `session/session_controller.dart` |
| Zustand der Sitzung | session phase | `SessionPhase` (`loading`, `offline`, `signedOut`, `mustChangePassword`, `needsConsent`, `ready`) |
| gespeicherte Anmeldung (Token und Ablauf) | stored session | `StoredSession`; `session/session_store.dart` |
| sicherer Speicher für das Token | session store | `SessionStore`, `SecureSessionStore` (flutter_secure_storage) |
| zentrale Stelle für 401 und 403 | guarded API client | `GuardedApiClient`; `session/guarded_api_client.dart` |
| lokale Daten (temporäre Dateien, Bild-Cache) | local data | `LocalData`, `PluginLocalData`; `session/local_data.dart` |
| Generation (neuer Schlüssel der MaterialApp) | generation | `SessionController.generation` |
| angemeldeter Nutzer | user | `User`; `model/user.dart` |
| Antwort des Logins | login result | `LoginResult`; `model/user.dart` |
| Token setzen | use token | `ApiClient.useToken` |
| Anmelden (Bildschirm) | login screen | `LoginScreen`; „Anmelden“ |
| Eigenes Passwort festlegen / Passwort ändern | change password screen | `ChangePasswordScreen(mandatory: …)` |
| Einwilligung, Hinweis zum Datenschutz | consent screen | `ConsentScreen(readOnly: …)`; „Bevor du startest“, „Zustimmen“, „Nicht jetzt“ |
| Text und Version der Einwilligung | consent text, consent version | `consentParagraphs`, `consentLeadIn`, `consentContactEmail`, `consentVersion` (`"2026-12-12"`, names the second reading model; before `"2026-12-09"`, `"2026-11-26"`, `"2026-11-23"`, `"2026-11-18"`); `session/consent_text.dart`; the texts are `consentTitle` and `consentP1` to `consentP7` in the ARB files |
| Einstellungen | settings screen | `SettingsScreen`; „Einstellungen“, `largeButtonIconSize` (36, shared with „Übersicht“; `widgets/navigation.dart`) |
| Passwortfeld mit Augen-Symbol | password field | `PasswordField`; `widgets/password_field.dart` |
| Passwortregeln der App | password rules | `checkNewPassword`, `NewPasswordProblem` (`currentMissing`, `tooShort`, `tooLong`, `sameAsCurrent`, `mismatch`), `minPasswordLength` (10), `maxPasswordBytes` (72); `session/password_rules.dart`; the text is `newPasswordProblemText`; `l10n/error_texts.dart` |
| Wartezeit in Minuten | wait hint | `waitHint` („Bitte warte etwa 1 Minute.“ / „… 3 Minuten.“) |
| Hinweis nach Ende der Sitzung | session notice | `SessionNotice` (`relogin`), `SessionController.notice`; `loginNoticeRelogin` in the ARB files („Bitte melde dich erneut an.“) |
| Meldung nach Passwortwechsel | password changed message | `passwordChanged` in the ARB files („Passwort geändert. Andere Geräte wurden abgemeldet.“) |
| Anzeigename prüfen | valid display name | `isValidDisplayName`, `maxDisplayNameLength` (50) |
| Testkonten des Mocks | mock accounts | `tester01` / `MockApiClient.mockStartPassword`, `admin` / `MockApiClient.mockAdminPassword` |
| Auslöser Tageslimit im Mock | limit trigger | `limitreached` in file name, text, question or recording name |

## Routines (2026-11-23)

docs/API.md 3.16–3.29, section 2 "Routine suggestions", `timeZone` in
3.12/3.13. A routine is like an alarm clock for something done regularly;
its occurrences are reminded locally by the app, and logs record what was
done.

Two stages. **Stage 1 is binding since 2026-11-23** (implemented in the
backend). **Stage 2 is proposed** (not built): the routine suggestions:
`routineSuggestions`, `quote`, `timeStated`, `takenDate`, `takenTime`, the
routine key, confirm and reject, `ROUTINE_SUGGESTION_NOT_FOUND`,
`details.suggestionId`, `source: entry`, the index `user_entry`. Everything
else below is stage 1.

| German | English | Go / Dart type, field | Display text in the app |
|---|---|---|---|
| Routine / Routinen | routine / routines | `core.Routine`; Dart `Routine`; collection `routines` | „Routine“, „Routinen“, „Neue Routine“ |
| Zeitplan | schedule | `core.Schedule`; `schedule` | „Rhythmus“ |
| Häufigkeit | frequency: `hourly`, `daily`, `weekly` | `core.Frequency`; `schedule.frequency` | „stündlich“, „täglich“, „wöchentlich“ |
| Intervall (alle N Stunden, Tage, Wochen) | interval | `interval` | „alle 2 Stunden“, „jeden 2. Tag“, „jede 2. Woche“ |
| Uhrzeiten | times (`HH:MM`) | `times` | „Uhrzeiten“ |
| Wochentage | weekdays: `mon`, `tue`, `wed`, `thu`, `fri`, `sat`, `sun` | `weekdays` | „Mo“, „Di“, „Mi“, „Do“, „Fr“, „Sa“, „So“ |
| Zeitfenster (stündlich) | window start, window end | `windowStart`, `windowEnd` | „von 08:00 bis 20:00“ |
| Startdatum, Enddatum | start date, end date | `startDate`, `endDate` | „Beginn“, „Ende“ |
| Wecker (einer Routine) | alarm | `alarm` (Boolean; since 2026-12-24) | „Wecker“, „Mit Wecker“ |
| klingeln, ein Klingeln (höchstens 1 Minute) | ring | app only | |
| in 10 Minuten noch einmal | snooze | app only | „In 10 Minuten“ |
| Probealarm | test alarm | app only | „Probealarm“ |
| Zielmenge pro Termin, Einheit | amount, unit | `amount`, `unit` | „Menge“, „Einheit“ |
| Termin (geplanter Zeitpunkt) | occurrence | `core.Occurrence`; Dart `Occurrence` | „Termin“ |
| fällig um | due at | `dueAt` (RFC 3339, UTC) | |
| Ortsdatum und Ortszeit eines Termins | date, time | `date`, `time` (in the user's time zone) | |
| Status eines Termins | `open`, `done`, `skipped`, `paused` | `status` | „offen“, „erledigt“, „ausgelassen“, „pausiert“ |
| Verlaufseintrag (never just „Eintrag“: that is a document) | log (routine log) | `core.RoutineLog`; Dart `RoutineLog`; collection `routineLogs` | „Verlaufseintrag“; the list „Verlauf“ |
| erledigt / ausgelassen | `done` / `skipped` | `status` | „erledigt“ / „ausgelassen“ |
| Zeitpunkt der Erledigung | taken at | `takenAt` (RFC 3339, UTC) | |
| tatsächliche Menge | amount | `amount` | |
| Herkunft eines Verlaufseintrags | source: `manual`, `notification`, `entry` | `source` (not the `sources` of an answer, not the verification `source`) | |
| Eintrag, aus dem ein Verlaufseintrag stammt | entry ID | `entryId` | |
| Ortsschlüssel eines Termins (nur MongoDB) | local due key | `dueLocal` (`YYYY-MM-DDTHH:MM`) | |
| Pause, pausieren, fortsetzen | pause, pause, resume | `pauses` (`from`, `until`); `POST …/pause`, `POST …/resume` | „Pausieren“, „Fortsetzen“, „pausiert bis …“ |
| Status einer Routine | `upcoming`, `active`, `paused`, `ended` | `status` | „geplant“, „aktiv“, „pausiert“, „beendet“ |
| Fortschritt: heute, Woche, Zeitraum | progress: `today`, `week`, `period` | `progress` | „heute 1 von 2“, „Woche 5 von 7“, „Tag 6 von 14“ |
| erledigt, ausgelassen, fällig (Zähler) | `done`, `skipped`, `due` | | |
| erledigte Menge, Zielmenge gesamt | amount done, amount target | `amountDone`, `amountTarget` | „heute 1.250 von 3.250 ml“ |
| Tag des Zeitraums, Zahl der Tage | day, days | `day`, `days` (only in `period`) | |
| Routinenvorschlag (am Eintrag) | routine suggestion | `routineSuggestions`; `core.RoutineSuggestion`; IDs `s1`, `s2`, … | „Vorschlag“ |
| Zitat (Grundlage eines Vorschlags) | quote | `quote` | |
| Uhrzeit im Text genannt | time stated | `timeStated` | „Uhrzeit nicht genannt“ |
| Datum und Uhrzeit laut Text (only in the model's answer) | taken date, taken time | `takenDate`, `takenTime` | |
| Kurzschlüssel einer Routine im Prompt | routine key | `r1`, `r2`, … | |
| bestätigen / ablehnen | confirm / reject | `POST …/confirm`, `DELETE …/routine-suggestions/{suggestionId}` | „Übernehmen“, „Ablehnen“ |
| Zuordnung eines Vorschlags zum Termin | assignment | | |
| Erinnerung (lokal in der App) | reminder | | „Erinnerung“; buttons „Ja“, „Nein“, „Andere Menge“ |
| Zeitzone des Nutzers | time zone | `timeZone` (IANA name, default `Europe/Vienna`) on the user and on each log | |

| Item | Value |
|---|---|
| routine fields | `id`, `module`, `name`, `amount`, `unit`, `schedule`, `startDate`, `endDate`, `alarm`, `status`, `pauses`, `createdAt`, `progress` |
| `schedule` fields | `frequency`, `interval`, `times`, `weekdays`, `windowStart`, `windowEnd` |
| occurrence fields | `routineId`, `dueAt`, `date`, `time`, `status`, `logId` |
| log fields | `id`, `routineId`, `dueAt`, `takenAt`, `status`, `amount`, `source`, `entryId`, `timeZone`, `createdAt` |
| suggestion fields | `id`, `routineId`, `amount`, `takenAt`, `timeStated`, `quote` |
| progress fields | `done`, `skipped`, `due`, `amountDone`, `amountTarget`; in `period` also `day`, `days` |
| list responses | `routines` + `count`; `occurrences` + `count` + `from` + `to`; `logs` + `count` |
| request fields | pause: `until`; log: `status`, `source`, `dueAt`, `takenAt`, `amount`; confirm: `amount`, `takenAt`, `dueAt`; `PATCH /me`: `timeZone` |
| query parameters | `module`, `from`, `to` |
| error codes | `ROUTINE_NOT_FOUND`, `ROUTINE_LOG_NOT_FOUND`, `ROUTINE_SUGGESTION_NOT_FOUND`, `ROUTINE_LOG_EXISTS`, `ROUTINE_NAME_TAKEN`, `ROUTINE_LIMIT_REACHED` |
| `details` keys | `routineId`, `logId`, `suggestionId`, `max`; `limit`: `routines`, `pauses`, `logs` |
| app packages | `flutter_local_notifications` 23.0.4 (reminders), `flutter_timezone` 5.1.1 (IANA name of the phone; `DateTime.timeZoneName` only gives abbreviations), `timezone` 0.11.2 (zone database for the mock and for planning in UTC) |
| backend, internal only | `core.Date` (plain date, days since 1970-01-01), `core.ClockTime` (minutes after midnight), `core.RoutineView` (routine with status and progress), `core.ParameterError` (`INVALID_PARAMETER`), `core.CheckTimeZone`, `core.UserTimeZone`, `core.DayStart`; `service.Routines`; test package `internal/routinetest`; test cases `backend/internal/core/testdata/routine_occurrences.json` |

### App (routines)

Added 2026-11-27; the rows for „Übersicht“, the status icon and the dialog
„Uhrzeit“ were added 2026-12-02. Names in the app (`app/lib/`), all
app-internal. Display texts are quoted in German as they appear in today's
app; the English wording is in [UI terms](#ui-terms-2026-12-04).

| German | English | Dart type / file |
|---|---|---|
| Reiter einer Modul-Shell | module page | `ModulePage` (`timeline`, `routines`, `upload`, `questions`, `series`); `screens/module_shell.dart` |
| Knopf „Übersicht“ (zurück zu den Bereichen) und Titelleiste der Modul-Seiten | modules button, module app bar | `ModulesButton`, `moduleAppBar`; „Übersicht“; `largeButtonIconSize` (36, also „Einstellungen“), `largeButtonHeight` (52), `largeButtonToolbarHeight` (72); `FixedTitle` (title with a fixed text, also on other pages); `widgets/navigation.dart` |
| Platz für das Status-Symbol einer Zeile der Zeitleiste | status icon | as large as the „Symbolgröße“ (24, 32 or 40; until 2026-12-03 the constant `statusIconSize` = 24), key `status-<entryId>`; `screens/timeline_screen.dart` |
| Reiter „Routinen“ | routines screen | `RoutinesScreen`; „Routinen“, „Heute“, „Weitere Routinen“, „Neue Routine“, „Noch keine Routinen“ |
| Formular einer Routine | routine form screen | `RoutineFormScreen`; „Neue Routine“, „Routine bearbeiten“, „Speichern“ |
| Dialog „Uhrzeit“ (Stunde und Minute eintippen) | time input dialog | `TimeInputDialog`, `showTimeInput` (returns `"HH:MM"` or `null`); „Uhrzeit“, „Stunde“, „Minute“, „00 bis 23“, „00 bis 59“, „fehlt“, „Abbrechen“, „OK“; two digits of a valid hour, or a single 3 to 9, move on to the minutes; `widgets/time_input_dialog.dart` |
| Detailseite einer Routine | routine detail screen | `RoutineDetailScreen`; „Fortschritt“, „Termine heute“, „Nächste Termine“, „Verlauf“, „Aktionen“, „Zusätzlich eintragen“ |
| Termin eintragen (Blatt) | occurrence sheet | `OccurrenceSheet`, `showOccurrenceSheet`; „Termin: 08:00“, „Ja, erledigt“, „Nein, ausgelassen“, „Menge speichern“ |
| Termin eintragen (Anfrage) und Ergebnis | log an occurrence, log result | `logOccurrence`, `LogResult` (`409 ROUTINE_LOG_EXISTS` = already logged, shown as information); `routines/log_occurrence.dart` (no Flutter UI; used by the screens and the reminder buttons in the background) |
| Meldung unten, mit „Rückgängig“ | routine snack bar | `showRoutineSnackBar`, `undoSnackBarDuration` (8 s); `screens/routine_actions.dart` |
| Vorschläge für die Einheit | unit suggestions | `unitSuggestions` („Stück“, „ml“, „g“, „mg“, „Tropfen“, in the app's language); `screens/routine_form_screen.dart` |
| größtes Intervall pro Häufigkeit | max intervals | `maxIntervals` |
| Texte zu Routinen | routine texts | in the app's language since i18n PR 4 (2026-12-08; before: `model/routine_texts.dart`, German only). Sentences in `l10n/routine_texts.dart`: `describeSchedule` („täglich um 08:00“), `describeRoutinePlan`, `amountWithUnit` („2 Stück“), `progressToday` and `progressWeek` („heute 1 von 2“, „Woche 5 von 7“; before: `countText`), `amountToday` and `amountWeek` („heute 1.250 von 3.250 ml“; before: `amountText`), `periodDayText` („Tag 6 von 14“), `occurrenceWhen`, `weekdayDate` („Fr, 27.11.“). Status and interval in `l10n/routine_labels.dart`: `intervalLabel` („jede Stunde“, „jeden 3. Tag“), `RoutineStatus.label` and `OccurrenceStatus.label` (extensions `RoutineStatusLabel`, `OccurrenceStatusLabel`) |
| Sprachregeln | language rules | `joinList` („a, b und c“), `unitFor` („1 Tablette“, „2 Tabletten“), `capitalize`; `l10n/language_rules.dart` |
| Zahlen und Wochentage in der Sprache der App | formats | `formatLocalizedAmount` („1.250“, „0,5“; before: `formatAmount`), `formatPlainAmount` (without a thousands separator), `parseLocalizedAmount` (before: `parseAmount`), `formatWeekdayShort` („Mo“; before: `weekdayLabels`), `formatDateAndTime` (a plain date with the time of a timestamp, „23.11.2026, 09:46“: a text without a date in the timeline), `formatPercent` („83 %“ with a no-break space, en „83%“: the verification); `l10n/formats.dart` |
| Feld für eine Menge | amount field | `AmountField`, `AmountController` (`amount`, `problem`, `reading`: „= 1500 ml“), `AmountProblem` (`notANumber`, `outOfRange`), `maxAmount` (100,000); `widgets/amount_field.dart` |
| Zeitzone des Handys | device time zone | `DeviceTimeZone`, `PluginDeviceTimeZone` (flutter_timezone; other names for UTC such as `GMT`, which the backend refuses, become `UTC` via `normalizeUtcAlias`); `platform/device_time_zone.dart`; `SessionController.updateTimeZone` |
| Abgleich von Zeitzone und Erinnerungen | routine sync | `RoutineSync`, `RoutineSyncScope`; `reminders/routine_sync.dart`; `refresh`, `changed` (a routine or a log has changed), `clear`, `pendingTap` (a tap on a reminder not yet handled), `dataChanged` (the tab reloads), `texts` (the app's texts in the language of now) |
| Erinnerungen (Schnittstelle zum Paket) | reminders | `Reminders`, `PluginReminders`, `ReminderPermission` (`granted`, `denied`), `inTurn` (steps on the phone one after the other); `platform/reminders.dart` |
| Erinnerungsplan | reminder plan | `planReminders`, `PlannedReminder`, `maxPlannedReminders` (60 occurrences), `staysPlanned` (one that is due but held back by Android stays), `ringLateAtMost` (1 hour), `reminderLateAtMost` (12 hours); `reminders/reminder_plan.dart` |
| Erinnerungen nach einem Neustart oder Update der App | boot receiver | `ReminderBootReceiver` (Android, Kotlin; in place of the one of the package), `withoutOldReminders` |
| Klingeln und stille Erinnerung eines Weckers | rings and silent reminder of an alarm | `ReminderKind` (`normal`, `ring`, `silent`), `alarmReminders`, `ringTimes`, `ringDuration`, `silentAfter`, `maxRepeatedAlarms` (21), `snoozeDuration`; `planDueAlarms` (what is still to come of an alarm that is due); `keepOneReminder`, `makeWayForNext`, `stopRinging`, `snoozeAlarm` in `reminders/alarm_rings.dart`; `ringEnded` (background) |
| Darf der Wecker klingeln? | alarm state | `AlarmState` (`ready`, `notAllowed`, `channelOff`), `Reminders.alarmState`, `requestAlarms` |
| Weckton und Kanal des Weckers | alarm tone, alarm channel | `alarmTone` (`routine_alarm` and `content://settings/system/alarm_alert`, only changed together), `alarmChannel`, `ringDetails`, `silentDetails` |
| Probealarm | test alarm | `testAlarm`, `testAlarmId` (2), `testAlarmDelay` |
| Erinnerung am 6. Tag, die App zu öffnen | reminder to open the app | `openAppAt`, `planOpenApp`, `openAppReminderId` (3), `openAppAfter`, `openAppWithin`, `openAppDetails` |
| geplante, angezeigte Erinnerung | pending, shown reminder | `PendingReminder`, `ShownReminder` |
| neu planen vom Server | replan reminders | `replanReminders` (loads, plans, applies; used by `RoutineSync` and the reminder buttons in the background); `reminders/replan_reminders.dart`; `ModuleCatalog.activeIds` |
| Erinnerung für heute (nur Debug) | reminder for today | `reminderForToday`, `RoutineSync.showNextNow`; „Nächste Erinnerung jetzt zeigen“, „Heute ist kein Termin mehr offen.“ |
| ID und Inhalt einer Erinnerung | reminder ID, occurrence key, payload | `reminderId` (31-bit FNV-1a), `occurrenceKey` (`"<routineId>\|<dueAt>"`), `reminderIdsOf` (the four IDs of an occurrence), `reminderPayload` (`{"m": module, "r": routineId, "d": dueAt}`, no name; for an alarm also `"k"`: `ring` or `silent`, `"t"`: when it is planned for if not `dueAt`, `"s"`: `snoozedTo`, the new start after „In 10 Minuten“, `"q"`: `quiet`, answered without network) |
| Antippen einer Erinnerung oder eines Knopfs | reminder tap | `ReminderTap` |
| Knöpfe der Erinnerung | reminder actions | `reminderActionDone` (`done`, „Ja“), `reminderActionSkipped` (`skipped`, „Nein“), `reminderActionAmount` (`amount`, „Andere Menge“), `reminderActionSnooze` (`snooze`, „In 10 Minuten“) |
| Knöpfe im Hintergrund | reminder button in the background | `reminderButtonInBackground` (entry point of the isolate), `logInBackground` (with the app's language), `logFromReminderButton`, `reminderPortName` (`lifelog_reminder_logged`); `reminders/reminder_action.dart` |
| Kanal der Erinnerungen (Android) | notification channel | `reminderChannel`, `reminderChannelId` (`routine_reminders`, never changes), „Erinnerungen an Routinen“ (in the app's language); icon `ic_stat_lifelog`; `platform/reminders.dart` |
| Aussehen und Knöpfe einer Erinnerung | reminder details | `reminderDetails`; `platform/reminders.dart` |
| Kategorien der Knöpfe (iOS) | notification categories | `reminderCategories`: `routine_reminder` („Ja“, „Nein“), `routine_reminder_amount` (also „Andere Menge“) |
| Hinweis ohne Erlaubnis | reminders off notice, alarm notice | `ReminderNotice` (`screens/reminder_notice.dart`): „Erinnerungen sind ausgeschaltet. Du kannst Routinen trotzdem eintragen.“, „Einschalten“; „Der Wecker darf nicht klingeln. …“, „Erlauben“; „Der Wecker ist in den Einstellungen des Handys ausgeschaltet. …“, „Einstellungen öffnen“ |
| Frage nach der Erlaubnis | permission question | „Erinnerungen“, „Damit Lifelog dich an deine Routinen erinnern kann, braucht es die Erlaubnis für Mitteilungen.“, „Später“, „Weiter“ |
| Routinen im Mock | mock routines | `MockRoutines`, `expandSchedule`, `addSamples` („Vitamin D“, „Blutdruck messen“, „Wasser“); `api/mock/mock_routines.dart`; `ensureTimeZones`, `isAcceptedTimeZone`, `locationOrNull`; `api/mock/mock_time_zones.dart` |

## Background uploads (2026-12-03)

docs/API.md section 2 "Processing status and review", 3.1 "In the
background", 3.2, 3.30, 3.31. Plan item E (meeting of 2026-11-30). Built
in the backend and in the app; the Go and Dart names below are those in the
code.

| German | English | Go / Dart type, field | Display text in the app |
|---|---|---|---|
| Hochladen im Hintergrund | background upload | form field `mode=background` (default `wait`); Go `service.Upload.Background`, `service.TextUpload.Background`; `202 Accepted` | |
| Eintrag annehmen (Datei und Eintrag `processing` speichern) | accept | Go `Uploader.accept` (internal) | |
| Verarbeitungsstatus eines Eintrags (never just „Status“ in code: `verification.status` exists) | entry status: `processing`, `ready`, `failed` | Go `core.EntryStatus` (`EntryProcessing`, `EntryReady`, `EntryFailed`); Dart `EntryStatus` (`.processing`, `.ready`, `.failed`); `status` | „Wird verarbeitet“, –, „Fehlgeschlagen“ |
| Fehler beim Lesen (am Eintrag) | entry error | `error` (`code`, `message`); Go `core.EntryError` (`EntryErrorUnreadable`, `EntryErrorExtractionFailed`, `EntryErrorModelUnavailable`, `EntryErrorInternal`, the same texts as a synchronous upload); Dart `EntryError` | the German `message`; since 2026-12-04 the app's own text per `code` |
| fehlender Status = gelesen (Einträge vor 2026-12-02) | status or ready | Go `core.StatusOrReady` | |
| welche Einträge die Zeitleiste zeigt | list status | query `status=ready` / `all`; Go `core.ListStatus` (`ListReady`, `ListAll`), `core.ParseListStatus` | |
| Eintrag noch nicht gelesen bzw. nicht fehlgeschlagen (409) | entry not ready / not failed | Go `core.EntryNotReadyError`, `core.EntryNotFailedError` (field `Status` → `details.status`) | |
| Wert nur in der Zeile seines Namens gesucht (Prüfregel, Plan-Punkt F) | name row rule | Go `core.Verification.NameRowRule`; BSON `verification.nameRowRule` (omitempty, missing = `false`; not in the API response) | |
| Warteschlange, Verarbeitung im Backend | queue, worker | `service.UploadWorker` (`NewUploadWorker`, `Run`), `service.MaxAttempts` (3), `service.WorkerPoll` (30 s); store `ClaimNextEntry` (the only store function across users), `CompleteEntry`, `FailEntry`, for an entry that is read again `RereadEntry`, `ReplaceReading`, `RestoreEntry` (`store/queue.go`); BSON `queuedAt`, `attempts`, `lockedUntil` | |
| erneut verarbeiten | retry | `POST /entries/{id}/retry`; Go `Uploader.Retry`, store `RetryEntry`, api `Retrier` | „Erneut versuchen“ |
| Eintrag noch nicht gelesen / nicht fehlgeschlagen (Fehlercodes) | entry not ready / not failed | `409 ENTRY_NOT_READY`, `409 ENTRY_NOT_FAILED`; Go `api.CodeEntryNotReady`, `api.CodeEntryNotFailed` | „Dieser Eintrag wird noch verarbeitet.“, „Dieser Eintrag konnte nicht verarbeitet werden.“, „Dieser Eintrag muss nicht erneut verarbeitet werden.“ |
| Prüfung nötig | needs review | `needsReview`; Go `core.NeedsReview` (computed on every read; `core.EntrySummary.NeedsReview` for the short form); Dart `needsReview`, `needsOpenReview` | „Bitte prüfen“ |
| Grund, warum eine Prüfung nötig ist | review reason | `reviewReasons[]` (`reason`, `field`; full entry only): `not_checked`, `not_found`, `read_differently`, `more_values`, `no_second_reading`, `older_check`, `nothing_recognized`; Go `core.ReviewReason`, `core.ReviewReasons` (the one place for the rules), constants `core.ReviewNotChecked` …; Dart `ReviewReason`, `ReviewReasonKind` (plus `unknown`), `Entry.reviewReasons` (`null` from an older backend), `Entry.isReadDifferently`, `reviewReasonTexts` and `reviewRequestText` (`screens/verification_view.dart`) | the lines and sentences under [UI terms](#ui-terms-2026-12-04), ARB keys `reviewReason…`, `verificationReadDifferentlyLabel` |
| als geprüft markieren, Zeitpunkt der Prüfung | review, reviewed at | `PUT /entries/{id}/review`; `reviewedAt`; Go `Corrector.Review`, store `MarkReviewed`, api `Reviewer` | „Geprüft“ |
| Status-Symbol in der Zeitleiste | status icon | size from the „Symbolgröße“ (24, 32 or 40 dp; also in the entry screen and the review series since 2026-12-03); Dart `EntryStatusIcon`, `EntryStatusKind` (`.processing`, `.failed`, `.review`, `.ok`), `statusFailedColor`, `statusReviewColor`, `statusOkColor` (`widgets/status_icon.dart`); orange (!) and red (X) in a filled circle (something to do), „In Ordnung“ only a small muted green check without a circle (`okCheckRatio` 2/3 of the space, contrast at least 3:1 to every surface; since 2026-12-03), Ladekreis (with „Animationen entfernen“ a still hourglass) | screen reader texts „In Ordnung“, „Bitte prüfen“, „Fehlgeschlagen“, „Wird verarbeitet“ |
| Symbolgröße (Einstellung) | icon size | Dart `IconSize` (`.normal` 24, `.large` 32, `.extraLarge` 40; the check of „In Ordnung“ two thirds), `DisplaySettings`, `DisplaySettingsScope` (above the MaterialApp, a change applies at once), `DisplaySettingsStore`, `FileDisplaySettingsStore` (`display_settings.json` in the application support folder, per device, kept after logout); `settings/display_settings.dart`; in the entry screen key `entryStatus` (app bar, read entries) | „Symbolgröße“, „Normal“, „Groß“, „Sehr groß“ |
| alle offenen Prüfungen nacheinander | review all, review series | Dart `ReviewSeriesScreen`, `ReviewSeriesResult` (`screens/review_series_screen.dart`; `message(l)`, ARB key `reviewSeriesResult`); `EntryScreen.series` | „Alle prüfen (n)“, „2 von 5“, „Überspringen“, „Geprüft“, „3 geprüft, 2 übersprungen.“ |
| Fortschritt mehrerer Uploads | upload progress | `UploadQueue.total`, `.finished`, `.sent` | „3 von 12 gesendet“ (since 2026-12-03, Dylan; was „verarbeitet“: the queue only sends, the server reads later) |
| Gruppe der nicht fertigen Einträge | not ready group | `model/timeline_groups.dart`: entries with `statusKnown` and a status other than `ready`, at the top for both sorts; title from the ARB key `timelineGroupNotReady` (before: `notReadyTitle`), the group without a date `timelineGroupNoDate` (before: `noDateTitle`) | „Noch nicht fertig“ |
| Status bekannt (das alte Backend sendet keinen) | status known | Dart `EntrySummary.statusKnown` (`false` if `status` is missing or unknown; then no icon); `isProcessing`, `isFailed`, `needsOpenReview` (= status known, `ready`, `needsReview` and no `reviewedAt`) | |
| Titel eines Eintrags | entry title | Dart `entryTitle(catalog, entry)`: type name, without a type `fileName`, otherwise „Dokument“; shown by `EntryTitleText`, a file name by `FileNameText` (`breakableFileName`: a zero-width space after „_“, „-“ and „.“, the semantics label without it) | |
| App: Liste, erneut verarbeiten, prüfen | app client | Dart `ListStatus` (`.ready`, `.all`), `ApiClient.listEntries(status:)`, `upload(background:)`, `retryEntry`, `reviewEntry`; `ErrorCode.entryNotReady`, `ErrorCode.entryNotFailed`; `ApiException.entryStatus` (reads `details.status`) | |
| alle fehlgeschlagenen erneut verarbeiten | retry all | (timeline, from 2 failed entries; the daily limit stops it, `ENTRY_NOT_FAILED` is skipped) | „Alle erneut versuchen (n)“, „2 Einträge werden erneut verarbeitet.“ |
| Abfragen, solange etwas gelesen wird | polling | Dart `pollPauses` (5, 10, 20, 30 s; only in the foreground); the entry view asks every 5 s | „Wird verarbeitet“, „Das Lesen dauert etwa 20 bis 60 Sekunden. Du kannst die App schließen.“, „Wird erneut verarbeitet.“, „Als geprüft markiert.“ |
| gewählte Datei (Bild oder PDF) | picked file | Dart `PickedFile` (`name`, `path`, `length()`, `readAsBytes()`; read late), `ChosenFile`; `FileChooser.pickImages`, `FileChooser.pickPdfs` (several at once) | „Bilder auswählen“, „PDFs auswählen“, „Bilder werden vorbereitet …“ |
| Auswahlliste vor dem Hochladen | selection list | (`screens/upload_screen.dart`; from `longBatch` = 50 files a hint how long it takes) | „Hochladen (n)“, „Weiteres Foto“, „Bilder hinzufügen“, „PDFs hinzufügen“, „Datei entfernen“, „Auswahl verwerfen“ |
| Warteschlange auf dem Handy | upload queue | Dart `UploadQueue` (`uploads/upload_queue.dart`; one file per POST with `mode=background`), `QueueItem`, `QueueNotice` (`QueueNoticeKind.duplicate`, `.notPossible`, `.listLost`; since i18n PR 6 with a `QueueNoticeReason` instead of a stored German sentence: `fileMissing`, `tooLarge`, `notStored`, `rejected` (with the server's `error`), `duplicate`, `duplicateProcessing`, `duplicateFailed`, `listLost` (the number of files instead of a name); the kind follows from the reason, `textIn(l)` builds the line in the app's language), `QueuePause` (`QueuePauseReason.limit`, `.connection`), `UploadQueue.onLegacySingleUpload` (an older backend answered `201` without `status` for a single file: it opens for review as before) | „schon vorhanden“, „nicht möglich“, „Datei nicht mehr vorhanden“, „schon hochgeladen“, „schon hochgeladen, fehlgeschlagen – in der Zeitleiste erneut versuchen“, „schon hochgeladen, wird noch verarbeitet“, „Keine Verbindung zum Server. Die übrigen Dateien warten, bis du es erneut versuchst.“, „Bitte prüfe die neuen Einträge in der Zeitleiste.“, „Zur Zeitleiste“ |
| Ablage der Warteschlange | queue storage | Dart `QueueStorage`, `FileQueueStorage` (folder `upload_queue/` with `queue.json`), `QueueBase` (`.applicationSupport`, `.applicationCache`), `queueBaseDirectory` (iOS: cache, not in the iCloud backup; Android: application support) | |

## Values over time (2026-12-10)

docs/API.md 3.32. Plan item G (after the meeting of 2026-11-30). The names
below are those in the code.

| German | English | Go / Dart type, field | Display text in the app |
|---|---|---|---|
| Werte im Verlauf | values over time | `GET /series`; Dart `ApiClient.listSeries`, `SeriesScreen`, `ModulePage.series` | tab „Werte“, page „Werte im Verlauf“ |
| Reihe (ein Wert in einer Einheit über die Zeit) | series | Go `core.Series`, `core.BuildSeries`, `core.MinSeriesPoints` (2); Dart `Series`; `key`, `name`, `unit`, `points` | – |
| Punkt einer Reihe (ein Wert aus einem Dokument) | point | Go `core.SeriesPoint`; Dart `SeriesPoint`; `entryId`, `factId`, `date`, `value`, `unit`, `reference`, `flag`, `issuer` | – |
| Zahl des Werts, zweite Zahl eines Paars (Blutdruck) | number, second number | `number`, `number2` | – |
| Grenzen des Referenzbereichs, wie gedruckt | low, high | `low`, `high` | „Fläche: Referenzbereich laut dem jeweiligen Befund“ |
| in die Einheit der Reihe umgerechnet | converted | `converted` | „umgerechnet: …“ |
| Seite eines Werts mit Diagramm | series detail screen, chart | Dart `SeriesDetailScreen`, `SeriesChart` | „Nur was in deinen Dokumenten steht, ohne Bewertung.“ |
| verschiedene Namen für denselben Wert | synonyms | Go `core.SeriesSynonyms` | – |

## Second reading model (2026-12-12)

docs/API.md, section 2 "Second reading model". A second model
from another provider reads photos and scanned pages too, and the backend
compares both readings. It also stands in when the first model is
overloaded. The names below are those in the code.

| German | English | Go type, field |
|---|---|---|
| zweites Lesemodell (Claude von Anthropic) | second reading model | package `internal/llm/claude`; `service.Uploader.WithSecondReader`; env `ANTHROPIC_API_KEY` (empty = off), `SECOND_MODEL` (default `claude-sonnet-5-5`) |
| Gegenprobe (beide Modelle lesen, die Werte werden verglichen) | cross-check | `core.CrossCheck`, `core.CompareReadings`; `verification.crossCheck` (BSON only, not in the API response) |
| von beiden Modellen gleich gelesen | read the same by two models | `verification.fields[].source`: `model` (`core.SourceModel`) |
| Einspringen, wenn das erste Modell überlastet ist | stand-in | `service.Uploader` (reads the whole document, also a PDF) |
| Einwilligung, ab der es Dokumente lesen darf | consent for the second model | env `SECOND_MODEL_CONSENT` (default and earliest value `2026-12-12`); `service.Uploader.RequireConsent` |
| Vergleich der Lesemodelle | model comparison | `cmd/readcheck` (`-dir`, `-models`, `-pair`, `-series`, `-out`, `-readings`), results in `docs/ocr/` |

# Lifelog REST API (prototype)

Status: 2027-01-02 · Version `v1`
(Changes: see [section 5](#5-changes))

This document defines the interface between the Flutter app (`app/`) and the
Go backend (`backend/`). Both sides build against this contract. Changes to
the API are made here first.

Everything in it is implemented in the backend, except what is marked
"(proposal, stage 2)" or "(proposal, 2026-12-26)" and what
[section 4](#4-open-points) lists as open. Stage 2 are the routine
suggestions on entries
([section 2](#routine-suggestions-proposal-stage-2), 3.28, 3.29). The
proposal of 2026-12-26 are the kinds of entries and their fields
([section 2](#kinds-rows-and-own-dates-proposal-2026-12-26) and its
[check](#values-with-a-field), 3.30); what of it
is built says the note in section 2.

The larger parts that came after the first version:

- accounts, per-user data and daily limits (2026-11-18): section 1,
  3.10–3.15
- routines (stage 1, 2026-11-23; the app since 2026-11-27) with an alarm
  (2026-12-24): [3.16](#316-routines-overview-and-data-model)–3.27
- uploads in the background, with a processing status and a review mark on
  every entry (2026-12-03): [section 2](#processing-status-and-review),
  [3.1](#in-the-background), 3.2, 3.30, 3.31
- the app's language in `Accept-Language`, and a reason code for every field
  error (2026-12-04 and 2026-12-09):
  [language of a request](#language-of-a-request),
  [reasons for field errors](#reasons-for-field-errors)
- values over time (2026-12-10): [3.32](#332-values-over-time)
- a second reading model for photos and scans (2026-12-12):
  [section 2](#processing-status-and-review)

All examples contain synthetic data only.

---

## 1. Principles

### Basics

- Base path: `/api/v1`
- Requests and responses are JSON in UTF-8
  (`Content-Type: application/json; charset=utf-8`). Exceptions are the
  upload (`multipart/form-data`), fetching the original file (binary data)
  and the responses without a body (deleting, logout, password change).
- Field names are English and follow [GLOSSARY.md](GLOSSARY.md) and the data
  model in `CLAUDE.md`.
- Entry IDs are MongoDB ObjectIds as a 24-character hex string,
  e.g. `"6727a1f3c2b4e5d6f7a8b9c0"`.
- Every request except `GET /status` and `POST /auth/login` needs a token,
  see [login and tokens](#login-and-tokens).

### Login and tokens

Since 2026-11-18. Every user has an account and logs in with username and
password ([3.10](#310-log-in)). Accounts are created by an administrator
with `backend/cmd/users`; there is no registration through the API. A new
account has a start password and `mustChangePassword: true`.

- All endpoints except `GET /status` and `POST /auth/login` need the header
  `Authorization: Bearer <token>`. The scheme `Bearer` is case-insensitive.
- Without a valid token the backend answers `401 UNAUTHORIZED`: the token
  is missing, unknown or expired, the account is disabled, or a new
  password has ended the token. The response has the header
  `WWW-Authenticate: Bearer`. This also applies to unknown paths: without a
  token, everything except the two public endpoints is closed.
- While `mustChangePassword` is `true`, only `GET /me`, `POST /me/password`
  and `POST /auth/logout` work. Every other endpoint answers
  `403 PASSWORD_CHANGE_REQUIRED`.
- Order of the checks: first the token (`401`), then the password change
  (`403`), then the checks of the endpoint itself. Every endpoint except
  the two public ones can therefore also answer `401` and `403`; the error
  tables of the endpoints do not repeat this.
- The token is an opaque string of 43 characters; the app does not
  interpret it. It is valid for 180 days from the login (`expiresAt`; since
  2026-12-25, before 30 days) and is not extended by using it. After that,
  or after any `401`, the app asks for a new login.
- The client gets the token exactly once, in the login response. The
  backend stores only its SHA-256 hash, never the token itself. The app
  keeps the token like a password. On the server on the internet, requests
  go only over HTTPS.
- Every login creates its own token (one per device). Logout ends only the
  token of this device ([3.11](#311-log-out)); a password change ends all
  other tokens of the account ([3.14](#314-change-the-password)).
- The backend never returns a password or a password hash, and never logs
  a password, a token or the `Authorization` header.

### Per-user data

Since 2026-11-18 every entry belongs to the user who uploaded it, together
with its original file, its chunks and the words read from the original.

- Each user only sees their own entries: timeline ([3.2](#32-list-entries-for-the-timeline)),
  entry ([3.3](#33-get-an-entry)), original file ([3.4](#34-get-the-original-file)),
  correction ([3.5](#35-correct-recognized-values)) and delete
  ([3.7](#37-delete-an-entry)). An entry of another user answers
  `404 ENTRY_NOT_FOUND`, exactly like an entry that does not exist, so the
  response does not reveal that it exists.
- Questions ([3.6](#36-ask-a-question)) only search the user's own
  documents: the vector search filters by user and module, and the answer
  only cites the user's own entries.
- `409 DUPLICATE` only applies within the user's own account. The unique
  index is `(userId, file.sha256)`, so a duplicate never reveals that another
  user has the same file; another user uploading the same file gets `201`.
- Admins (role `admin`) have no additional rights through the API, also no
  access to entries of other users.
- Since 2026-11-23 routines and their logs are separated the same way
  ([3.16](#316-routines-overview-and-data-model)): a routine or log of
  another user answers `404 ROUTINE_NOT_FOUND` or
  `404 ROUTINE_LOG_NOT_FOUND`, exactly like one that does not exist.
  (Proposal, stage 2) A routine suggestion on another user's entry answers
  `404 ENTRY_NOT_FOUND`; the model only ever gets the user's own routines.

### Daily limits

Since 2026-11-18. Each user may make a limited number of costly requests
per calendar day (time zone Europe/Vienna, the day starts at 00:00 local
time):

| Limit (`details.limit`) | Requests | Default | Environment variable |
|---|---|---|---|
| `uploads` | `POST /entries` (file and text), `POST /entries/{id}/retry` | 0 (off; since 2026-12-03, before 30) | `LIMIT_UPLOADS_PER_DAY` |
| `questions` | `POST /questions` | 60 | `LIMIT_QUESTIONS_PER_DAY` |
| `transcriptions` | `POST /transcriptions` | 30 | `LIMIT_TRANSCRIPTIONS_PER_DAY` |

- A request counts once it is accepted: after its input has been checked
  and before the backend calls the vision LLM, the language or embedding
  model, or the speech recognition. Whether it succeeds afterwards does not
  matter; the limit protects the model budget. A request refused by its
  input checks (e.g. `400`, `413`, `415`) does not count, nor does an upload
  refused as `409 DUPLICATE`, because a duplicate costs no model call.
- Exception (since 2026-11-28): if the request then fails with
  `503 MODEL_UNAVAILABLE` because the model or the speech recognition could
  not be reached (overloaded provider, timeout), it is given back: the
  counter goes down by one again. An overload at the provider is not the
  user's fault and costs no model budget. Other failures stay counted, also
  an invalid model response (the model worked). The refund is made on the
  counter of the current day and never takes it below 0; if it fails (e.g.
  the database is unreachable), the request simply stays counted.
- When the limit is reached, the backend answers `429 LIMIT_REACHED` and
  calls no model:

  ```json
  {
    "error": {
      "code": "LIMIT_REACHED",
      "message": "Du hast dein Tageslimit erreicht. Morgen geht es weiter.",
      "details": { "limit": "questions" }
    }
  }
  ```

- The counters are stored in the database, so a restart of the backend
  does not reset them. Admins have the same limits.
- `0` switches a limit off (since 2026-12-03): the backend counts nothing
  for it and never answers `LIMIT_REACHED` for it. That is the default of
  `uploads` ([meeting of 2026-11-30](meetings/2026-11-30.md): a user may
  upload all documents at once, with no limit per batch or per day).
  Duplicate detection, the single worker ([3.1](#in-the-background)) and the
  spend cap of the Gemini account protect the budget. `questions` and
  `transcriptions` keep 60 and 30.

### Modules

Every entry belongs to exactly one module (field `module`), e.g. `health`.
Upload, list and question accept an optional `module`. If it is missing,
`health` applies.

In the prototype the backend only knows `health`. Any other value is an
error (`400`, see the individual endpoints). Further modules (planned in the
app: `nutrition`, `recipes`, `sport`) only become valid once their types are
defined.

### Dates and times

| Field | Format | Example | Note |
|---|---|---|---|
| `documentDate` | `YYYY-MM-DD` | `"2026-10-14"` | Plain date without time and without time zone. `null` if the vision LLM recognizes no date in a file. A text import always has one: without a date in the text, the day of the import in Europe/Vienna, marked by `documentDateSource: "import"` (since 2026-11-23, see 3.1). |
| `importedAt` | RFC 3339, UTC | `"2026-11-03T18:42:07Z"` | Set by the backend on upload. Always present. |
| `correctedAt` (correction) | RFC 3339, UTC | `"2026-11-03T19:05:31Z"` | Set by the backend when correcting. |

Why a plain date for `documentDate`? A report from 14 October should always
appear on 14 October. A timestamp could shift by one day depending on the
device's time zone.

### Language of a request

The app is multilingual (since 2026-12-09). It sends its
language with every request in the standard header `Accept-Language`,
e.g. `Accept-Language: de` or `Accept-Language: en`.

What the language controls:

- the language of the answer to a question and of the fixed sentence for
  "nothing found" ([3.6](#36-ask-a-question)),
- the language hint for the transcription ([3.9](#39-transcribe-a-recording)),
- the names in [3.33](#333-kinds-and-their-fields) (since 2027-01-01).

What it does not control: `message` in errors (see
[error format](#error-format)), the codes (error codes, reason codes,
module and type codes), document content (full texts, values, units,
quotes) and stored data. Nothing stored is ever translated, and the same
request in two languages stores the same entry.

Fallbacks:

- No header → `de`. Older APKs send none and expect German.
- A language the backend does not support → `en`.
- Only the base language counts: `de-AT` → `de`, `en-GB` → `en`. With a
  list (`de-AT,de;q=0.9,en;q=0.8`) the first supported base language wins.

The backend evaluates the header since 2026-12-09 at one place
(`api.LanguageFrom`, put into the context of every request). The supported
languages are `de` and `en`. Without the header everything stays German,
exactly as before (see
[section 4](#language-and-translation)).

### Error format

Every error has the same structure. The app evaluates `code`. `details` is
optional and depends on the code.

The app shows its own text for every `code`, in the language of the app
(since 2026-12-09). `message` is a German text; the app shows it only when
its language is German, for a code it does not know or where the backend has
several texts for one code. `message` stays German as long as older APKs,
which show it directly, are in use; `Accept-Language` does not change it.

```json
{
  "error": {
    "code": "ENTRY_NOT_FOUND",
    "message": "Diesen Eintrag gibt es nicht.",
    "details": {}
  }
}
```

Since 2026-12-04 a field error (`400 INVALID_REQUEST` with
`details.field`, and `400 WEAK_PASSWORD`) also names the broken rule in
`details.reason`, a code from a closed list, and the limit in
`details.min` or `details.max` where there is one
([reasons for field errors](#reasons-for-field-errors)).
With `field` and `reason` the app can show an exact text in every
language:

```json
{
  "error": {
    "code": "INVALID_REQUEST",
    "message": "Der Name muss 1 bis 60 Zeichen lang sein.",
    "details": { "field": "name", "reason": "too_long", "max": 60, "value": "…" }
  }
}
```

### All error codes

| HTTP | Code | When |
|---|---|---|
| 400 | `INVALID_REQUEST` | JSON not readable, required field missing, wrong format, unknown field, unknown `module`, upload with both `file` and `text`, `displayName` not 1–50 characters; since 2026-11-23 also an unknown `timeZone` (3.13) and a broken rule for routines or logs (3.16–3.27). (Since 2026-12-04) With `details.field` also `details.reason` ([reasons for field errors](#reasons-for-field-errors)) |
| 400 | `INVALID_PARAMETER` | Unknown value for a query parameter |
| 400 | `INVALID_ID` | ID is not a valid ObjectId |
| 400 | `FILE_MISSING` | Upload without `file` and without `text`, or the content is empty; transcription without `audio` |
| 400 | `FIELD_NOT_CORRECTABLE` | Correction of a field that is not (yet) correctable, e.g. `fullText`; since 2027-01-01 also removing a recognized value ([3.5](#kinds-own-dates-and-added-values)) |
| 400 | `QUESTION_MISSING` | Question missing or only whitespace |
| 400 | `QUESTION_TOO_LONG` | Question longer than 500 characters |
| 400 | `WRONG_PASSWORD` | Password change: `currentPassword` is wrong (since 2026-11-18), or the password was replaced while the change was running (since 2026-12-22, see [3.14](#314-change-the-password)). `message`: „Das bisherige Passwort stimmt nicht.“ |
| 400 | `WEAK_PASSWORD` | Password change: the new password has fewer than 10 characters, more than 72 bytes, or equals the current one (since 2026-11-18). `message` e.g.: „Das neue Passwort muss mindestens 10 Zeichen lang sein.“ (Since 2026-12-04) `details.field`: `newPassword`, `details.reason`: `too_short` (`details.min`: `10`), `too_long` (`details.max`: `72`) or `no_change` (see [3.14](#314-change-the-password)) |
| 401 | `INVALID_CREDENTIALS` | Login: unknown username, wrong password or disabled account, always with the same message (since 2026-11-18). `message`: „Benutzername oder Passwort stimmt nicht.“ |
| 401 | `UNAUTHORIZED` | Token missing, unknown, expired or ended by a new password, or account disabled (since 2026-11-18). `message`: „Bitte melde dich an.“ |
| 403 | `PASSWORD_CHANGE_REQUIRED` | `mustChangePassword` is `true` and the endpoint is not `GET /me`, `POST /me/password` or `POST /auth/logout` (since 2026-11-18). `message`: „Bitte ändere zuerst dein Startpasswort.“ |
| 404 | `NOT_FOUND` | (since 2026-12-22) No endpoint has this path. `message`: „Diese Adresse gibt es nicht.“ |
| 404 | `ENTRY_NOT_FOUND` | No entry with this ID, or it belongs to another user (see [per-user data](#per-user-data)) |
| 404 | `FACT_NOT_FOUND` | Correction refers to an unknown fact ID |
| 404 | `ROUTINE_NOT_FOUND` | (since 2026-11-23) No routine with this ID, or it belongs to another user. `message`: „Diese Routine gibt es nicht.“ |
| 404 | `ROUTINE_LOG_NOT_FOUND` | (since 2026-11-23) No log with this ID in this routine, or it belongs to another user. `message`: „Diesen Verlaufseintrag gibt es nicht.“ |
| 404 | `ROUTINE_SUGGESTION_NOT_FOUND` | (proposal, stage 2) No suggestion with this ID on the entry, e.g. already confirmed or rejected; `details.suggestionId`. `message`: „Diesen Vorschlag gibt es nicht mehr.“ |
| 405 | `METHOD_NOT_ALLOWED` | (since 2026-12-22) The path exists, but not with this method; the header `Allow` names the possible ones. `message`: „Diese Methode ist hier nicht möglich.“ |
| 409 | `DUPLICATE` | Exactly this file (or, on the same day, exactly this text) was already uploaded by the same user |
| 409 | `ROUTINE_LOG_EXISTS` | (since 2026-11-23) The occurrence already has a log; `details.logId`. `message`: „Dieser Termin ist schon eingetragen.“ |
| 409 | `ROUTINE_NAME_TAKEN` | (since 2026-11-23) The user already has a routine with this name in the module; `details.routineId`. `message`: „Eine Routine mit diesem Namen gibt es schon.“ |
| 409 | `ROUTINE_LIMIT_REACHED` | (since 2026-11-23) Too many routines, pauses or logs (3.16); `details.limit` (`routines`, `pauses`, `logs`) and `details.max`. `message` e.g.: „Du hast schon 50 Routinen. Lösche eine, bevor du eine neue anlegst.“ |
| 409 | `ENTRY_NOT_READY` | (since 2026-12-03) The entry is still being read or reading it failed, so it cannot be corrected or marked as reviewed; `details.status` (`processing` or `failed`). `message`: „Dieser Eintrag wird noch verarbeitet.“ or „Dieser Eintrag konnte nicht verarbeitet werden.“ |
| 409 | `ENTRY_NOT_FAILED` | (since 2026-12-03) Retry of an entry whose reading did not fail; `details.status`: since 2027-01-01 only `processing`, before also `ready` ([3.30](#reading-a-ready-entry-again)). `message`: „Dieser Eintrag muss nicht erneut verarbeitet werden.“ |
| 409 | `ENTRY_HAS_CORRECTIONS` | (since 2027-01-01) Reading a `ready` entry again would lose its corrections and added values ([3.30](#reading-a-ready-entry-again)); `details.count` says how many. `message`: „Beim erneuten Lesen gehen deine Korrekturen verloren.“ An app from before does not know the code: in German it shows this `message`, in another language its general text with the code. |
| 413 | `FILE_TOO_LARGE` | File or recording larger than 10 MB, or text longer than 100,000 characters |
| 413 | `AUDIO_TOO_LONG` | Recording longer than 5 minutes (since 2026-11-12) |
| 415 | `UNSUPPORTED_FILE_TYPE` | Upload: not JPEG, PNG, HEIC, WebP or PDF. Transcription: not one of the audio formats in 3.9 |
| 422 | `UNREADABLE` | The vision LLM recognizes no document in the file, or a recording cannot be decoded |
| 422 | `NO_SPEECH` | No speech in the recording: silence, noise, or shorter than 0.5 s (since 2026-11-12) |
| 429 | `TOO_MANY_ATTEMPTS` | Too many failed attempts at login or password change; header `Retry-After` and `details.retryAfterSeconds` give the wait in seconds (since 2026-11-18). `message`: „Zu viele Fehlversuche. Bitte versuche es in einigen Minuten erneut.“ |
| 429 | `LIMIT_REACHED` | The user has reached a daily limit ([daily limits](#daily-limits)); `details.limit` is `uploads`, `questions` or `transcriptions` (since 2026-11-18). `message`: „Du hast dein Tageslimit erreicht. Morgen geht es weiter.“ |
| 500 | `INTERNAL_ERROR` | Unexpected error in the backend, e.g. database unreachable |
| 502 | `EXTRACTION_FAILED` | The vision LLM returns a response that does not match the expected JSON |
| 503 | `MODEL_UNAVAILABLE` | Language, embedding or speech recognition model does not respond or reports a limit; for questions also while the search index is being rebuilt (since 2026-11-18, see 3.6) |
| 503 | `UPLOAD_TIMEOUT` | (since 2026-12-17) Upload or transcription: the form did not arrive completely within 5 minutes (slow connection). Nothing is stored or counted; send it again. `message`: „Die Übertragung hat zu lange gedauert. Bitte noch einmal versuchen.“ |

### Reasons for field errors

`details.reason` names the rule a field breaks, so that the app can show
an exact text in its own language instead of the German `message`.

- `details.reason` only comes together with `details.field`. An error
  without `field` (e.g. a body that is not a JSON object, an empty body
  `{}`, file and text together) has no `reason`; the app shows one text
  per `code`.
- Every rule has exactly one `reason`. The app builds its text from
  `field` and `reason` (and `min`, `max`).
- The list is closed, but may grow. The app tolerates an unknown `reason`:
  it falls back to one text per field, or else one text per `code`.
- `details.value` (the rejected value) stays as before.
- `details.min` and `details.max` are inclusive limits. An exclusive limit
  (`amount` greater than 0) has no `min`. Unit: characters (Unicode, not
  bytes) for texts, bytes for `newPassword`, a count for lists and form
  fields, years for date fields.
- Cases that share one `message` have reasons of their own (`name`, `unit`,
  `displayName`, `timeZone`, `frequency`, `interval`).

| `reason` | Meaning | `min` / `max` |
|---|---|---|
| `required` | Missing, `null`, or empty after trimming | – |
| `wrong_type` | Wrong JSON type, e.g. a number instead of a string, not a list, not an object, not a whole number; anything but `true` for `remove`, also `false` | – |
| `too_short` | Text shorter than allowed | `min` |
| `too_long` | Text longer than allowed | `max` |
| `too_many` | A list or form field more often than allowed | `max` |
| `out_of_range` | Number or date outside the limits | `min`, `max` where there are any |
| `invalid_format` | A string in the wrong format (date, time, point in time, UTF-8), also a day that does not exist | – |
| `unknown_value` | None of the allowed values (module, type, frequency, weekday, status, source, mode, time zone, occurrence of the routine, field and context of a value) | – |
| `unknown_field` | The field does not exist | – |
| `not_allowed` | The field exists, but not here: read-only, a field of another frequency, an amount for `skipped`, keys of a fact that do not go together, e.g. `field` and `name` | – |
| `duplicate` | A value appears twice in a list | – |
| `before_start` | The range would end before it begins; `details.field` names the field sent (also `startDate` after the stored `endDate`, and `until` of a pause before today) | – |
| `requires_amount` | A unit without an amount | – |
| `control_characters` | The text contains control characters (line break, tab) | – |
| `no_change` | Nothing would change (fact without a change, new password equal to the current one) | – |
| `in_future` | The point in time or the day lies in the future | – |

Rule of thumb: a wrong JSON type is always `wrong_type`, a string in the
wrong format always `invalid_format`. The assignment per endpoint is in
the error tables of 3.1, 3.5, 3.6, 3.9, 3.13, 3.14, 3.15, 3.18, 3.20,
3.21, 3.26 and 3.30 (3.28 as 3.26).

### Important rules

- The app never calls a model directly. All calls to the vision LLM, the
  language model, the embedding model and the speech recognition go through
  the backend.
- Recordings are never stored: `POST /transcriptions` returns only the
  text (3.9).
- The API gives no medical assessments or recommendations. It only returns
  what is in the documents.
- Lists are always an array. An empty list is `[]`, never `null` and never a
  missing field. This applies to `entries`, `facts`, `corrections` and
  `sources`.

---

## 2. Data model: entry

### Full entry

This is how `POST /entries`, `GET /entries/{id}` and `PATCH /entries/{id}`
return an entry:

```json
{
  "id": "6727a1f3c2b4e5d6f7a8b9c0",
  "module": "health",
  "type": "lab_report",
  "documentDate": "2026-10-14",
  "documentDateSource": "document",
  "importedAt": "2026-11-03T18:42:07Z",
  "issuer": "Labor Muster GmbH, Salzburg",
  "fullText": "Labor Muster GmbH\nMusterstraße 1, 5020 Salzburg\n\nLaborbefund vom 14.10.2026\nPatient: Max Mustermann, geb. 01.01.1990\n\nHämoglobin 14,2 g/dl (Ref. 13,5-17,5)\nLeukozyten 6,8 G/l (Ref. 4,0-10,0)\nCRP <0,5 mg/dl (Ref. <0,5)\nBefundart: Blutbild klein",
  "facts": [
    { "id": "f1", "name": "Hämoglobin", "value": "14,2", "unit": "g/dl" },
    { "id": "f2", "name": "Leukozyten", "value": "6,8", "unit": "G/l" },
    { "id": "f3", "name": "CRP", "value": "<0,5", "unit": "mg/dl" },
    { "id": "f4", "name": "Befundart", "value": "Blutbild klein" }
  ],
  "file": {
    "id": "6727a1f3c2b4e5d6f7a8b9c1",
    "fileName": "befund_oktober.pdf",
    "mimeType": "application/pdf",
    "size": 184320,
    "sha256": "3f8a1c0e9b7d2f4a6c5e8b1d0a9f7e3c2b4d6a8f0e1c3b5d7a9f2e4c6b8d0a1f"
  },
  "corrections": [
    {
      "field": "facts.f2.value",
      "recognized": "6,3",
      "corrected": "6,8",
      "correctedAt": "2026-11-03T19:05:31Z"
    }
  ],
  "verification": {
    "status": "checked",
    "reason": null,
    "source": "pdf_text",
    "engine": "pdftotext 26.11.0",
    "checkedAt": "2026-11-03T19:05:31Z",
    "confirmed": 5,
    "corrected": 1,
    "total": 6,
    "matchPercent": 83,
    "fields": [
      { "field": "documentDate", "status": "confirmed", "source": "pdf_text", "confidence": null,
        "locations": [{ "page": 1, "x": 0.2803, "y": 0.1821, "width": 0.1105, "height": 0.0142 }] },
      { "field": "issuer", "status": "confirmed", "source": "pdf_text", "confidence": null,
        "locations": [{ "page": 1, "x": 0.1210, "y": 0.0702, "width": 0.2104, "height": 0.0160 },
                      { "page": 1, "x": 0.3391, "y": 0.0911, "width": 0.0802, "height": 0.0139 }] },
      { "field": "facts.f1", "status": "confirmed", "source": "pdf_text", "confidence": null,
        "locations": [{ "page": 1, "x": 0.3012, "y": 0.2950, "width": 0.1120, "height": 0.0145 }] },
      { "field": "facts.f2", "status": "corrected_confirmed", "source": "pdf_text", "confidence": null,
        "locations": [{ "page": 1, "x": 0.3018, "y": 0.3157, "width": 0.0988, "height": 0.0143 }] },
      { "field": "facts.f3", "status": "unconfirmed", "source": null, "confidence": null, "locations": [] },
      { "field": "facts.f4", "status": "confirmed", "source": "pdf_text", "confidence": null,
        "locations": [{ "page": 1, "x": 0.2590, "y": 0.3571, "width": 0.1702, "height": 0.0151 }] }
    ]
  }
}
```

### Fields

| Field | Type | Note |
|---|---|---|
| `id` | String | ObjectId of the entry |
| `module` | String | Required. Area the entry belongs to, see [modules](#modules). Comes from the upload (field `module`, default `health`), not from the vision LLM. |
| `type` | String | Document type within the module. For `health` one of `doctor_letter`, `lab_report`, `prescription`, `other`. Since 2026-12-03 `null` while `status` is `processing` or `failed`. (Proposal, 2026-12-26: six more values, each once it is switched on, see [kinds](#kinds-rows-and-own-dates-proposal-2026-12-26).) |
| `documentDate` | String or `null` | Date on the document, see section 1 |
| `documentDateSource` | String | Since 2026-11-23. Where `documentDate` comes from: `document` (from the document or the entered text, or there is none) or `import` (a text import named no date, so the backend set the day of the import in Europe/Vienna, see 3.1). Always present, also in the short form. Entries stored before have `document`. The app shows an `import` date with the time of the import, e.g. „23.11.2026 (Importdatum)“. |
| `importedAt` | String | Time of the upload |
| `issuer` | String or `null` | Issuing body. `null` if not recognized |
| `fullText` | String | Text of the document as read by the vision LLM. For a text import, the entered text, unchanged. |
| `facts` | List | Extracted facts, see below |
| `file` | Object | Reference to the original file |
| `corrections` | List | Corrected fields with the originally recognized value |
| `verification` | Object | Check of the recognized values by a second reader (PDF text layer or OCR), see [verification](#verification). Always present. |
| `routineSuggestions` | List | (proposal, stage 2, 2026-11-23) Intakes or activities of the user's routines that the model found in the document, not yet confirmed, see [routine suggestions](#routine-suggestions-proposal-stage-2). Always present, `[]` if there are none. |
| `status` | String | (since 2026-12-03) `processing`, `ready` or `failed`, see [processing status and review](#processing-status-and-review). Not the `status` of `verification`. |
| `error` | Object or `null` | (since 2026-12-03) Why reading failed; for `failed`, since 2027-01-01 also for a `ready` entry whose [new reading](#reading-a-ready-entry-again) failed. |
| `needsReview` | Boolean | (since 2026-12-03) `true` if the user should check the recognized values against the original. Computed by the backend. |
| `reviewReasons` | List | Since 2026-12-22. Why the entry needs a review: items `{ "reason", "field" }`, see [processing status and review](#processing-status-and-review). Always present, `[]` if `needsReview` is `false`. Not in the short form. |
| `reviewedAt` | String or `null` | (since 2026-12-03) When the user marked the entry as checked (RFC 3339, UTC). |

**`facts`**

| Field | Type | Note |
|---|---|---|
| `id` | String | Stable ID within the entry (`f1`, `f2`, …). Assigned by the backend on upload, without gaps even if it drops incomplete facts (see 3.1). Facts are corrected via this ID. |
| `name` | String | Label, e.g. `"Hämoglobin"`. Since 2026-12-26 it also says what the value refers to if that is not blood: `"Kreatinin (Urin)"`, `"Kreatinin (anderes Material)"`. The vision LLM takes this from the document (title, heading, column or row), and the backend puts the label behind the name, always in German. `"(anderes Material)"` only if the document names such a material, e.g. stool, saliva or a swab. No label: a blood value, a document that does not say it, and a name that says it itself (`"Kreatinin im Harn"`). Since 2027-01-01 a value of a field for which the document prints no name has the German name of the field, `"Menge"`, see [kinds](#kinds-rows-and-own-dates-proposal-2026-12-26), rule 4. |
| `value` | String | Always a string, exactly as on the document (`"14,2"`, `"<0,5"`, `"positiv"`). Nothing is lost by converting to numbers. Since 2026-12-25 it can be `""`: the model named the fact but read no value for it. The app then shows „nicht erkannt“; the user can enter the value ([3.5](#35-correct-recognized-values)). |
| `unit` | String, optional | Missing if the document names no unit |
| `flag` | String, optional | The lab's own mark next to the value for "outside the reference range", exactly as printed (`"H"`, `"L"`, `"+"`, `"*"`, `"↑"`; at most 3 characters). Missing if none is printed. Never computed by the backend or the model (no assessment of values). Since 2026-12-03 (plan of 30.11., point H). The app shows it in the values over time ([3.32](#332-values-over-time)): „Vom Labor markiert: H“. Still open: showing it in the entry, as „vom Labor als außerhalb des Referenzbereichs markiert“ with the fixed sentence „Besprich markierte Werte mit deiner Ärztin oder deinem Arzt.“ |
| `reference` | String, optional | Reference range as printed (`"12,0 - 16,0"`, `"< 35"`). Missing if none is printed. |
| `field` | String, optional | Since 2027-01-01. ID of a field of the entry's kind, e.g. `amount`, see [kinds](#kinds-rows-and-own-dates-proposal-2026-12-26). Missing: the value belongs to no field. It is kept and shown as today. |
| `row` | Number, optional | Since 2027-01-01. From 1. Values with the same `row` belong together, e.g. one infusion of a card or one medicine of a plan. Missing if the document has only one. |
| `date` | String, optional | Since 2027-01-01. `YYYY-MM-DD`, only if the document gives this value a date of its own. Missing: `documentDate` counts. |
| `context` | String, optional | Since 2027-01-01, for values read since 2026-12-26. What a laboratory value refers to: `blood`, `urine` or `other`. Missing: the document does not say, or it is no laboratory value. |

**`file`**

| Field | Type | Note |
|---|---|---|
| `id` | String | ID of the stored original file |
| `fileName` | String | Name at upload. For a text import `text.txt`. |
| `mimeType` | String | Detected by the backend from the content, not from the file extension. For a text import `text/plain; charset=utf-8`. |
| `size` | Number | Size in bytes |
| `sha256` | String | SHA-256 hash as a hex string (64 characters), used only to find duplicates: of the file content; for a text import (since 2026-12-25) of the day of the import and the text ([3.1](#31-upload-and-extract-a-file-or-text), step 2), so it is not the hash of the file `text.txt`. |

The file itself is not part of the JSON. The app loads it via
`GET /entries/{id}/file`.

**`corrections`**

| Field | Type | Note |
|---|---|---|
| `field` | String | Path of the corrected field: `type`, `documentDate`, `issuer`, `facts.<id>.value` or `facts.<id>.unit`, since 2027-01-01 also `facts.<id>.context` and `facts.<id>.date` |
| `recognized` | String or `null` | Value originally recognized by the vision LLM. Since 2027-01-01 `null` at `facts.<id>.value` says that a person added the value, [3.5](#kinds-own-dates-and-added-values). A value the model did not read is `""`, not `null`. |
| `corrected` | String or `null` | Current, corrected value |
| `correctedAt` | String | Time of the last correction of this field |

Rules for corrections:

1. The fields of the entry (`documentDate`, `facts[].value` etc.) always
   contain the **current** value. The app does not have to combine anything
   for display.
2. There is at most one item in `corrections` per field. `recognized` is
   always the original value from the vision LLM, even if a field is
   corrected several times. `corrected` and `correctedAt` show the latest
   state.
3. If someone sets a field back to the recognized value, the backend removes
   the item from `corrections`. The field then counts as not corrected.
4. The app sees whether a fact was corrected by checking whether
   `corrections` contains a `field` starting with `facts.<id>.`.

These rules are deterministic and are covered by tests in the backend.

### Verification

The vision LLM can misread or invent a value. A second, independent reader
therefore checks the recognized values. It runs locally in the backend
(open source, no extra model call) and reads the original in one of three
ways:

| Source | Used for | How |
|---|---|---|
| `pdf_text` | PDF pages with a text layer (digitally created PDFs) | Words and positions are read from the PDF itself (`pdftotext -bbox-layout`). Exact, no recognition errors. |
| `ocr` | Photos (JPEG, PNG) and scans: PDF pages without a text layer, or (since 2026-12-30) whose text layer comes from the scanner | The page is rendered as an image (`pdftoppm`) and read with OCR (Tesseract), since 2026-12-30 several times (see below). |
| `text` | Text import | The entered text itself |

A PDF page counts as having a text layer if its text layer contains at
least 20 characters (without whitespace). This is decided per page: a PDF
with a digital first page and a scanned second page uses both sources.

Many scanners put an invisible text layer of their own OCR into the PDF, often
a poor one. Since 2026-12-30 such a page is read by OCR like any scan. The
backend recognizes it by the page itself: pictures cover most of it, and the
words of the text layer are not drawn. A digital page with a picture behind its
text stays `pdf_text`.

**Several readings** (since 2026-12-30): the OCR reads a photo or a scanned page
more than once: first the page as it is, then twice a cleaned one (paper white,
lines level, ruled and dotted lines and filled bars removed). Each reading
misreads something else. The scanner's own text layer is one more reading. A
field counts as found if **one** reading shows it by the rules below, unless the
readings together contradict it (rule 5). `source`, `confidence` and
`locations` are those of the reading that shows the field; `locations` always
refer to the page as it is. So a field of a scanned page can have the source
`pdf_text`: only the scanner's text layer shows it.

For each field the backend looks for the value in the text read this way.
The app can show which values are confirmed, by which source, and jump to
the place in the original.

**`verification`**

| Field | Type | Note |
|---|---|---|
| `status` | String | `checked` or `unchecked` |
| `reason` | String or `null` | Only for `unchecked`, see below. `null` for `checked`. |
| `source` | String or `null` | What was compared against: `pdf_text`, `ocr`, `text`, or `mixed` if the pages of a PDF used both `pdf_text` and `ocr`. `null` for `unchecked`. |
| `engine` | String or `null` | Programs with version (and language for OCR), e.g. `"pdftotext 26.11.0"`, `"tesseract 5.5.4 deu"`, for `mixed` both separated by a comma. Of several readings it names the program of the first one. `null` for a text import and for `unchecked`. |
| `checkedAt` | String or `null` | Time of the last check (RFC 3339, UTC). `null` for `unchecked`. |
| `confirmed` | Number | Number of fields with status `confirmed` or `corrected_confirmed`: their current value was found in the original or, since 2026-12-12, read the same by a second model (`source: model`; how many of them is `fields[]`). `matchPercent` counts them too. |
| `corrected` | Number | Number of fields the user corrected (`corrected_confirmed` and `corrected_unconfirmed`) |
| `total` | Number | Number of checked fields |
| `matchPercent` | Number or `null` | `confirmed / total` in percent, rounded to a whole number. `null` for `unchecked` and when `total` is 0. |
| `fields` | List | One item per checked field. `[]` for `unchecked`. |

**`fields[]`**

| Field | Type | Note |
|---|---|---|
| `field` | String | `documentDate`, `issuer` or `facts.<id>`. Order: date, issuer, facts in the order of `facts`. |
| `status` | String | `confirmed`: found in the original, or (since 2026-12-12, `source: model`) not found but read the same by a second model. `unconfirmed`: not found. `corrected_confirmed`: the user corrected the field, and the corrected value was found in the original. `corrected_unconfirmed`: the user corrected the field, and the corrected value was not found. |
| `source` | String or `null` | How the field was confirmed: `pdf_text`, `ocr` or `text` (the source of the page of the first location), or `model` (since 2026-12-12): not found in the original, but a second reading model read exactly the same value (see below; then `locations` is `[]`; never for a number whose sign the row leaves open, rule 4). `null` if the value was not found. |
| `confidence` | Number or `null` | Lowest OCR confidence (0–100) of the matched words. Only for `source: ocr`; `null` for `pdf_text`, `text` and if the value was not found. |
| `locations` | List | Where the value is in the original, best match first, at most 3. `[]` if the value was not found. |

A location in a **file** (`pdf_text` or `ocr`) is a rectangle on a page:

| Field | Type | Note |
|---|---|---|
| `page` | Number | Page, starting at 1. A photo has one page. |
| `x`, `y` | Number | Top left corner as a fraction of the page width and height (0–1, origin top left) |
| `width`, `height` | Number | Size as a fraction of the page width and height |

Fractions instead of pixels or PDF points, so the location does not depend
on the resolution: the app multiplies them by the size at which it shows the
page or photo. Text layer and OCR give the same kind of rectangle. A value
that spans several lines has one location per line.

For a **photo**, the page is the photo **as it is shown upright**: the
backend applies the rotation stored in the file before OCR (EXIF
orientation in a JPEG, the rotation in a HEIC file), like image viewers do.
An iPhone stores a portrait photo as a landscape image plus "rotate by
90°"; the locations refer to the portrait view. The app must therefore
show the photo with this rotation applied (Flutter's `Image` does this for
JPEG; HEIC is decoded by the platform, which also applies it). The stored
original file is not changed.

A location in a **text import** (`source: text`) is a range in `fullText`:
`{ "start": 37, "end": 47 }`. `start` is inclusive, `end` exclusive, both
counted in Unicode code points (not bytes; in Dart `fullText.runes`).
Punctuation at the edges is not part of the range.

A field confirmed on a photo looks like this:

```json
{ "field": "facts.f1", "status": "confirmed", "source": "ocr", "confidence": 93,
  "locations": [{ "page": 1, "x": 0.3012, "y": 0.2950, "width": 0.1120, "height": 0.0145 }] }
```

Which fields are checked:

- `documentDate` and `issuer`, unless they are `null`.
- Not `documentDate` if `documentDateSource` is `import` (since
  2026-11-23): the backend set the day of the import because the text named
  no date, so it cannot be found in the text. Like a `null` date, it has no
  item in `fields` and does not count in `total`, so the app never shows it
  as "not found".
- Every fact: its `value`, and its `unit` if it has one. A fact with a unit
  only counts as `confirmed` if value and unit are both found. A fact whose
  `value` is `""` (since 2026-12-25) is always `unconfirmed`.

How the backend compares (deterministic, covered by tests; the same for
all three sources):

1. Both sides are normalized: Unicode NFKC, lowercase, uniform dashes and
   quotation marks, punctuation at the edges of a word removed (`<`, `>`,
   `%`, `/`, `+` and `-` stay), a decimal comma between digits counts as a
   point (`14,2` = `14.2`). Whitespace does not count: `14,2 g/dl` matches
   `14,2g/dl`. A match must start and end at word boundaries, so `4` does
   not match inside `14`.
2. `documentDate` is searched in common German forms: `14.10.2026`,
   `14.10.26`, `2026-10-14`, `14/10/2026`, `14. Oktober 2026` (also
   Austrian `Jänner`, abbreviations like `Okt.`), with or without leading
   zeros. For a text import also as the word for it, seen from the day of
   the import in Europe/Vienna (since 2026-11-23): „heute“ for the import
   day, „gestern“ one day before, „vorgestern“ two days before, and the
   weekday („Montag“) for one to seven days before. A note says „gestern“,
   and the language model turns it into the date (3.1); without this rule
   that date would never be found. A text import is also searched for
   the English forms, whatever language the app has (since 2026-12-22):
   the date written with the month as a word and the full year, day before
   or after it (`October 14, 2026`, `Oct. 14 2026`, `14 October 2026`,
   `14th of October 2026`), never a numeric American form (in `10/11/2026`
   nobody knows which number is the month); and seen from the day of the
   import “today”, “yesterday”, “(the) day before yesterday” and the
   weekday (“Monday”) for the same days as in German. Inside the written
   date only a comma before the year, the point of an abbreviated month and
   the point of a day in front of the month count, each directly after the
   word before it; any other mark separates (“in October: 14, 2026 …” is no
   date), and so do a mark in front of the next word (`October 14 ,2026`)
   and a missing space (`October 14,2026`). An English word after “before”
   does not count, so “the day before yesterday” does not confirm
   yesterday's date; only a single `.`, `,`, `;`, `:`, `!` or `?` at the
   end of “before” separates the two. A file is never searched for any of
   these: a document on paper has its own date.
3. `issuer` is confirmed if it appears as a whole (also across line breaks),
   or if each of its comma-separated parts appears somewhere in the document
   (`Labor Muster GmbH, Salzburg`: the name in the letterhead, the city in
   the address).
4. Facts in a file (since 2026-12-03, plan item F, `nameRowRule`): the
   `value` must be the **first result after the fact's `name` in the row
   of the name**. In the tested layouts (the files named below) a
   reference stands after the result or after a label, so a reference
   bound, a range or a number from another row does not confirm the
   fact there; a layout these rules do not cover can still let a
   reference value through. Since 2026-12-17 the result is read from the
   row alone, the same way whatever `value` the fact proposes. After the
   name:
   - The fact's `unit`, letter marks (`H`, `L`, `*`, `!`, arrows) and a
     colon are skipped.
   - A lone dash (`-`, `–`, `—`) is skipped before a number that is no
     bound and starts no range (`LDL-Cholesterin - 104`) and before a word
     that a number or another word follows (`HBs-Antigen – Serum
     negativ`). Otherwise (a single last word, a bound, a range, a mark,
     a reference label, the end of the row) it is the result: in
     `Eiweiß - negativ` the result is `-`.
   - For a name whose values are often negative, nobody can tell whether
     a lone dash is a minus or only separates (since 2026-12-23):
     `Basenüberschuss - 2 mmol/l` confirms neither `2` nor `-2`. The same
     holds for a dash or the word `minus` anywhere between the name and a
     number without a sign (`- ca. 2`, `- arteriell 2`, `minus 2`), and for
     a lone dash between the number and its unit (`2 - mmol/l`). A dash of
     the reference range after the number is not meant (`2 -2 - 3 mmol/l`
     confirms `2`), and a sign written together with the number is clear
     (`-2`, `–2`, `+2`, also `- -2`).
     These names are base excess (`Basenüberschuss`, `Basenexzess`,
     `Basenabweichung`, `Base Excess`, `BE` and its forms like `BE(ecf)`,
     `BEb`, `BEact`, `BEvt`, `SBE`, `ABE`, `cBase`), scores in standard
     deviations (`T-Score`, `Z-Score`, `T-Wert`, `Z-Wert`, `SDS`,
     `SD-Score`), refraction (`Sphäre`, `Sphere`, `Sph`, `Zylinder`,
     `Cylinder`, `Zyl`, `Cyl`) and strain of the heart muscle (`GLS`,
     `Strain`, `Longitudinalstrain`), in the fact's `name` or in the row
     before the number.
     Known limits, the number is then confirmed without its sign: The name
     stands only in the header row above (`T-Score` over `LWS - 2,5`). A
     year or another number stands between the name and the value
     (`T-Score 2026 LWS - 2,5` for `LWS`). The text recognition drops the
     dash.
   - `+`, `++`, `+++` and `--` are the result: in `Eiweiß ++ negativ` the
     result is `++`, not the reference `negativ`.
   - A token that starts a number, also signed, with a comparison sign
     or written together with a unit (`94`, `-2mmol/l`, `<115`,
     `< 0,5`), is the result. A bound counts only if nothing but the
     unit, letter marks or a colon stands between the name and it:
     `LDL-Cholesterin nicht bestimmbar <115`, `Eiweiß ++ <15` and
     `LDL-Cholesterin ... <115` print the reference, not the result.
   - A range is never a result: a number that a lone dash and another
     number follow (`0,27 - 4,20`), or both in one token (`0,27-4,20`),
     ends the scan like a reference label. `Glukose 70 - 100 mg/dl` has
     no result, so it confirms neither `70` nor `70-100`.
   - The exception is a table that prints the reference before the result
     (since 2026-12-31): `Hämoglobin 12,0-16,0 g/dl 13,8` confirms `13,8`,
     and `Eosinophile <4 % 2,5` confirms `2,5`, no longer `4`. One row does
     not tell this order from a usual row whose result the OCR lost, with an
     older value behind the range. So it counts only if at least three rows
     of the table have the range right after the name and exactly one number
     behind it, and if nothing stands between the names and the ranges, in
     any reading and up to the heading of the table. Otherwise the row
     stays as it was: without a result.
     Known limit: a usual table without a heading, in which every reading
     lost every result, looks the same; an older value is then confirmed if
     the model took it for the result too.
   - A number followed by `min`, `Std` or `Stunden` belongs to the name
     (`Glukose 60 min 155 mg/dl`), unless that word is the fact's
     `unit`, the number is written together with a unit, a unit (the
     fact's or another known one) stands between the name and the
     number, the word is `Min.` printed with a period (the label of a
     minimum), or the row has a `Max.` label. Then the number is the
     result: 58 in `HDL-Cholesterin mg/dl 58 Min. 40` and in
     `HDL-Cholesterin 58 Min. 40 mg/dl`, 4,1 in
     `Kalium 4,1 Min. 3,5 Max. 5,1`.
   - A word belongs to the name if a number that is no bound and starts
     no range follows it in the row before any bound, range or reference
     label (`nüchtern` in `Glukose nüchtern 110`); otherwise it is the
     result, with the words after it (`positiv` in
     `Nitrit positiv negativ`, `negativ` in `Glukose negativ <50`,
     `nicht bestimmbar` in `TSH-basal nicht bestimmbar 0,27 - 4,20`).
   - A reference label (`Ref.`, `Referenz`, `Referenzbereich`, `Norm`,
     `Normbereich`; `Min.` and `Max.` in a row with `Max.`, unless that
     word is the fact's `unit`) ends the scan: before a result it leaves
     the row without one (`Nitrit Ref. negativ` confirms neither
     `negativ` nor `Ref.`), and a unit after it does not count for the
     row (`LDL-Cholesterin 3,5 g/100ml Ref. 70 mg/dl` does not confirm
     `3,5 mg/dl`).

   A number is the result as printed, compared after normalizing (case,
   a decimal comma counts as a point): `9 4 - 15` shows 9, so `94` is not
   confirmed there, nor `9470` in `94 70 - 100`; a value written
   together with its unit counts (`Kalium 4,1mmol/l`).

   Two guards against a number that lost something in the OCR (since
   2027-01-01); they hold for a whole number the OCR read, not in a text layer:
   - It is not confirmed if every bound of the reference in its row has a
     decimal sign: `Monozyten 72 % 3,3 - 11,7` does not confirm `72`.
   - It is not confirmed if another reading shows at the same place a whole
     number with one digit more and the others the same: `3` beside `37`.

   Nor is a number the OCR read if the row holds two names and then two
   numbers, as two narrow rows read as one do: `MCH MCV 88,4 31,2 pg` confirms
   nothing (since 2027-01-01).

   A number counts as a whole (since 2026-12-25), never one part of it:
   with its groups of three digits (`245 000`), a fraction (`1 1/2`,
   `1 ½`), factors (`3 x 2`, `3 × 2`) and the second part of a ratio
   (`1 : 160`), as long as these parts stand in one table cell, that is
   with gaps of at most about two characters. `245 000 /µl` confirms
   `245 000`, not `245`. The number of the next cell is another one, and so
   is the lower bound of a range right after the result (`139 136 - 145`
   shows 139).
   Known limits: the right value stays unconfirmed if it is written in
   another way than printed (`1:160` for `1 : 160`), or if two numbers of
   three digits stand as close together as the parts of one. And because a
   decimal comma counts as a point, `245.000` and `245,000` are the same
   number here: each confirms the other, although the sign differs.

   The `unit` (or a common other spelling: `µg/l` = `ng/ml`, `G/l` =
   `x10^9/l` = `Tsd/µl` …) must be in that row, before or after the value,
   not after a reference label; if that part of the row holds several
   different units (`HbA1c 5,4 % 36 mmol/mol`), right next to the value. If
   another unit stands right after the value, the value has that unit (since
   2026-12-25): `Albumin 12 mg/l 18 mg/24h` does not confirm `12 mg/24h`.

   In words read by OCR a common misreading of the unit counts as the unit
   (since 2026-12-30): `Hg/l` for `µg/l`, `U/I` for `U/l`, `mgj/dl` for
   `mg/dl`, `10”9/l` for `10^9/l`, `p9` for `pg` (since 2026-12-31).
   `mg/l`, `µg/l`, `ng/l` and `pg/l` stay apart, and in a text layer and in
   a text import the unit counts only as it is written. Known limit: what
   the OCR itself reads as another real unit (`ng/l` for `µg/l`) is that
   unit here.

   Since 2027-01-01 the name of the value helps where the module lists its
   usual units: a word the OCR read behind the value counts as the one usual
   unit that has such signs (`un` behind a GPT is `U/l`). Since 2027-01-02 what
   can be a misread `/ml` is no `/l`: an `n` or `r` behind a slash that can be read
   (`U/nl`, `U/n`), or with more strokes beside it (`Urnl`, `mg/rnl`). If `G/l` is usual
   for the name and `g/l` is not, a printed `G/l` no longer confirms `g/l`,
   and the other way round, also in a text layer. Another real unit that is a
   common misreading of the usual one (`ng/l` where `µg/l` is usual) and a
   single letter that is not usual confirm nothing and contradict nothing.
   Without a word at the place of the unit nothing is confirmed. A name that
   the module lists counts also with an addition that makes no other value of
   it (`Kreatinin im Serum`, `GOT 37C`). A name that is not listed is checked
   as before; the known limit above and the first letter's case below hold
   only for such a name.

   The same holds, since 2026-12-30, for every other word the OCR read behind
   the value that has the same shape as the unit: the same letters, and
   anything that looks like strokes where the unit has strokes (`l`, `I`,
   `1`, `/`, `|`, `i`, a closing bracket; two or more of them also melt into
   a letter like `A` or `N`). So `kmA` and `km1h` count for `km/l` and `km/h`.
   An `M` or `N` behind a slash that can be read is an `m`, no strokes (since
   2027-01-02): `mg/Ml` does not count for `mg/l`.
   The units are those of the module and of the entry; if two of them have
   the same shape, neither counts by it. The first letter keeps its case:
   `G/l` is not `g/l`. On a scan `/nl` and `/pl` count only for a value with
   this very unit, because the OCR makes them of `/µl`, and `Mg/dl` is no
   `mg/dl`: it is a misread `µg/dl`. A mark `L` or `H` of the lab is not
   the unit `l` or `h` of the same value.

   The lab's mark must fit too: a `flag` the model read must stand in the
   row after the name, and a letter mark (`H`, `L`, `*`, `!`, arrows) right
   after the value or its unit, or a star right before the value (since
   2026-12-31: `*6,2`, `*6%`; not `*1`, a footnote), must have been read;
   otherwise the fact is not confirmed. A small `l` or `h` that is the
   fact's `unit` is no mark (since 2026-12-25: `1,8 l`, `24 h`); a capital
   letter is one (`5,4 L`).
   The mark does not count for a fact whose `value` or `unit` the user
   corrected (since 2026-12-23): `flag` cannot be corrected
   ([3.5](#35-correct-recognized-values)), so it would keep the right value
   unconfirmed. Everything else of this rule stays.

   The row of the name (since 2026-12-17):
   - The words of the `name` stand in the row in order, from the first
     on; a lone dash between two of them does not count
     (`LDL-Cholesterin – direkt` for `LDL Cholesterin direkt`), no other
     mark (`Eiweiß ++ Urin negativ`: for `Eiweiß Urin` the result is
     `++`). Two name words may be one hyphenated word (`Gamma GT` in
     `Gamma-GT`).
   - The row may print only the first words of the `name` (the model
     added words that are not printed: `Mittelwert Tag: 133/85` for
     `Mittelwert Tag Blutdruck`), but only if the missing words have no
     digit (`Glukose 60 min` is not the row of `Glukose 120 min`) and no
     words of a name stand between the printed words and the result:
     `Bilirubin direkt 1` is not the row of `Bilirubin gesamt`, nor
     `LDL-Cholesterin – direkt 104` of `LDL Cholesterin berechnet`. A
     word that no number follows is the result here too, so
     `Blutgruppe Mutter A` confirms `Mutter` for `Blutgruppe Kind`.
   - Name words of at most 3 characters must match a whole word
     (`MCH` ≠ `MCHC`, `Vitamin D` ≠ `Vitamin-D3`); a longer word may only
     continue with a non-letter (`Glukose` in `Glukose-nüchtern`, not
     `Eisen` in `Eisenbindungskapazität`).
   - Which rows count: the rows with the whole name and the result after
     it (`Glukose 94` next to `Glukose nüchtern 110` gives `Glukose`
     only 94); otherwise the rows with a result and the most matched
     name words, but none with fewer words if a row with every name word
     has no result, also a name that goes on in the next row
     (`LDL-Cholesterin berechnet` / `88 mg/dl` /
     `LDL-Cholesterin 104 mg/dl` confirms nothing for
     `LDL Cholesterin berechnet`). If the selected rows show different
     results, in kind or after normalizing (a number without a unit
     written together with it, a decimal comma as a point), nothing is
     confirmed (`Glukose 94` and `Glukose 110` for `Glukose`;
     `HBs-Antigen negativ` and `HBs-Antigen 2 IU/l` for `HBs Antigen`;
     `Bilirubin gesamt 0,8` and `Bilirubin direkt 0,2` for `Bilirubin`).
     The same result in several rows is no conflict (`Kalium 4,1mmol/l`
     and `Kalium 4,1 mmol/l`). Only then is the result compared with the
     fact's `value`.
   - A name that stands in the blood part and in the urine part of one
     report (since 2027-01-02): if the results differ, the rows count that
     stand in the part of the fact's `context`. The nearest title above a row
     says its part: a line of at most three words without a number (`Harn`,
     `Blutbild`), also with the titles of the columns beside it. A title
     without such a word (`Klinische Chemie`) ends the part above; rows below
     it or below no title count for `blood` if no row of the name stands below
     a title that says blood. The value stays unconfirmed if the fact has no `context`, if its part shows
     different results too, or if a line has the word and is no clear title
     (`Der Harn wurde am 12.01.2026 untersucht.`). If one reading of a scan
     shows such a name with different results, a row below a title that says
     another `context` or none clearly confirms nothing in the others either.
     A name whose rows all show the same is not checked for its `context`.
   - A heading or a comment is no row with a result (since 2026-12-25): if
     the fact's `value` has a digit and the number of one of these rows
     stands in a table cell of its own, a place where only words follow the
     name in running text does not count: `Eisen und Vitamine` above
     `Eisen   52 µg/dl`, `Ferritin erniedrigt` below the table. A word in a
     cell of its own does (`HBs-Antigen   negativ`, see above), but not a
     single letter the OCR read (since 2026-12-31: `Kalium   e`): it makes
     them of lines and spots.
   - A name that goes on behind a dash is another name (since 2026-12-31):
     `HDL - Cholesterin 61` is no row of `Cholesterin`, if `Cholesterin` has a
     row of its own in any reading. If it has none, the place counts:
     `Blutabnahme - Kalium 4,1` for `Kalium`.

   Name words are compared after normalizing (case, Unicode forms), and
   a hyphenated word in the document matches them (`LDL-Cholesterin` for
   `LDL Cholesterin`). A name the document prints in other words
   (`25-OH-Vitamin D3` for `Vitamin D`), or as two words where the
   `name` is hyphenated (`Gamma GT` for `Gamma-GT`), stays unconfirmed
   (safe side). In words read by OCR, signs that look the same count as the
   same (since 2026-12-30: `O` and `0`; `l`, `I`, `i` and `1`), if no row has
   the name as it is: `Zone Bl` for `Zone B1`. `Typ I` and `Typ II` stay
   apart.

   A `value` of a word and a number without a `unit` (`positiv 1:40`; since
   2026-12-30) is found right after the whole name, in every row of it, if
   nothing belongs to it that the value leaves out: no unit after it
   (`Mittel 110` is not confirmed by `Mittel 110 mg/dl`), no further part of
   the number. This is the one rule that looks for the proposed value; by the
   row alone the word belongs to the name.

   Rules and measurement:
   `backend/internal/core/verification_namerow.go`, `layout_survey_test.go`,
   `verification_namerow_cases_test.go`.
   Facts in a **text import** keep the earlier rule: the `value` must
   appear as a whole; its `unit` must follow in the
   same line within the next three words. "Line" means a visual row,
   decided from the positions: lines that overlap vertically and have a
   similar height form one row, read from left to right. Text layer and OCR
   often read a table column by column; this way `Hämoglobin`, `14,2` and
   `g/dl` in one table row still count as one line. On a tilted photo or
   scan the lines are compared as if the page stood straight (since
   2026-12-25; the tilt is the middle one of the page's longer lines, and
   needs at least three of them); `locations` stay as they are in the
   photo. There one word that was read too high does not join two rows
   (since 2026-12-31). A short value without a unit (at most 3 characters,
   e.g. `98`) only counts if the first word of the fact's `name` is in the
   same line, so that an unrelated number elsewhere does not confirm it. If
   a value appears several times, the match in the line of the name comes
   first.

5. **Several readings** of a photo or a scan (since 2026-12-30) must not
   contradict what one of them shows. A fact with a number or a mark
   (`++`) stays unconfirmed if
   - another number or another unit is seen in more readings than the one of
     the fact, or in as many if the first reading does not show the fact's;
   - a reading shows the same digits with a decimal or comparison sign that
     the fact does not have, or has elsewhere (`4,6` for `46`, `<5` for `5`).
     The OCR loses such a sign more often than it invents one. A sign that
     only another reading lost says nothing, and `4:6` for `4,6` only counts
     as another number. Nor do the dots of a leader read into the number
     (since 2026-12-31): `31..4` does not speak against `31,4`, `4.,6` still
     speaks against `46`;
   - a reading shows two rows of the name with different numbers, or a dash
     that may be a minus (rule 4);
   - at least half of the readings show a letter mark of the lab that the
     model did not read.

   If one reading shows name and value but misread the unit, another one may
   show the unit at the same place, next to the same digits.

   Words in italics are set upright for the two further readings (since
   2026-12-31): the OCR reads a leaning `1` as `7`. The first reading is
   always the page as it is.

`unchecked` means: the entry could not be checked. The upload still
succeeds; a failed check is never an HTTP error. `reason`:

| `reason` | When |
|---|---|
| `ocr_unavailable` | Switched off, or a needed program (`pdftotext`, `pdftoppm`, `tesseract`) is not installed on the server |
| `ocr_failed` | Reading returned an error (e.g. a damaged PDF) or took too long (30 s; since 2026-12-30 in a background upload 2 minutes). Only the first reading of the pages counts here: if a further one fails or the time is over, the readings so far are used. |
| `unsupported_file_type` | The file type cannot be read by OCR. Every allowed type can be read, so this does not happen at the moment. |
| `too_many_pages` | PDF with more than 10 pages |
| `image_too_large` | Image with more than 50 megapixels; it is not decoded, to protect the server's memory |
| `no_text` | Neither text layer nor OCR found any text, e.g. a very blurry photo |
| `not_run` | Entry from before 2026-11-11, never checked. (Since 2026-12-03) Also while an entry is `processing` or `failed`. |

`verification` describes the current values: after a correction
(`PATCH`, section 3.5) the backend checks again against the words stored at
upload. A field counts as corrected while `corrections` holds an item for
it (`documentDate`, `issuer`, or for a fact `facts.<id>.value` or
`facts.<id>.unit`). Its status then says whether the corrected value is in
the original: `corrected_confirmed` or `corrected_unconfirmed`. Setting a
field back to the recognized value removes the correction (section 2,
rule 3), and the field is `confirmed` or `unconfirmed` again. A field set to
`null` is no longer checked. If the stored words are missing (must not
happen; since 2026-12-16), the corrected value cannot be searched: the field
is `corrected_unconfirmed` without `source`, `confidence` and `locations`,
and every other field keeps its result. Setting it back to the recognized
value restores the result from before the correction.

#### Values with a field

Proposed on 2026-12-26, built since 2027-01-02. Rule 4 looks for a value in
the row of its name. For many
[fields](#kinds-rows-and-own-dates-proposal-2026-12-26) the document prints
no name („Grund“, „Menge“), so right values would stay unconfirmed. In a
file of a kind other than `lab_report`, a value with a `field` is therefore
checked like this:

1. It counts as found if its `value` and its `unit` stand in the document: the
   unit right behind the value, before it in its line (`Puls (/min): 68`) or in
   the heading of its column. Whole words and numbers count: `Mangel` is not in
   `Eisenmangel` or `Vitamin-D-Mangel`, and 5 not in `< 5`, `5 - 10` or
   `5 mg - 10 mg`. Nor is `Mg` in `600 mg`: a text that only is the unit of a
   number is no value. A word also ends at any other sign: `Ferromust` is in
   `A)Ferromust+Magnemust` and, behind a count, in `2xFerromust`. On a photo or
   scan a capital I and a small l between letters count as the same (`UBlc` for
   `UBIc`), because many prints show them alike. A text may go on in the next
   line of its cell. A number without a `unit` is not found where the document
   prints one behind it.
2. If the entry has several rows, a value with a `row` has to stand in a line
   of its row:
   - The line shows the own `date` or another detail of the `row`, and nothing
     speaks more for another row. A day that only this row has decides. If
     several rows have the day, the line may show nothing that only another of
     them has, and no other line of the day a detail of this row that is missing
     here. So the 400 mg of one medicine do not confirm 400 mg for another
     medicine of the same plan.
   - Where several rows have the same value and the lines do not tell them
     apart, each of them needs a line of its own.
   - In a list with a day per line, a line without a day belongs to the line
     above if the print says so: nothing stands below the day, the first word
     would not have fitted into the line above, and it is closer to that line
     than two rows are to each other. Otherwise it can be a row whose day is
     misread, and its values stay unconfirmed.
   - A row with a single detail and no date, or only the one of the document
     (point 5), such as a medicine in a plain list, only has to stand in the
     document.

   The reason: without the rows, 141 of 280 values put into a wrong row on
   purpose counted as found, with them none (a prototype with the eleven
   invented papers of `backend/testdata/readcheck-kinds`).
3. A number of up to three characters without a unit counts only beside another
   detail or the date of its row, because `30` stands somewhere on many pages. In
   an entry without several rows, or alone in its row, it stays unconfirmed.
4. A value with a `date` of its own counts only together with this date: it
   stands in the line of the value, or else in the nearest line above that
   shows a date, like a title. Another date there speaks against it, and in a
   table whose lines show their dates only the line itself counts. So a misread
   day stays `unconfirmed`, also in a digital PDF, which only one model reads. A
   date may be printed without its year (`09.03.`, `9. März`). Then the year is
   the one that the nearest line above shows by itself („Infusionspass 2026“;
   the year of a full date, such as a date of birth, is none), or else the one
   of `documentDate`. If that line shows two years, the date counts as not
   found.
   A day counts only for the words that stand as high as it, along the slope of
   the lines: a reading of a photo can put two printed rows into one line.
   Where days stand side by side as titles above the values (`Datum | 4.4.2022 |
   5.4.2022`), the day of a value is the one above its own cell, and only that
   one. If it cannot be told which day is above, the value stays unconfirmed. In
   such a table a number takes its unit from the title of its line, also across
   the numbers of the other days. `Abnahme: 12.01.2026 Befund: 14.01.2026` and
   `12.01.2026 bis 14.01.2026` are no such titles: above a value both days count.
   Neither are the dates in the head of a report (`Geburtsdatum | Abnahme |
   Befund` above `01.01.1990 | 12.01.2026 | 14.01.2026`): there each of them
   counts. What stands below, up to the next line with a date, tells a head from
   titles: the value of one column with its unit or reference below another date,
   several details of a row side by side, or a text that runs across the columns.
   One date that lies 20 years or more from all others, such as a date of birth,
   says so too. Like values below two of the dates (`140/90`, `130/82`) speak for
   titles. If the lines do not say it clearly, the dates are titles, and only the
   one above the value counts.
5. An own `date` that is the `documentDate` says no more than none, because
   models often write the date of the document to every value. So it does not have
   to be found, and a date of birth or the next appointment above the value says
   nothing. Only a line that shows another day speaks against it: that of the
   value, the day above its cell, or the nearest line above that is nothing but a
   date, as the title of another part has it.

A value of a lab report or without a `field` can have a `date` too. It is looked
for in the row of its name as ever, and its date has to stand somewhere in the
document, unless it is the `documentDate`. Below days that stand side by side as
titles (point 4) it has to be the one above the value, the `documentDate` too; the
dates in the head of a report are none. In both cases the
date is not asked for if a person corrected it or added the value.

Several readings of a photo or a scan (rule 5) decide together here too: about
the number, the unit, the row and the date. If another reading shows another
known unit there, the value stays unconfirmed unless more readings show its own
one; `pg` says nothing against `µg`, because the OCR reads `µ` as `p`. A whole
number stays unconfirmed as well if one reading alone shows it with a digit,
decimals or a decimal sign more. The OCR often reads a lone `g` or `l` behind a
number as `9` or `1` (`7,5 g` as `7,59`). Such a digit counts as the unit only
if the width of the word says so, other rows of the table print their unit
behind the number, and two readings agree.

What this does not notice:

- a right word in the wrong field, if the entry has no rows or both stand in
  one line;
- what the sentence says about a word: `Anämie` counts as found in `Eisenmangel
  ohne Anämie`;
- a text that the model cut short at the edge of a word (`Ambulanz` for
  `Ambulanz, Raum 3`), and values it did not read at all;
- two values exchanged, if the document lists several things and the model gave
  none of them a `row`: then each only has to stand in the document;
- the date of the document at a value of another day, unless its line, the day
  above its cell or the title above it shows that day (point 5);
- the day of another column, if only one day of the titles was read and the other
  cells of the line are not of the same form (`140/90`, `130/82`), or if the line
  of the titles also holds a text of the entry;
- which date of a head belongs to a value: below `Geburtsdatum | Abnahme | Befund`
  each of the three counts;
- the day of the next row, if a reading puts both into one line, the own day is in no
  reading, and too few other lines show how far the page is tilted.

What stays unconfirmed although it is right: values of several rows that share
one merged cell with their date, a value that stands lower than its date by most
of a line, a value whose date no reading shows, one with another date between
its title and its line, the last line of a list if it goes on with the one
above but no row stands near it to compare the distance, and a value with the
date of the document below a head whose lines do not show that it is one.

Lab reports, values without a `field` and text imports keep the rules above.
Where [processing status and review](#processing-status-and-review) asks for
a value in the row of its name, a value checked like this counts if it was
found. A corrected `date` or `context` makes a fact a corrected one, like
`value` and `unit`; its status still says whether `value` and `unit` were
found.

### Routine suggestions (proposal, stage 2)

> **Proposal of 2026-11-23 (Dylan), to be agreed with Dogan. Not
> implemented. Stage 2:** comes after routines
> ([3.16](#316-routines-overview-and-data-model), stage 1, implemented
> since 2026-11-23).
> It changes the read prompt for every document (run `cmd/calibrate`
> again) and sends routine names to Gemini (update the consent text
> first).

If the user has active routines in the module, the model that reads the
upload also looks for intakes or activities of these routines, **in the same
call** (vision LLM for a file, language model for a text import or a voice
note). There is no extra model call, and the upload counts once against the
daily limit `uploads` as before. What it finds is stored on the entry as
suggestions. A suggestion counts for nothing until the user confirms it in
the review ([3.28](#328-confirm-a-routine-suggestion-proposal-stage-2)); only then
does the backend create a log with `source: entry`. Rejecting
([3.29](#329-reject-a-routine-suggestion-proposal-stage-2)) removes it.

```json
{
  "routineSuggestions": [
    {
      "id": "s1",
      "routineId": "6742bf10a1b2c3d4e5f6a7b8",
      "amount": 2,
      "takenAt": "2026-11-23T06:30:00Z",
      "timeStated": true,
      "quote": "heute um 7:30 zwei Vitamin-D-Tabletten genommen"
    }
  ]
}
```

| Field | Type | Note |
|---|---|---|
| `id` | String | Stable ID within the entry (`s1`, `s2`, …), assigned on upload without gaps. Confirming or rejecting removes the suggestion; the IDs of the others stay. |
| `routineId` | String | ID of one of the user's routines |
| `amount` | Number or `null` | Amount in the routine's `unit` as stated in the text. `null` if the text names none or the routine has no `amount`; confirming then uses the routine's `amount`. |
| `takenAt` | String | When it was taken or done (RFC 3339, UTC), see "How the backend builds `takenAt`" |
| `timeStated` | Boolean | `true` if the text names the time of day. `false` if the backend completed it; the app then asks for the time before confirming. |
| `quote` | String | The passage of `fullText` the suggestion rests on, verbatim, at most 200 characters |

**What the model gets and returns**

The read and text prompts get, for each active routine of the module
(status `active`, at most 50): a short key (`r1`, `r2`, …), its `name`,
`amount` and `unit`. They also get the current date, weekday and time in
the user's time zone (`timeZone`, [3.12](#312-get-the-logged-in-user)).
IDs, schedules and logs are not sent. The short keys spare the model from
copying 24-digit IDs. If the user has no active routine, the prompt part is
left out and nothing changes.

The model answers per suggestion with the key, `amount`, `takenDate`
(`YYYY-MM-DD` or `null`), `takenTime` (`HH:MM` or `null`) and `quote`.

**Rules for the model**

1. Only a concrete intake or activity that has happened: „genommen“,
   „eingenommen“, „gemessen“, „getrunken“, „war eisbaden“. Not prescribed
   or recommended („verordnet“, „verschrieben“, a prescription, „empfohlen“,
   „soll … nehmen“), not planned or in the future („ab morgen“, „werde“),
   not a general statement („nimmt seit drei Wochen“, „regelmäßig“). Wish
   of Prof. Pree (2026-11-16): taken is not prescribed.
2. One suggestion per completed occurrence in the text: „morgens und abends
   gemessen“ gives two.
3. **The time must be determinable.** A suggestion only arises if
   1. the text names the date (with or without time), or
   2. the text uses a relative expression („gerade“, „heute früh“, „gestern
      Abend“). In a text import or a voice note it refers to the current
      date and time; in a photo or PDF to the document's date
      (`documentDate`), or
   3. the entry is a text import or a voice note: it is written now, so
      without any statement the upload moment applies.

   A photo or PDF without a date for the intake and without `documentDate`
   gives no suggestion.
4. Only a routine the text clearly means. When in doubt, no suggestion.
5. `amount` only if the text names it in the routine's unit or an
   equivalent one („zwei Tabletten“ for `Stück`), otherwise `null`.

Examples (synthetic). The routines are „Vitamin D“ (2 Stück, daily 08:00),
„Blutdruck messen“ (daily 08:00 and 20:00), „Eisbaden“ (weekly, no amount)
and „Wasser“ (250 ml, hourly 08:00–20:00), all started on 2026-11-18. The
upload is on 2026-11-23 at 18:42 in Europe/Vienna.

| Input | Suggestion |
|---|---|
| Voice note: „Heute um 7:30 zwei Vitamin-D-Tabletten genommen.“ | Vitamin D, `amount` 2, `takenAt` 2026-11-23 07:30, `timeStated: true` |
| Text import: „Vitamin D genommen.“ | Vitamin D, `amount` `null`, `takenAt` = upload moment (18:42), `timeStated: false` (rule 3.3) |
| Voice note: „Habe gerade ein Glas Wasser getrunken.“ | Wasser, `amount` `null` („ein Glas“ is no amount in ml), `takenAt` 18:42, `timeStated: true` („gerade“) |
| Voice note: „Gestern Abend Blutdruck gemessen, 128/82.“ | Blutdruck messen, `takenAt` 2026-11-22 12:00, `timeStated: false` („Abend“ is no time of day; the app asks) |
| Text import: „Eisbaden heute, drei Minuten.“ | Eisbaden, `amount` `null` (the routine has no amount), `takenAt` = upload moment, `timeStated: false` |
| Photo of a lab report of 14.10.2026: „Vitamin D3 1000 IE täglich verordnet“ | none: prescribed, not taken |
| PDF prescription „Vitamin D3 …, 1-0-0“ | none: a prescription |
| Text import: „Ab morgen zweimal täglich Blutdruck messen.“ | none: a plan |
| Doctor's letter: „Die Patientin nimmt seit drei Wochen Vitamin D.“ | none: a general statement |
| Old doctor's letter without a date: „Blutdruck heute gemessen: 135/85.“ | none: photo or PDF without a determinable date |
| Belatedly uploaded doctor's letter of 12.06.2025: „Blutdruck in der Praxis gemessen: 130/80.“ | none: even if the model suggests one, the backend drops it (before `startDate`, and more than 7 days before the upload) |

**How the backend builds `takenAt`**

In the user's time zone, then converted to UTC. Times that do not exist or
exist twice are handled as for occurrences
([3.16](#time-zone-and-points-in-time)).

1. Date: `takenDate`. If it is `null`: for a text import the day of the
   upload; for a photo or PDF the suggestion is dropped (rule 3).
2. With `takenTime`: that date and time, `timeStated: true`.
3. Without `takenTime`: if the date is the day of the upload, `takenAt` =
   `importedAt`; otherwise 12:00 on that date. `timeStated: false` in both
   cases.

**Checks in the backend**

The backend drops a suggestion, and never fails the upload because of one,
if:

- the key is not one of the routines sent;
- `amount` is not a number greater than 0 (a missing amount becomes
  `null`), or date or time have the wrong format;
- `takenAt` is later than `importedAt`;
- `takenAt` is more than 7 days before `importedAt` (value to be agreed,
  see [open questions](#open-questions-on-routines-2026-11-23));
- the day of `takenAt` is before the routine's `startDate` or after its
  `endDate`;
- `quote` is empty, longer than 200 characters, or not in `fullText` (same
  normalization as the verification, whitespace ignored). This ties every
  suggestion to the document;
- it repeats another suggestion (same routine, same `takenAt`).

At most 10 suggestions per entry, the first 10 in the model's order. As for
facts, the log only names the field and the reason, never a value, a name
or a quote.

**Lifecycle**

- Pending suggestions stay on the entry until they are confirmed or
  rejected, also if the review is left with „Zurück“; the entry shows them
  again.
- Correcting the entry ([3.5](#35-correct-recognized-values)) does not
  change them.
- Deleting the entry ([3.7](#37-delete-an-entry)) deletes its pending
  suggestions with it, and **also the logs confirmed from it**
  (`source: entry` with this `entryId`). Who discards an upload in the
  review („Verwerfen“) expects nothing of it to stay.
- Deleting a routine ([3.23](#323-delete-a-routine)) removes its
  pending suggestions from all entries of the user.
- Entries stored before have `"routineSuggestions": []`.

### Kinds, rows and own dates (proposal, 2026-12-26)

> **Proposal of 2026-12-26 (Dylan), extended on 2026-12-30, built in parts.**
> With the merge of pull request #103 it is agreed between Dylan and Dogan,
> with the answers in
> [section 4](#answers-on-kinds-and-fields-proposed-on-2026-12-30-agreed-with-the-merge).
> The marks "(proposal, 2026-12-26)" stay: the pull request that builds a
> part takes its mark away.
>
> Built since 2027-01-01: the backend checks, stores and returns `field`,
> `row`, `date` and `context` of a value, `GET /kinds`
> ([3.33](#333-kinds-and-their-fields)), the filter by `type`
> ([3.2](#32-list-entries-for-the-timeline)), the values over time
> ([3.32](#fields-and-own-dates)), correcting, adding and removing a value
> ([3.5](#kinds-own-dates-and-added-values)) and reading a `ready` entry again
> ([3.30](#reading-a-ready-entry-again)). Since 2027-01-02 a value with a
> `field` is checked [without its name](#values-with-a-field). Not yet: the
> models are not asked for a field, a row or a date, so no entry has one, and
> the six new kinds are switched off.

`type` becomes the **kind** of an entry. It says which details to look for:
its **fields**. The vision LLM (for a text import the language model)
chooses exactly one kind, and the user can correct it.

| `type` | Name (de / en) | Fields |
|---|---|---|
| `lab_report` | Laborbefund / Lab report | none: every value keeps its printed name |
| `doctor_letter` | Arztbrief / Doctor's letter | `reason`, `result`, `treatment`, `next` |
| `doctor_visit` | Arztbesuch / Doctor's visit | the same four; the doctor is the `issuer` |
| `prescription` | Rezept / Prescription | `medicine`, `strength`, `intake`, `pack` |
| `infusion` | Infusion / Infusion | `preparation`, `amount`, `place`, `symptoms`, `next` |
| `vaccination` | Impfung / Vaccination | `against`, `vaccine`, `batch`, `symptoms`, `next` |
| `measurement` | Messwerte / Measurements | `blood_pressure`, `pulse`, `weight` |
| `wellbeing` | Befinden / Wellbeing | `sleep`, `mood`, `symptoms` |
| `examination` | Untersuchung / Examination | `what`, `part`, `result` |
| `other` | Sonstiges / Other | none |

The names, units and types of the fields are in
[3.33](#333-kinds-and-their-fields). The same ID means
the same thing in every kind.

**The kinds come one by one.** The server offers a kind only when it is
switched on; the four types of today are on from the start.
[`GET /kinds`](#333-kinds-and-their-fields) lists only
the kinds that are on, the model chooses only among them, and `type` takes
only them: any other one is `unknown_value` in [3.5](#35-correct-recognized-values)
and `INVALID_PARAMETER` in [3.2](#32-list-entries-for-the-timeline). An entry
whose kind is not offered (any more) stays as it is. The app then gets no
name for it and shows it like any kind it does not know.

An infusion card with two rows (excerpt; the card as a whole has no date):

```json
{
  "id": "676d2f10c2b4e5d6f7a8b9c0",
  "module": "health",
  "type": "infusion",
  "documentDate": null,
  "documentDateSource": "document",
  "importedAt": "2026-12-26T09:20:00Z",
  "issuer": "Ordination Dr. Erika Beispiel",
  "facts": [
    { "id": "f1", "name": "Präparat", "value": "Ferromust",
      "field": "preparation", "row": 1, "date": "2026-01-12" },
    { "id": "f2", "name": "Menge", "value": "200", "unit": "mg",
      "field": "amount", "row": 1, "date": "2026-01-12" },
    { "id": "f3", "name": "Präparat", "value": "Ferromust",
      "field": "preparation", "row": 2, "date": "2026-03-09" },
    { "id": "f4", "name": "Menge", "value": "500", "unit": "mg",
      "field": "amount", "row": 2, "date": "2026-03-09" }
  ]
}
```

Rules:

1. Every field is optional. If the document has no value for one, there is
   no fact with this `field`, and the app can offer it empty
   („Nächster Termin: noch leer“).
2. A value outside the fields is not lost: blood pressure in a letter stays
   a fact with its printed name, and is in the values over time as today.
3. A field can occur more than once, also in one row (three results of an
   examination).
4. `value` stays as the document says it, also for `blood_pressure`
   („128/82“, „128 zu 82“). `name` stays as printed. If the document prints
   no name for a value of a field, and for a value that a person added to a
   field, `name` is the German name of the field, whatever the language of
   the request. For a value with a `field` the app shows the name from
   [3.33](#333-kinds-and-their-fields), otherwise `name`.
5. A field of the type `date` keeps the words of the document in `value`
   („in drei Monaten“, „10/2036“, „19.11.2026“). Nothing is computed from
   them.
6. If the user corrects `type`, a `field` that the new kind does not have
   stays stored, and the app shows the value as one without a field. If
   `type` is set back, it is a field again.

A complete entry with three rows, two preparations and a lab value without a
field: [examples/entry_infusion_card.json](examples/entry_infusion_card.json).

How a value of a field is checked against the original:
[verification](#values-with-a-field).

Upload, review, questions and routines do not change. An entry from before
has no `field`, `row` or `date` and stays as it is; nothing is migrated. The
user can have it
[read again](#reading-a-ready-entry-again). An app from
before shows an unknown kind as its code with the neutral icon,
and of a fact only `name`, `value` and `unit`. So it shows the rows of a
card without their dates.

### Processing status and review

> **Implemented since 2026-12-03** (proposal of 2026-12-02). From the
> [meeting of 2026-11-30](meetings/2026-11-30.md) with Prof. Pree: a user
> uploads many documents at once (e.g. all blood reports), with no
> limit per batch. Every entry appears in the timeline at once and shows
> its state; values that the second reader could not confirm are marked
> for a check by the user.

Every entry gets four fields, in the full entry and in the short form:

```json
{
  "status": "ready",
  "error": null,
  "needsReview": true,
  "reviewedAt": null
}
```

| Field | Type | Note |
|---|---|---|
| `status` | String | `processing`: accepted, being read in the background ([3.1](#in-the-background)). `ready`: read and stored, like every entry so far. `failed`: reading failed, see `error`; the original file is kept. Entries stored before, and every synchronous upload, have `ready`. |
| `error` | Object or `null` | For `failed`: `code` and `message` as in the [error format](#error-format), without `details`. `code` is one of `UNREADABLE`, `EXTRACTION_FAILED`, `MODEL_UNAVAILABLE`, `INTERNAL_ERROR`, with the same German `message` as for a synchronous upload (the app shows its own text per `code`, see [error format](#error-format)). Since 2027-01-01 also for a `ready` entry whose [new reading](#reading-a-ready-entry-again) failed. `null` otherwise. |
| `needsReview` | Boolean | `true` if the user should check the recognized values against the original, see below. Always `false` for `processing` and `failed`. The full entry also says why: `reviewReasons`, see below. |
| `reviewedAt` | String or `null` | When the user marked the entry as checked ([3.31](#331-mark-an-entry-as-reviewed)), RFC 3339, UTC. `null` until then. |

While an entry is `processing` or `failed`, nothing has been read yet:
`type`, `documentDate` and `issuer` are `null`, `fullText` is `""`, `facts`
and `corrections` are `[]`, and `verification` is `unchecked` with reason
`not_run`. `file` is complete, so the app can show the original.

**When an entry needs a review**

An entry with status `ready` has `needsReview: true` until `reviewedAt` is
set, if at least one of these applies:

1. `verification.status` is `unchecked`: nothing could be compared.
2. A field is `unconfirmed` or `corrected_unconfirmed`.
3. `verification.source` is `ocr` or `mixed`: a photo or a scanned page.
   Here a value only counts as safe once a second model has read it too
   (since 2026-12-12, see "Second reading model" below): every field the
   second model did not read the same needs a review (a corrected field
   excepted, rule 2 covers it), and so does a value only the second model
   read. Without a second reading the user checks every photo and scan. A
   digital PDF (`pdf_text`) counts as safe only if the check required
   every value in the row of its name (`nameRowRule`, since 2026-12-03);
   files checked before keep `needsReview: true` until they are checked
   again (`ocrcheck -recheck -write`). The backend keeps `nameRowRule` in
   the stored verification; it is not part of the response.
4. It is a file and `verification.total` is `0`: the vision LLM recognized
   no date, no issuer and no fact, so nothing was confirmed. A text import
   with `total` 0 needs no review: the user wrote the text.

Otherwise `needsReview` is `false`: a text import whose every checked value
was found, and a digital PDF (`pdf_text`) whose every value was found in the
row of its name, and a photo or scan whose every value the second model read
the same. `false` means "no check needed",
not "certainly correct". The rules are deterministic and covered by tests.

**Why an entry needs a review** (`reviewReasons`, since 2026-12-22)

The full entry names the reasons, so that the app can say where to look.
`reviewReasons` is always a list; it has an item exactly if `needsReview` is
`true`. The short form does not have it.

```json
{
  "needsReview": true,
  "reviewReasons": [
    { "reason": "not_found", "field": "facts.f3" },
    { "reason": "read_differently", "field": "facts.f1" },
    { "reason": "more_values", "field": null }
  ]
}
```

| `reason` | Rule | `field` | Meaning |
|---|---|---|---|
| `not_checked` | 1 | `null` | The values were not compared with the original; `verification.reason` says why. |
| `not_found` | 2 | the field | The field is `unconfirmed` or `corrected_unconfirmed`. |
| `read_differently` | 3 | the field | The field is `confirmed`, but the second model did not read the same. |
| `more_values` | 3 | `null` | The second model read a value the first one did not. |
| `no_second_reading` | 3 | `null` | A photo or a scanned page that no second model has read. |
| `older_check` | 3 | `null` | A digital PDF checked before the row rule (`nameRowRule`). |
| `nothing_recognized` | 4 | `null` | A file in which nothing was recognized. |

- `field` is named as in `verification.fields` (`documentDate`, `issuer`,
  `facts.<id>`); it is `null`, not missing, for a reason about the whole
  entry.
- All reasons that apply are listed, in the order of the rules (the order
  of the table), then of the fields.
- `not_checked` always stands alone: without a check there is no result the
  other rules could judge.
- With `no_second_reading` there is no `read_differently`: nothing says
  which field to look at.
- Reasons can be added. A client that does not know one, or gets no
  `reviewReasons` from an older backend, asks for a check in general.

**Second reading model** (since 2026-12-12, optional in the backend)

Next to Gemini the backend can use a second reading model from another
provider (Claude, `ANTHROPIC_API_KEY`). For a photo, and for a PDF whose
check shows a page without a text layer, it reads the file too, with the
same instruction. It never reads a HEIC photo (the provider does not take
the format), a text import, or an image over the provider's size limit (10
MB base64-encoded, a file of about 7.5 MB; since 2026-12-16). Nor does it
cross-check a photo the OCR cannot read (OCR switched off, or Tesseract
missing on the server; since 2026-12-16): the entry stays `unchecked`, so a
second reading would change nothing. A date or issuer counts as read the
same if both models read it and it is equal (the issuer normalized as for
the check). A fact counts if the second model read a fact of the same name
(paired as for the check) with the same value, unit and lab mark (H/L). A
fact with a `field` or a `date` of its own is paired by field, date and row
first (since 2027-01-01), and another date or row is another reading. Values
are compared strictly:
only Unicode NFKC, whitespace at the edges, runs of whitespace inside (one
space), a decimal comma between two digits (`14,2` = `14.2`) and, in a
value, spaces after a comparison sign (`< 0,5` = `<0,5`, since 2026-12-26)
are evened out. Nothing else is cut off or joined, so signs, comparison
signs (`<`, `>`, `≤`, `≥`), decimal places and marks count: `.5` ≠ `5`,
`1 2` ≠ `12`, `<0,5` ≠ `0,5`, `-1` ≠ `1`, `!` ≠ no mark. In a unit the case
of the volume after `/` does not count, that of the numerator does (as for
series, [3.32](#332-values-over-time)):
`mg/dL` = `mg/dl`, but `G/l` ≠ `g/l`. A value without any digit
(`negativ` = `Negativ`) does not depend on case. A field OCR did not find
but both models read the same becomes `confirmed` with `source: model`. A
correction ends this for the corrected field: the models agreed on the
value before it. Nor does it hold for a number whose sign the row leaves
open (since 2026-12-23, `Basenüberschuss - 2 mmol/l` under
[verification](#verification), rule 4): both models look at the same
unclear dash, so the field stays `unconfirmed` and the entry needs a review
(`not_found`), whether they read `2` or `-2`. And two models that both read
no value for a fact have not read the same (since 2026-12-25): it stays
`unconfirmed`. A fact that only the second model names, without a value, is
no reason `more_values`.

The second model reads only for users whose consent version
(`consentVersion`, [3.15](#315-record-the-consent)) is a valid calendar date
`YYYY-MM-DD` on or after the server's `SECOND_MODEL_CONSENT`. That setting
is `2026-12-12` by default and can never be earlier: that text is the first
to name Anthropic. Any other version (e.g. `v3`) does not count
(since 2026-12-16). For everybody else nothing changes.

If Gemini is unavailable (overloaded), the second model reads the file
instead, so the entry does not wait. It then has no second reading, and a
photo keeps `needsReview: true`. A file the second model does not read (see
above: HEIC, text, too large) then fails as before with `MODEL_UNAVAILABLE`.

In a comparison on synthetic photos (normal, tilted, dark, blurry) no value
was the same and wrong in both models (`docs/ocr/2026-12-12-claude.md`).

Corrections ([3.5](#35-correct-recognized-values)) change `verification`
and with it `needsReview`, but they do not set `reviewedAt`. A review stays
when the user corrects a value afterwards.

**What the app shows** (2026-11-30; the reasons since 2026-12-22)

| State | Symbol in the timeline |
|---|---|
| `processing` | Loading circle; the row is greyed out |
| `failed` | Red circle with a white X |
| `ready`, `needsReview: true` | Orange circle with a white ! |
| `ready`, `needsReview: false` | „In Ordnung“: a small muted green check without a circle (since 2026-12-03) |

Never by color alone: each state has its own shape and a text for screen
readers. The symbol sits in the place below the date; its size is the
setting „Symbolgröße“ (24, 32 or 40 dp, since 2026-12-03). „Alle prüfen
(n)“ opens the entries with
`needsReview: true` one after another; each is marked with 3.31. In the
entry the app shows the reasons until it is marked: `not_found` and
`read_differently` at the field, the others as a sentence in the card of the
verification.

### Short form for the timeline

The list only returns what the timeline needs. `fullText`, `facts`, `file`,
`corrections` and `verification` are missing so the response stays small.

```json
{
  "id": "6727a1f3c2b4e5d6f7a8b9c0",
  "module": "health",
  "type": "lab_report",
  "documentDate": "2026-10-14",
  "documentDateSource": "document",
  "importedAt": "2026-11-03T18:42:07Z",
  "issuer": "Labor Muster GmbH, Salzburg"
}
```

`documentDateSource` is in the short form too (since 2026-11-23), so the
timeline can show a date from the import day with the time of the import
(„23.11.2026, 10:46“). A spoken note without a date, imported on
2026-11-23 at 10:46 in Vienna:

```json
{
  "id": "6742c0a1b2c3d4e5f6a7b8c9",
  "module": "health",
  "type": "other",
  "documentDate": "2026-11-23",
  "documentDateSource": "import",
  "importedAt": "2026-11-23T09:46:12Z",
  "issuer": null
}
```

Since 2026-12-03 the short form also carries `status`,
`error`, `needsReview` and `reviewedAt` (section above), and `fileName`
(as `file.fileName`), so the app can name an entry that has no type yet.
`GET /entries` returns entries that are not `ready` only on request
([3.2](#32-list-entries-for-the-timeline)), because an older app expects a
`type`. An entry being read:

```json
{
  "id": "6750a1b2c3d4e5f6a7b8c9d0",
  "module": "health",
  "type": null,
  "documentDate": null,
  "documentDateSource": "document",
  "importedAt": "2026-12-03T09:12:44Z",
  "issuer": null,
  "fileName": "befund_2024_03.pdf",
  "status": "processing",
  "error": null,
  "needsReview": false,
  "reviewedAt": null
}
```

---

## 3. Endpoints

| Method | Path | Purpose |
|---|---|---|
| `POST` | `/api/v1/entries` | Upload a file or text and have it extracted |
| `GET` | `/api/v1/entries` | All entries of a module for the timeline |
| `GET` | `/api/v1/entries/{id}` | Get one entry |
| `GET` | `/api/v1/entries/{id}/file` | Get the original file |
| `PATCH` | `/api/v1/entries/{id}` | Correct recognized values |
| `DELETE` | `/api/v1/entries/{id}` | Delete an entry with its original file and chunks |
| `POST` | `/api/v1/questions` | Ask a question, answer with sources |
| `GET` | `/api/v1/status` | Health check: is the backend running, is the database reachable? No token needed. |
| `POST` | `/api/v1/transcriptions` | Turn a recording into text; nothing is stored (since 2026-11-12) |
| `POST` | `/api/v1/auth/login` | Log in and get a token; no token needed (since 2026-11-18) |
| `POST` | `/api/v1/auth/logout` | Log out this device (since 2026-11-18) |
| `GET` | `/api/v1/me` | Get the logged-in user (since 2026-11-18) |
| `PATCH` | `/api/v1/me` | Change the display name (since 2026-11-18) and the time zone (since 2026-11-23) |
| `POST` | `/api/v1/me/password` | Change the password (since 2026-11-18) |
| `PUT` | `/api/v1/me/consent` | Record the consent (since 2026-11-18) |
| `GET` | `/api/v1/routines` | (since 2026-11-23) All routines of a module with status and progress |
| `POST` | `/api/v1/routines` | (since 2026-11-23) Create a routine |
| `GET` | `/api/v1/routines/{id}` | (since 2026-11-23) Get one routine |
| `PATCH` | `/api/v1/routines/{id}` | (since 2026-11-23) Change a routine |
| `POST` | `/api/v1/routines/{id}/pause` | (since 2026-11-23) Pause a routine |
| `POST` | `/api/v1/routines/{id}/resume` | (since 2026-11-23) Resume a routine |
| `DELETE` | `/api/v1/routines/{id}` | (since 2026-11-23) Delete a routine with its logs |
| `GET` | `/api/v1/routines/occurrences` | (since 2026-11-23) Occurrences of all routines in a date range, with status |
| `GET` | `/api/v1/routines/{id}/logs` | (since 2026-11-23) Logs of a routine |
| `POST` | `/api/v1/routines/{id}/logs` | (since 2026-11-23) Add a log: done or skipped |
| `DELETE` | `/api/v1/routines/{id}/logs/{logId}` | (since 2026-11-23) Delete a log |
| `POST` | `/api/v1/entries/{id}/routine-suggestions/{suggestionId}/confirm` | (proposal, stage 2) Confirm a routine suggestion; creates a log |
| `DELETE` | `/api/v1/entries/{id}/routine-suggestions/{suggestionId}` | (proposal, stage 2) Reject a routine suggestion |
| `POST` | `/api/v1/entries/{id}/retry` | (since 2026-12-03) Read a failed entry again; (since 2027-01-01) also a ready one |
| `PUT` | `/api/v1/entries/{id}/review` | (since 2026-12-03) Mark an entry as checked by the user |
| `GET` | `/api/v1/series` | (since 2026-12-10) Lab values over time, grouped into series |
| `GET` | `/api/v1/kinds` | (since 2027-01-01) The kinds of entries of a module, with their fields |

### 3.1 Upload and extract a file or text

```http
POST /api/v1/entries
Content-Type: multipart/form-data; boundary=----lifelog
```

**Request**

| Form field | Note |
|---|---|
| `file` | Exactly one file. Either `file` or `text`, not both. |
| `text` | Document content as text (UTF-8), e.g. from a text field in the app. Either `file` or `text`, not both. |
| `module` | Optional, default `health`. See [modules](#modules). |
| `mode` | (since 2026-12-03) Optional. `wait` (default): synchronous as described here. `background`: the backend answers at once with `202 Accepted` and reads the document afterwards, see [in the background](#in-the-background). |

For `file`:

- Allowed types: `image/jpeg`, `image/png`, `image/heic`, `image/webp`,
  `application/pdf`. (`image/webp` since 2026-11-11.)
  The backend checks the type from the file content, not just the extension.
- Maximum size: 10 MB.

```http
------lifelog
Content-Disposition: form-data; name="file"; filename="befund_oktober.pdf"
Content-Type: application/pdf

<binary data>
------lifelog
Content-Disposition: form-data; name="module"

health
------lifelog--
```

For `text`:

- At most 100,000 characters (Unicode characters, not bytes). Empty or only
  whitespace counts as missing. If `file` comes together with such an empty
  `text`, the request counts as a file upload.
- Exactly one field `text`, valid UTF-8.
- The text is not changed, not even trimmed: whitespace at the edges and
  line endings such as `\r\n` stay as they arrive. `fullText` is exactly
  this text.
- There is no `UNREADABLE` for text: entered text always counts as
  readable. If no type fits, it becomes `other`.
- A text always gets a `documentDate` (since 2026-11-23): one named in the
  text, also a relative one such as „gestern“, or else the day of the
  import (steps 4 and 5). This also applies to voice notes, which the app
  sends as text.
- The backend stores the text as the original file: `fileName` `text.txt`,
  `mimeType` `text/plain; charset=utf-8`, `size` over the UTF-8 bytes.
  Fetching (`GET …/file`) and deleting therefore work exactly as for a
  file. Only the duplicate check differs (step 2): the same text is a
  duplicate on the same day, not on another one.

```http
------lifelog
Content-Disposition: form-data; name="text"

Hausarztpraxis Beispiel
Überweisung vom 21.10.2026
...
------lifelog--
```

**Processing in the backend**

1. Check size and type, or check the text; check `module`.
2. Compute the SHA-256 hash over the file content and look up `file.sha256`
   among the user's own entries. For a text the hash is over the day of the
   import in Europe/Vienna, a line break and the UTF-8 bytes of the text
   (since 2026-12-25): the same short note („Blutdruck 130/85“) on another
   day is a new entry, on the same day it is a duplicate. If the hash
   already exists there, the backend stops with `409 DUPLICATE`. This check
   comes **before** the model call, so a duplicate costs no model call. A
   unique index on `(userId, file.sha256)` also catches the case where the
   same user uploads the same file twice at the same time. The check applies
   across all modules of the user, never across users (see
   [per-user data](#per-user-data)).
3. Count the upload against the user's daily limit `uploads`. At the limit
   the backend stops with `429 LIMIT_REACHED` (see [daily limits](#daily-limits)).
   If a model is then unavailable (`503 MODEL_UNAVAILABLE`), the upload is
   given back to the limit.
4. Send the file to the vision LLM. It returns `documentDate`, `issuer`,
   `type`, `fullText` and `facts` as JSON. For a text import the language
   model gets the text and returns the same fields except `fullText`;
   `fullText` is the entered text. Since 2026-11-23 the instruction for a
   text import names today's date with the weekday in Europe/Vienna
   („Today is Monday, 2026-11-23“): a note is written now, and relative
   dates such as „heute“, „gestern“ or „letzten Montag“ refer to that day.
   If the text names no date at all, the model answers `null`. The
   instruction for files is unchanged (a document on paper has its own
   date, and the file prompt is calibrated).
5. Check the JSON (required fields, allowed `type` of the module) and set
   `module`. What is missing in one place does not cost the whole upload
   (since 2026-12-25 also for a value and the date): a fact without `name`
   is **dropped**; a fact without a value **stays** with the `value` `""`,
   so the user sees that something is missing; a `documentDate` that is no
   valid day in the form `YYYY-MM-DD` (`2026-02-31`, `14.10.2026`) counts as
   none. The backend only logs which field it was (e.g. `facts[2].value`),
   **never** a value. The facts are numbered without gaps (`f1`, `f2`, …).
   `documentDateSource` is `document`. Only for a text import without a
   date: `documentDate` becomes the day of `importedAt` in Europe/Vienna
   and `documentDateSource` becomes `import` (e.g. imported at
   2026-11-23T23:30:00Z → `2026-11-24`). A file without a date keeps
   `null`.
6. Check the recognized values (see [verification](#verification)). For a
   file, reading the original runs **in parallel** to step 4 (for at most
   30 seconds), so the upload does not take longer: a PDF page with a text
   layer is read directly, a page without one and a photo go through OCR. A
   photo (JPEG, PNG, HEIC, WebP) is first prepared: turned upright and
   scaled to a long side between 2500 and 4096 pixels. For a text import the
   values are compared against the entered text; a date from the import
   day is not checked.
7. Split the full text into chunks and compute embeddings.
8. Store the original file, the chunks with embeddings, the words read
   from the original (with positions) and the entry, each marked with the
   user.

(Proposal, stage 2, 2026-11-23: if the user has active routines in the module,
step 4 also returns routine suggestions in the same call, and step 5 checks
them; a suggestion never fails the upload. See
[routine suggestions](#routine-suggestions-proposal-stage-2).)

If a step fails, the backend stores nothing. No half entry is left behind.
Exception: if reading the original fails, the upload still succeeds and
the entry gets `verification.status` `unchecked` with a `reason`. The
verification never causes an error code, unless the program itself has a fault
there (`INTERNAL_ERROR`, since 2027-01-02).

The call is **synchronous** and normally takes up to about 60 seconds, with
a second reading model up to about 85 seconds. The app shows a loading
indicator meanwhile and sets its HTTP timeout for this call to at least 90
seconds. The backend limits how long a synchronous upload waits for the
models (since 2026-12-17), counted from when the form has been received.
The first model has 50 seconds; then it counts as unavailable: the answer
is `503 MODEL_UNAVAILABLE`, and the upload is given back. With a second
reading model (see "Second reading model" under
[processing status and review](#processing-status-and-review))
that model stands in first; still reading after 60 seconds, it is canceled
too, with the same answer. A cross-check still reading after 80 seconds is
canceled and left out, and the entry then needs a review. The limits cancel
a call that is still running; an answer that has arrived completely by then
may still be decoded and kept. They bound the reading, not the whole
request: the upload then normally ends within about 85 seconds of receiving
the form if the database answers quickly. In the background a long document
has more time, see [below](#in-the-background).
Sending the form may take up to 5 minutes (since 2026-12-17, otherwise
`503 UPLOAD_TIMEOUT`); every other request must arrive within 60 seconds.
For a file the app counts its timeout from the end of sending; for a text
it covers sending and reading. With `mode=background` the backend answers
at once, see [below](#in-the-background).

**Response `201 Created`**

```http
Location: /api/v1/entries/6727a1f3c2b4e5d6f7a8b9c0
```

The body is the full entry as in section 2, with an empty `corrections`
list (`verification` shortened here, see section 2):

```json
{
  "id": "6727a1f3c2b4e5d6f7a8b9c0",
  "module": "health",
  "type": "lab_report",
  "documentDate": "2026-10-14",
  "documentDateSource": "document",
  "importedAt": "2026-11-03T18:42:07Z",
  "issuer": "Labor Muster GmbH, Salzburg",
  "fullText": "Labor Muster GmbH\nMusterstraße 1, 5020 Salzburg\n\nLaborbefund vom 14.10.2026\nPatient: Max Mustermann, geb. 01.01.1990\n\nHämoglobin 14,2 g/dl (Ref. 13,5-17,5)\nLeukozyten 6,3 G/l (Ref. 4,0-10,0)\nCRP <0,5 mg/dl (Ref. <0,5)\nBefundart: Blutbild klein",
  "facts": [
    { "id": "f1", "name": "Hämoglobin", "value": "14,2", "unit": "g/dl" },
    { "id": "f2", "name": "Leukozyten", "value": "6,3", "unit": "G/l" },
    { "id": "f3", "name": "CRP", "value": "<0,5", "unit": "mg/dl" },
    { "id": "f4", "name": "Befundart", "value": "Blutbild klein" }
  ],
  "file": {
    "id": "6727a1f3c2b4e5d6f7a8b9c1",
    "fileName": "befund_oktober.pdf",
    "mimeType": "application/pdf",
    "size": 184320,
    "sha256": "3f8a1c0e9b7d2f4a6c5e8b1d0a9f7e3c2b4d6a8f0e1c3b5d7a9f2e4c6b8d0a1f"
  },
  "corrections": [],
  "verification": {
    "status": "checked",
    "reason": null,
    "source": "pdf_text",
    "engine": "pdftotext 26.11.0",
    "checkedAt": "2026-11-03T18:42:07Z",
    "confirmed": 5,
    "corrected": 0,
    "total": 6,
    "matchPercent": 83,
    "fields": [ "…" ]
  }
}
```

If the original could not be read, `verification` looks like this:

```json
{
  "verification": {
    "status": "unchecked",
    "reason": "ocr_failed",
    "source": null,
    "engine": null,
    "checkedAt": null,
    "confirmed": 0,
    "corrected": 0,
    "total": 0,
    "matchPercent": null,
    "fields": []
  }
}
```

**Errors**

| HTTP | Code | Note |
|---|---|---|
| 400 | `FILE_MISSING` | Neither `file` nor `text`, or the content is empty or only whitespace |
| 400 | `INVALID_REQUEST` | `file` and `text` together, more than one file or more than one `text` field, `text` not valid UTF-8 (`details.field`: `text`), or unknown `module` (`details.field`, `details.value`) |
| 409 | `DUPLICATE` | The same user already has a file with the same content, or has imported the same text on the same day (step 2). `details.entryId` names the existing entry. (Since 2026-12-03) `details.status` names its status; a `processing` or `failed` entry counts as uploaded too. |
| 413 | `FILE_TOO_LARGE` | File over 10 MB or text over 100,000 characters (then `details.maxChars`: `100000`) |
| 415 | `UNSUPPORTED_FILE_TYPE` | Not JPEG, PNG, HEIC, WebP or PDF |
| 422 | `UNREADABLE` | No document recognizable, e.g. blurry photo (only for `file`) |
| 429 | `LIMIT_REACHED` | Daily limit reached, `details.limit`: `uploads` (see [daily limits](#daily-limits)) |
| 502 | `EXTRACTION_FAILED` | Response of the vision LLM does not match the expected JSON |
| 503 | `MODEL_UNAVAILABLE` | Vision LLM or embedding model unreachable |
| 503 | `UPLOAD_TIMEOUT` | (since 2026-12-17) The form did not arrive completely within 5 minutes. Nothing is stored or counted; send it again. `message`: „Die Übertragung hat zu lange gedauert. Bitte noch einmal versuchen.“ |
| 500 | `INTERNAL_ERROR` | e.g. database unreachable |

`details.reason` for `INVALID_REQUEST` (since 2026-12-04; see
[reasons for field errors](#reasons-for-field-errors)).
More than one file, more than one `text` field, and `file` and `text`
together have no `field` and therefore no `reason`.

| `details.field` | Case | `reason` | Other `details` |
|---|---|---|---|
| `mode` | Unknown mode | `unknown_value` | – |
| `text` | Not valid UTF-8 | `invalid_format` | – |
| `module` | Unknown module | `unknown_value` | `value` |

Example of a duplicate. With `details.entryId` the app can jump straight to
the existing entry:

```json
{
  "error": {
    "code": "DUPLICATE",
    "message": "Diese Datei hast du schon hochgeladen.",
    "details": {
      "entryId": "6727a1f3c2b4e5d6f7a8b9c0"
    }
  }
}
```

#### In the background

With the form field `mode=background` the app sends several files one
after another, each in its own request, without waiting for the reading.
This also works for `text`.

1. Steps 1 to 3 run in the request, as above: check, duplicate (`409`),
   daily limit (`429`).
2. The backend stores the original file and the entry with
   `status: processing` (the fields as in
   [processing status and review](#processing-status-and-review))
   and answers `202 Accepted`. One request thus takes about as long as the
   transfer of the file.
3. A single worker in the backend reads the accepted entries one after
   another, in the order they were accepted, for all users together: steps
   4 to 7 as above, with the same rules but more time (since 2026-12-25):
   the first model may read for 110 seconds and the second one for 120, one
   entry may take 5 minutes in all. Reading the original for the
   [verification](#verification) may take 2 minutes instead of 30 seconds
   (since 2026-12-30), for scans with many pages. At the end it stores the
   chunks, the words read from the original and the read values, and sets
   `status: ready` last. Its chunks can exist a moment before that (and
   after a crash until the next attempt), but a question only names `ready`
   entries as sources, so it never finds an entry that is not read
   ([3.6](#36-ask-a-question)).
4. If a step fails, the worker stores nothing of what it read, keeps the
   original file and sets `status: failed` with `error`. As before, a
   verification that finds nothing or cannot read the original never makes an
   entry fail. Since 2027-01-02 a fault of the program that one document
   triggers, in whatever part of the reading, does: this entry becomes `failed`
   with `INTERNAL_ERROR`, and the worker goes on with the next one; before, it
   ended the whole backend. After `MODEL_UNAVAILABLE` the upload is given back
   to the daily limit, as described in [daily limits](#daily-limits).
   **Exception, since 2026-12-03:** if the model is unavailable
   (`MODEL_UNAVAILABLE`, e.g. Gemini overloaded), the entry does **not**
   become `failed` at once. It stays `processing` and is read again after
   2, 10 and 30 minutes (`service.ModelWaitDelays`); only if the model is
   still unavailable after the last pause it becomes `failed`. Meanwhile
   other entries go on. The upload is given back once, at the first
   unavailable attempt. „Erneut versuchen“ (3.30) starts the pauses anew.
5. After a restart of the backend, entries still `processing` are read again
   from the start, in the same order. The worker reserves the entry it reads
   for 7 minutes (until 2026-12-25: 5), so a second backend on the same
   database never reads it too; the entry that was being read when the
   backend stopped is therefore read again at the latest 7 minutes after it
   was taken, while the other waiting entries go on at once. An entry that
   was started three times without finishing becomes `failed` with
   `INTERNAL_ERROR`, so no entry stays `processing` forever.

Reading takes about 20 to 60 seconds per document, a long one longer; with
one worker, 50 documents take about 15 to 50 minutes. The app does not have
to stay open: the backend reads on. While the app is in the foreground and
has entries in `processing`, it asks for their state with
`GET /entries?status=all` (3.2) or `GET /entries/{id}` (3.3), at most every
5 seconds.

**Response `202 Accepted`**

```http
Location: /api/v1/entries/6750a1b2c3d4e5f6a7b8c9d0
```

The body is the full entry in its `processing` form:

```json
{
  "id": "6750a1b2c3d4e5f6a7b8c9d0",
  "module": "health",
  "type": null,
  "documentDate": null,
  "documentDateSource": "document",
  "importedAt": "2026-12-03T09:12:44Z",
  "issuer": null,
  "fullText": "",
  "facts": [],
  "file": {
    "id": "6750a1b2c3d4e5f6a7b8c9d1",
    "fileName": "befund_2024_03.pdf",
    "mimeType": "application/pdf",
    "size": 211456,
    "sha256": "9b2e4c6a8d0f1e3a5c7b9d2f4e6a8c0b1d3f5a7c9e2b4d6f8a0c1e3b5d7f9a2c"
  },
  "corrections": [],
  "verification": {
    "status": "unchecked",
    "reason": "not_run",
    "source": null,
    "engine": null,
    "checkedAt": null,
    "confirmed": 0,
    "corrected": 0,
    "total": 0,
    "matchPercent": null,
    "fields": []
  },
  "status": "processing",
  "error": null,
  "needsReview": false,
  "reviewReasons": [],
  "reviewedAt": null
}
```

**Errors** in the request are only those of steps 1 to 3: `400`, `409`,
`413`, `415`, `429` and `500` as in the table above. `UNREADABLE`,
`EXTRACTION_FAILED` and `MODEL_UNAVAILABLE` come later, as `error` on the
entry. An unknown `mode` is `400 INVALID_REQUEST` (`details.field`:
`mode`).

Without `mode`, or with `mode=wait`, nothing changes: the upload stays
synchronous and its entry is `ready` (or nothing is stored). An older app
keeps working.

A failed entry:

```json
{
  "status": "failed",
  "error": {
    "code": "UNREADABLE",
    "message": "Darauf ist kein lesbares Dokument zu erkennen. Versuche es mit einem schärferen Foto."
  },
  "needsReview": false,
  "reviewReasons": [],
  "reviewedAt": null
}
```

### 3.2 List entries for the timeline

```http
GET /api/v1/entries?module=health&sort=documentDate&order=desc
```

**Request**

| Parameter | Values | Default |
|---|---|---|
| `module` | see [modules](#modules) | `health` |
| `sort` | `documentDate`, `importedAt` | `documentDate` |
| `order` | `desc`, `asc` | `desc` |
| `status` | (since 2026-12-03) `ready`, `all` | `ready` |
| `type` | (since 2027-01-01) one kind, or several with commas between them (`infusion,lab_report`) | all |

All parameters are optional. The list only contains the user's own entries
of the chosen module, never those of other users (see
[per-user data](#per-user-data)). Without parameters the newest document
from `health` comes first.

**Sorting rules**

1. Sort by the chosen field in the chosen order.
2. Entries without `documentDate` (`null`) are always **at the end** with
   `sort=documentDate`, regardless of the order. Among themselves they are
   sorted by `importedAt` descending.
3. For equal `documentDate`, `importedAt` decides in the same order, then
   `id`. This makes the order always unique.

These rules are covered by tests in the backend.

**Response `200 OK`**

```json
{
  "entries": [
    {
      "id": "6727a1f3c2b4e5d6f7a8b9c0",
      "module": "health",
      "type": "lab_report",
      "documentDate": "2026-10-14",
      "documentDateSource": "document",
      "importedAt": "2026-11-03T18:42:07Z",
      "issuer": "Labor Muster GmbH, Salzburg"
    },
    {
      "id": "6727a20bc2b4e5d6f7a8b9d4",
      "module": "health",
      "type": "doctor_letter",
      "documentDate": "2026-09-02",
      "documentDateSource": "document",
      "importedAt": "2026-11-03T18:50:12Z",
      "issuer": "Dr. Erika Beispiel, Allgemeinmedizin"
    },
    {
      "id": "6727a2a9c2b4e5d6f7a8b9e7",
      "module": "health",
      "type": "other",
      "documentDate": null,
      "documentDateSource": "document",
      "importedAt": "2026-11-03T19:01:44Z",
      "issuer": null
    }
  ],
  "count": 3
}
```

No entries: `200 OK` with `"entries": []` and `"count": 0`.

The prototype has no pagination. The list always contains all entries of
the module.

Since 2026-12-03: without `status`, or with `status=ready`,
the list only contains entries with status `ready`, as before; an older app
never sees an entry without `type`. With `status=all` it also contains the
entries that are `processing` or `failed`. These come **first**, regardless
of `sort` and `order`, the newest first by `importedAt` (with the same
`importedAt`, the larger `id` first): they have no date yet, and a failed
entry needs the user. `count` counts all entries in the list.

With `type` (since 2027-01-01), the list only contains entries of these
[kinds](#kinds-rows-and-own-dates-proposal-2026-12-26). An entry that is not
read yet has no type, so it is left out as soon as `type` is given, also
with `status=all`. An unknown kind, or one that is not switched on, is
`400 INVALID_PARAMETER` with `details.parameter` `type` and `details.value`,
the first kind of the list that is not allowed. The short form does not change.

**Errors**

| HTTP | Code | Note |
|---|---|---|
| 400 | `INVALID_PARAMETER` | e.g. `sort=issuer`, an unknown `module` or an unknown `status` |
| 500 | `INTERNAL_ERROR` | |

```json
{
  "error": {
    "code": "INVALID_PARAMETER",
    "message": "Unbekannte Sortierung. Erlaubt sind documentDate und importedAt.",
    "details": { "parameter": "sort", "value": "issuer" }
  }
}
```

### 3.3 Get an entry

```http
GET /api/v1/entries/6727a1f3c2b4e5d6f7a8b9c0
```

**Request**

No body. `{id}` is the ID of the entry.

**Response `200 OK`**

The full entry including `fullText` and `corrections`, exactly like the
example in [section 2](#full-entry), in every
status; while `processing` or `failed` in the form shown in
[3.1](#in-the-background).

**Errors**

| HTTP | Code | Note |
|---|---|---|
| 400 | `INVALID_ID` | `{id}` is not a valid ObjectId |
| 404 | `ENTRY_NOT_FOUND` | No entry with this ID, or it belongs to another user |
| 500 | `INTERNAL_ERROR` | |

### 3.4 Get the original file

```http
GET /api/v1/entries/6727a1f3c2b4e5d6f7a8b9c0/file
```

The app uses this to show the original next to the recognized values. This
makes it possible to check whether the vision LLM read correctly.

The file is only returned if the entry belongs to the user; the backend
also checks the owner stored with the file itself. This works in every
status of the entry: the file is stored before it is read.

**Response `200 OK`**

The file as binary data, not JSON.

```http
Content-Type: application/pdf
Content-Length: 184320
Content-Disposition: inline; filename=befund_oktober.pdf
X-Content-Type-Options: nosniff
Cache-Control: private, no-store
```

For a text import it is the text with
`Content-Type: text/plain; charset=utf-8` and `filename=text.txt`.

- `Content-Disposition` follows RFC 6266: quotes only if the name needs
  them; names with umlauts come as `filename*=utf-8''…` (percent-encoded).
  The app therefore reads the header with an RFC-compliant parser instead of
  expecting the example literally.
- `X-Content-Type-Options: nosniff`: the content is only treated as the
  given type, never guessed.
- `Cache-Control: private, no-store`: the original file must not end up in
  any cache (proxy, HTTP cache). If the app wants to show the document
  offline, it stores it deliberately itself.

**Errors** (as JSON as in section 1)

| HTTP | Code | Note |
|---|---|---|
| 400 | `INVALID_ID` | |
| 404 | `ENTRY_NOT_FOUND` | No entry with this ID, or it belongs to another user |
| 500 | `INTERNAL_ERROR` | |

### 3.5 Correct recognized values

```http
PATCH /api/v1/entries/6727a1f3c2b4e5d6f7a8b9c0
Content-Type: application/json
```

**Request**

The body contains only the fields that should change. Missing fields stay
unchanged.

| Field | Type | Note |
|---|---|---|
| `type` | String | One of the allowed types of the entry's module (section 2). `null` is not allowed. |
| `documentDate` | String or `null` | Format `YYYY-MM-DD`, must be a valid calendar date. `null` removes the date. |
| `issuer` | String or `null` | `null` removes the issuer. |
| `facts` | List | Per item `id` plus `value` and/or `unit`. `"unit": null` removes the unit. `"value": null` is not allowed; a fact always has a value. Since 2027-01-01 also `context`, `date` and `remove`, and items without `id`, see [below](#kinds-own-dates-and-added-values). |

`fullText` is not correctable in the prototype and leads to
`400 FIELD_NOT_CORRECTABLE` (extension see [open points](#4-open-points)).
The same applies to `id`, `module`, `importedAt`, `file`, `corrections` and
the `name` of a fact (`facts.<id>.name`). A recognized fact cannot be deleted.

Further rules:

- **Whitespace** at the start and end is removed, as on upload. If nothing
  remains for `issuer` or `unit`, this counts as `null`. An empty `value` is
  an error.
- **Each fact `id`** may appear only once. An item with an `id` that changes
  nothing is an error.
- **An empty body** (`{}`) is an error. A request whose values already
  apply, however, is valid: the response is `200` with the unchanged entry,
  and no correction is created.
- **A date from the import day** (`documentDateSource: "import"`, since
  2026-11-23): the model recognized no date, so a request that contains
  `documentDate` first sets the date back to `null` and
  `documentDateSource` to `document`; then the normal rules apply. A date,
  also the import day itself, becomes a correction with
  `"recognized": null`. `null` removes the date without a correction, and
  the entry is stored (it no longer has the import day). A request without
  `documentDate` keeps the mark.

```json
{
  "documentDate": "2026-10-15",
  "facts": [
    { "id": "f2", "value": "6,8" }
  ]
}
```

**Processing in the backend**

1. Check the request. If any part is invalid, the backend changes nothing.
2. Write the new values into the fields.
3. Maintain `corrections` according to the rules in section 2. A field
   whose value does not change creates no correction. All corrections of
   one request get the same `correctedAt`.

Corrections only change `type`, `documentDate` (and with it
`documentDateSource`), `issuer` and `facts`. The chunks and embeddings for
search stay unchanged because they are derived from `fullText`.

If at least one value changed, the backend checks the entry again
([verification](#verification)) against the words stored at upload (or
against `fullText` for a text import). This needs no new OCR run. A
corrected field gets `corrected_confirmed` if the corrected value appears
in the original, otherwise `corrected_unconfirmed`. An `unchecked` entry
stays `unchecked`.

**Response `200 OK`**

The updated full entry as it is stored, with what another request stored in
the meantime, e.g. a review ([3.31](#331-mark-an-entry-as-reviewed);
"Concurrent corrections" in section 4). Excerpt for the example above:

```json
{
  "id": "6727a1f3c2b4e5d6f7a8b9c0",
  "module": "health",
  "type": "lab_report",
  "documentDate": "2026-10-15",
  "documentDateSource": "document",
  "importedAt": "2026-11-03T18:42:07Z",
  "issuer": "Labor Muster GmbH, Salzburg",
  "fullText": "Labor Muster GmbH\nMusterstraße 1, 5020 Salzburg\n\nLaborbefund vom 14.10.2026\nPatient: Max Mustermann, geb. 01.01.1990\n\nHämoglobin 14,2 g/dl (Ref. 13,5-17,5)\nLeukozyten 6,3 G/l (Ref. 4,0-10,0)\nCRP <0,5 mg/dl (Ref. <0,5)\nBefundart: Blutbild klein",
  "facts": [
    { "id": "f1", "name": "Hämoglobin", "value": "14,2", "unit": "g/dl" },
    { "id": "f2", "name": "Leukozyten", "value": "6,8", "unit": "G/l" },
    { "id": "f3", "name": "CRP", "value": "<0,5", "unit": "mg/dl" },
    { "id": "f4", "name": "Befundart", "value": "Blutbild klein" }
  ],
  "file": {
    "id": "6727a1f3c2b4e5d6f7a8b9c1",
    "fileName": "befund_oktober.pdf",
    "mimeType": "application/pdf",
    "size": 184320,
    "sha256": "3f8a1c0e9b7d2f4a6c5e8b1d0a9f7e3c2b4d6a8f0e1c3b5d7a9f2e4c6b8d0a1f"
  },
  "corrections": [
    {
      "field": "documentDate",
      "recognized": "2026-10-14",
      "corrected": "2026-10-15",
      "correctedAt": "2026-11-03T19:05:31Z"
    },
    {
      "field": "facts.f2.value",
      "recognized": "6,3",
      "corrected": "6,8",
      "correctedAt": "2026-11-03T19:05:31Z"
    }
  ]
}
```

**Errors**

| HTTP | Code | Note |
|---|---|---|
| 400 | `INVALID_ID` | |
| 400 | `INVALID_REQUEST` | e.g. `"documentDate": "15.10.2026"`, unknown field, unknown `type`, wrong JSON type, `null` for `type` or `value`, empty `value`, fact without `id`, duplicate fact `id`, fact without change, empty body. `details.field` names the field (e.g. `facts.f2.value`), `details.value` the rejected value, for fact errors without a field `details.factId` the ID. (Since 2026-12-04) A duplicate fact `id` and a fact without change also get `details.field`: `facts` (next to `details.factId`), and every error with `details.field` gets `details.reason` (table below). |
| 400 | `FIELD_NOT_CORRECTABLE` | e.g. `fullText`, `module`, `importedAt`, `file`, `facts.<id>.name`. `details.field` names the field. |
| 404 | `ENTRY_NOT_FOUND` | No entry with this ID, or it belongs to another user; nothing is changed |
| 404 | `FACT_NOT_FOUND` | `details.factId` names the unknown ID |
| 409 | `ENTRY_NOT_READY` | (since 2026-12-03) The entry is `processing` or `failed`; `details.status`. Nothing is changed. |
| 500 | `INTERNAL_ERROR` | |

If a date has the right format but does not exist (`"2026-02-31"`), the
message is „Das Dokumentdatum ist kein gültiges Kalenderdatum.“ If a request
contains several errors, the backend reports only one of them.

`details.reason` for `INVALID_REQUEST` (since 2026-12-04; see
[reasons for field errors](#reasons-for-field-errors)).
The body not being a JSON object and an empty body have no `field` and no
`reason`. `FIELD_NOT_CORRECTABLE` is a code of its own and has no `reason`.

| `details.field` | Case | `reason` | Other `details` |
|---|---|---|---|
| the field, e.g. `foo`, `facts.f2.foo` | Unknown field | `unknown_field` | – |
| `type` | `null` | `required` | – |
| `type` | Not a string | `wrong_type` | `value` |
| `type` | Unknown type in the module | `unknown_value` | `value` |
| `documentDate` | Neither a string nor `null` | `wrong_type` | `value` |
| `documentDate` | Not `YYYY-MM-DD`, or the day does not exist | `invalid_format` | `value` |
| `issuer` | Neither a string nor `null` | `wrong_type` | `value` |
| `facts` | Not a list, or an element is not an object | `wrong_type` | – |
| `facts` | A fact without `id`, `field` and `name`, or an `id` that is no text or empty | `required` | – |
| `facts` | The same fact `id` twice | `duplicate` | `factId` |
| `facts` | A fact with an `id` and nothing to change | `no_change` | `factId` |
| `facts.<id>.value` | `null`, or empty after trimming | `required` | `value` (if empty) |
| `facts.<id>.value` | Not a string | `wrong_type` | `value` |
| `facts.<id>.unit` | Neither a string nor `null` | `wrong_type` | `value` |

```json
{
  "error": {
    "code": "INVALID_REQUEST",
    "message": "Das Dokumentdatum muss im Format JJJJ-MM-TT angegeben werden.",
    "details": { "field": "documentDate", "value": "15.10.2026" }
  }
}
```

#### Kinds, own dates and added values

Implemented since 2027-01-01 (proposal of 2026-12-26). An app from before sends
none of it and gets the same answers as before.

- **`type`** also takes the new
  [kinds](#kinds-rows-and-own-dates-proposal-2026-12-26), each once it is
  switched on.
- **`facts[].context`**: `blood`, `urine`, `other` or `null` (the document
  does not say, or it is no laboratory value). The backend changes the label
  behind the name with it („Kreatinin“ ↔ „Kreatinin (Urin)“), so the value
  moves to the other series of the
  [values over time](#332-values-over-time). `other` counts here also if the
  document names no material. The printed name never changes: „Kreatinin im
  Harn“ keeps its name and with it its series. A name that is printed with
  the very label („Kreatinin (Urin)“) cannot be told apart from one where the
  backend put it there, so another `context` takes it away.
- **`facts[].date`**: `YYYY-MM-DD` or `null` (`documentDate` counts).
- **Adding a value:** an item without `id`. It has either `field` and
  `value`, this is how the user fills an empty field, or `name` and `value`
  for a value the document names itself, e.g. a lab value the model missed:
  `{ "name": "Ferritin", "value": "18", "unit": "µg/l" }`. In both cases
  `unit`, `row`, `date` and `context` if there is one; `context` puts its
  label behind the name, as in a correction. With `field`, its `name` is the
  German name of the field
  ([section 2](#kinds-rows-and-own-dates-proposal-2026-12-26), rule 4).
  The value stands at the end of `facts` with the next free ID: one above the
  highest ID the entry has when the request arrives. The correction
  `facts.<id>.value` with `"recognized": null` says that a person entered it.
  It is the only item in `corrections` for this value: if the value is
  corrected later, `corrected` in it is the new one, and another `unit`,
  `date` or `context` adds no item, because nothing was recognized there.
  It is checked like a corrected value: `corrected_confirmed` if it is found
  in the original, otherwise `corrected_unconfirmed`. Questions do not find
  it, because they search `fullText`, which stays as it is.
- **The same addition twice** is stored once, e.g. if the first answer got
  lost: an item equal in `field` or `name`, `value`, `unit`, `row`, `date`
  and `context` to a value a person added before adds nothing, and the answer
  is `200` with the entry as it is. Twice in one request counts as once.
- **Removing an added value:** `{ "id": "f5", "remove": true }` removes a
  value that a person added, with its corrections. Sent again, it is
  `404 FACT_NOT_FOUND`: the value is gone. A recognized value cannot be
  removed: `400 FIELD_NOT_CORRECTABLE`, `details.field` `facts.<id>`.
- Not in the first version: changing the `field` or `row` of a fact
  (`400 FIELD_NOT_CORRECTABLE`).

Correcting and adding in one request, for the card in section 2:

```json
{
  "facts": [
    { "id": "f3", "date": "2026-03-10" },
    { "id": "f4", "date": "2026-03-10" },
    { "field": "next", "value": "07.09.2026" }
  ]
}
```

In the answer (excerpt):

```json
{
  "facts": [
    { "id": "f5", "name": "Nächster Termin", "value": "07.09.2026", "field": "next" }
  ],
  "corrections": [
    {
      "field": "facts.f3.date",
      "recognized": "2026-03-09",
      "corrected": "2026-03-10",
      "correctedAt": "2026-12-26T09:31:12Z"
    },
    {
      "field": "facts.f4.date",
      "recognized": "2026-03-09",
      "corrected": "2026-03-10",
      "correctedAt": "2026-12-26T09:31:12Z"
    },
    {
      "field": "facts.f5.value",
      "recognized": null,
      "corrected": "07.09.2026",
      "correctedAt": "2026-12-26T09:31:12Z"
    }
  ]
}
```

A complete request with its answer, which corrects a date, fills an empty
field and removes an added value:
[examples/patch_infusion_card.json](examples/patch_infusion_card.json). It
applies to the entry in
[examples/entry_infusion_card.json](examples/entry_infusion_card.json).

More cases of `INVALID_REQUEST`; a wrong JSON type is `wrong_type` as
everywhere. An added value has no ID yet, so its path has none:

| `details.field` | Case | `reason` |
|---|---|---|
| `facts` | A fact with `id` and none of `value`, `unit`, `context`, `date`, `remove` | `no_change` |
| `facts.<id>.context`, `facts.context` | None of `blood`, `urine`, `other` | `unknown_value` |
| `facts.<id>.date`, `facts.date` | Not `YYYY-MM-DD`, or the day does not exist | `invalid_format` |
| `facts.<id>.remove` | Anything but `true` | `wrong_type` |
| `facts.<id>.<key>` | Any other known key beside `remove`, e.g. `facts.f5.value` | `not_allowed` |
| `facts.field` | The kind of the entry has no such field (if the request changes `type`, the new kind counts) | `unknown_value` |
| `facts.field` | `null` | `required` |
| `facts.name` | `field` and `name` in one item | `not_allowed` |
| `facts.name` | `null`, or empty after trimming | `required` |
| `facts.remove` | In an item without `id` | `not_allowed` |
| `facts.value` | Missing, `null`, or empty after trimming | `required` |
| `facts.row` | Not a whole number | `wrong_type` |
| `facts.row` | Below 1 | `out_of_range`, `min` 1 |

An item with none of `id`, `field` and `name` stays `facts`, `required`.

### 3.6 Ask a question

```http
POST /api/v1/questions
Content-Type: application/json
```

**Request**

| Field | Type | Note |
|---|---|---|
| `question` | String | Required, at most 500 characters |
| `module` | String | Optional, default `health`. Only the user's own documents of this module are searched. |

```json
{
  "question": "Welchen Hämoglobinwert hatte ich im Oktober?",
  "module": "health"
}
```

**Processing in the backend**

1. Check the question and the module.
2. If the search index is being rebuilt (e.g. after an update of its
   definition), stop with `503 MODEL_UNAVAILABLE` (see below). This happens
   before any model call and does not count against the daily limit.
3. Count the question against the user's daily limit `questions`. At the
   limit the backend stops with `429 LIMIT_REACHED` (see
   [daily limits](#daily-limits)). If a model is then unavailable, the
   question is given back to the limit.
4. Compute the embedding of the question.
5. Find the best-matching chunks of the user's own entries in the module
   via Atlas Vector Search (at most 5). The search itself filters by user
   and module, so chunks of other users are never candidates.
6. First layer: chunks with a score below 0.82 are dropped (coarse filter,
   calibrated on 2026-11-04 with `backend/cmd/calibrate`, see the comment on
   `core.MinScore`), as are chunks whose entry no longer exists or does not
   belong to the user. If none remains, the backend answers with the fixed
   sentence (see below) without calling the language model.
7. Otherwise the language model gets the question and only these chunks. It
   answers only from these chunks and sets references like `[1]`. If the
   chunks do not answer the question, it answers with the fixed sentence.
   Since 2026-12-09 the model answers in the language of the
   request ([language of a request](#language-of-a-request)); quotes from
   the documents stay as they are written there. The model's own wording
   of "nothing found" does not matter: step 8 decides by the references,
   and the backend then sets its fixed sentence in the language of the
   request.
8. Second layer: if the answer contains no valid reference, it counts as
   "nothing found" (fixed sentence, `found: false`). An answer without
   sources never reaches the app. Otherwise references to a number that no
   source has leave the text: a list keeps its valid numbers (`[1, 4]`
   with 3 sources becomes `[1]`), and a reference without a valid number is
   removed where the text around it cannot read differently afterwards
   (`14,2 [4].` becomes `14,2.`). Everywhere else it stays as the model
   wrote it, e.g. in `12 [4]34`, so a reference without a source can still
   be in the text. The app shows it as plain text, not as a link.

**While the search index is being rebuilt**, questions do not work. The
backend answers `503 MODEL_UNAVAILABLE` with the message „Die Suche wird
gerade aktualisiert. Bitte versuche es in ein paar Minuten erneut.“ instead
of an answer, never „nothing found“. Usually the backend knows this before
step 3; then the question costs nothing and does not count. If it only
notices in step 5, the embedding of step 4 has already been computed and
the question counts. Upload, timeline and everything else work normally
meanwhile.

`sources` only contains the chunks the answer actually refers to. The
numbers `number` are not necessarily without gaps (e.g. only `1` and `3`);
every one of them is referenced in the text.

The answer is based on `fullText`. Corrections to `facts` do not change it.

Since 2026-12-03 only entries with status `ready` are
sources. The chunks of an entry that is still being read can exist a moment
before it becomes `ready` (and after a crash of the backend until the next
attempt); the backend leaves out every chunk whose entry is not `ready`. A
question never finds an entry that is still being read or whose reading
failed.

**Response `200 OK` with a hit**

```json
{
  "answer": "Im Laborbefund der Labor Muster GmbH vom 14.10.2026 steht: Hämoglobin 14,2 g/dl [1].",
  "found": true,
  "sources": [
    {
      "number": 1,
      "entryId": "6727a1f3c2b4e5d6f7a8b9c0",
      "module": "health",
      "type": "lab_report",
      "issuer": "Labor Muster GmbH, Salzburg",
      "documentDate": "2026-10-14",
      "excerpt": "Hämoglobin 14,2 g/dl (Ref. 13,5-17,5)"
    }
  ]
}
```

| Field | Type | Note |
|---|---|---|
| `answer` | String | Answer text in the language of the request ([language of a request](#language-of-a-request)). References `[n]` point to `sources[].number`. |
| `found` | Boolean | `false` if no matching chunk was found |
| `sources` | List | Chunks used. The app opens the entry via `entryId`. |
| `sources[].module` | String | Module of the entry. A `type` is only unique together with the module (e.g. `prescription`). |
| `sources[].excerpt` | String | The chunk from the full text the answer is based on |

`documentDate` and `issuer` in `sources` show the current values of the
entry, including corrected ones.

**Response `200 OK` without a hit**

No hit is not an error. Without the header `Accept-Language` the answer is
always literally:

```json
{
  "answer": "Dazu finde ich nichts in deinen Dokumenten.",
  "found": false,
  "sources": []
}
```

The app decides by `found`, never by the text of `answer`. With
`found: false` it shows its own sentence in the language of the app instead
of `answer`. `answer` is the fixed sentence in the language of the request
(since 2026-12-09); without the header it is the German sentence above, with
`en` "I can't find anything about that in your documents."

**Errors**

| HTTP | Code | Note |
|---|---|---|
| 400 | `INVALID_REQUEST` | Body is not valid JSON, unknown field, or unknown `module` (`details.field`, `details.value`). (Since 2026-12-04) Unknown `module`: `details.reason`: `unknown_value`; the other cases have no `field` and no `reason`. |
| 400 | `QUESTION_MISSING` | Field missing, empty or only whitespace |
| 400 | `QUESTION_TOO_LONG` | Over 500 characters |
| 429 | `LIMIT_REACHED` | Daily limit reached, `details.limit`: `questions` (see [daily limits](#daily-limits)) |
| 503 | `MODEL_UNAVAILABLE` | Embedding or language model unreachable, or the language model returns no usable answer (e.g. empty or blocked). Also while the search index is being rebuilt, then with the message „Die Suche wird gerade aktualisiert. Bitte versuche es in ein paar Minuten erneut.“ |
| 500 | `INTERNAL_ERROR` | |

### 3.7 Delete an entry

```http
DELETE /api/v1/entries/6727a1f3c2b4e5d6f7a8b9c0
```

**Request**

No body. `{id}` is the ID of the entry.

**Processing in the backend**

1. Delete the entry's chunks with their embeddings.
2. Delete the stored words of the original (collection `ocr`).
3. Delete the original file.
4. Delete the entry.
5. Delete the stored words once more: a check by `cmd/ocrcheck -write` may
   have stored them between steps 2 and 4. The chunks too: the worker may
   have read the entry in between, since 2027-01-01 also one that was `ready`
   ([3.30](#reading-a-ready-entry-again)). The entry is gone already, so a
   failure here is only logged, and the delete counts as done.

(Proposal, stage 2, 2026-11-23: before step 4 the backend also deletes the routine
logs confirmed from this entry (`source: entry`, this `entryId`). Pending
routine suggestions are part of the entry and go with it. See
[routine suggestions](#routine-suggestions-proposal-stage-2).)

Of the parts, the entry comes **last**. If one of the steps 1–4 fails, the
backend responds with `500 INTERNAL_ERROR` and the entry stays visible.
Calling again cleans up the rest. If the app drops the connection after
deleting has started, it still runs to completion.

Afterwards the same file can be uploaded again, because its hash is no
longer stored.

Since 2026-12-03 deleting works in every status. If the
entry is `processing`, the worker still finishes reading it (a running
model call is not stopped), but stores nothing: its final update finds no
entry, and it removes whatever it had already stored, also when the
backend is stopped at that moment (if the database answers before the
backend ends). The upload is not given back to the daily limit.

**Response `204 No Content`**

No body.

**Errors**

| HTTP | Code | Note |
|---|---|---|
| 400 | `INVALID_ID` | |
| 404 | `ENTRY_NOT_FOUND` | Also when deleting the same entry a second time, and for an entry of another user (nothing is deleted) |
| 500 | `INTERNAL_ERROR` | |

### 3.8 Status (health check)

```http
GET /api/v1/status
```

Checks whether the backend is running and MongoDB is reachable. Calls no
model and therefore costs nothing. The path is deliberately not `/health`,
so it is not confused with the module `health`.

One of the two endpoints that work without a token (see
[login and tokens](#login-and-tokens)), so that monitoring and the app can
check the server before a login. It returns nothing about users or entries.

**Response `200 OK`**

```json
{
  "status": "ok",
  "database": "ok",
  "speech": "ok"
}
```

**Response `503 Service Unavailable`** if MongoDB does not respond:

```json
{
  "status": "error",
  "database": "unreachable",
  "speech": "ok"
}
```

`speech` (since 2026-11-12) tells whether transcription (3.9) works right
now:

| `speech` | Meaning |
|---|---|
| `ok` | The speech recognition answers |
| `unavailable` | Switched on, but the speech recognition or `ffmpeg` does not answer; `POST /transcriptions` gives `503` |
| `off` | Switched off on this server (`SPEECH_ENGINE=none`) |

The HTTP status depends only on the database. The app can use `speech` to
hide or disable the microphone button.

This endpoint deliberately does not use the error format from section 1, so
monitoring tools can read both cases the same way.

### 3.9 Transcribe a recording

Since 2026-11-12. Turns a spoken note (e.g. a "spoken doctor's letter"
after a visit) into text. The backend **only returns the text**: no entry
is created, the recording is **not stored**, and there is no duplicate
check. The flow in the app:

1. Record, then send the recording here.
2. Show the returned `text` to the user for checking and editing. It is
   unchecked machine output.
3. Only when the user confirms: send the (edited) text with
   `POST /api/v1/entries` and the form field `text` (3.1, text import,
   unchanged). From there on it is an ordinary text import.
4. Delete the local recording on the phone.

```http
POST /api/v1/transcriptions
Content-Type: multipart/form-data; boundary=----lifelog
```

**Request**

| Form field | Note |
|---|---|
| `audio` | Exactly one recording |

```http
------lifelog
Content-Disposition: form-data; name="audio"; filename="notiz.m4a"
Content-Type: audio/mp4

<binary data>
------lifelog--
```

Allowed formats. The backend recognizes the format from the content, not
from the file name or the `Content-Type`:

| MIME type | Format | Typical source |
|---|---|---|
| `audio/mp4` | M4A / MP4 with AAC | iOS (Voice Memos, AVAudioRecorder), Android, Flutter package `record` (default) |
| `audio/3gpp` | 3GP | older Android recorders |
| `audio/amr` | AMR | older Android recorders |
| `audio/wav` | WAV | `record` with `AudioEncoder.wav` |
| `audio/ogg` | OGG (Opus, Vorbis) | messengers, Android |
| `audio/webm` | WebM (Opus) | Android, browsers |
| `audio/mpeg` | MP3 | other apps |
| `audio/flac` | FLAC | other apps |

Limits:

- At most **10 MB** and at most **5 minutes**. Recordings shorter than
  0.5 seconds count as "no speech".
- Recommended for the app: package `record` with `AudioEncoder.aacLc`
  (M4A), mono, 16 kHz, about 32 kbit/s. A minute is then about 240 KB.
- Language (since 2026-12-09): a hint taken from
  `Accept-Language` ([language of a request](#language-of-a-request);
  without the header `de`). With Gemini it is a hint in the prompt. With
  Whisper only `de` is passed as the parameter `language`; for any other
  hint Whisper detects the language itself (`auto`), because a fixed
  other language makes it translate the speech. It only tells the speech
  recognition which language to expect: the text is never translated, and
  a recording in another language is written down as spoken (as well as
  the model can with the wrong hint). Without the header the hint is
  German, as before.

The call is **synchronous** and can take up to about 120 seconds (time
limit of the backend). The app sets its HTTP timeout for this call to at
least 130 seconds and shows a loading indicator.

**Response `200 OK`**

```json
{
  "text": "Arztbrief vom 12. November 2026. Kniegelenk rechts, leichter Erguss. Ibuprofen 400 Milligramm dreimal täglich für eine Woche.",
  "durationSeconds": 21.4,
  "language": "de",
  "engine": "whisper.cpp large-v3-turbo"
}
```

| Field | Type | Note |
|---|---|---|
| `text` | String | Recognized text, never empty (no speech → `422 NO_SPEECH`). Sentences separated by a space; how numbers and units are written ("400 Milligramm" or "400 mg") depends on the model. |
| `durationSeconds` | Number | Length of the recording in seconds, one decimal |
| `language` | String | The language hint used, as a base language (e.g. `de`, `en`); not detected from the recording. From `Accept-Language` (since 2026-12-09), without the header `de`. |
| `engine` | String | Program and model, for display and support |

**Errors**

| HTTP | Code | Note | `message` |
|---|---|---|---|
| 400 | `FILE_MISSING` | No field `audio`, or it is empty | Bitte eine Aufnahme mitschicken. |
| 400 | `INVALID_REQUEST` | More than one `audio` field (`details.field`: `audio`; since 2026-12-04 `details.reason`: `too_many`, `details.max`: `1`) | Bitte genau eine Aufnahme mitschicken. |
| 413 | `FILE_TOO_LARGE` | Over 10 MB | Die Aufnahme ist größer als 10 MB. |
| 413 | `AUDIO_TOO_LONG` | Over 5 minutes; `details.maxSeconds`: `300` | Die Aufnahme ist länger als 5 Minuten. Bitte kürzer sprechen oder aufteilen. |
| 415 | `UNSUPPORTED_FILE_TYPE` | Not one of the formats above | Dieses Audioformat wird nicht unterstützt. Erlaubt sind M4A, 3GP, AMR, WAV, OGG, WebM, MP3 und FLAC. |
| 422 | `UNREADABLE` | Damaged, or no audio track | Die Aufnahme lässt sich nicht abspielen. |
| 422 | `NO_SPEECH` | Silence, noise only, or shorter than 0.5 s | In der Aufnahme ist keine Sprache zu hören. |
| 429 | `LIMIT_REACHED` | Daily limit reached, `details.limit`: `transcriptions` (since 2026-11-18, see [daily limits](#daily-limits)). Counted after the checks of size and format, before ffmpeg and Whisper; given back if the speech recognition is then unavailable (`503`). | Du hast dein Tageslimit erreicht. Morgen geht es weiter. |
| 503 | `MODEL_UNAVAILABLE` | Speech recognition or `ffmpeg` not reachable, or the time limit was exceeded | Die Spracherkennung ist gerade nicht erreichbar. Bitte später noch einmal versuchen. |
| 503 | `UPLOAD_TIMEOUT` | (since 2026-12-17) The form did not arrive completely within 5 minutes. Nothing is counted; send it again. | Die Übertragung hat zu lange gedauert. Bitte noch einmal versuchen. |
| 500 | `INTERNAL_ERROR` | Unexpected error | |

**How the backend does it** (for understanding; not part of the contract):

1. Check size and format.
2. Convert with `ffmpeg` to 16 kHz mono PCM, the format Whisper needs. The
   recording lies in a temporary file for these few seconds (an M4A from
   iOS cannot be read through a pipe); the file is deleted right after,
   also on errors. Nothing else is written.
3. Check the length (5 minutes) and the loudness: if there is less than
   0.3 seconds of sound above the noise floor, the answer is `NO_SPEECH`
   without asking Whisper at all. Whisper is known to invent sentences in
   silence ("Untertitel im Auftrag des ZDF").
4. Whisper (whisper.cpp, model large-v3-turbo, running locally as its own
   server) with voice activity detection (only parts with speech are
   decoded), language `de` or, for any other hint, `auto` (see above),
   temperature 0, and for German a list of general medical terms as prompt
   (`whisper.Vocabulary`, since 2026-11-12; see docs/speech/README.md; it
   is German sample text and would pull other languages towards German).
   With `SPEECH_ENGINE=gemini` (since 2026-11-20, for servers without a
   GPU, where Whisper needs about 40 s per 30-second window) the read
   model (`GEMINI_MODEL`, paid tier) writes the text instead, word for
   word, with the same list as a hint for spellings. Steps 1–3 and 5 stay
   the same, so silence still costs no model call. `engine` is then e.g.
   `"Gemini gemini-3.8-flash"`.
5. Remove known phantom sentences and repeated identical segments; if
   nothing is left, `NO_SPEECH`.

The server log contains only length, size and result codes, never the
text.

### 3.10 Log in

Since 2026-11-18. Besides `/status` the only endpoint that works without a
token.

```http
POST /api/v1/auth/login
Content-Type: application/json
```

**Request**

| Field | Type | Note |
|---|---|---|
| `username` | String | Required. The backend removes whitespace at the edges and converts it to lowercase, so `Tester01 ` logs in as `tester01` (phone keyboards often start with a capital letter). |
| `password` | String | Required. Taken exactly as sent, not trimmed. |

The body is at most 4 KB. Unknown fields are an error.

```json
{
  "username": "tester01",
  "password": "h4Pq8sZt2kXw"
}
```

**Response `200 OK`**

```http
Cache-Control: no-store
```

```json
{
  "token": "q3Xv9LmT0bR7sYk2WcN8pZ4hJ6dF1gA5eU0iO3rK7tM",
  "expiresAt": "2026-12-18T09:15:42Z",
  "mustChangePassword": true,
  "user": {
    "id": "673b0c1fa2d4e5f6a7b8c9d0",
    "username": "tester01",
    "displayName": "tester01",
    "consentVersion": null
  }
}
```

| Field | Type | Note |
|---|---|---|
| `token` | String | Opaque, 43 characters. Sent as `Authorization: Bearer <token>` with every further request. Only in this response; the backend cannot show it again. |
| `expiresAt` | String | RFC 3339, UTC. 180 days after the login (since 2026-12-25; a login from before keeps its date). |
| `mustChangePassword` | Boolean | `true` for a start password. The app then asks for a new password ([3.14](#314-change-the-password)) before anything else. |
| `user` | Object | `id` (ObjectId), `username`, `displayName`, `consentVersion` (since 2026-11-18), as in [3.12](#312-get-the-logged-in-user) |

`Cache-Control: no-store`: the response contains the token and must not end
up in any cache.

**Failed attempts**

A failed attempt is a login with an unknown username, a wrong password or
a disabled account, and a wrong `currentPassword` when changing the
password ([3.14](#314-change-the-password)). The backend counts them in
two ways:

1. **Per username and IP address:** 5 failed attempts for the same username
   from the same IP address within 15 minutes lock this combination for
   1 minute. Every further lock doubles the time (2, 4, 8 minutes, at most
   15 minutes). After one hour without a failed attempt, or after a
   successful login, the next lock starts at 1 minute again. Someone
   guessing from another IP address therefore cannot lock out an account.
2. **Per IP address,** whatever the username: 30 failed attempts within
   15 minutes lock this address for 15 minutes. IPv6 addresses count per
   /64 network.

During a lock the backend answers `429 TOO_MANY_ATTEMPTS` without checking
the password, even if it is correct. The header `Retry-After` and
`details.retryAfterSeconds` give the remaining wait in seconds, rounded up;
both have the same value. The `message` names no fixed time, because the
wait grows.

The IP address is the address of the connection. Behind a reverse proxy
(e.g. Caddy) the backend takes the client address from `X-Forwarded-For`,
but only if the proxy is configured as trusted (backend/README.md). The
counters live in the backend's memory; a restart resets them.

An unknown username takes as long as a known one (the backend compares
against a dummy hash), so neither the response nor its timing reveals
whether an account exists.

**Errors**

| HTTP | Code | Note | `message` |
|---|---|---|---|
| 400 | `INVALID_REQUEST` | Body is not a JSON object, larger than 4 KB, or has an unknown field; `username` or `password` missing, empty or not a string | Bitte Benutzername und Passwort schicken. |
| 401 | `INVALID_CREDENTIALS` | Unknown username, wrong password, disabled account, or a password longer than 72 bytes. Always the same message, so the response does not reveal which. | Benutzername oder Passwort stimmt nicht. |
| 429 | `TOO_MANY_ATTEMPTS` | Too many failed attempts, see above. Header `Retry-After`, `details.retryAfterSeconds` | Zu viele Fehlversuche. Bitte versuche es in einigen Minuten erneut. |
| 500 | `INTERNAL_ERROR` | | |

```http
HTTP/1.1 429 Too Many Requests
Retry-After: 60
```

```json
{
  "error": {
    "code": "TOO_MANY_ATTEMPTS",
    "message": "Zu viele Fehlversuche. Bitte versuche es in einigen Minuten erneut.",
    "details": { "retryAfterSeconds": 60 }
  }
}
```

### 3.11 Log out

Since 2026-11-18.

```http
POST /api/v1/auth/logout
Authorization: Bearer q3Xv9LmT0bR7sYk2WcN8pZ4hJ6dF1gA5eU0iO3rK7tM
```

No body.

**Response `204 No Content`**

The token of this device is invalid afterwards; a further request with it
gets `401 UNAUTHORIZED`. Other devices of the same account stay logged in.
Logout also works while `mustChangePassword` is `true`. The app deletes its
stored token in any case, also if this request fails.

**Errors**

| HTTP | Code | Note |
|---|---|---|
| 401 | `UNAUTHORIZED` | Token missing or no longer valid (section 1) |
| 500 | `INTERNAL_ERROR` | |

### 3.12 Get the logged-in user

Since 2026-11-18. Also works while `mustChangePassword` is `true`.

```http
GET /api/v1/me
Authorization: Bearer q3Xv9LmT0bR7sYk2WcN8pZ4hJ6dF1gA5eU0iO3rK7tM
```

**Response `200 OK`**

```json
{
  "id": "673b0c1fa2d4e5f6a7b8c9d0",
  "username": "tester01",
  "displayName": "Erika",
  "mustChangePassword": false,
  "consentVersion": "2026-11-18",
  "timeZone": "Europe/Vienna"
}
```

| Field | Type | Note |
|---|---|---|
| `id` | String | ObjectId of the user |
| `username` | String | 3–32 characters, only `a-z` and `0-9`. Set when the account is created; cannot be changed through the API. |
| `displayName` | String | Name the app shows, e.g. in a greeting. Equal to the username unless the administrator gave one or the user changed it ([3.13](#313-change-the-display-name)). |
| `mustChangePassword` | Boolean | `true` until the start password has been changed ([3.14](#314-change-the-password)) |
| `consentVersion` | String or `null` | Version of the consent text the user last agreed to ([3.15](#315-record-the-consent)); `null` if they have not agreed yet. The app compares it with the version of its own text and shows the notice again if they differ. Since 2026-11-18. |
| `timeZone` | String | Since 2026-11-23. IANA name of the user's time zone, e.g. `"Europe/Vienna"`. `"Europe/Vienna"` until the app sets another one ([3.13](#313-change-the-display-name)). Routines compute in it ([3.16](#time-zone-and-points-in-time)). |

**Errors**

| HTTP | Code | Note |
|---|---|---|
| 401 | `UNAUTHORIZED` | Section 1 |
| 500 | `INTERNAL_ERROR` | |

### 3.13 Change the display name

Since 2026-11-18.

```http
PATCH /api/v1/me
Content-Type: application/json
```

**Request**

| Field | Type | Note |
|---|---|---|
| `displayName` | String | Whitespace at the edges is removed; then 1 to 50 characters (Unicode characters, not bytes) without control characters such as line breaks or tabs. Required until 2026-11-23; since then `displayName` or `timeZone` (below). |

Only `displayName` and `timeZone` can be changed. Any other field is an error.

```json
{
  "displayName": "Erika"
}
```

**Response `200 OK`**

The user as in [3.12](#312-get-the-logged-in-user), with the stored
(trimmed) name.

**Errors**

| HTTP | Code | Note | `message` |
|---|---|---|---|
| 400 | `INVALID_REQUEST` | `displayName` `null`, not a string, empty after trimming, longer than 50 characters, or with control characters (`details.field`: `displayName`) | Der Anzeigename muss 1 bis 50 Zeichen lang sein. |
| 400 | `INVALID_REQUEST` | Body is not a JSON object, or has an unknown field (`details.field` names it) | Unbekanntes Feld: username. |
| 500 | `INTERNAL_ERROR` | | |

`details.reason` for `INVALID_REQUEST` (since 2026-12-04; see
[reasons for field errors](#reasons-for-field-errors)),
also for `timeZone` (below). A body that is not a JSON object and `{}`
have no `field` and no `reason`.

| `details.field` | Case | `reason` | Other `details` |
|---|---|---|---|
| the field, e.g. `username` | Unknown field | `unknown_field` | – |
| `displayName` | `null`, or empty after trimming | `required` | – |
| `displayName` | Not a string | `wrong_type` | – |
| `displayName` | Longer than 50 characters | `too_long` | `max`: `50` |
| `displayName` | Control characters | `control_characters` | – |
| `timeZone` | `null`, or empty | `required` | – |
| `timeZone` | Not a string | `wrong_type` | `value` |
| `timeZone` | Not accepted | `unknown_value` | `value` |

```json
{
  "error": {
    "code": "INVALID_REQUEST",
    "message": "Der Anzeigename muss 1 bis 50 Zeichen lang sein.",
    "details": { "field": "displayName" }
  }
}
```

**Time zone (since 2026-11-23).** `PATCH /me` also accepts
`timeZone`:

| Field | Type | Note |
|---|---|---|
| `timeZone` | String | IANA name of a place, e.g. `"Europe/Lisbon"`, stored exactly as sent. Accepted: `UTC`, `Etc/UTC` (some Android phones report it), or `Area/Place` or `Area/Place/Place` with an area of `Africa`, `America`, `Antarctica`, `Arctic`, `Asia`, `Atlantic`, `Australia`, `Europe`, `Indian`, `Pacific`; every part starts with an upper-case letter and has only `A–Z`, `a–z`, `0–9`, `_` and `-`; at most 64 characters; the zone database must know it. Legacy names of places such as `Asia/Calcutta` are fine. Refused: abbreviations and old names outside the areas (`CET`, `EST5EDT`, `Japan`, `US/Eastern`, `GMT`, `Etc/GMT+1`), offsets (`+01:00`), `""`, `"Local"`, other trees of the database (`posix/Europe/Vienna`) and other spellings (`europe/vienna`). |

With it, `displayName` and `timeZone` are both optional, but at least one
must be sent. Everything is checked first; then both are stored together,
so a request with one invalid field changes nothing. If a request has
several errors, the first in this order is reported: unknown field
(alphabetical), `displayName`, `timeZone`, neither of both. The response is
the user as in 3.12, including `timeZone`. The login response (3.10) has
no `timeZone`; the app reads it from `GET /me`.

```json
{
  "timeZone": "Europe/Lisbon"
}
```

| HTTP | Code | Note | `message` |
|---|---|---|---|
| 400 | `INVALID_REQUEST` | `timeZone` `null`, not a string, or not accepted (above) (`details.field`: `timeZone`, `details.value`: the value sent, missing for `null`) | Unbekannte Zeitzone. |
| 400 | `INVALID_REQUEST` | Neither `displayName` nor `timeZone` (`{}`); no `details` | Bitte einen Anzeigenamen oder eine Zeitzone schicken. |

What the time zone changes and what it does not:

- **Routines compute in it:** the wall-clock times of occurrences, "today",
  the week and the period of the progress, pauses, start and end date, the
  assignment of suggestions to occurrences, and the date and time the model
  gets ([3.16](#time-zone-and-points-in-time)).
- **Points in time stay UTC** (`importedAt`, `takenAt`, `dueAt`,
  `createdAt`) and always come from the server clock, never from the phone.
- **Daily limits** stay on Europe/Vienna for now (open question in
  [section 4](#open-questions-on-routines-2026-11-23)).
- After a change, "08:00" means 08:00 at the new place: occurrences move.
  Existing logs stay unchanged and keep their occurrence
  ([logs](#logs)).

App: it reads the phone's IANA name with a package such as
`flutter_timezone`; `DateTime.timeZoneName` only gives abbreviations such
as `CET`. At start it compares the name with `timeZone` from `GET /me`,
sends `PATCH /me` if they differ, and then plans its reminders again.

Backend (`core.CheckTimeZone`): the rule above, then `time.LoadLocation`
with the zone database embedded (`import _ "time/tzdata"`).
`time.LoadLocation` alone would accept `""` (UTC), `"Local"` (the server's
zone) and `CET`, and it reads the operating system's files first: on
Linux `posix/Europe/Vienna` would load, on macOS `Europe/vienna`. With the
rule the result does not depend on the server's operating system. A user
without the field counts as `Europe/Vienna`.

### 3.14 Change the password

Since 2026-11-18. Also works while `mustChangePassword` is `true`; that is
how a start password is replaced.

```http
POST /api/v1/me/password
Content-Type: application/json
```

**Request**

| Field | Type | Note |
|---|---|---|
| `currentPassword` | String | Required. The password used so far (for a new account: the start password). |
| `newPassword` | String | Required. At least 10 characters (Unicode characters), at most 72 bytes in UTF-8 (bcrypt's limit; an umlaut counts as 2 bytes), not equal to `currentPassword`. Taken exactly as sent, not trimmed. There are no further rules such as required special characters. |

```json
{
  "currentPassword": "h4Pq8sZt2kXw",
  "newPassword": "Sonnenblume am Mönchsberg"
}
```

**Processing in the backend**

1. If the username together with this IP address, or the IP address
   alone, is locked after failed attempts ([3.10](#310-log-in)), answer
   `429 TOO_MANY_ATTEMPTS` without checking anything.
2. Check `currentPassword`. A wrong one is `400 WRONG_PASSWORD` and counts
   as a failed attempt, with the same counters as the login.
3. Check `newPassword` (`400 WEAK_PASSWORD`).
4. Store the new password and set `mustChangePassword` to `false`. (Since
   2026-12-22) Only if the password is still the one checked in step 2. If
   it was replaced in the meantime, by another password change or by an
   administrator, nothing is stored and the answer is
   `400 WRONG_PASSWORD`; this does not count as a failed attempt.
5. The new password ends all other tokens of the account. The token of
   this request stays valid, so the app stays logged in. (Since
   2026-12-22) This also ends the token of a login that checked the old
   password while the change was running. That login still answers `200`,
   and its token works until the new password is stored; from then on
   every request with it that needs a login answers `401 UNAUTHORIZED`. A
   request that was already let in still finishes.

If a request has several errors, the first in this order is reported.

**Response `204 No Content`**

No body.

**Errors**

| HTTP | Code | Note | `message` |
|---|---|---|---|
| 400 | `INVALID_REQUEST` | Body is not a JSON object, or has an unknown field; a field missing or not a string | Bitte das bisherige und das neue Passwort schicken. |
| 400 | `WRONG_PASSWORD` | `currentPassword` is wrong; counts as a failed attempt. Deliberately `400` and not `401`: the token is still valid, and the app must not log out. (Since 2026-12-22) Also if the password was replaced in the meantime (step 4): this does not count, but the token can have ended; then the next request that needs a login answers `401`. It stays valid if it also made the change that won (the app sent it twice). | Das bisherige Passwort stimmt nicht. |
| 400 | `WEAK_PASSWORD` | `newPassword` has fewer than 10 characters (since 2026-12-04 `details.reason`: `too_short`, `details.min`: `10`) | Das neue Passwort muss mindestens 10 Zeichen lang sein. |
| 400 | `WEAK_PASSWORD` | `newPassword` has more than 72 bytes (since 2026-12-04 `details.reason`: `too_long`, `details.max`: `72`) | Das neue Passwort ist zu lang. Erlaubt sind höchstens 72 Byte, Umlaute zählen doppelt. |
| 400 | `WEAK_PASSWORD` | `newPassword` equals `currentPassword` (since 2026-12-04 `details.reason`: `no_change`) | Das neue Passwort muss sich vom bisherigen unterscheiden. |
| 429 | `TOO_MANY_ATTEMPTS` | Too many failed attempts, as in [3.10](#310-log-in). Header `Retry-After`, `details.retryAfterSeconds` | Zu viele Fehlversuche. Bitte versuche es in einigen Minuten erneut. |
| 500 | `INTERNAL_ERROR` | | |

Since 2026-12-04 `WEAK_PASSWORD` has `details.field`:
`newPassword` and `details.reason` (see
[reasons for field errors](#reasons-for-field-errors)),
taken directly from the backend's password problem: too short →
`too_short` (`details.min`: `10`, characters), too long → `too_long`
(`details.max`: `72`, bytes), unchanged → `no_change`. The
`INVALID_REQUEST` of this endpoint has no `field` and no `reason`.

```json
{
  "error": {
    "code": "WEAK_PASSWORD",
    "message": "Das neue Passwort muss mindestens 10 Zeichen lang sein.",
    "details": { "field": "newPassword", "reason": "too_short", "min": 10 }
  }
}
```

### 3.15 Record the consent

Since 2026-11-18. The app shows its consent notice and sends the version
of that text once the user agrees. Like every endpoint except the three
named in section 1, it answers `403 PASSWORD_CHANGE_REQUIRED` while the
start password is unchanged; the app asks for the consent after the
password change.

```http
PUT /api/v1/me/consent
Content-Type: application/json
```

**Request**

| Field | Type | Note |
|---|---|---|
| `version` | String | Required. Version of the consent text the user agreed to, e.g. `"2026-11-23"`. Whitespace at the edges is removed; then 1 to 100 characters without control characters. |

```json
{
  "version": "2026-11-23"
}
```

**Response `204 No Content`**

The backend stores `consentVersion` (the trimmed `version`) and `consentAt`
(the server time of the request, UTC) with the user. Sending the same
version again only sets `consentAt` anew. `GET /me` and the login response
show `consentVersion` from then on.

**Errors**

| HTTP | Code | Note | `message` |
|---|---|---|---|
| 400 | `INVALID_REQUEST` | `version` missing, `null`, not a string, empty after trimming, longer than 100 characters, or with control characters (`details.field`: `version`) | Bitte die Version des Hinweises schicken. |
| 400 | `INVALID_REQUEST` | Body is not a JSON object, or has an unknown field (`details.field` names it) | Unbekanntes Feld: … |
| 500 | `INTERNAL_ERROR` | | |

`details.reason` for `INVALID_REQUEST` (since 2026-12-04; see
[reasons for field errors](#reasons-for-field-errors)).
A body that is not a JSON object has no `field` and no `reason`, as for
every other endpoint (decided 2026-12-04; before, it was answered like a
missing `version`).

| `details.field` | Case | `reason` | Other `details` |
|---|---|---|---|
| the field | Unknown field | `unknown_field` | – |
| `version` | Missing, `null`, or empty after trimming | `required` | – |
| `version` | Not a string | `wrong_type` | – |
| `version` | Longer than 100 characters | `too_long` | `max`: `100` |
| `version` | Control characters | `control_characters` | – |

### 3.16 Routines: overview and data model

> **Stage 1 implemented**, in the backend on 2026-11-23, in the app on
> 2026-11-27. Wish of Prof. Pree of 2026-11-16
> ([meeting](meetings/2026-11-16.md)), concept by Dylan, agreed in the team
> on 2026-11-23. Open questions: [section 4](#open-questions-on-routines-2026-11-23).
>
> **Two stages** (Dogan's review, 2026-11-23):
>
> - **Stage 1, implemented:** routines, occurrences, logs, pauses,
>   reminders and the time zone (3.16–3.27, 3.12/3.13).
> - **Stage 2, still a proposal:** the routine suggestions (section 2,
>   3.28, 3.29), marked "(proposal, stage 2)".
>   They change the read prompt for every document, so `cmd/calibrate` must
>   run again, and they send routine names to Gemini, so the consent text
>   must change first.
>
> Parts of 3.16–3.27 that only matter with suggestions (`source: entry`,
> removing suggestions when a routine is deleted) are marked "stage 2".

A routine is like an alarm clock for something the user wants to do
regularly. It is a view of its own next to the timeline in module `health`
(button „Neue Routine“). Examples:

| Routine | Schedule |
|---|---|
| „Vitamin D“, 2 Stück | daily at 08:00 |
| „Blutdruck messen“ | daily at 08:00 and 20:00, for 14 days |
| „Eisbaden“ | weekly on Tuesday and Friday at 07:00 |
| „Wasser“, 250 ml | hourly from 08:00 to 20:00 |
| „Eiweiß“, 30 g | daily at 20:00, logged in portions |

Terms:

- **Routine:** name, optional target amount per occurrence, schedule,
  start date and optional end date.
- **Occurrence** („Termin“): a point in time the schedule plans, e.g.
  2026-11-23 at 08:00.
- **Log** („Verlaufseintrag“): the user did it (`done`) or skipped it
  (`skipped`), for an occurrence or without one. It comes from the app
  (`manual`), from a reminder (`notification`) or from a confirmed
  suggestion on an entry (`entry`).
- **Progress:** e.g. „heute 1 von 2“, „Woche 5 von 7“, „Tag 6 von 14“,
  „heute 1.250 von 3.250 ml“.

Who does what: the backend expands the schedule into occurrences, keeps the
logs, and computes status and progress. The app shows them and plans the
reminders locally from the occurrences ([reminders](#reminders-in-the-app)).
There are no push messages from the server and no Firebase.

#### The routine

This is how every routine endpoint returns a routine:

```json
{
  "id": "6742c0a1b2c3d4e5f6a7b8c9",
  "module": "health",
  "name": "Blutdruck messen",
  "amount": null,
  "unit": null,
  "schedule": {
    "frequency": "daily",
    "interval": 1,
    "times": ["08:00", "20:00"]
  },
  "startDate": "2026-11-18",
  "endDate": "2026-12-01",
  "alarm": true,
  "status": "active",
  "pauses": [],
  "createdAt": "2026-11-18T07:02:11Z",
  "progress": {
    "today": { "done": 1, "skipped": 0, "due": 2, "amountDone": null, "amountTarget": null },
    "week": { "done": 1, "skipped": 0, "due": 14, "amountDone": null, "amountTarget": null },
    "period": { "day": 6, "days": 14, "done": 9, "skipped": 1, "due": 28, "amountDone": null, "amountTarget": null }
  }
}
```

| Field | Type | Note |
|---|---|---|
| `id` | String | ObjectId of the routine |
| `module` | String | See [modules](#modules); default `health`. Cannot be changed. |
| `name` | String | Name the user gave, e.g. `"Vitamin D"`. Unique per user and module. |
| `amount` | Number or `null` | Target amount per occurrence, e.g. `2` or `0.5`. `null`: no amount. |
| `unit` | String or `null` | Unit of `amount`, e.g. `"Stück"`, `"ml"`, `"g"`. Only with an `amount`; an amount without a unit is allowed (20 push-ups). |
| `schedule` | Object | When the occurrences are, see [schedule](#schedule) |
| `startDate` | String | First day, `YYYY-MM-DD`, a plain date like `documentDate` |
| `endDate` | String or `null` | Last day, inclusive. `null`: no end. |
| `alarm` | Boolean | `true` if the routine has an alarm („Wecker“). `false` for a routine stored before the field existed. |
| `status` | String | `upcoming`, `active`, `paused` or `ended`, see [routine status](#routine-status) |
| `pauses` | List | All pauses, oldest first, see [pauses](#pauses) |
| `createdAt` | String | Time of creation (RFC 3339, UTC) |
| `progress` | Object | Computed at the time of the request, see [progress](#routine-progress) |

The ringing is up to the app; the backend only stores `alarm` and returns
it, and no occurrence, status, progress or log depends on it.

#### Schedule

Three kinds, each with a whole number `interval` N:

| `frequency` | Fields | Occurrences |
|---|---|---|
| `hourly` | `interval` (1–23), `windowStart`, `windowEnd` | Every day from `windowStart` every N hours up to `windowEnd`, which counts if it is hit. The window does not cross midnight: `windowStart` < `windowEnd`. |
| `daily` | `interval` (1–365), `times` | At every time in `times` on every N-th day, counted from `startDate` (day 0). |
| `weekly` | `interval` (1–52), `weekdays`, `times` | At every time in `times` on the given weekdays of every N-th week. Weeks run from Monday to Sunday; the week containing `startDate` is week 0. |

- Times are `"HH:MM"`, 24 hours, `00:00` to `23:59`. `times` has 1 to 24
  different values; the backend stores them sorted.
- `weekdays` has 1 to 7 different values of `mon`, `tue`, `wed`, `thu`,
  `fri`, `sat`, `sun`, stored in this order.
- A field that does not belong to the `frequency` is an error (e.g.
  `times` with `hourly`).
- At most 24 occurrences per day. For `hourly` this follows from the rules
  (at least one hour apart, within one day); for `daily` and `weekly` from
  the at most 24 `times`.
- No occurrences before `startDate` or after `endDate`.

`{ "frequency": "hourly", "interval": 1, "windowStart": "08:00", "windowEnd": "20:00" }`
gives 13 occurrences a day: 08:00, 09:00, …, 20:00. With `"interval": 3`:
08:00, 11:00, 14:00, 17:00, 20:00.

`{ "frequency": "daily", "interval": 2, "times": ["08:00"] }` with
`startDate` 2026-11-23: 23, 25, 27 November, … at 08:00.

`{ "frequency": "weekly", "interval": 2, "weekdays": ["tue", "fri"], "times": ["07:00"] }`
with `startDate` 2026-11-23 (a Monday): 24 and 27 November, then 8 and
11 December, at 07:00.

This is deliberately a simple model of its own, not an iCalendar `RRULE`.
It covers the wishes, is easy to check, and the app can explain it in one
line („jeden 2. Tag um 08:00“).

#### Time zone and points in time

- Every wall-clock time (`times`, `windowStart`, `windowEnd`) and every
  date (`startDate`, `endDate`, pauses, "today", the week) refers to the
  user's time zone `timeZone` ([3.12](#312-get-the-logged-in-user),
  default `Europe/Vienna`).
- Points in time (`dueAt`, `takenAt`, `createdAt`) are RFC 3339 in UTC,
  like `importedAt`. "Now" is always the server clock, never the phone's.
- **Daylight saving time:** a time that does not exist on the day the
  clocks go forward (02:30 on the last Sunday of March in Vienna) moves
  forward by one hour (03:30). A time that exists twice on the day the
  clocks go back takes the earlier one (still summer time). If two
  occurrences fall on the same point in time this way, they become one.
  In general a time in a gap moves forward by the length of the gap (30
  minutes on Lord Howe Island). These rules are covered by tests; the
  cases are in `backend/internal/core/testdata/routine_occurrences.json`,
  which the app's mock can read too.
- `date` of an occurrence is always the local date of its `dueAt`. A time
  moved past midnight by a gap (only Pacific/Apia on 2011-12-30 so far)
  therefore counts on the next day; `startDate` and `endDate` refer to the
  planned day.
- A local day is the range from its first moment (midnight, or the end of
  a gap at midnight, as in America/Santiago) to the first moment of the
  next day; it can have 23 or 25 hours. "The day of `takenAt`" (3.25,
  limit per day) means this range.
- After a change of `timeZone`, "08:00" means 08:00 at the new place.
  Occurrences are computed in the new zone from then on, also for past
  days. Logs keep their occurrence (see [logs](#logs), rule 2).

#### Occurrences

The backend computes occurrences on request; they are not stored.
`GET /routines/occurrences` ([3.24](#324-list-occurrences))
returns them:

```json
{
  "routineId": "6742c0a1b2c3d4e5f6a7b8c9",
  "dueAt": "2026-11-23T19:00:00Z",
  "date": "2026-11-23",
  "time": "20:00",
  "status": "open",
  "logId": null
}
```

| Field | Type | Note |
|---|---|---|
| `routineId` | String | |
| `dueAt` | String | Point in time (RFC 3339, UTC) |
| `date`, `time` | String | Local date and time of `dueAt` in the user's time zone, so the app does not convert. After a forward shift `time` is the shifted time (`03:30`). |
| `status` | String | `done` or `skipped`: there is a log. `paused`: the day is in a pause and there is no log. `open`: otherwise, before or after `dueAt`; the app sees from `dueAt` whether it is overdue. |
| `logId` | String or `null` | The log for `done` and `skipped`, otherwise `null` |

#### Pauses

A routine can be paused, e.g. for a week, and resumed
([3.21](#321-pause-a-routine), [3.22](#322-resume-a-routine)).
Pauses are whole days in the user's time zone:

```json
{
  "pauses": [
    { "from": "2026-11-02", "until": "2026-11-08" },
    { "from": "2026-11-23", "until": null }
  ]
}
```

- `from`, `until`: first and last paused day, inclusive. `until: null`:
  paused until resumed.
- Occurrences on paused days are not due: no reminder, and they do not
  count in `due`. An occurrence with a log counts anyway, also on a paused
  day.
- A pause does not move `endDate`; the user can change it
  ([3.20](#320-change-a-routine)).
- At most 100 pauses per routine.
- Pauses count as the union of their days. After a change of the time
  zone two pauses can overlap; that does no harm. Pause and resume
  (3.21, 3.22) then act on every pause that includes today.

#### Routine status

Computed by the backend for today in the user's time zone:

| `status` | When |
|---|---|
| `ended` | `endDate` is before today |
| `upcoming` | `startDate` is after today |
| `paused` | a pause includes today |
| `active` | none of the above |

The first row that applies wins.

#### Routine progress

Example „Wasser“, 250 ml, hourly 08:00–20:00, on a Wednesday evening:

```json
{
  "progress": {
    "today": { "done": 5, "skipped": 0, "due": 13, "amountDone": 1250, "amountTarget": 3250 },
    "week": { "done": 28, "skipped": 1, "due": 91, "amountDone": 7500, "amountTarget": 22750 },
    "period": null
  }
}
```

The app shows „heute 1.250 von 3.250 ml“. On Tuesday two extra glasses
were logged without an occurrence: they count in `amountDone` of the week
(28 × 250 ml + 500 ml = 7,500 ml), but not in `done`.

| Field | Note |
|---|---|
| `today` | Today in the user's time zone |
| `week` | The current week, Monday to Sunday |
| `period` | From `startDate` to `endDate`; `null` if the routine has no `endDate` |
| `done`, `skipped` | Occurrences of the range with a log `done` or `skipped` |
| `due` | Occurrences of the range, including those later today, without paused ones (unless they have a log). „heute 1 von 2“ is `done` of `due`. |
| `amountDone` | Sum of `amount` of all `done` logs of the range, **also of logs without an occurrence**. A log counts for the day of its occurrence; a log without one (or whose occurrence no longer exists) for the day of its `takenAt`. A `done` log without `amount` counts with the routine's current `amount`. `null` if the routine has no `amount`. |
| `amountTarget` | `amount` × `due`; `null` if the routine has no `amount` |
| `day`, `days` | Only in `period`: day of the period (1 = `startDate`; 0 before the start; `days` after the end) and the number of days. „Tag 6 von 14“. |

`amountDone` and `amountTarget` are rounded to 6 decimal places, so
3 × 0.1 gives `0.3` and not `0.30000000000000004`. An `amount` on a log of
a routine without `amount` is stored, but counts nowhere (both sums stay
`null`).

Logs without an occurrence count for the amount, but not for `done` and
`due`.

Example „Eiweiß“, 30 g, daily at 20:00, logged in portions: the user logs
10 g at noon and 15 g in the afternoon, each without an occurrence
(`dueAt: null`). `today` is then `done` 0 of `due` 1, `amountDone` 25 of
`amountTarget` 30 („heute 25 von 30 g“). The reminder at 20:00 still comes.
If the last portion of 5 g is logged for the occurrence, `today` is `done`
1 of 1 and 30 of 30 g.

**Decision: the backend computes occurrences, status and progress.**

- The backend has to expand the schedule anyway, to check the `dueAt` of a
  log and (stage 2) to assign suggestions to occurrences. If the app expanded it a
  second time (in Dart, with daylight saving time and intervals), sooner or
  later the two would differ: the app would remind of an occurrence that
  the backend refuses with `400`.
- It follows the rest of the contract: the app does not sort or check
  itself (timeline, verification), it shows what the backend returns.
- Statistics and questions about routines (phase C,
  [roadmap](meetings/ROADMAP.md)) need the same numbers on the server.

*Alternative:* the app computes occurrences and progress from the routine
and its logs. For it: it works offline, updates at midnight without a
request, and endpoint 3.24 is not needed. Against it: the rules exist twice
(Go and Dart) and must stay equal, and the backend still needs them for its
checks. Either way the app's mock (`MockApiClient`) needs the expansion,
because it must follow this contract.

#### Logs

```json
{
  "id": "6742d3e4f5a6b7c8d9e0f1a2",
  "routineId": "6742c0a1b2c3d4e5f6a7b8c9",
  "dueAt": "2026-11-23T07:00:00Z",
  "takenAt": "2026-11-23T07:04:12Z",
  "status": "done",
  "amount": null,
  "source": "notification",
  "entryId": null,
  "timeZone": "Europe/Vienna",
  "createdAt": "2026-11-23T07:04:12Z"
}
```

| Field | Type | Note |
|---|---|---|
| `id` | String | ObjectId of the log |
| `routineId` | String | |
| `dueAt` | String or `null` | The occurrence this log is for. `null`: without an occurrence, e.g. an extra glass of water or a portion. |
| `takenAt` | String | When it was done or skipped (RFC 3339, UTC). The server time of the request, unless the user entered a time. |
| `status` | String | `done` or `skipped` |
| `amount` | Number or `null` | Amount actually taken, in the routine's `unit`. For `done` without an amount in the request: the routine's `amount`. Always `null` for `skipped`. |
| `source` | String | `manual` (in the app), `notification` (from a reminder: a button, or the screen it opened), `entry` (stage 2: a confirmed suggestion, [3.28](#328-confirm-a-routine-suggestion-proposal-stage-2)). Not the `sources` of an answer, not the `source` of the verification. |
| `entryId` | String or `null` | The entry for `source: entry`, otherwise `null` |
| `timeZone` | String | The user's time zone when the log was created |
| `createdAt` | String | Server time of the request |

Rules:

1. At most one log per occurrence. A second one is refused with
   `409 ROUTINE_LOG_EXISTS` and `details.logId`. So a reminder button sent
   twice over a bad network cannot create two logs. A unique index on the
   occurrence's local date and time secures this.
2. A log belongs to the occurrence whose local date and time equal those
   of its `dueAt` in its `timeZone`. Usually that is exactly `dueAt`. If
   the user's time zone changes, the occurrence gets a new `dueAt`, but the
   log stays with it, unchanged.
3. If the schedule changes ([3.20](#320-change-a-routine)) and a
   log's occurrence no longer exists, the log stays in the history; it then
   counts only for `amountDone`, like a log without an occurrence.
4. Logs are not changed. To correct one, delete it
   ([3.27](#327-delete-a-log)) and add a new one.

#### Limits and validation

| What | Rule | Error |
|---|---|---|
| Routines per user | at most 50, over all modules and statuses | `409 ROUTINE_LIMIT_REACHED`, `details.limit`: `routines` |
| `name` | whitespace at the edges removed; 1–60 characters without control characters; unique per user and module, ignoring upper and lower case (the name in lower case, `ß` and `ss` stay different) | `400 INVALID_REQUEST`; `409 ROUTINE_NAME_TAKEN` |
| `amount` | number greater than 0 and at most 100,000, or `null` | `400 INVALID_REQUEST` |
| `unit` | whitespace at the edges removed; 1–20 characters without control characters; only with an `amount`; empty counts as `null` | `400 INVALID_REQUEST` |
| `interval` | required; whole number (`2.0` is fine, `1.5` is not); `hourly` 1–23, `daily` 1–365, `weekly` 1–52 | `400 INVALID_REQUEST` |
| Times | `HH:MM` from `00:00` to `23:59`; `windowStart` < `windowEnd`; `times` 1–24 different values | `400 INVALID_REQUEST` |
| `weekdays` | 1–7 different values | `400 INVALID_REQUEST` |
| Schedule fields | only those of the `frequency`; a field of another frequency is an error, also with `null` | `400 INVALID_REQUEST` |
| `startDate`, `endDate`, `until` (3.21) | valid calendar dates `YYYY-MM-DD` from 2000-01-01 to 2099-12-31; `endDate` ≥ `startDate` | `400 INVALID_REQUEST` |
| `alarm` | `true` or `false`, never a text or a number; optional when creating (missing or `null`: `false`) | `400 INVALID_REQUEST` |
| Pauses per routine | at most 100 | `409 ROUTINE_LIMIT_REACHED`, `details.limit`: `pauses` |
| `takenAt` | local day on or after 2000-01-01 in the user's time zone, at most 5 minutes ahead of server time | `400 INVALID_REQUEST` |
| Logs per routine and day | at most 100, local day of `takenAt` | `409 ROUTINE_LIMIT_REACHED`, `details.limit`: `logs` |
| Body | a JSON object of at most 16 KB | `400 INVALID_REQUEST` |
| Range of occurrences (3.24) | at most 31 days | `400 INVALID_PARAMETER` |
| Range of logs (3.25) | at most 366 days | `400 INVALID_PARAMETER` |

The limits protect the database and the phone (iOS keeps at most 64
planned notifications per app). The dates are limited to 2000–2099 so the
progress of a period stays cheap to compute. There is no daily limit for
routines (decided 2026-11-23), because no routine endpoint calls a model;
suggestions come with the upload, which already counts.

Names and "one log per occurrence" are secured by unique indexes, also for
two requests at the same moment. The limits of 50 routines and 100 logs a
day are counted before writing; two requests at the same moment can
exceed them by one.

IDs of routines and logs are ObjectIds like entry IDs. An invalid one is
`400 INVALID_ID` before anything else is checked: „Diese Routinen-ID ist
ungültig.“ or „Diese Verlaufseintrag-ID ist ungültig.“ For every endpoint
with a routine in the path, the routine of the user is checked next
(`404 ROUTINE_NOT_FOUND`), then the body and the parameters; a routine of
another user is `404` whatever the request contains. A body over 16 KB or
an interrupted one: `400 INVALID_REQUEST`, „Die Anfrage ist zu groß oder
unvollständig.“ Lists are always an array, here too: `routines`,
`pauses`, `times`, `weekdays`, `occurrences`, `logs`,
`routineSuggestions`.

#### Per-user data and logging

- Every routine and every log belongs to one user (`userId` in the
  collections `routines` and `routineLogs`). Every endpoint only sees the
  user's own. A routine or log of another user answers
  `404 ROUTINE_NOT_FOUND` or `404 ROUTINE_LOG_NOT_FOUND`, exactly like one
  that does not exist. Admins have no additional rights.
- The model only gets the user's own active routines, and of them only
  the short key, name, amount and unit.
- Routines and logs are health data. The backend never logs a name, an
  amount, a unit, a quote or the time of a log, only method, path, status,
  durations and counts.
- Deleting an account (`cmd/users delete`) also deletes its routines and
  logs.
- Backend: every new route goes into `routes()` and is classified in
  `TestSeparation_EveryRoutePassesTheUser`
  (`backend/internal/api/separation_test.go`): user B calls it on user A's
  routine and gets `404`, and every store call carries B's user ID.

#### Reminders in the app

The app plans reminders as local notifications on the phone, e.g. with
`flutter_local_notifications`. The server sends no push messages.

1. The app loads `GET /routines/occurrences` for today and the next 6 days
   and plans a notification for every occurrence with `status: open` and
   `dueAt` in the future. It never reminds of `done`, `skipped` or
   `paused`. The reminder of an occurrence that is due stays planned while
   the system still holds it back, as long as the occurrence is `open`. An
   alarm that is due rings on after a new plan (point 5).
2. It plans again at start, when it comes back to the foreground, after
   every log, pause, resume or change of a routine, after a change of the
   time zone, and after every answer by a reminder button („Ja“, „Nein“),
   also in the background without opening the app. So the 7 planned days
   move on for someone who only answers reminders. Someone who neither
   opens the app nor answers a reminder gets one more on the sixth day,
   without a routine's name, that asks to open the app; without that,
   nothing comes after 7 days. A later solution is a periodic background
   job (e.g. WorkManager).
3. **After the phone restarts**, or the app is updated, Android has
   forgotten all planned notifications. The app plans them again: with the
   permission `RECEIVE_BOOT_COMPLETED` and a boot receiver from the last
   planned list, and in any case at the next app start from
   `GET /routines/occurrences`. What was due in the meantime comes at once,
   but a ring of an alarm at most 1 hour after its time and any other
   reminder at most 12 hours. An older one never comes: its text names only
   a time, so it would look like one of today. The same limits hold after a
   forced stop and after the permission for alarms was taken away and
   given back. Before Android 15, what became due during a forced stop does
   not come when the app is opened.
4. iOS keeps at most 64 planned notifications per app, so the app plans
   the nearest ones first. Android 13 and later needs the permission
   `POST_NOTIFICATIONS`. Battery savers (e.g. on the OnePlus test phone)
   can delay notifications.
5. **Approximate reminders are enough for a routine without `alarm`** (a
   deliberate decision,
   [section 4](#open-questions-on-routines-2026-11-23)). Since Android 14,
   `SCHEDULE_EXACT_ALARM` is no longer granted by default, and
   `USE_EXACT_ALARM` is only allowed for alarm clock and calendar apps.
   The app therefore plans inexact notifications
   (`AndroidScheduleMode.inexactAllowWhileIdle`). They usually come a few
   minutes late, the later the further ahead they were planned: in the
   worst case about an hour, and in Doze (phone idle on battery) more. On
   the test phone a reminder planned 4 to 5 minutes ahead came 3 to 4
   minutes late. For a routine that is fine; the occurrence keeps its
   `dueAt`.

   **A routine with `alarm: true` rings** (Android only): at `dueAt`
   exactly, with the phone's alarm tone, for at most 60 seconds, and
   again 10 and 20 minutes later as long as the app knows of no answer. A
   ring at or after the routine's next occurrence is left out. Between the
   rings and after them one silent notification stays until the occurrence
   is answered, also after a tap on it. If it is gone and „Rückgängig“ comes
   only after the last ring, it does not come back. Every new plan (point 2)
   plans the rings still to come of an occurrence that is due and `open`,
   also after an answer was taken back, after a pause, or after `alarm` was
   switched off and on, but not if the routine was created after its
   `dueAt`. After „Ja“ or „Nein“ without network it does not ring again,
   although the occurrence is still `open`; the silent notification stays.
   To ring, the app asks for `SCHEDULE_EXACT_ALARM` when the user switches
   the alarm on. Without the permission, and on iOS, the routine gets a
   normal reminder. Nothing of this is sent to the server; logs are the
   same with and without an alarm.
6. A notification has three buttons:

   | Button | Request |
   |---|---|
   | „Ja“ | `POST /routines/{id}/logs` with the occurrence's `dueAt`, `status: done`, `source: notification`, without `amount` (= the target amount) |
   | „Nein“ | the same with `status: skipped` |
   | „Andere Menge“ | opens the app at the occurrence; the user enters the amount, then the same request as „Ja“ with `amount` |

   With an alarm the third button is „In 10 Minuten“ instead (Android shows
   at most three): it rings again 10 minutes later, then 10 and 20 minutes
   after that; no request. The amount can be entered after a tap on the
   notification.

   `409 ROUTINE_LOG_EXISTS` means the occurrence is already done, e.g. on
   another device. The app treats it as success, not as an error, and
   removes the reminder. There is no button „Schon erledigt“. If the request
   fails otherwise (e.g. no network), the occurrence stays open and the app
   offers it again when it is opened.
7. **Lock screen:** a routine's name is health data. Android:
   `visibility: private` (not for the reminder to open the app, which names
   no routine). The notification package
   (flutter_local_notifications 23) has no `publicVersion`, so there is no
   neutral text of our own: if the phone is set to hide sensitive content
   on the lock screen, Android shows the app's name and a placeholder of
   the system instead of the content; otherwise the name is visible there.
   The consent notice (version 2026-11-26) says that a reminder can show a
   routine's name on the phone. iOS shows previews on the lock screen
   depending on the user's setting, so there the name is in neither title
   nor text („Zeit für deine Routine · 08:00“).

### 3.17 List routines

```http
GET /api/v1/routines?module=health
```

**Request**

| Parameter | Values | Default |
|---|---|---|
| `module` | see [modules](#modules) | `health` |

All of the user's routines of the module, in every status, sorted by
`createdAt` ascending, then `id`. The app groups them by `status`.

**Response `200 OK`**

```json
{
  "routines": [
    {
      "id": "6742bf10a1b2c3d4e5f6a7b8",
      "module": "health",
      "name": "Vitamin D",
      "amount": 2,
      "unit": "Stück",
      "schedule": { "frequency": "daily", "interval": 1, "times": ["08:00"] },
      "startDate": "2026-11-18",
      "endDate": null,
      "alarm": false,
      "status": "active",
      "pauses": [],
      "createdAt": "2026-11-18T06:55:40Z",
      "progress": {
        "today": { "done": 1, "skipped": 0, "due": 1, "amountDone": 2, "amountTarget": 2 },
        "week": { "done": 1, "skipped": 0, "due": 7, "amountDone": 2, "amountTarget": 14 },
        "period": null
      }
    }
  ],
  "count": 1
}
```

No routines: `"routines": []` and `"count": 0`. No pagination; at most 50
routines exist.

**Errors**

| HTTP | Code | Note |
|---|---|---|
| 400 | `INVALID_PARAMETER` | Unknown `module` (`details.parameter`, `details.value`) |
| 500 | `INTERNAL_ERROR` | |

### 3.18 Create a routine

```http
POST /api/v1/routines
Content-Type: application/json
```

**Request**

| Field | Type | Note |
|---|---|---|
| `module` | String | Optional, default `health` |
| `name` | String | Required |
| `amount` | Number or `null` | Optional |
| `unit` | String or `null` | Optional, only with `amount` |
| `schedule` | Object | Required, see [schedule](#schedule) |
| `startDate` | String | Required, `YYYY-MM-DD`; may be in the past |
| `endDate` | String or `null` | Optional |
| `alarm` | Boolean or `null` | Optional, default `false` |

Unknown fields are an error. The rules are in
[limits and validation](#limits-and-validation).

```json
{
  "name": "Wasser",
  "amount": 250,
  "unit": "ml",
  "schedule": { "frequency": "hourly", "interval": 1, "windowStart": "08:00", "windowEnd": "20:00" },
  "startDate": "2026-11-23"
}
```

**Processing in the backend**

1. Check the body. If any part is invalid, nothing is stored.
2. Check the number of the user's routines (50) and whether the name is
   taken in the module (unique index on user, module and the name in lower
   case).
3. Store the routine with `userId`, `createdAt` and `pauses: []`.

**Response `201 Created`**

```http
Location: /api/v1/routines/6742c5d7e8f9a0b1c2d3e4f5
```

The full routine as in [3.16](#the-routine). For the example, created on
Monday 2026-11-23 at 09:15:

```json
{
  "id": "6742c5d7e8f9a0b1c2d3e4f5",
  "module": "health",
  "name": "Wasser",
  "amount": 250,
  "unit": "ml",
  "schedule": { "frequency": "hourly", "interval": 1, "windowStart": "08:00", "windowEnd": "20:00" },
  "startDate": "2026-11-23",
  "endDate": null,
  "alarm": false,
  "status": "active",
  "pauses": [],
  "createdAt": "2026-11-23T08:15:03Z",
  "progress": {
    "today": { "done": 0, "skipped": 0, "due": 13, "amountDone": 0, "amountTarget": 3250 },
    "week": { "done": 0, "skipped": 0, "due": 91, "amountDone": 0, "amountTarget": 22750 },
    "period": null
  }
}
```

**Errors**

| HTTP | Code | Note | `message` |
|---|---|---|---|
| 400 | `INVALID_REQUEST` | Body not a JSON object, unknown field, required field missing, wrong type, a rule broken, unknown `module`. `details.field` names the field (e.g. `schedule.times`), `details.value` the rejected value. | see below |
| 409 | `ROUTINE_NAME_TAKEN` | `details.routineId` names the existing routine | Eine Routine mit diesem Namen gibt es schon. |
| 409 | `ROUTINE_LIMIT_REACHED` | `details.limit`: `routines`, `details.max`: `50` | Du hast schon 50 Routinen. Lösche eine, bevor du eine neue anlegst. |
| 500 | `INTERNAL_ERROR` | | |

`message` for `INVALID_REQUEST`, by field:

| `details.field` | `message` |
|---|---|
| none (body not a JSON object) | Bitte die Routine als JSON-Objekt schicken. |
| the unknown field, e.g. `color` or `schedule.every` | Unbekanntes Feld: color. |
| `module` | Unbekanntes Modul. Im Prototyp gibt es nur health. (`null` counts as missing: `health`) |
| `name` | Der Name muss 1 bis 60 Zeichen lang sein. (also missing, `null` or not a string) |
| `amount` | Die Menge muss größer als 0 und höchstens 100.000 sein. (also not a number) |
| `unit` | Eine Einheit braucht eine Menge. / Die Einheit darf höchstens 20 Zeichen lang sein. (also with control characters) / Die Einheit muss ein Text sein. |
| `schedule` | Bitte einen Rhythmus angeben. (missing, `null` or not an object) |
| `schedule.frequency` | Unbekannter Rhythmus. |
| a field of another frequency, e.g. `schedule.times` with `hourly` | Dieses Feld passt nicht zum gewählten Rhythmus. |
| `schedule.interval` | Das Intervall muss zwischen 1 und 23 liegen. (the maximum of the `frequency`; also missing) |
| `schedule.times`, `schedule.windowStart`, `schedule.windowEnd` | Uhrzeiten bitte im Format HH:MM angeben, z. B. 08:00. / Höchstens 24 Uhrzeiten pro Tag. / Jede Uhrzeit nur einmal. |
| `schedule.times` | Bitte mindestens eine Uhrzeit angeben. (missing, `null` or `[]`) |
| `schedule.windowEnd` | Das Ende des Zeitfensters muss nach dem Beginn liegen. |
| `schedule.weekdays` | Bitte mindestens einen Wochentag wählen. (also not a list) / Unbekannter Wochentag. / Jeden Wochentag nur einmal. |
| `startDate`, `endDate` | Das Datum muss im Format JJJJ-MM-TT angegeben werden. / Das Datum muss zwischen 2000 und 2099 liegen. / Das Enddatum darf nicht vor dem Startdatum liegen. |
| `alarm` | Der Wecker muss an oder aus sein. (not a Boolean) |

`details.value` is the rejected value as sent (a single element for a
list, e.g. `"8 Uhr"`); it is missing for a missing field, `null`, an
unknown field and a count (more than 24 times). If a request has several
errors, the first in this order is reported: unknown field
(alphabetical), `module`, `name`, `amount`, `unit`, `schedule` (object,
unknown field, `frequency`, fields of another frequency, `interval`, then
`windowStart`, `windowEnd`, the window's order, or `weekdays`, `times`;
more than 24 times before their format), `startDate`, `endDate`, `alarm`,
`endDate` before `startDate`.

`details.reason` for `INVALID_REQUEST` (since 2026-12-04; see
[reasons for field errors](#reasons-for-field-errors));
also for 3.20. A body that is not a JSON object has no `field` and no
`reason`. `value` as described above.

| `details.field` | Case | `reason` | Other `details` |
|---|---|---|---|
| the unknown field, e.g. `color`, `schedule.every` | Unknown field | `unknown_field` | – |
| `module` | Not a string | `wrong_type` | `value` |
| `module` | Unknown module | `unknown_value` | `value` |
| `name` | Missing, `null`, or empty after trimming | `required` | – |
| `name` | Not a string | `wrong_type` | `value` |
| `name` | Longer than 60 characters | `too_long` | `max`: `60` |
| `name` | Control characters | `control_characters` | – |
| `amount` | Not a number | `wrong_type` | `value` |
| `amount` | Not greater than 0, or above 100,000 | `out_of_range` | `max`: `100000` (no `min`: the limit 0 is exclusive) |
| `unit` | Not a string | `wrong_type` | `value` |
| `unit` | Longer than 20 characters | `too_long` | `max`: `20` |
| `unit` | Control characters | `control_characters` | – |
| `unit` | A unit without an amount | `requires_amount` | `value` |
| `schedule` | Missing or `null` | `required` | – |
| `schedule` | Not an object | `wrong_type` | `value` |
| `schedule.frequency` | Missing or `null` | `required` | – |
| `schedule.frequency` | Not a string | `wrong_type` | `value` |
| `schedule.frequency` | Unknown frequency | `unknown_value` | `value` |
| a field of another frequency, e.g. `schedule.times` with `hourly` | Field does not belong to the frequency | `not_allowed` | – |
| `schedule.interval` | Missing or `null` | `required` | – |
| `schedule.interval` | Not a number, or not a whole number (`1.5`) | `wrong_type` | `value` |
| `schedule.interval` | Below 1 or above the maximum of the frequency | `out_of_range` | `min`: `1`, `max`: `23`, `365` or `52` |
| `schedule.windowStart`, `schedule.windowEnd` | Missing or `null` | `required` | – |
| `schedule.windowStart`, `schedule.windowEnd` | Not a string | `wrong_type` | `value` |
| `schedule.windowStart`, `schedule.windowEnd` | Not `HH:MM` | `invalid_format` | `value` |
| `schedule.windowEnd` | Not after `windowStart` | `before_start` | `value` |
| `schedule.weekdays`, `schedule.times` | Missing, `null` or `[]` | `required` | An empty list omits `details.value` for both fields. |
| `schedule.weekdays` | Not a list, or an element is not a string | `wrong_type` | `value` |
| `schedule.weekdays` | Unknown weekday | `unknown_value` | `value` (the element) |
| `schedule.weekdays` | A weekday twice | `duplicate` | `value` |
| `schedule.times` | Not a list, or an element is not a string | `wrong_type` | `value` |
| `schedule.times` | More than 24 | `too_many` | `max`: `24` |
| `schedule.times` | An element is not `HH:MM` | `invalid_format` | `value` (the element) |
| `schedule.times` | A time twice | `duplicate` | `value` |
| `startDate` | Missing or `null` | `required` | – |
| `startDate`, `endDate` | Not a string | `wrong_type` | `value` |
| `startDate`, `endDate` | Not `YYYY-MM-DD`, or the day does not exist | `invalid_format` | `value` |
| `startDate`, `endDate` | Before 2000 or after 2099 | `out_of_range` | `min`: `2000`, `max`: `2099` (years) |
| `alarm` | Not a Boolean, e.g. `"true"` or `1` | `wrong_type` | `value` |
| `endDate` | Before `startDate` | `before_start` | `value` |

```json
{
  "error": {
    "code": "INVALID_REQUEST",
    "message": "Uhrzeiten bitte im Format HH:MM angeben, z. B. 08:00.",
    "details": { "field": "schedule.times", "reason": "invalid_format", "value": "8 Uhr" }
  }
}
```

### 3.19 Get a routine

```http
GET /api/v1/routines/6742c0a1b2c3d4e5f6a7b8c9
```

No body. **Response `200 OK`:** the full routine as in
[3.16](#the-routine).

**Errors**

| HTTP | Code | Note |
|---|---|---|
| 400 | `INVALID_ID` | `{id}` is not a valid ObjectId |
| 404 | `ROUTINE_NOT_FOUND` | No routine with this ID, or it belongs to another user |
| 500 | `INTERNAL_ERROR` | |

### 3.20 Change a routine

```http
PATCH /api/v1/routines/6742c0a1b2c3d4e5f6a7b8c9
Content-Type: application/json
```

**Request**

The body contains only the fields that should change. A missing field
stays unchanged; `null` clears it.

| Field | Type | Note |
|---|---|---|
| `name` | String | `null` is not allowed |
| `amount` | Number or `null` | `null` removes the amount, and with it the `unit` |
| `unit` | String or `null` | `null` removes the unit |
| `schedule` | Object | Replaced as a whole, never merged; `null` is not allowed |
| `startDate` | String | `null` is not allowed |
| `endDate` | String or `null` | `null` removes the end |
| `alarm` | Boolean | `null` is not allowed |

`id`, `module`, `status`, `pauses`, `createdAt`, `progress` and unknown
fields are an error (`400 INVALID_REQUEST`, `details.field`), as for
`PATCH /me`. Pausing has endpoints of its own (3.21, 3.22). An empty body
`{}` is an error. A request whose values already apply is valid: `200`
with the unchanged routine. After the change the whole routine must follow
the rules of [3.16](#limits-and-validation).

```json
{
  "schedule": { "frequency": "daily", "interval": 1, "times": ["07:30", "20:00"] },
  "endDate": "2026-12-07"
}
```

**Processing in the backend**

1. Check the request. If any part is invalid, nothing changes.
2. Store the fields whose value changes, and only those (`$set`); a
   request that only repeats values writes nothing. If two requests
   change the same field at the same moment, the last one wins (as for
   corrections). The schedule applies to the whole plan, also to past
   days; there are no plan versions in the prototype (open question).
3. Logs are not changed. A log whose occurrence no longer exists counts
   only for `amountDone` ([logs](#logs), rule 3). Pending suggestions are
   not changed either.

**Response `200 OK`:** the updated routine. The app plans its reminders
again.

**Errors**

| HTTP | Code | Note |
|---|---|---|
| 400 | `INVALID_ID` | |
| 400 | `INVALID_REQUEST` | As in 3.18; also a field that cannot be changed, `null` where it is not allowed, an empty body |
| 404 | `ROUTINE_NOT_FOUND` | Also for a routine of another user; nothing is changed |
| 409 | `ROUTINE_NAME_TAKEN` | The new name is taken; `details.routineId` |
| 500 | `INTERNAL_ERROR` | |

`message` for `INVALID_REQUEST`, in addition to 3.18 (`null` for `name`,
`schedule`, `startDate` or `alarm` gives the message of that field):

| Case | `details.field` | `message` | `reason` (since 2026-12-04) |
|---|---|---|---|
| Body not a JSON object | – | Bitte die Änderung als JSON-Objekt schicken. | – |
| Empty body `{}` | – | Bitte mindestens ein Feld zum Ändern schicken. | – |
| A field that cannot be changed | the field, e.g. `status` | Das Feld status kann nicht geändert werden. | `not_allowed` |
| `null` for `name`, `schedule`, `startDate` or `alarm` | the field | the message of that field | `required` |
| New `startDate` after the stored `endDate` | `startDate` | Das Startdatum darf nicht nach dem Enddatum liegen. | `before_start` |
| New `endDate` before the (new or stored) `startDate` | `endDate` | Das Enddatum darf nicht vor dem Startdatum liegen. | `before_start` |
| A `unit` while the `amount` is or becomes `null` | `unit` | Eine Einheit braucht eine Menge. | `requires_amount` |

All other cases have the `reason` of 3.18.

Order: invalid ID, routine of the user (otherwise `404`, also with an
invalid body), body not an object, empty body, field names
(alphabetical), the values in the order of 3.18, then the rules over the
changed routine.

### 3.21 Pause a routine

```http
POST /api/v1/routines/6742c0a1b2c3d4e5f6a7b8c9/pause
Content-Type: application/json
```

**Request**

| Field | Type | Note |
|---|---|---|
| `until` | String or `null` | Last paused day, inclusive, `YYYY-MM-DD`, not before today, at most 2099-12-31. `null` or missing: paused until resumed. |

A request without a body counts as `{}`: paused until resumed.

```json
{
  "until": "2026-11-30"
}
```

**Processing in the backend** ("today" in the user's time zone)

1. If no pause includes today, append `{ "from": today, "until": until }`.
2. If a pause includes today, only its `until` changes (longer or
   shorter); `from` stays. If several do (overlapping after a change of
   the time zone), all of them.
3. If nothing changes (the same request sent twice), nothing is written.
   The backend reads, changes and writes the pauses with a condition on
   the old ones; if another request changed them at the same moment, it
   reads again (at most 3 times).

Also allowed for an `upcoming` or `ended` routine; the pause then only
matters on days within the routine's period.

**Response `200 OK`:** the full routine, for a running routine with
`status: paused`. The app removes the reminders of the paused days.

**Why an endpoint of its own and not a field for `PATCH`?**

- Pausing is an action relative to today (server clock, user's time zone)
  that adds to a history; it is not a value of the plan. The history is
  needed so that paused days count neither in the progress nor as missed
  in the occurrences, also after resuming.
- `PATCH` stays "change the plan", and its rule "missing stays, `null`
  clears" stays unambiguous. A field `pausedUntil` would need `null` for
  "resume" and another value for "paused without an end".
- The buttons „Pausieren“ and „Fortsetzen“ map to one request each.
  Sending one twice changes nothing more.

*Alternative:* a field `pausedUntil` for `PATCH`: one endpoint fewer, but
the history would have to be derived, and "without an end" needs a value
of its own.

**Errors**

| HTTP | Code | Note | `message` |
|---|---|---|---|
| 400 | `INVALID_ID` | | |
| 400 | `INVALID_REQUEST` | `until` before today (`details.field`: `until`, `details.value`) | Das Ende der Pause darf nicht vor heute liegen. |
| 400 | `INVALID_REQUEST` | `until` not a valid date / not from 2000 to 2099 (`details.field`: `until`) | Das Datum muss im Format JJJJ-MM-TT angegeben werden. / Das Datum muss zwischen 2000 und 2099 liegen. |
| 400 | `INVALID_REQUEST` | Unknown field; body not a JSON object | Unbekanntes Feld: from. / Bitte die Pause als JSON-Objekt schicken. |
| 404 | `ROUTINE_NOT_FOUND` | Checked before the body | Diese Routine gibt es nicht. |
| 409 | `ROUTINE_LIMIT_REACHED` | `details.limit`: `pauses`, `details.max`: `100` | Diese Routine wurde schon zu oft pausiert. |
| 500 | `INTERNAL_ERROR` | | |

`details.reason` for `INVALID_REQUEST` (since 2026-12-04; see
[reasons for field errors](#reasons-for-field-errors)).
A body that is not a JSON object has no `field` and no `reason`.

| `details.field` | Case | `reason` | Other `details` |
|---|---|---|---|
| the field, e.g. `from` | Unknown field | `unknown_field` | – |
| `until` | Not a string | `wrong_type` | `value` |
| `until` | Not `YYYY-MM-DD`, or the day does not exist | `invalid_format` | `value` |
| `until` | Before 2000 or after 2099 | `out_of_range` | `min`: `2000`, `max`: `2099` (years) |
| `until` | Before today (the pause begins today) | `before_start` | `value` |

### 3.22 Resume a routine

```http
POST /api/v1/routines/6742c0a1b2c3d4e5f6a7b8c9/resume
```

No body; a body is ignored. Like pausing, with a condition on the old
pauses and at most 3 attempts.

**Processing in the backend**

1. If a pause includes today: if it began today, it is removed; otherwise
   its `until` becomes yesterday. Today's occurrences are due again, also
   the earlier ones of today without a log.
2. If no pause includes today, nothing changes.

**Response `200 OK`:** the full routine. The app plans its reminders
again.

**Errors**

| HTTP | Code | Note |
|---|---|---|
| 400 | `INVALID_ID` | |
| 404 | `ROUTINE_NOT_FOUND` | |
| 500 | `INTERNAL_ERROR` | |

### 3.23 Delete a routine

```http
DELETE /api/v1/routines/6742c0a1b2c3d4e5f6a7b8c9
```

No body.

**Processing in the backend**

1. (Stage 2) Remove the routine's pending suggestions from the user's
   entries.
2. Delete the routine's logs, including those confirmed from entries
   (stage 2); the entries themselves stay.
3. Delete the routine.
4. Delete the routine's logs once more to catch logs added during steps 2
   and 3. An insert after this pass has its own check in 3.26.

If deleting the logs fails before step 3, the routine stays visible and
the user can retry. If step 4 fails, the routine has already been deleted.
Both failures return `500 INTERNAL_ERROR`. Once deletion starts it continues
even if the app disconnects.

**Response `204 No Content`.** The app cancels the routine's reminders.

**Errors**

| HTTP | Code | Note |
|---|---|---|
| 400 | `INVALID_ID` | |
| 404 | `ROUTINE_NOT_FOUND` | Also when deleting the same routine a second time, and for a routine of another user (nothing is deleted) |
| 500 | `INTERNAL_ERROR` | |

### 3.24 List occurrences

The basis for the reminders and for the view of a day.

```http
GET /api/v1/routines/occurrences?from=2026-11-23&to=2026-11-29&module=health
```

**Request**

| Parameter | Values | Default |
|---|---|---|
| `from` | `YYYY-MM-DD` | today (user's time zone) |
| `to` | `YYYY-MM-DD`, not before `from`, at most 31 days including both | `from` + 6 days |
| `module` | see [modules](#modules) | `health` |

The list holds the occurrences of all the user's routines of the module on
these days, in every status, sorted by `dueAt` ascending, then
`routineId`. Logs without an occurrence are not in it (see 3.25).

**Response `200 OK`** (for `from` = `to` = 2026-11-23)

```json
{
  "from": "2026-11-23",
  "to": "2026-11-23",
  "occurrences": [
    {
      "routineId": "6742bf10a1b2c3d4e5f6a7b8",
      "dueAt": "2026-11-23T07:00:00Z",
      "date": "2026-11-23",
      "time": "08:00",
      "status": "done",
      "logId": "6742d2b1c3d4e5f6a7b8c9d0"
    },
    {
      "routineId": "6742c0a1b2c3d4e5f6a7b8c9",
      "dueAt": "2026-11-23T07:00:00Z",
      "date": "2026-11-23",
      "time": "08:00",
      "status": "done",
      "logId": "6742d3e4f5a6b7c8d9e0f1a2"
    },
    {
      "routineId": "6742c0a1b2c3d4e5f6a7b8c9",
      "dueAt": "2026-11-23T19:00:00Z",
      "date": "2026-11-23",
      "time": "20:00",
      "status": "open",
      "logId": null
    }
  ],
  "count": 3
}
```

**Processing in the backend**

1. Load the user's routines of the module and their logs on these days.
2. Expand each schedule in the user's time zone ([3.16](#schedule)),
   connect the logs ([logs](#logs), rule 2) and mark paused days.

The path is fixed; Go's `ServeMux` gives `/routines/occurrences` precedence
over `/routines/{id}` (`occurrences` is never a valid ObjectId).

**Errors**

| HTTP | Code | Note | `message` |
|---|---|---|---|
| 400 | `INVALID_PARAMETER` | Unknown `module` (checked first) | Unbekanntes Modul. Im Prototyp gibt es nur health. |
| 400 | `INVALID_PARAMETER` | `from` or `to` not a valid date | Das Datum muss im Format JJJJ-MM-TT angegeben werden. |
| 400 | `INVALID_PARAMETER` | `to` before `from` | Das Ende des Zeitraums darf nicht vor dem Anfang liegen. |
| 400 | `INVALID_PARAMETER` | More than 31 days | Der Zeitraum darf höchstens 31 Tage umfassen. |
| 500 | `INTERNAL_ERROR` | | |

`details.parameter` and `details.value` name the parameter as sent. For a
wrong range that is `to`, or `from` if `to` was missing (then `to` is
its default).

### 3.25 List the logs of a routine

```http
GET /api/v1/routines/6742c0a1b2c3d4e5f6a7b8c9/logs?from=2026-10-25&to=2026-11-23
```

**Request**

| Parameter | Values | Default |
|---|---|---|
| `from` | `YYYY-MM-DD` | `to` − 29 days |
| `to` | `YYYY-MM-DD`, not before `from`, at most 366 days including both | today |

The day of a log is the day of its `takenAt` in the user's time zone. The
list is sorted by `takenAt` descending, then `id` in the same order.

**Response `200 OK`**

```json
{
  "logs": [
    {
      "id": "6742d3e4f5a6b7c8d9e0f1a2",
      "routineId": "6742c0a1b2c3d4e5f6a7b8c9",
      "dueAt": "2026-11-23T07:00:00Z",
      "takenAt": "2026-11-23T07:04:12Z",
      "status": "done",
      "amount": null,
      "source": "notification",
      "entryId": null,
      "timeZone": "Europe/Vienna",
      "createdAt": "2026-11-23T07:04:12Z"
    }
  ],
  "count": 1
}
```

No logs: `"logs": []` and `"count": 0`.

**Errors**

| HTTP | Code | Note |
|---|---|---|
| 400 | `INVALID_ID` | |
| 400 | `INVALID_PARAMETER` | `from` or `to` not a valid date, `to` before `from`, more than 366 days; messages and `details` as in 3.24 (checked after the routine: an unknown routine is `404` first) |
| 404 | `ROUTINE_NOT_FOUND` | |
| 500 | `INTERNAL_ERROR` | |

### 3.26 Add a log

```http
POST /api/v1/routines/6742c0a1b2c3d4e5f6a7b8c9/logs
Content-Type: application/json
```

**Request**

| Field | Type | Note |
|---|---|---|
| `status` | String | Required: `done` or `skipped` |
| `source` | String | Required: `manual` or `notification`. `entry` only arises through 3.28. |
| `dueAt` | String or `null` | The occurrence, as `dueAt` from 3.24. Missing or `null`: without an occurrence. |
| `takenAt` | String or `null` | RFC 3339; stored as UTC, to the millisecond (sent back in seconds like every point in time). Missing or `null`: the server time. The app only sends it if the user entered a time (logging afterwards), never the phone's clock as "now". |
| `amount` | Number or `null` | Only for `done`; missing or `null`: the routine's `amount`. Must be missing or `null` for `skipped`. Also allowed for a routine without `amount`: stored, but counts nowhere. |

```json
{
  "dueAt": "2026-11-23T07:00:00Z",
  "status": "done",
  "source": "notification"
}
```

**Processing in the backend**

1. Check the body:
   - `dueAt` must be an occurrence of the routine, and its day must not be
     after today. Occurrences on paused days may be logged.
   - The day of `takenAt` in the user's time zone must be 2000-01-01 or
     later. In Vienna, for example, `1999-12-31T23:00:00Z` is already
     midnight on 2000-01-01.
   - `takenAt` must not be later than the server time plus 5 minutes. The
     5 minutes allow for a time picker that starts from the phone's clock.
   - `amount` must follow the rules of 3.16.
2. If the occurrence already has a log: `409 ROUTINE_LOG_EXISTS`.
3. At most 100 logs per routine and local day of `takenAt`.
4. Store the log with `userId`, the user's `timeZone` and `createdAt`.
   The unique index on the occurrence also catches two requests at the
   same moment (then `409` as in step 2).
5. Read the user's routine again. If it is gone, remove the new log if
   still present and return `404 ROUTINE_NOT_FOUND`. The check and cleanup
   continue if the client disconnects. If the read itself fails, the log
   was already stored. Return `201` and record the user, routine and log
   IDs in a warning.

If a request has several errors, the first in this order is reported:
invalid ID, routine of the user (`404`), body not an object, unknown field
(alphabetical), `status`, `source`, format of `dueAt`, format of
`takenAt`, type of `amount`, `dueAt` is an occurrence, its day not after
today, local day of `takenAt` on or after 2000-01-01, `takenAt` at most
5 minutes ahead, `amount` with `skipped`, range of `amount`, `409`, limit
per day.

Logging works in every status of the routine (also paused, upcoming or
ended), e.g. to add a log afterwards.

**Response `201 Created`:** the log as in [3.16](#logs). There is no `GET`
for a single log and therefore no `Location` header.

**Errors**

| HTTP | Code | Note | `message` |
|---|---|---|---|
| 400 | `INVALID_ID` | | |
| 400 | `INVALID_REQUEST` | `dueAt` is no occurrence of the routine (`details.field`: `dueAt`) | Zu diesem Zeitpunkt ist kein Termin der Routine geplant. |
| 400 | `INVALID_REQUEST` | `dueAt` after today | Termine in der Zukunft können noch nicht eingetragen werden. |
| 400 | `INVALID_REQUEST` | Local day of `takenAt` before 2000-01-01 | Der Zeitpunkt darf nicht vor dem Jahr 2000 liegen. |
| 400 | `INVALID_REQUEST` | `takenAt` in the future | Der Zeitpunkt darf nicht in der Zukunft liegen. |
| 400 | `INVALID_REQUEST` | `amount` with `skipped` | Ausgelassene Termine haben keine Menge. |
| 400 | `INVALID_REQUEST` | `status` missing or not `done`/`skipped` (`details.field`: `status`) | Unbekannter Status. |
| 400 | `INVALID_REQUEST` | `source` missing or not `manual`/`notification`, also `entry` (`details.field`: `source`) | Unbekannte Herkunft. |
| 400 | `INVALID_REQUEST` | `dueAt` or `takenAt` not an RFC 3339 point in time | Bitte einen gültigen Zeitpunkt angeben. |
| 400 | `INVALID_REQUEST` | `amount` not a number, not greater than 0 or above 100,000 | Die Menge muss größer als 0 und höchstens 100.000 sein. |
| 400 | `INVALID_REQUEST` | Unknown field (e.g. `entryId`); body not a JSON object | Unbekanntes Feld: entryId. / Bitte den Verlaufseintrag als JSON-Objekt schicken. |
| 404 | `ROUTINE_NOT_FOUND` | | Diese Routine gibt es nicht. |
| 409 | `ROUTINE_LOG_EXISTS` | The occurrence already has a log; `details.logId` names it. The app treats it as "already done" ([reminders](#reminders-in-the-app)). | Dieser Termin ist schon eingetragen. |
| 409 | `ROUTINE_LIMIT_REACHED` | `details.limit`: `logs`, `details.max`: `100` | Für heute sind bei dieser Routine keine weiteren Einträge möglich. |
| 500 | `INTERNAL_ERROR` | | |

`details.reason` for `INVALID_REQUEST` (since 2026-12-04; see
[reasons for field errors](#reasons-for-field-errors)).
The same applies to 3.28. A body that is not a JSON object has no `field`
and no `reason`.

| `details.field` | Case | `reason` | Other `details` |
|---|---|---|---|
| the field, e.g. `entryId` | Unknown field | `unknown_field` | – |
| `status` | Missing or `null` | `required` | – |
| `status` | Not a string | `wrong_type` | `value` |
| `status` | Not `done` or `skipped` | `unknown_value` | `value` |
| `source` | Missing or `null` | `required` | – |
| `source` | Not a string | `wrong_type` | `value` |
| `source` | Not `manual` or `notification` (also `entry`) | `unknown_value` | `value` |
| `dueAt`, `takenAt` | Not a string | `wrong_type` | `value` |
| `dueAt`, `takenAt` | Not an RFC 3339 point in time | `invalid_format` | `value` |
| `dueAt` | No occurrence of the routine | `unknown_value` | `value` |
| `dueAt` | Its day is after today | `in_future` | `value` |
| `takenAt` | Local day before 2000-01-01 | `out_of_range` | `value`, `min`: `2000` (year) |
| `takenAt` | Later than now + 5 minutes | `in_future` | `value` |
| `amount` | Not a number | `wrong_type` | `value` |
| `amount` | Not greater than 0, or above 100,000 | `out_of_range` | `max`: `100000` |
| `amount` | An amount with `skipped` | `not_allowed` | `value` |

```json
{
  "error": {
    "code": "ROUTINE_LOG_EXISTS",
    "message": "Dieser Termin ist schon eingetragen.",
    "details": { "logId": "6742d3e4f5a6b7c8d9e0f1a2" }
  }
}
```

### 3.27 Delete a log

```http
DELETE /api/v1/routines/6742c0a1b2c3d4e5f6a7b8c9/logs/6742d3e4f5a6b7c8d9e0f1a2
```

No body. Afterwards the occurrence is open again; the app plans its
reminder again if it is still ahead. For a log from a suggestion, the
suggestion does not come back.

**Response `204 No Content`.**

**Errors**

| HTTP | Code | Note |
|---|---|---|
| 400 | `INVALID_ID` | `{id}` or `{logId}` is not a valid ObjectId |
| 404 | `ROUTINE_NOT_FOUND` | |
| 404 | `ROUTINE_LOG_NOT_FOUND` | No log with this ID in this routine; also when deleting it a second time |
| 500 | `INTERNAL_ERROR` | |

### 3.28 Confirm a routine suggestion (proposal, stage 2)

In the review after an upload, or later in the entry, the user confirms a
[routine suggestion](#routine-suggestions-proposal-stage-2). Only then does it
count.

```http
POST /api/v1/entries/6727a1f3c2b4e5d6f7a8b9c0/routine-suggestions/s1/confirm
Content-Type: application/json
```

**Request**

The body is optional. Without a body (or with `{}`) the suggestion is
taken as it is.

| Field | Type | Note |
|---|---|---|
| `amount` | Number or `null` | Missing: the suggestion's `amount`. `null` (or the suggestion has none): the routine's `amount`. |
| `takenAt` | String | Missing: the suggestion's `takenAt`. The app sends it if the user changed the time; for `timeStated: false` it always asks. |
| `dueAt` | String or `null` | Missing: the backend assigns the occurrence (below). `null`: without an occurrence. A value: rules as in 3.26. |

```json
{
  "takenAt": "2026-11-22T19:30:00Z"
}
```

**Assignment to an occurrence:** the occurrence of the routine on the same
day as `takenAt` (user's time zone) that has no log yet and is nearest to
`takenAt`, also on a paused day. On a tie, the earlier one. If there is
none, the log has no occurrence (`dueAt: null`).

**Processing in the backend**

1. The entry must belong to the user (`404 ENTRY_NOT_FOUND`), the
   suggestion must be on it (`404 ROUTINE_SUGGESTION_NOT_FOUND`).
2. Check the body as in 3.26 (`takenAt`, `amount`, an explicit `dueAt`).
3. Create the log with `status: done`, `source: entry`, `entryId`, then
   remove the suggestion from the entry. If removing fails, the backend
   deletes the log again and answers `500`; nothing is half done.

**Response `201 Created`:** the log as in [3.16](#logs). The app removes
the suggestion from the entry it shows (or loads `GET /entries/{id}`
again) and plans its reminders again.

```json
{
  "id": "6742e0a1b2c3d4e5f6a7b8c9",
  "routineId": "6742c0a1b2c3d4e5f6a7b8c9",
  "dueAt": "2026-11-22T19:00:00Z",
  "takenAt": "2026-11-22T19:30:00Z",
  "status": "done",
  "amount": null,
  "source": "entry",
  "entryId": "6727a1f3c2b4e5d6f7a8b9c0",
  "timeZone": "Europe/Vienna",
  "createdAt": "2026-11-23T17:44:51Z"
}
```

**Errors**

| HTTP | Code | Note |
|---|---|---|
| 400 | `INVALID_ID` | `{id}` is not a valid ObjectId |
| 400 | `INVALID_REQUEST` | As in 3.26 |
| 404 | `ENTRY_NOT_FOUND` | No entry with this ID, or it belongs to another user |
| 404 | `ROUTINE_SUGGESTION_NOT_FOUND` | No such suggestion on the entry, also when it was already confirmed or rejected; `details.suggestionId` |
| 409 | `ROUTINE_LOG_EXISTS` | Only with an explicit `dueAt` that already has a log; `details.logId` |
| 409 | `ROUTINE_LIMIT_REACHED` | `details.limit`: `logs` |
| 500 | `INTERNAL_ERROR` | |

### 3.29 Reject a routine suggestion (proposal, stage 2)

```http
DELETE /api/v1/entries/6727a1f3c2b4e5d6f7a8b9c0/routine-suggestions/s1
```

No body. Removes the suggestion from the entry; nothing else changes.

**Response `204 No Content`.**

**Errors**

| HTTP | Code | Note |
|---|---|---|
| 400 | `INVALID_ID` | `{id}` is not a valid ObjectId |
| 404 | `ENTRY_NOT_FOUND` | |
| 404 | `ROUTINE_SUGGESTION_NOT_FOUND` | Also when rejecting it a second time; `details.suggestionId` |
| 500 | `INTERNAL_ERROR` | |

### 3.30 Read a failed entry again

```http
POST /api/v1/entries/6750a1b2c3d4e5f6a7b8c9d0/retry
```

For an entry with status `failed`, e.g. after `MODEL_UNAVAILABLE`; no body
needed. The app offers it as „Erneut versuchen“. Since 2027-01-01 also for an
entry that is `ready`:
[reading a ready entry again](#reading-a-ready-entry-again).

**Processing in the backend**

1. The entry must belong to the user (`404`) and not be `processing` (`409
   ENTRY_NOT_FAILED`).
2. Count it against the daily limit `uploads`, like a new upload: reading
   calls the vision LLM again.
3. Set `status: processing` and `error: null` and put the entry at the end
   of the worker's queue. `id`, `importedAt` and the original file stay the
   same.

**Response `202 Accepted`:** the full entry in its `processing` form, as in
[3.1](#in-the-background).

**Errors**

| HTTP | Code | Note |
|---|---|---|
| 400 | `INVALID_ID` | `{id}` is not a valid ObjectId |
| 404 | `ENTRY_NOT_FOUND` | No entry with this ID, or it belongs to another user |
| 409 | `ENTRY_NOT_FAILED` | The entry is `processing`; `details.status` |
| 429 | `LIMIT_REACHED` | Daily limit reached, `details.limit`: `uploads` |
| 500 | `INTERNAL_ERROR` | |

#### Reading a ready entry again

Implemented since 2027-01-01 (proposal of 2026-12-26). Before, a `ready`
entry was `409 ENTRY_NOT_FAILED`. An entry from before the
[kinds](#kinds-rows-and-own-dates-proposal-2026-12-26) has no fields, and uploading its file again is `409 DUPLICATE`. So this
request also takes an entry that is `ready`. The daily limit, the queue and
the answer `202` are the same as above.

- **Body:** none, `{}` or `{ "discardCorrections": true }`; `false` counts
  as missing. Until 2027-01-01 a body was ignored.
- **Corrections:** if the entry has corrections or added values, reading it
  again would lose them. The answer is then `409 ENTRY_HAS_CORRECTIONS`, and
  nothing changes; `details.count` is the number of items in `corrections`,
  where an added value has one too. The app asks the user and sends the
  request again with `{ "discardCorrections": true }`.
- **While it is read** the entry has its `processing` form like any other
  one ([3.1](#in-the-background)): `type` is `null`, `facts` is empty, it
  cannot be corrected, and questions and the values over time leave it out.
- **The old reading stays stored** until the new one is complete. Then
  everything recognized is replaced in one step: `type`, `documentDate`,
  `issuer`, `fullText`, `facts` and `verification`, together with the chunks
  and the words read from the original (one transaction). `corrections` is
  `[]` and `reviewedAt` is `null`, because nobody has checked the new values. `id`,
  `importedAt` and the original file stay.
- **If the new reading fails for good** (after `MODEL_UNAVAILABLE` only when
  the pauses of 3.1, step 4 are over), the entry is `ready` again as it was,
  with its corrections and `reviewedAt`. It does not become `failed`. `error`
  then says why the new reading failed (`code` and `message` as for a `failed`
  entry), until the entry is read again. So the app can tell the user that
  nothing has changed; an app from before looks at `error` only for `failed`.
- `processing` stays `409 ENTRY_NOT_FAILED`, so two requests at the same time
  read the entry once.
- **An app from before** sends this request only for an entry that it last
  saw as `failed`. If the entry has become `ready` in the meantime, it is
  read again.

More errors:

| HTTP | Code | Note |
|---|---|---|
| 400 | `INVALID_REQUEST` | The body is not a JSON object; an unknown key (`details.reason` `unknown_field`); `discardCorrections` neither `true` nor `false` (`wrong_type`) |
| 409 | `ENTRY_HAS_CORRECTIONS` | The entry has corrections or added values, and the body does not say `"discardCorrections": true`; `details.count` |

### 3.31 Mark an entry as reviewed

```http
PUT /api/v1/entries/6727a1f3c2b4e5d6f7a8b9c0/review
```

No body (an empty body or `{}` is accepted). The user has compared the
recognized values with the original; the app sends this with „Geprüft“ in
the entry and in „Alle prüfen (n)“.

- Sets `reviewedAt` to the current time. If it is already set, it stays:
  calling again changes nothing.
- Also allowed for an entry with `needsReview: false`.
- Taking a review back is not planned.

**Response `200 OK`:** the full entry as it is stored, with `reviewedAt`
set, `needsReview: false` and `reviewReasons: []`. A correction stored in
the meantime is in it.

**Errors**

| HTTP | Code | Note |
|---|---|---|
| 400 | `INVALID_ID` | `{id}` is not a valid ObjectId |
| 400 | `INVALID_REQUEST` | The body is neither empty nor `{}` |
| 404 | `ENTRY_NOT_FOUND` | No entry with this ID, or it belongs to another user |
| 409 | `ENTRY_NOT_READY` | The entry is `processing` or `failed`; `details.status` |
| 500 | `INTERNAL_ERROR` | |

### 3.32 Values over time

```http
GET /api/v1/series?module=health
```

The lab values of the user's own documents, grouped into series: one series
per value (e.g. haemoglobin) and unit. The app draws a chart per series
(„Verlauf“). Nothing is computed beyond grouping, parsing numbers and
converting between prefixes of the same unit: no trend, no assessment, no
average (CLAUDE.md: no medical assessments). Nothing is stored; the backend
builds the series from the entries on every request.

**Request**

| Parameter | Values | Default |
|---|---|---|
| `module` | see [modules](#modules) | `health` |

**Which values count**

- Only facts of the user's own `ready` entries of the module, never of a
  prescription (`type: prescription`): a dose like „Ibuprofen 400 mg“ is
  no lab value. Since 2027-01-01 the definition of the
  [kind](#kinds-rows-and-own-dates-proposal-2026-12-26) says so, and a value
  with a `field` follows [fields and own dates](#fields-and-own-dates).
- Only values the app may show as checked: the field is `confirmed` or
  `corrected_confirmed` in [`verification`](#verification), or the user
  marked the entry as reviewed (`reviewedAt` set, [3.31](#331-mark-an-entry-as-reviewed)).
  `confirmed` includes a value two models read the same (`source: model`,
  "Second reading model" under [processing status and review](#processing-status-and-review));
  decided so for the test weeks (2026-12-16).
  An unconfirmed value of an entry that was not reviewed is left out, and
  so is a `confirmed` one that the second model read differently
  (`read_differently` in `reviewReasons`, since 2026-12-25).
- A fact whose `value` is `""` is never a point.
- Only entries with a `documentDate` (the chart needs a date), or since
  2027-01-01 values with a `date` of their own.
- The current value counts: after a correction ([3.5](#35-correct-recognized-values)) the corrected one.
- One entry gives at most one point per series, without the values that have a
  `date` of their own. If two of its values fall
  into the same series (e.g. „Kreatinin“ from blood and from urine in an
  entry from before 2026-12-26, both in mg/dl), both are left out: which
  one belongs to the course is ambiguous.
- A value with a `field` that several entries have for the same day counts
  once (since 2027-01-02, [fields and own dates](#fields-and-own-dates)).

**Grouping: which values form one series**

1. **Name.** The name is normalized: case does not matter, spaces at the
   start and end are removed, several spaces count as one. Then a fixed
   list of synonyms (`core.SeriesSynonyms`) maps common spellings to one
   value, e.g. „Hb“, „HGB“, „Hämoglobin“, „Hämoglobin (Hb)“ → haemoglobin, „RR“ → blood pressure.
   Only exact names from the list are merged, never by a similar beginning:
   „HbA1c“ is never „Hb“, „Eisen“ never „Ferritin“. Tests check these
   pairs. A name that is not in the list forms its own series. So a value
   with a label behind its name (since 2026-12-26, `name` under
   [`facts`](#fields)) is in another series than the blood value:
   „Kreatinin (Urin)“ and „Kreatinin“. An entry from before keeps its
   names, and an old urine value stays in the series of the blood value.
   The list has no names with a label: „Krea (Urin)“ and
   „Kreatinin (Urin)“ are two series.
2. **Unit.** Units that differ only by a prefix are converted to one unit
   of the series, e.g. g/l → g/dl (÷ 10), µmol/l → mmol/l (÷ 1000),
   G/l = /nl = 10^9/l. Cells per µl (`/µl`) stand apart: urine counts
   are printed per µl too and would otherwise join the blood count. The factor is the same for every substance, so this
   is safe. Units of a different kind are **never** converted: mg/dl and
   mmol/l need the molar mass of the substance; a wrong factor would give
   a wrong value. Such a value forms a series of its own (same name, other
   unit). A value without a unit only joins a series without a unit.
3. The unit of a series is the unit of its newest point. Converted points
   carry `converted: true`; their printed value and unit stay unchanged.

**Numbers**

A value counts as a number if it is a decimal number with `,` or `.` as
decimal separator (`14,2`, `14.2`, `128`, `-1,5`). Everything else is kept
as text and not drawn: `<0,5`, `>90`, `negativ`, `+`, and the ambiguous
`1.234,5` and `1.234`. A comma is always a decimal separator (`1,234` is
1.234, as in German documents); a dot followed by exactly three digits
after a non-zero integer part (`1.234`) could be thousands or decimals and
is therefore no number. `0.123` is a number. Such points have `number: null`; the app lists them below the
chart.

**Pairs.** A value printed as two numbers with a slash (`135/85`,
`135 / 85`) in the unit mmHg is a blood pressure: `number` is the upper,
`number2` the lower value, both as printed. Only for mmHg, so `1/2` or a
date is never read as a pair. A pair has no band (`low` and `high` are
`null`); the app draws two lines.

The reference range is parsed the same way, if it is printed in the
form `a - b`, `a–b`, `< b`, `<= b`, `> a` or `>= a`; otherwise `low` and
`high` are `null` and the app shows `reference` as text. Each point keeps
the range of **its own** document: labs measure with different methods and
print different ranges, so there is no common range per series.

**Response `200 OK`**

```json
{
  "series": [
    {
      "key": "=haemoglobin|g/dl",
      "name": "Hämoglobin",
      "unit": "g/dl",
      "points": [
        {
          "entryId": "6727a1f3c2b4e5d6f7a8b9c0",
          "factId": "f3",
          "date": "2026-01-20",
          "value": "131",
          "unit": "g/l",
          "reference": "135 - 175",
          "flag": "L",
          "number": 13.1,
          "number2": null,
          "low": 13.5,
          "high": 17.5,
          "converted": true,
          "issuer": "Labor Muster GmbH"
        },
        {
          "entryId": "6750a1b2c3d4e5f6a7b8c9d0",
          "factId": "f1",
          "date": "2026-10-28",
          "value": "14,2",
          "unit": "g/dl",
          "reference": "13,5 - 17,5",
          "flag": null,
          "number": 14.2,
          "number2": null,
          "low": 13.5,
          "high": 17.5,
          "converted": false,
          "issuer": "Labor Beispiel, Wien"
        }
      ]
    }
  ]
}
```

**`series[]`**

| Field | Type | Note |
|---|---|---|
| `key` | String | Stable within the response, for the app (e.g. as a list key). Not for display, not stored. |
| `name` | String | The name as printed in the newest document of the series |
| `unit` | String or `null` | Unit of the series (the numbers of every point are in it); `null` for values without a unit |
| `points` | List | At least 2 points, or 1 if it is a value with a `field` (since 2027-01-02), oldest `date` first; on the same date by `importedAt` of the entry, then by the order of the facts |

A series with only one point is left out, unless the point is a value with a
`field`: one lab value is no course, but one infusion is worth showing. The app
then shows the value without a chart. The list is sorted by `name` (case does not
matter), then by `unit`.

**`points[]`**

Text fields are exactly as printed in the document (after a correction:
as corrected). Numbers are in the unit of the series; the app formats them
in its language.

| Field | Type | Note |
|---|---|---|
| `entryId` | String | The entry; the app opens it on a tap |
| `factId` | String | The fact in the entry (`f1`, …), for the jump to the original |
| `date` | String | The own `date` of the fact, otherwise `documentDate` of the entry (`YYYY-MM-DD`) |
| `value` | String | The value as printed |
| `unit` | String or `null` | The unit as printed |
| `reference` | String or `null` | The reference range as printed |
| `flag` | String or `null` | The lab's own mark as printed (`H`, `L`, `*`, `+` …), see [fields](#fields); never computed by the backend |
| `number` | Number or `null` | The value as a number in the unit of the series; `null` if it is not a number (see above), then it is not drawn |
| `number2` | Number or `null` | Only for a pair in mmHg (`135/85`): the lower value; `number` is then the upper one. `null` otherwise |
| `low`, `high` | Number or `null` | The range as numbers in the unit of the series, for the band in the chart; `null` where open or not readable |
| `issuer` | String or `null` | Issuer of the entry, so that the app can show whose reference range a point has |
| `converted` | Boolean | `true` if `number`, `low` and `high` were converted by a prefix factor from `unit` (e.g. g/l → g/dl). The app marks such a point („umgerechnet“). Spellings of the same unit (G/l and /nl) are not a conversion |

**Errors**

| HTTP | Code | Note |
|---|---|---|
| 400 | `INVALID_PARAMETER` | Unknown `module`; `details.parameter`, `details.value` (as in [3.2](#32-list-entries-for-the-timeline)) |
| 500 | `INTERNAL_ERROR` | |

**Not built (later)**

- Questions about the series („Wann wurde mein Blutdruck schlechter?“):
  the model would get the numbers; relations only, never causes.
- Values from routines (amounts) in the same chart.
- Converting between kinds of units (mg/dl ↔ mmol/l).

#### Fields and own dates

Implemented since 2027-01-01 (proposal of 2026-12-26). With the
[kinds](#kinds-rows-and-own-dates-proposal-2026-12-26):

- The `date` of a point is the `date` of the fact, otherwise the
  `documentDate` of the entry. So an entry without `documentDate` counts
  with the values that have a date of their own.
- Values with a date of their own are all points, also several of one entry
  and of one day, in the order of the document. For values without one, the
  rule above stays: two in the same series are both left out.
- A fact with a `field` is a point only if the field has `"chart": true`
  ([3.33](#333-kinds-and-their-fields)). A fact without
  one counts as above, so never in a prescription. The fields of a
  prescription are not drawn, so its doses stay out of the charts. A `field`
  that the kind does not have (after a correction of `type`) counts as none.
- The series has the German name of the field, and the synonyms of rule 1
  apply to it: a „Puls“ and a printed „Herzfrequenz“ are one series.
- An `amount` belongs to the `preparation` in its row, and the series has
  the name that stands there: „Ferromust“ in mg. Two preparations are two
  series. If no row has a `preparation` of its own, the only one outside of the
  rows counts for every row (since 2027-01-02): the head of the card names it,
  the lines only say when and how much. As soon as one row has its own, also an
  empty one, an amount in a row without one is left out; so it is if the head
  has none or several. The `preparation` has to be checked like the amount,
  because it is the name of the series.
- Since 2027-01-02: a card is often photographed again when it has more rows,
  and a letter may name the same infusion. So values with a `field` in one
  series count once if several entries have the same amount for the same day.
  Amounts are compared after the conversion (1 g is 1000 mg); what is no
  number, as it stands. Of each day and amount the entry that has it most often
  gives its points: two infusions of one day on one card stay two points. If
  several have it as often, the one imported last does, and a tap opens the
  fullest card. Values without a `field` never count as repeated: two reports
  with the same value on one day are two measurements.
- Since 2027-01-02: a series of values with a `field` needs only one point.
- This name stays as it stands: the list of synonyms (rule 1 under
  "Grouping") is for names of lab values and does not apply to it. Case and
  spaces do not matter, as there.
- `mg`, `g` and `µg` differ only by a prefix, so they are one series (rule 2
  under "Grouping"), like the units per volume (g/l, mg/dl …).
- If a value with a `field` has no `unit`, and the field has exactly one
  usual unit (`units` in
  [3.33](#333-kinds-and-their-fields)), the value counts
  with this unit: a dictated „Puls 68“ is in the series in /min. The `unit`
  of the point is then this unit; the fact in the entry stays without one.
- Only here, „zu“ between the two numbers of a `blood_pressure` counts as a
  slash: „128 zu 82“ is the pair 128 and 82. The `value` of the point stays
  „128 zu 82“.

A complete answer for a user whose only entry is
[examples/entry_infusion_card.json](examples/entry_infusion_card.json):
[examples/series_infusion_card.json](examples/series_infusion_card.json). It
has one series, „Ferromust“ in g with a value converted from mg. The only amount
of the second preparation is not confirmed (its day was misread), so it has no
series before the user has reviewed the entry.

### 3.33 Kinds and their fields

> **Implemented since 2027-01-01** (proposal of 2026-12-26). Switched on are
> the four kinds from before. A backend from before answers
> `404 NOT_FOUND`.

```http
GET /api/v1/kinds?module=health
```

The kinds of entries of a module and the fields of each kind
([section 2](#kinds-rows-and-own-dates-proposal-2026-12-26)), so that a new
kind or field needs no new app. Only kinds that are switched on are in the
answer. The request needs a token, but the answer is the
same for every user. The names are in the
[language of the request](#language-of-a-request). The app asks once per
start and after a change of its language, and keeps the last answer for
times without a connection.

**Request**

| Parameter | Values | Default |
|---|---|---|
| `module` | see [modules](#modules) | `health` |

**Response `200 OK`** (with `Accept-Language: de`; three of the ten kinds).
The complete answers with all ten kinds switched on:
[examples/kinds_health_de.json](examples/kinds_health_de.json),
[examples/kinds_health_en.json](examples/kinds_health_en.json).

```json
{
  "module": "health",
  "kinds": [
    {
      "id": "lab_report",
      "name": "Laborbefund",
      "icon": "lab",
      "fields": []
    },
    {
      "id": "prescription",
      "name": "Rezept",
      "icon": "pill",
      "fields": [
        { "id": "medicine", "name": "Medikament", "type": "text", "units": [], "chart": false },
        { "id": "strength", "name": "Stärke", "type": "number", "units": ["mg", "µg", "ml"], "chart": false },
        { "id": "intake", "name": "Einnahme", "type": "text", "units": [], "chart": false },
        { "id": "pack", "name": "Packung", "type": "number", "units": [], "chart": false }
      ]
    },
    {
      "id": "infusion",
      "name": "Infusion",
      "icon": "drip",
      "fields": [
        { "id": "preparation", "name": "Präparat", "type": "text", "units": [], "chart": false },
        { "id": "amount", "name": "Menge", "type": "number", "units": ["mg", "g", "ml"], "chart": true },
        { "id": "place", "name": "Ort", "type": "text", "units": [], "chart": false },
        { "id": "symptoms", "name": "Beschwerden", "type": "text", "units": [], "chart": false },
        { "id": "next", "name": "Nächster Termin", "type": "date", "units": [], "chart": false }
      ]
    }
  ],
  "contexts": [
    { "id": "blood", "name": "Blut" },
    { "id": "urine", "name": "Urin" },
    { "id": "other", "name": "anderes Material" }
  ]
}
```

| Field | Type | Note |
|---|---|---|
| `module` | String | The module asked for |
| `kinds` | List | The kinds, in the order for display |
| `contexts` | List | What a laboratory value of this module can refer to (`id`, `name`), for the correction of `context` ([3.5](#35-correct-recognized-values)). It belongs to the module and not to a kind, because a letter can hold lab values too. `[]` if the module has none. |

**`kinds[]`**

| Field | Type | Note |
|---|---|---|
| `id` | String | The value of `type` |
| `name` | String | Name for display |
| `icon` | String | A short key, which the app maps to a picture. For a key it does not know it shows the neutral one, so a new kind needs no new app. |
| `fields` | List | The fields in the order for display; `[]` if the kind has none |

All kinds of `health`, in the order for display:

| `id` | Name (de / en) | `icon` |
|---|---|---|
| `doctor_letter` | Arztbrief / Doctor's letter | `letter` |
| `lab_report` | Laborbefund / Lab report | `lab` |
| `prescription` | Rezept / Prescription | `pill` |
| `doctor_visit` | Arztbesuch / Doctor's visit | `visit` |
| `infusion` | Infusion / Infusion | `drip` |
| `vaccination` | Impfung / Vaccination | `syringe` |
| `measurement` | Messwerte / Measurements | `gauge` |
| `wellbeing` | Befinden / Wellbeing | `mood` |
| `examination` | Untersuchung / Examination | `scan` |
| `other` | Sonstiges / Other | `file` |

**`fields[]`**

| Field | Type | Note |
|---|---|---|
| `id` | String | The value of `facts[].field` |
| `name` | String | Name for display |
| `type` | String | Type of the value: `text`, `number` or `date`. For the keyboard; `value` is always a string. |
| `units` | List | Usual units, as suggestions for the input. Any other unit is allowed. |
| `chart` | Boolean | `true`: the field is drawn in the [values over time](#332-values-over-time) |

All fields of `health`:

| `id` | Name (de / en) | `type` | `units` | `chart` | Kinds |
|---|---|---|---|---|---|
| `reason` | Grund / Reason | `text` | – | no | `doctor_letter`, `doctor_visit` |
| `result` | Ergebnis / Result | `text` | – | no | `doctor_letter`, `doctor_visit`, `examination` |
| `treatment` | Behandlung / Treatment | `text` | – | no | `doctor_letter`, `doctor_visit` |
| `next` | Nächster Termin / Next appointment | `date` | – | no | `doctor_letter`, `doctor_visit`, `infusion`, `vaccination` |
| `medicine` | Medikament / Medicine | `text` | – | no | `prescription` |
| `strength` | Stärke / Strength | `number` | mg, µg, ml | no | `prescription` |
| `intake` | Einnahme / Intake | `text` | – | no | `prescription` |
| `pack` | Packung / Pack | `number` | – | no | `prescription` |
| `preparation` | Präparat / Preparation | `text` | – | no | `infusion` |
| `amount` | Menge / Amount | `number` | mg, g, ml | yes | `infusion` |
| `place` | Ort / Place | `text` | – | no | `infusion` |
| `symptoms` | Beschwerden / Symptoms | `text` | – | no | `infusion`, `vaccination`, `wellbeing` |
| `against` | Impfung gegen / Vaccination against | `text` | – | no | `vaccination` |
| `vaccine` | Impfstoff / Vaccine | `text` | – | no | `vaccination` |
| `batch` | Charge / Batch | `text` | – | no | `vaccination` |
| `blood_pressure` | Blutdruck / Blood pressure | `number` | mmHg | yes | `measurement` |
| `pulse` | Puls / Pulse | `number` | /min | yes | `measurement` |
| `weight` | Gewicht / Weight | `number` | kg | yes | `measurement` |
| `sleep` | Schlaf / Sleep | `number` | h | yes | `wellbeing` |
| `mood` | Stimmung / Mood | `text` | – | no | `wellbeing` |
| `what` | Art / Kind of examination | `text` | – | no | `examination` |
| `part` | Körperteil / Body part | `text` | – | no | `examination` |

`blood_pressure` is one value, both numbers as the document says them
(`128/82`, `128 zu 82`).

How the backend recognizes a kind and reads its fields, and which field
names a series, is internal and not in the answer.

**Errors**

| HTTP | Code | Note |
|---|---|---|
| 400 | `INVALID_PARAMETER` | Unknown `module`; `details.parameter`, `details.value` (as in [3.2](#32-list-entries-for-the-timeline)) |

---

## 4. Open points

These points are deliberately left out of the prototype.

### Correcting the full text (later extension)

If the vision LLM reads the text wrongly, search works on the wrong text.
Later, `PATCH /api/v1/entries/{id}` should therefore also accept `fullText`:

```json
{
  "fullText": "Labor Muster GmbH\nMusterstraße 1, 5020 Salzburg\n\nLaborbefund vom 14.10.2026\nPatient: Max Mustermann, geb. 01.01.1990\n\nHämoglobin 14,2 g/dl (Ref. 13,5-17,5)\nLeukozyten 6,8 G/l (Ref. 4,0-10,0)\nCRP <0,5 mg/dl (Ref. <0,5)\nBefundart: Blutbild klein"
}
```

Planned behaviour:

1. The originally recognized full text is kept in `corrections`
   (`"field": "fullText"`), following the same rules as the other fields.
2. The backend splits the new text into chunks and recomputes the
   embeddings.
3. Only once all new embeddings exist does it replace the entry's old
   chunks. Search then no longer answers from the old text, and there is no
   state in which part is missing.
4. If the embedding model is unreachable, the backend responds with
   `503 MODEL_UNAVAILABLE` and the old state stays completely intact.
5. The call becomes slower than other corrections. The app shows a loading
   indicator.

### Further points

- **Login and multiple users:** done on 2026-11-18: login and tokens
  ([login and tokens](#login-and-tokens), 3.10–3.14), per-user data
  ([per-user data](#per-user-data)), daily limits
  ([daily limits](#daily-limits)) and the consent ([3.15](#315-record-the-consent)).
  Still open: limits per month, and a way for users to see how much of
  their daily limit is left.
- **Asynchronous upload:** done on 2026-12-03, see
  [in the background](#in-the-background). What is still open:
  [open questions on background uploads](#open-questions-on-background-uploads-2026-12-02).
- **Pagination** of the timeline once there are many entries.
- **Adding and deleting facts**, in case the vision LLM misses a value.
  Adding a value, and removing one that a person added: done on 2027-01-01
  ([3.5](#kinds-own-dates-and-added-values)).
  Still open: removing a recognized value.
- **Filter by `type`** in the timeline: done on 2027-01-01
  ([3.2](#32-list-entries-for-the-timeline)).
- **Further modules** (nutrition, recipes, sport): upload, list and question
  already accept `module` (see [modules](#modules)). A `type` only ever
  applies within its module. So `prescription` in `health` stays a medical
  prescription, and a later module for cooking recipes can have its own
  types. Still open: the IDs and types of further modules, and whether
  `module` becomes correctable.
- **Duplicates only for identical bytes:** a new photo of the same document
  has a different hash and is not detected as a duplicate. For a text
  import, one extra space or another day is enough for a new hash.
- **Recalibrate the threshold:** re-measured on 2026-11-08 with the
  synthetic demo data (45 questions, 12 entries): relevant 0.830–0.902 (for
  two entries 0.850–0.866), near 0.823–0.861, unrelated 0.758–0.808.
  Separating thresholds lie in (0.808; 0.830]; 0.82 has a margin of 0.012
  up and down. Closest relevant question: „Wie oft pro Woche soll ich zur
  Physiotherapie?“ (0.830, the physio note scores higher). Closest unrelated
  question: „Hast du ein Rezept für Apfelkuchen?“ (0.808). Decision (Dogan,
  2026-11-08): 0.82 stays. Keep watching with more documents. Measure again
  after the switch to English prompts (2026-11): the read prompt determines
  the full text of uploaded files and therefore their chunks and vectors.
  Baseline before the switch (15 entries, same ranges, near up to 0.865):
  [docs/calibration/2026-11-11-baseline.md](calibration/2026-11-11-baseline.md).
  Measured again on 2026-11-11 after refilling with `demo/upload.sh`
  ([result](calibration/2026-11-11-after-english.md)): seed entries
  identical, 4 of 45 questions differ by at most 0.002, 0.82 stays. Since
  then „Wie hoch war mein Vitamin-D-Wert?“ counts as relevant (30 relevant,
  7 near).
- **Filter letterheads and addresses before embedding:** unrelated questions
  mentioning „Salzburg“ (weather, train ride) scored 0.79–0.80, close to the
  threshold, because the address is in the letterhead. If letterheads and
  addresses are not embedded, such scores drop. `fullText` and the excerpts
  in `sources` stay unchanged; only what goes into the embedding changes.
  Recalibrate afterwards.
- **Concurrent corrections** (solved 2026-12-17, without an API change):
  every entry has an internal revision counter (field `revision`, never in
  the API; missing in older entries, which counts as 0). Every write of the
  values or the verification raises it. A correction (`PATCH
  /entries/{id}`) and a check by `cmd/ocrcheck -write` store only if the
  entry still has the revision they read. If another write came in
  between, the correction reads the entry again and applies the same
  request to it, up to three times, with the same `correctedAt`: both
  changes are kept, and a field changed by both requests ends with the
  value of the later one. The response is the entry as stored, including
  the other change, also a review stored in between, which does not raise
  the revision (since 2026-12-22). Entry deleted in between:
  `404 ENTRY_NOT_FOUND`; the values already apply: `200` without a write;
  changed before every attempt: `500 INTERNAL_ERROR`, and nothing of the
  request is stored.
  `ocrcheck -write` stores the words and the verification of a check
  together, in one transaction, and only if the entry still has the
  revision it read right before the check; otherwise it stores neither and
  skips (and counts) the entry. Since 2027-01-01 the entry also has to be
  `ready`: one that is [being read again](#reading-a-ready-entry-again) is
  skipped and keeps its check, in case the new reading fails. Words stored
  just before a delete are removed by its last step (3.7).
- **Length limits for corrections:** `issuer`, `value` and `unit` have no
  maximum length of their own, only the limit for the whole body (64 KiB).
  Define later, e.g. matching what the app can display.

### References `[n]` → place in the original (proposal, 2026-11-11)

Answers should later link directly to the place in the original. Today a
reference `[n]` points to `sources[n]`, i.e. to a chunk of `fullText`. Since
upload stores the words of the original with their positions (text layer
or OCR, collection `ocr`), two
levels are possible, both without a new OCR run and without a model call:

1. **Chunk level:** at upload, align each chunk's text with the OCR words
   (same normalization as for the verification, longest runs of matching
   words) and store the rectangles with the chunk. `sources[].locations`
   then names the area the excerpt comes from (page and one rectangle per
   line). Existing entries can be filled in afterwards from the stored OCR
   words.
2. **Value level:** for each `[n]`, take the sentence of the answer that
   contains `[n]`. Facts of the source entry whose value (and unit) appear
   both in that sentence and in the excerpt contribute their
   `verification` locations as `sources[].highlights`. The app opens the
   file at `page` and draws exactly this rectangle.

Level 1 always gives something to show; level 2 is more precise but only
works for answers that quote a fact. For a text import both levels work the
same way with `start`/`end` in `fullText`.

### Further points on verification

- **Text layers made by OCR:** recognized since 2026-12-30
  ([verification](#verification)). A page counts as digital as before if
  pictures cover less than half of it, or if the scanner draws its text
  visibly.
- **Pages with little text:** a scanned page with a small digital stamp
  (at least 20 characters) counts as a text layer, and its scanned content
  is not read. Raise the limit or OCR such pages additionally if this
  happens.
- **Rotated PDF pages** (`/Rotate`): positions are not tested with them
  yet.
- **Tesseract or PaddleOCR:** measured on 2026-11-11 on `demo/`
  ([docs/ocr/](ocr/README.md), `cmd/ocrcheck`): PDFs 100 % via the text
  layer, photos 75 % (58 % of the facts with unit, 78 % by value only).
  Most failures were units and decimal commas on low-resolution photos.
  Since then small images are scaled up before Tesseract (long side 2500
  pixels, at most twice the size): photos 93 %, every value read, 86 % of
  the facts with unit (the rest were misread units, which stayed
  unconfirmed until 2026-12-30). Two real iPhone photos of lab report 01
  (`demo/phone/`, both taken of a screen, not of paper): the JPEG reached
  100 %, the HEIC (at an angle, with moiré) 57 %, with every value but two
  units read wrongly; Apple's own decoder gives the same text, so it is the
  photo. Decision: Tesseract is enough for now; PaddleOCR only if further real
  photos (of paper) do clearly worse. The first photo of paper
  (2026-11-12): every value read, but `mg/dl` read as `mgj/dl`, the same
  confusion as on the synthetic photos.
- **Values with a misread unit:** decided and built on 2026-12-30: a common
  misreading of the unit counts as the unit ([verification](#verification),
  rule 4). A unit misread in another way stays `unconfirmed`. Not built: a
  status "value confirmed, unit uncertain".
- **Old entries:** entries stored before 2026-11-11 are `not_run`.
  `go run ./cmd/ocrcheck -write` fills in their verification (without
  `-write` it only shows what it would store). After a change to OCR or
  the rules, `-recheck -write` checks every entry again.
  `internal/ocr` is an interface like `internal/llm`; another engine is a
  new subpackage.
- **Badge in the timeline:** the short form could carry `matchPercent`.
  Only if the app needs it.
- **Remove location and other metadata from uploaded photos:** a phone
  photo carries EXIF data with the GPS position (latitude, longitude,
  altitude, direction), the camera model and the time it was taken. Gemini
  gets the file as it is, and `GET /entries/{id}/file` returns it as it
  is, so real users would store where they took the photo. Proposal: the
  backend removes these segments before it stores the file (JPEG: APP1
  EXIF/XMP, without decoding the image; HEIC: the Exif item; PNG and WebP:
  `eXIf`/`EXIF` chunks), keeps only the orientation (or applies it), and
  computes `sha256` from the cleaned file. To be decided: whether the app
  should already remove it before the upload (image_picker on iOS keeps
  EXIF by default).
- **Orientation in PNG and WebP:** only JPEG (EXIF) and HEIC (rotation in
  the file) are turned upright. PNG and WebP can carry EXIF too, but
  phones do not write it; these images are read as they are stored.

### Further points on transcription

- **Mark spoken entries:** an entry made from a transcription looks like
  any text import (`file.mimeType` `text/plain`). If the timeline should
  show a microphone, the text import could accept an optional field
  (e.g. `origin=speech`).
- **Words with timestamps:** Whisper knows when each word was spoken. If
  answers should later jump to a place in a recording, the recording
  would have to be stored after all; not planned.
- **Longer recordings:** over 5 minutes would need an asynchronous call
  (start, then poll), because a synchronous request would take too long.
- **Speed on Windows:** without a graphics card large-v3-turbo is much
  slower; the quantized model `ggml-large-v3-turbo-q5_0.bin` is an option
  (backend/README.md), not measured yet.

### Language and translation

Collected on 2026-12-04 with the multilingual app
([language of a request](#language-of-a-request)).

1. **Backend evaluates `Accept-Language`:** done on 2026-12-09: language
   of the answer and fixed sentence in 3.6, type names in the answer
   prompt, language hint for the transcription (Gemini and Whisper, 3.9).
2. **`message` in English later:** once no APK without i18n is in use any
   more, `message` can become an English text for developers (logs,
   support). Until then it stays German, because older APKs show it
   directly.
3. **Language of the documents:** independent of the app language. A user
   with an English app can upload German documents and the other way
   round. OCR for the verification reads with `TESSERACT_LANG` (default
   `deu`); for English documents `deu+eng` would be needed. Measure with
   `cmd/ocrcheck` whether `deu+eng` reads German documents as well as
   `deu` before changing the default.
4. **`details.reason` in the backend:** done on 2026-12-04, see
   [reasons for field errors](#reasons-for-field-errors).
5. **`details.reason` for `INVALID_PARAMETER`:** query parameters
   (`details.parameter`) could later use the same list: `invalid_format`
   (date), `unknown_value` (`module`, `sort`, `order`, `status`),
   `before_start` (`to` before `from`), `out_of_range` with `details.max`
   `31` or `366` (range too long). Not built.

### Open questions on routines (2026-11-23)

Collected with the proposal
([3.16](#316-routines-overview-and-data-model)–3.29). Stage 1 is
implemented since 2026-11-23; the questions below stay open unless marked
as decided.

1. **Categories (phase B):** Should a routine get a category (e.g.
   „Medikamente“, „Bewegung“), so that it can be filtered like the timeline
   and grouped in statistics? Should logs also appear on the timeline?
2. **Daily limit for routines:** **decided 2026-11-23:** none, because no
   routine endpoint calls a model; the count limits of 3.16 protect the
   database.
3. **Window of 7 days for suggestions:** a suggestion whose `takenAt` is
   more than 7 days before the upload is dropped. Agree the value with
   Prof. Pree.
4. **Time zone:** solved by `timeZone` per user (3.12, 3.13, implemented).
   Still open: the daily limits count in Europe/Vienna, and so does the
   import day of a text import (3.1). Should they follow `timeZone` too?
5. **Statistics and time series (phase C):** routine amounts and logs as a
   time series, together with facts such as blood pressure, and questions
   about routines („Wie oft habe ich letzte Woche Vitamin D genommen?“).
   Questions (3.6) only search text chunks; logs need a path of their own,
   and the rule "relations, never causes" applies.
6. **Measured value on a log:** „Blutdruck messen“ could store the value
   (128/82) on the log, not only „erledigt“. How does that connect to
   facts and time series?
7. **Logs without an occurrence:** they count for `amountDone`, not for
   `done` and `due`. Should they also count for `done`, e.g. for flexible
   goals (8)?
8. **Flexible weekly goals:** „2× pro Woche, egal an welchem Tag“, without
   fixed weekdays.
9. **Plan versions:** a change of the schedule also applies to past days.
   Keep old occurrences with a field such as `effectiveFrom`?
10. **Archive instead of delete:** deleting removes the history; an archive
    would keep it for statistics.
11. **Pauses that start in the future** („Urlaub ab Samstag“).
12. **Motivation:** a second reminder if an occurrence stays open; streaks.
13. **Consent (stage 2):** with suggestions, the names, amounts and units
    of the active routines go to Google Gemini with every upload. Update
    the consent text (new `consentVersion`) before stage 2 is switched on.
14. **Changing a log:** today delete and add again; a `PATCH` would keep
    `createdAt`.
15. **Suggestions never reviewed** stay on the entry. Show an overview
    („3 offene Vorschläge“) or let them expire?
16. **Quote in the original:** mark the quote of a suggestion in the
    original, like a verification location.
17. **Prompt change (stage 2):** the read prompt determines `fullText`
    and with it the chunks. After adding the suggestions, run
    `cmd/calibrate` and the live tests again; `fullText` must not change.
18. **Approximate reminders:** decided on 2026-12-24. A normal reminder
    stays approximate, because exact alarms are restricted since Android 14.
    Where a delay of some minutes matters, e.g. for medication, the user
    gives the routine an alarm: it rings at the exact time, and only then
    the app asks for `SCHEDULE_EXACT_ALARM` (3.16, reminders, point 5).

### Open questions on background uploads (2026-12-02)

Collected with the proposal of 2026-12-02
([processing status and review](#processing-status-and-review),
3.1, 3.2, 3.30, 3.31). Built since 2026-12-03; the questions below stay open
unless marked as decided.

1. **Who builds what:** **decided 2026-12-02:** Dylan builds backend and
   app, Dogan reviews.
2. **Try again by itself:** **decided 2026-12-03:** yes. After
   `MODEL_UNAVAILABLE` the worker tries again after 2, 10 and 30 minutes
   before the entry turns red (`service.ModelWaitDelays`,
   [3.1](#in-the-background), step 4).
3. **More than one worker:** Gemini (paid tier) would allow it; OCR needs
   the CPU (4 vCPU on the server). Measure first.
4. **Order between users:** 100 files of one user delay the single upload
   of another by up to an hour. Take turns per user instead of one queue?
5. **Limits for questions and transcriptions:** the defaults stay 60 and
   30; a server can switch them off with `0`.
6. **Storage:** 100 photos of 3 MB are 300 MB, more than half of Atlas M0
   (0.5 GB). Since 2026-12-03 the backend can keep the originals encrypted
   on the disk of the server instead (`FILES_DIR`,
   [SERVER.md](SERVER.md#original-files-on-disk-planned-not-yet-switched-on)).
7. **Review rules:** **decided 2026-12-03:** a file with `total` 0 needs a
   review, a text import with `total` 0 does not. A correction does not
   count as a review. A digital PDF (`pdf_text`) needs none if every value
   was found in the row of its name (`nameRowRule`, rule 3 under
   [processing status and review](#processing-status-and-review)).
8. **Notification when done:** not built; the app shows the result the next
   time it is opened.
9. **Handwriting:** cannot be detected. A photo needs a review unless a
   second model read every value the same (rule 3).

### Answers on kinds and fields (proposed on 2026-12-30, agreed with the merge)

The proposal of 2026-12-26
([section 2](#kinds-rows-and-own-dates-proposal-2026-12-26), 3.2, 3.5, 3.32,
[3.33](#333-kinds-and-their-fields)) had ten open
questions. These are the answers; with the merge of pull request #103 they
are agreed.

1. **`row` or groups:** `row` is a number on the fact. Every place that reads
   `facts` keeps working.
2. **Several values of one day in a chart:** in the order of the document. No
   time of day in the first version.
3. **Filter by one kind or by several** (3.2): several, it costs the same.
4. **Amounts of infusions from routines** in the same chart: later, not part
   of this contract.
5. **The `name` of a value that nobody printed:** always the German name of
   the field, so the same request stores the same entry in every language.
   The app shows the name from 3.33.
6. **„128 zu 82“:** `value` stays as the document says it, so the check finds
   it. Only the values over time read „zu“ like a slash and take mmHg if the
   text names no unit ([3.32](#fields-and-own-dates)).
7. **Checking a field whose name is not printed:** value and unit have to
   stand in the document and, if the entry has several rows, beside their own
   row ([verification](#values-with-a-field)). Lab reports
   stay as strict as today.
8. **`context` outside lab reports:** one list per module, next to `kinds`
   ([3.33](#333-kinds-and-their-fields)).
9. **The same addition twice** is stored once
   ([3.5](#kinds-own-dates-and-added-values)).
10. **What adding could not do:** a value the document names itself, e.g. a
    lab value the model missed, is added with its `name`. An added value can
    be removed again, a recognized one cannot (3.5).

Still open:

- Amounts from routines in the same chart (4).
- Reading an entry again as another kind that the user names. The
  proposal ([3.30](#reading-a-ready-entry-again)) lets
  the model choose the kind again.

---

## 5. Changes

### 2027-01-02: One name in the blood and in the urine part

[Verification](#verification), rule 4. No field, code or path is new or different.
**Newly confirmed:** `Leukozyten 6,3 G/l` with the `context` `blood` and
`Leukozyten negativ` with `urine`, if the titles in the document say so. Before, both
stayed `unconfirmed`, also in a clean PDF. **No longer confirmed:** the value of one part
with the `context` of the other, which could happen on a photo if a reading lost the
value of one row. Correcting the `context` of such a value therefore can change its
status. Stored verifications change only when an entry is corrected or checked again.

### 2027-01-02: A misread "/ml" is no "/l"

[Verification](#verification), rule 4. No field, code or path is new or different.
**No longer confirmed:** a value per liter on a scan if its unit can be a misread unit
per milliliter: `U/rnl`, `U/nl` or `Urnl` for `U/l`, `mg/rnl` for `mg/l`. Between them
lies a factor of 1000. `un`, `UA` and `U/I` still count as `U/l`. Stored
verifications change only when an entry is corrected or checked again.

### 2027-01-02: Values with a field are checked without their name

The next part of the [proposal of 2026-12-26](#kinds-rows-and-own-dates-proposal-2026-12-26).
No field, code or path is new or different.

1. **[Values with a field](#values-with-a-field)** in a file of a kind other than
   `lab_report` count as found if value and unit stand in the document, and beside
   the other details of their own row.
2. **New: the own `date`.** A value whose own date the document does not show with
   it stays `unconfirmed`. In a table with a column per day it is the day above the
   cell; dates side by side in the head of a report are no such titles. The date
   of the document as own date changes nothing, unless the line of
   the value or its column shows another day. This holds for every value with a
   `date`, also in a lab report, unless a person corrected the date or added the
   value. In
   [`entry_infusion_card.json`](examples/entry_infusion_card.json) the three
   values with the misread day are therefore `unconfirmed` now.

Lab reports without own dates, values without a `field` and text imports give the
same results as before. Nothing has to be migrated.

### 2027-01-02: Values with a field over time: repeated cards, the head of a card, one value (Dogan)

[Values over time](#fields-and-own-dates), only for values with a `field`. No
field, code or path is new or different. Nothing is stored, so it holds for
entries from before too.

1. **A card photographed again** gives its values once: the same amount on the
   same day counts as often as in the entry that has it most often.
2. **A `preparation` only in the head of a card** counts for all its rows, if no
   row has one of its own.
3. **One value is enough:** `points` can have a single point. An app from before
   shows it as a list without a chart.

Lab values and all other values without a `field` stay as they were. As long as
the new kinds are switched off, no answer changes.

### 2027-01-01: Usual units, numbers that lost a digit

[Verification](#verification), rule 4. No field, code or path is new or
different. Stored verifications change only when an entry is corrected or
checked again.

1. **Confirmed now:** a value whose unit the OCR damaged, if only one of the
   usual units of its name has such signs, and a unit of several
   words (`ug/g Kreatinin` for `µg/g Kreatinin`).
2. **No longer confirmed:** `g/l` for a printed `G/l` and the other way round,
   where only one of them is usual for the name; on a scan a whole number whose
   reference has decimals in every bound, one that another reading shows with a
   digit more, and a number in two rows that were read as one.

Nothing has to be migrated.

### 2027-01-01: Read a ready entry again (Dogan)

The next part of the [proposal of 2026-12-26](#kinds-rows-and-own-dates-proposal-2026-12-26):
[reading a ready entry again](#reading-a-ready-entry-again) in 3.30.

1. **`POST /entries/{id}/retry`** also takes an entry that is `ready`, so an
   entry from before gets its kind and fields. It has a body now:
   `discardCorrections`. Only an entry that is `processing` is
   `409 ENTRY_NOT_FAILED`.
2. **New error code** `409 ENTRY_HAS_CORRECTIONS` with `details.count`.
3. **`error`** can stand in an entry that is `ready`: its new reading failed,
   and everything is as it was before.

### 2027-01-01: Correct context and date, add and remove a value (Dogan)

The next part of the [proposal of 2026-12-26](#kinds-rows-and-own-dates-proposal-2026-12-26):
[kinds, own dates and added values](#kinds-own-dates-and-added-values) in 3.5.
`PATCH` takes `context` and `date` of a fact, adds a value to a field or by its
name, and removes a value that a person added. No new code and no new `reason`;
`out_of_range` comes with `details.min` here too. Additive, nothing is migrated.

Until a value with a `field` is checked without its printed name
([verification](#values-with-a-field), since 2027-01-02), such a value stays
`corrected_unconfirmed` if the document does not print the name.

### 2027-01-01: Values over time with fields and own dates (Dogan)

The next part of the [proposal of 2026-12-26](#kinds-rows-and-own-dates-proposal-2026-12-26):
[fields and own dates](#fields-and-own-dates) in 3.32. An infusion card or a
blood pressure diary gives one point per row. The answer has no new field.

Different for entries of today: `mg`, `g` and `µg` without a volume are one
series (so far one each), and `converted` says which points were converted.
Everything else needs a `field` or a `date`, which no entry has until the
models are asked for them.

### 2027-01-01: Kinds in the API, the place of a value, filter by kind (Dogan)

The first part of the [proposal of 2026-12-26](#kinds-rows-and-own-dates-proposal-2026-12-26).
Additive: an entry from before looks as it did, except for `context`, and
nothing is migrated.

1. **New endpoint** `GET /kinds` ([3.33](#333-kinds-and-their-fields)).
2. **Facts** ([section 2](#2-data-model-entry)): `field`, `row`, `date` and
   `context`, each missing if there is nothing to say. What a model answers is
   checked: a field the kind does not have, a row below 1 and a date that is no
   valid day are left out, and the value stays. Until the models are asked for
   them, only `context` occurs.
3. **List** ([3.2](#32-list-entries-for-the-timeline)): filter by `type`, one
   kind or several.

### 2026-12-31: Italics, references before the result, narrow rows

[Verification](#verification), rules 4 and 5. No field, code or path is new or
different. Stored verifications change only when an entry is corrected or
checked again.

1. **Confirmed now:** values in italics on a scan, values of a table that
   prints the reference before the result, and the values of two rows that one
   word read too high had joined. Besides: a value with the lab's star right
   before it (`*6,2`), `Cholesterin` on a page that also has
   `HDL - Cholesterin`, and a value whose other readings show the dots of a
   leader (`31..4`), a unit misread as `p9`, or a lone letter in a second row.
2. **No longer confirmed:** the bound of a reference that stands before the
   result (`4` in `Eosinophile <4 % 2,5`), the value behind the dash for the
   shorter name (`61` for `Cholesterin` whose own result was lost), and a unit
   if two readings show another one right at the number (`5 mg/dl` beside
   `5mg/l`).

Nothing has to be migrated.

### 2026-12-30: Several readings of a scan

[Verification](#verification), rules 4 and 5. No field, code or path is new or
different. Stored verifications change only when an entry is corrected or
checked again.

1. **Read several times:** the OCR reads a photo or a scanned page three
   times, twice from a cleaned page. A field is `confirmed` if one reading
   shows it and the others do not contradict it. Much more is found: a page
   with dotted lines between name and value was lost nearly as a whole.
2. **Scans with a text layer:** a scanned page whose PDF carries the
   scanner's own OCR now has the source `ocr`, before `pdf_text`. Its values
   are read by the second model too, and it needs a review like every scan.
3. **Confirmed now, besides:** units and names the OCR misread with signs that
   look the same (`kmA` for `km/l`, `Zone Bl` for `Zone B1`), and a value of a
   word and a number (`positiv 1:40`).
4. **No longer confirmed:** a value that only a misread unit confirmed (`/nl`
   for `G/l`, `Mg/dl` for `mg/dl`, the lab's mark `L` for the unit `l`), and a
   value without its mark if at least half of the readings show one.
5. **No longer wait:** a synchronous upload does not wait for the further
   readings once the models are done; it uses those that are ready.

Nothing has to be migrated.

### 2026-12-30: Units on scans and photos, more time for a long scan

[Verification](#verification), rule 4 (facts in a file) and `ocr_failed`. No
field, code or path is new or different. Stored verifications change only
when an entry is corrected or checked again.

1. **Confirmed now:** a value whose unit the OCR misread in a common way
   (`Ferritin 58 Hg/l` for `58 µg/l`). Before, it was `unconfirmed` although
   name and value were right.
2. **More spellings of the same unit:** `10^3/µl`, `Tsd/µl` and `K/µl` are
   `G/l`, `10^6/µl` and `Mio/µl` are `T/l`.
3. **No longer confirmed:** a value in `g/l` (grams) by `/nl` or `10^9/l` in
   its row, which are spellings of `G/l`. Known limit as before: `g/l` and
   `G/l` themselves differ only in case, and case does not count.
4. **More time in the background** (3.1): reading the original may take
   2 minutes, before 30 seconds. A scan with many pages could take longer
   and was stored as `unchecked` (`ocr_failed`). A synchronous upload keeps
   30 seconds.

Nothing has to be migrated.

### 2026-12-26: Kinds of entries and their fields (proposal, Dylan, to be agreed with Dogan)

**Proposal, extended on 2026-12-30 with an answer to each open question.
Nothing of it is built**, and what holds today does not change until a part
is built. With the merge of pull request #103 it is agreed. Additive: old
entries and an app from before keep working, nothing is migrated.

1. **Ten kinds instead of four types**
   ([section 2](#kinds-rows-and-own-dates-proposal-2026-12-26)): `type` gets
   `doctor_visit`, `infusion`, `vaccination`, `measurement`, `wellbeing` and
   `examination`. Each kind has its fields. The server offers a kind only
   when it is switched on.
2. **Four optional keys of a fact:** `field`, `row`, `date` and `context`.
   Reason: an infusion card, a vaccination page or a blood pressure diary
   holds many days. Today such an entry has one date at most, and none of
   its values gets into a chart
   ([measurement](ocr/2026-12-26-kinds.md)).
3. **New endpoint** `GET /kinds`
   ([3.33](#333-kinds-and-their-fields)): the kinds with
   an icon key and their fields, for the app. `contexts` belongs to the
   module.
4. **Correct** ([3.5](#kinds-own-dates-and-added-values)):
   `context` and `date` of a fact, adding a value to a field or by its name,
   and removing a value that a person added.
5. **List** (3.2): filter by `type`.
6. **Values over time**
   ([3.32](#fields-and-own-dates)): the own date of a
   value counts, and the field says whether it is drawn. `mg`, `g` and `µg`
   are one series. A value without a unit gets the one its field usually has.
7. **Verification**
   ([values with a field](#values-with-a-field)): a value
   with a `field` needs no printed name, but it has to stand beside its own
   row and, since 2027-01-02, with its own date.
8. **Read again**
   ([3.30](#reading-a-ready-entry-again)): retry also
   takes a `ready` entry, so that an entry from before gets its kind and
   fields. Nothing is lost if the new reading fails.

One new error code, `ENTRY_HAS_CORRECTIONS` (3.30). No new `reason`;
`wrong_type`, `unknown_value` and `not_allowed` get new cases. The answers to
the open questions are in
[section 4](#answers-on-kinds-and-fields-proposed-on-2026-12-30-agreed-with-the-merge).

### 2026-12-26: Values from blood and from urine

No field, code or path is new or different.

1. **The `name` of a fact can carry a label** ([`facts`](#fields)):
   `Kreatinin (Urin)`, `Kreatinin (anderes Material)`. The vision LLM now
   says for every value of the module `health` what it refers to: blood,
   urine, another material, or that the document does not say it. "Another
   material" counts only if the document names one (stool, saliva, a swab
   …). This holds for files and text imports. The backend stores the answer
   itself with the fact; it is not in the API.
2. **Values over time** (3.32): values from blood and from urine are in
   two series. Before, two with the same name and unit were in one, and if
   both were from one report, both were left out.
3. **Second reading model**
   ([processing status and review](#processing-status-and-review)):
   a space after `<`, `>`, `≤` or `≥` is no difference any more. Before, a
   photo asked for a review (`read_differently`) if one model read `< 0,5`
   and the other `<0,5`.

Nothing has to be migrated. An entry from before keeps its names and its
review reasons.

### 2026-12-25: Small repairs to reading, checking and uploading

No field, code or path is new or different. Stored verifications change
only when an entry is corrected or checked again.

1. **A login lasts 180 days** (3.10), before 30. A login from before the
   change keeps its date.
2. **A fact without a value stays** in the entry with the `value` `""`
   (3.1, step 5); before, it was dropped without a word. It is
   `unconfirmed`, so the entry needs a review (`not_found`). An older app
   shows the name with nothing but the unit.
3. **A date that is no valid day is left out** (3.1, step 5); before, the
   whole upload failed with `502 EXTRACTION_FAILED`.
4. **The same text on another day is a new entry** (3.1, step 2); on the
   same day it is `409 DUPLICATE` as before. `file.sha256` of a text import
   therefore also covers the day. Texts stored before do not count as
   duplicates of a new text.
5. **More time in the background** (3.1): 110 s for the first model, 120 s
   for the second, 5 minutes for one entry, 7 minutes for its lock. The
   limits of a synchronous upload stay.
6. **Values over time** (3.32): a value that the second model read
   differently is a point only after the review.
7. **Facts in a file** ([verification](#verification), rule 4):
   - Confirmed now: a value whose name also stands in a heading or a
     comment; `1,8 l` and `24 h`; values on a tilted photo or scan, whose
     rows were mixed up before.
   - No longer confirmed: one part of a number (`245` of `245 000`, `1` of
     `1 1/2`, `3` of `3 x 2`), and a value with the unit of another value
     (`12 mg/24h` in `Albumin 12 mg/l 18 mg/24h`).

Nothing has to be migrated.

### 2026-12-24: An alarm for a routine

1. **New field `alarm`** (Boolean) of a routine ([3.16](#the-routine)):
   optional when creating (3.18; missing or `null` is `false`), can be
   changed (3.20; missing stays unchanged, `null` is an error), and in
   every answer that has a routine. The backend only stores it.
2. **Errors:** `400 INVALID_REQUEST` with `details.field`: `alarm` and the
   `reason` `wrong_type` or `required`, checked after `endDate` and before
   the rule that `endDate` is not before `startDate`.
3. **What the app does with it:** the routine rings on Android
   ([3.16](#reminders-in-the-app), points 5 and 6), and open question 18
   (approximate reminders) is decided.

Nothing has to be migrated: a routine stored before reads as `false`. An
app that does not know the field ignores it, and a change it sends leaves
the alarm as it is. A backend from before this change refuses the field
with `unknown_field`, so the server is updated before an app that sends it.

### 2026-12-23: Values that are often negative, corrected values with a mark

Facts in a file ([verification](#verification), rule 4). No change for the
app: no field, code or path is new or different. Stored verifications
change only when an entry is corrected or checked again.

1. **Lone dash:** for base excess, T- and Z-scores, refraction and strain,
   `Basenüberschuss - 2 mmol/l` confirms neither `2` nor `-2`, nor does
   `minus 2` or `2 - mmol/l`. Before, the dash always counted as a
   separator, so `2` was confirmed although the document may say `-2`. A row
   with one of these words can lose a confirmation for another value too
   (`Zylinder - 0` of a urine sediment, `BE negativ Laktat - 1,8` for
   `Laktat`), always to the safe side: the value is `unconfirmed` and the
   user looks at it. A row without one of them keeps its result
   (`LDL-Cholesterin - 104`).
2. **Second reading model:** on a photo or scan its agreement no longer
   confirms such a number (`source: model`): both models look at the same
   unclear dash.
3. **Dash characters:** `―` (U+2015) and `─` (U+2500) count as a dash like
   `–`, for every name: `―2` is `-2`, and `70 ― 100` is a range.
4. **Corrected value next to the lab's mark:** the mark no longer keeps a
   fact unconfirmed whose `value` or `unit` the user corrected. Before, a
   value corrected to what the document says stayed
   `corrected_unconfirmed` if the model had missed the printed `H`, or had
   read one that is not printed, and nothing the user could change helped.

### 2026-12-22: Why an entry needs a review

1. **New field `reviewReasons`** in the full entry
   ([section 2](#processing-status-and-review),
   "Why an entry needs a review"): a list of `{ "reason", "field" }`, `[]`
   if `needsReview` is `false`. Before, a photo whose values were all found,
   but of which the second reading model read one differently, asked for a
   review without saying where. An app that does not know the field ignores
   it.
2. **Answers after two requests at the same time** (3.5, 3.31): `PATCH`
   could answer `reviewedAt: null` although a review had been stored during
   the correction, and `PUT …/review` with the values from before a
   correction stored during the review. Both now answer with the entry as it
   is stored.

Unchanged: the rules for `needsReview` and its value for every entry, the
short form, the status codes. Nothing has to be migrated.

### 2026-12-22: Unknown paths, wrong methods and password changes

1. **New codes `404 NOT_FOUND` and `405 METHOD_NOT_ALLOWED`:** an unknown
   path and a wrong method answered plain text, now they use the
   [error format](#error-format). Status codes, the header `Allow` and the
   order (first `401` and `403`) are unchanged. The app shows them like
   every code it does not know.
2. **A new password ends all other tokens** (3.14): also that of a login
   that was running during the change, and also if deleting the old
   sessions fails. That failure answered `500` although the password was
   changed; now the answer is `204`.
3. **Two password changes at the same time** (3.14): only one succeeds.
   The other gets `400 WRONG_PASSWORD`, which does not count as a failed
   attempt, and stores nothing; before, it overwrote the first. If one
   device sent both, it stays logged in. A change also no longer
   overwrites a password an administrator has reset in the meantime.

Nobody has to log in again when the server is updated.

### 2026-12-22: English dates in a text import

[Verification](#verification), rule 2. No change for the app: no field,
code or path is new or different.

In a text import (also a voice note), English dates now confirm
`documentDate` like the German ones: written out (`October 14, 2026`,
`14th of October 2026`), “today”, “yesterday”, “the day before yesterday”
and the weekday for one to seven days before the import. Before, only a day
in front of a month spelled the same in German was found (`14 April 2026`);
the other English forms stayed `unconfirmed`. Files are checked as before.
Entries stored before keep their result until they are checked again, for
example after a correction.

### 2026-12-22: Routine pauses and logs

- The app shows a pause even before a routine starts, allows recording
  on paused days and looks up older reminders across time zones.
- Empty `weekdays` and `times` lists both omit `details.value` (3.18).
- A new log requires a local `takenAt` date on or after 2000-01-01
  (3.16, 3.26). If a concurrent deletion has removed the routine when
  the backend checks after insertion, it removes the log and returns
  `404 ROUTINE_NOT_FOUND` (3.23, 3.26).

### 2026-12-22: References without a source in answers

[3.6](#36-ask-a-question), step 8. No change for the app: no field, code or
path is new or different.

1. **Removed from `answer`:** a number that no source has. A list keeps its
   valid numbers; a reference without any goes with the spaces before it if
   it is followed by the end or a line break, by closing punctuation and
   then the end, a line break or a space and a visible character that is no
   digit, by a space and a letter, or by the next `[`.
2. **Can stay:** everywhere else, because a value could read differently
   without it (`12 [4]34`), and in the whole answer if removing would form
   a reference the model did not write. The app shows such a reference as
   plain text, as before.
3. **Spaces in a list:** `[1, 2]` counts with every space the app accepts
   there, also a non-breaking one. Before, a list with such a space counted
   for the app but not for the backend: its sources were missing, or the
   answer became "nothing found".

What counts as "nothing found" is otherwise unchanged.

### 2026-12-17: Upload robustness

1. **New code `503 UPLOAD_TIMEOUT`** for `POST /entries` (3.1) and
   `POST /transcriptions` (3.9): their form may take up to 5 minutes to
   arrive; before, every request had to arrive within 60 seconds, and a
   slower form got `400 INVALID_REQUEST` („Das Formular ist nicht
   lesbar.“), which a client treats as final. Nothing is stored or counted;
   the client sends it again. The app's upload queue already retries it like
   every `503`. Every other route keeps the 60 seconds.
2. **Synchronous upload with a second reading model** (3.1): the second
   model's call, if it is still running, is canceled 80 seconds
   (cross-check) or 60 seconds (stand-in) after the form was received. A
   canceled cross-check is left out (the entry then needs a review); a
   canceled stand-in ends with `503 MODEL_UNAVAILABLE`, and the upload is
   given back. An answer that has arrived completely by then may still be
   decoded and kept. The upload then normally ends within about 85 seconds
   of receiving the form if the database answers quickly. `mode=background`
   is unchanged.
3. **One time per upload:** the import time of a text import and the
   "today" its model gets are the same, also around midnight.

### 2026-12-17: Stricter name-row rule

Facts in a file ([verification](#verification), rule 4): the row of the
name must hold the fact's name words in order, or only the first of them
(no digit in the missing words, no words of a name between them and the
result); a longer name word continues only with a non-letter. The first
result of each row is read from the row alone, whatever value the fact
proposes: the unit, letter marks and a colon are skipped; a lone dash is
skipped only before a number that is no bound and starts no range or
before a word that a number or another word follows, otherwise it is the
result; `+` and `++` are the result; a number (also signed, a bound or
written together with its unit) is the result as printed (compared after
normalizing), a bound only right after the name, the unit, a letter mark
or a colon; a range (`0,27 - 4,20`, `0,27-4,20`) is never a result and
ends the scan like a reference label; a number followed by `min`, `Std`
or `Stunden` belongs to the name unless that word is the unit, the
number carries a unit, a unit stands between the name and the number,
the word is `Min.` printed with a period or the row has a `Max.` label,
and then the number is the result; a word is the result unless a number
that starts no range follows it before any bound, range or reference
label; a reference label ends the scan, and a unit after it does not
count. The complete rows with a result count, otherwise those with the
most matched name words, but none with fewer words if a row with every
name word has no result; selected rows with different results (in kind
or after normalizing) confirm nothing. In the tested layouts a reference
value does not confirm a fact; other layouts can still let one through.
No field, code or path is new or different. Stored verifications change
only when an entry is corrected or checked again.

### 2026-12-16: Second reading model, follow-ups (Dylan)

Follow-ups to 2026-12-12 in the backend. No change for the app: no field,
code or path is new or different.

1. **Consent as a date:** the second model reads only if the user's
   `consentVersion` is a valid date `YYYY-MM-DD` on or after
   `SECOND_MODEL_CONSENT`; a version like `v3` no longer counts. The server
   does not start with a `SECOND_MODEL_CONSENT` that is no valid date or is
   earlier than `2026-12-12`.
2. **No cross-check without OCR:** with OCR switched off or Tesseract
   missing, a photo stays `unchecked`; the second model no longer reads it
   for nothing. Standing in for an overloaded Gemini is unchanged.
3. **Images over the size limit:** an image over 10 MB base64-encoded
   (about 7.5 MB as a file) is not sent to the second model, neither for
   the cross-check nor to stand in. PDFs are not affected.
4. **Cross-check kept:** a later check that finds no text, fails, or runs
   without OCR keeps the entry's cross-check, so a check after that can use
   it again.
5. **`ocrcheck`** measures the OCR alone: values only the second model read
   no longer count as found.
6. **Strict comparison:** value, unit and lab mark are compared strictly
   (see "Second reading model"): `.5` ≠ `5`, `1 2` ≠ `12`, `G/l` ≠ `g/l`.
7. **Correction without stored words:** the corrected field becomes
   `corrected_unconfirmed` instead of keeping its old result (see
   [verification](#verification)).

[3.32](#332-values-over-time): a value two
models read the same (`confirmed`, `source: model`) counts as checked,
decided so for the test weeks.

### 2026-12-12: Second reading model (Dogan, agreed with Dylan 2026-12-13)

- A second model (Claude) reads photos and scans too: values both models
  read the same count as confirmed (`fields[].source: model`), and a photo
  whose every value agrees needs no review (rule 3 under "When an entry
  needs a review"). If Gemini is overloaded, the second model reads
  instead of waiting. Without `ANTHROPIC_API_KEY` nothing changes.
- Only for users who agreed to consent version `2026-12-12` or later (it
  names Anthropic); the app shows the new text once.
- An app from before 2026-12-13 does not know `source: model` and shows such
  a value like one found in the original; nothing breaks. Since then the
  app shows it apart (Dylan, 2026-12-13): a neutral grey line „Von zwei
  KI-Modellen gleich gelesen“ under the value, and a summary that counts
  only the values found in the original, with the others in a line of their
  own and without `matchPercent`, which includes them.

### 2026-12-09: Values over time (Dogan; implemented 2026-12-10)

- New [3.32](#332-values-over-time):
  `GET /api/v1/series` groups the checked lab values of the user's
  documents into series for charts. Fixed list of synonyms, conversion only
  between prefixes of the same unit, each point with the reference range of
  its own document. No trend, no assessment.

### 2026-12-09: The language of the app in the backend

The backend evaluates `Accept-Language`
([language of a request](#language-of-a-request)), as described in the entry
of 2026-12-04: the answer to a question and the fixed sentence come in that
language, and the transcription gets it as a hint. Without the header
nothing changes.

### 2026-12-04: Multilingual app (Dylan; reasons for field errors implemented the same day, the header on 2026-12-09)

The contract for a multilingual app. Additive: an older app sends no
`Accept-Language` and sees exactly what it sees today; it ignores the new
keys in `details`.

1. **Language of a request** ([section 1](#language-of-a-request)): the app
   sends `Accept-Language`; it controls the answer language and the fixed
   sentence (3.6) and the transcription hint (3.9), never `message`,
   codes, document content or stored data. No header → `de`, unknown →
   `en`, only the base language counts. The backend evaluates it since
   2026-12-09.
2. **Error format** ([section 1](#error-format)): the app shows its own text
   per `code`; `message` is a German fallback and stays German while older
   APKs are in use.
3. **Questions** ([3.6](#36-ask-a-question)): `answer` in the language of
   the request; the app decides by `found`, never by the text, and may show
   its own sentence; with `found: false`, `answer` is the fixed sentence in
   the language of the request (German without the header).
4. **Transcription** ([3.9](#39-transcribe-a-recording)): language hint from
   `Accept-Language` (Gemini prompt, Whisper parameter `language`), never a
   translation; `language` in the response is the hint used.
5. **Open points** ([section 4](#language-and-translation)):
   `message` in English later, language of the documents
   (`TESSERACT_LANG`, `cmd/ocrcheck`), `details.reason` for
   `INVALID_PARAMETER`.
6. **Reasons for field errors**
   ([section 1](#reasons-for-field-errors)):
   `INVALID_REQUEST` with `details.field` gets `details.reason` from a
   closed list of 16 values, and `details.min`/`details.max` where there is
   a limit; the assignment is in the error tables of 3.1, 3.5, 3.6, 3.9,
   3.13–3.15, 3.18, 3.20, 3.21 and 3.26. `WEAK_PASSWORD` gets
   `details.field`: `newPassword` and `details.reason` (`too_short`,
   `too_long`, `no_change`). A duplicate fact `id` and a fact without
   change (3.5) also get `details.field`: `facts`. The app tolerates
   unknown values.

### 2026-12-03: The lab's mark, the row of the name, waiting for a model

1. **New optional fields of a fact** ([`facts`](#fields)): `flag`, the lab's
   own mark as printed, and `reference`, the reference range as printed.
   Never computed. An app that does not know them ignores them.
2. **Facts in a file** ([verification](#verification), rule 4): a value
   confirms a fact only as the first result after its name in the row of
   the name. Before, a value with a unit could stand anywhere in the
   document, as long as the unit followed within the next words. A digital
   PDF whose every value was found this way needs
   no review any more; one checked before keeps `needsReview: true` until it
   is checked again.
3. **A model that is unavailable** ([3.1](#in-the-background), step 4): an
   entry read in the background waits and is tried again after 2, 10 and 30
   minutes before it becomes `failed`.
4. **What the app shows** ([processing status and review](#processing-status-and-review)):
   the size of the status symbols is a setting, and „In Ordnung“ is a small
   muted check.

### 2026-12-02: Background uploads and review (Dylan; implemented 2026-12-03)

From the [meeting of 2026-11-30](meetings/2026-11-30.md) (plan item E).
Additive: an older app sends no `mode` and no `status`, and sees exactly
what it saw before.

1. **Upload in the background** ([3.1](#in-the-background)):
   form field `mode=background`; `202 Accepted` with the entry in status
   `processing`; one worker reads one entry after another; restart and
   failure rules.
2. **Entry** ([section 2](#processing-status-and-review)):
   new fields `status` (`processing`, `ready`, `failed`), `error`,
   `needsReview`, `reviewedAt`, in the full entry and the short form; the
   short form also gets `fileName`. `type` is `null` until the entry is
   read.
3. **Timeline** ([3.2](#32-list-entries-for-the-timeline)): new parameter
   `status` (`ready`, `all`); entries that are not `ready` only with
   `status=all`, first in the list.
4. **New endpoints:** read a failed entry again
   ([3.30](#330-read-a-failed-entry-again)),
   mark an entry as reviewed
   ([3.31](#331-mark-an-entry-as-reviewed)).
5. **Existing endpoints:** correcting answers `409 ENTRY_NOT_READY` while an
   entry is not `ready` (3.5); questions only find `ready` entries (3.6);
   deleting works in every status, and the worker then stores nothing (3.7); the original
   file can be fetched in every status (3.4).
6. **New error codes** `409 ENTRY_NOT_READY` and `409 ENTRY_NOT_FAILED`; new
   `details.status`, also for `409 DUPLICATE`.
7. **Daily limits:** `0` switches a limit off; the default of `uploads`
   is `0` (before 30).
8. **Backend:** BSON fields `status`, `error`, `reviewedAt` and, only
   internal, the start count, the time of queueing and the lock of the
   entry being read (5 minutes); an index for the worker; a missing
   `status` counts as `ready`, so no migration.
   **App:** several files at once, a queue on the phone that survives
   closing the app, one progress bar in „Hochladen“, the status symbols in
   the timeline, „Alle prüfen (n)“, „Erneut versuchen“.

### 2026-11-28: A request without a model does not count

A request that ends with `503 MODEL_UNAVAILABLE` is given back to the
[daily limit](#daily-limits). Before, an overload at the provider cost the
user a request. No field, code or path is new or different.

### 2026-11-27: Reminders in the app, points 2, 5 and 7 (Dylan, Dogan reviews)

The app (PR D) implements the reminders of 3.16. Three points follow what
the app and the platform do; no endpoint changes.

1. **Point 2:** the app also plans anew after every answer by a reminder
   button, in the background; known limit of the 7-day horizon.
2. **Point 5:** how late approximate reminders come: usually minutes, in
   the worst case about an hour, more in Doze; measured on the test phone.
3. **Point 7:** no neutral `publicVersion`, because
   flutter_local_notifications 23 has none. `visibility: private` hides
   the content on the lock screen only if the phone is set to hide
   sensitive content. The consent notice 2026-11-26 names it.

### 2026-11-23: Routines stage 1 implemented (Dylan, Dogan reviews)

The backend implements stage 1 of the proposal below: routines,
occurrences, logs, pauses, status, progress and the user's time zone
(3.12, 3.13, 3.16–3.27). The marks "(proposal)" of stage 1 are removed;
stage 2 (routine suggestions, 3.28, 3.29) stays a proposal. Additive for
existing endpoints, except `PATCH /me` with an empty body (point 2).

Clarifications of the proposal, to be confirmed by Dogan in the review:

1. **Time zone names** (3.13): `UTC`, `Etc/UTC` and `Area/Place[/Place]`
   with one of ten areas, every part starting with an upper-case letter,
   at most 64 characters, known to the zone database. `CET`, `EST5EDT`,
   `Japan`, `US/Eastern`, `GMT`, `posix/…` and other spellings are refused.
2. **`PATCH /me`** (3.13): `{}` now answers „Bitte einen Anzeigenamen oder
   eine Zeitzone schicken.“ without `details` (before: the display name
   message with `details.field: displayName`). Order of the errors:
   unknown field, `displayName`, `timeZone`. `timeZone` wrong or `null`:
   „Unbekannte Zeitzone.“ with `details.value`. The login response has no
   `timeZone`.
3. **Dates from 2000 to 2099** for `startDate`, `endDate` and a pause's
   `until`: „Das Datum muss zwischen 2000 und 2099 liegen.“
4. **`interval` is required.**
5. **An amount on a log of a routine without amount** is allowed and
   stored; it counts nowhere.
6. **Pause without a body** counts as `{}`; resume ignores a body.
   Overlapping pauses: pause and resume act on every pause that includes
   today.
7. **New messages** (3.18, 3.20, 3.21, 3.26): body not a JSON object (four
   texts), empty `PATCH`, field that cannot be changed, field of another
   frequency, missing schedule, missing times, unknown or repeated
   weekday, unit not a text (a unit also refuses control characters),
   `startDate` after the stored `endDate`, unknown status and source,
   invalid point in time, and the texts for `from`/`to` and invalid IDs.
   The order of the errors is fixed per endpoint.
8. **Order of the checks** for a routine in the path: `INVALID_ID`, then
   `404`, then body and parameters. A routine of another user is always
   `404`.
9. **Rounding:** `amountDone` and `amountTarget` have at most 6 decimal
   places. Name uniqueness: the name in lower case, `ß` ≠ `ss`. `takenAt`
   `null` counts as missing; points in time are stored to the millisecond.
10. **Deleting a routine** deletes its logs once more after the routine.
11. **Daily limits** stay on Europe/Vienna (open question 4); "no daily
    limit for routines" (open question 2) is decided.
12. **Index `user_entry`** on `routineLogs` comes with stage 2; stage 1
    never uses it.
13. **Consent:** the backend accepts any version, unchanged. Whether the
    app's notice has to name routines (stored in Atlas, never sent to
    Gemini in stage 1) is decided with the app.

Backend: collections `routines` and `routineLogs` with the indexes of the
glossary; `cmd/users delete` also deletes and counts routines and logs;
every new route is classified in the separation test; the cases of the
occurrences are in `backend/internal/core/testdata/routine_occurrences.json`.

### 2026-11-23: Date for text imports and voice notes; consent v2

Implemented (Dylan, App and backend with Dogan's approval; Dogan reviews).
Additive: one new field, no new error code. An older app ignores the new
field and keeps working.

1. **Today's date in the text prompt** ([3.1](#31-upload-and-extract-a-file-or-text),
   step 4): the instruction for a text import (also a voice note) names
   today with the weekday in Europe/Vienna; „heute“, „gestern“ or „letzten
   Montag“ become a date. The prompt for photos and PDFs is unchanged, so
   no new calibration is needed; a test keeps its SHA-256.
2. **Import day instead of null** (3.1, step 5): a text import without any
   date gets the day of `importedAt` in Europe/Vienna. Files keep `null`.
3. **New field `documentDateSource`** ([section 2](#fields)): `document` or
   `import`, in the full entry and the short form; entries stored before
   count as `document`.
4. **Verification** ([section 2](#verification)): a date from the import
   day is not checked (no item in `fields`, never "not found"). In a text
   import, „heute“, „gestern“, „vorgestern“ and the weekday (one to seven
   days before) also confirm the matching date.
5. **Correction** ([3.5](#35-correct-recognized-values)): a `documentDate`
   in the request removes the mark; the import day counts as not
   recognized (`recognized: null`).
6. **Consent** ([3.15](#315-record-the-consent)): the app's notice has
   version `2026-11-23` (netcup in Germany, MongoDB Atlas in Frankfurt,
   recordings of voice notes go to Google Gemini). The backend accepts any
   version, so nothing changes in the API; users who agreed to
   `2026-11-18` see the notice once more.
7. **App:** shows a date from the import day as „23.11.2026 (Importdatum)“
   with „Im Text stand kein Datum. Importiert um 10:46 Uhr.“, and in the
   timeline with the time („23.11.2026, 10:46“).

### 2026-11-23: Routines (proposal, Dylan, agreed with Dogan)

**Proposal.** Stage 1 is implemented since the same day (entry above);
stage 2 is still a proposal. It was the basis for Dogan's review before
anybody wrote backend or app code. Additive, except for two existing
endpoints (upload and delete of an entry, stage 2) and `PATCH /me`.

Two stages (Dogan's review): **stage 1** = points 1, 2 (without the
suggestion endpoints), 4 and 5–8 as far as they concern routines and logs;
**stage 2, later** = the routine suggestions (point 3, endpoints 3.28 and
3.29, `ROUTINE_SUGGESTION_NOT_FOUND`), because they change the read prompt
for every document (`cmd/calibrate` again) and send routine names to Gemini
(consent text first).

1. **Routines** ([3.16](#316-routines-overview-and-data-model)):
   a schedule model of their own (`hourly`, `daily`, `weekly` with
   `interval`, start and end date, optional target amount), pauses as whole
   days, `status`, `progress` (including `amountDone` and `amountTarget`),
   and logs with `dueAt`, `takenAt`, `status`, `amount`, `source`,
   `entryId` and `timeZone`. The backend computes occurrences and
   progress; the app plans local reminders from them.
2. **New endpoints** 3.17–3.29: routines (list, create, get, change,
   pause, resume, delete), occurrences, logs (list, add, delete), confirm
   and reject a routine suggestion.
3. **Entry** ([section 2](#routine-suggestions-proposal-stage-2)): new field
   `routineSuggestions`, always a list. Upload (3.1): with active routines
   the existing read call also returns suggestions; there is no extra model
   call. Delete (3.7): also deletes the logs confirmed from the entry.
4. **User** (3.12, 3.13): new field `timeZone` (IANA name, default
   `Europe/Vienna`), changeable with `PATCH /me`. Routines compute in it;
   points in time stay UTC from the server clock.
5. **New error codes:** `404 ROUTINE_NOT_FOUND`,
   `404 ROUTINE_LOG_NOT_FOUND`, `404 ROUTINE_SUGGESTION_NOT_FOUND`,
   `409 ROUTINE_LOG_EXISTS`, `409 ROUTINE_NAME_TAKEN`,
   `409 ROUTINE_LIMIT_REACHED`. New `details` keys: `routineId`, `logId`,
   `suggestionId`, `max`; new values of `details.limit`: `routines`,
   `pauses`, `logs`.
6. **Per-user data:** routines and logs carry `userId`; IDs of other users
   answer `404`. Nothing of them goes into the log.
7. **App:** a routines view next to the timeline, local reminders with
   three buttons and no name on the lock screen (planned again after a
   restart of the phone, approximate rather than exact), sending the time
   zone; in stage 2 the suggestions in the review.
8. **Backend:** collections `routines` and `routineLogs`; every new route
   in the separation test; `cmd/users delete` also deletes routines and
   logs; embed `time/tzdata`; calibrate again after the prompt change.

### 2026-11-18: Per-user data, daily limits, consent (Dylan, agreed with Dogan)

Builds on "Accounts and login" below; implements what was announced there.

1. **Per-user data** ([per-user data](#per-user-data)): timeline, entry,
   original file, correction, delete and questions only see the user's own
   entries. An entry of another user answers `404 ENTRY_NOT_FOUND`. The
   vector search filters by user and module. `409 DUPLICATE` only within the
   own account (unique index `(userId, file.sha256)`); another user gets
   `201` for the same file. Admins have no additional rights.
2. **Daily limits** ([daily limits](#daily-limits)): per user and calendar
   day in Europe/Vienna, 30 uploads, 60 questions and 30 transcriptions by
   default (`LIMIT_UPLOADS_PER_DAY`, `LIMIT_QUESTIONS_PER_DAY`,
   `LIMIT_TRANSCRIPTIONS_PER_DAY`). Counted after the input checks and
   before any model call. `429 LIMIT_REACHED` with `details.limit`.
3. **Questions while the search index is rebuilt** ([3.6](#36-ask-a-question)):
   `503 MODEL_UNAVAILABLE` with its own message instead of an answer.
4. **Consent** ([3.15](#315-record-the-consent)): `PUT /me/consent` is
   implemented. `GET /me`, `PATCH /me` and `user` in the login response have
   the new field `consentVersion` (string or `null`).
5. **Operation:** entries stored before this change have no owner and are
   visible to nobody until an administrator assigns them with
   `go run ./cmd/users assign-orphans --username <name>` (backend/README.md).
   On its first start the backend updates the vector index; questions only
   work again once it is `READY`.
6. **App:** handle `429 LIMIT_REACHED` (show `message`), read
   `consentVersion` and send `PUT /me/consent` after the password change.

### 2026-11-18: Accounts and login (Dylan, agreed with Dogan)

**Breaking:** from this change on, every endpoint except `GET /status` and
`POST /auth/login` needs a token. An app without login gets
`401 UNAUTHORIZED` everywhere else.

1. **Login and tokens** ([section 1](#login-and-tokens)): header
   `Authorization: Bearer <token>`; `401 UNAUTHORIZED` (with
   `WWW-Authenticate: Bearer`) if the token is missing, unknown or expired
   or the account is disabled, also for unknown paths;
   `403 PASSWORD_CHANGE_REQUIRED` while `mustChangePassword` is `true`,
   except for `GET /me`, `POST /me/password` and `POST /auth/logout`. A
   token is valid for 30 days; the backend stores only its hash.
2. **New endpoints:** `POST /auth/login` ([3.10](#310-log-in)),
   `POST /auth/logout` ([3.11](#311-log-out)), `GET /me`
   ([3.12](#312-get-the-logged-in-user)), `PATCH /me`
   ([3.13](#313-change-the-display-name)), `POST /me/password`
   ([3.14](#314-change-the-password)). `PUT /me/consent`
   ([3.15](#315-record-the-consent)) is described but implemented in a
   later PR.
3. **Failed attempts** ([3.10](#310-log-in)): per username and IP address a
   lock that grows from 1 to 15 minutes, per IP address a lock of
   15 minutes; a wrong `currentPassword` counts too.
   `429 TOO_MANY_ATTEMPTS` with the header `Retry-After` and
   `details.retryAfterSeconds`.
4. **New error codes:** `400 WRONG_PASSWORD`, `400 WEAK_PASSWORD`,
   `401 INVALID_CREDENTIALS`, `401 UNAUTHORIZED`,
   `403 PASSWORD_CHANGE_REQUIRED`, `429 TOO_MANY_ATTEMPTS`; announced:
   `429 LIMIT_REACHED`. New `details` key: `retryAfterSeconds`.
5. **Announced for a later PR:** entries of other users answer
   `404 ENTRY_NOT_FOUND`; `DUPLICATE` only within the own account (unique
   index `(userId, file.sha256)`); `429 LIMIT_REACHED` for a daily limit
   per user.
6. **App:** log in, keep the token like a password, send it with every
   request, ask for a new password while `mustChangePassword` is `true`, and
   show the login again after a `401`.

### 2026-11-12: Transcription (spoken notes)

Additive: no existing field changes.

1. **New endpoint** `POST /api/v1/transcriptions`
   ([3.9](#39-transcribe-a-recording)): form field `audio`, returns `text`,
   `durationSeconds`, `language`, `engine`. Nothing is stored; the app
   sends the checked text through the existing text import.
2. **New error codes:** `413 AUDIO_TOO_LONG`, `422 NO_SPEECH`. Reused:
   `FILE_MISSING`, `INVALID_REQUEST`, `FILE_TOO_LARGE`,
   `UNSUPPORTED_FILE_TYPE`, `UNREADABLE`, `MODEL_UNAVAILABLE`.
3. **Status** ([3.8](#38-status-health-check)): new field `speech`
   (`ok`, `unavailable`, `off`).
4. **App:** microphone permission (`NSMicrophoneUsageDescription` on iOS,
   `RECORD_AUDIO` on Android), recording with the package `record`
   (M4A/AAC, mono, 16 kHz), HTTP timeout at least 130 s, delete the local
   recording afterwards.

### 2026-11-11: WebP upload, HEIC and photo orientation in the verification

1. **Upload** ([3.1](#31-upload-and-extract-a-file-or-text)): `image/webp`
   is allowed. The app can allow WebP in its file picker and in its own
   type check; the 415 message names WebP.
2. **HEIC is checked** like every other photo, no longer `unchecked` with
   `unsupported_file_type`.
3. **Orientation** ([verification](#verification)): photos are turned
   upright before OCR (EXIF in JPEG, rotation in HEIC). The locations
   refer to the upright photo, as shown by the app.
4. **New `reason`:** `image_too_large` (more than 50 megapixels).

### 2026-11-11: Verification by text layer and OCR

New field `verification` in the full entry (section 2,
[verification](#verification)). Additive: no existing field changes, no new
error code.

1. **Upload** ([3.1](#31-upload-and-extract-a-file-or-text)): reading the
   original runs in parallel to the vision LLM and checks date, issuer and
   facts: PDF pages with a text layer directly (`pdf_text`), scans and
   photos with OCR (`ocr`). A failure never fails the upload; the entry is
   then `unchecked` with a `reason`. Each field names its `source`.
2. **Text import:** the same check against the entered text
   (`source: text`, locations as `start`/`end`).
3. **Correcting** ([3.5](#35-correct-recognized-values)): `verification` is
   recomputed after a change against the stored words; corrected fields get
   `corrected_confirmed` or `corrected_unconfirmed`.
4. **Delete** ([3.7](#37-delete-an-entry)): also deletes the stored OCR
   words.
5. **Old entries:** `unchecked` with `reason: not_run`.

### 2026-11-09: English names

All names in the API are now English (Prof. Pree's requirement). The full
mapping from the old German names is in [GLOSSARY.md](GLOSSARY.md). The
behaviour is unchanged. App and backend switch together; the base path stays
`/api/v1`.

1. **Paths:** `/eintraege` → `/entries`, `/eintraege/{id}/datei` →
   `/entries/{id}/file`, `/fragen` → `/questions`. `/status` is unchanged.
2. **Fields:** e.g. `modul` → `module`, `typ` → `type`, `dokumentdatum` →
   `documentDate`, `importdatum` → `importedAt`, `quelle` → `issuer`,
   `volltext` → `fullText`, `infos` → `facts` (`wert` → `value`, `einheit` →
   `unit`), `datei` → `file`, `korrekturen` → `corrections`. Fact IDs are
   `f1`, `f2`, … instead of `i1`, `i2`, ….
3. **Upload form fields:** `datei` → `file`, `modul` → `module`; `text` is
   unchanged.
4. **List query:** `sortierung` → `sort` (`documentDate`, `importedAt`),
   `richtung` → `order` (`desc`, `asc`); response `eintraege` → `entries`,
   `anzahl` → `count`.
5. **Questions:** `frage` → `question`; response `antwort` → `answer`,
   `gefunden` → `found`, `quellen` → `sources` (`nr` → `number`, `eintragId`
   → `entryId`, `auszug` → `excerpt`).
6. **Error format:** `fehler` → `error`, `nachricht` → `message` (text stays
   German); `details` keys `field`, `value`, `parameter`, `factId`,
   `entryId`, `maxChars`. All error codes are English, see
   [all error codes](#all-error-codes).
7. **Codes:** module `gesundheit` → `health`; types `arztbrief` →
   `doctor_letter`, `laborbefund` → `lab_report`, `rezept` → `prescription`,
   `sonstiges` → `other`.
8. **Status:** `"status": "error"` instead of `"fehler"`, `"database"`
   instead of `"datenbank"`, `"unreachable"` instead of
   `"nicht erreichbar"`.

### Since 2026-11-03

Overview for the backend implementation. All changes use existing error
codes. (Written with the old German names; listed here with the current
names.)

1. **`module`** ([modules](#modules)): optional for `POST /entries` (form
   field), `GET /entries` (query) and `POST /questions` (JSON), default
   `health`. List and search apply only to that module. `sources[]` also has
   `module`.
2. **Text import** ([3.1](#31-upload-and-extract-a-file-or-text)): form field
   `text` instead of `file` on the same endpoint. The text is stored as
   `text.txt` (`text/plain; charset=utf-8`); `file` therefore stays a
   required field. At most 100,000 characters.
3. **Delete** ([3.7](#37-delete-an-entry)): `DELETE /entries/{id}` with
   `204`. Deletes chunks, file and finally the entry. Runs to completion even
   if the app drops the connection.
4. **Rule** ([important rules](#important-rules)): lists are always `[]`,
   never `null`.
5. **Status** ([3.8](#38-status-health-check)): `GET /status` as a health
   check, `200` or `503`.
6. **Incomplete facts** ([3.1](#31-upload-and-extract-a-file-or-text),
   step 4): facts without `name` or `value` are dropped on upload, not
   rejected. The log only names the field, never the value.
7. **Original file** ([3.4](#34-get-the-original-file)): additionally
   `X-Content-Type-Options: nosniff` and `Cache-Control: private, no-store`;
   `Content-Disposition` per RFC 6266 (quotes only when needed, umlauts as
   `filename*`).
8. **Questions** ([3.6](#36-ask-a-question)): threshold 0.82 as the first
   filter; answers without a valid reference become the fixed sentence;
   `sources` only with the cited chunks; 503 also for an unusable model
   answer.
9. **Correcting** ([3.5](#35-correct-recognized-values)): whitespace is
   removed, empty `issuer`/`unit` count as `null`, an empty `value` is an
   error; `null` for `type` and `value` is an error; duplicate fact IDs and
   facts without a change are errors; `facts.<id>.name` is not correctable;
   `details.field` or `details.factId` on errors; a request without an
   actual change returns `200` and the unchanged entry.
10. **Text import** ([3.1](#31-upload-and-extract-a-file-or-text)):
    characters count as Unicode characters; the text is not trimmed; no
    `UNREADABLE` for text; `INVALID_REQUEST` also for several `text` fields
    or invalid UTF-8; `413` with `details.maxChars`.

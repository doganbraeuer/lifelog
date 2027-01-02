# Lifelog backend (Go)

REST API as specified in [docs/API.md](../docs/API.md). Names follow
[docs/GLOSSARY.md](../docs/GLOSSARY.md).

## Run

1. Create `.env` in the repository root (template: `.env.example`).
2. In the folder `backend/`:

   ```sh
   go run ./cmd/server
   curl localhost:8080/api/v1/status
   ```

By default the server only listens on `127.0.0.1:8080`. The Android emulator
reaches it via `http://10.0.2.2:8080`. For a real phone on the Wi-Fi:
`ADDRESS=0.0.0.0 go run ./cmd/server` and use the computer's IP address. The
backend is then reachable from the whole network, so only do this for
testing.

`/status` is the only endpoint besides the login that works without a
token. Everything else needs `Authorization: Bearer <token>`, see
[accounts and login](#accounts-and-login).

Manual upload (synthetic documents only; `TOKEN` from the login, see
below):

```sh
curl -H "Authorization: Bearer $TOKEN" -F file=@testdata/lab_report.pdf localhost:8080/api/v1/entries   # file
curl -H "Authorization: Bearer $TOKEN" -F "text=<mytext.txt" localhost:8080/api/v1/entries              # text import
```

For the text import, `curl` reads the file content with `<` into the form
field `text` (not as a file attachment). It is stored as `text.txt`.

## Accounts and login

Since 2026-11-18 every endpoint except `GET /api/v1/status` and
`POST /api/v1/auth/login` needs a token (docs/API.md, section 1 and
3.10–3.15). **The app needs a login from now on:** until the app sends a
token, the current app gets `401` for everything except `/status`.

How it works:

- Accounts are created only with `cmd/users`; there is no registration.
  Passwords are stored as bcrypt hashes (cost 12), at least 10 characters
  and at most 72 bytes.
- A login returns a token (32 random bytes) exactly once. The database
  keeps only its SHA-256 hash in the collection `sessions`; a TTL index
  deletes sessions 180 days after the login.
- The middleware (`internal/api/auth.go`) checks every request: token
  hash, expiry, account exists and is not disabled, session belongs to the
  current password. It locks by default: a new route needs a token unless
  it is added to the two public ones. There is no switch to turn login off,
  not even for development.
- Every new password raises `passwordVersion` of the user, in the same
  write as the hash, and every session keeps the version of its login.
  Sessions of an older password are refused, except the one that made the
  change (`passwordSessionId`). Deleting them is only a clean-up.
- An account with a start password (`mustChangePassword`) can only call
  `GET /me`, `POST /me/password` and `POST /auth/logout` until the password
  is changed; everything else is `403 PASSWORD_CHANGE_REQUIRED`.
- The log never contains passwords, tokens, the `Authorization` header or
  the username of a failed login, only user IDs.

### The first admin account

Run `cmd/users` where the backend runs, in its `backend/` folder: it uses
the same `.env` (`MONGODB_URI`, `MONGODB_DB`) as the server, so the account
lands in the server's database. On the test server that is the server's
`.env`, not the one on your own computer.

```sh
go run ./cmd/users add --username admin1 --role admin
```

This prints a generated password of 24 characters **once**; put it into a
password manager right away. An admin has no forced password change. To
choose the password yourself, give it on standard input, never as an
argument (it would end up in the shell history):

```sh
# Git Bash / macOS / Linux: read -s does not show the input
read -rs PW && printf '%s\n' "$PW" | go run ./cmd/users add --username admin1 --role admin --password-stdin; unset PW
```

```powershell
# PowerShell: hidden input; UTF-8 so that umlauts survive the pipe
$OutputEncoding = [Text.UTF8Encoding]::new($false)
$p = Read-Host -AsSecureString
[Net.NetworkCredential]::new('', $p).Password | go run ./cmd/users add --username admin1 --role admin --password-stdin
Remove-Variable p
```

### Test accounts

```sh
go run ./cmd/users add-batch --prefix tester --count 10
```

creates `tester01` … `tester10` and prints one list of usernames and start
passwords (12 characters, without the easily confused 0, O, 1 and l),
**only this once**. Give every tester only their own line. At the first
login the app gets `mustChangePassword: true` and asks for a new password.
A single account: `go run ./cmd/users add --username tester11
[--display-name Erika]`.

### Managing accounts

```sh
go run ./cmd/users list                                 # username, displayName, role, disabled, mustChangePassword, entries, createdAt (never hashes)
go run ./cmd/users reset-password --username tester03   # new start password (admin: 24 characters), ends all sessions of older ones
go run ./cmd/users disable --username tester03          # locked at once: every session ends, login refused
go run ./cmd/users enable --username tester03
go run ./cmd/users revoke-sessions --username tester03  # log out every device of one account
go run ./cmd/users revoke-sessions --all                # log out everybody
go run ./cmd/users delete --username tester03           # the account, its sessions and ALL its data; stop the backend first (see below)
go run ./cmd/users assign-orphans --username admin2     # give data without an owner to this account (see below)
```

Every action writes an entry to the collection `auditLog`: time, action,
target username and operator (operating system user and computer name),
never passwords. `delete` first disables the account, then removes its
sessions and all its data: routines and their logs, entries, chunks, OCR
words, original files and daily counters. It then counts what is left and
only deletes the account itself if nothing is; it prints the numbers and
"remaining: 0". If disabling fails, nothing has been deleted. If a later
step fails, the account stays disabled and `delete` can be run again. Only
if deleting the account itself fails, it is not known whether it is gone:
look with `list` first, because the name may already belong to a new
account. If only the audit entry fails, the account is gone.

Stop the backend before `delete` and start it again afterwards: an upload
that was let in before the account was disabled can still store its entry
minutes later, and without the account nobody finds it again.

### Per-user data

Since 2026-11-18 every entry belongs to the account that uploaded it
(docs/API.md, section 1 "Per-user data"). The owner `userId` is stored on
the entry, its chunks, its OCR words and in the metadata of its original
file. Every store function that reads, changes or deletes them takes the
user as a required parameter and filters by it; an empty user is an error,
never "all users". Another user's entry answers 404, questions only search
the user's own documents (the vector search filters by `userId` and
`module`), and a duplicate only counts within the own account. Admins have
no additional rights through the API.

**Data from before 2026-11-18 has no owner and is visible to nobody**
until an administrator gives it to an account:

```sh
go run ./cmd/users assign-orphans --username admin2
```

It gives every entry, chunk, OCR document and original without an owner to
this account and prints the numbers; run it a second time to check that it
shows 0 everywhere. Data that already has an owner is never touched.

> **Dogan:** run this once for your database `lifelog` with your own
> account (in the `backend/` folder with your `.env`), otherwise you no
> longer see your demo data in the app:
> `go run ./cmd/users assign-orphans --username <your account>`.
> `go run ./cmd/users list` then shows the number of entries per account.

### Daily limits

Each user may make a limited number of costly requests per calendar day
(Europe/Vienna, the day starts at 00:00 local time); see docs/API.md,
"Daily limits". Admins have the same limits.

| Limit | Requests | Default | Variable |
|---|---|---|---|
| `uploads` | `POST /entries`, `POST /entries/{id}/retry` | 0 (off) | `LIMIT_UPLOADS_PER_DAY` |
| `questions` | `POST /questions` | 60 | `LIMIT_QUESTIONS_PER_DAY` |
| `transcriptions` | `POST /transcriptions` | 30 | `LIMIT_TRANSCRIPTIONS_PER_DAY` |

`0` switches a limit off: nothing is counted for it and it never answers
`429`. Uploads are off by default since 2026-12-02, so a user can upload
all documents at once; the duplicate check, the single worker (below), the
spend cap of the Gemini account and, with the second reading model
(`ANTHROPIC_API_KEY`), the monthly limit of the Anthropic workspace protect
the budget. Set a number to switch the limit on again.

A request counts once its input has been checked and before any model is
called; whether it succeeds afterwards does not matter. A duplicate upload
does not count. At the limit the answer is `429 LIMIT_REACHED`. The
counters are in the collection `usage` (one document per user, day and
limit, counted atomically), so a restart does not reset them; MongoDB
deletes old counters two days after their day ends.

### Uploads in the background

With the form field `mode=background` (docs/API.md 3.1, proposal of
2026-12-02) `POST /entries` checks the upload, stores the original and an
entry with `status: processing` and answers `202 Accepted` at once. Without
`mode` (or with `mode=wait`) the upload stays synchronous as before.

- **One worker per process** (`service.UploadWorker`, started in
  `cmd/server`) reads the accepted entries one after another, in the order
  they were accepted (`queuedAt`), for all users together, with the same
  steps as a synchronous upload. An accept or a retry wakes it; otherwise
  it looks every 30 s. Nobody waits for it, so a long document has more
  time: 110 s for the first model (synchronous: 50 s), 120 s for the
  second one, 2 minutes for reading the original (synchronous: 30 s), at
  most 5 minutes per entry.
- It stores the chunks, the words read from the original and then the
  entry with `status: ready`, last and only if the entry still exists and
  is still `processing`. If it was deleted meanwhile, the worker removes
  what it stored. A question only uses `ready` entries as sources.
- If reading fails, the entry becomes `failed` with `error` (the same code
  and German message as a synchronous upload); the original is kept and
  `POST /entries/{id}/retry` puts it back into the queue. After
  `MODEL_UNAVAILABLE` the upload is given back to the daily limit (if one
  is set).
- **Reading a ready entry again** (`POST /entries/{id}/retry`, docs/API.md
  3.30): the entry goes through the same queue with the mark `rereading`. Its
  old reading stays in the database, and everyone sees the `processing` form.
  The new reading replaces entry, chunks and words in one transaction
  (`store.ReplaceReading`). If it fails for good, the entry is `ready` again
  as it was, and `error` says why (`store.RestoreEntry`).
- **Lock:** taking an entry sets `lockedUntil` to now + 7 minutes, so a
  second backend on the same database never reads the same entry.
- **Restart:** the entry being read when the backend stops stays
  `processing`. After the restart the worker reads it again from the start,
  **at the latest 7 minutes later** (when its lock ends); other waiting
  entries go on at once. An entry that was started 3 times without
  finishing becomes `failed` with `INTERNAL_ERROR`.
- **Logs** name only the entry ID, the step (`claim`, `load`, `read`,
  `save`), the code and the duration, e.g.
  `upload worker: entry ready entry=… step=save duration=23.4s` or
  `upload worker: entry failed … code=UNREADABLE`; only for
  `INTERNAL_ERROR` also the cause (driver or store message, never content).
- **Panics** (`service.panicked`): whatever panics while one entry is read, also in
  a goroutine beside it (second model, OCR), makes only that entry `failed` with
  `INTERNAL_ERROR`, like any other error in a step. The log has one line with the
  entry ID and the place in the code
  (`panic while an entry was read entry=… step=read kind=… place=…`), never the
  text of the panic. A new goroutine that reads an entry has to recover too.

Entries stored before have no `status` and count as `ready`; nothing needs
to be migrated. Each entry also gets `needsReview` and, in the full entry,
`reviewReasons`, computed on every read (`core.ReviewReasons`; the rules are
in [docs/API.md](../docs/API.md), section 2, "When an entry needs a review").

### Failed attempts

5 failed logins for the same username from the same IP address within 15
minutes lock this pair for 1 minute; every further lock doubles the time
(2, 4, 8, at most 15 minutes). 30 failed attempts from one IP address lock
it for 15 minutes. A wrong current password at `POST /me/password` counts
too. Someone guessing from another address cannot lock out a tester. The
counters live in memory: **a restart of the backend resets them.**

### Behind a reverse proxy (Caddy) and HTTPS

On the server on the internet, tokens and passwords may only travel over
HTTPS. The backend itself speaks plain HTTP and stays on `127.0.0.1`
(`ADDRESS`, the default); Caddy in front of it gets a certificate and
forwards the requests:

```text
lifelog.example.org {
    reverse_proxy 127.0.0.1:8080
}
```

Behind Caddy every request comes from `127.0.0.1`. So that the limits
count the real clients and not one shared address, set in the server's
`.env`:

```sh
TRUSTED_PROXIES=127.0.0.1,::1
```

The backend then takes the client address from `X-Forwarded-For`, which
Caddy writes; without `TRUSTED_PROXIES` that header is ignored, because
every client could send it. On start the server logs
`x_forwarded_for=true` or `false`.

### Trying it with curl

```sh
TOKEN=$(printf '{"username":"%s","password":"%s"}' "tester01" "$PW" \
  | curl -s -H 'Content-Type: application/json' --data-binary @- localhost:8080/api/v1/auth/login \
  | sed -n 's/.*"token":"\([^"]*\)".*/\1/p')
curl -H "Authorization: Bearer $TOKEN" localhost:8080/api/v1/me
curl -X POST -H "Authorization: Bearer $TOKEN" localhost:8080/api/v1/auth/logout
```

(`PW` read with `read -rs PW` as above.)

## Test

```sh
gofmt -l . && go vet ./... && go test ./...
```

Live tests against Gemini (cost requests from the quota, send only the
synthetic files from `testdata/`). They also check that the full text stays
German and that answers are German with references:

```sh
LIFELOG_LIVE=1 go test ./internal/llm/gemini/ -run Live -v
```

Integration tests against MongoDB (use a database of their own,
`<MONGODB_DB>_integration_test`, and drop it afterwards):

```sh
LIFELOG_MONGO_TEST=1 go test ./internal/store/ -run Integration -v
```

CI runs them for every pull request and on `main`, in the job "Backend
(MongoDB)", against MongoDB 8.0 in a container: a replica set with one member,
because the store uses transactions, which a single server does not have. Only
`TestIntegration_VectorSearch` is left out there: it needs a search index of
Atlas. The job fails if a test skips itself or none passes.

Only the tests of the processing status and the worker's queue (they create
no search index, unlike `TestIntegration_VectorSearch`):

```sh
LIFELOG_MONGO_TEST=1 go test ./internal/store/ -run IntegrationBackground -v -count=1
```

The worker runs in a goroutine of its own, and all requests share the counters
of failed logins; CI also runs `go test -race` for `internal/service`,
`internal/auth` and `internal/api`. The race detector needs cgo (gcc); on a
Windows PC without gcc it only runs in CI.

On a Windows checkout with CRLF line endings `gofmt -l .` lists every file;
CI checks the LF files.

## Gemini models

```sh
go run ./cmd/models   # lists the models your own key can see
```

The key comes from `.env` and is never printed. Whether a model can be used
in the free tier and which limits apply is only shown in AI Studio or on the
pricing page. On 429/503 the backend retries as long as the time limit
allows: waits of 1, 2, 4, then at most 8 s, each randomized between half and
the full wait (jitter, so that clients do not all retry at the same moment),
and only while 5 s remain for another attempt; at most 10 attempts. With
`GEMINI_FALLBACK_MODEL` it then tries another model, with the same retries.
For that, 20 s of the read time limit (110 s, in a synchronous upload 50 s)
are reserved by default (`GEMINI_FALLBACK_RESERVE_SECONDS`); the main model
gets 90 s or 30 s.

## Kinds of entries

Which kinds of entries there are (`type` in the API) and what to look for in
each stands in files, not in Go: `internal/core/catalog/<module>/<kind>.json`,
built into the program. A new kind is a new file and its ID in `area.json`, a new
module a new folder; neither needs a change in shared code. Shortened from
`health/infusion.json`:

```json
{
  "id": "infusion",
  "name": { "de": "Infusion", "en": "Infusion" },
  "icon": "drip",
  "recognize": "one or more infusions or injections that were given, also a card or list of them",
  "fields": [
    {
      "id": "preparation", "name": { "de": "Präparat", "en": "Preparation" }, "type": "text",
      "find": "what was given"
    },
    {
      "id": "amount", "name": { "de": "Menge", "en": "Amount" }, "type": "number",
      "find": "how much of it was given", "units": ["mg", "g", "ml"], "chart": { "name_from": "preparation" }
    }
  ],
  "check": "value",
  "on": false
}
```

| Key | Meaning |
|---|---|
| `id` | the value of `type`, the same as the file name |
| `name` | shown to the user, in every language the backend answers in |
| `icon` | a short key, which the app maps to a picture |
| `recognize` | for the reading model, in English: what such a document is. Empty only for `other` |
| `fields` | the details this kind usually has, in the order for display. Every one is optional in a document |
| `check` | how a value is checked against the original: `table` (name, value and unit stand in one row) or `value` (the value stands in the document, nobody prints its name) |
| `no_chart` | `true`: values without a field are not drawn either, such as the doses of a prescription |
| `on` | `false`: neither the model nor the app is offered the kind. An entry that has it keeps it and its name |

A field has `id`, `name`, `type` (`text`, `number` or `date`, for the
keyboard) and `find` (for the reading model: what to look for), and if needed
`units` (the usual ones) and `chart`: `{}` draws it under its own name,
`name_from` under the value of another field in the same row. Without `chart` it
is not drawn. The same field `id` means the same thing in every kind of a module,
so its `name`, `type`, `find` and `units` are the same in all of them.

`GET /kinds` gives the app the kinds that are on, with their names, icons and
fields, and the names of the contexts below. Every read value is checked against
the fields of its kind (`core.CheckExtraction`). `chart` and `no_chart` say what
is drawn (`core.BuildSeries`), and `check` how the
[verification](#verification-text-layer-and-ocr) looks for a value (`core.Verify`).
`recognize` and `find` are read and checked at the start, and nothing uses them yet.

`area.json` in the same folder holds what is the same for the whole module:

- `kinds`: the list of the files, in the order for display. Every module has
  `other`, for what fits no other kind.
- `contexts`: what a value can refer to, such as blood or urine (`core.Context`).
  The model has to choose one, so the list ends with `none`. `[]`: it is not asked.
  `words` and `titles` are how a title above the rows of a document says it (`Harn`,
  `Harnstatus`): the verification needs them where one name stands in two parts of a
  report. The model is not told either of them.
- `check_settings`: units, their spellings and other words for the
  [verification](#verification-text-layer-and-ocr) (`core.checkSettings`, which also
  explains why a unit is on a list). Left out: only the units of the entry's own
  values count.

`usual_units.json` beside it is optional: the values documents of the module print
(`core.usualValue`), one per line, each with

- `names`: as printed, in lower case, and only ones that can mean nothing else. Words
  that make no other value of a name (`im Serum`, `37 °C`, `absolut`) are not repeated
  here: they are the `name_additions` of `check_settings`;
- `units`: the ones it usually has, in a spelling of `check_settings`. On a scan they
  tell which unit a misread word is (`un` behind a GPT is `U/l`);
- `id`: under this name its values are drawn over time. Without one the names are for
  the check only.

An entry needs a public source, not a page on which it would help. Leave out what is
doubtful: a name that is missing is checked as without the file.

**A definition holds data only:** no conditions, no formulas, no variables. What
needs logic is a shared rule in Go with tests, which a definition then names, like
`check`. Otherwise the files become a program without tests.

A mistake stops the program at the start, and every test with it. The message
names the file and what is wrong with it, for example `catalog:
health/infusion.json: field "amount": find missing`. That counts for an unknown
key, a missing name, a field that differs between two kinds, a file that is not
in `kinds` and more (`loadCatalog` in `internal/core/catalog.go`). Switching a kind of
`health` on changes the instruction for the reading model;
`TestReadPrompt_Unchanged` says what to do then.

**A new kind has to pass an exam** before it is switched on. `go run ./cmd/kindcheck`
makes invented documents from the texts in `testdata/kinds/cases`, reads them like
an upload and counts what the check finds and which wrong values and units it accepts,
without a model. How to add a kind and write its documents:
[testdata/kinds/README.md](testdata/kinds/README.md).

## Verification (text layer and OCR)

A second reader checks the values the vision LLM extracted
(docs/API.md, section 2, verification). It runs locally, with open source
programs, and costs no model call:

```sh
brew install poppler tesseract tesseract-lang          # macOS
sudo apt install poppler-utils tesseract-ocr tesseract-ocr-deu   # Debian/Ubuntu
```

- PDF pages with a text layer: `pdftotext -bbox-layout` (Poppler).
- Scanned PDF pages, that is without a text layer or with the invisible one of
  the scanner (`pdfimages`, `poppler.ScannedPages`): `pdftoppm` renders the
  page, Tesseract (`TESSERACT_LANG`, default `deu`) reads it.
- Photos (JPEG, PNG, HEIC, WebP) are prepared in Go first
  (`ocr.PrepareImage`): turned upright (EXIF orientation, HEIC rotation),
  scaled to a long side between 2500 (at most twice the size) and 4096
  pixels, and handed to Tesseract as an RGB PNG with `--dpi 300`. Images
  over 50 megapixels are not decoded. HEIC is decoded by
  `github.com/gen2brain/heic` (a decoder compiled to WebAssembly, no cgo,
  nothing to install). The settings were chosen by measurement
  (`docs/ocr/README.md`).

Photos and scanned pages are read three times (`Pipeline.Again`): the page as it
is, then the cleaned page (`ocr.cleanPage`) with `TESSERACT_SECOND_LANG`, and the
cleaned page at 3/4 of its size with `TESSERACT_LANG`. The second language should
be the more accurate model of the same language, `deu_best`; without it
`TESSERACT_LANG` is used, which finds about 2 % fewer values and notices a lost
decimal comma less often. Commands to install it: [docs/SERVER.md](../docs/SERVER.md#the-second-language-of-the-ocr). A
value counts as found if one reading shows it and the others do not contradict it
(`core/verification_readings.go`). What the check knows about a category (units,
their spellings, reference labels, the usual units of a name) are settings of the
module (`check_settings` in `core/catalog/<module>/area.json`, and
`usual_units.json`); the rules name none.

A kind with `check: value` prints no names beside its values. There a value with a
field is looked for everywhere, with its unit, beside the other details of its row and
with its own date (`core/verification_value.go`; the contract is docs/API.md, section
2, "Values with a field"):

| File | What |
|---|---|
| `verification_value.go` | the places of a value, its unit |
| `verification_value_row.go` | to which row of the entry its line belongs |
| `verification_value_cell.go` | the lines of a list that go on with the row above |
| `verification_value_word.go` | words printed in one piece with other signs, or with `I` for `l` |
| `verification_value_readings.go` | what the other readings of a photo or scan show there |
| `verification_value_letter.go` | a lone `g` or `l` that the OCR read as a digit |
| `verification_value_date.go` | the own date, also printed without its year |

After a change there, `go run ./cmd/kindcheck -vary 6 -second deu_best` has to accept
no wrong value and find 95 of 100 details in every kind.

It runs at the same time as the vision LLM (limit 30 s, in the background
2 minutes), so an upload does not take longer: the first reading of all pages
comes first, and the further ones end when the models are done. The words with their
positions are stored in the collection `ocr`; PATCH checks corrected values
against them. If a program is missing, the server still starts and logs a
warning; the affected entries are stored `unchecked` with
`reason: ocr_unavailable`. `OCR_ENGINE=none` switches the check off. The tests that
need the programs skip themselves if they are missing.

```sh
go run ./cmd/ocrcheck            # show what it would fill in for old entries, and measure demo/
go run ./cmd/ocrcheck -write     # store the verification of entries that were never checked
go run ./cmd/ocrcheck -recheck   # show what checking every entry again would change (+ -write: store it)
go run ./cmd/ocrcheck -units     # as -recheck without -write, and list the units that were not found
go run ./cmd/ocrcheck -values -out ../docs/ocr/<date>-tesseract.md   # measurement report
go run ./cmd/ocrcheck -upscale 3000                    # measure another scaling (0 = off)
go run ./cmd/ocrcheck -downscale 3000                  # measure scaling large photos down (0 = off)
go run ./cmd/ocrcheck -extra ~/Desktop/01_lab_report_2026-01-20_phone.jpg   # a real photo
go run ./cmd/ocrcheck -username admin2                 # measure against the entries of this account
```

`cmd/ocrcheck` calls no model. Results and their assessment: `docs/ocr/`.
It reads each entry again right before its check, so an entry corrected
since the run started is checked with its current values. With `-write`
it stores the words and the verification together, and only if the entry
did not change during its check; otherwise it stores nothing for it and
counts it as skipped. An entry that is being read again is skipped too,
without opening its original: if the new reading fails, it has the check it
had. If an original cannot be read this time (e.g. the
limit of 2 minutes), an earlier check of its entry stays and is counted as kept.
An entry whose original is missing is looked at
again at the end of the run, after the report on stored words without an
entry and the measurement: deleted in the meantime, it is not mentioned;
otherwise it is reported, and `ocrcheck` ends with an error. So `-write`
may run while the server is in use. If several accounts have the same demo
document, `-username` names the one whose entries the measurement compares
with.

`-units` shows which misread units the check does not know yet
(`docs/API.md`, verification, rule 4). For every fact with the reason
"unit not in the row" it counts the unit and what was read directly after
the value, over all entries, most frequent first:

```
Units not found in the row of their value:
  µg/l  read as  "ng/l"  12
  mm/h  read as  "mm"  3
  mg/dl  read as  (other word)  2
```

Nothing is stored. The entries can belong to testers, so a word is shown
only if it looks like a unit (with `/` or `%`, or at most 3 characters),
and never a number (`#` in its place) or a name.

## Speech (transcription)

`POST /api/v1/transcriptions` turns a spoken note into text
(docs/API.md, 3.9). It runs locally, costs no model call and stores
nothing. Two programs are needed:

- **ffmpeg** converts the recording (M4A from the phone, WAV, OGG, …) to
  16 kHz mono PCM. The backend calls it like Tesseract.
- **whisper.cpp** recognizes the speech. It runs as **its own server**
  (`whisper-server`), so the model (1.6 GB) is loaded once and not for
  every recording. It listens only on `127.0.0.1:8178`.

**macOS** (whisper.cpp 1.9.5 via Homebrew, uses the GPU through Metal):

```sh
brew install whisper-cpp ffmpeg
backend/scripts/whisper-server.sh download   # models to ~/.local/share/lifelog/whisper, SHA-256 checked
backend/scripts/whisper-server.sh            # start; keep this terminal open
```

**Windows** (not tested by us):

```powershell
winget install Gyan.FFmpeg
# whisper.cpp: download whisper-bin-x64.zip (or the CUDA build for an NVIDIA
# card) from https://github.com/ggml-org/whisper.cpp/releases, unpack it and
# put the folder with whisper-server.exe into PATH (or set WHISPER_SERVER).
powershell -File backend\scripts\whisper-server.ps1 download
powershell -File backend\scripts\whisper-server.ps1
```

Without a graphics card large-v3-turbo is slow on Windows. The quantized
`ggml-large-v3-turbo-q5_0.bin` (about 0.55 GB, same Hugging Face folder) is
faster; it is not measured yet and the scripts do not download it.

The models (`ggml-large-v3-turbo.bin`, `ggml-silero-v5.1.2.bin` for the
voice activity detection) stay outside the repository.

What the server is started with (scripts): German only (`--language de`),
no temperature fallback (`--no-fallback`), non-speech tokens suppressed
(`--suppress-nst`), voice activity detection (`--vad`), and the prompt kept
for every 30-second window (`--carry-initial-prompt`). The backend sends a
list of medical terms as prompt with every recording
(`internal/speech/whisper/vocabulary.go`), so Whisper writes „1-0-1“
instead of „101“ and knows terms like „Gonarthrose“. `--max-context 0`
would switch that prompt off; see `docs/speech/README.md` for the
measurement. The backend adds its own checks: recordings with less than 0.3 s of sound are
answered with `NO_SPEECH` without asking Whisper, and known invented
sentences ("Untertitel im Auftrag des ZDF") are removed.

Privacy: the recording stays in memory, except for one temporary file for
ffmpeg (mode 0600, deleted right after, also on errors). whisper-server
gets the fixed file name `audio.wav` (it logs the file name, not the
text). Our log has size, length and result, never the text.

If ffmpeg is missing or whisper-server is not running, the backend still
starts, `/status` says `"speech": "unavailable"` and transcriptions answer
503. `SPEECH_ENGINE=none` switches it off (`"speech": "off"`).

**Servers without a GPU: `SPEECH_ENGINE=gemini`** (since 2026-11-20). On
the test server (4 vCPUs AMD EPYC Rome, no AVX-512) whisper large-v3-turbo
needs about 43 s for a 2.6-second recording, the quantized q5_0 about 37 s:
the encoder always works on 30-second windows, and turbo only shortened
the decoder. Recordings over about 1.5 minutes would hit the 120 s limit.
With `SPEECH_ENGINE=gemini` ffmpeg still converts the recording and the
length and loudness checks still run (silence costs no model call), but
the read model (`GEMINI_MODEL`, same retries and fallback model as
reading) writes the text, word for word, with `whisper.Vocabulary` as a
hint for spellings (`internal/speech/llmengine`, `TranscribeAudio` in
`internal/llm/gemini/transcribe.go`). whisper-server is not needed then.
Use it only with a paid Gemini project: the recording goes to Google, as
photos and PDFs do for reading (consent text in the app). Measure it with
`go run ./cmd/speechcheck -engine gemini`.

The start scripts keep whisper-server running: after the start they send
`scripts/warmup.wav` once (a synthetic voice: „Guten Tag, das ist ein
kurzer Test.“), and if whisper-server stops, they start it again after 2 s
(up to 60 s if it keeps stopping) and warm it up again. Ctrl-C stops both.
While it is down, the backend answers as above and is back to `"ok"` by
itself; a transcription that is running when it crashes gets 503. The
Windows script needs `curl.exe` (part of Windows 10 and 11).

Known bug of whisper.cpp 1.9.5 (issue
[#4156](https://github.com/ggml-org/whisper.cpp/issues/4156), fixed in
[#4158](https://github.com/ggml-org/whisper.cpp/pull/4158) after 1.9.5): a
freshly started whisper-server crashes when the first recording has no
speech, because `verbose_json` runs a language detection on every request.
The backend sends `no_language_probabilities=true`, which avoids the crash
and saves about 0.6 s per recording (we fix the language anyway); the
warm-up in the scripts protects other clients. Both can stay after an
update.

```sh
LIFELOG_LIVE=1 go test ./internal/speech/whisper -run Live -v   # silence against the running whisper-server
```

Measure recognition, speed and silence on known sentences (results and
evaluation in `docs/speech/README.md`):

```sh
go run ./cmd/speechcheck                                       # synthetic voice and generated audio
go run ./cmd/speechcheck -own ~/Projekte/lifelog-demo/speech   # plus own recordings 01.m4a … 10.m4a
```

## Vector index

Search (`POST /api/v1/questions`) needs the Atlas Vector Search index
`chunks_vector` on the collection `chunks`. The definition is in
[`internal/store/chunks_vector.json`](internal/store/chunks_vector.json):
`embedding` as vector (768 dimensions, cosine), `userId` and `module` as
filter fields (`userId` since 2026-11-18).

**Option A (automatic):** the server creates the index on start if it is
missing, and **updates** it if it lacks a filter field (an index from
before 2026-11-18 has no `userId`); it logs this once. Atlas builds a new
or updated index in the background (about 30 s to a few minutes in our
tests). **Questions only work again once the index is `READY`:** until
then `POST /questions` answers `503 MODEL_UNAVAILABLE` with „Die Suche wird
gerade aktualisiert. Bitte versuche es in ein paar Minuten erneut.“, it does
not just find nothing. The server asks Atlas every 15 s and logs
`vector index READY, questions work again`. Upload, timeline and everything
else work normally meanwhile. Creating was tested on the free tier (M0) on
2026-11-04, updating on 2026-11-18.

While Atlas rebuilds, it still serves the old definition, and a search
with the `userId` filter fails ("Path 'userId' needs to be indexed as
filter"). The backend knows this from the index status and answers 503
before any model call, so such a question costs nothing and does not count
against the daily limit. If the status cannot be read (e.g. missing
permission), the search itself reports it and the answer is the same 503;
the embedding of the question has then already been computed.

**Option B (Atlas UI),** if option A fails (warning on start):

1. Open the cluster in Atlas, tab "Atlas Search" (depending on the UI
   "Search & Vector Search"), "Create Search Index" (or "Edit" on an
   existing `chunks_vector`).
2. Choose "Atlas Vector Search" and "JSON Editor".
3. Database = value of `MONGODB_DB`, collection `chunks`, name
   `chunks_vector`.
4. Paste the content of `internal/store/chunks_vector.json` (with the
   filter field `userId`), save.
5. Wait until the status is "Active"/`READY`.

The free tier allows only a few search indexes per cluster. Indexes of
dropped collections disappear with them.

If `llm.EmbeddingDimensions` changes, the index must be recreated and every
chunk embedded again.

## Synthetic data

The demo data is in [`demo/`](../demo/README.md). To fill a database in one
step (seed entries plus the uploads used for the calibration), with the
server running:

```sh
../demo/upload.sh
```

Only the seed entries, so that timeline and search show something without
upload and without the vision LLM. `--username` is required since
2026-11-18: it names the account that owns them.

```sh
go run ./cmd/seed --username admin2              # 4 invented entries with chunks and embeddings (can be run again)
go run ./cmd/seed --username admin2 -no-chunks   # the same without Gemini; search does not find them then
go run ./cmd/seed --username admin2 -remove      # delete them again, with their chunks
```

The seed entries (`internal/sampledata`) have fixed IDs, so only one
account per database can hold them. Other entries stay untouched. The
chunks are created as on upload: same splitting, same embedding model.

To try out `DELETE /entries/{id}` (e.g. from the app):

```sh
go run ./cmd/seed --username admin2 -throwaway          # creates a throwaway entry with a new ID and prints the ID
curl -i -X DELETE -H "Authorization: Bearer $TOKEN" localhost:8080/api/v1/entries/<ID>   # 204, a second time 404
```

The throwaway entry needs no Gemini: its chunk has a fixed vector instead of
a real embedding, and search does not show it. Only delete the printed ID,
not the fixed seed entries or real uploads.

## Calibrate the threshold

```sh
../demo/upload.sh                                         # once: seed entries and demo uploads
go run ./cmd/calibrate --username admin2                  # evaluates with core.MinScore
go run ./cmd/calibrate --username admin2 -threshold 0.82
```

`--username` (required since 2026-11-18) names the account whose entries
are measured, as `POST /questions` would search them; use the account that
`demo/upload.sh` filled.

Asks 61 fixed questions (`cmd/calibrate/questions.go`), first 45 in German
and then 16 in English. The documents stay German. The set includes 40
relevant questions (7 need two entries), 9 health questions whose answer
is in no document ("near"), and 12 unrelated questions.
The program finds the seed entries by their
fixed IDs and the demo uploads by the file name of the original; the two
text notes are all called `text.txt` and are found by their document date.
If an entry is missing or there twice, it stops before the first embedding.
It only reads from the database.

For each question it shows the best score and whether an expected entry is
on top. With two expected entries the weaker one counts, because both must
reach the language model. Then it shows which thresholds separate relevant
from unrelated questions. Cost: one embedding per question. The language
model is not called, so check the answers (German, with `[n]`, fixed
sentence for "near" questions) by hand via `POST /api/v1/questions`.

Measurements so far are in [`docs/calibration/`](../docs/calibration/).

`testdata/lab_report.{txt,pdf,png}` is an invented report for uploads and
live tests. PDF and PNG were generated from the `.txt`:

```sh
cupsfilter -m application/pdf lab_report.txt > lab_report.pdf
sips -s format png lab_report.pdf --out lab_report.png
```

## Structure

| Package | Purpose |
|---|---|
| `cmd/server` | Start: configuration, MongoDB, the upload worker, HTTP server, clean shutdown |
| `cmd/seed` | Insert or remove the synthetic seed entries |
| `cmd/users` | Create, reset, disable, enable, list and delete accounts; end sessions |
| `cmd/calibrate` | Measure vector search scores for fixed questions (threshold) |
| `cmd/models` | List available Gemini models |
| `cmd/ocrcheck` | Fill in (`-write`) or redo (`-recheck -write`) the verification of stored entries, measure OCR on `demo/` |
| `cmd/kindcheck` | The free exam of the [kinds of entries](#kinds-of-entries): what the check finds in invented documents, without a model |
| `cmd/speechcheck` | Measure the transcription on the sentences in `demo/speech/` (key terms, speed, silence) |
| `scripts/whisper-server.sh`, `.ps1` | Download and verify the Whisper models, start whisper-server |
| `internal/sampledata` | The invented seed entries, shared by seed and calibrate |
| `internal/auth` | Password hashes (bcrypt), tokens, generated passwords, the counter for failed attempts, the client IP, the user in the request context |
| `internal/config` | Read and check environment variables, mask secrets |
| `internal/core` | Domain logic without I/O: modules and [kinds of entries](#kinds-of-entries) (`catalog/`), sorting, file type, chunks, checking the extraction, questions, corrections, verification against the original, audio type, loudness check and cleaning of transcripts |
| `internal/llm` | Replaceable interface to the models (`Reader`, `Embedder`, `Answerer`) |
| `internal/llm/reading` | What every reading model gets: the instruction and the schema of the answer, built from the [kinds of entries](#kinds-of-entries), and the parsing of the answer. Calls no model |
| `internal/llm/gemini` | Implementation with Gemini, including retry and fallback model |
| `internal/llm/claude` | The second reading model |
| `internal/llm/fake` | Fake models for tests |
| `internal/ocr` | Replaceable second reader: `Recognizer` (file), `Engine` (image), `PDF`; `Pipeline` uses the text layer where possible and OCR where needed |
| `internal/ocr/poppler`, `internal/ocr/tesseract` | Implementations with the command line programs (stdin/stdout, no temporary files) |
| `internal/ocr/fake` | Fake second reader for tests |
| `internal/kinddoc` | Makes the test documents of the kinds of entries from texts with marks; only for `cmd/kindcheck` and tests |
| `internal/speech` | Replaceable speech recognition: `Transcriber`, `Converter` (audio → 16 kHz PCM), `Engine`; `Pipeline` checks length and loudness and cleans the text |
| `internal/speech/ffmpeg`, `internal/speech/whisper` | Implementations: ffmpeg (one temporary file, deleted right after), whisper-server over HTTP |
| `internal/speech/fake` | Fake transcriber for tests |
| `internal/service` | Use cases: upload (synchronous or in the background), the upload worker, retry, text import, question, correction and review, delete, login and account |
| `internal/store` | MongoDB: entries, chunks with embeddings, words read from the originals (`ocr`), original files (GridFS), all filtered by owner; the worker's queue (`queue.go`, the only function across users is `ClaimNextEntry`); users, sessions, audit log, daily counters (`usage`), indexes |
| `internal/api` | Router, auth middleware, handlers, error format, JSON types |

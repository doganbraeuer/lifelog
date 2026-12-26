# Roadmap

Every wish from the meetings and what the test server needs, with its state.
Updated 2026-12-26. ☐ open, ☑ done. The numbers are pull requests. How each
finished feature works: [FEATURES.md](../FEATURES.md).

## Open wishes

Categories come next; the order of the rest is not decided. Efforts are the
estimates of 2026-11-22; „–“ means not estimated.

| | Wish | Meeting | What belongs to it | Effort |
|---|---|---|---|---|
| ☐ | Categories with parent and child items | 2026-11-16, 2026-12-14 | API first; a field on the entry; check boxes in the review; a filter in the timeline | 1.5–2.5 days |
| ☐ | Categories that help to read | 2026-12-14 | the model knows from the category what to look for in a document | – |
| ☐ | Suggestions like a form for dictated notes | 2026-12-14 | recognize what is described, e.g. a doctor's visit, and suggest its fields | – |
| ☐ | Another reading service as a fallback | 2026-12-14 | only if our own reading is not good enough | – |
| ☐ | Choose values and print them for a doctor's visit | 2026-12-14 | chart and table with date, value and source, as a PDF | – |
| ☐ | Infusions over the year | 2026-12-14 | which one, when, how much; several series on top of each other, e.g. infusions and one lab value | – |
| ☐ | Routines: only the current ones in the list, old ones behind a button | 2026-12-14 | today the ended ones stand under „Weitere Routinen“ | – |
| ☐ | Voice note as a type of its own | 2026-11-16 | title „Sprachnachricht vom …“ plus a summary | 0.5–1 day |
| ☐ | Edit the text of a saved voice note | 2026-11-16 | today date, type, issuer and values can be corrected, the text cannot | 0.5 day |
| ☐ | Own verification display for voice notes | 2026-11-16 | today the card says „Abgleich mit dem eingegebenen Text“, otherwise it looks the same | 2 h |
| ☐ | Questions about the statistics | 2026-11-16 | relations only, never causes; the model needs the numbers for it | 2–3 days |
| ☐ | „taken“ versus „prescribed“ in answers | 2026-11-16 | | 1 day |
| ☐ | Further modules: nutrition, recipes, sport | End of Oct | today placeholders with „Bald verfügbar“ | – |

## Done

| | Wish | Meeting | Built |
|---|---|---|---|
| ☑ | A platform with modules, health first | End of Oct | `module` in the API, module catalog in the app |
| ☑ | Code and comments in English | 2026-11-09 | #10 |
| ☑ | A second, independent reading of every document | 2026-11-09 | OCR (#10, #16); for photos and scans also a second model (#71, #72) |
| ☑ | From an answer to the place in the document | 2026-11-09 | #18 |
| ☑ | Short sources under an answer | 2026-11-09 | #17, #19 |
| ☑ | Speech to text | 2026-11-09 | #13, #15, #29 |
| ☑ | A description of every feature | 2026-11-09 | [FEATURES.md](../FEATURES.md) |
| ☑ | Review after an upload | 2026-11-16 | #30, since #48 for many documents with „Alle prüfen“ |
| ☑ | Mark in red only what needs a check | 2026-11-16 | #30, with the reasons since #89 |
| ☑ | Scroll bug in long voice notes | 2026-11-16 | #30 |
| ☑ | Routines with period, frequency and daily amount, „Neue Routine“ | 2026-11-16 | #34, #35 |
| ☑ | Reminders, pause, progress | 2026-11-16 | #34, #35 |
| ☑ | Values over time with charts | 2026-11-16 (plan item G) | #67, #70 |
| ☑ | Settings with a large icon | 2026-11-16 | #28 |
| ☑ | User accounts, data separated per user | 2026-11-16 | #25, #28 |
| ☑ | Many documents at once, state in the timeline | 2026-11-30 | #45, #48 |
| ☑ | Back navigation, larger „Übersicht“, date in the timeline, typed times | 2026-11-30 | #41 |
| ☑ | A value only counts in the row of its name | after 2026-11-30 (plan item F) | #47, #80 |
| ☑ | The value with its reference range; the lab's own marks, no assessment | 2026-12-14 (plan item H) | #46, #50; shown with the values over time (#70) |
| ☑ | Feedback at once after tapping „Hochladen“ | 2026-12-14 | „3 von 12 gesendet“ on the page, „Wird verarbeitet“ in the timeline (#48) |
| ☑ | An alarm that can be heard on silent | 2026-12-14 | #95, #97 |

## Operations

| | Task | Why |
|---|---|---|
| ☑ | Test server with HTTPS, accounts, own database, paid Gemini ([SERVER.md](../SERVER.md)) | the first test week |
| ☑ | Fixed release key for the APK (#33) | updates without uninstalling |
| ☑ | Consent text: MongoDB Atlas, the backups, the second reading model | transparency |
| ☑ | Nightly encrypted backup of the database, restore rehearsed on 2026-11-27 | the free Atlas cluster has no backups |
| ☑ | CI for every pull request, `main` protected (2026-11-28); store tests against MongoDB in CI (#88) | nothing broken reaches `main` |
| ☑ | Retry Gemini overloads (#37), read in the background (#45), wait for an unavailable model (#53) | an overload is absorbed |
| ☑ | Do not count requests that fail with `MODEL_UNAVAILABLE` (#38) | an overload is not the user's fault |
| ☑ | Main model measured with `cmd/readcheck` ([docs/ocr](../ocr/README.md)) | reading quality; the server runs Flash-Lite |
| ☐ | Originals encrypted on the server: built (#43); switching it on is described in [SERVER.md](../SERVER.md) | plan item K of 2026-11-30 |
| ☐ | Bring the test server and the APK to the current state | the alarm needs both |
| ☐ | Vertex AI instead of the Gemini API, region Frankfurt | own capacity, processing in the EU |
| ☐ | Remove EXIF/GPS from photos | location data |
| ☐ | Monitoring: mail when the server is down, and when the nightly backup fails | notice before the testers do |
| ☐ | Second location for the backups | they are on the same server |
| ☐ | iPhone: TestFlight and an Apple developer account, if needed | an APK only runs on Android |

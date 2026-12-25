# Demo data

Synthetic documents for demos, manual tests and the calibration of the
search threshold. Everything is invented and marked as TESTDOKUMENT; the
patient is always "Max Mustermann, geb. 01.01.1990", as in the seed entries
(`backend/cmd/seed`). The documents are German on purpose, because real users
upload German documents. Do not translate them: other text gives other
vectors and breaks the comparison with earlier calibration runs.

## Fill the database

Start the backend, then run from the repository root:

```sh
demo/upload.sh             # seed entries + 11 uploads
demo/upload.sh --no-seed   # uploads only
```

Since 2026-11-18 every upload needs a token (docs/API.md 3.10). Log in
once with an account whose start password is already changed (accounts:
`backend/cmd/users`, see backend/README.md) and export the token. `read -s`
keeps the password off the screen and out of the shell history:

```sh
read -rp "Username: " LL_USER; read -rsp "Password: " LL_PW; echo
export LIFELOG_TOKEN=$(printf '{"username":"%s","password":"%s"}' "$LL_USER" "$LL_PW" \
  | curl -s -H 'Content-Type: application/json' --data-binary @- http://127.0.0.1:8080/api/v1/auth/login \
  | sed -n 's/.*"token":"\([^"]*\)".*/\1/p')
unset LL_PW
demo/upload.sh
```

Without `LIFELOG_TOKEN` the script stops before the seed entries. The token
is valid for 180 days; on a `401` log in again.

The script checks `GET /api/v1/status`, asks `GET /api/v1/me` which account
the token belongs to, runs `go run ./cmd/seed --username <that account>`
(4 entries with embeddings) and uploads the same 11 files as in the
calibration baseline (`docs/calibration/2026-11-11-baseline.md`). Since
2026-11-18 everything belongs to that account; other accounts do not see
it. On 503 (model overloaded) it waits and retries; files that already
exist in the account answer 409 and are skipped, so running it again is
harmless. Each upload counts against the account's daily limit if one is
set (`LIMIT_UPLOADS_PER_DAY`; off by default since 2026-12-02). Another
backend:
`LIFELOG_URL=http://192.168.0.10:8080 demo/upload.sh`.

Afterwards wait about a minute until Atlas has indexed the chunks and run
`cd backend && go run ./cmd/calibrate --username <the same account>`. It
finds the uploaded entries by file name, so do not rename the uploaded files
without changing `backend/cmd/calibrate/questions.go` (a test checks this).

## Contents

`pdf/` and `photos/` contain the same six documents, as PDF and as a
"photographed" PNG (slightly tilted, with a shadow). `texts/` contains two
notes for the text import.

| No. | Document | Uploaded by the script |
|---|---|---|
| 01 | Lab report 2026-01-20: lipid profile (cholesterol, LDL, HDL, triglycerides, glucose) | PDF |
| 02 | Doctor's letter orthopedics 2026-03-05: right knee, physiotherapy recommended | photo |
| 03 | Referral 2026-03-05: 6 physiotherapy sessions | PDF |
| 04 | Prescription 2026-05-18: Musterol 400 mg, 1-0-1, 20 pieces | no (see `live/`) |
| 05 | Vaccination certificate 2026-06-10: TBE booster, next 06/2029 | PDF |
| 06 | Lab report 2026-07-22: lipid profile follow-up (other values than in January) | PDF |
| 07 | Note 2026-08-12: physiotherapy finished | text |
| 08 | Note 2026-09-23: blood pressure at home 122/79 | text |

`live/` contains the documents for live uploads during a presentation:

| File | Document | Uploaded by the script |
|---|---|---|
| `L1_lab_report_2026-10-28.pdf` | Lab report: vitamin D, ferritin, TSH | yes |
| `L2_doctor_letter_followup_2026-04-30.pdf` | Orthopedics follow-up, knee without complaints | yes |
| `L3_eye_test_2026-09-15_photo.png` | Eye test at the optician | no |
| `04_prescription_2026-05-18_photo.png` | Prescription Musterol, for the upload via the app | no |
| `L3_eye_test_2026-09-15_app.png` | The eye test as the app uploaded it on 2026-11-09 | yes |
| `04_prescription_2026-05-18_app.png` | The prescription as the app uploaded it on 2026-11-09 | yes |

`phone/` contains real phone photos of demo documents (for the OCR
measurement, `cmd/ocrcheck`; not uploaded by the script). `_paper` marks a
photo of the printed document, `_phone` a photo of the document **on a
screen** (not paper). The location was removed from every photo before it
was added:

| File | Document |
|---|---|
| `01_lab_report_2026-01-20_paper.jpg` | Lab report 01 printed on paper, photographed upright with an iPhone 14 Pro Max on 2026-11-11, cropped to the sheet (2188 × 3104). Cropped losslessly with `jpegtran -crop … -copy none`: the pixels of the sheet are unchanged, all metadata removed. |
| `01_lab_report_2026-01-20_phone.jpg` | **Screen, not paper:** lab report 01 on a screen, photographed with an iPhone 14 Pro Max on 2026-11-11, upright JPEG. EXIF, XMP and Apple segments removed; the image data is unchanged byte for byte. |
| `01_lab_report_2026-01-20_phone.heic` | **Screen, not paper:** the same document on the screen, photographed again as HEIC (the iPhone's own format): stored lying on its side with "rotate by 90°", at an angle, with moiré. The GPS block and the maker note in EXIF were overwritten with zeros; the image data is unchanged. |

The `_app.png` files are the exact bytes stored in Atlas after the upload
from the iOS app: the image picker re-encodes the image, so they differ from
the `_photo.png` originals. The script uploads them so that a refilled
database contains exactly the same files as the baseline.

`speech/` contains eight sentences for the speech recognition measurement
(`backend/cmd/speechcheck`, results in `docs/speech/`): the reference texts
`01.txt` … `08.txt` and the same sentences spoken by the macOS voice "Anna"
(`NN_anna.m4a`, AAC/M4A, mono, 16 kHz, no metadata; made by
`speech/make-voice.sh`). Recordings of a real voice are **not** added here:
a voice is personal and this repository is public. Dogan's voice memos of
the same sentences are in `~/Projekte/lifelog-demo/speech/` (01–08 read
aloud, 09 silence, 10 sentence 03 with background noise).

## Live upload in the app

After `demo/upload.sh`, the prescription and the eye test are already in the
database, and uploading them again gives 409. To show a live upload, delete
the entry in the app first (or skip the two `_app.png` lines in the script).

- iOS simulator: `xcrun simctl addmedia <DEVICE-ID> demo/live/04_prescription_2026-05-18_photo.png`,
  then in the app: upload → choose image.
- Android phone: copy `demo/live/04_prescription_2026-05-18_photo.png` to the
  phone.

## Good demo questions

The questions are German, because users ask in German.

| Question | Expected |
|---|---|
| Wie hat sich mein LDL-Cholesterin verändert? | two sources (January and July) |
| Wann war meine letzte FSME-Impfung? | vaccination certificate |
| Welche Physiotherapie wurde mir verordnet und habe ich sie abgeschlossen? | referral and note |
| Wie hoch war mein Blutdruck? | note and doctor's letter from the seed entries |
| Welches Medikament wurde mir im Mai verschrieben? | prescription 2026-05-18 |
| Welche Allergien habe ich? | "near" question, in no document: fixed sentence |
| Wie wird das Wetter morgen? | unrelated, fixed sentence without a model call |

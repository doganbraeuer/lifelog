# Several readings of a scan, 2026-12-30

Tesseract 5.5.3 (`deu`; `deu_best` from tessdata_best 4.1.0), Poppler
26.09.0. No model was called and no database read: the expected values are
those the documents were made from. Every value was checked with
`core.Verify` against the words of the backend's own OCR pipeline, before
(one reading) and after (three readings). What it means:
[README](README.md#2026-12-30-several-readings-of-a-scan).

- **Right:** date, issuer and values as printed; the check should confirm
  them.
- **Wrong:** for every value the same one with a mistake (a digit changed or
  missing, the decimal sign lost or moved, another known unit, the lab's mark
  left out, the value of another row). The check should confirm none.
  35,889 on the recorded documents, 212,275 on the invented pages.
- **g/l and G/l** are counted apart: the check compares units without
  looking at the case, as before.

## Sum

| | Recorded, before | Recorded, now | Invented, before | Invented, now | Invented, now, without `deu_best` |
|---|---|---|---|---|---|
| Right values confirmed | 376 of 489 | **456 of 489** | 621 of 2100 | **1942 of 2100** | 1905 of 2100 |
| Wrong value confirmed | 11 | 3 | 60 | **0** | 8 |
| Wrong unit confirmed | 50 | 2 | 25 | 9 | 14 |
| Without the lab's mark confirmed | 7 | 0 | 77 | 5 | 10 |
| g/l for G/l (or 10^9/l) and back | 7 | 11 | 43 | 212 | 184 |

No recorded value that was confirmed before is lost, and none of the
invented pages either (without `deu_best` one: Albumin 32,7 g/l on the page
in bold italics).

The 3 wrong values on recorded documents are one text without its comma
("Lipidprofil Kontrolle" for "Lipidprofil, Kontrolle"), confirmed before
too. The wrong units now: G/l as g (7 times, before too), `ng/dl` for
`µg/dl`, `pmol/l` for `µmol/l` and `s` for `%` on pages in Courier; there the
OCR reads an "n" for the "µ". New among them is one: Eisen 135 ng/dl. New
without its mark is one: GOT 19, where the OCR reads the mark "L" as an "E".

## Recorded documents (`demo/`, `backend/testdata/`)

`ocr` = the digital PDF rendered and read by OCR. Not listed: the 27
documents without a difference (141 of 156 values).

| Document | Right, before | Right, now | Wrong, before | Wrong, now |
|---|---|---|---|---|
| `blood_report_2026-10-20.pdf` | 7 of 7 | 7 of 7 | 1 | 0 |
| `blood_report_2026-10-20.pdf`, ocr | 7 of 7 | 7 of 7 | 1 | 0 |
| `large_lab_report_2026-10-14.pdf` | 54 of 54 | 54 of 54 | 18 | 4 |
| `large_lab_report_2026-10-14.pdf`, ocr | 52 of 54 | 54 of 54 | 16 | 3 |
| `large_lab_report_2026-10-14_p1_blurry.jpg` | 27 of 42 | 34 of 42 | 11 | 2 |
| `large_lab_report_2026-10-14_p1_dim.jpg` | 0 of 42 | 41 of 42 | 0 | 1 |
| `large_lab_report_2026-10-14_p1_photo.jpg` | 25 of 42 | 41 of 42 | 12 | 1 |
| `large_lab_report_2026-10-14_p1_tilted.jpg` | 30 of 42 | 42 of 42 | 11 | 2 |
| `material_mixed_2026-11-03.pdf`, ocr | 4 of 13 | 5 of 13 | 0 | 0 |
| `phone/01_lab_report_2026-01-20_phone.jpg` | 7 of 8 | 8 of 8 | 0 | 0 |
| `urine_report_2026-11-17.pdf` | 11 of 11 | 11 of 11 | 1 | 0 |
| `urine_report_2026-11-17.pdf`, ocr | 11 of 11 | 11 of 11 | 1 | 0 |

"Wrong" holds everything of the sum but the right values: wrong value or
unit, without the mark, g/l for G/l.

## Invented pages

50 pages of 40 values each, with date and issuer: Arial, Times, Verdana and
Courier in 8.5 to 10.5 points, one of them in bold italics and one in italics.

| Pages | Right, before | Right, now |
|---|---|---|
| Scan (PDF without a text layer), 22 | 369 of 924 | 863 of 924 |
| Scan with a bad text layer of the scanner, 8 | 0 of 336 | 315 of 336 |
| Photo, 20 | 252 of 840 | 764 of 840 |
| *of these:* nothing between name and value, 17 | 341 of 714 | 661 of 714 |
| dotted leaders, 13 | 32 of 546 | 483 of 546 |
| ruled lines, 12 | 189 of 504 | 483 of 504 |
| leaders and ruled lines, 4 | 14 of 168 | 161 of 168 |
| every second row grey, 4 | 45 of 168 | 154 of 168 |

The photos are partly tilted (1.3 to 3 degrees), dim, pale or small; none is
a real one.

## Documents of other kinds (`backend/testdata/readcheck-kinds/`)

98 details (names, amounts, dates, batch numbers) of 11 papers, looked up as
plain text in the row: the first reading shows 81, one of the three 94.

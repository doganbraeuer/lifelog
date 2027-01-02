# OCR measurements

Measurements of the second reader that checks extracted values
(docs/API.md, section 2, verification). The reports of the models that read
the documents are at the end: [reading models](#reading-models-cmdreadcheck).

Each `<date>-tesseract*.md` is generated with

```sh
cd backend && go run ./cmd/ocrcheck -values -out ../docs/ocr/<date>-<engine>.md
```

The command reads every file in `demo/` and checks it against the entry
that was uploaded from the same document (its current values). It calls no
model and writes nothing to the database without `-write`.

## 2026-11-11: Tesseract 5.5.4 (deu), Poppler 26.11.0

Result: [2026-11-11-tesseract.md](2026-11-11-tesseract.md).

| Variant | Match mean | Facts (value + unit) | Facts (value only) |
|---|---|---|---|
| PDF, text layer | 100 % | 27/27 | 27/27 |
| PDF, OCR (forced) | 98 % | 26/27 | 27/27 |
| Photo | 75 % (min 29 %) | 21/36 (58 %) | 28/36 (78 %) |
| Text import | 100 % | 4/4 | 4/4 |

What fails on photos:

1. **Units** in the two lab reports: `mg/dl` is read as `mg/di`, `mgjdl` or
   `mgjal`. The value is right, so these facts fail only because of the
   unit (the difference between the two columns).
2. **Missing values in tables:** the triglyceride value is missing in both
   lab report photos (`Triglyceride mg/dl`).
3. **Decimal commas** in the eye test: `1,0` is read as `10`, `1,2` as `12`.
4. **Letterhead:** in the referral photo, „Orthopädie am Fluss“ is not read.

PDFs are not a problem: the text layer confirms everything, and even OCR on
a rendered PDF page reaches 96 % (one `mUy/l` instead of `mU/l`).

**Resolution is a main cause.** The demo photos are about 1,000 × 1,400
pixels, roughly 120 dpi for an A4 page; Tesseract is made for about 300 dpi.
A quick test outside the backend (photos scaled to 2,800 pixels on the long
side with `sips`, then `tesseract`) read both lab reports correctly, units
and triglycerides included, except one `mgj/dl`. The eye test seemed to
lose its numbers when scaled; the measurement below shows that this was
only how plain `tesseract` prints table cells. The app uploads photos at their
original size (`demo/live/*_app.png` have the same size as the originals),
so real phone photos (3,000–4,000 pixels) are likely read better than these
synthetic ones. Real photos bring other problems instead (perspective,
shadows, blur), which the demo photos only imitate.

Options considered: (a) scale up small images before Tesseract, (b)
tolerate typical OCR confusions in units, (c) PaddleOCR. Decision (Dogan,
2026-11-11): try (a); (b) not for now, the check stays strict.

## 2026-11-11: scaling small images up before Tesseract

Result: [2026-11-11-tesseract-upscale.md](2026-11-11-tesseract-upscale.md).

The Tesseract adapter now scales an image whose long side is shorter than
`ocr.DefaultMinLongSide` up to that size (Catmull-Rom), at most to
twice its size. Series on the demo photos (`go run ./cmd/ocrcheck -upscale
<n>`):

| Long side | Photo match mean (min) | Facts (value + unit) | Facts (value only) | PDF, forced OCR |
|---|---|---|---|---|
| not scaled | 75 % (29 %) | 21/36 (58 %) | 28/36 (78 %) | 96 % |
| 2000 | 93 % (57 %) | 31/36 (86 %) | 36/36 (100 %) | 96 % |
| **2500** | **93 % (57 %)** | **31/36 (86 %)** | **36/36 (100 %)** | 96 % |
| 3000 | 94 % (71 %) | 32/36 (89 %) | 34/36 (94 %) | 96 % |
| 3508 | 89 % (29 %) | 28/36 (78 %) | 36/36 (100 %) | 96 % |
| 4000 | 89 % (43 %) | 28/36 (78 %) | 36/36 (100 %) | 85 % |

Chosen: **2500**.

- At 2000 and 2500 every value of every photo is read. What still fails is
  the unit of five lab values, nearly always `mgj/dl` for `mg/dl`; the
  strict rule leaves them unconfirmed, as intended.
- At 3000 one more fact is confirmed, but the triglyceride row disappears
  from both lab report photos: losing a value is worse than misreading a
  unit. From 3508 on, results get worse again; at 4000 even rendered PDF
  pages (3508 pixels) suffer.
- **The eye test** is at 100 % from 2000 on (it was 50 %). Its numbers
  („1,0“, „1,2“) were not lost by scaling, as plain `tesseract` output
  suggested: Tesseract puts the table cells in blocks of their own, and the
  rows built from positions (core) join them again.
- **At most twice the size:** the 612 × 792 test image
  (`backend/testdata/lab_report.png`, 72 dpi) scaled to 2500 read the date
  as „14.18.2076“. Enlarging that much invents letter shapes. The demo
  photos need a factor of 1.8 and are not affected by the limit.
- Time per photo: about 0.5 s instead of 0.3 s, still well inside the time
  of the vision LLM.

Images with a long side of at least 2500 pixels are not touched; real phone
photos (3,000–4,000 pixels) are therefore read as they are.

## 2026-11-11: a real phone photo (of a screen, not paper)

Result: [2026-11-11-tesseract-phone.md](2026-11-11-tesseract-phone.md).

Lab report 01 was photographed with an iPhone 14 Pro Max (2268 × 4032
pixels, JPEG): `demo/phone/01_lab_report_2026-01-20_phone.jpg`. As it turned
out later, the document was shown **on a screen**, not printed on paper.
Before it went into the repository, its metadata (EXIF with the GPS
position, XMP) was removed; the image data is unchanged byte for byte.

| Variant | Match | Facts (value + unit) | Facts (value only) | Mean OCR confidence | Time |
|---|---|---|---|---|---|
| Phone photo (real) | **100 %** | 5/5 | 5/5 | 91 | 0.7 s |
| Demo photo of the same document (upscaled) | 57 % | 2/5 | 5/5 | 92 | 0.6 s |

The real photo has enough pixels, so it is not scaled, and every unit is
read as `mg/dl`; on the synthetic photo of the same document three of them
are `mgj/dl`. The measurement now always includes `demo/phone/` (variant
`phone`, its own row "Phone photo (real)" in the summary).

**Decision (Dogan, 2026-11-11): Tesseract is enough for now.** PaddleOCR
only if further real photos do clearly worse. One photo is a small sample
(a screen, held straight); worth adding next: photos of printed paper, in
poor light, a crumpled page, one taken at an angle.

The same day, `go run ./cmd/ocrcheck -recheck -write` checked every stored
entry again with the upscaling: only the eye test uploaded by the app (L3)
changed, from 3 of 6 to 6 of 6 confirmed.

## 2026-11-11: every image prepared the same way (HEIC, orientation, size)

Result: [2026-11-11-tesseract-prepare.md](2026-11-11-tesseract-prepare.md).

Before, Tesseract got the uploaded bytes (only small images were scaled).
HEIC, the iPhone's default format, could not be read at all, and a photo
stored lying on its side with an EXIF orientation was read sideways. Now
`ocr.PrepareImage` turns every photo (JPEG, PNG, HEIC, WebP) into one
format before OCR: decoded in Go, turned upright, put on white where it is
transparent, scaled to a long side between 2500 and 4096 pixels, and
written as an RGB PNG. Tesseract gets `--dpi 300`. PDF pages rendered by
`pdftoppm` are already such PNGs and are not prepared again.

What the measurement showed on the way:

1. **The resolution must be given.** The first version (grey PNG) read the
   real phone JPEG worse: 86 % instead of 100 %. In colour as well. Cause:
   a PNG from Go carries no resolution, the JPEG said 300 dpi. Without one,
   Tesseract estimates it ("Estimating resolution as 441"), misread
   `mgj/dl` and dropped the reference column. With `--dpi` 200, 300 or 400
   it reads everything; 300 was chosen (exact for an A4 page at 3508
   pixels).
2. **Colour, not grey.** With `--dpi 300`, a grey image read the demo
   photos worse (90 % instead of 93 %, 29/36 instead of 31/36 facts) and the
   HEIC photo much worse (29 % instead of 57 %).
3. **Do not scale 12-megapixel photos down.** On the phone JPEG
   (4032 pixels): limit 2500 → 86 %, 3000 → 57 %, 3508 → 71 %, 4096 (not
   scaled) → 100 %. So the limit is 4096: a usual 12-megapixel photo is
   read as it is, only larger ones (48 megapixels, 8064 pixels) are
   halved. Larger ones are not measured yet.
4. **The HEIC photo** (`demo/phone/01_lab_report_2026-01-20_phone.heic`, a
   second photo of the same screen, slightly at an angle, with moiré):
   upright and read, 57 % (date and issuer, 2 of 5 facts). Not
   confirmed: the row „Gesamtcholesterin“ is not read at all, the value of
   LDL is missing from its row, and one unit is `mog/dl`. The same file
   decoded by Apple (`sips`) and turned upright gives the same kind of
   mistakes (`mg/dil`, `mg/di`, the name „Gesamtcholesterin“ missing): the
   photo is the cause, not the decoder.
5. **Orientation:** a demo photo stored lying on its side with EXIF
   orientation 6 is confirmed completely; without turning it, not a single
   field (test `TestPipeline_JPEG_EXIFOrientation`).

| Variant | Before | Now |
|---|---|---|
| PDF, text layer | 100 % | 100 % |
| PDF, OCR (forced) | 98 % | 98 % |
| Demo photos | 93 % (31/36) | 93 % (31/36) |
| Phone JPEG | 100 % | 100 % |
| Phone HEIC | not checked (`unsupported_file_type`) | 57 % |

Time per photo: phone JPEG 1.6 s (before 0.7 s: decoding and the PNG cost
time), HEIC 4.1 s (decoding with WebAssembly takes about 1.1 s), demo
photos 0.5 s. All within the time of the vision LLM and far below the
limit of 30 s.

HEIC is decoded by `github.com/gen2brain/heic` v0.7.2 (MIT): a HEVC
decoder compiled to WebAssembly and run by `wazero`, so it needs no cgo and
no program on the server, and works the same on macOS, Linux and Windows.
It would prefer a libheif installed on the machine; the backend switches
that off (`heic.ForceWasmMode`), so all machines decode the same way.

## 2026-11-12: a real phone photo of paper

Result: [2026-11-12-tesseract-paper.md](2026-11-12-tesseract-paper.md).

The two earlier phone photos (`demo/phone/*_phone.jpg`, `*_phone.heic`)
**show the document on a screen, not on paper**; they are labelled
"phone, screen" in the measurement and counted as "Phone photo of a screen
(real)". The first photo of real paper: lab report 01, printed,
photographed upright with an iPhone 14 Pro Max on a table:
`demo/phone/01_lab_report_2026-01-20_paper.jpg` (variant `_paper`, "Phone
photo of paper (real)"). The location had been removed before (checked: no
GPS in EXIF or XMP). The photo was then **cropped to the sheet**
(2268 × 4032 → 2188 × 3104 pixels), because the edges showed the room.
The crop is lossless (`jpegtran -crop`, the remaining pixels are identical
to the original) and drops all metadata (`-copy none`).

| Variant | Match | Facts (value + unit) | Facts (value only) | Mean OCR confidence | Time |
|---|---|---|---|---|---|
| Phone photo of paper, cropped to the sheet | 86 % | 4/5 | **5/5** | 87 | 1.5 s |
| the same photo before cropping | 71 % | 3/5 | **5/5** | 92 | 1.8 s |
| Phone photo of a screen, JPEG | 100 % | 5/5 | 5/5 | 91 | 1.6 s |
| Phone photo of a screen, HEIC | 57 % | 2/5 | 3/5 | 81 | 4.1 s |
| Demo photo (synthetic) | 57 % | 2/5 | 5/5 | 92 | 0.6 s |

**On paper every value is read correctly**, and so are date and issuer.
The only thing that fails is the unit: **`mg/dl` is read as `mgj/dl`**
(Triglyceride; before cropping also HDL-Cholesterin). Cropping does not
change a single pixel of the sheet, yet one confusion fewer: Tesseract
adapts its layout analysis and thresholds to the whole image, so which
`mg/dl` turns into `mgj/dl` varies. That it happens is systematic, not
chance: the
same confusion causes all five unconfirmed facts of the two synthetic lab
report photos (`demo/photos/01…`, `06…`). Presumably Tesseract reads the
descender of the `g` together with the `/` as a `j`. Apart from it, the
current measurement has only two other misread units: `mog/dl` on the
screen HEIC and `mUy/l` on a rendered PDF page.

Because the check is strict (value **and** unit, decision of 2026-11-11),
such a fact is `unconfirmed` although its value is right, and the entry
shows 86 % instead of 100 %.

### Values with a misread unit

Two ways out were proposed. **The second one is built since 2026-12-30**, for
more confusions than this one (`ocrUnit` in
`backend/internal/core/verification_ocrunit.go`, `unitShape` in
`verification_unitshape.go`; rule 4 under
[verification](../API.md#verification)):

1. **Own status "value confirmed, unit uncertain"** (e.g.
   `value_confirmed`, and `corrected_value_confirmed` after a correction):
   the value was found in the row of its name, the unit next to it was
   not. Honest about what the second reader saw, and shows the user which
   part to look at. Costs: a new status in the API contract (docs/API.md,
   verification) that the app has to show, and a rule for how it counts in
   `confirmed` and `matchPercent` (probably not as confirmed, or as half).
2. **Tolerate this one confusion on purpose:** when comparing units, treat
   `gj` like `g/` (so `mgj/dl` matches `mg/dl`), as a fixed list of known
   OCR confusions in the normalization, not as general fuzzy matching.
   Fixes exactly the measured failures without an API change. Costs: the
   check becomes less strict (it would also accept a unit that really
   reads `mgj/dl`, which does not exist), and every further confusion
   needs a new list entry backed by measurement.

The measurement already shows how many facts fail only because of the
unit: column "Facts (value only)" in every report.

## 2026-12-30: several readings of a scan

Result: [2026-12-30-tesseract-readings.md](2026-12-30-tesseract-readings.md)
(measured outside `ocrcheck`, against the values the documents were made
from: right ones, and for each the same value with mistakes).

One reading of a scan loses whole rows: the dots between a name and its
value, the ruled lines of a table and a tilted or dim page confuse
Tesseract. Scaling or other settings only move the mistakes. So a photo or
scanned page is now read three times, and a value counts if one reading
shows it and the others do not contradict it
([verification](../API.md#verification), rule 5):

1. the page as it is, as before (`deu`);
2. the cleaned page (grey, paper white, lines level, without ruled and
   dotted lines) with the more accurate model `deu_best`, as one column of
   text (`--psm 4`);
3. the cleaned page at 3/4 of its size with `deu`, `--psm 4`.

| | Before | Now |
|---|---|---|
| Recorded documents (`demo/`, `testdata/`): right values confirmed | 376 of 489 | **456 of 489** |
| 50 invented pages: right values confirmed | 621 of 2100 | **1943 of 2100** |
| Wrong values confirmed (of 248,164) | 71 | **3** |
| Wrong units confirmed, without g/l for G/l | 75 | **11** |

No value that was confirmed before is lost on these pages. Each invented page is a
lab report; real scans will give other numbers.

- **Without `deu_best`** (`TESSERACT_SECOND_LANG` empty) the two cleaned
  readings come from the same model and lose the same signs: 2 % fewer right
  values, and 9 wrong ones on the invented pages, eight of them without
  their decimal comma (21,2 as 212). So the server should have the file
  ([SERVER.md](../SERVER.md#the-second-language-of-the-ocr)).
- **`g/l` and `G/l`** are the same for the check, as before. With more values
  found this happens more often: 224 of the wrong values asked for.
- **`ng` for `µg`:** on pages in Courier the OCR reads an "n" for the "µ"
  itself; then the wrong unit is confirmed and the right one is not.
- **Still lost:** italics ([since 2026-12-31](#2026-12-31-italics-references-before-the-result-narrow-rows)
  mostly found), pale small print, and lab marks that are drawn
  (thin arrows).

**Time.** Ten noisy A4 scans in one PDF, on a PC limited to four processors:
43 s for the first reading, 90 s for all three. The first reading of all
pages comes first; what is ready after 2 minutes counts. Before, the first
reading alone took 136 s: `pdftoppm` spent 11 s per page on compressing the
PNG. It now hands over the bare pixels, the picture is the same. Cleaning
takes about 1 s per page and up to 70 MB.

**Print behind the page** (3 invented photos, each with the back of the sheet
shining through and lying on other printed sheets): 175 of 252 right values
instead of 103, no wrong number or unit but `g/l` for `G/l`. Lying on other
print only half of the values are found (62 of 126), and 12 that the first
reading alone confirmed are now open: the sheet around shows the same names
with other numbers, and nobody can tell which report is meant. One more was
lost to a misread comma.

## 2026-12-30: the free exam of the kinds

`go run ./cmd/kindcheck` makes invented documents of every kind of entry, reads
them like an upload and takes their right answers as those of a perfect model
([testdata/kinds](../../backend/testdata/kinds/README.md)). So it measures the
check, not a model. First result with Tesseract 5.5.3, the same with `deu` alone
and with `deu_best` as the second language; 18 cases, each as a PDF, a scan and a
photo:

| Kind | Found | Wrong values accepted |
|---|---|---|
| lab_report | 23 of 24 | 0 of 243 |
| doctor_letter | 6 of 42 | 0 of 60 |
| wellbeing | 6 of 42 | 0 of 114 |
| doctor_visit | 3 of 24 | 0 of 33 |
| vaccination | 6 of 48 | 0 of 129 |
| infusion | 9 of 87 | 0 of 357 |
| prescription | 6 of 60 | 0 of 246 |
| measurement | 5 of 54 | 0 of 372 |
| examination | 0 of 27 | 0 of 3 |
| **all** | **64 of 408** | **0 of 1557** |

The low numbers are no fault of the text recognition: in the PDFs, where nothing
can be misread, it is 22 of 136 too. The check looks for a printed name beside
every value, which only a lab report always has. A new kind has to reach 95 of 100
before it is switched on, so the check has to learn to do without the name first.
`TestExam` holds the shares with a little room below; they may only go up.

The 7 dictated notes are counted apart, 27 of 27: a text is compared with itself.

Since 2027-01-01 the exam also asks for every right value with each other unit the
check knows, one spelling of each. Of the three lab reports with `-vary 12 -second
deu_best` (117 documents) it accepted 72 of 21,528 such questions, all of them `g/l`
for `G/l`: the check compares units without upper and lower case.

**Time.** 36 scans and photos take about half a minute on 12 processors. Every
Tesseract uses one processor there (`OMP_THREAD_LIMIT=1`) and as many documents are
read at once as there are processors: on four, that takes less than half the time
of one document after the other.

## 2026-12-31: italics, references before the result, narrow rows

Three causes kept many right values of a scan open that the pages above hardly show
([verification](../API.md#verification), rules 4 and 5):

- **Values in italics:** both further readings read a leaning `1` as `7`, so two
  readings spoke against the right one. The cleaned page now has its leaning words
  set upright (`backend/internal/ocr/upright.go`); the first reading stays the page
  as it is.
- **The reference before the result** (`Hämoglobin 12,0-16,0 g/dl 13,8`): such a
  table had no result for the check, and took the bound of `<4` for one.
- **Narrow rows:** one word read too high joined two rows, and then neither had one
  result.

Measured like the [day before](#2026-12-30-several-readings-of-a-scan), three
readings with `deu_best` before and after:

| | Before | Now |
|---|---|---|
| Recorded documents: right values confirmed | 456 of 489 | **456 of 489** |
| 50 invented pages: right values confirmed | 1943 of 2100 | **1945 of 2100** |
| Wrong values confirmed (of 248,164) | 3 | **3** |
| Wrong units confirmed, without g/l for G/l | 11 | **11** |
| g/l for G/l (or 10^9/l) and back | 224 | 229 |

These pages hardly show the three causes: four values are found
that were not, and two on a page in italics are lost (GOT 49 U/l and GPT 53 U/l;
both further readings now have `Un` for `U/l` there).

So the free exam (`go run ./cmd/kindcheck -kind lab_report`) has two more invented
lab reports, `ward` with the reference first and `italics`. Each of the three
reports as a PDF, a scan and a photo, the last row with `-vary 6`:

| | Before | Now |
|---|---|---|
| `deu` | 45 of 72 | **66 of 72** |
| `deu_best` as the second language | 45 of 72 | **67 of 72** |
| `deu`, 63 documents | 313 of 504 | **467 of 504** |
| Wrong values accepted in these 63 (of 4944) | 1 | **0** |

The one was `76` for a printed `16` in italics. What must not happen in return is an
upright 7 read as a 1: on 20 drawn pages in ten fonts, with some values in italics
beside upright ones like 7, 77 and 71, no value with a 1 for a 7 is confirmed, and
none with a 7 for a 1.

**Still lost:** on photos about a fifth of the values of these reports, fewer than
three words in italics on a page (they are left as they are), and a reference before
the result in a table of fewer than three rows.

## 2027-01-01: the units that are usual for a name

On a scan the unit is often too damaged to tell which one it was. On 144 pages drawn
for this (14 fonts of 8 to 11 points, 1300 to 3508 pixels high, 17,000 readings) the
OCR made `un` of every seventh `U/l`, `Tsd/pl` of every second `Tsd/µl`, and a `p` of 6
in 100 micro signs: `pg/l`, `pmol/l`. Every tenth `/µl` became `/pl` or `/nl`.

So a module can now list its measured values with their names and usual units
(`usual_units.json`, 141 in `health`; 30 of them are also the names of the charts,
unchanged). A misread word behind the number counts as the one usual unit that has
such signs ([rules](../../backend/internal/core/verification_usual.go)). `ng/l` where
`µg/l` is usual confirms nothing and speaks against nothing, and so does a single letter
that is not usual: the OCR also makes an `S` of a `%`. A scan does not tell `g/l`
from `G/l`: now the one counts that is usual for the name. Everything else is as
before, and so is a name that is not in the table.

**No `/l` is a misread `/ml`** (2027-01-02). `un`, `mUn` and `ur` are common for a printed
`U/l` and `mU/l`, so an `n` or `r` counted as its strokes, also in `U/rnl`, `U/nl` and
`Urnl`, where it is rather the `m` of `U/ml`. Of the 6066 readings of a printed unit per
liter one had such a letter behind a slash that can be read (`kUu/M`), none was `U/n`,
and five had a stroke behind it (`unl`, `kunl`). So it counts only alone at the end, or
in `unl`. Nothing is lost by it: the exam, the recorded documents and the invented pages
give the same result for every value, with `deu_best` and with `deu` alone.

The names and units are from public lists: the manual of a hospital laboratory in Vienna
([Klinik Ottakring, 2025](https://klinik-ottakring.gesundheitsverbund.at/wp-content/uploads/sites/4/2025/11/klinik-ottakring-labormappe-11-2025.pdf)),
the reference ranges of a German one
([MHH, 2025](https://www.mhh.de/fileadmin/mhh/zentrallabor-zla/downloads/LVZ_ZLA_Referenzbereiche.pdf))
and of [Medicover](https://www.medicover.de/upload/probenstabilitaet-referenzwerte.pdf),
the sample report of the
[Austrian health portal](https://www.gesundheit.gv.at/dam/jcr:f497f826-378e-457d-8803-46b47728a0a5/Laborbefund.pdf),
the list of the [German state exam](https://www.amboss.com/media/de/pdf/laborwertliste),
and for other units of the same value
[Diagnosticum](https://www.diagnosticum.eu/fachbereiche/untersuchungsmaterial_praeanalytik/umrechnungsfaktoren/),
[Wikibooks](https://de.wikibooks.org/wiki/Labormedizin:_Normalwerte),
[DocCheck](https://flexikon.doccheck.com/de/Thrombozytenzahl) and
[Apotheken Umschau](https://www.apotheken-umschau.de/laborwerte/testosteron).

Three readings with `deu_best` before and after, the exam as
`go run ./cmd/kindcheck -kind lab_report -vary 12 -second deu_best`:

| | Before | Now |
|---|---|---|
| Exam: right values confirmed | 861 of 936 | **889 of 936** |
| Exam: right values accepted with another unit | 72 of 21,528 | **0** |
| Recorded documents: right values confirmed | 456 of 489 | **461 of 489** |
| 50 invented pages: right values confirmed | 1945 of 2100 | **1972 of 2100** |
| Wrong units confirmed on these two | 240 | **0** |
| Wrong values confirmed | 3 | **3** |

No value that was confirmed before is lost. Known limit: a unit that is not usual for its name and
looks like a usual one stays open, for example a ferritin really printed in `ng/l`.

## 2027-01-01: small letters stay whole

To take out the ruled lines of a table, the cleaned page loses every dark run that is
long and thin. In a small picture the tops of the letters `mm`, `nn` or `ur` touch each
other, and such a word lost them: both further readings had `Hännuglubur` for
`Hämoglobin`. The first reading had the name but often not the last column, so name
and number never stood in one reading.

Now a level run stays if in a quarter of it the ink goes on below or above: stems of
letters, not paper. Words cut before and now, of 600 drawn in ten fonts of 7 to 12
points, by the long side of the picture:

| Pixels | 1200 | 1400 | 1700 | 2000 | 2339 | 2800 | 3000 | 3300 and more |
|---|---|---|---|---|---|---|---|---|
| Before | 469 | 420 | 256 | 128 | 38 | 3 | 2 | 0 |
| Now | 48 | 39 | 11 | 2 | 0 | 0 | 0 | 0 |

So it happened on small photos and hardly on the 3508 pixels of a rendered PDF page.
What is left are mostly words in Courier, whose letters have feet on the line.

Measured as above, on top of the usual units:

| | Before | Now |
|---|---|---|
| Exam: right values confirmed | 889 of 936 | **926 of 936** |
| Recorded documents: right values confirmed | 461 of 489 | **463 of 489** |
| 50 invented pages: right values confirmed | 1972 of 2100 | **1979 of 2100** |
| Wrong values, wrong units confirmed | 3, 0 | **3, 0** |

No value that was confirmed before is lost with `deu_best`. With `deu` alone one is: the
glucose on the photo `01_lab_report_2026-01-20_phone.heic`, where a reading now has
`7099` for the reference `70-99`. Ten scanned pages take as long as before.

## 2027-01-01: leaders with dots far apart

A typewriter font prints a leader as `. . . .`, its dots 50 pixels apart on a page of
3508. Only dots up to 35 apart were taken out; of the others the OCR made zeros and
letters, or lost the number behind them: `Leukozyten . ..0..0..0. 4,1`.

Now dots up to twice as far apart go too, and as few as four in a row, if they are
print and only paper is between them, also a little above and below. So points between
words, the dots of an `i` and the points of numbers stay.

| | Before | Now |
|---|---|---|
| Exam: right values confirmed | 926 of 936 | 926 of 936 |
| Recorded documents: right values confirmed | 463 of 489 | 463 of 489 |
| 50 invented pages: right values confirmed | 1979 of 2100 | **2007 of 2100** |
| Wrong values, wrong units confirmed | 3, 0 | **3, 0** |

All 29 new ones are on the three invented pages with such leaders. One is lost, on a
page with grey rows: an iron value whose lab mark `L` one reading now has as `LE`.

## 2027-01-01: real scans, and numbers that lost a digit

Counted on 31 scanned reports of a tester, 1035 values written down by eye, only as
counts (three readings, Tesseract 5.3.4). "Before" is without the usual units, "after"
with them and with the two steps above, but without what follows here:

| | Before | After |
|---|---|---|
| Right values confirmed, 30 reports with a table | 919 of 1001 | **920 of 1001** |
| Right values confirmed, a doctor's letter of ten pages | 0 of 34 | 0 of 34 |
| Made-up wrong ones confirmed | 117 of 117,444 | **112 of 117,444** |

In the letter the name of a value is a heading and no row has it beside its number.
What else these scans and ten invented reports nobody had seen showed:

- **A number that lost its decimal sign or a digit in every reading.** A whole number
  stays open now if all bounds of its reference have decimals (`Monozyten 72 %
  3,3 - 11,7`), or if another reading has one digit more at the same place (`3`
  beside `37`). Known limits: `7` for 71 stays confirmed if no reading has the digit,
  and a right whole number beside a reference with decimals stays open.
- **Two narrow rows read as one** (`MCH MCV 88,4 31,2 pg`) confirm nothing now.
- **Filled bars beside the units**, filled grey or in colour, 3 to 4 cm long: they go like
  the ruled lines. Of 576 values on 32 drawn pages with such bars (four fonts, 1700 and
  3508 pixels, bars of 4 to 8 times a ruled line) 573 are confirmed instead of 560.
- **Names as laboratories print them.** The table knew 420 of the 900 names with a unit.
  It now has 167 entries, and `name_additions` in `area.json` lists the words that make no
  other value of a name (`im Serum`, `37C`, `IFCC`).
- **Units of several words** (`µg/g Kreatinin`) count also if the first one is misread.
- `G /l` behind the reference is one unit again; the table had taken `/l` for another one.

The units added to values of the table are from
Gesundheits-Lexikon ([IgE](https://www.gesundheits-lexikon.com/Labormedizin-Labordiagnostik/Immunglobuline/Immunglobulin-E-IgE),
[CA 125](https://www.gesundheits-lexikon.com/Labormedizin-Labordiagnostik/Krebserkrankungen-Tumormarker/CA-125-Cancer-Antigen-125),
[CA 15-3](https://www.gesundheits-lexikon.com/Labormedizin-Labordiagnostik/Krebserkrankungen-Tumormarker/CA-15-3-Cancer-Antigen-15-3),
[D-dimer](https://www.gesundheits-lexikon.com/Labormedizin-Labordiagnostik/Blutgerinnung/D-Dimere),
[selenium](https://www.gesundheits-lexikon.com/Labormedizin-Labordiagnostik/Spurenelemente/Selen)),
DocCheck ([CA 19-9](https://flexikon.doccheck.com/de/CA_19-9),
[haptoglobin](https://flexikon.doccheck.com/de/Haptoglobin),
[alpha-1-antitrypsin](https://flexikon.doccheck.com/de/Alpha-1-Antitrypsin),
[reticulocytes](https://flexikon.doccheck.com/de/Retikulozytenzahl)),
[Karolinska](https://www.karolinska.se/pta/klinisk-kemi/ceruloplasmin-s-/) (coeruloplasmin) and
[GPnotebook](https://gpnotebook.com/en-GB/pages/gynaecology/dehydroepiandrosterone/reference-ranges) (DHEA-S).

Measured as above, on top of the leaders. The ten unseen reports have 360 values, the
exam with the variants 13 to 20 another 576:

| | `deu_best` before | `deu_best` now | `deu` alone before | `deu` alone now |
|---|---|---|---|---|
| Exam: right values confirmed, of 936 | 926 | 922 | 916 | 912 |
| Exam, variants 13 to 20, of 576 | 574 | 574 | 572 | 572 |
| Recorded documents, of 489 | 463 | 463 | 461 | 461 |
| 50 invented pages, of 2100 | 2007 | 2006 | 1969 | 1968 |
| Ten unseen reports, of 360 | 274 | 274 | 271 | 271 |
| Wrong values confirmed: recorded, invented, unseen | 3, 0, 5 | **3, 0, 2** | 3, 8, 5 | **3, 3, 2** |

The five right values lost are whole numbers in which another reading has a digit
too many: `23` beside `283`, `133` beside `4133`. On the real scans this guard would have
cost none of 375 confirmed whole numbers. Nothing wrong is new.

## 2027-01-02: the free exam without printed names

A value with a field is no longer looked for in the row of its name, which nobody
prints ([values with a field](../API.md#values-with-a-field)). `go run ./cmd/kindcheck
-vary 6 -second deu_best`, 462 printed documents, and the same with `deu` alone.
The numbers before are without `infusion/list.txt` and `measurement/days.txt`, a table
with a column per day; these cases are new since then. So are the heads with several
dates side by side in `lab_report/table.txt` and `prescription/plan.txt`:

| Kind | Found before | Found now | with `deu` alone |
|---|---|---|---|
| lab_report | 502 of 504 | 502 of 504 | 498 of 504 |
| doctor_letter | 42 of 294 | **294 of 294** | 294 of 294 |
| wellbeing | 42 of 294 | **288 of 294** | 288 of 294 |
| doctor_visit | 21 of 168 | **165 of 168** | 166 of 168 |
| vaccination | 42 of 336 | **336 of 336** | 336 of 336 |
| infusion | 63 of 609 | **972 of 987** | 973 of 987 |
| prescription | 42 of 420 | **416 of 420** | 416 of 420 |
| measurement | 40 of 378 | **626 of 630** | 626 of 630 |
| examination | 0 of 189 | **189 of 189** | 189 of 189 |
| **all** | **794 of 3192** | **3788 of 3822** | 3786 of 3822 |

The exam tries more mistakes than before: the date of another row, a digit of the date
misread, two rows exchanged, a detail moved into the row below or, where every day has a
column, into the next column, a unit read as one digit more, and the units of the fields.
Accepted were 0 of 45,258 wrong answers and 0 of 46,431 wrong units, with both languages.
With the date of the document at every detail without an own one, as many models write
it, the same details are found. Before the check knew the head of a report, its dates
counted as titles of columns, and 3304 were.

These numbers are from Tesseract 5.5.3. Version 5.3.4, the one of CI and of Ubuntu
24.04, finds 3779 of 3822 with `deu_best` (doctor_letter 294 of 294, doctor_visit 168 of
168, examination 189 of 189, infusion 970 of 987, lab_report 497 of 504, measurement 619
of 630, prescription 416 of 420, vaccination 336 of 336, wellbeing 290 of 294), the same
with the date of the document, and accepts nothing wrong. `deu` alone was measured without
the heads, the list and the table with a column per day: 3123 of 3192 (wellbeing 279 of
294, measurement 360 of 378), nothing wrong accepted. With one
document per case, `deu` alone and 5.3.4, as CI runs `TestExam`, and without the list
and that table, it is measurement 46 of 54, wellbeing 37 of 42, infusion 83 of 87,
prescription 58 of 60, lab_report 69 of 72, doctor_visit 23 of 24, and everything in the
other kinds.

**What is lost** are misread numbers and dates on scans and photos. In the infusions it
is mostly the lone `g`. Tesseract reads `7,5 g` as `7,59`, and sometimes reads it
twice: `7,59g` is as wide as `7,5 g`. So the width of the word decides what a `9` is.
`infusion/trap.txt` holds the check against it: there `7,59 g` is really printed. In the
list it is the day of a line: without it nobody can tell the row, and its details stay
open.

**Two printed rows in one line.** The OCR does that on real photos, in the exam never: it
needs rows that touch, and then a quarter of the details is misread anyway. So it was
tried by hand: in the readings of the lists of the exam every second row was put into the
line above, in all readings or only in the first one, with both days or with one of them
lost. Before, 1526 of 40,788 wrong answers were accepted, now 8. In the table with a
column per day one or two days of the title were taken out or misread: 0 of 65,520.

**The head of a report.** Eight more documents of the exam were tried with a head of two
or three dates: with the date of the document 422 of 423 details are found, as many as
without it. Where no date of birth stands in the head it is 270 of 282: on three photos
the line with its titles was not read, and only a running text stands below.

**Lab reports** give the same result for every single value: in the exam, the recorded
documents and the 50 invented pages, with both languages. With the date of the document
at every value it is the same. Ten scanned pages take as long as before (80 s on four
processors), and the check of 100 values on ten pages takes 1.8 s, in a list that fills
all ten pages 4.4 s.

**The eleven papers** of `testdata/readcheck-kinds`, which the exam does not know: 76 of
98 found, 0 of 280 wrong values accepted. Open stay handwriting that was misread, a
second number behind its unit (`Puls (/min) 68 72`), an intake `1 0 1` without a
row, lab values of a letter that prints several numbers behind a name, and words the
paper does not print next to each other.

## 2027-01-02: one name in the blood and in the urine part

A report with both prints `Leukozyten` and `Glukose` twice, with different results. So the
name alone was ambiguous, and none of these values was confirmed, also in a clean PDF. Now
the titles above the rows tell which one is meant (rule 4 of the
[verification](../API.md#verification)). `lab_report/urine.txt` is such a report, and the
exam also asks for each of these values with the `context` of the other one.
`go run ./cmd/kindcheck -vary 6 -second deu_best`, and with `deu` alone:

| | Before | Now | with `deu` alone |
|---|---|---|---|
| `lab_report/urine.txt`: right values confirmed | 85 of 168 | **156 of 168** | 149 of 168 |
| the other cases of lab_report | 502 of 504 | 502 of 504 | 498 of 504 |
| all kinds | 3873 of 3990 | **3944 of 3990** | 3935 of 3990 |
| wrong answers accepted | 3 of 46,485 | **0 of 46,485** | 0 of 46,485 |

The three were values with the `context` of the other part, on photos on which the first
reading lost the value of the other row: there the name had one result only. What stays
open are units and numbers misread on photos and scans.

Value by value against the state before, both languages: the exam, the recorded documents
and the invented pages give the same result without a `context`. With `blood` at every
value eight more are confirmed, the four blood values of the recorded report with both
materials, as a PDF and as a scan; nothing is lost, and nothing wrong is new.

Known limits: a value stays open if its title has a number (`Harn vom 12.01.2026`) or more
than three words, or was not read; two rows of one name below a title without a known word
count as blood.

## 2027-01-02: strokes of a pen

Reports that were talked through with a doctor have circles around values, lines
under names and notes beside the table. The OCR reads the strokes as letters
(`(104` as `1104`) or loses the row. In the two cleaned readings what is blue or green
and longer than a letter goes now, with the small pieces beside it
(`internal/ocr/pen.go`). The first reading stays the page as it is.

Measured on invented pages with 22 values each, and the date and the issuer, as scans
and as photos with warm light and a shadow, and on the four photos in
`testdata/readcheck`; three readings with `deu` alone (Tesseract 5), and for every
value the same one with mistakes:

| | Before | Now |
|---|---|---|
| 8 pages with a pen (blue, violet, green), black print: right values confirmed | 150 of 192 | **178 of 192** |
| 4 pages with a pen and print in blue or red | 83 of 96 | **89 of 96** |
| 12 pages without a pen, 6 of them with print in blue or red | 346 of 360 | 346 of 360 |
| Wrong values confirmed (of 9272) | 7 | **2** |

No page lost a value. It takes 0.06 s per page.

- **Red stays:** laboratories print values outside the range in red. So notes with a
  red pen stay too, and those in black, which have no colour to tell them by.
- **Print in blue stays:** its letters are small, or filled and thick. If more of the
  blue is small than long, nothing is taken away.
- **Not measured:** `deu_best`, and a felt pen (strokes over 1 mm stay).

## Adding a real photo

Print a demo document, photograph it with a phone and save the photo
(JPEG, PNG, HEIC or WebP) named after the document with `_paper`, e.g.
`01_lab_report_2026-01-20_paper.jpg` (`_phone` is used for photos of the
document on a screen). **Check for the location before it
goes into `demo/phone/`** (`mdls <file> | grep -i -E 'latitude|gps'`):
on 2026-11-11 a HEIC sent by AirDrop still contained it although Location
was switched off in the share options.
To measure it once without adding it:

```sh
cd backend && go run ./cmd/ocrcheck -values -extra ~/Desktop/01_lab_report_2026-01-20_paper.jpg
```

It is checked against the same entry as the PDF and the demo photo of that
document.

## Reading models (`cmd/readcheck`)

`readcheck` lets every model read synthetic lab reports whose values are
known and counts what it read right (one paid call per model and file):

```sh
cd backend && go run ./cmd/readcheck -models <model>,<model> -pair <model>,<model> -out ../docs/ocr/<date>-<name>.md
```

The large lab report has 52 values as a PDF and 40 on the photo of its
first page. The cross-check table holds two models against each other. The
number that must stay at zero is "same and wrong" („gleich & FALSCH“):
such a value would pass the upload unmarked. The truth files also say what
a value refers to (`context`: blood or urine), if the document does; "wrong
context" counts the values for which the model said something else.

`-dir testdata/readcheck-kinds` reads documents and texts of every kind
(letters, prescriptions, infusions, notes). Their truth files list details
instead of values, and the report counts how many of them were read, and how many
into their field, into their row and with their own date. A model may number the rows
as it likes; only what it puts together counts. This folder
stays as it is, for comparison with older results. New documents are made from
texts with marks: `go run ./cmd/kindcheck -out <folder>` writes them with their
truth files, and `readcheck -dir <folder>` reads them
([testdata/kinds](../../backend/testdata/kinds/README.md)).

The tables up to 2026-12-12 are in German. The four reports of 2026-12-02 to
2026-12-12 and the one of 2026-12-16 were made with a looser comparison: it
ignored case and spaces („G/l“ and „g/l“ counted as equal), and the
cross-check kept only one of two values with the same name. `readcheck` now
compares as the upload does (`core.CompareReadings`), so newer numbers
cannot be compared directly with these.

### 2026-12-02: Gemini Flash-Lite and 3.8 Flash

Result: [2026-12-02-models.md](2026-12-02-models.md). Flash-Lite read all 52
values of the PDF and 39 of 40 of the photo; one value had another unit.
Gemini 3.8 Flash answered neither file: both calls ended with HTTP 504 after
49 s, so there is no comparison of the two.

### 2026-12-11: a second model, Haiku or Sonnet

Result: [2026-12-11-claude.md](2026-12-11-claude.md). Claude Sonnet 5.5 read
every value of both files. Claude Haiku 5.5 read all 40 values of the photo
with two wrong marks, but none of the 52 of the PDF. That is why Sonnet is
the second reading model (`config.DefaultSecondModel`).

### 2026-12-12: Flash-Lite and Sonnet on worse photos

Results: [2026-12-12-claude.md](2026-12-12-claude.md) (Sonnet reads the full
text too) and [2026-12-12-claude-values.md](2026-12-12-claude-values.md)
(Sonnet reads the values only, as in the upload's cross-check). Besides the
PDF and the photo there is a tilted, a dark and a blurry photo of the page.

| | Full text | Values only |
|---|---|---|
| Sonnet, values right | 212/212 | 212/212 |
| Flash-Lite, values right | 209/212 | 209/212 |
| Same and right | 209 | 209 |
| Same and wrong | **0** | **0** |
| Different | 3 | 3 |
| Time of Sonnet per file | 14–22 s | 10–17 s |

The three differences are one unit on each of three photos that Flash-Lite
read differently. Without the full text Sonnet is faster and read the values
just as well.

### 2026-12-16: blood and urine in one series

Result: [2026-12-16-material.md](2026-12-16-material.md), with
`readcheck -series`. Flash-Lite returned the bare names for blood and urine
values, so both appeared together in five series.

### 2026-12-26: blood and urine apart

Result: [2026-12-26-blood-urine.md](2026-12-26-blood-urine.md). The
instruction now asks for every value what it refers to. Flash-Lite said it
right for all 25 values of the three small reports, and no series mixes
blood and urine. It read the large lab report as well as before.

### 2026-12-26: every kind of health entry

Result: [2026-12-26-kinds.md](2026-12-26-kinds.md). Flash-Lite read 91 of 136
details of 23 documents and texts: nearly all numbers, but no reason, result or
treatment. 18 of the 23 were named "other". The rows of an infusion card, a
vaccination page and a blood pressure diary kept their date, as part of the name
or the value.

# Test documents of the kinds of entries

What a kind of entry is and how it is defined stands in
[backend/README.md](../../README.md#kinds-of-entries). This folder holds its
exam: invented documents of every kind, as texts in which the right answers are
marked. The documents themselves are made from them when they are needed
(`internal/kinddoc`), so there is no picture here, and a document cannot differ
from its right answers.

**Everything is invented.** A real document never goes into this folder, not
even with the names taken out. An invented product must not be the name of a
real one: look it up first.

## Add a kind

1. **Definition:** a new file in `internal/core/catalog/<module>/`, its ID in
   `area.json`, `"on": false`.
2. **Cases:** two or three texts in `cases/<module>/<kind>/` that differ as the
   real documents do: a table, a letter or a form, a dictated note.
3. **Free exam:** `go run ./cmd/kindcheck -kind <kind> -show`. No model, no key,
   no cost. It reads the documents with the text recognition of the server, takes
   the right answers as those of a perfect model, and counts what the check finds
   in the original and which wrong answers it accepts. Judge it by `-vary 6`: one
   document of each case has too few details.
4. **Reading exam:** `go run ./cmd/kindcheck -kind <kind> -out <folder>` writes
   the documents and their truth files, `go run ./cmd/readcheck -dir <folder>`
   lets the models read them. This costs one call per document and model.
   `readcheck` reads as the upload does: the model can only name a kind of
   `health` that is switched on, and it is not told the `fields` yet.
5. **Below the pass mark:** change the words in `recognize` and `find`, not the
   documents. If only shared code would help, it has to help every kind.
6. **Passed:** `"on": true`, with the result in the pull request.

| Pass mark | Free exam | Reading exam |
|---|---|---|
| found | 95 of 100 details, PDF, scan and photo together | 95 of 100 details, in their field, their row and with their own date |
| wrong | no wrong value, unit, row or date accepted | nothing that is not in the document |
| kind | – | right in 95 of 100 documents |

**Every kind passes the free exam** since 2027-01-02
([result](../../../docs/ocr/README.md#2027-01-02-the-free-exam-without-printed-names)).
The reading exam is still open. `TestExam` in `cmd/kindcheck` holds the share each
kind reaches with one document per case; it may only go up. No wrong answer may be
accepted there.

## A case

`cases/<module>/<kind>/<name>.txt`: a head, a line `---`, then the document as it
is printed.

```text
date: 2026-11-30
issuer: Ordination Dr. Erika Beispiel
looks: clean, scan, photo
---
# Infusionspass 2026
Name: Max Mustermann, ausgestellt am 30.11.2026

| Datum | Präparat | Menge |
| [date:12.01.2026] | [preparation:Ferromust] | [amount:200 mg] |
| [date:18.05.2026] | [preparation:Vitamin C] | [amount:7,5 g] |
```

| Head | Meaning |
|---|---|
| `date` | the date of the document, `YYYY-MM-DD`; empty if it has none, for example if every row has its own. It has to be printed too |
| `issuer` | who wrote it, as printed; may be empty |
| `looks` | `clean` (a PDF with its text), `scan` (a PDF with a tilted grey picture), `photo` (a JPEG from the side), `note` (typed or dictated text; no tables) |
| `print` | `ruled` (tables with lines; if the key is missing), `dotted` (a dotted line right below every row, as forms have it), `leaders` (dots from a cell to the number in the next one, ending right at it), `italics` (as `ruled`, the marked details in bold italics and the unit behind them upright) |
| `now` | for a note: the day it is entered, if it is not `date` ("gestern") |

| Mark | Meaning |
|---|---|
| `[amount:200 mg]` | a field of the kind. The last word of a number is its unit |
| `[pulse:68\|/min]` | the unit is known but not printed here, for example because it stands in the heading |
| `[result:kein Riss=ohne Riss]` | another right way to write it; the printed one comes first |
| `[date:12.01.2026]` | the own date of the details in this row or line; `12.01.` has the year of the document |
| `[name:Ferritin] [value:14 µg/l]` | a value without a field, with the name that is printed before it. A lab report has only these |
| `[context:Harn=urine]` | a title, and the `id` of the context of the module (`contexts` in `area.json`) that it gives the values without a field below it, until the next such mark. Not in a table |

- A line that begins with `# ` is a title, one between two `|` a row of a table.
  Square brackets are only for marks.
- A table that is too wide for the page goes on in the next line in the cells of its
  widest column, a little closer than the next row, as practices print their lists
  (`infusion/list.txt`).
- **What belongs together:** the details in one row of a list. A table is a list if
  one of its rows has two marks or more. A table with one mark per row is a form;
  its details have no row, and neither do several details in a line of text.
- **A column per day:** a table whose first row has several `[date:…]` and no detail. Each
  is the own date of the details below it, and they belong together
  (`measurement/days.txt`).
- Mark everything that has to be read, also what is hard.
- A mistake names the file and the line: `cases/health/infusion/card.txt, line 9:
  "amuont" is no field of infusion`.

## The free exam

```sh
go run ./cmd/kindcheck                                  # all kinds
go run ./cmd/kindcheck -kind infusion -look scan -show  # list what is missing or wrong
go run ./cmd/kindcheck -vary 3                          # three more documents of every case
go run ./cmd/kindcheck -second deu_best                 # as the server, with its second language
```

A wrong value is the value of another row or place, one digit misread, the last
digit lost or a lone `g` or `l` read as one more. Counted with them: a detail or a
whole row with the date of another one or with a digit of its date misread, two rows
exchanged, a detail moved into the row below, and a value with the context of another
one of the same name. The right value is asked for with every other unit the check
knows as well; `-show` lists these as `UNIT ACCEPTED`.
`-vary` changes the digits, the size of the print and the tilt: use it after every
change of the check, a single page shows too little.

Many models write the date of the document to every detail that has no own one. The
last line of the exam says how many details are found then; it has to be as many, and
`-show` lists the others.

`infusion/trap.txt` really prints amounts like `7,59 g`, which look like a misread
`7,5 g`. Notes are counted apart: a typed text is compared with itself.

The same text gives the same document on one computer. On another processor single
pixels can differ, so no test compares a document with a stored one.

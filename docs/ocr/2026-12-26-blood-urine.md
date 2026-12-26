# Blood and urine apart

On 2026-12-26 the instruction for reading models got a new question: what
does each value refer to (blood, urine, another specimen, or the document
does not say)? The backend puts the answer behind the name,
`Kreatinin (Urin)`. This run measures whether the answers are right, and
whether the values are still read as well as before. One run with
`gemini-3.1-flash-lite`, 8 calls, none repeated. Run the commands below from
`backend/`.

## Reports with blood and urine

The [synthetic fixtures](../../backend/testdata/readcheck-material/) are
those of [2026-12-16](2026-12-16-material.md).

```sh
go run ./cmd/readcheck -dir testdata/readcheck-material \
  -models gemini-3.1-flash-lite -pair= -series -out <file>
```

| Model | Document | correct | wrong value | other unit | missing | additional | wrong mark | wrong context | Date | Time |
|---|---|---|---|---|---|---|---|---|---|---|
| gemini-3.1-flash-lite | blood_report_2026-10-20.pdf | 5/5 | 0 | 0 | 0 | 0 | 0 | 0 | ok | 2 s |
| gemini-3.1-flash-lite | material_mixed_2026-11-03.pdf | 11/11 | 0 | 0 | 0 | 0 | 0 | 0 | ok | 3 s |
| gemini-3.1-flash-lite | urine_report_2026-11-17.pdf | 9/9 | 0 | 0 | 0 | 0 | 0 | 0 | ok | 3 s |

All 15 urine values were read as urine and all 10 blood values as blood.
The blood report does not name its material, so "blood" and "the document
does not say" would both count as right there. **No series holds blood and
urine together**; on 2026-12-16 five did.

### gemini-3.1-flash-lite

Extracted fact names [context]

- blood_report_2026-10-20.pdf: Kreatinin [blood], Glukose [blood], Natrium [blood], Kalium [blood], Albumin [blood]
- material_mixed_2026-11-03.pdf: Kreatinin [blood], Glukose [blood], Natrium [blood], Kalium [blood], Gesamteiweiß [blood], Kreatinin (Urin) [urine], Glukose (Urin) [urine], Natrium (Urin) [urine], Kalium (Urin) [urine], Albumin (Urin) [urine], Albumin/Kreatinin-Quotient (Urin) [urine]
- urine_report_2026-11-17.pdf: Kreatinin (Urin) [urine], Glukose (Urin) [urine], Natrium (Urin) [urine], Kalium (Urin) [urine], Albumin (Urin) [urine], pH (Urin) [urine], Eiweiß (Urin) [urine], Nitrit (Urin) [urine], Leukozyten (Urin) [urine]

**Albumin (Urin)** · unit mg/l · key ~albumin (urin)|mg/l (multiple files)

- material_mixed_2026-11-03.pdf · 2026-11-03 · 18 mg/l
- urine_report_2026-11-17.pdf · 2026-11-17 · 24 mg/l

**Glukose** · unit mg/dl · key =glucose|mg/dl (multiple files)

- blood_report_2026-10-20.pdf · 2026-10-20 · 92 mg/dl
- material_mixed_2026-11-03.pdf · 2026-11-03 · 94 mg/dl

**Glukose (Urin)** · unit mg/dl · key ~glukose (urin)|mg/dl (multiple files)

- material_mixed_2026-11-03.pdf · 2026-11-03 · 12 mg/dl
- urine_report_2026-11-17.pdf · 2026-11-17 · 9 mg/dl

**Kalium** · unit mmol/l · key =potassium|mmol/l (multiple files)

- blood_report_2026-10-20.pdf · 2026-10-20 · 4,1 mmol/l
- material_mixed_2026-11-03.pdf · 2026-11-03 · 4,3 mmol/l

**Kalium (Urin)** · unit mmol/l · key ~kalium (urin)|mmol/l (multiple files)

- material_mixed_2026-11-03.pdf · 2026-11-03 · 45 mmol/l
- urine_report_2026-11-17.pdf · 2026-11-17 · 40 mmol/l

**Kreatinin** · unit mg/dl · key =creatinine|mg/dl (multiple files)

- blood_report_2026-10-20.pdf · 2026-10-20 · 0,95 mg/dl
- material_mixed_2026-11-03.pdf · 2026-11-03 · 0,92 mg/dl

**Kreatinin (Urin)** · unit mg/dl · key ~kreatinin (urin)|mg/dl (multiple files)

- material_mixed_2026-11-03.pdf · 2026-11-03 · 98 mg/dl
- urine_report_2026-11-17.pdf · 2026-11-17 · 110 mg/dl

**Natrium** · unit mmol/l · key =sodium|mmol/l (multiple files)

- blood_report_2026-10-20.pdf · 2026-10-20 · 140 mmol/l
- material_mixed_2026-11-03.pdf · 2026-11-03 · 139 mmol/l

**Natrium (Urin)** · unit mmol/l · key ~natrium (urin)|mmol/l (multiple files)

- material_mixed_2026-11-03.pdf · 2026-11-03 · 120 mmol/l
- urine_report_2026-11-17.pdf · 2026-11-17 · 95 mmol/l

## Large lab report

A PDF with 52 values and four photos of its first page, the files of
[2026-12-12](2026-12-12-claude-values.md). They do not name the material
either.

```sh
go run ./cmd/readcheck -models gemini-3.1-flash-lite -pair= -out <file>
```

| Model | Document | correct | wrong value | other unit | missing | additional | wrong mark | wrong context | Date | Time |
|---|---|---|---|---|---|---|---|---|---|---|
| gemini-3.1-flash-lite | large_lab_report_2026-10-14.pdf | 51/52 | 1 | 0 | 0 | 0 | 0 | 0 | ok | 11 s |
| gemini-3.1-flash-lite | large_lab_report_2026-10-14_p1_blurry.jpg | 39/40 | 0 | 1 | 0 | 0 | 0 | 0 | ok | 7 s |
| gemini-3.1-flash-lite | large_lab_report_2026-10-14_p1_dim.jpg | 39/40 | 0 | 1 | 0 | 0 | 0 | 0 | ok | 6 s |
| gemini-3.1-flash-lite | large_lab_report_2026-10-14_p1_photo.jpg | 39/40 | 0 | 1 | 0 | 0 | 0 | 0 | ok | 9 s |
| gemini-3.1-flash-lite | large_lab_report_2026-10-14_p1_tilted.jpg | 40/40 | 0 | 0 | 0 | 0 | 0 | 0 | ok | 9 s |

The one wrong value is the CRP of the PDF: the model read `< 0,5`, exactly
as the PDF prints it, and the truth file has `<0,5`; `readcheck` counts such
a reading as right since the change "a space after < or > is no other
value". The other unit on three photos is that of Cystatin C (`mg/dl` for
the printed `mg/l`). On 2026-12-12 Flash-Lite had 52, 39, 39, 39 and 40
values right, counted with a comparison that ignored spaces.

## Not measured

- Text imports, which get the same question.
- The second reading model (Claude), which gets the same instruction.
- Reports with an earlier result in a column of its own.

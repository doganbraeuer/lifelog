# These synthetic reports test whether the reader says for every value if it is
# from blood or from urine, so that /series can tell them apart.
#   python3 generate_material.py <outdir>
# Writes three PDFs and their .truth.json (names as printed). A section is its
# heading, the context of its values ("" if the report does not say) and rows.
import json, os, sys
from reportlab.lib.pagesizes import A4
from reportlab.pdfgen import canvas
from reportlab.pdfbase import pdfmetrics
from reportlab.pdfbase.ttfonts import TTFont
pdfmetrics.registerFont(TTFont("DV", "/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf"))
pdfmetrics.registerFont(TTFont("DVB", "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf"))

# Report 1: one lab report with a serum and a urine section.
MIXED = ("material_mixed_2026-11-03", "03.11.2026", "2026-11-03", "Befund", [
 ("Serum", "blood", [
  ("Kreatinin","0,92","H","0,50 - 0,90","mg/dl"),
  ("Glukose","94","","70 - 100","mg/dl"),
  ("Natrium","139","","135 - 145","mmol/l"),
  ("Kalium","4,3","","3,5 - 5,1","mmol/l"),
  ("Gesamteiweiß","7,1","","6,4 - 8,3","g/dl"),
 ]),
 ("Harn (Spontanurin)", "urine", [
  ("Kreatinin","98","","20 - 300","mg/dl"),
  ("Glukose","12","","< 15","mg/dl"),
  ("Natrium","120","","54 - 190","mmol/l"),
  ("Kalium","45","","20 - 80","mmol/l"),
  ("Albumin","18","","< 20","mg/l"),
  ("Albumin/Kreatinin-Quotient","18","","< 30","mg/g"),
 ]),
])

# Report 2: a blood report alone, the same names as the serum section. Like
# most of them it does not say that the values are from blood.
BLOOD = ("blood_report_2026-10-20", "20.10.2026", "2026-10-20", "Laborbefund", [
 ("Klinische Chemie", "", [
  ("Kreatinin","0,95","H","0,50 - 0,90","mg/dl"),
  ("Glukose","92","","70 - 100","mg/dl"),
  ("Natrium","140","","135 - 145","mmol/l"),
  ("Kalium","4,1","","3,5 - 5,1","mmol/l"),
  ("Albumin","4,4","","3,5 - 5,2","g/dl"),
 ]),
])

# Report 3: a urine report alone; the material is only in the title and the
# "Material" line, the rows carry bare names.
URINE = ("urine_report_2026-11-17", "17.11.2026", "2026-11-17", "Urinbefund", [
 ("Material: Spontanurin", "urine", [
  ("Kreatinin","110","","20 - 300","mg/dl"),
  ("Glukose","9","","< 15","mg/dl"),
  ("Natrium","95","","54 - 190","mmol/l"),
  ("Kalium","40","","20 - 80","mmol/l"),
  ("Albumin","24","H","< 20","mg/l"),
 ]),
 ("Urinstatus (Teststreifen)", "urine", [
  ("pH","6,0","","5,0 - 7,5",""),
  ("Eiweiß","negativ","","negativ",""),
  ("Nitrit","negativ","","negativ",""),
  ("Leukozyten","+","","negativ",""),
 ]),
])

def draw(path, date, title, sections):
    c = canvas.Canvas(path, pagesize=A4)
    W, H = A4
    cols = [50, 260, 330, 370, 480]
    c.setFont("DVB", 14); c.drawString(50, H-50, "Labor Muster GmbH")
    c.setFont("DV", 9)
    c.drawString(50, H-64, "Musterstraße 1, 5020 Salzburg · Tel. 0662 000000")
    c.setFont("DVB", 12); c.drawString(50, H-88, title)
    c.setFont("DV", 9)
    c.drawString(50, H-104, "Patient: Max Mustermann, geb. 01.01.1990")
    c.drawString(330, H-104, "Befunddatum: " + date)
    c.setFont("DVB", 9)
    y = H-130
    for x, t in zip(cols, ["Parameter","Ergebnis","Kennz.","Referenzbereich","Einheit"]):
        c.drawString(x, y, t)
    c.line(50, y-4, W-50, y-4)
    y -= 18
    for sec, _, rows in sections:
        c.setFont("DVB", 10); c.drawString(50, y, sec); y -= 15
        c.setFont("DV", 9)
        for n, v, f, r, u in rows:
            for x, t in zip(cols, [n, v, f, r, u]):
                c.drawString(x, y, t)
            y -= 13
        y -= 6
    c.setFont("DV", 8)
    c.drawString(50, 60, "H = über, L = unter dem Referenzbereich. Validiert: Dr. Hans Muster, Facharzt für Labormedizin.")
    c.drawString(W-110, 40, "Seite 1 von 1")
    c.save()

out = sys.argv[1] if len(sys.argv) > 1 else "."
for name, date, iso, title, sections in (MIXED, BLOOD, URINE):
    draw(os.path.join(out, name + ".pdf"), date, title, sections)
    facts = [{"name": n, "value": v.replace(" ", ""), "unit": u, "flag": f, "context": context}
             for _, context, rows in sections for n, v, f, r, u in rows]
    json.dump({"documentDate": iso, "issuer": "Labor Muster GmbH", "facts": facts},
              open(os.path.join(out, name + ".truth.json"), "w"), ensure_ascii=False, indent=1)
    print(name, len(facts), "values")

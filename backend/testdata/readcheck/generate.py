# Synthetic large lab report (no real data) for the model comparison (plan F5).
import json, sys
from reportlab.lib.pagesizes import A4
from reportlab.pdfgen import canvas
from reportlab.pdfbase import pdfmetrics
from reportlab.pdfbase.ttfonts import TTFont
pdfmetrics.registerFont(TTFont("DV", "/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf"))
pdfmetrics.registerFont(TTFont("DVB", "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf"))

S = [
 ("Blutbild", [
  ("Leukozyten","11,2","H","4,0 - 10,0","G/l"),
  ("Erythrozyten","4,8","","4,0 - 5,2","T/l"),
  ("Hämoglobin","17,2","H","12,0 - 16,0","g/dl"),
  ("Hämatokrit","42","","36 - 46","%"),
  ("MCV","88","","80 - 96","fl"),
  ("MCH","29,5","","27 - 33","pg"),
  ("MCHC","33,6","","32 - 36","g/dl"),
  ("RDW","13,1","","11,5 - 14,5","%"),
  ("Thrombozyten","245","","150 - 400","G/l"),
  ("MPV","10,4","","7,5 - 11,5","fl"),
 ]),
 ("Differentialblutbild", [
  ("Neutrophile","68","","40 - 75","%"),
  ("Lymphozyten","22","","20 - 45","%"),
  ("Monozyten","7","","2 - 10","%"),
  ("Eosinophile","2","","1 - 5","%"),
  ("Basophile","1","","0 - 1","%"),
 ]),
 ("Elektrolyte", [
  ("Natrium","139","","135 - 145","mmol/l"),
  ("Kalium","5,4","H","3,5 - 5,1","mmol/l"),
  ("Chlorid","101","","98 - 107","mmol/l"),
  ("Calcium","2,31","","2,15 - 2,55","mmol/l"),
  ("Magnesium","0,71","L","0,75 - 1,05","mmol/l"),
  ("Phosphat","1,12","","0,81 - 1,45","mmol/l"),
 ]),
 ("Niere", [
  ("Kreatinin","0,92","H","0,50 - 0,90","mg/dl"),
  ("Harnstoff","31","","17 - 43","mg/dl"),
  ("Harnsäure","6,1","H","2,4 - 5,7","mg/dl"),
  ("Cystatin C","0,84","","0,61 - 0,95","mg/l"),
 ]),
 ("Leber und Pankreas", [
  ("GOT","24","","< 35","U/l"),
  ("GPT","41","H","< 35","U/l"),
  ("Gamma-GT","18","","< 40","U/l"),
  ("Alkalische Phosphatase","72","","35 - 105","U/l"),
  ("Bilirubin gesamt","0,8","","< 1,2","mg/dl"),
  ("LDH","182","","< 247","U/l"),
  ("Lipase","38","","13 - 60","U/l"),
  ("Albumin","4,4","","3,5 - 5,2","g/dl"),
  ("Gesamteiweiß","7,1","","6,4 - 8,3","g/dl"),
 ]),
 ("Fettstoffwechsel und Zucker", [
  ("Cholesterin","212","H","< 200","mg/dl"),
  ("HDL-Cholesterin","58","","> 45","mg/dl"),
  ("LDL-Cholesterin","131","H","< 130","mg/dl"),
  ("Triglyzeride","98","","< 150","mg/dl"),
  ("Glukose","94","","70 - 100","mg/dl"),
  ("HbA1c","5,4","","4,0 - 6,0","%"),
 ]),
 ("Eisen und Vitamine", [
  ("Eisen","52","L","60 - 160","µg/dl"),
  ("Ferritin","12","L","15 - 150","ng/ml"),
  ("Transferrin","3,41","","2,00 - 3,60","g/l"),
  ("Transferrinsättigung","11","L","16 - 45","%"),
  ("Vitamin B12","312","","197 - 771","pg/ml"),
  ("Folsäure","6,2","","3,9 - 26,8","ng/ml"),
  ("Vitamin D (25-OH)","18","L","30 - 100","ng/ml"),
  ("Zink","62","L","70 - 120","µg/dl"),
 ]),
 ("Schilddrüse und Entzündung", [
  ("TSH","2,1","","0,27 - 4,20","mU/l"),
  ("fT4","1,24","","0,93 - 1,70","ng/dl"),
  ("fT3","3,1","","2,0 - 4,4","pg/ml"),
  ("CRP","< 0,5","","< 0,5","mg/dl"),
 ]),
]

def draw(path):
    c = canvas.Canvas(path, pagesize=A4)
    W, H = A4
    cols = [50, 230, 300, 340, 450]
    page = 1
    def header():
        c.setFont("DVB", 14); c.drawString(50, H-50, "Labor Muster GmbH")
        c.setFont("DV", 9)
        c.drawString(50, H-64, "Musterstraße 1, 5020 Salzburg · Tel. 0662 000000")
        c.drawString(50, H-90, "Patient: Max Mustermann, geb. 01.01.1990")
        c.drawString(330, H-90, "Probennummer: 2026-104417")
        c.drawString(50, H-103, "Einsender: Dr. Erika Beispiel, Allgemeinmedizin")
        c.drawString(330, H-103, "Befunddatum: 14.10.2026")
        c.setFont("DVB", 9)
        y = H-130
        for x, t in zip(cols, ["Parameter","Ergebnis","Kennz.","Referenzbereich","Einheit"]):
            c.drawString(x, y, t)
        c.line(50, y-4, W-50, y-4)
        return y-18
    y = header()
    for sec, rows in S:
        if y < 120:
            c.setFont("DV", 8); c.drawString(W-110, 40, f"Seite {page} von 2"); c.showPage(); page += 1; y = header()
        c.setFont("DVB", 10); c.drawString(50, y, sec); y -= 15
        c.setFont("DV", 9)
        for n, v, f, r, u in rows:
            for x, t in zip(cols, [n, v, f, r, u]):
                c.drawString(x, y, t)
            y -= 13
        y -= 6
    c.setFont("DV", 8)
    c.drawString(50, 60, "H = über, L = unter dem Referenzbereich. Validiert: Dr. Hans Muster, Facharzt für Labormedizin.")
    c.drawString(W-110, 40, f"Seite {page} von 2")
    c.save()

draw(sys.argv[1])
facts = [{"name": n, "value": v.replace(" ", ""), "unit": u, "flag": f} for _, rows in S for n, v, f, r, u in rows]
json.dump({"documentDate": "2026-10-14", "issuer": "Labor Muster GmbH", "facts": facts},
          open(sys.argv[2], "w"), ensure_ascii=False, indent=1)
print(len(facts), "values")

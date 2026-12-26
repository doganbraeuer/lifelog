# Synthetic documents and texts of every kind of health entry, each with a
# truth file: the kind, the date, the issuer and the details that have to be
# read (not everything that is printed). cmd/readcheck measures a reading model
# with them.
#   python3 generate_kinds.py <outdir> <handwriting.ttf>
# Everything is invented. The handwriting font is Caveat (SIL Open Font
# License, npm package @fontsource/caveat, converted from woff2 to ttf).
#
# A detail is (field, value, unit[, date]). The value holds the words that must
# be read, as printed; there may be others between them. " | " separates other
# right ways to write the same, the printed one first. The date is there if the
# document gives the detail a date of its own; a document of which every row
# has its own date has no documentDate. The field says what the detail is, for
# the reader of a report ("lab" for a laboratory value, "" if nothing fits).
import json, os, subprocess, sys, tempfile
import cv2, numpy as np
from reportlab.lib.pagesizes import A4, A5, landscape
from reportlab.pdfbase import pdfmetrics
from reportlab.pdfbase.ttfonts import TTFont
from reportlab.pdfgen import canvas

OUT, HAND = sys.argv[1], sys.argv[2]
pdfmetrics.registerFont(TTFont("DV", "/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf"))
pdfmetrics.registerFont(TTFont("DVB", "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf"))
pdfmetrics.registerFont(TTFont("HAND", HAND))
PATIENT = "Max Mustermann, geb. 01.01.1990"
NOTE = "TESTDOKUMENT – alle Angaben sind erfunden (synthetische Daten)."


def truth(name, kind, date, issuer, details, now=""):
    t = {"kind": kind, "documentDate": date, "issuer": issuer}
    if now:
        t["now"] = now  # a text is read as entered on this day
    t["details"] = []
    for d in details:
        e = {"field": d[0], "value": d[1], "unit": d[2]}
        if len(d) > 3:
            e["date"] = d[3]
        t["details"].append(e)
    with open(os.path.join(OUT, name + ".truth.json"), "w", encoding="utf-8") as f:
        json.dump(t, f, ensure_ascii=False, indent=1)
        f.write("\n")


class Page:
    """One page, written from the top down."""

    def __init__(self, path, size=A4, left=50):
        self.c = canvas.Canvas(path, pagesize=size, invariant=1)
        self.w, self.h = size
        self.left, self.y = left, size[1] - 50

    def line(self, text, font="DV", size=10, x=None, gap=None):
        self.c.setFont(font, size)
        self.c.drawString(self.left if x is None else x, self.y, text)
        self.y -= gap if gap is not None else size * 1.5

    def lines(self, *texts, **kw):
        for t in texts:
            self.line(t, **kw)

    def head(self, name, *rest):
        self.line(name, "DVB", 14, gap=18)
        self.lines(*rest, size=9)
        self.c.line(self.left, self.y + 4, self.w - self.left, self.y + 4)
        self.y -= 16

    def pairs(self, rows, x, font="DV", size=10, gap=17):
        for k, v in rows:
            self.c.setFont("DVB", 9)
            self.c.drawString(self.left, self.y, k)
            self.c.setFont(font, size)
            self.c.drawString(x, self.y, v)
            self.y -= gap

    def table(self, cols, head, rows, font="DV", size=9, gap=18):
        """Ruled table; cols are the left edges, the last one the right edge."""
        top = self.y + 12
        self.c.setFont("DVB", 8)
        for x, t in zip(cols, head):
            self.c.drawString(x + 4, self.y, t)
        self.y -= gap
        for row in rows:
            self.c.line(cols[0], self.y + gap - 6, cols[-1], self.y + gap - 6)
            self.c.setFont(font, size)
            for x, t in zip(cols, row):
                self.c.drawString(x + 4, self.y, t)
            self.y -= gap
        bottom = self.y + gap - 6
        for x in cols:
            self.c.line(x, top, x, bottom)
        self.c.line(cols[0], top, cols[-1], top)
        self.c.line(cols[0], bottom, cols[-1], bottom)
        self.y -= 10

    def save(self):
        self.c.setFont("DV", 7)
        self.c.drawString(self.left, 28, NOTE)
        self.c.save()


def photo(pdf, jpg, seed, angle, dark):
    """The page photographed on a table: turned, seen from the side, with a
    shadow, noise and JPEG compression."""
    with tempfile.TemporaryDirectory() as tmp:
        subprocess.run(["pdftoppm", "-r", "170", "-png", "-singlefile", pdf, tmp + "/p"], check=True)
        page = cv2.imread(tmp + "/p.png")
    rng = np.random.default_rng(seed)
    h, w = page.shape[:2]
    m = int(0.07 * max(w, h))
    W, H = w + 2 * m, h + 2 * m
    table = np.full((H, W, 3), (92, 118, 146), np.uint8)
    grain = cv2.resize(rng.integers(-14, 15, (H, 6), np.int16).astype(np.float32), (W, H))
    table = np.clip(table + grain[..., None], 0, 255).astype(np.uint8)
    src = np.float32([[0, 0], [w, 0], [w, h], [0, h]])
    d = 0.018 * w
    dst = src + m + np.float32([[d, 0], [-d * 0.4, d * 0.7], [0, 0], [0, -d * 0.5]])
    turn = cv2.getRotationMatrix2D((W / 2, H / 2), angle, 1)
    M = np.vstack([turn, [0, 0, 1]]) @ cv2.getPerspectiveTransform(src, dst.astype(np.float32))
    img = cv2.warpPerspective(page, M, (W, H), dst=table, flags=cv2.INTER_AREA, borderMode=cv2.BORDER_TRANSPARENT)
    yy, xx = np.mgrid[0:H, 0:W].astype(np.float32)
    light = 1 - dark * np.clip((xx / W + yy / H - 0.7) / 1.3, 0, 1)
    img = img * light[..., None] * np.float32([0.93, 0.98, 1.0]) + rng.normal(0, 3.5, img.shape)
    img = cv2.GaussianBlur(np.clip(img, 0, 255).astype(np.uint8), (3, 3), 0)
    cv2.imwrite(jpg, img, [cv2.IMWRITE_JPEG_QUALITY, 80])


def out(name):
    return os.path.join(OUT, name)


# ---------------------------------------------------------------- infusion

def infusion_record():
    n = "infusion_record_2026-11-05"
    p = Page(out(n + ".pdf"))
    p.head("Dr. Erika Beispiel", "Allgemeinmedizin", "Hauptplatz 12, 5000 Beispielstadt")
    p.line("INFUSIONSPROTOKOLL", "DVB", 13, gap=26)
    p.pairs([("Patient", PATIENT), ("Datum", "05.11.2026"), ("Beginn / Ende", "10:15 – 10:50 Uhr")], 190)
    p.y -= 8
    p.pairs([("Präparat", "Ferromust i.v."), ("Dosis", "500 mg"), ("Trägerlösung", "NaCl 0,9 %, 250 ml"),
             ("Zugang", "linker Unterarm"), ("Ort", "Ordination, Infusionsraum 2")], 190)
    p.y -= 8
    p.table([50, 190, 300, 400], ["", "vorher", "nachher"],
            [("Blutdruck (mmHg)", "118/76", "121/78"), ("Puls (/min)", "68", "72")])
    p.pairs([("Verträglichkeit", "gut, keine Reaktion"), ("Nächste Infusion", "19.11.2026")], 190)
    p.y -= 20
    p.line("Durchgeführt von: DGKP Anna Test")
    p.save()
    truth(n, "infusion", "2026-11-05", "Dr. Erika Beispiel", [
        ("preparation", "Ferromust", ""), ("amount", "500", "mg"), ("place", "Ordination", ""),
        ("next", "19.11.2026", ""),
        ("blood_pressure", "118/76", "mmHg"), ("blood_pressure", "121/78", "mmHg"),
        ("pulse", "68", "/min"), ("pulse", "72", "/min")])


def infusion_card():
    n = "infusion_card_2026_photo"
    rows = [("12.01.2026", "Ferromust", "200 mg"), ("26.01.2026", "Ferromust", "200 mg"),
            ("09.03.2026", "Ferromust", "500 mg"), ("18.05.2026", "Vitamin C", "7,5 g"),
            ("07.09.2026", "Ferromust", "500 mg"), ("03.11.2026", "Vitamin C", "15 g")]
    with tempfile.TemporaryDirectory() as tmp:
        p = Page(tmp + "/p.pdf", landscape(A5), 36)
        p.y = p.h - 40
        p.line("Infusionspass 2026", "DVB", 15, gap=20)
        p.line("Ordination Dr. Erika Beispiel, Hauptplatz 12, 5000 Beispielstadt", size=9, gap=22)
        p.c.setFont("DVB", 9)
        p.c.drawString(p.left, p.y, "Name:")
        p.line(PATIENT, "HAND", 17, x=80, gap=26)
        p.table([36, 140, 300, 400, 559], ["Datum", "Präparat", "Menge", "Unterschrift"],
                [(d, m, a, "E. Beispiel") for d, m, a in rows], font="HAND", size=18, gap=25)
        p.save()
        photo(tmp + "/p.pdf", out(n + ".jpg"), 3, 1.3, 0.35)
    details = []
    for d, m, a in rows:
        v, u = a.split()
        details += [("preparation", m, "", d), ("amount", v, u, d)]
    truth(n, "infusion", "", "Dr. Erika Beispiel", details)


# ------------------------------------------------------------- vaccination

def vaccination_two():
    n = "vaccination_two_2026-10-08"
    p = Page(out(n + ".pdf"))
    p.head("Impfstelle Beispielstadt", "Gesundheitsamt Beispielstadt", "Rathausplatz 1, 5000 Beispielstadt")
    p.line("IMPFBESTÄTIGUNG", "DVB", 13, gap=26)
    p.pairs([("Datum", "08.10.2026"), ("Patient", PATIENT)], 170)
    p.y -= 8
    p.table([50, 200, 330, 420, 545], ["Impfung gegen", "Impfstoff", "Charge", "Nächste Impfung"],
            [("Influenza", "Fluvamust 2026/27", "K7712", "Herbst 2027"),
             ("Tetanus, Diphtherie", "Tetamust Erw.", "TD0458", "10/2036")])
    p.line("Verabreicht: linker Oberarm (Influenza), rechter Oberarm (Tetanus, Diphtherie)", size=9)
    p.y -= 14
    p.line("Impfende Ärztin: Dr. Lisa Muster")
    p.save()
    truth(n, "vaccination", "2026-10-08", "Impfstelle Beispielstadt", [
        ("against", "Influenza", ""), ("vaccine", "Fluvamust", ""), ("batch", "K7712", ""), ("next", "Herbst 2027", ""),
        ("against", "Tetanus", ""), ("against", "Diphtherie", ""), ("vaccine", "Tetamust", ""), ("batch", "TD0458", ""), ("next", "10/2036", "")])


def vaccination_page():
    n = "vaccination_page_photo"
    rows = [("14.03.2019", "FSME", "Zeckomust", "AB4410"), ("16.04.2019", "FSME", "Zeckomust", "AB4482"),
            ("21.11.2023", "Influenza", "Fluvamust", "H2093"), ("10.06.2026", "FSME", "Zeckomust", "CE1207")]
    with tempfile.TemporaryDirectory() as tmp:
        p = Page(tmp + "/p.pdf", landscape(A5), 36)
        p.y = p.h - 40
        p.line("Impfpass", "DVB", 15, gap=22)
        p.c.setFont("DVB", 9)
        p.c.drawString(p.left, p.y, "Name:")
        p.line(PATIENT, "HAND", 17, x=80, gap=28)
        p.table([36, 130, 235, 345, 435, 559], ["Datum", "Impfung gegen", "Impfstoff", "Charge", "Arzt"],
                [r + ("Dr. L. Muster",) for r in rows], font="HAND", size=18, gap=27)
        p.save()
        photo(tmp + "/p.pdf", out(n + ".jpg"), 4, -1.6, 0.3)
    details = []
    for d, a, v, b in rows:
        details += [("against", a, "", d), ("vaccine", v, "", d), ("batch", b, "", d)]
    truth(n, "vaccination", "", "", details)


# ------------------------------------------------------------ prescription

PLAN = [("Musterol 400 mg", "Tabl.", "1", "0", "1", "0", "Schmerzen, nach dem Essen"),
        ("Pressomust 5 mg", "Tabl.", "1", "0", "0", "0", "Blutdruck"),
        ("Tyromust 75 µg", "Tabl.", "1", "0", "0", "0", "Schilddrüse, nüchtern"),
        ("Vitamust D3", "Trpf.", "8", "0", "0", "0", "Vitamin D")]


def medication_plan():
    n = "medication_plan_2026-10-20"
    p = Page(out(n + ".pdf"))
    p.head("Dr. Erika Beispiel", "Allgemeinmedizin", "Hauptplatz 12, 5000 Beispielstadt")
    p.line("MEDIKATIONSPLAN", "DVB", 13, gap=26)
    p.pairs([("Datum", "20.10.2026"), ("Patient", PATIENT)], 130)
    p.y -= 8
    p.table([50, 165, 208, 258, 306, 352, 396, 545],
            ["Medikament", "Form", "morgens", "mittags", "abends", "nachts", "Grund / Hinweis"], PLAN)
    p.save()
    truth(n, "prescription", "2026-10-20", "Dr. Erika Beispiel", [
        ("medicine", "Musterol", ""), ("strength", "400", "mg"), ("intake", "1 0 1 0", ""),
        ("medicine", "Pressomust", ""), ("strength", "5", "mg"), ("intake", "1 0 0 0", ""),
        ("medicine", "Tyromust", ""), ("strength", "75", "µg"), ("intake", "1 0 0 0", ""),
        ("medicine", "Vitamust D3", ""), ("intake", "8 0 0 0", "")])


def prescription_photo():
    n = "prescription_2026-11-09_photo"
    with tempfile.TemporaryDirectory() as tmp:
        p = Page(tmp + "/p.pdf", A5, 36)
        p.y = p.h - 40
        p.head("Dr. Thomas Probe", "Facharzt für Orthopädie", "Flussgasse 3, 5000 Beispielstadt")
        p.line("Rezept", "DVB", 13, gap=24)
        p.pairs([("Datum:", "09.11.2026"), ("Für:", PATIENT)], 90, font="HAND", size=17, gap=24)
        p.y -= 14
        p.line("Rp.", "DVB", 12, gap=30)
        for t in ("Musterol 600 mg Tabl.", "1 Packung zu 30 Stück", "S: 1-0-1 nach dem Essen, max. 10 Tage"):
            p.line(t, "HAND", 20, x=60, gap=30)
        p.y -= 50
        p.line("Dr. T. Probe", "HAND", 22, x=250)
        p.save()
        photo(tmp + "/p.pdf", out(n + ".jpg"), 5, 2.0, 0.4)
    truth(n, "prescription", "2026-11-09", "Dr. Thomas Probe", [
        ("medicine", "Musterol", ""), ("strength", "600", "mg"), ("pack", "30", "Stück"), ("intake", "1 0 1", "")])


# ----------------------------------------------------------- doctor letter

def doctor_letter():
    n = "doctor_letter_2026-09-17"
    path = out(n + ".pdf")
    p = Page(path)
    p.head("Innere Medizin am Park", "Dr. Jonas Muster, Facharzt für Innere Medizin", "Am Park 2, 5000 Beispielstadt")
    p.lines("An: Dr. Erika Beispiel, Allgemeinmedizin", "", "Beispielstadt, 17.09.2026", "",
            "Betreff: " + PATIENT, "", "Sehr geehrte Frau Kollegin,", "",
            "danke für die Zuweisung von Herrn Mustermann wegen anhaltender Müdigkeit seit", "dem Sommer.", "")
    for head, texts in (
        ("Diagnosen", ("1. Eisenmangel ohne Anämie", "2. Vitamin-D-Mangel")),
        ("Befunde", ("Labor vom 10.09.2026: Ferritin 14 µg/l, Hämoglobin 13,9 g/dl, Vitamin D 17 ng/ml.",
                     "Blutdruck 124/78 mmHg, Puls 66/min. Ultraschall des Bauches ohne Auffälligkeiten.",
                     "Kein Hinweis auf eine Blutung im Magen-Darm-Trakt.")),
        ("Behandlung", ("Zwei Infusionen mit Ferromust zu je 500 mg im Abstand von zwei Wochen,",
                        "dazu Vitamust D3, 8 Tropfen täglich.")),
        ("Weiteres Vorgehen", ("Kontrolle von Ferritin und Vitamin D in drei Monaten.",)),
    ):
        p.line(head, "DVB", 10)
        p.lines(*texts)
        p.y -= 8
    p.lines("Mit freundlichen Grüßen", "", "Dr. Jonas Muster")
    p.save()
    details = [
        ("reason", "Müdigkeit", ""), ("result", "Eisenmangel ohne Anämie", ""), ("result", "Vitamin-D-Mangel", ""),
        ("treatment", "Infusionen Ferromust | Infusion Ferromust", ""), ("treatment", "Vitamust D3", ""), ("next", "drei | 3", "Monaten | Monate"),
        ("lab", "Ferritin 14", "µg/l", "10.09.2026"), ("lab", "Hämoglobin 13,9", "g/dl", "10.09.2026"),
        ("lab", "Vitamin D 17", "ng/ml", "10.09.2026"),
        ("blood_pressure", "124/78", "mmHg"), ("pulse", "66", "/min")]
    truth(n, "doctor_letter", "2026-09-17", "Innere Medizin am Park", details)
    photo(path, out(n + "_photo.jpg"), 6, -0.8, 0.35)
    truth(n + "_photo", "doctor_letter", "2026-09-17", "Innere Medizin am Park", details)


# ------------------------------------------------------------- examination

def examination_mri():
    n = "examination_mri_2026-08-21"
    p = Page(out(n + ".pdf"))
    p.head("Röntgeninstitut Beispielstadt", "Dr. Paula Probe, Fachärztin für Radiologie", "Bahnhofstraße 8, 5000 Beispielstadt")
    p.lines("Untersuchung vom 21.08.2026", "Patient: " + PATIENT, "Zuweiser: Dr. Thomas Probe, Orthopädie", "")
    p.line("MRT des rechten Kniegelenks", "DVB", 12, gap=22)
    p.line("Fragestellung", "DVB", 10)
    p.lines("Schmerzen innen nach Verdrehung. Meniskusriss?", "")
    p.line("Befund", "DVB", 10)
    p.lines("Kreuzbänder und Seitenbänder unverletzt. Innenmeniskus mit Signalanhebung im",
            "Hinterhorn, kein durchgehender Riss. Geringer Gelenkerguss. Knorpel altersentsprechend.", "")
    p.line("Ergebnis", "DVB", 10)
    p.lines("Beginnende Degeneration des Innenmeniskus. Kein Meniskusriss. Geringer Erguss.", "", "", "Dr. Paula Probe")
    p.save()
    truth(n, "examination", "2026-08-21", "Röntgeninstitut Beispielstadt", [
        ("what", "MRT", ""), ("part", "rechten Kniegelenks | rechtes Kniegelenk | Kniegelenk rechts", ""),
        ("result", "Degeneration Innenmeniskus", ""), ("result", "Kein Meniskusriss", ""), ("result", "Geringer Erguss | Geringer Gelenkerguss | gering Erguss | gering Gelenkerguss", "")])


# ------------------------------------------------------------- measurement

def measurement_diary():
    n = "measurement_diary_2026-11_photo"
    rows = [("16.11.", "07:10", "128/82", "71"), ("16.11.", "20:30", "134/86", "75"), ("17.11.", "07:05", "126/80", "68"),
            ("17.11.", "21:00", "131/84", "73"), ("18.11.", "07:20", "124/79", "66"), ("18.11.", "20:45", "129/83", "70"),
            ("19.11.", "07:00", "122/78", "64")]
    with tempfile.TemporaryDirectory() as tmp:
        p = Page(tmp + "/p.pdf", A5, 36)
        p.y = p.h - 42
        p.line("Blutdruck-Tagebuch", "DVB", 15, gap=24)
        p.c.setFont("DVB", 9)
        p.c.drawString(p.left, p.y, "Name:")
        p.line("Max Mustermann", "HAND", 18, x=80, gap=24)
        p.c.setFont("DVB", 9)
        p.c.drawString(p.left, p.y, "Monat:")
        p.line("November 2026", "HAND", 18, x=80, gap=30)
        p.table([36, 110, 180, 290, 384], ["Datum", "Uhrzeit", "Blutdruck mmHg", "Puls /min"], rows, font="HAND", size=19, gap=28)
        p.save()
        photo(tmp + "/p.pdf", out(n + ".jpg"), 7, 1.0, 0.3)
    details = []
    for d, _, bp, pulse in rows:
        details += [("blood_pressure", bp, "mmHg", d), ("pulse", pulse, "/min", d)]
    truth(n, "measurement", "", "", details)


# ------------------------------------------------------------------- other

def other_invoice():
    n = "other_invoice_2026-10-30"
    p = Page(out(n + ".pdf"))
    p.head("Orthopädie am Fluss", "Dr. Thomas Probe, Facharzt für Orthopädie", "Flussgasse 3, 5000 Beispielstadt")
    p.line("HONORARNOTE Nr. 2026-0318", "DVB", 13, gap=26)
    p.pairs([("Datum", "30.10.2026"), ("Patient", PATIENT)], 130)
    p.y -= 8
    p.table([50, 130, 420, 545], ["Datum", "Leistung", "Betrag"],
            [("14.10.2026", "Ordination", "EUR 95,00"), ("14.10.2026", "Ultraschall Schulter links", "EUR 60,00")])
    p.line("Gesamtbetrag: EUR 155,00", "DVB", 11, gap=24)
    p.lines("Zahlbar innerhalb von 14 Tagen.", "Bitte bei der Krankenkasse zur Rückerstattung einreichen.")
    p.save()
    truth(n, "other", "2026-10-30", "Orthopädie am Fluss", [("", "155,00", "EUR")])


# ------------------------------------------------------------------- texts

TEXTS = [
    ("text_doctor_visit", "2026-11-12", "doctor_visit", "2026-11-12",
     "Ich war heute bei Dr. Erika Beispiel, weil mir seit drei Wochen die linke Schulter wehtut. Sie sagt, es ist eine "
     "Sehnenentzündung. Ich soll zwei Wochen nicht schwimmen und bekomme sechsmal Physiotherapie. Der nächste Termin ist "
     "am 3. Dezember.",
     [("doctor", "Erika Beispiel", ""), ("reason", "linke Schulter | linken Schulter | Schulter links | Schulterschmerzen links", ""), ("result", "Sehnenentzündung", ""),
      ("treatment", "Physiotherapie", ""), ("next", "3. Dezember | 03.12.2026", "")]),
    ("text_doctor_visit_short", "2026-11-12", "doctor_visit", "2026-11-11",
     "Gestern beim Zahnarzt, alles in Ordnung. In einem halben Jahr wieder.",
     [("doctor", "Zahnarzt | Zahnarztbesuch", ""), ("result", "alles in Ordnung", ""), ("next", "halben | halbes", "Jahr")]),
    ("text_doctor_visit_pressure", "2026-11-18", "doctor_visit", "2026-11-18",
     "Kontrolle bei der Hausärztin heute Vormittag. Blutdruck war 138 zu 88, Puls 74. Sie möchte, dass ich zwei Wochen "
     "lang selber messe, dann komme ich wieder.",
     [("doctor", "Hausärztin", ""), ("reason", "Kontrolle", ""), ("blood_pressure", "138 88", ""), ("pulse", "74", ""),
      ("treatment", "selber messe | selber messen | selbst messen | Selbstmessung", "")]),
    ("text_infusion", "2026-11-05", "infusion", "2026-11-05",
     "Heute hatte ich wieder eine Eiseninfusion, 500 Milligramm, in der Ordination. Hat eine halbe Stunde gedauert, mir "
     "war danach ein bisschen schwindlig. Die nächste ist in zwei Wochen.",
     [("preparation", "Eiseninfusion | Infusion Eisen", ""), ("amount", "500", "Milligramm | mg"), ("place", "Ordination", ""),
      ("symptoms", "schwindlig | Schwindel", ""), ("next", "zwei | 2", "Wochen")]),
    ("text_infusion_typed", "2026-11-20", "infusion", "2026-11-03",
     "03.11.2026 Infusion Vitamin C 7,5 g, Dr. Probe",
     [("preparation", "Vitamin C", ""), ("amount", "7,5", "g")]),
    ("text_vaccination", "2026-10-09", "vaccination", "2026-10-08",
     "Gestern habe ich mich gegen Grippe impfen lassen, in der Apotheke. Der Arm tut noch ein bisschen weh. Nächstes Jahr "
     "im Herbst wieder.",
     [("against", "Grippe | Grippeimpfung", ""), ("symptoms", "Arm weh | Armschmerzen | Schmerzen Arm", ""), ("next", "Nächstes Jahr Herbst | Herbst nächstes Jahr | Herbst 2027", "")]),
    ("text_prescription", "2026-11-09", "prescription", "2026-11-09",
     "Neues Medikament ab heute: Musterol 400 Milligramm, dreimal täglich nach dem Essen, höchstens eine Woche.",
     [("medicine", "Musterol", ""), ("strength", "400", "Milligramm | mg"), ("intake", "dreimal täglich | 3 täglich", "")]),
    ("text_measurement", "2026-11-19", "measurement", "2026-11-19",
     "Heute früh gemessen: 128/82 mmHg, Puls 71, Gewicht 74,5 kg",
     [("blood_pressure", "128/82", "mmHg"), ("pulse", "71", ""), ("weight", "74,5", "kg")]),
    ("text_wellbeing", "2026-11-19", "wellbeing", "2026-11-19",
     "Schlecht geschlafen heute, nur fünf Stunden. Seit dem Aufstehen Kopfweh, und ich bin ziemlich gereizt.",
     [("sleep", "fünf | 5", "Stunden | h"), ("symptoms", "Kopfweh", ""), ("mood", "gereizt | Gereiztheit", "")]),
    ("text_wellbeing_good", "2026-11-22", "wellbeing", "2026-11-21",
     "Gestern war ein guter Tag, acht Stunden geschlafen, am Abend eine Stunde spazieren, keine Schmerzen im Knie.",
     [("sleep", "acht | 8", "Stunden | h"), ("mood", "guter Tag | gut Tag", ""), ("symptoms", "keine Schmerzen Knie | keine Knieschmerzen", "")]),
    ("text_lab_values", "2026-11-23", "lab_report", "2026-11-20",
     "Blutbefund vom 20. November ist da: Ferritin 58, Hämoglobin 14,1, Vitamin D 33.",
     [("lab", "Ferritin 58", ""), ("lab", "Hämoglobin 14,1", ""), ("lab", "Vitamin D 33", "")]),
    ("text_other", "2026-11-23", "other", "2026-11-23",
     "Heute die neue Versichertenkarte bestellt, kommt mit der Post.", []),
]


def texts():
    for name, now, kind, date, text, details in TEXTS:
        with open(out(name + ".txt"), "w", encoding="utf-8") as f:
            f.write(text + "\n")
        truth(name, kind, date, "", details, now)


os.makedirs(OUT, exist_ok=True)
for make in (infusion_record, infusion_card, vaccination_two, vaccination_page, medication_plan, prescription_photo,
             doctor_letter, examination_mri, measurement_diary, other_invoice, texts):
    make()
print(len([f for f in os.listdir(OUT) if f.endswith(".truth.json")]), "documents and texts")

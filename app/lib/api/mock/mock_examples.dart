// The examples of the API (docs/examples/), word for word: the app cannot
// read that folder while it runs. test/api/contract_examples_test.dart
// compares them with the files. Everything in them is invented.

/// docs/examples/kinds_health_de.json
const kindsExampleDe = r'''
{
  "module": "health",
  "kinds": [
    {
      "id": "doctor_letter",
      "name": "Arztbrief",
      "icon": "letter",
      "fields": [
        { "id": "reason", "name": "Grund", "type": "text", "units": [], "chart": false },
        { "id": "result", "name": "Ergebnis", "type": "text", "units": [], "chart": false },
        { "id": "treatment", "name": "Behandlung", "type": "text", "units": [], "chart": false },
        { "id": "next", "name": "Nächster Termin", "type": "date", "units": [], "chart": false }
      ]
    },
    { "id": "lab_report", "name": "Laborbefund", "icon": "lab", "fields": [] },
    {
      "id": "prescription",
      "name": "Rezept",
      "icon": "pill",
      "fields": [
        { "id": "medicine", "name": "Medikament", "type": "text", "units": [], "chart": false },
        { "id": "strength", "name": "Stärke", "type": "number", "units": ["mg", "µg", "ml"], "chart": false },
        { "id": "intake", "name": "Einnahme", "type": "text", "units": [], "chart": false },
        { "id": "pack", "name": "Packung", "type": "number", "units": [], "chart": false }
      ]
    },
    {
      "id": "doctor_visit",
      "name": "Arztbesuch",
      "icon": "visit",
      "fields": [
        { "id": "reason", "name": "Grund", "type": "text", "units": [], "chart": false },
        { "id": "result", "name": "Ergebnis", "type": "text", "units": [], "chart": false },
        { "id": "treatment", "name": "Behandlung", "type": "text", "units": [], "chart": false },
        { "id": "next", "name": "Nächster Termin", "type": "date", "units": [], "chart": false }
      ]
    },
    {
      "id": "infusion",
      "name": "Infusion",
      "icon": "drip",
      "fields": [
        { "id": "preparation", "name": "Präparat", "type": "text", "units": [], "chart": false },
        { "id": "amount", "name": "Menge", "type": "number", "units": ["mg", "g", "ml"], "chart": true },
        { "id": "place", "name": "Ort", "type": "text", "units": [], "chart": false },
        { "id": "symptoms", "name": "Beschwerden", "type": "text", "units": [], "chart": false },
        { "id": "next", "name": "Nächster Termin", "type": "date", "units": [], "chart": false }
      ]
    },
    {
      "id": "vaccination",
      "name": "Impfung",
      "icon": "syringe",
      "fields": [
        { "id": "against", "name": "Impfung gegen", "type": "text", "units": [], "chart": false },
        { "id": "vaccine", "name": "Impfstoff", "type": "text", "units": [], "chart": false },
        { "id": "batch", "name": "Charge", "type": "text", "units": [], "chart": false },
        { "id": "symptoms", "name": "Beschwerden", "type": "text", "units": [], "chart": false },
        { "id": "next", "name": "Nächster Termin", "type": "date", "units": [], "chart": false }
      ]
    },
    {
      "id": "measurement",
      "name": "Messwerte",
      "icon": "gauge",
      "fields": [
        { "id": "blood_pressure", "name": "Blutdruck", "type": "number", "units": ["mmHg"], "chart": true },
        { "id": "pulse", "name": "Puls", "type": "number", "units": ["/min"], "chart": true },
        { "id": "weight", "name": "Gewicht", "type": "number", "units": ["kg"], "chart": true }
      ]
    },
    {
      "id": "wellbeing",
      "name": "Befinden",
      "icon": "mood",
      "fields": [
        { "id": "sleep", "name": "Schlaf", "type": "number", "units": ["h"], "chart": true },
        { "id": "mood", "name": "Stimmung", "type": "text", "units": [], "chart": false },
        { "id": "symptoms", "name": "Beschwerden", "type": "text", "units": [], "chart": false }
      ]
    },
    {
      "id": "examination",
      "name": "Untersuchung",
      "icon": "scan",
      "fields": [
        { "id": "what", "name": "Art", "type": "text", "units": [], "chart": false },
        { "id": "part", "name": "Körperteil", "type": "text", "units": [], "chart": false },
        { "id": "result", "name": "Ergebnis", "type": "text", "units": [], "chart": false }
      ]
    },
    { "id": "other", "name": "Sonstiges", "icon": "file", "fields": [] }
  ],
  "contexts": [
    { "id": "blood", "name": "Blut" },
    { "id": "urine", "name": "Urin" },
    { "id": "other", "name": "anderes Material" }
  ]
}
''';

/// docs/examples/kinds_health_en.json
const kindsExampleEn = r'''
{
  "module": "health",
  "kinds": [
    {
      "id": "doctor_letter",
      "name": "Doctor's letter",
      "icon": "letter",
      "fields": [
        { "id": "reason", "name": "Reason", "type": "text", "units": [], "chart": false },
        { "id": "result", "name": "Result", "type": "text", "units": [], "chart": false },
        { "id": "treatment", "name": "Treatment", "type": "text", "units": [], "chart": false },
        { "id": "next", "name": "Next appointment", "type": "date", "units": [], "chart": false }
      ]
    },
    { "id": "lab_report", "name": "Lab report", "icon": "lab", "fields": [] },
    {
      "id": "prescription",
      "name": "Prescription",
      "icon": "pill",
      "fields": [
        { "id": "medicine", "name": "Medicine", "type": "text", "units": [], "chart": false },
        { "id": "strength", "name": "Strength", "type": "number", "units": ["mg", "µg", "ml"], "chart": false },
        { "id": "intake", "name": "Intake", "type": "text", "units": [], "chart": false },
        { "id": "pack", "name": "Pack", "type": "number", "units": [], "chart": false }
      ]
    },
    {
      "id": "doctor_visit",
      "name": "Doctor's visit",
      "icon": "visit",
      "fields": [
        { "id": "reason", "name": "Reason", "type": "text", "units": [], "chart": false },
        { "id": "result", "name": "Result", "type": "text", "units": [], "chart": false },
        { "id": "treatment", "name": "Treatment", "type": "text", "units": [], "chart": false },
        { "id": "next", "name": "Next appointment", "type": "date", "units": [], "chart": false }
      ]
    },
    {
      "id": "infusion",
      "name": "Infusion",
      "icon": "drip",
      "fields": [
        { "id": "preparation", "name": "Preparation", "type": "text", "units": [], "chart": false },
        { "id": "amount", "name": "Amount", "type": "number", "units": ["mg", "g", "ml"], "chart": true },
        { "id": "place", "name": "Place", "type": "text", "units": [], "chart": false },
        { "id": "symptoms", "name": "Symptoms", "type": "text", "units": [], "chart": false },
        { "id": "next", "name": "Next appointment", "type": "date", "units": [], "chart": false }
      ]
    },
    {
      "id": "vaccination",
      "name": "Vaccination",
      "icon": "syringe",
      "fields": [
        { "id": "against", "name": "Vaccination against", "type": "text", "units": [], "chart": false },
        { "id": "vaccine", "name": "Vaccine", "type": "text", "units": [], "chart": false },
        { "id": "batch", "name": "Batch", "type": "text", "units": [], "chart": false },
        { "id": "symptoms", "name": "Symptoms", "type": "text", "units": [], "chart": false },
        { "id": "next", "name": "Next appointment", "type": "date", "units": [], "chart": false }
      ]
    },
    {
      "id": "measurement",
      "name": "Measurements",
      "icon": "gauge",
      "fields": [
        { "id": "blood_pressure", "name": "Blood pressure", "type": "number", "units": ["mmHg"], "chart": true },
        { "id": "pulse", "name": "Pulse", "type": "number", "units": ["/min"], "chart": true },
        { "id": "weight", "name": "Weight", "type": "number", "units": ["kg"], "chart": true }
      ]
    },
    {
      "id": "wellbeing",
      "name": "Wellbeing",
      "icon": "mood",
      "fields": [
        { "id": "sleep", "name": "Sleep", "type": "number", "units": ["h"], "chart": true },
        { "id": "mood", "name": "Mood", "type": "text", "units": [], "chart": false },
        { "id": "symptoms", "name": "Symptoms", "type": "text", "units": [], "chart": false }
      ]
    },
    {
      "id": "examination",
      "name": "Examination",
      "icon": "scan",
      "fields": [
        { "id": "what", "name": "Kind of examination", "type": "text", "units": [], "chart": false },
        { "id": "part", "name": "Body part", "type": "text", "units": [], "chart": false },
        { "id": "result", "name": "Result", "type": "text", "units": [], "chart": false }
      ]
    },
    { "id": "other", "name": "Other", "icon": "file", "fields": [] }
  ],
  "contexts": [
    { "id": "blood", "name": "Blood" },
    { "id": "urine", "name": "Urine" },
    { "id": "other", "name": "other material" }
  ]
}
''';

/// docs/examples/entry_infusion_card.json
const infusionCardExample = r'''
{
  "id": "677265a8c2b4e5d6f7a8b9c0",
  "module": "health",
  "type": "infusion",
  "documentDate": null,
  "documentDateSource": "document",
  "importedAt": "2026-12-30T09:20:08Z",
  "issuer": "Ordination Dr. Erika Beispiel",
  "fullText": "Ordination Dr. Erika Beispiel\nInfusionskarte\nMax Mustermann, geb. 01.01.1990\n\nBlutwert vor Beginn\nFerritin 18 µg/l L 30 - 400\n\nDatum Präparat Menge Ort\n12.01.2026 Ferromust 500 mg Ordination\n10.03.2026 Ferromust 1 g Ordination\n15.06.2026 Magnemust 200 mg Ambulanz\n\nNächster Termin: 07.09.2026",
  "facts": [
    { "id": "f1", "name": "Ferritin", "value": "18", "unit": "µg/l", "flag": "L", "reference": "30 - 400", "context": "blood" },
    { "id": "f2", "name": "Präparat", "value": "Ferromust", "field": "preparation", "row": 1, "date": "2026-01-12" },
    { "id": "f3", "name": "Menge", "value": "500", "unit": "mg", "field": "amount", "row": 1, "date": "2026-01-12" },
    { "id": "f4", "name": "Ort", "value": "Ordination", "field": "place", "row": 1, "date": "2026-01-12" },
    { "id": "f5", "name": "Präparat", "value": "Ferromust", "field": "preparation", "row": 2, "date": "2026-03-10" },
    { "id": "f6", "name": "Menge", "value": "1", "unit": "g", "field": "amount", "row": 2, "date": "2026-03-10" },
    { "id": "f7", "name": "Ort", "value": "Ordination", "field": "place", "row": 2, "date": "2026-03-10" },
    { "id": "f8", "name": "Präparat", "value": "Magnemust", "field": "preparation", "row": 3, "date": "2026-06-16" },
    { "id": "f9", "name": "Menge", "value": "200", "unit": "mg", "field": "amount", "row": 3, "date": "2026-06-16" },
    { "id": "f10", "name": "Ort", "value": "Ambulanz", "field": "place", "row": 3, "date": "2026-06-16" },
    { "id": "f11", "name": "Beschwerden", "value": "Kopfschmerzen", "field": "symptoms", "row": 1, "date": "2026-01-12" }
  ],
  "file": {
    "id": "677265a8c2b4e5d6f7a8b9c1",
    "fileName": "infusionskarte.pdf",
    "mimeType": "application/pdf",
    "size": 1654,
    "sha256": "c4aabd839d981a61bfcc3c109d27cf7ead46f24603341e940476893e6fbb5fbd"
  },
  "corrections": [
    { "field": "facts.f11.value", "recognized": null, "corrected": "Kopfschmerzen", "correctedAt": "2026-12-30T09:24:31Z" }
  ],
  "verification": {
    "status": "checked",
    "reason": null,
    "source": "pdf_text",
    "engine": "pdftotext 26.11.0",
    "checkedAt": "2026-12-30T09:24:31Z",
    "confirmed": 8,
    "corrected": 1,
    "total": 12,
    "matchPercent": 67,
    "fields": [
      {
        "field": "issuer",
        "status": "confirmed",
        "source": "pdf_text",
        "confidence": null,
        "locations": [{ "page": 1, "x": 0.084, "y": 0.0617, "width": 0.2955, "height": 0.0154 }]
      },
      {
        "field": "facts.f1",
        "status": "confirmed",
        "source": "pdf_text",
        "confidence": null,
        "locations": [{ "page": 1, "x": 0.2521, "y": 0.1791, "width": 0.0505, "height": 0.011 }]
      },
      {
        "field": "facts.f2",
        "status": "confirmed",
        "source": "pdf_text",
        "confidence": null,
        "locations": [{ "page": 1, "x": 0.2521, "y": 0.2433, "width": 0.0766, "height": 0.011 }]
      },
      {
        "field": "facts.f3",
        "status": "confirmed",
        "source": "pdf_text",
        "confidence": null,
        "locations": [{ "page": 1, "x": 0.437, "y": 0.2433, "width": 0.0561, "height": 0.011 }]
      },
      {
        "field": "facts.f4",
        "status": "confirmed",
        "source": "pdf_text",
        "confidence": null,
        "locations": [{ "page": 1, "x": 0.605, "y": 0.2433, "width": 0.0775, "height": 0.011 }]
      },
      {
        "field": "facts.f5",
        "status": "confirmed",
        "source": "pdf_text",
        "confidence": null,
        "locations": [{ "page": 1, "x": 0.2521, "y": 0.267, "width": 0.0766, "height": 0.011 }]
      },
      {
        "field": "facts.f6",
        "status": "confirmed",
        "source": "pdf_text",
        "confidence": null,
        "locations": [{ "page": 1, "x": 0.437, "y": 0.267, "width": 0.0234, "height": 0.011 }]
      },
      {
        "field": "facts.f7",
        "status": "confirmed",
        "source": "pdf_text",
        "confidence": null,
        "locations": [{ "page": 1, "x": 0.605, "y": 0.267, "width": 0.0775, "height": 0.011 }]
      },
      { "field": "facts.f8", "status": "unconfirmed", "source": null, "confidence": null, "locations": [] },
      { "field": "facts.f9", "status": "unconfirmed", "source": null, "confidence": null, "locations": [] },
      { "field": "facts.f10", "status": "unconfirmed", "source": null, "confidence": null, "locations": [] },
      { "field": "facts.f11", "status": "corrected_unconfirmed", "source": null, "confidence": null, "locations": [] }
    ]
  },
  "status": "ready",
  "error": null,
  "needsReview": true,
  "reviewReasons": [
    { "reason": "not_found", "field": "facts.f8" },
    { "reason": "not_found", "field": "facts.f9" },
    { "reason": "not_found", "field": "facts.f10" },
    { "reason": "not_found", "field": "facts.f11" }
  ],
  "reviewedAt": null
}
''';

/// docs/examples/series_infusion_card.json
const infusionSeriesExample = r'''
{
  "series": [
    {
      "key": "~ferromust|g",
      "name": "Ferromust",
      "unit": "g",
      "points": [
        {
          "entryId": "677265a8c2b4e5d6f7a8b9c0",
          "factId": "f3",
          "date": "2026-01-12",
          "value": "500",
          "unit": "mg",
          "reference": null,
          "flag": null,
          "number": 0.5,
          "number2": null,
          "low": null,
          "high": null,
          "converted": true,
          "issuer": "Ordination Dr. Erika Beispiel"
        },
        {
          "entryId": "677265a8c2b4e5d6f7a8b9c0",
          "factId": "f6",
          "date": "2026-03-10",
          "value": "1",
          "unit": "g",
          "reference": null,
          "flag": null,
          "number": 1,
          "number2": null,
          "low": null,
          "high": null,
          "converted": false,
          "issuer": "Ordination Dr. Erika Beispiel"
        }
      ]
    }
  ]
}
''';

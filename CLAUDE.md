# Lifelog

## Projekt
Softwarepraktikum WS 2026/27, Universität Salzburg (Prof. Pree), Gruppe 2:
Dogan Bräuer und Dylan Müller.

Lifelog ist eine erweiterbare Plattform zum Einlesen, Strukturieren, Speichern
und Durchsuchen persönlicher Dokumente. Erster Anwendungsfall ist Gesundheit
(Befunde, Arztbriefe, Laborwerte). Später kommen weitere Module dazu, etwa
Ernährung, Rezepte oder Sport. Der Kern muss deshalb unabhängig vom
Dokumenttyp funktionieren.

## Architektur
- `app/`: Flutter-App (Dart) für iOS und Android
- `backend/`: Go-Backend mit REST-API
- Datenbank: MongoDB Atlas (Free Tier) inklusive Atlas Vector Search
- Dokumente liest ein Vision-LLM in der Cloud. Es liefert als JSON:
  Dokumentdatum, ausstellende Stelle, Typ, Volltext und extrahierte Infos.
- Suche (RAG): Volltext in Abschnitte zerlegen, Embeddings in MongoDB
  speichern, per Vektorsuche passende Abschnitte finden. Antworten nur aus
  diesen Abschnitten, immer mit Quellenangabe. Ohne passenden Treffer kommt
  `found: false` mit einem festen Satz in der Sprache der Anfrage (Deutsch:
  „Dazu finde ich nichts in deinen Dokumenten.“).
- Aufrufe an Sprachmodell und Embedding-Modell laufen nur über eine
  Schnittstelle im Backend, damit der Anbieter austauschbar bleibt. Die App
  ruft nie direkt ein Modell auf.

## Datenmodell: Eintrag (entry)
Namen nach `docs/GLOSSARY.md`, verbindlich ist `docs/API.md`.
- `module` (Pflichtfeld, z. B. `health`; im Prototyp immer `health`)
- `type` (z. B. `doctor_letter`, `lab_report`, `prescription`; gilt
  innerhalb des Moduls)
- `documentDate` und `importedAt` (beide speichern)
- `issuer` (ausstellende Stelle)
- `fullText` (der Text des Dokuments)
- `facts`: Liste aus `name`, `value`, optional `unit`
- `file`: Referenz auf die Originaldatei
- `corrections`: ursprünglich erkannter und korrigierter Wert bleiben erhalten

## Aktuelles Ziel
Prototyp bis 09.11.2026: Foto oder PDF in der App hochladen → Backend →
Vision-LLM → MongoDB → Zeitleiste in der App → eine Frage mit Quellenangabe.

## Sprache
Code ist englisch (Vorgabe von Prof. Pree seit 09.11.2026), die App ist
mehrsprachig (seit 04.12.2026):
- **Englisch** ist der gesamte Code: Bezeichner, Kommentare, Datei-,
  Ordner- und Paketnamen, Tests, Log-Meldungen, Fehlertexte im Code,
  Ausgaben der Programme in `cmd/` und Commit-Nachrichten. Ebenso die API
  (Pfade, JSON-Felder, Fehler- und Grund-Codes, Modul- und Typcodes),
  Collections und Felder in MongoDB, Umgebungsvariablen, die Befehle in
  `cmd/` und die Dokumentation (`docs/`, READMEs). Prompts an die Modelle
  sind englisch.
- **Texte der App** (alles, was der Nutzer sieht oder hört, auch
  Screenreader-Texte und Mitteilungen) stehen in
  `app/lib/l10n/app_<sprache>.arb`, nie fest im Code. Vorlage ist Englisch
  (`app_en.arb`), Deutsch ist die Sprache der aktuellen Nutzer. Eine neue
  Sprache ist eine neue `.arb`-Datei. Begriffe einheitlich nach
  `docs/GLOSSARY.md`, Abschnitt „UI terms“.
- **Nie übersetzt** werden Dokumentinhalte und Eingaben der Nutzer
  (Volltexte, Werte, Einheiten, Namen, Zitate, Routinennamen, Notizen),
  ebenso Testdokumente, Beispieldaten und Kalibrierfragen, weil sie echte
  Nutzereingaben nachbilden. Sonst ändern sich die Vektoren und die
  Kalibrierung.
- **Backend:** Die App schickt ihre Sprache als `Accept-Language`.
  Antworten des Sprachmodells und der feste Satz folgen ihr (ohne Header
  Deutsch; im Backend noch offen, siehe `docs/API.md`). Das API-Feld
  `message` bleibt vorerst deutsch, weil ältere APKs es direkt anzeigen;
  die App zeigt für jeden Fehlercode ihren eigenen Text.
- Neue Namen zuerst in `docs/GLOSSARY.md` nachschlagen bzw. eintragen,
  damit Backend und App dieselben verwenden.
- Diese Datei (`CLAUDE.md`) und Claudes Antworten bleiben deutsch.

## Regeln
- Antworte auf Deutsch.
- Wir lernen mit diesem Projekt: Erkläre bei jeder Änderung kurz, was sie
  tut und warum.
- Arbeite in kleinen Schritten. Bei größeren Änderungen zuerst einen Plan
  vorlegen.
- Geheimnisse (API-Schlüssel, Datenbankzugang) stehen nur in `.env`, nie im
  Code, und werden nie committet. Neue Variablen in `.env.example` ohne
  echte Werte eintragen.
- Die App gibt keine medizinischen Bewertungen oder Empfehlungen. Sie zeigt
  nur, was in den Dokumenten steht.
- Wir verwenden nur synthetische Testdaten, keine echten Gesundheitsdaten.
- Für deterministische Logik (z. B. Datumsverarbeitung) Tests schreiben.
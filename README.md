# Lifelog

An extensible platform for importing, structuring, storing and searching
personal documents. The first use case is health (findings, doctor's
letters, lab values); further modules such as nutrition, recipes or sport
are planned.

Software practical course, winter term 2026/27, University of Salzburg.

| Folder | Content |
|---|---|
| [`app/`](app/) | Flutter app for iOS and Android |
| [`backend/`](backend/README.md) | Go backend with the REST API |
| [`demo/`](demo/README.md) | Synthetic demo documents and an upload script |
| [`docs/`](docs/) | [features](docs/FEATURES.md), [feature specs](docs/FEATURE_SPECS.md), [API contract](docs/API.md), [glossary](docs/GLOSSARY.md), measurements (calibration, OCR, speech) |

Secrets (API key, database access) are only in `.env`, never in the code;
the template is `.env.example`. All test and demo data is synthetic.

## Continuous integration

[`.github/workflows/ci.yml`](.github/workflows/ci.yml) checks every pull
request and every push to `main`: `gofmt`, `go vet` and `go test` for the
backend, its store integration tests against a MongoDB in a container,
`flutter analyze` and `flutter test` for the app. CI uses no
secrets; live tests against Gemini, Atlas or whisper skip themselves there,
as they do locally without their environment variables. A pull request is
merged only when CI is green.

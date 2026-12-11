# PLAN — Import the Constancia de Situación Fiscal (CSF)

Status: **approved by the owner** (2026-12-11). Story `CSF`, delivered on
`story/CSF-csf-import` from `dev`, behind the flag `taxpayers_csf_import`.

## 1. Problem and scope (pm, product-owner)

Creating a taxpayer asks for the person type, the RFC, a name and the regimes. Every user
already has all of this on the Constancia de Situación Fiscal (CSF) PDF the SAT issues. Typing
it causes errors (wrong regime, RFC typos) and slows the first run.

Owner decisions (2026-12-11):

- Read the PDF **on the phone**. The PDF never leaves the device and the API gains no upload
  endpoint.
- Ship in the **MVP**, behind a flag, with the manual form kept as the fallback and for edits.
- **Validate against the SAT** using the CSF's validation link (the `idCIF` and RFC that the QR
  code encodes).

MoSCoW:

- **Must:** pick a PDF, extract RFC, person type, name or business name and regimes, pre-fill
  the create-taxpayer form (onboarding and "add taxpayer"), let the user review and edit before
  saving, clear errors for non-CSF or image-only PDFs, flag ON/OFF.
- **Should:** SAT validation with three outcomes (verified, mismatch, unavailable); when the
  SAT answers, its data wins over the PDF's.
- **Could:** show the SAT regime start dates as information.
- **Won't (now):** scanning a printed CSF with the camera, storing the PDF, any server-side
  check of the CSF, CURP, fiscal address.

Success metric: share of taxpayers created through the import, and edits made to the
pre-filled form before saving (fewer edits means better parsing). Both go to local analytics
events, with no PII.

### Acceptance criteria (Given / When / Then)

1. Given the flag is ON, when I open the create-taxpayer form, then I see "Cargar constancia".
   With the flag OFF the button does not exist.
2. Given a text CSF for a PF with 612 and 606, when I pick it, then the form shows person type
   PF, the RFC, the name and both regimes, and I still choose each regime's required options
   (for example `deduction_mode`, `activities`, `rif_year`).
3. Given the SAT answers with the same data, then I see "Verificado con el SAT".
4. Given the SAT data differs from the PDF's, then the form uses the SAT's data and tells me
   which fields changed.
5. Given the SAT does not answer (timeout, error, changed page), then the app retries in the
   background and, if it still fails, shows a quiet "Sin verificar con el SAT" note. It never
   blocks saving.
6. Given a PDF that is not a CSF, or a scanned image with no text, then I see an error and the
   manual form stays usable.
7. Given a regime on the CSF that the app does not support, then it is listed as "no soportado
   todavía" and not added.
8. The PDF is not stored, logged or sent anywhere. Only the RFC and `idCIF` go to the SAT's
   validation page.

## 2. Design (architect, tech-lead)

- **Parser (pure Dart, domain layer):** extracted text → `CsfData { rfc, personType,
  displayName, regimes[{code, satName, startDate}], idCif }`. The person type comes from the
  RFC length (13 = PF, 12 = PM). Regimes map from the SAT's names through a normalized
  catalog (accents, case, spaces) to the app's codes. Validated with the app's existing RFC
  rules. No I/O, so it is fully unit tested.
- **PDF text:** `pdfrx_engine` (PDFium, BSD-3), `PdfDocument.openData` + `page.loadText()`.
  It reads from memory and the bytes are discarded after parsing.
- **SAT check (infrastructure adapter):** builds the validation URL from `idCIF` + RFC
  (the same one the QR opens), fetches it with `dio` and a short timeout, and parses the HTML
  with `html` (dart-lang). It returns `verified | mismatch(fields) | unavailable`. The
  scraper sits behind an interface, so a page change only touches the adapter and its fixture.
- **Trust:** the SAT check is a client-side convenience to catch typos and edited PDFs, not a
  security control. The server keeps validating everything it receives today, and **no
  contract change** is needed. If a "verified" mark ever has to be trusted, a server-side check
  needs its own ADR.
- **`start_period` stays the current month** (MODULE-taxpayers rule). The SAT start date can
  be years older and would open periods the user never captured, so it is shown only as
  information.
- **Flag:** `taxpayers_csf_import` (requires `module_taxpayers`), seeded OFF by migration,
  added to the `demo_core` preset, and read by the app through `GET /v1/flags`.
- **ADR-0014** records: on-device parsing, the device calling the SAT directly (no proxy, so
  our server never sees the request), the scraping risk, and the trust boundary above.
- **Spec:** MODULE-taxpayers §8 moves "CSF import" from out of scope into a new section with
  the criteria above.

New mobile dependencies (owner approval needed, third-party installs): `pdfrx_engine`
(PDF text), `file_picker` (pick the PDF) and `html` (parse the SAT page). All three are
permissively licensed and maintained. Syncfusion was rejected because of its commercial
license.

## 3. Breakdown (project-manager)

| Id | Subtask | Agent | Depends on | Estimate |
|---|---|---|---|---|
| CSF-1 | Spec update, STRIDE threat model, ADR-0014 | pm + security + architect | — | 0.5 d |
| CSF-2 | Flag migration + preset + flag ON/OFF test | db-sr + backend-sr | CSF-1 | 0.5 d |
| CSF-3 | Parser + regime catalog, TDD with synthetic fixtures | frontend-sr (Codex) | CSF-1 | 1–1.5 d |
| CSF-4 | SAT validation adapter, TDD with a synthetic HTML fixture | frontend-sr (Codex) | CSF-3 | 1–2 d |
| CSF-5 | UI: button, picker, progress, pre-fill, status banner, errors, a11y, flag ON/OFF widget tests | frontend-sr | CSF-3, CSF-2 | 1.5–2 d |
| CSF-6 | Manual walk on iOS and Android with the owner's real CSF (local only), docs | qa-sr + owner | CSF-4, CSF-5 | 0.5 d |

Critical path: CSF-1 → CSF-3 → CSF-4 → CSF-6, about **4.5–6.5 days** of agent work.
CSF-2 runs in parallel.

## 4. Risks (eng-manager)

| Risk | Impact | Mitigation |
|---|---|---|
| The SAT page has no API: its HTML, TLS chain or availability change | SAT check returns `unavailable` | Adapter behind an interface; "unavailable" never blocks; fixture test shows a change quickly |
| CSF layout changes (there are older and newer formats) | Fields not found | Label-based parsing, not position-based; partial pre-fill and the rest typed by hand |
| Image-only PDFs (scans) | No text | Clear error; OCR is out of scope |
| Test fixtures with real data | PII in a public repo | Synthetic CSFs generated in tests; the owner's real CSF is used only locally, never committed |
| Accent and spacing differences flag false mismatches | Annoying warnings | Normalize before comparing; compare RFC and regime codes strictly, names loosely |

## 5. Debate (scrum-master)

- **Agreed:** on-device parsing, no contract change, manual form stays first-class.
- **Discussed:** a server proxy for the SAT call (one place to fix the scraper, plus caching)
  versus calling from the device (our server never sees RFC+idCIF in that context, and the
  check keeps working without our API). **Decision:** device, recorded in ADR-0014. Revisit if
  the scraper breaks often.
- **Discussed:** using the SAT start date as `start_period`. **Decision:** no, it is shown as
  information only (§2).

## 6. Owner decisions (2026-12-11)

1. The three packages are approved: `pdfrx_engine`, `file_picker` and `html`.
2. The owner's real CSF is used for one local check only and is never committed. Checked
   2026-12-11: the PDF has a text layer with labelled fields (`RFC:`, `Nombre (s):`,
   `Primer Apellido:`, `Segundo Apellido:`, `idCIF:`) and a `Regímenes:` table (name, start
   date `dd/mm/yyyy`). The SAT validation page
   (`siat.sat.gob.mx/app/qr/faces/pages/mobile/validadorqr.jsf?D1=10&D2=1&D3=<idCIF>_<RFC>`)
   answers HTML with `Régimen:` / `Fecha de alta:` pairs.
3. **Filling the form from the PDF is mandatory; the SAT check never blocks.** If the SAT does
   not answer, the app retries in the background and, if it still fails, carries on quietly.
4. **When the CSF lists two or more regimes, the user picks one or several** to add (checkboxes,
   all supported ones pre-checked). Incomes and expenses already ask which regime they belong
   to when the taxpayer has more than one (`income_form_fields.dart`, `expense_form_fields.dart`).

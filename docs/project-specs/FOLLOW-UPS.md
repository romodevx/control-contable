# Follow-ups register

Cross-module follow-ups that outlive the PR that raised them. The per-module tables in
[PLAN-control-contable.md](PLAN-control-contable.md) stay the source of record for module tasks.
This file collects open cross-module work, its blockers and its owner; closed rows are removed.

Verified against `story/FU2-keyrotation-hardening` at `b229f7a` (2026-12-09).

**Status values**

- `open-unblocked`: an agent can start now.
- `blocked-on-owner`: waits on an owner decision, account, person or manual pass (PLAN §6, `OB*`).
- `blocked-on-env`: waits on something that has to happen in each environment first.
- `accepted-risk`: security accepted it; act only when the stated trigger happens.

**Upkeep.** When a PR closes an item, delete its row in that PR and cite the PR in the commit
body. An item added here names its origin PR. Stale rows are bugs.

## Auth and email (M1)

| Item | Origin | Status | Owner agent |
|---|---|---|---|
| Real email provider adapter (M1-06, OB2). The outbox is done ([#177](https://github.com/romodevx/control-contable/pull/177)), so this is only the provider and its secret. `module_auth` cannot be ON in a shared environment without it | PLAN M1-06 | blocked-on-owner | backend-sr |
| Outbox delivery: the run timeout equals the interval (`DeliveryRunTimeout = DeliveryInterval`, `backend/internal/auth/usecase/delivery.go`), so a slow provider cuts a batch of 20 and each unsent row loses an attempt to the 2-minute lease. Add a per-send timeout and size the batch to `RunTimeout / sendTimeout`, or stop counting attempts that never reached the provider. Do it with M1-06 | [#177](https://github.com/romodevx/control-contable/pull/177) security note 1 | blocked-on-owner (lands with OB2) | backend-sr |
| Social login (Google, Apple, Facebook) after the MVP. The MVP keeps email and password only (owner decision, 2026-12-09; out of scope in [MODULE-auth](MODULE-auth.md)). Needs an ADR first: a `user_identities` table (provider, provider subject, RLS) instead of new `users` columns, `users.password_hash` made nullable with the PHC check kept for non-null values (expand/contract), ID-token verification on the backend (issuer, audience, nonce), account linking only to a verified email, and Sign in with Apple on iOS whenever another social provider ships (App Store guideline 4.8). Owner supplies the Google Cloud OAuth clients, the Apple Services ID and key (OB7 account), and the Meta app | Owner request 2026-12-09 | blocked-on-owner | architect + security + backend-sr |
| Real legal documents (terms, aviso de privacidad) replace the `.invalid` placeholders; consents re-affirmed at verify (OB10) | PLAN M1 follow-ups (#34, #40) | blocked-on-owner | backend-sr + owner (lawyer) |

Dropped: #177 security note 2 (outbox key rotation drops in-flight rows). Done in
[#180](https://github.com/romodevx/control-contable/pull/180): `AUTH_OUTBOX_PREVIOUS_KEY` slot and
the drain step in [runbooks/key-rotation.md](../runbooks/key-rotation.md).

## Redesign Cobalto (RD)

Deferred artboard items from [PLAN-redesign-cobalto.md](PLAN-redesign-cobalto.md) §7; see
[ADR-0018](../adr/0018-cobalto-design-direction.md). These are outside the Cobalto redesign
scope.

| Item | Origin | Status | Owner agent |
|---|---|---|---|
| Change password | PLAN RD §7, Perfil | deferred | backend-sr |
| Sessions and devices management | PLAN RD §7, Perfil | deferred | backend-sr |
| Export personal data | PLAN RD §7, Perfil | deferred | backend-sr |
| Forgot password flow | PLAN RD §7, Login / MODULE-auth | deferred | backend-sr |
| Planes screen for pending subscriptions (M7 owner-blocked) | PLAN RD §7, Planes | deferred | frontend-sr |
| AI on/off switch in Ajustes (requires consent-withdrawal endpoint) | PLAN RD §7, Ajustes | deferred | backend-sr |
| Email reminders and 1/3/7 days-before settings | PLAN RD §7, Recordatorios | deferred | backend-sr |
| Scan capture in deductions and salary statements | PLAN RD §7, NuevaDeduccion / ConstanciasSueldo | deferred | flutter |
| Run the Cobalto goldens in CI (macOS job, or Linux-rendered goldens); today Linux CI skips them and only local macOS runs gate them | RD-0 code review, ADR-0018 implementation notes | open | devops-sr |
| Movimientos placeholder: `IncomesScreen` and `ExpensesScreen` inside the tab bring their own `Scaffold`, so a double app bar and a "Registrar" FAB over Capturar; RD-4 replaces them with tab-native lists | RD-2 code review | done (RD-4.1: `MovementsScreen`, one merged list, no app bar or FAB of its own) | flutter |
| Migrate the callers of the `money_format.dart` re-export to `core/forms/money.dart`, then drop the re-export | RD-2 code review | done (RD-4: callers import `core/forms/money.dart`; a test guards the file) | flutter |
| A Cobalto flag flip mid-session keeps only the top location, not the pushed stack under it (back from the reopened screen has no parent); reopen as home plus a push of the kept location | RD-2 code and QA reviews | done (RD-4: the new router starts at home and pushes the kept location; back test in `cobalto_shell_test`) | flutter |
| Movimientos search (artboard magnifier): no search endpoint or client index; not built in RD-4 | RD-4 | deferred | product-owner + backend-sr |
| Movimientos has no regime filter (the old lists' chips); with several regimes held the tab lists them all, as the artboard does. Decide whether Cobalto needs one | RD-4 | open | product-owner |
| Old income/expense list month card sums `PeriodTotals.amount_cents + iva_cents` on the client (no server total on PeriodTotals); add `total_cents` to PeriodTotals or retire the old lists with the flag | RD-4.4 code review | open | backend-sr + flutter |
| Cobalto bottom navigation slots are 44 px tall (iOS target), below Android's 48 dp (found by RD-4's target check, scoped to the tab) | RD-4 | done (RD-11.1: slots ≥ 48 dp via `AppSizes.cobaltoMinTarget`, drawn nav unchanged; `bottom_nav_targets_test` at ×1/×1.3/×2) | flutter |
| DetalleGasto "Ver comprobante": no receipt file is stored (only `cfdi_uuid`/`has_cfdi`), so the detail shows the folio fiscal as a fact row; a viewer needs storage and an endpoint | RD-5.3 | open (RD-5) | product-owner + backend-sr |
| DetalleGasto "RFC del proveedor" row and AgregarIngreso "Cliente" name + RFC: neither record has a counterparty name/RFC field; not shown | RD-5 | open (RD-5) | product-owner + backend-sr |
| "IVA acreditable" figure and "Fundamento: LISR art. … · Orientación general" in Capturar / DetalleGasto: no per-record creditable-IVA field and no record-level legal basis (the catalog `legal_basis` shows in the form's category hint only); the detail shows `iva_cents` as "IVA 16 %" and the server `legend`. Needs a server field and the ADR-0017 grounding before showing either | RD-5 | open (RD-5) | architect + tax-engine |
| Artboard field style (label left, value right inline rows; IVA rate and "Física/Moral" as pills; big green "Total que cobras"): RD-5 keeps the house form fields (labels above, error text, 200% scaling) inside Cobalto cards and the existing "Total con IVA" draft line; the net comes from the server withholding card. Decide whether Cobalto gets dedicated field widgets | RD-5 | open (RD-5) | flutter + product-owner |
| Cobalto form footer keeps "Guardar y crear otro" under the primary (artboards show only the primary) | RD-5 | open (RD-5) | product-owner |
| AI entry in AgregarIngreso / Capturar is the existing `AiScanAction` button (only with `module_aiassist`), not the artboard's cobalt card; restyle in RD-6 | RD-5 | open (RD-5) | flutter |
| No income detail artboard: income rows in Movimientos keep opening the edit page | RD-5.3 | open (RD-5) | product-owner |
| DetalleGasto hero shows the server total as a positive "Pagaste $…" (the artboard draws "−$1,450"), so the amount is read without "menos" | RD-5.3 | open (RD-5) | product-owner |
| "Cómo se calcula" mode switch "Explicado fácil / Términos del SAT": the breakdown sends one `concept` per line, so only the server text shows. Needs a plain-language concept per line in `BreakdownLine` (contract change, ADR-0002) | RD-7.1 | open (RD-7) | architect + tax-engine |
| Breakdown artboard rows: step badges (1, 2, 3), the "Va por tramos…" tariff note and a per-regime "Total a pagar · ISR + IVA" card. `Breakdown` has no step grouping, no note field and no regime total; the client never sums (§6), so none is drawn. The total and due date stay on DetalleEstimado | RD-7.1 | open (RD-7) | architect + tax-engine |
| DetalleEstimado: the legend sits once, right under the total hero that closes the figure block (regime cards → IVA → total), not after each card; confirm with the §8.1 per-screen rule | RD-7.1 | open (RD-7) | product-owner |
| DatosDelMes "¿Qué es esto?" expandable help per field: `TaxInputDef` has only `label`; needs a help text per definition (contract change). Title is "Tus datos fiscales" (inputs are per fiscal year, not per month) | RD-7.2 | open (RD-7) | product-owner + backend-sr |
| OpcionesRegimen "Así calculamos tu IVA" worked example with real figures and the "Tasa 16 % / 8 %" badge, and the "Régimen 1 de 2" pager: the options screen has no estimate (and §8.1 requires the legend under real figures); not built. The warning moved under the options, above *Guardar* | RD-7.2 | open (RD-7) | product-owner + flutter |
| RD-7 goldens capture the first viewport only: the DetalleEstimado total hero is below the fold at 390×844 (covered by widget tests and the 2× overflow check, not by a golden) | RD-7 | open (RD-7) | flutter |
| AI entry in Capturar / AgregarIngreso is still the `AiScanAction` button and source sheet (carried from RD-5): RD-6 restyled the notice, the scan sheet and the advice, not the artboard's cobalt "Toma foto o sube tu factura" card, which needs new copy | RD-6 | open (RD-6) | flutter + product-owner |
| ConsentimientoIA artboard copy (lead "una sola vez", the four points "Qué enviamos / A quién / Qué guardamos / Tú decides" with trial quotas and "Apágalo en Ajustes", "Ahora no"): not used, the notice text and its server version stay the AI epic's word for word. Adopting it is a privacy-notice change (legal review, new consent version); "Apágalo en Ajustes" also needs the deferred AI switch | RD-6.1 | open (RD-6) | product-owner + security |
| Escaneando: the artboard's file name and size line, per-step checklist ("Proveedor y fecha", "Montos e IVA", "Forma de pago") and percent bar need progress events the extraction API does not send; RD-6.2 shows an indeterminate bar. Review rows are read-only (values are corrected in the form after "Usar datos"), the quota keeps the existing "Escaneos: 3/10" copy, and chips have two bands (Alta / Baja) because the AI contract has one review threshold | RD-6.2 | open (RD-6) | flutter + product-owner |
| Inline "¿Es deducible?": once the advice answers, the card shows two legends (the stored/catalog one and the advice's own, both required by §8.1); decide whether to show one when the texts match | RD-6.3 | open (RD-6) | product-owner |
| The post-scan review banner in the form (`AiDraftReview`: "Leído de la factura" chip and low-confidence notes) keeps its old look under Cobalto; restyle together with the amber field highlight item of AI-2 | RD-6 | open (RD-6) | flutter |
| Ajustes Recordatorios row: the artboard's switch and "Te avisamos el día N" status. RD-9.1 shows a static hint and opens Recordatorios (turning on needs the OS-permission flow, and watching the settings from the tab would keep them from being read again on each visit) | RD-9.1 | open (RD-9) | product-owner + flutter |
| Ajustes plan row shows `GET /v1/me` access read-only (trial days left, pro, comp, read-only); "Ver planes" comes with the M7 Planes screen | RD-9.1 | open (RD-9) | frontend-sr |
| Recordatorios "Tu próximo pago" hero (date tile + "Pago mensual de …") not drawn: RD-9.4 restyles only the existing settings and "Próximos vencimientos" list | RD-9.4 | open (RD-9) | product-owner |
| Mi cuenta / Contribuyentes unsaved-changes guard exists only in the Cobalto look (the old look had none); the old look retires with the flag | RD-9.2, RD-9.3 | open (RD-9) | flutter |
| Giro artboard "Gastos que suelen ser deducibles para ti" chips not built: they come from the CPA-reviewed `activity_category_hints` table, which no operation exposes yet (contract change needed) | LG-2.5 | open (LG) | product-owner + backend-sr |
| Contribuyentes "Actividad" card exists only in the Cobalto look (`module_activity` + `module_redesign_cobalto`, like the Giro step); the old look has none and retires with the flag | LG-2.5 | open (LG) | flutter |
| Activity AI notice body (`aiActivityPrivacyBody`, worded like the advice notice) and every new Giro/Actividad string need the CPA/lawyer sign-off of LG-4.4 before `module_activity` goes ON | LG-2.5 | open (LG-4.4) | owner + CPA |
| Auth/onboarding artboard parts not built: VerificarCorreo six code boxes (one field kept: one-time-code autofill, paste, one label), Registro "Prueba gratis 7 días. Sin tarjeta." subtitle (M7 owner-blocked; the existing intro stays) and "¿Ya tienes cuenta? Entrar" link (back returns to Login), Alta "Después" and "Siguiente" (a card tap still moves on), Regímenes month below the list (kept above, #152 QA O1) and its "¿Qué calcula la app?" sheet (the inline group explanations and legend stay) | RD-10 | open (RD-10) | product-owner |
| Anual "Pagado / Ya pagaste" (plan Q3): every bar is "Estimado" from History and "Ya pagaste" is not shown; filed payments are ISR only per regime, so an ISR+IVA paid ledger (contract + server) is needed before either is drawn | RD-8.1 | open (RD-8) | product-owner + backend-sr |
| Anual "Ingresos +$… / Gastos −$…" year line: `HistoryYearTotals` has only ISR, IVA, withholdings and total; the client never sums months (§6), so it is not shown. Needs additive `income_cents`/`expense_cents` on the year totals (ADR-0002 contract change) | RD-8.1 | open (RD-8) | backend-sr + flutter |
| Anual bars open the month directly (artboard: a tap selects the bar and shows its amount); the bars are one image to screen readers and the "Por mes" list (old month rows, changed marker, record links) carries every month as a 48 dp target. The highlighted month is the current one | RD-8.1 | open (RD-8) | product-owner |
| Anual bars tap-target waiver: each bar's hit area is ~28 × 150 dp (12 slots cannot reach 48 dp wide at 390–400 dp). Accepted because the bars are excluded from semantics (no tap action for TalkBack/VoiceOver/switch access) and are a convenience duplicate of the "Por mes" rows, each ≥ 48 dp tall and full width (asserted in `cobalto_anual_test.dart`; plan §2). Revisit if the chart ever becomes a semantic control | RD-8.1 | accepted (RD-8) | qa-sr |
| Shell bottom navigation at text ×1.3 and ×2: each slot is 44 dp tall (`AppSizes.minTarget`, plan §2), which meets the iOS guideline but not Android's 48 dp; seen while testing the Anual tab at scale (the RD-8 scale tests run the Android guideline on Anual opened as a page). Decide 44 vs 48 for the nav in the a11y audit | RD-2 / RD-11.1 | done (RD-11.1: 48 dp for the Cobalto nav only, the old look keeps 44; the Anual tab runs the Android/iOS/labeled/contrast guidelines as the tab at ×1, ×1.3, ×2 and the page-mode workaround is gone) | qa-sr + flutter |
| Real TalkBack (Android) and VoiceOver (iOS) pass over the Cobalto screens at 200 % text, light and dark: automated guidelines cannot hear reading order, announcements or focus moves. Walk [docs/qa/cobalto-a11y-checklist.md](../qa/cobalto-a11y-checklist.md) on one device of each platform before the flag goes ON in a shared environment | RD-11.1 | blocked-on-owner | qa-sr + owner |
| `StepHeader` and `RegimesStep` read `module_redesign_cobalto` inside the shared leaf widgets (hidden `ProviderScope` dependency); one decision per page (`isCobalto` passed down from the onboarding and "Nuevo régimen" pages) would match the rest of the epic. Behavior is right in both looks since RD-11.1 gave "Nuevo régimen" its Cobalto header | RD-10 code review MINOR 2 | open | flutter |
| DetalleAnual "1. Sobre cuánto pagas / 2. Cuánto te falta pagar" inline equations: the section cards keep their existing figures (token-styled) and the equation layout lives in the annual breakdown ("Paso a paso"); `AnnualTax` has no per-step operators, so drawing the artboard grid on the overview means mapping its fields to lines client-side. The legend (with the CPA line) sits right under the balance hero, not after the CPA note | RD-8.2 | open (RD-8) | product-owner + flutter |
| PagosPresentados and the constancia sheet keep the existing form rows (Cobalto header, theme tokens only); the artboard's per-month status pills and "(10 confirmados)" count are not built (no server count) | RD-8.3 | open (RD-8) | flutter |
| **LG epic → `dev` merge after RD (merge order decided: the RD epic reaches `dev` first).** When `epic/LG-legal-grounding` merges it must: (a) renumber ALL its migrations to versions after `dev`'s highest (`20261219170000`): goose runs without allow-missing, and LG's `20261218120000` and `20261219100000`–`150000` sort before RD's `20261219090000` and `20261219170000`, so goose would refuse them as out of order. No shared database has applied either epic's migrations; local databases that applied LG need a reset; (b) bump its contract to 0.21.0 (RD-3.1 and RD-4.4 own 0.20.0, `docs/api/CONTRACT.md` rule: the second epic renumbers), relabel its CONTRACT.md/ADR rows, regenerate the Go and Dart clients and re-freeze the `x-frozen` hashes (`make contract-lint`); (c) resolve the expected conflicts in `docs/api/openapi.yaml`, `backend/adapter/http/gen/api.gen.go`, `mobile/lib/api/generated/api_client.dart`, `backend/internal/platform/flags/flagtest/registry.go`, `backend/internal/platform/flags/flagsgorm/flagsgorm_integration_test.go` and `docs/runbooks/deploy-gcp.md` | RD epic gate (code review MAJOR 1, QA note 1) | done (chore/LG-sync-dev: migrations renumbered to 20261219180000–180700, contract 0.21.0, conflicts resolved) | backend-sr |
| **`RD-FU-cleanup`: retire the old look** (referenced by PLAN-redesign-cobalto §3 and ADR-0018 Rollback). Trigger: `module_redesign_cobalto` at 100 % in prod for one full release. Blocked on the real TalkBack/VoiceOver pass and the Cobalto golden CI row above. Inventory (2026-12-19): **(1) `watchRedesign` readers, 31 files** — `core/widgets/cobalto` 1 (`redesign_switch.dart`, the helper itself, plus `RedesignSwitch`); `ai_assist/presentation` 2 (`ai_advice_action`, `ai_scan_action`); `annual/presentation` 6 (`annual_breakdown_screen`, `annual_screen`, `filed_payments_screen`, `personal_deduction_form_page`, `personal_deductions_screen`, `salary_statements_screen`); `auth/presentation` 5 (`delete_account_dialog`, `login_screen`, `profile_screen`, `register_screen`, `verify_email_screen`); `expenses/presentation` 1 (`expense_form_page`); `history/presentation` 1 (`history_screen`); `incomes/presentation` 1 (`income_form_page`); `reminders/presentation` 1 (`reminders_screen`); `tax_engine/presentation` 4 (`breakdown_screen`, `estimate_screen`, `tax_inputs_form_page`, `tax_inputs_screen`); `taxpayers/presentation` 5 (`identity_step`, `onboarding_screen`, `person_type_step`, `regimes_step`, `step_header`); `taxpayers/presentation/settings` 4 (`add_regime_screen`, `regime_options_form`, `regime_options_screen`, `taxpayer_settings_screen`). Each keeps only its Cobalto branch. **(2) Router and direction branches:** `core/router/app_router.dart` (`if (cobalto) cobaltoShellRoutes() else homeRoutes`, plus the `_shellSwapProvider` mid-session flip handling) and `core/theme/design_direction.dart` (`cobalto : confianzaSobria`); `core/flags/app_module.dart` `redesignCobalto`. **(3) Legacy code that becomes dead** (confirm reachability before deleting; some are still Cobalto fallbacks, e.g. `InicioTab` falls back to `HomeScreen`): `core/theme/directions/confianza_sobria.dart`; `homeRoutes` and the old `HomeScreen`; the old `IncomesScreen`/`ExpensesScreen` lists (their month card sums `amount + iva` on the client, see the RD-4.4 row); the old `taxpayers/presentation/step_header.dart` (replaced by `core/widgets/cobalto/step_header.dart`); the OFF layouts inside the 31 files above. The per-feature `presentation/cobalto/` folders (ai_assist, annual, dashboard, expenses, history, home, incomes, tax_engine) and `core/widgets/cobalto` stay, but may be folded into their parents. **(4) Tests:** 42 test files reference `redesignCobalto`; the 9 `testWidgetsFlagOnOff` suites become ON-only; the OFF cases in `app_router_test`, `cobalto_shell_test` (flag flip), `deep_links_test`, `login_screen_test`, `session_guard_test`, `theme_tokens_test` and the old-list tests (`income_list_test`, `expense_list_test`, `dashboard_home_test`, `home_app_bar_test`) are deleted or rewritten. **(5) Goldens:** delete the 8 flag-OFF goldens (`test/core/theme/goldens/sample_screen_off_*` and `test/core/widgets/goldens/estimate_legend_off_*`, both from `goldenMatrix(AppModule.redesignCobalto)`) and drop the OFF half of that matrix in `cobalto_golden_test` and `estimate_legend_golden_test`; the other 173 goldens stay unchanged (no regeneration). **(6) Backend:** a forward migration that deletes the `module_redesign_cobalto` flag rows (`20261219090000`) and its preset memberships (`20261219170000`), never editing those files; drop it from the `flagtest` registry/preset lists and `flagsgorm_integration_test.go` | PLAN-redesign-cobalto §3, ADR-0018 Rollback, RD epic code review MINOR 3 | open (after GA) | flutter (+ backend-sr for the migration) |

## AI-assisted capture (AI-4)

The enforceable per-user and global daily application USD ceilings are implemented and
closed. The separate Anthropic Console monthly spend limit remains an owner action.

| Item | Origin | Status | Owner agent |
|---|---|---|---|
| Set the Anthropic Console monthly spend limit before provider use in a shared environment | OQ-AI1 | blocked-on-owner | owner |
| Add an endpoint to withdraw AI consent and remove the current SELECT/INSERT-only consent record path; complete ARCO revocation behavior. This is a launch blocker before `module_aiassist` is enabled in any shared environment | AI-2 security gate L2 | done (AI-4.1: DELETE endpoint, retained audit rows, RLS update scope) | backend-sr + product-owner |
| Missing provider key startup ERROR, `ai_metering_failed` ERROR alert event, provider circuit breaker, and advice 400/401/503 OpenAPI coverage | AI-4.2 | done | backend-sr + qa-sr |
| The billed daily cap counts only usage rows with tokens > 0; a call that timed out after the provider began billing is recorded with zero tokens. Review with the USD cost ceilings | AI-3 security gate I1 | open | backend-sr + security |
| Rules-only advice (category chosen, no AI) spends the shared per-minute AI bucket, so fast category changes can 429 the next scan. Consider a separate bucket for rules-only requests | AI-3 security gate I2 / code review | open | backend-sr |
| Shared circuit may be tripped by one user's 429s or timeouts at low traffic; count failures across at least two users or use a failure ratio | AI-4 security gate L1 | open | backend-sr + security |
| In-flight requests can overshoot daily cost caps, and metering failures leave billed cost uncounted; alert on `ai_metering_failed` and `ai_global_cost_cap_reached` | AI-4 security gate L2 | open | backend-sr + devops-sr |
| Trial accounts can exhaust the $20 global cap at about 40 accounts spending $0.50 each; consider a smaller trial cap or trial share | AI-4 security gate L3 (owner decision) | open | owner + product-owner |
| Restrict `cc_app` INSERT on `ai_consents` to `(user_id, version)` and on `ai_usage` to omit `created_at` | AI-4 security gate I2/I3 | open | db-sr + security |
| Align `seedAISpend` database `now()` with the application clock in cap integration tests | AI-4 QA LOW 4 | open | qa-sr |
| Add Linux CI goldens; current goldens run only on macOS | AI-4 review RD | open | devops-sr + qa-sr |
| Linux CI does not enforce the 52+ Cobalto golden cases; add Linux coverage so regressions are caught on the CI platform | REL-2 infra gate | open | devops-sr + qa-sr |
| CPA review of the advisor's fixed reason/condition wording and its verdict mapping (AI-4.4) | PLAN AI-4.4 | blocked-on-owner | qa-sr + owner |

## Subscriptions (M7)

| Item | Origin | Status | Owner agent |
|---|---|---|---|
| RevenueCat project and keys (O1/OB8), store products and prices (O2/OB1), store tax and banking (O3), Apple Developer and Google Play accounts (O5/OB7): M7-6.1 (RC project, both webhook integrations with bearer **and** HMAC, transfer behaviour "Transfer to new App User ID") and M7-6.2 (Secret Manager versions for the 4 secrets, per-secret bindings checked live, Cloud SQL IAM operators with `cc_comp_admin` SET only, `deployment_marker` row per shared database, approved `terraform apply` with `subscriptions_enabled = true`) | PLAN-subscriptions §10, M7-6 | blocked-on-owner | devops-sr + owner |
| M7-5.5: `RevenueCatPurchasesGateway` on `purchases_flutter` (O6 install approval), with the build check that forbids `collectDeviceIdentifiers` / `setEmail` / `setAttributes` and the T3 `logIn` rules | PLAN-subscriptions M7-5.5; security epic gate O6 | blocked-on-owner | mobile-sr |
| M7-7.3: store sandbox matrix on devices, refund and transfer included (O2, O5, O6, O7) | PLAN-subscriptions §8 | blocked-on-owner | qa-sr + owner |
| M7-7.6: security live gate on staging (bearer and signing-secret rotation dry run using the runbook commands, comp CLI through an IAM login, k6 rerun, uniform-401 and flag OFF/ON smoke, sandbox alert) before `module_subscriptions` is ON in any shared environment | security epic gate ([#340](https://github.com/romodevx/control-contable/pull/340)) | blocked-on-env | security + qa-sr |
| M7-6.3 / O4: Términos and Aviso de privacidad (RevenueCat as processor, 90-day event retention, 2-year audit). Before the production flag: implement M7-4.4 (RC customer deletion on account deletion; needs O1's `read_write` key and an outbox) **or** disclose that RevenueCat keeps the UUID and purchase history and accept it as a residual risk (ARCO cancellation) | security epic gate (#340) | blocked-on-owner | backend-sr + owner |
| Production only: `REVENUECAT_SANDBOX_ALLOWED_USERS` = App Review and tester hashes recomputed with the production pepper | security epic gate (#340) | blocked-on-env | devops-sr |
| M7 E2E and store tests size their windows with `time.Now()` (hours of slack, so not flaky); move them to an injected clock when a scenario needs minute precision | M7-7 light review (#338) | open-unblocked | qa-sr |
| Webhook edge rate limit (300/min per client) vs RevenueCat's egress addresses; the backlog ceiling of about 20 000 users/day (ADR-0019 D8 lever) | M7 epic QA gate (#340) | blocked-on-owner | devops-sr |
| Webhook auth-failure log sampler: one sampler per failure reason, so a bad-bearer flood cannot hide signature failures from a botched secret rotation (N1); dashboards for flood volume use the Cloud Run 401 request count, not the sampled log-line count (N2) | M7 epic security re-review (#341) | open-unblocked | backend-sr + devops-sr |

## Reminders and push (M9)

| Item | Origin | Status | Owner agent |
|---|---|---|---|
| `devices_claim_*` policies (`backend/migrations/20261021101000_reminders.sql`) are `TO cc_auth_definer` and widen on `app.device_claim_id` / `app.device_claim_hmac`, which any caller can set for its session before calling another `cc_auth_definer` function. Same pattern FU2-2 removed from the re-seal: give `claim_push_token` its own definer role (or prove every other `cc_auth_definer` function filters `devices` explicitly) and add a cross-user test with the settings pre-set. Not exploitable today: `claim_push_token` is the only `cc_auth_definer` function that touches `devices` and it overwrites both settings first (FU2 security gate, LOW latent); at minimum add a catalog test that fails if another `cc_auth_definer` function references `devices` | FU2-2 db-sr note ([#204](https://github.com/romodevx/control-contable/pull/204)) | open-unblocked | security + db-sr |
| Firebase project with the APNs key (OB9): live push walk on Android and iOS ([runbook §8](../runbooks/reminders.md#8-first-live-push-check)) before `module_reminders` is ON in a shared environment | PLAN M9 (OB9 live) | blocked-on-owner | qa-sr + owner |

## Tax engine, withholdings and annual (CPA)

All items below are in [CPA-REVIEW.md](../reviews/CPA-REVIEW.md) and wait on the CPA (OB5).

| Item | Origin | Status | Owner agent |
|---|---|---|---|
| M5-33: CPA sign-off of the monthly golden suite; un-skip ⚠️ cases or record decisions | PLAN M5-33 | blocked-on-owner | qa-sr |
| WH-17: CPA review of the withholding rules (A1–A4, A6–A8, A10) and withheld-IVA timing (OQ-W4); each answer bumps `WithholdingTableVersion`, then a backfill run | PLAN WH-17 | blocked-on-owner | qa-sr |
| ANN-27: CPA sign-off of the annual goldens; un-skip AN-04 / AN-07 PTU | PLAN ANN-27 | blocked-on-owner | qa-sr |
| OQ-R1: Friday extension (CFF art. 12 ¶5). Today the earlier Friday is kept and dates are "sujetas a confirmación" | PLAN M9, MODULE-reminders OQ-R1 | blocked-on-owner | qa-sr + pm |
| Monthly half-centavo items: ISR as shown (rounded before credits) and the 601 "base × 30 %" display centavo | [#156](https://github.com/romodevx/control-contable/pull/156) | blocked-on-owner | qa-sr |

## Data and migrations

| Item | Origin | Status | Owner agent |
|---|---|---|---|
| Drop legacy `incomes.counterparty_type` in its own migration. Ledger reads already moved to `counterparty_kind` ([#178](https://github.com/romodevx/control-contable/pull/178)); writes still mirror the column (`20261018100000_withholdings_backfill_worker.sql` grants it). Needs the WH-08 backfill applied in every environment first ([runbook](../runbooks/withholdings-backfill.md)) | PLAN WH-08 contract step | blocked-on-env | db-sr + backend-sr |
| Create the NOLOGIN `cc_worker_definer` role once per environment before the backfill and key re-seal migrations ([runbook §0](../runbooks/withholdings-backfill.md#0-once-per-environment-the-cc_worker_definer-role)), and `cc_reseal_definer` before `20261209100000_key_reseal_definer_role.sql` ([key-rotation runbook §0](../runbooks/key-rotation.md#0-prerequisites)) | WH-08, [#180](https://github.com/romodevx/control-contable/pull/180), FU2-2 | blocked-on-env | devops-sr + db-sr |

## Key rotation (WP3, ADR-0012)

From the [#180](https://github.com/romodevx/control-contable/pull/180) security and tech-lead review
(non-blocking). ADR-0012 was accepted with amendments in FU2 (FU2-1); notes 1 and 4
(re-seal definer role, `updated_at`) are done in FU2-2, and notes 2 and 3 (cursor and key
distinctness) are done in FU2-3.

| Item | Origin | Status | Owner agent |
|---|---|---|---|
| Implement [ADR-0013](../adr/0013-pepper-rotation.md) pepper rotation once Accepted: phase 0 enablement (write-version table, dual-version lookups, array-bound auth scope, re-hash targets in the `keyrotation` job, separate rate-limit secret) and a pepper section in the key rotation runbook | [#205](https://github.com/romodevx/control-contable/pull/205) (ADR-0013) | open-unblocked | backend-sr + db-sr |

## Mobile and accessibility

| Item | Origin | Status | Owner agent |
|---|---|---|---|
| Manual TalkBack pass (real Android device) and VoiceOver (iOS) for the dashboard, history and annual screens | PLAN M6 FU6, M8 QA §5, ANN QA §7 (OB6) | blocked-on-owner | qa-sr + owner |
| AI scan sheet: Android back can close the state sheet mid-flow (upload continues without UI); add PopScope or a cancel action | AI-2.4 review (#236) | open | Claude (Flutter) |
| AI scan prefill: forms have no RFC, counterpart name or withholding fields, so those draft values are shown for review but not persisted | AI-2.4 (#236) | open | product-owner + Claude (Flutter) |
| AI scan prefill: highlight low-confidence values in amber on the form fields themselves (MODULE-aiassist §7); today only a review banner lists them | AI-2 QA gate F1 | open | Claude (Flutter) |
| AI direction detection matches the user's RFCs across all taxpayers, not only the form's taxpayer; revisit if one subscription manages unrelated taxpayers | AI-2 QA gate F6 | open | product-owner |

## Release infrastructure (REL)

| Item | Origin | Status | Owner agent |
|---|---|---|---|
| Replace `sslmode=verify-ca` with the Cloud SQL Go connector (`cloud.google.com/go/cloudsqlconn`, `WithPrivateIP()`, pgx v5 dialer in `internal/platform/pgdb`). It gives mTLS with ephemeral client certificates, verifies the server against the instance CA without a mounted file, and checks IAM per connection. Then grant `roles/cloudsql.client` to the api, worker and migrate SAs (project-level; there is no instance-level IAM), set `ssl_mode = "TRUSTED_CLIENT_CERTIFICATE_REQUIRED"` in `infra/gcp/modules/database`, drop the `db-server-ca` secret and volume, and consider IAM database authentication (`cloudsql.iam_authentication=on`) so the runtime roles need no password. New Go dependency: needs an ADR addendum to ADR-0001 and govulncheck | REL-09 infra gate F3 (minimum fix shipped: verify-ca + startup guard) | open-unblocked | backend-sr + devops-sr + security |
| Binary Authorization on the prod project (attestor from the GitHub build-provenance attestations), so Cloud Run itself refuses unattested images, not only the deploy workflow | REL-09 infra gate F6 (long-term option) | open-unblocked | devops-sr + security |
| Container vulnerability scan with evidence: enable `containerscanning.googleapis.com` on the staging registry, or Trivy/Grype in the build job | REL-09 infra gate I5 | done (PR-1: Artifact Analysis enabled by Terraform; every deploy fails closed on CRITICAL or a missing scan, evidence in the run summary and artifact; runbook deploy-gcp §6.1) | devops-sr |
| Cloud SQL server CA rotation: store the current and the upcoming CA in the `db-server-ca` secret before rotating, because the app reads it once at startup and connections fail between rotation and redeploy | REL-09 re-review N2 | open-unblocked | devops-sr |
| The TLS startup guard reads the first `sslmode` of a keyword/value DSN while pgx uses the last; validate with `pgconn.ParseConfig` instead | REL-09 re-review N3 | open-unblocked | backend-sr |
| Narrow the prod deployer's Artifact Registry writer role on the staging repo to a custom role that can only create tags and read images | REL-09 re-review N1 | done (PR-1: custom image promoter role, tags and reads only) | devops-sr + security |
| Before the first production deploy: container scan evidence (I5 above) is a gate | REL-09 re-review | done (PR-1: the gate is in deploy.yml; the evidence itself is the first passing staging run of the release SHA, linked in its release notes per §6.1) | devops-sr |
| REL-1 code-gate minors, fix before the first production deploy: worker pool `instance_splits` in `ignore_changes`; probe/timeout/migrate sizing literals into variables; prod `disk_size_gb` parity; Docker build cache not exported to GHA; deploy plan diffs only `HEAD^1..HEAD` (a quick docs commit after a backend change skips the deploy); a failed attestation makes a re-run refuse the digest forever; a waiting prod approval blocks another dispatch; tag cleanup errors when `gcloud run deploy` itself failed; runbook gaps (run from repo root, `go` prerequisite, `host.docker.internal` on Linux, broken "3.4" reference, repository-id tfvars needed at §3.1, first prod deploy needs the first dev→main release); `cmd/flags` has no TLS guard | REL-1 code-reviewer gate | done (PR-1: Terraform minors; GHA build cache; plan diffs against the last SHA deployed to staging; re-runs attest existing digests missing provenance; job-level concurrency; guarded tag cleanup; runbook gaps; `cmd/flags` TLS guard) | devops-sr |
| AI (REL-2): log `ai_provider_key_missing` at ERROR only when the key is absent *and* the environment intends AI (e.g. `module_aiassist` enabled, or an explicit `AI_PROVIDER_REQUIRED=true` that Terraform sets with `ai_enabled`); today every staging/prod cold start without a key logs an ERROR, which is noise while `ai_enabled = false` | REL-2 infra | open-unblocked | backend-sr + devops-sr |
| AI (REL-2): per-account (or percentage) targeting for module flags, so `module_aiassist` can be turned on for a test account in production; today `cmd/flags` is environment-wide and the runbook uses a low global cost cap as the blast-radius limit | REL-2 infra | open-unblocked | backend-sr + architect |
| AI (REL-2): expose the remaining `AI_*` settings through `ai_settings` only if they need per-environment tuning (timeouts, retries, monthly scan/advice limits, `AI_MAX_INFLIGHT_PER_USER`, `AI_MAX_CONCURRENT_DECODES`, `AI_CONSENT_VERSION`); they run on the backend defaults | REL-2 infra | open-unblocked | devops-sr |
| AI (REL-2): log-based counter metrics + a dashboard for AI spend and refusals (429/503 by reason), if the log-match alerts are not enough once traffic exists | REL-2 infra | open-unblocked | devops-sr |

## Repository hygiene

| Item | Origin | Status | Owner agent |
|---|---|---|---|
| Close the open GitGuardian alerts in the GitGuardian dashboard (test secrets are now generated at runtime) | Coordinator note | blocked-on-owner | security + owner |

## Accepted risks

Recorded so nobody re-opens them by accident. Act only on the trigger.

| Risk | Origin | Trigger to act | Owner agent |
|---|---|---|---|
| Reminders definers reuse shared owners instead of a dedicated `cc_device_definer`: `claim_push_token` is owned by `cc_auth_definer`, `due_reminder_users` (feeds the `notification_log` exactly-once run) by `cc_worker_definer` (`20261021101000_reminders.sql`) | [#170](https://github.com/romodevx/control-contable/pull/170) security gate, pinned by `TestReminderFunctions_DefinerReach` | A second definer that reads or writes `devices`, or dynamic SQL in any `cc_auth_definer` function | db-sr + security |
| Flag cache-miss timing: a disabled route reads the DB once per TTL, a nonexistent one never does (tiny oracle) | [#19](https://github.com/romodevx/control-contable/pull/19) review FU1 | Flags become user-sensitive, or a pre-warm/background refresh is added for another reason | backend-sr |
| LG-3 condition (LG-1 security re-review): every passage read goes through the repository that joins corpus_versions (the cc_app passages policy is USING (true) for the GIN index); the lookup-by-key path gets the same draft/retired exclusion test as search | LG-1 security | closed: `TestSearch_ranksAndOnlyReadsActiveVersions`, `TestLookupByKeyOnlyReadsActiveVersion`, `TestRuleRefsRepositoryScopesResultsToActiveFiscalYearVersion` | backend-sr |
| LG-2 condition: `economic_activities_app_read` is USING (true), so cc_app can read draft rows; every current path joins the active catalog. Future readers must join the active catalog, with a draft-exclusion test (as for the LG-3 passages condition). | LG-2 code review | closed: `TestCatalog_appSeesOnlyActiveCatalogRowsAndLoaderCannotWriteFreely`, `TestCatalog_grantsRLSAndActiveOnlySearch`, `TestContract_getDeductibilityAdviceLegalGroundingUsesStoredActivityAndActiveDBCitations` | backend-sr |
| Generated Dart client: `TaxpayerUpdate.economic_activity` is `includeIfNull: false`, so the contract's `PATCH {"economic_activity": null}` (clear) cannot be built from the model; `ApiTaxpayersRepository.updateActivity` sends a fixed clear body. Fix the generator/normalizer for nullable `oneOf` fields on PATCH bodies, then drop the workaround | LG-2.5 | open | frontend-sr |
| LG-4.5 privacy notice: add the stored taxpayer activity (SAT code + user-confirmed label) and the activity-suggestion processing before `module_activity` is ON in production (LG-2.5 security L2) | LG-2.5 | open (LG-4.5) | product-owner + security |
| Giro step without AI consent still shows the description field (the plan says catalog only until consent); product decision to accept or hide it (LG-2.5 security L3) | LG-2.5 | open | product-owner |
| AI notice version change mid-flow: accepting fails once and the user must tap again (nothing is sent); retry with the fresh version transparently (LG-2.5 security L1) | LG-2.5 | open | frontend-sr |
| LG-2.5 test gaps: widget-level 403→accept flow, the POST create body asserted on the Dio wire (as PATCH is), and an Ajustes Actividad golden (LG-2.5 QA) | LG-2.5 | open | flutter |
| Grounded advice copy: a downgraded `incierto` can show the rules' positive reasons next to the uncertainty line; the CPA reviews the wording at LG-4.4 (with the LG-3.4 "Fundamento", version-stamp and activity-link strings, marked in `app_es.arb`) | LG-3.4 | open (LG-4.4) | product-owner + CPA |
| The API startup check requires `AI_EXTRACT_MODEL` to be a Haiku model when the real provider is configured (`AI_PROVIDER=anthropic` and a key; skipped otherwise since the LG epic gate) (`backend/cmd/api/aiassist.go`; owner decision: Haiku only for grounded advice). Changing the extraction model means revisiting that decision and the check; documented in [MODULE-aiassist §2.4a](MODULE-aiassist.md) | LG-3.3 | open (owner decision recorded) | backend-sr |
| LG-4.1b advisor-level live eval: run the real Advisor end-to-end against a seeded synthetic staging DB (rules, corpus, taxpayer) to measure the §8 verdict, curated-recall, precision and rules-only targets; required before `module_legalgrounding` is ON | LG-4 code review | blocked: owner's live-run approval and the CPA labels (LG-4.4) | qa-sr + backend-sr |
| LG CLI surface drift: `corpusload` uses `load -dry-run` and `verify-refs`, `activityload` has both `diff` and `load -dry-run` and calls its check `verify`; the CPA-reference validator exists twice (`legalcorpus/adapter/postgres.ValidateCPAReference`, `activitycatalog/loader.ValidateCPAReference`) and the 64-hex digest check is duplicated in both mains. Align the verbs and move the validators to `kernel` (not unsafe: owner DSN, CPA reference, digest and the production guard apply to both) | LG epic code review MINOR 4 | open | backend-sr |
| Stored taxpayer activity `source` is always `manual`: record `ai` when the user picks a suggestion, as the threat model (L4) specifies. Needs an additive contract field on `TaxpayerEconomicActivity`/`EconomicActivitySelection` so the client says the code came from a suggestion the server can match. Until then the threat model and MODULE-taxpayers must not promise `ai`. Before `module_activity` is ON in a shared environment | LG epic security L-1 | open | backend-sr + flutter |
| Activity suggestions need no taxpayer, so cheap verified accounts are the cheapest path to the $20/day global AI cap (`AI_GLOBAL_DAILY_COST_CAP_MICRO_USD`, shared by every AI operation; once reached, every user's AI calls answer 429 until the Mexico City day ends). Owner decides one of: alert on global-cap consumption by accounts without a taxpayer, a trial share of the global cap, or requiring a taxpayer before suggestions. Linked to the AI-4 L3 trial-cap row above. Before `module_activity` + AI is ON | LG epic security L-2 | blocked-on-owner | owner + backend-sr + security |
| Confirm zero data retention (ZDR) for the Anthropic API with the vendor (ADR-0015) and record the answer; giro text and stored activity labels reach the provider | LG epic security (owner-gated 5) | blocked-on-owner | owner |
| Load the real SAT Anexo 6 economic-activity catalog and the real SAT legal corpus (LG-2.1 ships tooling and synthetic fixtures only): CPA-reviewed diff and signed digest, then load → verify → approve → activate in staging, then production, per [deploy-gcp](../runbooks/deploy-gcp.md#load-and-activate-a-legal-corpus-version) and [legal-corpus-update](../runbooks/legal-corpus-update.md), with `cc_legal_loader` created first and the production guard (`APP_ENV`, `-confirm-production`, M-1 fixed). Required before `module_activity` or `module_legalgrounding` is ON | LG epic QA | blocked-on-owner (CPA review LG-4.4, owner approval per step) | owner + backend-sr |

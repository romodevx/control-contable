# PLAN — Epic RD: "Cobalto" redesign of the Flutter app

Status: **approved; RD-0..RD-10 done, RD-11 in progress** (2026-12-19) · Owner of the plan: @project-manager
(see §4.3 for the status per story)
Inputs: `docs/design/cobalto/*.dc.html` (27 artboards, 390×844, source of truth for the look),
`docs/design/DIRECTIONS.md` (A "Confianza sobria", superseded), `mobile/lib/core/theme/`,
PRD, MODULES, MODULE-*.md, FOLLOW-UPS, `origin/epic/AI-ai-assisted-capture` (not yet in `dev`).

## 1. Goal and non-goals

**Goal.** Ship the owner-approved direction "Cobalto" (approved 2026-12-16) on every screen of
the Flutter app, behind a client flag, with the five owner decisions below, without changing
any fiscal behavior, figure or contract semantics.

Owner decisions already made (not reopened here):
1. Bottom nav, 5 slots: **Inicio · Movimientos · Capturar (central) · Anual · Ajustes**.
   Movimientos merges Ingresos + Gastos with a Todos / Ingresos / Gastos filter.
2. Sign out moves to Ajustes; the taxpayer switcher sits at the top of Inicio.
3. Inicio "Este mes" shows IVA cobrado, IVA pagado and the worked equation
   *IVA cobrado − IVA pagado = IVA a pagar*.
4. The home hero shows "Valídalo con tu contador antes de pagar." instead of the due date.
5. Onboarding gets a new step 2 "¿A qué te dedicas?" (giro). Its backend/AI part is a separate
   epic (`PLAN-ai-legal-grounding.md`, @architect); here only the UI and its dependency.

**Non-goals.** New product features shown in the artboards but absent from the product (§7);
backend changes beyond the one additive contract field in §6; new tax logic; Subscriptions UI
(M7 is owner-blocked); AI backend (AI epic); giro backend (legal-grounding epic); a web client.

## 2. Principles

- **Behavior-preserving restyle.** Same routes' behavior, validations, forms (house rules in
  `~/.claude/rules/ui-forms-and-modals.md`), errors, undo, paywall, read-only access, flags per
  module. The only behavior changes are the five owner decisions. Anything else in an artboard
  that changes behavior is listed in §7 and cut or deferred.
- **Server figures only.** No amount is computed on the client; legend text comes from the
  server `legend` field (MODULE-tax-engine §2.3).
- **TDD.** Failing widget test first for every new widget/screen; goldens per screen at
  390×844 with text scale 1.0 and 2.0, light (and dark if Q2 = yes); flag ON and OFF suites.
- **Accessibility AA.** Contrast ≥ 4.5:1 text / 3:1 UI (unit test over token pairs, as today),
  targets ≥ 44×44 (`AppSizes.minTarget`; the central Capturar button included) and, since
  RD-11.1, ≥ 48×48 dp on the Cobalto bottom navigation (`AppSizes.cobaltoMinTarget`, Android's
  guideline; the old look keeps 44), system text
  scaling up to 200% without clipping, semantics labels on every icon-only control, amounts
  read as one phrase ("siete mil seiscientos sesenta pesos con sesenta centavos").
  - *Anual bars waiver (RD-8.1).* Twelve month slots cannot reach 48 dp wide on a 390–400 dp
    phone (each bar target is ~28 × 150 dp). The bars are a convenience duplicate: they are
    excluded from semantics (one labeled image, no tap action) and every month is also a row
    of the "Por mes" list, which is the accessible path: each row's target is ≥ 48 dp tall and
    the full list width. Asserted in `test/features/history/cobalto_anual_test.dart` (row size
    and the chart's semantics), with Android/iOS/labeled tap-target and contrast guidelines at
    text ×1.3 and ×2 on Anual and DetalleAnual.
- **Typography.** Bricolage Grotesque (headings, amounts, tabular figures) + Instrument Sans
  (body), bundled as assets with their OFL licenses (same pattern as Public Sans today).
- **Tokens, not hex.** Cobalto is a new `directions/cobalto.dart` (`AppTokens`), swapped through
  `designDirectionProvider`; widgets never read hex values.
- **Dark mode.** The artboards are light only. Open question Q2.

## 3. Delivery behind a client flag

- **Name:** `module_redesign_cobalto`. `ModuleKey` is a pattern (`^module_[a-z_]+$`), so no
  contract change; it rides the existing `GET /v1/flags` → `FlagsNotifier` → `useFlag` path.
- **Mechanism:**
  1. Migration seeds the flag OFF (same as every module flag), included in no preset at first;
     add it to the `demo_core` preset once RD-10 passes (done in RD-11.3: migration
     `20261219170000_redesign_cobalto_in_demo_core.sql`, also in `demo_monetization`, never in
     `demo_full`, which stays "every product module"). Local migration is pre-approved;
     applying it to a shared/remote DB needs owner approval.
  2. `AppModule.redesignCobalto('module_redesign_cobalto')`.
  3. `designDirectionProvider` watches the flag: ON → `cobalto`, OFF → `confianzaSobria`.
  4. Router: ON → new `StatefulShellRoute` with the 5-slot nav; OFF → current router untouched.
     Both share the same route paths so deep links (reminder push, `/estimate`) work either way.
  5. Screens whose layout changes get a Cobalto presentation widget selected at the route
     (`presentation/cobalto/…`); application/data layers are shared, never forked.
- **Fail-closed caveat:** flags default OFF until the first answer; `RouterFlags` already holds
  gated locations on the splash. RD-0.3 must make the theme wait on the same resolution so the
  user never sees the old look flash into the new one.
- **Rollback:** flag OFF (no release). **Cleanup:** after GA, remove the flag, the old direction
  and the old presentation widgets (follow-up `RD-FU-cleanup`).

## 4. Breakdown (epic `epic/RD-redesign-cobalto` from `dev`)

Owner agent "flutter" = Claude/Codex Flutter implementer (codex-task impl, medium). Estimates in
working days, best–worst. Each story is a `story/RD-n-*` branch; subtasks ≈ one branch, ≤ 2 h
of focused work each, split further at execution time if larger.

| ID | Story / subtask | Owner | Depends | Est. (d) |
|---|---|---|---|---|
| **RD-0** | **Foundations** | | — | **2.5–4** |
| RD-0.1 | ADR "Cobalto direction" (next free number ≥ 0017; the AI epic uses 0015–0016) (tokens, legend tint, flag, shell), DIRECTIONS.md section B, spec amendments (MODULE-dashboard hero/due date/trend, PRD US-D1) | architect, pm | — | 0.5 |
| RD-0.2 | Flag migration `module_redesign_cobalto` + `AppModule` entry + flag ON/OFF test helper | db-sr, flutter | 0.1 | 0.5 |
| RD-0.3 | `directions/cobalto.dart` light (+ dark per Q2), AA contrast tests, theme waits for flags | flutter | 0.1 | 1–1.5 |
| RD-0.4 | Bundle Bricolage Grotesque + Instrument Sans (OFL), licenses page, tabular figures | flutter | owner OK to download fonts | 0.25–0.5 |
| RD-0.5 | Golden harness: 390×844, text scale 1.0/2.0, flag ON/OFF, reuse existing golden setup | qa-sr | 0.3 | 0.25–0.5 |
| **RD-1** | **Shared Cobalto components** | | RD-0 | **2–3** |
| RD-1.1 | Hero card (deep cobalt), split-cents amount, ISR/IVA chips | flutter | | 0.5–0.75 |
| RD-1.2 | Legend block (restyled `EstimateLegend`, tinted, §8.1), CPA line | flutter | | 0.25 |
| RD-1.3 | Section card, list row (income/expense tile + sign + color), day headers | flutter | | 0.5 |
| RD-1.4 | Segmented filter, switch row, step header ("Paso n de 3"), AI badge, confidence chip | flutter | | 0.5–0.75 |
| RD-1.5 | Bottom nav with central Capturar (marigold ring), 44 px, semantics, badge-free | flutter | | 0.25–0.75 |
| **RD-2** | **Navigation shell** | | RD-1.5 | **1.5–2.5** |
| RD-2.1 | `StatefulShellRoute` (5 branches), state kept per tab, back behavior | flutter | | 0.75–1 |
| RD-2.2 | Capturar action sheet (gasto / ingreso; scan entry when `module_aiassist` ON) | flutter | | 0.25–0.5 |
| RD-2.3 | Deep links + flag OFF regression (old app bar actions intact) | flutter, qa-sr | | 0.5–1 |
| **RD-3** | **Inicio** | | RD-1, RD-2, RD-3.1 | **3–4.5** |
| RD-3.1 | Contract: additive `EstimateTotals.iva_components` (§6), ADR-0002 amendment, backend + contract tests, regen client | architect, backend-sr | RD-0.1 | 1–1.5 |
| RD-3.2 | Header switcher + access/trial banner + strong CPA banner (kept) | flutter | | 0.5 |
| RD-3.3 | Hero: total, ISR, IVA, withholdings line when > 0, saldo a favor and incomplete/informational states, "Valídalo…", legend under it | flutter | | 0.75–1 |
| RD-3.4 | "Este mes" + IVA equation (incl. retained IVA line, in-favor variant), legend under it | flutter | 3.1 | 0.5–1 |
| RD-3.5 | Quick actions, empty state, goldens all states | flutter | | 0.25–0.5 |
| **RD-4** | **Movimientos** | | RD-1, RD-2 | **2–3** |
| RD-4.1 | Merged list: two cursor streams merged by date (O(n) merge, O(page) memory), month switcher | flutter | | 1–1.5 |
| RD-4.2 | Filter Todos/Ingresos/Gastos, summary line, delete/undo, paywall, read-only | flutter | | 0.5–1 |
| RD-4.3 | Row → DetalleGasto / income edit; a11y + goldens | flutter | | 0.5 |
| **RD-5** | **Capture and record detail (manual)** | | RD-1 | **2–3** |
| RD-5.1 | AgregarIngreso (form restyle; withholding card kept) | flutter | | 0.75–1 |
| RD-5.2 | Capturar gasto manual form | flutter | | 0.75–1 |
| RD-5.3 | DetalleGasto (read view + Editar/Eliminar) | flutter | | 0.5–1 |
| **RD-6** | **AI capture screens** | | **AI epic merged to `dev`**, RD-5 | **1.5–2.5** |
| RD-6.1 | ConsentimientoIA restyle of the AI privacy notice | flutter | | 0.5 |
| RD-6.2 | Escaneando: progress, review with confidence chips, quota line | flutter | | 0.5–1 |
| RD-6.3 | Inline "¿Es deducible?" block in Capturar and DetalleGasto (with legend, §8.1) | flutter | | 0.5–1 |
| **RD-7** | **Estimate and monthly data** | | RD-1 | **1.5–2.5** |
| RD-7.1 | DetalleEstimado (breakdown screen restyle, due date stays here) | flutter | | 0.75–1 |
| RD-7.2 | DatosDelMes (tax inputs) and OpcionesRegimen | flutter | | 0.75–1.5 |
| **RD-8** | **Anual tab** | | RD-1, RD-2, Q3 | **3–4.5** |
| RD-8.1 | Anual overview: month bars from History, year totals, link to DetalleAnual, month → breakdown, "changed" marker kept | flutter | | 1–1.5 |
| RD-8.2 | DetalleAnual (annual estimate + breakdown) | flutter | | 0.75–1 |
| RD-8.3 | PagosPresentados, DeduccionesPersonales, NuevaDeduccion, ConstanciasSueldo (manual only) | flutter | | 1.25–2 |
| **RD-9** | **Ajustes and account** | | RD-1, RD-2 | **2–3** |
| RD-9.1 | Ajustes hub (account, taxpayers, plan status read-only, reminders, AI quota read-only, privacy, **Cerrar sesión**) | flutter | | 0.75–1 |
| RD-9.2 | Perfil (Mi cuenta) + delete account dialog | flutter | | 0.5 |
| RD-9.3 | Contribuyentes (tabs, regimes, archive/delete, edit name, correct RFC) | flutter | | 0.5–1 |
| RD-9.4 | Recordatorios (existing settings only) | flutter | | 0.25–0.5 |
| **RD-10** | **Auth and onboarding** | | RD-1 | **2–3** |
| RD-10.1 | Login, Registro, VerificarCorreo | flutter | | 0.75–1 |
| RD-10.2 | Alta (person type), identity step (no artboard: compose from components), Regímenes, review | flutter | | 1–1.5 |
| RD-10.3 | Giro step UI shell behind its own flag, wired when the legal-grounding API exists | flutter | **legal-grounding epic contract** | 0.25–0.5 |
| **RD-11** | **Hardening and rollout** | | RD-3…RD-10 | **1.5–2.5** |
| RD-11.1 | A11y audit (TalkBack/VoiceOver, 200% text, targets) and fixes | qa-sr, flutter | | 0.5–1 |
| RD-11.2 | Visual QA against artboards (`/qa`), preset E2E smoke ON/OFF | qa-sr | | 0.5–1 |
| RD-11.3 | Docs (DIRECTIONS, module docs, screenshots), flag in `demo_core` preset | doc-writer | | 0.25–0.5 |

**Totals:** 24.5–38 d of work; with +20% buffer **29–46 working days**. Confidence: medium-low
(27 screens, no prior Cobalto widgets, unknown golden churn). Not a commitment; re-estimate
after RD-1 with actuals.

### 4.1 Dependency graph

```
RD-0 ──► RD-1 ──► RD-2 ──► RD-3 ◄── RD-3.1 (backend, parallel from RD-0.1)
                   │  └──► RD-4, RD-8, RD-9
                   ├─────► RD-5 ──► RD-6 ◄── AI epic merged to dev
                   ├─────► RD-7
                   └─────► RD-10 (RD-10.3 ◄── legal-grounding contract)
RD-3..RD-10 ──► RD-11 ──► epic PR to dev (owner approval)
```

- **Critical path:** RD-0.1 → RD-0.3 → RD-1 → RD-2 → RD-3 → RD-11
  (≈ 10.5–17 d of the total). RD-3.1 runs on the backend in parallel and must land before RD-3.4.
- **Parallel lanes** (Codex, clear file boundaries): RD-4 / RD-5+RD-7 / RD-8 / RD-9 / RD-10 once
  RD-1 is merged; RD-3.1 on the backend from day 1.
- **External dependencies:** RD-6 needs `epic/AI-ai-assisted-capture` merged to `dev` (its
  widgets `ai_scan_action`, `ai_draft_review`, `ai_advice_action`, `ai_privacy_link` are what
  get restyled). RD-10.3 needs the legal-grounding contract. If either slips, RD-11 and the epic
  PR go without them; they follow as separate story PRs behind their flags.

### 4.2 Milestones and environments

| M | Content | Exit |
|---|---|---|
| M1 | RD-0 + RD-1 + RD-2 | Shell navigable with flag ON in dev; flag OFF goldens unchanged |
| M2 | RD-3, RD-4, RD-5, RD-7 | Daily loop (home, list, capture, estimate) in Cobalto |
| M3 | RD-8, RD-9, RD-10 | Every non-AI screen done |
| M4 | RD-6 (after AI epic), RD-11 | Gates (qa-sr, code-reviewer, tech-lead) → **owner approval** merge to `dev` |
| M5 | Flag ON in staging → production | Security + tech-lead flag gates, **owner approval** per environment |

### 4.3 Status per story (2026-12-19)

| Story | Status | Merged as |
|---|---|---|
| RD-0 Foundations | done | #258 |
| RD-1 Shared Cobalto components | done | #263 |
| RD-2 Navigation shell | done | #269 |
| RD-3 Inicio | done | #278 |
| RD-4 Movimientos | done | #285 |
| RD-5 Capture and record detail | done | #290 |
| RD-6 AI capture screens | done | #294 |
| RD-7 Estimate and monthly data | done | #295 |
| RD-8 Anual tab | done | #299 |
| RD-9 Ajustes and account | done | #305 |
| RD-10 Auth and onboarding (RD-10.3 Giro is a shell until LG-2.5) | done | #304 |
| RD-11.1 A11y audit and fixes | done in code; the TalkBack/VoiceOver pass is the owner's ([checklist](../qa/cobalto-a11y-checklist.md)) | `feature/RD-11-a11y-docs` |
| RD-11.2 Visual QA (`/qa`) and preset E2E smoke ON/OFF | open | — |
| RD-11.3 Docs and `demo_core` preset | done | `feature/RD-11-a11y-docs` |

RD-11.1 in short: the Cobalto bottom nav slots are ≥ 48 dp (Android) at every text scale and
the Anual tab runs the Android/iOS/labeled target and contrast guidelines as the tab at
×1, ×1.3 and ×2 (the page-mode workaround is gone); every Cobalto screen runs the same four
guidelines at text ×2 in light and dark (`mobile/test/features/cobalto_a11y_sweep_test.dart`,
plus the onboarding steps, auth and "Nuevo régimen" suites); "Nuevo régimen" in Ajustes gets
the Cobalto page header; one shared initials avatar. Overflows found at ×2 and fixed: the
Contribuyentes inline edit rows, the Cobalto page header's trailing action, the old
pre-dashboard Home. Decision: Registro and the Giro description keep no unsaved-changes guard
(nothing is saved until submit, the password must not linger, the description is never sent;
same as the old screens), covered by dirty-path tests.

Screens for review: the committed goldens are the screenshots (light, text ×1 and ×2, dark,
390×844), e.g. `mobile/test/features/home/goldens/inicio_payable_light_x1_0.png`,
`…/movements/goldens/movements_todos_light_x1_0.png`,
`…/capture/goldens/expense_form_light_x1_0.png`,
`…/tax_engine/goldens/detalle_estimado_light_x1_0.png`,
`…/annual/goldens/anual_light_x1_0.png`, `…/home/goldens/ajustes_light_x1_0.png`,
`…/taxpayers/goldens/alta_light_x1_0.png`. `docs/` keeps no images, so none are copied.

## 5. Design file → current Flutter screen → story

| Artboard | Current Flutter file(s) (`mobile/lib/features/…`) | Story |
|---|---|---|
| Inicio | `home/presentation/home_screen.dart`, `dashboard/presentation/dashboard_home.dart`, `dashboard_hero.dart`, `month_card.dart`, `quick_actions.dart`, `access_banner.dart` | RD-3 |
| Movimientos | `incomes/presentation/incomes_screen.dart`, `income_list_view.dart`, `expenses/presentation/expenses_screen.dart`, `expense_list_view.dart`, `core/records/*` | RD-4 |
| AgregarIngreso | `incomes/presentation/income_form_screen.dart`, `income_form_page.dart`, `income_form_fields.dart`, `income_withholding_card.dart`, `income_edit_screen.dart` | RD-5.1 |
| Capturar | `expenses/presentation/expense_form_screen.dart`, `expense_form_page.dart`, `expense_form_fields.dart` (+ AI `ai_scan_action.dart`, `ai_advice_action.dart`) | RD-5.2, RD-6.3 |
| DetalleGasto | `expenses/presentation/expense_edit_screen.dart`, `expense_delete_action.dart` | RD-5.3 |
| Escaneando | AI `ai_assist/presentation/ai_draft_review.dart`, `application/ai_scan_controller.dart` | RD-6.2 |
| ConsentimientoIA | AI `ai_assist/presentation/ai_privacy_link.dart` (notice sheet) | RD-6.1 |
| DetalleEstimado | `tax_engine/presentation/breakdown_screen.dart`, `breakdown_view.dart`, `estimate_screen.dart`, `estimate_totals_card.dart` | RD-7.1 |
| DatosDelMes | `tax_engine/presentation/tax_inputs_screen.dart`, `tax_inputs_form_page.dart`, `tax_input_fields.dart` | RD-7.2 |
| OpcionesRegimen | `taxpayers/presentation/settings/regime_options_screen.dart`, `regime_options_form.dart`, `regime_options_step.dart` | RD-7.2 |
| Anual | `history/presentation/history_screen.dart`, `history_year_view.dart`, `history_year_totals.dart`, `annual/presentation/annual_entry_button.dart` | RD-8.1 |
| DetalleAnual | `annual/presentation/annual_screen.dart`, `annual_view.dart`, `annual_breakdown_screen.dart`, `annual_headline_card.dart` | RD-8.2 |
| PagosPresentados | `annual/presentation/filed_payments_screen.dart`, `filed_payments_form.dart` | RD-8.3 |
| DeduccionesPersonales | `annual/presentation/personal_deductions_screen.dart`, `deductions_summary.dart` | RD-8.3 |
| NuevaDeduccion | `annual/presentation/personal_deduction_form_page.dart`, `personal_deduction_fields.dart` | RD-8.3 |
| ConstanciasSueldo | `annual/presentation/salary_statements_screen.dart`, `salary_statement_sheet.dart` | RD-8.3 |
| Ajustes | new hub; today: app-bar actions in `home_screen.dart`, `auth/presentation/sign_out_button.dart`, `account_button.dart` | RD-9.1 |
| Perfil | `auth/presentation/profile_screen.dart`, `profile_form.dart`, `delete_account_section.dart`, `delete_account_dialog.dart` | RD-9.2 |
| Contribuyentes | `taxpayers/presentation/settings/taxpayer_settings_screen.dart` (+ `regimes_section`, `manage_section`, `data_section`), `taxpayer_switcher_sheet.dart` | RD-9.3 |
| Recordatorios | `reminders/presentation/reminders_screen.dart`, `reminders_view.dart`, `upcoming_due_dates_section.dart` | RD-9.4 |
| Planes | `core/access/paywall_sheet.dart` only; no plans screen exists (M7 blocked) | deferred (§7) |
| Login | `auth/presentation/login_screen.dart`, `login_fields.dart` | RD-10.1 |
| Registro | `auth/presentation/register_screen.dart`, `register_fields.dart`, `consents_section.dart` | RD-10.1 |
| VerificarCorreo | `auth/presentation/verify_email_screen.dart`, `code_step_form.dart`, `resend_code.dart` | RD-10.1 |
| Alta | `taxpayers/presentation/onboarding_screen.dart`, `person_type_step.dart` (+ `identity_step.dart`, no artboard) | RD-10.2 |
| Giro | new step in `onboarding_screen.dart` / `application/onboarding_flow.dart` | RD-10.3 |
| Regimenes | `taxpayers/presentation/regimes_step.dart`, `regime_list.dart`, `regime_selection_field.dart`, `review_step.dart` | RD-10.2 |

## 6. Data and API gaps implied by the designs

| Design element | Today | Gap / decision |
|---|---|---|
| Inicio "IVA cobrado / IVA pagado" | `DashboardMonth` has only `income_cents`, `expense_cents`. Per-regime `estimate.regimes[].iva_components` has `charged_collected_cents`, `creditable_paid_cents`, `withheld_from_taxpayer_cents`, `definitive_excluded_cents`; the payable IVA is netted per taxpayer (`totals.iva`, LIVA 5-D) | **Contract change (RD-3.1):** additive `EstimateTotals.iva_components` (taxpayer-level, same four fields + `prior_favor_applied_cents` if the engine applies one). Additive, but the schema is `x-frozen` → ADR-0002 amendment + hash update. Client never sums regimes itself (rounding and netting would drift from `totals.iva`) |
| Equation *cobrado − pagado = a pagar* | Incomplete for users with IVA retained by personas morales (the AgregarIngreso artboard itself shows "Retención de IVA (2/3)") and for 625 definitive IVA | Render "− IVA que te retuvieron" (and excluded) lines when > 0, and "= IVA a favor" when `outcome = in_favor`; never hardcode "(16%)" (8% border, 0%, exempt exist) |
| Movimientos "Todos" | Separate cursor-paginated incomes and expenses endpoints | No contract change: client merges the two streams by date. Follow-up `RD-FU-movements-endpoint` only if p95 or paging UX fails in RD-11 |
| Anual month bars "Pagado / Estimado", "Ya pagaste $…" | History gives estimated ISR+IVA per month; filed payments are **ISR only** per regime (`filed-payments`) | Default: all bars "Estimado" from History; drop "Pagado" and "Ya pagaste" until an ISR+IVA paid ledger exists (Q3) |
| Anual "Declaración anual · Disponible en abril" | Annual estimate is available any time | Keep the existing behavior: always openable; copy "Se presenta en abril" |
| Ajustes "Asistente con IA" switch + "usaste 3 de 10" | AI epic has `GET /v1/me/ai-quota`, consent, no per-user off switch | Show quota read-only; switch deferred (needs consent withdrawal endpoint) |
| Ajustes / Contribuyentes "Actividad · Editar" | No giro field | Hidden until the legal-grounding epic ships it |
| Recordatorios "1/3/7 días antes", "Correo" channel | Settings: `enabled`, `early_day` (day of month), `on_due_date`, `send_time`, `show_amounts`; push only | Keep the existing fields restyled; days-before and email are cut (§7) |
| Escaneando quota line, Capturar AI fill | AI epic endpoints | No gap once the AI epic is in `dev` |

## 7. Designed items that are not existing features (cut or defer)

Verified against `docs/api/openapi.yaml` and `mobile/lib`. Each goes to FOLLOW-UPS.md as
"deferred from RD"; none is built in this epic.

| Item (artboard) | Status in product | Action |
|---|---|---|
| Cambiar contraseña (Perfil) | No endpoint | Cut → follow-up (with password reset) |
| Sesiones y dispositivos (Perfil) | No sessions endpoint (`/v1/devices` is push tokens only) | Cut → follow-up |
| Exportar mis datos (Perfil) | No endpoint | Cut → follow-up (ARCO/LFPDPPP value, owner to prioritize) |
| ¿Olvidaste tu contraseña? (Login) | Password reset is "Should", not built (MODULE-auth) | Cut → existing follow-up |
| Show/hide password toggle (Login) | UI only | Keep (no behavior change) |
| Planes screen: monthly $299 + annual $2,990, "2 meses gratis", Restaurar compras | M7 blocked on owner (pricing OB1, RevenueCat, stores); PRD lists weekly/monthly/yearly | Defer to M7; Ajustes shows plan status read-only and no "Ver planes" until M7 |
| Plan perks "300 escaneos…" | Matches AI quotas (owner 2026-12-11) | Kept as copy only inside M7 |
| AI on/off switch (Ajustes) | Not in AI epic | Defer (see §6) |
| Reminders: email channel, 1/3/7 days before, "9:00" default | Push only; `early_day`; default 10:00 | Cut; restyle existing settings |
| Scan in NuevaDeduccion and ConstanciasSueldo | AI epic covers income/expense forms only | Cut the scan entry; manual forms restyled |
| "Actividad" / giro display and edit | Legal-grounding epic | Hidden until that epic |
| Face ID / biometrics | Not in artboards, not in code | Nothing to do (noted because it was asked) |

## 8. Legal and product conflict check

### 8.1 Mandatory legend — designs do NOT comply
Rule (PRD §6, DIRECTIONS "Mandatory legend", MODULE-dashboard §2.3, MODULE-tax-engine §2.3):
exact text, server field, **tinted block directly under every estimate**, never hidden or
collapsed. Findings in the artboards:

| Artboard | Problem |
|---|---|
| Inicio | Plain 12 px muted text, untinted, at the bottom after "Este mes", not under the hero |
| DetalleEstimado, DetalleAnual, DatosDelMes | Present but untinted 12 px plain text; in DetalleAnual after the CPA note |
| Anual | Missing under "Impuestos del año" and the month bars (estimates) |
| OpcionesRegimen | Missing under the "IVA a pagar" worked example (real figures) |
| Capturar, DetalleGasto ("¿Es deducible?") | Missing; the AI epic requires the legend with the advice |

**Fix (RD-1.2, applied in every story):** the existing `EstimateLegend` stays the only legend
widget, restyled for Cobalto as a tinted block (proposal: bg `#EEF1FD`, text `#14267F`, contrast
≈ 12:1; marigold stays reserved for the Capturar ring), body size ≥ 14 sp and scaling, its own
semantics container, placed immediately under each estimate figure block (under the hero
**and** under the IVA equation on Inicio). A widget test per screen asserts "legend is the next
sibling after each figure block". Q1 confirms the tint.

### 8.2 Due date removed from the home hero
- PRD US-D1 does not require the due date; **MODULE-dashboard does** (totals row and §3 copy
  "Vence el 17 de …") → spec amendment in RD-0.1.
- Reminders do **not** cover it: they are opt-in and off by default (PRD US-R1). Users without
  reminders would not see the date on Home.
- Mitigation inside the owner's decision: the due date stays in DetalleEstimado ("Vence el 17 de
  enero", one tap from the hero), in Recordatorios ("Próximos vencimientos") and in the Anual
  month detail; `due_date` stays in the contract and `FiguresFingerprint`. No date on Home.

### 8.3 Other conflicts
- **Trend chart.** PRD US-D1 requires a 6–12 month trend on Home; Inicio has none. Proposal: the
  Anual month bars are the trend (same History data). PRD amendment → Q4.
- **Strong CPA banner** (`cpa_review_pending`) is not in Inicio; "Valídalo con tu contador" does
  not replace it. Keep the banner when present (RD-3.2).
- **Hero states** missing in the artboard: "Retenciones a enterar" line, saldo a favor,
  incomplete ("Completa tus datos"), informational, no-regime, trial/read-only banner, empty
  state. All kept with Cobalto styling (RD-3.3, RD-3.5).
- **Copy register.** MODULE-dashboard asks formal impersonal copy; artboards use "tú"
  ("Valídalo", "Pagas"). The owner approved the "tú" copy with the designs; amend the spec in
  RD-0.1 and keep it consistent app-wide.
- **12 px secondary text** throughout the artboards: allowed for captions, but legal text
  (legend, "Orientación general, no es asesoría fiscal", "sujeto a confirmación") goes ≥ 14 sp.

## 9. Risk register

| Risk | P | I | Mitigation | Owner |
|---|---|---|---|---|
| Golden churn across 27 screens slows every PR | H | M | One golden harness (RD-0.5); goldens per story, not per subtask; tolerance on fonts | qa-sr |
| AI epic merges late or changes its widgets | M | M | RD-6 isolated; epic PR can ship without it behind `module_aiassist` | eng-manager |
| IVA equation shows a wrong identity for retained/definitive IVA | M | H | Server field (RD-3.1), conditional lines, golden cases with PM client retention and 625 | architect, qa-sr |
| Legend regressions (moved or hidden) | M | H | Single widget + sibling assertion test per screen; code-review checklist item | tech-lead |
| Two navigation models (flag ON/OFF) diverge | M | M | Shared paths; flag OFF regression suite in CI until cleanup | flutter |
| Old-look flash before flags resolve | M | L | Theme waits for `RouterFlags.isResolved` (RD-0.3) | flutter |
| Splash in the old look; mid-session flag flip | M | M | The boot splash renders in the old direction until flags resolve (accepted). A resume refresh can flip `module_redesign_cobalto` mid-session (a failed boot fetch answers OFF): the theme follows live, and **RD-2 must handle the flip** in the shell swap (keep the location, no crash) | flutter |
| Text scaling 200% breaks hero/nav layouts | M | M | Goldens at 2.0 from RD-1; nav labels wrap/ellipsis rules | flutter |
| Font download counts as third-party install | L | L | Ask owner once in RD-0.4; OFL licenses in `assets/fonts` | project-manager |
| Scope creep from artboards (§7) | M | M | §7 is the cut list; anything new needs owner OK | product-owner |

## 10. Open questions for the owner (decidable)

- **Q1 Legend tint.** The designs break the mandatory-legend rule (§8.1). Fix with a cobalt-tinted
  block (`#EEF1FD` / `#14267F`) under every estimate? *Recommended: yes.* (Alternative: the old
  amber tint, which clashes with "marigold only on Capturar".)
- **Q2 Dark mode.** Ship Cobalto light-only (force light while the flag is ON) or derive a Cobalto
  dark set (+1.5–2.5 d, AA-checked, screenshots for your review)? *Recommended: derive dark, since
  the app supports dark today and forcing light is a regression.*
- **Q3 Anual "Pagado / Ya pagaste".** No ISR+IVA paid data exists. Show every month as
  "Estimado" and drop "Ya pagaste" for now? *Recommended: yes; follow-up for a paid ledger.*
- **Q4 Trend chart.** Accept that the Home trend moves to the Anual tab (PRD US-D1 amendment)?
  *Recommended: yes.*

Also needs a yes/no at plan approval: the §7 cut list as is, and downloading the two OFL fonts.

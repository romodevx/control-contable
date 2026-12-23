# ADR-0018 — Cobalto design direction

| Field | Value |
|---|---|
| Status | **Accepted** (owner approved 2026-12-18) |
| Date | 2026-12-18 |
| Related | [PLAN-redesign-cobalto.md](../project-specs/PLAN-redesign-cobalto.md), [DIRECTIONS.md](../design/DIRECTIONS.md), ADR-0002, ADR-0017 |
| Owner | architect |

## Context

The owner approved the Cobalto visual direction and 27 mobile artboards on 2026-12-18. The
existing Flutter app uses Confianza sobria. Cobalto must restyle the app while preserving
existing routes, validation, fiscal behavior, server figures, access rules, and module flags;
the approved product changes are documented in the redesign plan. The screen designs also
include ideas that are not current product features, so the plan's §7 cut list is deferred to
FOLLOW-UPS.

## Decision

- Adopt Cobalto as the chosen mobile design direction. Use ground `#F3F5FB`, ink `#0F1A3D`,
  cobalt `#2340C8`, and deep cobalt `#14267F`. Marigold `#F2A900` is reserved for the ring
  around the central Capturar action. Widgets consume design tokens, not literal colors.
  *Amended 2026-12-23:* the brand system v1.0 (`docs/design/BRAND.md`) sets the full token
  values, and the Capturar ring is now the logo's vermillion `#EF482A`.
- Use Bricolage Grotesque for headings and prominent amounts, and Instrument Sans for body and
  UI text. Bundle both fonts with their OFL licenses so the app works offline.
- Use a five-slot bottom navigation: **Inicio · Movimientos · Capturar · Anual · Ajustes**.
  Capturar is the central action; Movimientos combines income and expense lists.
- Keep the mandatory estimate legend directly under every estimate in a tinted block:
  background `#EEF1FD`, text `#14267F`. Its text continues to come from the server's `legend`
  field. On Inicio, place it under the hero estimate and under the IVA equation estimate.
- Support Cobalto dark mode with a separately defined, contrast-checked token set.
- Gate the redesign with the client flag `module_redesign_cobalto`, using the existing
  `GET /v1/flags` → `FlagsNotifier` → `useFlag` path. Seed the flag OFF and exclude it from
  presets until RD-10 passes; then include it in `demo_core`. Map it to
  `AppModule.redesignCobalto` and switch `designDirectionProvider` between Cobalto and
  Confianza sobria. Keep the old direction and presentation available for rollback.
- With the flag ON, use a new `StatefulShellRoute` with four branches plus the Capturar action
  (see Implementation note (RD-2)) and preserved tab state.
  With it OFF, leave the current router unchanged. Both shells share route paths so deep links
  continue to work. Select Cobalto presentation widgets at routes while sharing application
  and data layers. Wait for flag resolution before showing the selected theme to avoid a flash
  of the old appearance.
- On Inicio, remove the due date from the hero and show “Valídalo con tu contador antes de
  pagar.” Keep the due date in DetalleEstimado and Recordatorios. Move the trend chart from
  Inicio to Anual. Label annual month bars “Estimado” until paid ISR+IVA data exists. Show the
  worked IVA equation and any applicable retained or excluded IVA lines without client-side
  tax calculations.
- Defer the §7 cut items in the plan to FOLLOW-UPS; do not add them to this redesign scope.

## Alternatives considered

- **B · Fintech cálido:** warmer clay palette and softer shapes. Not selected because Cobalto
  better meets the owner's preference for a distinctive, polished financial product.
- **C · Minimal claro:** ledger-like black and white with green accent and monospaced amounts.
  Not selected because its sparse presentation feels less approachable for the product's
  audience.
- **Full rewrite without a flag:** rejected because it removes the immediate rollback path and
  would require replacing the current router and presentation in one release.

## Consequences

- The redesign needs token and dark-mode implementation, bundled font assets, a four-branch
  shell plus the Capturar action, and flag ON/OFF coverage. The flag must remain OFF by default until rollout is
  approved through the existing flag process.
- Presentation widgets may change, but fiscal logic, API semantics, shared domain/application
  layers, and server-owned figures remain unchanged. The IVA summary requires the additive
  taxpayer-level contract field specified in PLAN-redesign-cobalto §6 and its amendment to
  ADR-0002.
- The trend is available from Anual rather than Inicio; annual figures are explicitly marked
  as estimates. The due date remains reachable from the estimate detail and reminders.
- The deferred artboard features remain tracked outside the redesign scope in FOLLOW-UPS.

## Implementation notes

Recorded while building RD-0 and RD-1 (PLAN-redesign-cobalto); they refine the Decision without
changing it.

- **Muted text.** The artboard muted `#6B7491` is 4.25:1 on the ground `#F3F5FB` and fails AA.
  Light muted is darkened along the same hue: first to `#676F8B` (RD-0), then to `#646C88`
  (RD-1.0) so it also passes on the legend tint `#EEF1FD` (4.61:1; 4.77:1 on ground, 5.19:1 on
  surface). `theme_tokens_test` locks every documented pair, `muted/legendBg` included.
- **Variable fonts.** Bricolage Grotesque and Instrument Sans ship as one variable TTF each.
  `AppTypography.variableWeight` makes the text theme set the `wght` axis as well as
  `fontWeight`, because `FontWeight` alone does not move a variable face.
- **Goldens on macOS only.** Text rasterization differs between hosts, so the golden harness
  skips goldens off macOS and the Linux CI does not run them. They gate only local runs on a
  Mac; a macOS CI job is tracked in FOLLOW-UPS.
- **Boot splash.** Until the flags resolve, only the boot splash is drawn, in the old direction.
  A mid-session flags refresh can flip the direction; RD-2 must handle that flip in the shell.

### Implementation note (RD-2)

The five-slot bottom navigation is unchanged. Behind it, the `StatefulShellRoute` has four
stateful branches (Inicio, Movimientos, Anual, Ajustes). Capturar is an action: it opens a
sheet and has no location and no state to keep, so it has no branch.

## Rollback

Turn `module_redesign_cobalto` OFF. The existing router, Confianza sobria direction, and
current presentation remain available without a release rollback. After general availability,
remove the flag and old presentation only through the separately tracked cleanup follow-up (`RD-FU-cleanup` in [FOLLOW-UPS](../project-specs/FOLLOW-UPS.md)).

# Cobalto redesign: manual screen reader checklist (RD-11.1)

The widget suites check what a machine can check on every Cobalto screen: Android 48 dp,
iOS 44 pt and labeled tap targets, and text contrast, at text ×2 in light and dark
(`mobile/test/features/cobalto_a11y_sweep_test.dart` and the onboarding, auth and
"Nuevo régimen" suites). They cannot hear reading order, announcements or where focus lands.
This pass is the owner's, once per platform, before `module_redesign_cobalto` is ON in a shared
environment (FOLLOW-UPS, RD-11.1 row).

## Setup

- A debug or profile build against a local API with the `demo_core` preset
  (`make -C backend flags ARGS="apply-preset demo_core"`, which turns the redesign ON).
- Android: TalkBack on, font size and display size at their largest (≈ 200 %).
- iOS: VoiceOver on, Larger Accessibility Sizes at the largest step.
- Walk once in light and once in dark mode.

## Every screen

- [ ] Swiping goes top to bottom in reading order; nothing is skipped or read twice.
- [ ] The page title is announced as a heading.
- [ ] Every icon-only control says what it does ("Regresar", "Cerrar", nav slots).
- [ ] Amounts are read as one phrase ("siete mil seiscientos sesenta pesos con sesenta
      centavos"), never digit by digit or split at the cents.
- [ ] The estimate legend is read right after the figures it qualifies.
- [ ] Nothing is cut off or overlaps at the largest text size; long labels wrap.

## Per area

- [ ] **Bottom nav**: five slots, each read with its name and "seleccionado" on the active
      one; Capturar opens the capture sheet; double tap works on every slot.
- [ ] **Inicio**: the taxpayer header reads "Contribuyente activo: …. Cambiar" and opens the
      switcher; the hero reads "Valídalo con tu contador antes de pagar."
- [ ] **Movimientos**: the Todos / Ingresos / Gastos filter reads its selected state; each row
      reads concept, amount with sign and date as one item.
- [ ] **Capturar / Agregar ingreso**: field errors are announced when saving; the close cross
      asks before discarding typed data.
- [ ] **Anual**: the bar chart is one labeled image (no per-bar targets); each "Por mes" row is
      one item and opens its month; back from a month announces its state.
- [ ] **DetalleEstimado / Cómo se calcula / Tus datos fiscales**: lines read in order; "Tus
      datos" is reachable at the largest text size.
- [ ] **Ajustes**: the account card reads "Mi cuenta: name, email"; Cerrar sesión confirms.
- [ ] **Contribuyentes / Nuevo régimen**: inline edit actions are reachable and named; the
      Nuevo régimen back goes one step at a time.
- [ ] **Login / Registro / VerificarCorreo**: the one-time code autofills; "Enviar otro
      código" announces the wait and the result.
- [ ] **Alta (onboarding)**: "Paso n de m" is read once per step; the Giro step can be skipped.
- [ ] **AI scan sheet** (with `module_aiassist`): the consent sheet reads the whole notice;
      confidence chips are read with their words, not only their color.

Record the device, OS version, date and anything that failed in the RD-11 QA review.

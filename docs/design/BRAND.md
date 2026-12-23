# Kontla — Brand identity & design system v1.0

Source of truth for every design, component, interface and visual-communication decision in
Kontla (owner, 2026-12-23). It is kept below in the owner's words (Spanish). The section
"Implementation map" at the end says where each part lives in the code.

Related: ADR-0020 (name), `docs/design/DIRECTIONS.md` (directions), the logo in
`docs/design/kit/01-Pliegue/` (the owner's brand kit, route 01 "Pliegue").

---

## 01. Identidad de marca

- Nombre: Kontla
- Asistente virtual: Kontlita
- País de origen: México
- Idioma: Español de México (es-MX)
- Moneda: MXN
- Categoría: Fintech / Educación fiscal / Inteligencia artificial
- Eslogan: **Saber cuánto. Entender por qué.**
- Propósito: Que nadie tenga que pagar impuestos a ciegas.
- Misión: Democratizar el conocimiento fiscal en México, transformando la complejidad de los
  impuestos en información clara, accesible y comprensible, para que cada persona pueda tomar
  decisiones informadas, conscientes y autónomas sobre su dinero.
- Personalidad: inteligente, cercana, confiable, educativa, transparente, moderna, profesional,
  tranquilizadora, orgullosamente mexicana.
- Valores: educación, claridad, autonomía, transparencia, identidad mexicana.

## 02. Dirección de arte

Estilo visual: Contemporary Mexican Fintech. Minimalismo editorial. Premium, humano, limpio y
funcional.

Inspiración conceptual: códices mexicanos; papel amate; geometría prehispánica reinterpretada;
pliegues geométricos; pigmentos naturales mexicanos; el conocimiento como elemento de
transformación.

Utilizar la geometría del logotipo como recurso gráfico secundario en ilustraciones, fondos,
transiciones y elementos decorativos.

Referencias de experiencia visual (solo principios de diseño, identidad propia): Stripe por su
claridad visual; Linear por su precisión; Apple por su simplicidad; Nubank por su cercanía;
Duolingo por su capacidad educativa.

Evitar: estética gubernamental; apariencia de despacho contable tradicional; tablas
excesivamente densas; diseño bancario anticuado; fotografía corporativa genérica; degradados
excesivos; glassmorphism excesivo; efectos neón; sombras demasiado pronunciadas; emojis como
iconografía de interfaz; estereotipos mexicanos; saturación de elementos decorativos;
apariencia de plantilla genérica generada por IA.

## 03. Paleta principal — Cobalto mexicano

| Token | Hex |
|---|---|
| PRIMARY 50 | `#EEF2FF` |
| PRIMARY 100 | `#DFE6FF` |
| PRIMARY 200 | `#C4D0FF` |
| PRIMARY 300 | `#AABCFF` |
| PRIMARY 400 | `#718BFF` |
| PRIMARY 500 | `#4562E8` |
| PRIMARY 600 | `#2340C8` |
| PRIMARY 700 | `#1B33A6` |
| PRIMARY 800 | `#14267F` |
| PRIMARY 900 | `#101E61` |
| PRIMARY 950 | `#0F1A3D` |

- Color principal de marca: `#2340C8` — Azul cobalto.
- Color secundario: `#14267F` — Añil profundo.
- Color institucional oscuro: `#0F1A3D` — Azul noche.

Utilizar el azul cobalto para acciones principales, elementos interactivos, identidad y
navegación activa.

## 04. Paleta complementaria mexicana

| Token | Hex |
|---|---|
| VERMILLION | `#EF482A` |
| AMATE | `#FFF6E9` |
| JADE | `#087354` |
| JADE LIGHT | `#66E2B3` |
| OBSIDIAN | `#0B1230` |
| INDIGO | `#14267F` |

- El bermellón será un acento visual utilizado con moderación en ilustraciones y elementos de
  marca.
- El color amate se utilizará en contenido educativo, secciones editoriales y elementos de apoyo.
- El jade se utilizará para estados positivos.

Distribución visual orientativa: 70% superficies neutras; 20% azules institucionales; 7% colores
complementarios; 3% detalles de acento.

## 05. Light mode

| Token | Hex |
|---|---|
| background | `#F3F5FB` |
| backgroundAlt | `#EEF2FF` |
| surface | `#FFFFFF` |
| surfaceSecondary | `#F8F9FD` |
| surfaceElevated | `#FFFFFF` |
| textPrimary | `#0F1A3D` |
| textSecondary | `#495878` |
| textMuted | `#5E6B85` |
| textInverse | `#FFFFFF` |
| primary | `#2340C8` |
| primaryHover | `#1B33A6` |
| primaryPressed | `#14267F` |
| primaryForeground | `#FFFFFF` |
| border | `#DFE5F1` |
| borderSubtle | `#E9EDF5` |
| borderStrong | `#7986A4` |
| focusRing | `#2340C8` |
| success | `#087354` |
| successBackground | `#E3F7EF` |
| warning | `#895000` |
| warningBackground | `#FFF3D6` |
| error | `#B42338` |
| errorBackground | `#FDE8EC` |
| info | `#2340C8` |
| infoBackground | `#EEF2FF` |

## 06. Dark mode

| Token | Hex |
|---|---|
| background | `#0B1230` |
| backgroundAlt | `#101936` |
| surface | `#151F43` |
| surfaceSecondary | `#1B2850` |
| surfaceElevated | `#202E58` |
| textPrimary | `#F3F5FB` |
| textSecondary | `#B9C6E6` |
| textMuted | `#9BAACB` |
| textInverse | `#0B1230` |
| primary | `#AABCFF` |
| primaryHover | `#C4D0FF` |
| primaryPressed | `#91A8FF` |
| primaryForeground | `#0B1230` |
| border | `#30406B` |
| borderSubtle | `#25335C` |
| borderStrong | `#7184AE` |
| focusRing | `#AABCFF` |
| success | `#66E2B3` |
| successBackground | `#103B35` |
| warning | `#FFD081` |
| warningBackground | `#403316` |
| error | `#FF9AA9` |
| errorBackground | `#481F31` |
| info | `#AABCFF` |
| infoBackground | `#1D3066` |

Evitar el negro puro como fondo principal. Mantener profundidad mediante diferentes niveles de
superficies en azul noche.

## 07. Tipografía

- Fuente principal: **Bricolage Grotesque** — encabezados, títulos, hero sections, mensajes
  destacados, identidad editorial. Pesos 500, 600, 700, 800.
- Fuente secundaria: **Instrument Sans** — párrafos, formularios, botones, navegación,
  información financiera, cantidades monetarias, explicaciones educativas. Pesos 400, 500, 600,
  700.
- Fallback: `system-ui, -apple-system, BlinkMacSystemFont, "Segoe UI", sans-serif`.
- Utilizar números tabulares para cantidades económicas: `font-variant-numeric: tabular-nums;`
- Evitar utilizar más de dos familias tipográficas.

Importación web:

```html
<link rel="preconnect" href="https://fonts.googleapis.com">
<link rel="preconnect" href="https://fonts.gstatic.com" crossorigin>
<link href="https://fonts.googleapis.com/css2?family=Bricolage+Grotesque:wght@400;500;600;700;800&family=Instrument+Sans:wght@400;500;600;700&display=swap" rel="stylesheet">
```

```css
:root {
  --font-heading: "Bricolage Grotesque", sans-serif;
  --font-body: "Instrument Sans", sans-serif;
}
body { font-family: var(--font-body); -webkit-font-smoothing: antialiased; }
h1, h2, h3, h4, h5, h6 { font-family: var(--font-heading); letter-spacing: -0.025em; }
.financial-amount { font-family: var(--font-body); font-variant-numeric: tabular-nums; font-weight: 700; }
```

## 08. Escala tipográfica web

| Estilo | Familia | Tamaño / línea / peso | Tracking |
|---|---|---|---|
| Display XL | Bricolage Grotesque | 72 / 76 / 700 | -0.045em |
| Display LG | Bricolage Grotesque | 60 / 66 / 700 | -0.04em |
| H1 | Bricolage Grotesque | 48 / 54 / 700 | -0.035em |
| H2 | Bricolage Grotesque | 36 / 44 / 700 | -0.03em |
| H3 | Bricolage Grotesque | 28 / 36 / 600 | |
| H4 | Bricolage Grotesque | 22 / 30 / 600 | |
| Body Large | Instrument Sans | 18 / 28 / 400 | |
| Body | Instrument Sans | 16 / 24 / 400 | |
| Body Small | Instrument Sans | 14 / 20 / 400 | |
| Label | Instrument Sans | 14 / 20 / 600 | |
| Caption | Instrument Sans | 12 / 18 / 500 | |

## 09. Escala tipográfica mobile

| Estilo | Tamaño / línea / peso |
|---|---|
| Screen Title | 30 / 34 / 700 |
| Section Title | 22 / 28 / 700 |
| Card Title | 18 / 24 / 600 |
| Financial Amount XL | 36 / 40 / 700 |
| Financial Amount LG | 28 / 34 / 700 |
| Financial Amount MD | 20 / 26 / 600 |
| Body | 16 / 24 / 400 |
| Body Secondary | 14 / 20 / 400 |
| Button | 16 / 22 / 600 |
| Label | 14 / 20 / 600 |
| Caption | 12 / 18 / 500 |

Permitir escalado dinámico de texto.

## 10. Sistema de espaciado

Retícula base de 4px y módulos de 8px: `space-0` 0, `space-1` 4, `space-2` 8, `space-3` 12,
`space-4` 16, `space-5` 20, `space-6` 24, `space-8` 32, `space-10` 40, `space-12` 48, `space-16`
64, `space-20` 80, `space-24` 96, `space-32` 128.

Mobile horizontal padding 20px; mobile card padding 16 o 20px; desktop card padding 24 o 32px;
mobile section gap 24px; desktop section gap 80 a 120px.

## 11. Border radius

`radius-xs` 4, `radius-sm` 8, `radius-md` 12, `radius-lg` 16, `radius-xl` 20, `radius-2xl` 24,
`radius-3xl` 32, `radius-full` 9999.

Botones 12px; inputs 12px; tarjetas 16px; tarjetas destacadas 20px; modales 24px; bottom sheets
24px; badges 9999px.

## 12. Sombras y elevación

| Token | Valor |
|---|---|
| Shadow XS | `0 1px 2px rgba(15, 26, 61, 0.04)` |
| Shadow SM | `0 2px 8px rgba(15, 26, 61, 0.06)` |
| Shadow MD | `0 6px 20px rgba(15, 26, 61, 0.08)` |
| Shadow LG | `0 12px 40px rgba(15, 26, 61, 0.10)` |
| Shadow XL | `0 24px 64px rgba(15, 26, 61, 0.14)` |

Priorizar bordes sutiles y cambios de superficie. Utilizar sombras solamente cuando aporten
jerarquía.

## 13. Botones

- Primary: fondo `#2340C8`, texto `#FFFFFF`, alto 52px, padding horizontal 24px, radio 12px,
  Instrument Sans 600, 16px.
- Secondary: fondo `#EEF2FF`, texto `#2340C8`, alto 52px, radio 12px.
- Outline: fondo transparente, borde 1px `#7986A4`, texto `#2340C8`, alto 48px, radio 12px.
- Ghost: fondo transparente, texto `#2340C8`.

Estados: default, hover, pressed, focus, disabled, loading, success. Adaptar todos los colores
mediante tokens semánticos para modo oscuro.

## 14. Formularios

Alto 52px; radio 12px; padding horizontal 16px; texto 16px; etiqueta 14px; ayuda 14px.
Etiquetas persistentes. Errores en lenguaje cotidiano. Explicar por qué se solicita cada dato
fiscal. Validaciones comprensibles. Permitir pegar cantidades y datos. Teclado numérico cuando
corresponda.

## 15. Iconografía

Biblioteca recomendada: Lucide Icons. Outline, geométrico, extremos redondeados, stroke 1.75 a
2px. Tamaños: 16 secundarios, 20 acciones, 24 navegación, 32 destacados. Evitar mezclar
bibliotecas sin justificación visual.

## 16. Gráficas y datos financieros

| Serie | Hex |
|---|---|
| Ingresos | `#087354` |
| Gastos | `#B42338` |
| IVA | `#2340C8` |
| ISR | `#7041B8` |
| Retenciones | `#895000` |
| Información | `#495878` |

Adaptar los tonos al modo oscuro. Barras, líneas, anillos cuando sean necesarios, indicadores de
progreso, comparativas mensuales. Evitar gráficas tridimensionales. Toda gráfica incluye
etiquetas, cantidades, unidades y una explicación sencilla. No depender exclusivamente del color.

Formatos: monetario `$20,000.00 MXN`; porcentaje `16%`; fecha `23 de diciembre de 2026`; periodo
`Diciembre 2026`.

## 17. Animaciones y microinteracciones

Duraciones: fast 120ms, default 200ms, medium 300ms, slow 450ms. Easing
`cubic-bezier(0.22, 1, 0.36, 1)`.

Fade in, slide up, expansión progresiva, transiciones entre cantidades, feedback táctil, skeleton
loading, confirmaciones sutiles. Inspirar las expansiones en el despliegue de un códice. Respetar
movimiento reducido.

## 18. Kontlita — asistente con IA

Personalidad: paciente, amable, inteligente, empática, educadora, responsable, cercana. Domina
los impuestos y sabe explicarlos sin intimidar.

Dirección visual propuesta: ajolotita mexicana de geometría suave inspirada en los pliegues del
logotipo. Colores: cobalto `#2340C8`, añil `#14267F`, amate `#FFF6E9`, bermellón `#EF482A`, azul
noche `#0F1A3D`. Expresiones: saludando, pensando, explicando, celebrando, advirtiendo,
escuchando, analizando documentos. Evitar una personalidad excesivamente infantil.

## 19. Principios de experiencia de usuario

Cada cifra importante permite consultar: ¿Qué significa? ¿Cómo se calculó? ¿Por qué aplica en
mi caso? Explícamelo con un ejemplo. Consultar fundamento legal.

Niveles de profundidad: 1 explicación sencilla; 2 ejemplo práctico; 3 desglose matemático;
4 fundamento legal verificado. Progressive disclosure.

Nunca inventar fundamentos legales. Nunca presentar una estimación como resultado definitivo.
Nunca sustituir información faltante por cero. Nunca prometer beneficios fiscales. Distinguir
claramente IVA, ISR, deducciones, acreditamientos y retenciones.

## 20. Accesibilidad

WCAG 2.2 AA: texto normal 4.5:1, texto grande 3:1, controles 3:1. Áreas táctiles 48×48px.
Teclado, foco visible, lectores de pantalla, etiquetas accesibles, texto dinámico, movimiento
reducido, modo claro y oscuro. Validar el contraste de cada combinación utilizada.

## 21. Responsive design

Breakpoints: 320, 390, 430, 768, 1024, 1280, 1440, 1920. Ancho máximo de contenido 1200px.
Retícula: 12 columnas desktop, 8 tablet, 4 mobile. Mobile first.

## 22. Arquitectura del design system

Tokens en tres capas: primitive, semantic, component. Sin colores hardcodeados en componentes.
Componentes reutilizables: buttons, inputs, cards, financial cards, educational cards,
transaction items, navigation, bottom navigation, modals, bottom sheets, alerts, badges, charts,
tooltips, chat bubbles, empty states, loading states, error states, amount displays, legal
references, calculation breakdowns. Respetar el framework y la arquitectura existente.

## 23. Regla fundamental de producto

Antes de diseñar cualquier pantalla, componente o funcionalidad: ¿Ayuda al usuario a entender
mejor sus impuestos? ¿Reduce la incertidumbre? ¿Explica de dónde viene cada cantidad? ¿Permite
tomar una decisión informada? ¿Mantiene la identidad visual de Kontla?

Si después de usar Kontla una persona entiende algo que ayer desconocía sobre sus impuestos,
hemos cumplido nuestra misión.

---

## Implementation map

| Brand spec | Mobile (Flutter) | Landing |
|---|---|---|
| §05/§06 semantic colors, §16 chart series | `mobile/lib/core/theme/directions/cobalto.dart` (`AppColors`), contrast and chart floors in `test/core/theme/theme_tokens_test.dart` | CSS variables in `landing/public/index.html` |
| §07/§09 type | `AppTypography` in `cobalto.dart`, mapped to Material in `app_theme.dart` | font link + CSS |
| §10 spacing | `mobile/lib/core/theme/app_spacing.dart` (already a 4px grid; control height 52) | CSS |
| §11 radii | `AppRadii` in `cobalto.dart` | CSS |

Token mapping (brand → `AppColors`): background → `bg`; surface → `surface`; textPrimary →
`text`; textSecondary → `muted`; borderStrong → `outline`; border → `border`; primary /
primaryForeground → `primary` / `onPrimary`; primaryPressed (light) / primaryHover (dark) →
`accent` (selected chips); infoBackground / indigo → `legendBg` / `legendText`; error → `error`;
success → `income`, `favor`; §16 series → `iva`, `isr`, `withholdings`, `expense`; vermillion →
`captureRing` (the only accent use in the app chrome). The estimate hero (`heroBg`) uses indigo `#14267F`
(light) and primary 700 `#1B33A6` (dark) so it stays distinct from the surfaces; its secondary
text (`heroMuted`, no spec value) is primary 200 `#C4D0FF` (light) and primary 100 `#DFE6FF`
(dark).

Chart series deviations (§16 vs §20; detail in `cobalto.dart`): ISR `#9B3A9F` instead of
`#7041B8` (too close to IVA for side-by-side series) and the expense series `#B83A1F` instead of
`#B42338` (indistinguishable from income for colour-blind readers). Errors keep `#B42338`. Dark
chart tones, left open by the spec: IVA `#AABCFF`, ISR `#E070B0`, withholdings `#FFD081`, income
`#66E2B3`, expense `#FF8F70`. Owner to confirm or pick other tones that pass the same floors.

Logo (owner, 2026-12-23): the brand kit's route **01 Pliegue** is the logo; routes 02 and 03 are
not used. `docs/design/kit/01-Pliegue/` keeps the files in use: `Kontla-color.svg` (full logo),
`Kontla-blanco.svg` (on dark backgrounds), `Simbolo-color.svg` / `Simbolo-blanco.svg` (the K alone)
and `Icono.svg` (white K on cobalt, the app icon). Keep their proportions; never redraw or
recolour them. The landing serves them from `landing/public/assets/`; the app draws the same K
geometry with `KontlaMark` (`mobile/lib/core/widgets/kontla_mark.dart`), whose paths and colours
must match `Simbolo-color.svg`; on dark themes it draws the white version (`Simbolo-blanco.svg`).

Not yet adopted (each needs an owner decision): Lucide icons (a new package; the app uses Material
icons) and the Kontlita character illustrations.

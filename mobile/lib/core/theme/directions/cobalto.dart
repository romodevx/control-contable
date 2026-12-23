import 'package:flutter/painting.dart';
import 'package:kontla/core/theme/app_colors.dart';
import 'package:kontla/core/theme/app_tokens.dart';
import 'package:kontla/core/theme/design_direction.dart';

// Direction "Cobalto" (docs/project-specs/PLAN-redesign-cobalto.md), behind
// module_redesign_cobalto, in the Kontla brand system v1.0
// (docs/design/BRAND.md §05, §06, §09, §11, §16; mapping table at its end).
// Contrast of every pair and the chart-series floors are asserted in
// theme_tokens_test.dart.
//
// Every value is the spec's except where the spec's own accessibility rule
// (§16 "no depender exclusivamente del color", §20 WCAG 2.2 AA) overrides it
// on a chart, where series sit side by side:
// - ISR: the spec's #7041B8 is too close to IVA #2340C8 (ΔE 11.6, floor 15;
//   colour-blind ΔE 5.4, floor 8), so it moves along the purple family to
//   #9B3A9F (20.7 / 10.4).
// - Expense series: the spec's #B42338 against income #087354 fails the
//   colour-blind floor (6.2), so it moves to vermillion-red #B83A1F (8.8).
//   Errors keep the spec's #B42338: they are not a chart series.
// - Dark chart tones are left open by the spec ("adaptar los tonos"): ISR
//   #E070B0, expense #FF8F70, chosen on the same floors.
// The hero is indigo #14267F (light) and primary 700 #1B33A6 (dark) so it
// stays distinct from the surfaces. Vermillion is the Capturar ring only.

const _radii = AppRadii(control: 12, button: 12, card: 16);

const _typography = AppTypography(
  displayFamily: 'BricolageGrotesque',
  bodyFamily: 'InstrumentSans',
  hero: 36,
  page: 30,
  title: 18,
  section: 22,
  input: 16,
  body: 16,
  help: 14,
  caption: 12,
  variableWeight: true,
);

/// Alpha of [AppColors.heroTint]: the hero text washed over the hero.
const double _heroTintAlpha = 0.12;

const _light = AppColors(
  bg: Color(0xFFF3F5FB),
  surface: Color(0xFFFFFFFF),
  text: Color(0xFF0F1A3D),
  muted: Color(0xFF495878),
  outline: Color(0xFF7986A4),
  border: Color(0xFFDFE5F1),
  primary: Color(0xFF2340C8),
  onPrimary: Color(0xFFFFFFFF),
  accent: Color(0xFF14267F),
  heroBg: Color(0xFF14267F),
  heroText: Color(0xFFFFFFFF),
  heroMuted: Color(0xFFC4D0FF),
  heroTint: Color.from(alpha: _heroTintAlpha, red: 1, green: 1, blue: 1),
  iva: Color(0xFF2340C8),
  isr: Color(0xFF9B3A9F),
  withholdings: Color(0xFF895000),
  income: Color(0xFF087354),
  expense: Color(0xFFB83A1F),
  favor: Color(0xFF087354),
  legendBg: Color(0xFFEEF2FF),
  legendText: Color(0xFF14267F),
  error: Color(0xFFB42338),
  captureRing: Color(0xFFEF482A),
);

const _dark = AppColors(
  bg: Color(0xFF0B1230),
  surface: Color(0xFF151F43),
  text: Color(0xFFF3F5FB),
  muted: Color(0xFFB9C6E6),
  outline: Color(0xFF7184AE),
  border: Color(0xFF30406B),
  primary: Color(0xFFAABCFF),
  onPrimary: Color(0xFF0B1230),
  accent: Color(0xFFC4D0FF),
  heroBg: Color(0xFF1B33A6),
  heroText: Color(0xFFFFFFFF),
  heroMuted: Color(0xFFDFE6FF),
  heroTint: Color.from(alpha: _heroTintAlpha, red: 1, green: 1, blue: 1),
  iva: Color(0xFFAABCFF),
  isr: Color(0xFFE070B0),
  withholdings: Color(0xFFFFD081),
  income: Color(0xFF66E2B3),
  expense: Color(0xFFFF8F70),
  favor: Color(0xFF66E2B3),
  legendBg: Color(0xFF1D3066),
  legendText: Color(0xFFC4D0FF),
  error: Color(0xFFFF9AA9),
  captureRing: Color(0xFFEF482A),
);

/// "Cobalto": cobalt blue on a cool ground, Bricolage Grotesque amounts and
/// headings over Instrument Sans body, rounder corners.
const cobalto = DesignDirection(
  name: 'Cobalto',
  light: AppTokens(colors: _light, radii: _radii, typography: _typography),
  dark: AppTokens(colors: _dark, radii: _radii, typography: _typography),
);

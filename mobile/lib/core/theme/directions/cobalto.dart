import 'package:flutter/painting.dart';
import 'package:kontla/core/theme/app_colors.dart';
import 'package:kontla/core/theme/app_tokens.dart';
import 'package:kontla/core/theme/design_direction.dart';

// Direction "Cobalto" (docs/project-specs/PLAN-redesign-cobalto.md, artboards
// in docs/design/cobalto/), behind module_redesign_cobalto, in the Kontla
// brand palette of the owner's app design (2026-12-23, ADR-0020): azul
// #2340C8, marino #14267F, noche #0F1A3D, niebla #F3F5FB and the logo's
// coral #EF482A. Contrast of every pair is asserted in theme_tokens_test.dart.
//
// Light: muted is the design's #4A5680 (6.57:1 on ground); status colors are
// the design's (income/favor #087354, error #B42338, withholdings #895000).
// Dark is the design's: noche ground, marino surface, #8FA6FF primary with
// noche on it; the hero moves to azul so it still stands out from the marino
// surface. Coral is the Capturar ring only, as the logo's accent.

const _radii = AppRadii(control: 10, button: 14, card: 16);

const _typography = AppTypography(
  displayFamily: 'BricolageGrotesque',
  bodyFamily: 'InstrumentSans',
  hero: 46,
  page: 28,
  title: 20,
  section: 17,
  input: 17,
  body: 15,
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
  muted: Color(0xFF4A5680),
  outline: Color(0xFF7A84A3),
  border: Color(0xFFDCE1EE),
  primary: Color(0xFF2340C8),
  onPrimary: Color(0xFFFFFFFF),
  accent: Color(0xFF14267F),
  heroBg: Color(0xFF14267F),
  heroText: Color(0xFFFFFFFF),
  heroMuted: Color(0xFFC9D2FF),
  heroTint: Color.from(alpha: _heroTintAlpha, red: 1, green: 1, blue: 1),
  iva: Color(0xFF2340C8),
  isr: Color(0xFF0B7F6A),
  withholdings: Color(0xFF895000),
  income: Color(0xFF087354),
  expense: Color(0xFFB3401F),
  favor: Color(0xFF087354),
  legendBg: Color(0xFFEEF1FD),
  legendText: Color(0xFF14267F),
  error: Color(0xFFB42338),
  captureRing: Color(0xFFEF482A),
);

const _dark = AppColors(
  bg: Color(0xFF0F1A3D),
  surface: Color(0xFF14267F),
  text: Color(0xFFF3F5FB),
  muted: Color(0xFFC5CCE6),
  outline: Color(0xFF8390C8),
  border: Color(0xFF2E3F96),
  primary: Color(0xFF8FA6FF),
  onPrimary: Color(0xFF0F1A3D),
  accent: Color(0xFFC9D2FF),
  heroBg: Color(0xFF2340C8),
  heroText: Color(0xFFFFFFFF),
  heroMuted: Color(0xFFDCE3FF),
  heroTint: Color.from(alpha: _heroTintAlpha, red: 1, green: 1, blue: 1),
  iva: Color(0xFF8FA6FF),
  isr: Color(0xFF3FC79F),
  withholdings: Color(0xFFF5C26B),
  income: Color(0xFF5FD6A8),
  expense: Color(0xFFF08A5C),
  favor: Color(0xFF5FD6A8),
  legendBg: Color(0xFF1B2F8F),
  legendText: Color(0xFFDCE3FF),
  error: Color(0xFFFF8A97),
  captureRing: Color(0xFFEF482A),
);

/// "Cobalto": cobalt blue on a cool ground, Bricolage Grotesque amounts and
/// headings over Instrument Sans body, rounder corners.
const cobalto = DesignDirection(
  name: 'Cobalto',
  light: AppTokens(colors: _light, radii: _radii, typography: _typography),
  dark: AppTokens(colors: _dark, radii: _radii, typography: _typography),
);

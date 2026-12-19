import 'package:control_contable/core/theme/app_colors.dart';
import 'package:control_contable/core/theme/app_tokens.dart';
import 'package:control_contable/core/theme/design_direction.dart';
import 'package:flutter/painting.dart';

// Direction "Cobalto" (docs/project-specs/PLAN-redesign-cobalto.md, artboards
// in docs/design/cobalto/), behind module_redesign_cobalto. Contrast of every
// pair is asserted in theme_tokens_test.dart.
//
// Light keeps the artboard values, except muted: the artboard's #6B7491 is
// 4.25:1 on the ground #F3F5FB (AA needs 4.5:1), so it is darkened along the
// same hue to #646C88 (4.77:1 on ground, 5.19:1 on surface, 4.61:1 on the
// legend tint #EEF1FD). Dark is designed on the same hues, not inverted.
// Marigold is the Capturar ring only.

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
  muted: Color(0xFF646C88),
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
  withholdings: Color(0xFF9A6400),
  income: Color(0xFF1F7A55),
  expense: Color(0xFFB3401F),
  favor: Color(0xFF1F7A55),
  legendBg: Color(0xFFEEF1FD),
  legendText: Color(0xFF14267F),
  error: Color(0xFFB3401F),
  captureRing: Color(0xFFF2A900),
);

const _dark = AppColors(
  bg: Color(0xFF0A1030),
  surface: Color(0xFF131B42),
  text: Color(0xFFE9ECF8),
  muted: Color(0xFFA9B1D3),
  outline: Color(0xFF6F7AA6),
  border: Color(0xFF2A3462),
  primary: Color(0xFF8FA2FF),
  onPrimary: Color(0xFF0A1030),
  accent: Color(0xFFC9D2FF),
  heroBg: Color(0xFF1C2C8C),
  heroText: Color(0xFFFFFFFF),
  heroMuted: Color(0xFFC9D2FF),
  heroTint: Color.from(alpha: _heroTintAlpha, red: 1, green: 1, blue: 1),
  iva: Color(0xFF7088F0),
  isr: Color(0xFF24A684),
  withholdings: Color(0xFFB88513),
  income: Color(0xFF6FD3A8),
  expense: Color(0xFFE0764F),
  favor: Color(0xFF6FD49A),
  legendBg: Color(0xFF1A2558),
  legendText: Color(0xFFC9D2FF),
  error: Color(0xFFFF8A80),
  captureRing: Color(0xFFF2A900),
);

/// "Cobalto": cobalt blue on a cool ground, Bricolage Grotesque amounts and
/// headings over Instrument Sans body, rounder corners.
const cobalto = DesignDirection(
  name: 'Cobalto',
  light: AppTokens(colors: _light, radii: _radii, typography: _typography),
  dark: AppTokens(colors: _dark, radii: _radii, typography: _typography),
);

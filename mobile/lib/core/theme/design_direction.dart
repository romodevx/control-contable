import 'package:control_contable/core/flags/app_module.dart';
import 'package:control_contable/core/flags/flags_provider.dart';
import 'package:control_contable/core/theme/app_tokens.dart';
import 'package:control_contable/core/theme/directions/cobalto.dart';
import 'package:control_contable/core/theme/directions/confianza_sobria.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// A visual direction: the same tokens, designed once per brightness.
///
/// Swapping the look of the whole app means writing another
/// `directions/<name>.dart` and returning it from [designDirectionProvider].
/// No widget changes.
@immutable
class DesignDirection {
  /// Creates a direction from its light and dark token sets.
  const new({required this.name, required this.light, required this.dark});

  /// Human-readable name, as in DIRECTIONS.md.
  final String name;

  /// Tokens for light mode.
  final AppTokens light;

  /// Tokens for dark mode (designed, not inverted).
  final AppTokens dark;
}

/// The active direction: "Cobalto" while `module_redesign_cobalto` is on
/// (PLAN-redesign-cobalto §3), otherwise "A · Confianza sobria", chosen by
/// the owner on 2026-10-13 (docs/design/DIRECTIONS.md).
///
/// It follows the flags answer, fail-closed like every flag: until the first
/// answer arrives it stays on the default direction. Nothing but the boot
/// splash is drawn in that time (every location waits there for the same
/// answer, see `RouterFlags`), so no screen is ever drawn in the default
/// direction and then redrawn in Cobalto. The boot splash itself is the
/// exception: it renders in the old direction until the flags resolve.
///
/// A later flags refresh (a failed boot fetch answers `{}`, then a resume
/// refresh succeeds) can flip the direction mid-session; the theme follows
/// live, and the RD-2 navigation shell must handle the same flip.
final designDirectionProvider = Provider<DesignDirection>(
  (ref) => ref.watch(moduleEnabledProvider(AppModule.redesignCobalto))
      ? cobalto
      : confianzaSobria,
  name: 'designDirectionProvider',
);

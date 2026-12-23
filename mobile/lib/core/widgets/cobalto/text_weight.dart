import 'package:flutter/widgets.dart';
import 'package:kontla/core/theme/app_tokens.dart';

/// Sets a text style's weight the way the app theme does: on variable faces
/// (Cobalto) [FontWeight] alone does not move the `wght` axis, so the axis
/// is set too.
extension CobaltoTextWeight on TextStyle {
  /// This style at [weight] for [typography]'s faces.
  TextStyle weighted(FontWeight weight, AppTypography typography) => copyWith(
    fontWeight: weight,
    fontVariations: typography.variableWeight
        ? [FontVariation('wght', weight.value.toDouble())]
        : null,
  );
}

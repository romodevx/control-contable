import 'package:control_contable/core/theme/app_tokens.dart';
import 'package:flutter/material.dart';

/// Default diameter of the avatar (Ajustes and Perfil artboards).
const double _defaultSize = 48;

/// Size of the letters.
const double _fontSize = 18;

/// Most letters an avatar shows.
const int _maxInitials = 2;

/// The initials of [name] ("Mariana López" → "ML"); the first letter of
/// [fallback] (an email) when the name is empty.
String initialsOf(String? name, {String fallback = ''}) {
  final words = (name ?? '').trim().split(RegExp(r'\s+'));
  final letters = [
    for (final word in words)
      if (word.isNotEmpty) word.characters.first,
  ].take(_maxInitials).join();
  if (letters.isNotEmpty) return letters.toUpperCase();
  return fallback.characters.take(1).toString().toUpperCase();
}

/// A round avatar with a person's initials (Cobalto Ajustes, Mi cuenta,
/// the Inicio taxpayer header). Decorative: the name it stands for is
/// always written beside it, so it is hidden from screen readers.
class CobaltoInitialsAvatar extends StatelessWidget {
  /// An avatar reading [initials], drawn in [foreground] on [background],
  /// [size] across.
  const new({
    required this.initials,
    required this.background,
    required this.foreground,
    this.size = _defaultSize,
    this.textStyle,
    super.key,
  });

  /// The circle's diameter.
  final double size;

  /// The letters' style (its color is always [foreground]); the display
  /// face at 18/w800 when `null`.
  final TextStyle? textStyle;

  /// The letters shown.
  final String initials;

  /// The circle's color.
  final Color background;

  /// The letters' color.
  final Color foreground;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: background, shape: BoxShape.circle),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(
          initials,
          style:
              textStyle?.copyWith(color: foreground) ??
              TextStyle(
                fontFamily: context.tokens.typography.displayFamily,
                fontWeight: FontWeight.w800,
                fontSize: _fontSize,
                color: foreground,
              ),
        ),
      ),
    ),
  );
}

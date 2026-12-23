import 'package:flutter/material.dart';

/// Colors of the Kontla symbol, route 01 "Pliegue" of the brand kit
/// (`docs/design/kit/01-Pliegue/Simbolo-color.svg`, BRAND.md).
///
/// Brand primitives, not design tokens: the mark is the logo, not a themed
/// control. On dark themes it becomes the kit's white version
/// (`Simbolo-blanco.svg`, see [kontlaMarkColorFor]).
abstract final class KontlaMarkColors {
  /// The cobalt body of the K.
  static const Color cobalt = Color(0xFF2340C8);

  /// The fold in shadow (añil).
  static const Color indigoShade = Color(0xFF14267F);

  /// The floor panel.
  static const Color cobaltShade = Color(0xFF1934AD);

  /// The vermillion triangle, the logo's accent.
  static const Color vermillion = Color(0xFFEF482A);
}

/// One face of the K: its outline, its color and the hinge it unfolds from in
/// [KontlaMarkLoader].
@immutable
class KontlaMarkFacet {
  /// Creates a facet.
  const new({required this.color, required this.hinge, required this.outline});

  /// Fill color.
  final Color color;

  /// The point (in [kontlaMarkViewBox] units) the facet unfolds from.
  final Offset hinge;

  /// Builds the facet's path in [kontlaMarkViewBox] units.
  final Path Function() outline;
}

/// The kit symbol's own box: 110 × 110 with the drawing inset by 5, so the
/// mark keeps the kit's proportions and clear space.
const Rect kontlaMarkViewBox = Rect.fromLTWH(-5, -5, 110, 110);

/// The whole silhouette of the K, in cobalt.
Path _body() => Path()
  ..moveTo(0, 81)
  ..lineTo(0, 22)
  ..quadraticBezierTo(0, 17, 5, 15)
  ..lineTo(35, 1)
  ..lineTo(35, 30)
  ..lineTo(65, 6)
  ..quadraticBezierTo(67, 5, 69, 5)
  ..lineTo(99, 5)
  ..lineTo(36, 57)
  ..lineTo(86, 75)
  ..lineTo(57, 99)
  ..close();

/// The fold where the two panels meet.
Path _fold() => Path()
  ..moveTo(0, 62)
  ..lineTo(35, 30)
  ..lineTo(35, 57)
  ..lineTo(0, 81)
  ..close();

/// The vermillion accent.
Path _accent() => Path()
  ..moveTo(35, 57)
  ..lineTo(61, 35.7)
  ..lineTo(86, 75)
  ..close();

/// The floor panel.
Path _floor() => Path()
  ..moveTo(0, 81)
  ..lineTo(35, 57)
  ..lineTo(36, 57)
  ..lineTo(86, 75)
  ..lineTo(57, 99)
  ..close();

/// The four faces, in the order they unfold: the cobalt body first, then the
/// shadowed fold and the floor, and the vermillion accent last. The kit paints
/// the accent before the floor; the two only share an edge, so the drawing is
/// the same and the accent can arrive last.
const List<KontlaMarkFacet> kontlaMarkFacets = [
  KontlaMarkFacet(
    color: KontlaMarkColors.cobalt,
    hinge: Offset(35, 30),
    outline: _body,
  ),
  KontlaMarkFacet(
    color: KontlaMarkColors.indigoShade,
    hinge: Offset(35, 44),
    outline: _fold,
  ),
  KontlaMarkFacet(
    color: KontlaMarkColors.cobaltShade,
    hinge: Offset(36, 57),
    outline: _floor,
  ),
  KontlaMarkFacet(
    color: KontlaMarkColors.vermillion,
    hinge: Offset(35, 57),
    outline: _accent,
  ),
];

/// The white of the kit's version for dark backgrounds.
const Color _onDark = Color(0xFFFFFFFF);

/// The fill of face [index] on a [brightness] background, or null when the
/// face is not drawn. On dark, the mark is the kit's white version
/// (`Simbolo-blanco.svg`): a white body and no inner faces.
Color? kontlaMarkColorFor(int index, Brightness brightness) {
  if (brightness == Brightness.light) return kontlaMarkFacets[index].color;
  return index == 0 ? _onDark : null;
}

/// The Kontla K, drawn from the kit symbol's geometry (no image asset).
///
/// With a [semanticLabel] it is one image read out as that label; without
/// one it is decorative and hidden from screen readers.
class KontlaMark extends StatelessWidget {
  /// Creates the mark at [size] logical pixels square.
  const new({required this.size, this.semanticLabel, super.key});

  /// Width and height.
  final double size;

  /// What a screen reader says, or null when the mark is decorative.
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final mark = CustomPaint(
      size: Size.square(size),
      painter: _KontlaMarkPainter(
        progress: null,
        brightness: Theme.of(context).brightness,
      ),
    );
    final label = semanticLabel;
    if (label == null) return ExcludeSemantics(child: mark);
    return Semantics(image: true, label: label, child: mark);
  }
}

/// The K unfolding face by face, like a codex opening (BRAND §17), then
/// folding away, in a loop: the loading animation of the boot splash.
///
/// Decorative: the screen that shows it announces what is loading. Under
/// reduced motion it stands still, fully drawn.
class KontlaMarkLoader extends StatefulWidget {
  /// Creates the loader at [size] logical pixels square.
  const new({required this.size, super.key});

  /// Width and height.
  final double size;

  /// One unfold, hold and refold.
  static const Duration cycle = Duration(milliseconds: 2400);

  /// Where in the cycle each face starts unfolding, one after the other.
  static const double _stagger = 0.08;

  /// How long one face takes to unfold: 0.225 of the cycle, 540 ms (BRAND §17
  /// "slow", 450 ms, × 1.2).
  static const double _unfold = 0.225;

  /// When the faces start folding away together.
  static const double _refoldStart = 0.78;

  /// How long the fold-away takes.
  static const double _refold = 0.16;

  /// Whether cycle position [t] is in the fold-away, when the whole K
  /// shrinks as one piece instead of face by face.
  static bool isRefolding(double t) => t >= _refoldStart;

  /// BRAND §17 easing.
  static const Curve _brandEase = Cubic(0.22, 1, 0.36, 1);

  /// How unfolded face [index] is at cycle position [t] (0 to 1): 0 hidden,
  /// 1 in place. The accent overshoots a little on arrival.
  static double facetProgress(int index, double t) {
    final start = index * _stagger;
    if (t < start) return 0;
    if (t < start + _unfold) {
      final local = (t - start) / _unfold;
      final isAccent = index == kontlaMarkFacets.length - 1;
      return (isAccent ? Curves.easeOutBack : _brandEase).transform(local);
    }
    if (t < _refoldStart) return 1;
    if (t < _refoldStart + _refold) {
      return 1 - Curves.easeInCubic.transform((t - _refoldStart) / _refold);
    }
    return 0;
  }

  @override
  State<KontlaMarkLoader> createState() => _KontlaMarkLoaderState();
}

class _KontlaMarkLoaderState extends State<KontlaMarkLoader>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: KontlaMarkLoader.cycle,
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.stop();
    } else if (!_controller.isAnimating) {
      _controller.repeat();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) {
      return KontlaMark(size: widget.size);
    }
    return ExcludeSemantics(
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, _) => CustomPaint(
          size: Size.square(widget.size),
          painter: _KontlaMarkPainter(
            progress: _controller.value,
            brightness: Theme.of(context).brightness,
          ),
        ),
      ),
    );
  }
}

class _KontlaMarkPainter extends CustomPainter {
  const new({required this.progress, required this.brightness});

  /// Cycle position for [KontlaMarkLoader], or null to draw the still mark.
  final double? progress;

  /// The background it is drawn on: dark draws the kit's white version.
  final Brightness brightness;

  /// How far a hidden face is turned about its hinge, in radians.
  static const double _foldAngle = -0.5;

  /// The scale a face starts from as it unfolds.
  static const double _startScale = 0.35;

  @override
  void paint(Canvas canvas, Size size) {
    const box = kontlaMarkViewBox;
    canvas
      ..save()
      ..scale(size.width / box.width, size.height / box.height)
      ..translate(-box.left, -box.top);
    for (var i = 0; i < kontlaMarkFacets.length; i++) {
      _paintFacet(canvas, kontlaMarkFacets[i], i);
    }
    canvas.restore();
  }

  void _paintFacet(Canvas canvas, KontlaMarkFacet facet, int index) {
    final t = progress;
    final p = t == null ? 1.0 : KontlaMarkLoader.facetProgress(index, t);
    final opacity = p.clamp(0.0, 1.0);
    final color = kontlaMarkColorFor(index, brightness);
    if (opacity == 0 || color == null) return;
    final paint = Paint()
      ..color = color.withValues(alpha: color.a * opacity)
      ..isAntiAlias = true;
    if (p == 1) {
      canvas.drawPath(facet.outline(), paint);
      return;
    }
    final scale = _startScale + (1 - _startScale) * p;
    final together = t != null && KontlaMarkLoader.isRefolding(t);
    final hinge = together ? kontlaMarkViewBox.center : facet.hinge;
    canvas
      ..save()
      ..translate(hinge.dx, hinge.dy)
      ..rotate(together ? 0 : _foldAngle * (1 - opacity))
      ..scale(scale)
      ..translate(-hinge.dx, -hinge.dy)
      ..drawPath(facet.outline(), paint)
      ..restore();
  }

  @override
  bool shouldRepaint(_KontlaMarkPainter oldDelegate) =>
      oldDelegate.progress != progress || oldDelegate.brightness != brightness;
}

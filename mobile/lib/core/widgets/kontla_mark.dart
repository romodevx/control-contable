import 'package:flutter/widgets.dart';

/// Colors of the Kontla logo master (docs/design/BRAND.md §03/§04).
///
/// Brand primitives, the same in light and dark: the mark is the logo, not a
/// themed control, so it does not read the design tokens.
abstract final class KontlaMarkColors {
  /// The cobalt faces.
  static const Color cobalt = Color(0xFF2442C9);

  /// The fold in shadow, where the two panels overlap.
  static const Color indigoShade = Color(0xFF172A8A);

  /// The floor panel.
  static const Color cobaltShade = Color(0xFF1E37B0);

  /// The vermillion triangle, the logo's accent.
  static const Color vermillion = Color(0xFFF04A2B);
}

/// One folded face of the K: its outline, its color and the hinge it unfolds
/// from in [KontlaMarkLoader].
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

/// The drawing's own coordinate box, as in the logo's SVG
/// (`landing/public/assets/favicon.svg`).
const Rect kontlaMarkViewBox = Rect.fromLTWH(-8, 26, 332, 332);

/// The spine of the K: the vertical fold every face hangs from.
const Offset _spine = Offset(112, 168);

Path _leftPanel() => Path()
  ..moveTo(1, 227)
  ..lineTo(1, 102)
  ..quadraticBezierTo(1, 90, 13, 84)
  ..lineTo(112, 35)
  ..lineTo(112, 127)
  ..close();

Path _arm() => Path()
  ..moveTo(112, 127)
  ..lineTo(205, 54)
  ..quadraticBezierTo(213, 48, 223, 48)
  ..lineTo(315, 48)
  ..lineTo(193, 145)
  ..lineTo(112, 210)
  ..close();

Path _fold() => Path()
  ..moveTo(1, 227)
  ..lineTo(112, 127)
  ..lineTo(112, 210)
  ..lineTo(1, 287)
  ..close();

Path _accent() => Path()
  ..moveTo(112, 210)
  ..lineTo(193, 145)
  ..lineTo(273, 268)
  ..close();

Path _floor() => Path()
  ..moveTo(1, 287)
  ..lineTo(112, 210)
  ..lineTo(273, 268)
  ..lineTo(182, 344)
  ..close();

/// The five faces, in the order they unfold (and are painted): the shadowed
/// fold first, the vermillion accent last, on top.
const List<KontlaMarkFacet> kontlaMarkFacets = [
  KontlaMarkFacet(
    color: KontlaMarkColors.indigoShade,
    hinge: _spine,
    outline: _fold,
  ),
  KontlaMarkFacet(
    color: KontlaMarkColors.cobalt,
    hinge: Offset(112, 127),
    outline: _leftPanel,
  ),
  KontlaMarkFacet(
    color: KontlaMarkColors.cobaltShade,
    hinge: Offset(112, 210),
    outline: _floor,
  ),
  KontlaMarkFacet(
    color: KontlaMarkColors.cobalt,
    hinge: Offset(112, 127),
    outline: _arm,
  ),
  KontlaMarkFacet(
    color: KontlaMarkColors.vermillion,
    hinge: Offset(112, 210),
    outline: _accent,
  ),
];

/// The Kontla K, drawn from the logo's geometry (no image asset).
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
      painter: const _KontlaMarkPainter(progress: null),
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

  /// How long one face takes to unfold (BRAND §17 "slow", 450 ms, × 1.2).
  static const double _unfold = 0.22;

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
          painter: _KontlaMarkPainter(progress: _controller.value),
        ),
      ),
    );
  }
}

class _KontlaMarkPainter extends CustomPainter {
  const new({required this.progress});

  /// Cycle position for [KontlaMarkLoader], or null to draw the still mark.
  final double? progress;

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
    if (opacity == 0) return;
    final paint = Paint()
      ..color = facet.color.withValues(alpha: facet.color.a * opacity)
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
      oldDelegate.progress != progress;
}

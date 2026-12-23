import 'package:flutter/material.dart';
import 'package:kontla/core/widgets/kontla_mark.dart';
import 'package:kontla/l10n/app_localizations.dart';

/// Shown while a location inside a module waits for the first flags answer
/// (see `RouterFlags`). The router leaves it on its own once flags resolve.
/// It shows the K unfolding (owner, 2026-12-23), still under reduced motion.
class BootSplashScreen extends StatelessWidget {
  /// Creates the splash.
  const new({super.key});

  /// The loading mark's size: large enough to read as the logo.
  static const double _markSize = 96;

  @override
  Widget build(BuildContext context) {
    final label = AppLocalizations.of(context).bootLoading;
    return Scaffold(
      body: Center(
        child: Semantics(
          liveRegion: true,
          label: label,
          child: const KontlaMarkLoader(size: _markSize),
        ),
      ),
    );
  }
}

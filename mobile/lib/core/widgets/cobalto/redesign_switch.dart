import 'package:control_contable/core/flags/app_module.dart';
import 'package:control_contable/core/flags/flags_provider.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Picks a route's screen by `module_redesign_cobalto`
/// (PLAN-redesign-cobalto §3.5): [cobalto] while it is on, [legacy]
/// otherwise. It follows the flag live, so a mid-session flip redraws the
/// open screen in the other look at the same location.
class RedesignSwitch extends ConsumerWidget {
  /// Builds [cobalto] or [legacy].
  const new({required this.cobalto, required this.legacy, super.key});

  /// The Cobalto screen.
  final WidgetBuilder cobalto;

  /// The screen of the old look.
  final WidgetBuilder legacy;

  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      ref.useFlag(AppModule.redesignCobalto)
      ? cobalto(context)
      : legacy(context);
}

/// Whether the Cobalto redesign is on, for a widget that keeps one state
/// across both looks (a form page: same model, other layout).
bool watchRedesign(WidgetRef ref) => ref.useFlag(AppModule.redesignCobalto);

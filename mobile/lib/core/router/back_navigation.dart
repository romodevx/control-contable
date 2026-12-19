import 'package:control_contable/core/router/app_router.dart';
import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

/// Pops the current page, or goes to [fallback] (Home by default) when the
/// page is the first one, as after a deep link, where a bare pop would throw.
///
/// The pop is unconditional: a page's `PopScope` is not asked. For a page
/// that guards its way out (a form's leave guard), use [maybePopOrGo].
void popOrGo(BuildContext context, {String fallback = AppRoutes.home}) =>
    _backOrGo(context, fallback, pop: () => context.pop());

/// Like [popOrGo], but asks the page first: a page whose `PopScope` guards
/// its way out (a form's leave guard) decides, as the system back does.
void maybePopOrGo(BuildContext context, {String fallback = AppRoutes.home}) =>
    _backOrGo(context, fallback, pop: () => Navigator.of(context).maybePop());

/// The shared skeleton: [pop] when there is a page below, else go to
/// [fallback].
void _backOrGo(
  BuildContext context,
  String fallback, {
  required VoidCallback pop,
}) {
  if (context.canPop()) {
    pop();
    return;
  }
  context.go(fallback);
}

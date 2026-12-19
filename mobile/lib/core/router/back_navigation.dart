import 'package:control_contable/core/router/app_router.dart';
import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

/// Pops the current page, or goes to [fallback] (Home by default) when the
/// page is the first one, as after a deep link, where a bare pop would throw.
void popOrGo(BuildContext context, {String fallback = AppRoutes.home}) {
  if (context.canPop()) {
    context.pop();
    return;
  }
  context.go(fallback);
}

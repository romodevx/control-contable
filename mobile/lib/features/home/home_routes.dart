import 'package:control_contable/core/router/app_router.dart';
import 'package:control_contable/core/widgets/cobalto/bottom_nav.dart';
import 'package:control_contable/features/home/presentation/cobalto/annual_tab.dart';
import 'package:control_contable/features/home/presentation/cobalto/cobalto_shell.dart';
import 'package:control_contable/features/home/presentation/cobalto/movements_tab.dart';
import 'package:control_contable/features/home/presentation/cobalto/settings_tab.dart';
import 'package:control_contable/features/home/presentation/home_screen.dart';
import 'package:go_router/go_router.dart';

/// Routes owned by the home feature.
final List<RouteBase> homeRoutes = [
  GoRoute(
    path: AppRoutes.home,
    builder: (context, state) => const HomeScreen(),
  ),
];

/// Locations of the Cobalto shell's own tabs (PLAN-redesign-cobalto RD-2.1).
/// They exist only while `module_redesign_cobalto` is on; every other
/// location is the same in both routers, so links work either way.
abstract final class CobaltoTabRoutes {
  /// Movimientos: incomes and expenses.
  static const movements = '/movimientos';

  /// Anual: History and the annual estimate.
  static const annual = '/resumen-anual';

  /// Ajustes: account, taxpayer, reminders, sign-out.
  static const settings = '/ajustes';
}

/// Whether [location] exists only inside the Cobalto shell (a tab root).
bool isCobaltoTabLocation(Uri location) => const {
  CobaltoTabRoutes.movements,
  CobaltoTabRoutes.annual,
  CobaltoTabRoutes.settings,
}.contains(location.path);

/// The branch root of each tab slot, in branch order (see
/// [cobaltoBranchSlots]).
GoRoute _tabRoot(CobaltoNavSlot slot) => switch (slot) {
  CobaltoNavSlot.inicio => GoRoute(
    path: AppRoutes.home,
    builder: (context, state) => const HomeScreen(),
  ),
  CobaltoNavSlot.movimientos => GoRoute(
    path: CobaltoTabRoutes.movements,
    builder: (context, state) => const MovementsTab(),
  ),
  CobaltoNavSlot.anual => GoRoute(
    path: CobaltoTabRoutes.annual,
    builder: (context, state) => const AnnualTab(),
  ),
  CobaltoNavSlot.ajustes => GoRoute(
    path: CobaltoTabRoutes.settings,
    builder: (context, state) => const SettingsTab(),
  ),
  CobaltoNavSlot.capturar => throw ArgumentError.value(
    slot,
    'slot',
    'Capturar is an action, not a tab',
  ),
};

/// The Cobalto navigation shell, in place of [homeRoutes] while the
/// redesign is on: one branch per tab, each keeping its own navigator and
/// state. Module screens stay top-level routes pushed over the shell, so
/// their paths (and every link to them) do not change.
///
/// Built fresh for each router: a branch's navigator key belongs to one
/// router.
List<RouteBase> cobaltoShellRoutes() => [
  StatefulShellRoute.indexedStack(
    builder: (context, state, shell) => CobaltoShell(shell: shell),
    branches: [
      for (final slot in cobaltoBranchSlots)
        StatefulShellBranch(routes: [_tabRoot(slot)]),
    ],
  ),
];

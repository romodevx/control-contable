import 'dart:async';

import 'package:control_contable/core/widgets/cobalto/bottom_nav.dart';
import 'package:control_contable/features/home/presentation/cobalto/capture_sheet.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

/// The slot of each shell branch, in branch order. Capturar has no branch:
/// it is an action (the capture sheet), never a place.
const List<CobaltoNavSlot> cobaltoBranchSlots = [
  CobaltoNavSlot.inicio,
  CobaltoNavSlot.movimientos,
  CobaltoNavSlot.anual,
  CobaltoNavSlot.ajustes,
];

/// Branch of Inicio, where system back ends before leaving the app.
final int _homeBranch = cobaltoBranchSlots.indexOf(CobaltoNavSlot.inicio);

/// The Cobalto navigation shell (PLAN-redesign-cobalto RD-2.1): the open
/// tab over [CobaltoBottomNav].
///
/// - A tab keeps its state while another is open (`indexedStack`); tapping
///   the open tab again returns it to its root.
/// - Capturar opens [CaptureSheet] and leaves the tab as it was.
/// - System back (Android) on a tab other than Inicio goes to Inicio; on
///   Inicio it leaves the app. Screens pushed over the shell pop first.
class CobaltoShell extends StatelessWidget {
  /// The shell around [shell], go_router's branch container.
  const new({required this.shell, super.key});

  /// The branches and the open one.
  final StatefulNavigationShell shell;

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: shell.currentIndex == _homeBranch,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) shell.goBranch(_homeBranch);
    },
    child: Scaffold(
      body: shell,
      bottomNavigationBar: CobaltoBottomNav(
        selected: cobaltoBranchSlots[shell.currentIndex],
        onSelected: (slot) => _select(context, slot),
      ),
    ),
  );

  void _select(BuildContext context, CobaltoNavSlot slot) {
    if (slot == CobaltoNavSlot.capturar) {
      unawaited(showCaptureSheet(context));
      return;
    }
    final branch = cobaltoBranchSlots.indexOf(slot);
    shell.goBranch(branch, initialLocation: branch == shell.currentIndex);
  }
}

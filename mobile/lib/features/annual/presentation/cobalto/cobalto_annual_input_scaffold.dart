import 'package:control_contable/core/router/back_navigation.dart';
import 'package:control_contable/core/theme/app_spacing.dart';
import 'package:control_contable/core/widgets/cobalto/page_header.dart';
import 'package:control_contable/features/annual/annual_routes.dart';
import 'package:flutter/material.dart';

/// The frame of a Cobalto annual input screen (PLAN-redesign-cobalto
/// RD-8.3: PagosPresentados, DeduccionesPersonales, ConstanciasSueldo): a
/// back header with [title] and [subtitle], the screen's [body], and its
/// one [action] ("Agregar deducción") full width at the bottom.
///
/// Back asks the page first, so a form's leave guard still decides; on a
/// first page (a deep link) it goes to the annual estimate.
class CobaltoAnnualInputScaffold extends StatelessWidget {
  /// The frame of [body] under [title].
  const new({
    required this.title,
    required this.subtitle,
    required this.body,
    this.action,
    super.key,
  });

  /// The screen's name.
  final String title;

  /// What it covers ("2026 · bajan tu ISR anual").
  final String subtitle;

  /// The screen's content.
  final Widget body;

  /// The bottom action; none when `null`.
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final action = this.action;
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            CobaltoPageHeader(
              title: title,
              subtitle: subtitle,
              action: CobaltoHeaderAction.back,
              onAction: () =>
                  maybePopOrGo(context, fallback: AnnualRoutes.estimate),
            ),
            Expanded(child: body),
          ],
        ),
      ),
      bottomNavigationBar: action == null
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.gutter,
                  AppSpacing.xs,
                  AppSpacing.gutter,
                  AppSpacing.sm,
                ),
                child: action,
              ),
            ),
    );
  }
}

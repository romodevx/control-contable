import 'dart:async';

import 'package:control_contable/api/generated/models/expense.dart';
import 'package:control_contable/api/generated/models/taxpayer.dart';
import 'package:control_contable/core/fiscal/iva_labels.dart';
import 'package:control_contable/core/flags/app_module.dart';
import 'package:control_contable/core/flags/flags_provider.dart';
import 'package:control_contable/core/forms/money.dart';
import 'package:control_contable/core/records/record_list.dart';
import 'package:control_contable/core/records/record_month.dart';
import 'package:control_contable/core/theme/app_spacing.dart';
import 'package:control_contable/core/theme/app_tokens.dart';
import 'package:control_contable/core/widgets/cobalto/form_card.dart';
import 'package:control_contable/core/widgets/cobalto/hero_card.dart';
import 'package:control_contable/core/widgets/cobalto/page_header.dart';
import 'package:control_contable/core/widgets/cobalto/section_card.dart';
import 'package:control_contable/core/widgets/cobalto/verdict_pill.dart';
import 'package:control_contable/core/widgets/estimate_legend.dart';
import 'package:control_contable/core/widgets/load_status.dart';
import 'package:control_contable/features/ai_assist/presentation/ai_advice_action.dart';
import 'package:control_contable/features/expenses/application/expense_advice_request.dart';
import 'package:control_contable/features/expenses/expenses_routes.dart';
import 'package:control_contable/features/expenses/presentation/expense_category_names.dart';
import 'package:control_contable/features/expenses/presentation/expense_copy.dart';
import 'package:control_contable/features/expenses/presentation/expense_delete_action.dart';
import 'package:control_contable/features/expenses/presentation/expense_edit_screen.dart';
import 'package:control_contable/features/taxpayers/application/active_taxpayer.dart';
import 'package:control_contable/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

/// Separator of the facts under the hero amount.
const String _factSeparator = ' · ';

/// DetalleGasto (PLAN-redesign-cobalto RD-5.3): one expense, read-only,
/// its stored verdict with the legend and, with `module_aiassist` on, the
/// inline AI advice (RD-6.3), with *Editar* (the existing edit page) and
/// *Eliminar* (the existing delete: at once, with Undo; allowed while
/// read-only).
///
/// Every amount is a server field shown as sent: the hero is
/// `total_cents`; `amount_cents`, `iva_cents` and the withholdings are
/// their own lines. Nothing is added up here.
///
/// [initial] is the expense the list handed over; without it (a deep
/// link), and again after an edit, the expense is read from the server.
class ExpenseDetailScreen extends ConsumerStatefulWidget {
  /// The detail of [expenseId].
  const new({required this.expenseId, this.initial, super.key});

  /// Which expense.
  final String expenseId;

  /// The expense as the list showed it, when opened from the list.
  final Expense? initial;

  @override
  ConsumerState<ExpenseDetailScreen> createState() =>
      _ExpenseDetailScreenState();
}

class _ExpenseDetailScreenState extends ConsumerState<ExpenseDetailScreen> {
  late Expense? _handed = widget.initial?.id == widget.expenseId
      ? widget.initial
      : null;

  /// Back to the previous screen; with no stack it lands on the expenses
  /// list (Movimientos with the redesign on) instead of doing nothing.
  void _back() {
    if (context.canPop()) {
      context.pop();
      return;
    }
    context.go(ExpensesRoutes.list);
  }

  Future<void> _edit(Expense expense, ExpenseRef key) async {
    await context.push<void>(ExpensesRoutes.editOf(expense.id), extra: expense);
    if (!mounted) return;
    // The edit may have changed it: show the stored expense again.
    ref.invalidate(storedExpenseProvider(key));
    setState(() => _handed = null);
  }

  Future<void> _delete(Expense expense) async {
    final RecordListQuery query = (
      taxpayerId: expense.taxpayerId,
      period: RecordMonth.ofDate(parseBusinessDate(expense.paidOn)).period,
      regime: null,
    );
    await deleteExpense(context, ref, query, expense);
    if (mounted) _back();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final taxpayer = ref.watch(activeTaxpayerProvider).value;
    if (taxpayer == null) {
      return _Status(onBack: _back, message: l10n.expensesLoading, busy: true);
    }
    final key = (taxpayerId: taxpayer.id, expenseId: widget.expenseId);
    final handed = _handed;
    if (handed != null) return _detail(handed, taxpayer, key);
    return switch (ref.watch(storedExpenseProvider(key))) {
      AsyncData(:final value) => _detail(value, taxpayer, key),
      AsyncError() => _Status(onBack: _back, message: l10n.expensesLoadFailed),
      _ => _Status(onBack: _back, message: l10n.expensesLoading, busy: true),
    };
  }

  Widget _detail(Expense expense, Taxpayer taxpayer, ExpenseRef key) {
    final l10n = AppLocalizations.of(context);
    final period = RecordMonth.ofDate(parseBusinessDate(expense.paidOn)).period;
    final names = watchExpenseCategoryNames(
      ref,
      taxpayer: taxpayer,
      period: period,
      regime: expense.regimeCode,
    );
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            CobaltoPageHeader(
              title: l10n.cobaltoExpenseDetailTitle,
              action: CobaltoHeaderAction.back,
              onAction: _back,
            ),
            Expanded(
              child: _DetailBody(
                expense: expense,
                taxpayer: taxpayer,
                categoryName:
                    names[expense.categoryCode] ?? expense.categoryCode,
                showAdvice: ref.useFlag(AppModule.aiAssist),
              ),
            ),
          ],
        ),
      ),
      bottomNavigationBar: _Actions(
        onDelete: () => unawaited(_delete(expense)),
        onEdit: () => unawaited(_edit(expense, key)),
      ),
    );
  }
}

/// The hero, the deductibility card and the facts of [expense].
class _DetailBody extends StatelessWidget {
  const new({
    required this.expense,
    required this.taxpayer,
    required this.categoryName,
    required this.showAdvice,
  });

  final Expense expense;
  final Taxpayer taxpayer;
  final String categoryName;

  /// Whether `module_aiassist` is on: only then does the card hold the
  /// advice (and its spacing).
  final bool showAdvice;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final text = Theme.of(context).textTheme;
    final description = expense.description;
    final paidOn = _shortDate(context, parseBusinessDate(expense.paidOn));
    return ListView(
      padding: const EdgeInsets.all(AppSpacing.gutter),
      children: [
        Text(description ?? categoryName, style: text.titleLarge),
        if (description != null) Text(categoryName, style: text.bodySmall),
        const SizedBox(height: AppSpacing.sm),
        CobaltoHeroCard(
          label: l10n.cobaltoExpensePaid,
          amountCents: expense.totalCents,
          notes: [
            [
              paidOn,
              paymentMethodLabel(expense.paymentMethod, l10n),
            ].join(_factSeparator),
          ],
        ),
        const SizedBox(height: AppSpacing.sm),
        CobaltoFormCard(
          title: l10n.cobaltoDeductibleSection,
          children: [
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: _Verdict(deductible: expense.deductible),
            ),
            EstimateLegend(text: expense.legend),
            // RD-6.3: the AI advice, inline.
            if (showAdvice)
              AiAdviceAction(
                taxpayerId: expense.taxpayerId,
                request: () => expenseAdviceRequest(expense),
              ),
          ],
        ),
        const SizedBox(height: AppSpacing.sm),
        CobaltoSectionCard(
          title: l10n.cobaltoDetailFacts,
          children: [
            for (final (label, value, spoken) in _facts(l10n, paidOn))
              _FactRow(label: label, value: value, spoken: spoken),
          ],
        ),
      ],
    );
  }

  /// The facts, top to bottom: label, value and, for an amount, how a
  /// screen reader says it.
  List<(String, String, String?)> _facts(AppLocalizations l10n, String paid) {
    (String, String, String?) money(String label, int cents) =>
        (label, formatPesos(cents), spokenMoney(cents));
    final regime = taxpayer.regimes
        .where((r) => r.regimeCode == expense.regimeCode)
        .firstOrNull;
    final description = expense.description;
    return [
      (l10n.expenseFieldPaidOn, paid, null),
      (
        l10n.expenseFieldPaymentMethod,
        paymentMethodLabel(expense.paymentMethod, l10n),
        null,
      ),
      (
        l10n.expenseFieldRegime,
        regime == null
            ? expense.regimeCode
            : '${regime.regimeCode}$_factSeparator${regime.name}',
        null,
      ),
      money(l10n.cobaltoDetailSubtotal, expense.amountCents),
      money(
        l10n.cobaltoDetailIva(ivaRateLabel(expense.ivaRate, l10n)),
        expense.ivaCents,
      ),
      if (expense.isrWithheldCents > 0)
        money(l10n.cobaltoDetailIsrWithheld, expense.isrWithheldCents),
      if (expense.ivaWithheldCents > 0)
        money(l10n.cobaltoDetailIvaWithheld, expense.ivaWithheldCents),
      money(l10n.cobaltoDetailTotal, expense.totalCents),
      (
        l10n.cobaltoDetailCfdi,
        expense.cfdiUuid ??
            (expense.hasCfdi
                ? l10n.cobaltoDetailWithCfdi
                : l10n.cobaltoDetailNoCfdi),
        null,
      ),
      if (description != null)
        (l10n.expenseFieldDescription, description, null),
    ];
  }

  /// es-MX short date with its year ("8 oct 2026").
  static String _shortDate(BuildContext context, DateTime day) =>
      '${MaterialLocalizations.of(context).formatShortMonthDay(day)} '
      '${day.year}';
}

/// "Deducible" / "No deducible" on a tinted pill, from the server's
/// `deductible`.
class _Verdict extends StatelessWidget {
  const new({required this.deductible});

  final bool deductible;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colors = context.tokens.colors;
    return CobaltoVerdictPill(
      label: deductible ? l10n.cobaltoDeductible : l10n.cobaltoNotDeductible,
      icon: deductible ? Icons.check : Icons.block,
      color: deductible ? colors.favor : colors.muted,
    );
  }
}

/// One fact: its label and value on a line (wrapping at large text), read
/// as one phrase.
class _FactRow extends StatelessWidget {
  const new({required this.label, required this.value, this.spoken});

  final String label;
  final String value;
  final String? spoken;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Semantics(
      container: true,
      label: '$label: ${spoken ?? value}',
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md,
          vertical: AppSpacing.sm,
        ),
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          spacing: AppSpacing.sm,
          children: [
            Text(label, style: text.bodySmall),
            Text(value, style: text.bodyMedium, textAlign: TextAlign.end),
          ],
        ),
      ),
    );
  }
}

/// *Eliminar* and *Editar*, pinned under the facts.
class _Actions extends StatelessWidget {
  const new({required this.onDelete, required this.onEdit});

  final VoidCallback onDelete;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final error = context.tokens.colors.error;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.md,
          AppSpacing.sm,
          AppSpacing.md,
          AppSpacing.sm,
        ),
        child: Row(
          spacing: AppSpacing.sm,
          children: [
            OutlinedButton.icon(
              onPressed: onDelete,
              style: OutlinedButton.styleFrom(
                foregroundColor: error,
                side: BorderSide(color: error),
              ),
              icon: const Icon(Icons.delete_outline),
              label: Text(l10n.cobaltoDetailDelete),
            ),
            Expanded(
              child: FilledButton.icon(
                onPressed: onEdit,
                icon: const Icon(Icons.edit_outlined),
                label: Text(l10n.cobaltoDetailEdit),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The page while the expense loads or when it cannot.
class _Status extends StatelessWidget {
  const new({required this.onBack, required this.message, this.busy = false});

  final VoidCallback onBack;
  final String message;
  final bool busy;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          CobaltoPageHeader(
            title: AppLocalizations.of(context).cobaltoExpenseDetailTitle,
            action: CobaltoHeaderAction.back,
            onAction: onBack,
          ),
          Padding(
            padding: const EdgeInsets.all(AppSpacing.gutter),
            child: busy
                ? LoadStatus(message: message, busy: true)
                : Text(message),
          ),
        ],
      ),
    ),
  );
}

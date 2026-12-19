import 'package:control_contable/api/generated/models/expense_category.dart';
import 'package:control_contable/api/generated/models/taxpayer.dart';
import 'package:control_contable/core/fiscal/regimes_held.dart';
import 'package:control_contable/features/expenses/application/expense_categories.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Expense category names by code for [taxpayer]'s [period], read from the
/// catalog of [regime] (else the first regime held that month; the names
/// are the same for every regime). Empty while the catalog loads or when it
/// cannot, and rows show the code.
Map<String, String> watchExpenseCategoryNames(
  WidgetRef ref, {
  required Taxpayer taxpayer,
  required String period,
  String? regime,
}) {
  final code =
      regime ?? regimesHeldIn(taxpayer, period).firstOrNull?.regimeCode;
  if (code == null) return const {};
  final catalog = ref.watch(
    expenseCatalogProvider((taxpayerId: taxpayer.id, regime: code, on: null)),
  );
  return {
    for (final category in catalog.value?.items ?? const <ExpenseCategory>[])
      category.code: category.name,
  };
}

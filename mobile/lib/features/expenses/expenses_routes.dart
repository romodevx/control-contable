import 'package:control_contable/api/generated/models/expense.dart';
import 'package:control_contable/core/flags/app_module.dart';
import 'package:control_contable/core/records/record_month.dart';
import 'package:control_contable/core/router/feature_module.dart';
import 'package:control_contable/core/widgets/cobalto/redesign_switch.dart';
import 'package:control_contable/features/expenses/presentation/cobalto/expense_detail_screen.dart';
import 'package:control_contable/features/expenses/presentation/expense_edit_screen.dart';
import 'package:control_contable/features/expenses/presentation/expense_form_screen.dart';
import 'package:control_contable/features/expenses/presentation/expenses_screen.dart';
import 'package:go_router/go_router.dart';

/// Locations owned by `module_expenses`. They scope to the active
/// taxpayer, so no taxpayer id travels in the location.
abstract final class ExpensesRoutes {
  /// The month list (M4-09).
  static const list = '/gastos';

  /// The month list opened on [period] (`YYYY-MM`; History, US-H6).
  static String listOf(String period) =>
      Uri(path: list, queryParameters: {recordMonthQuery: period}).toString();

  /// The new-expense page (M4-10).
  static const create = '/gastos/nuevo';

  /// The detail of expense [expenseId] (RD-5.3, DetalleGasto) while
  /// `module_redesign_cobalto` is on; its edit page while it is off.
  static String detailOf(String expenseId) =>
      '$list/${Uri.encodeComponent(expenseId)}';

  /// The edit page of expense [expenseId] (M4-10, US-E2).
  static String editOf(String expenseId) =>
      '$list/${Uri.encodeComponent(expenseId)}/editar';
}

/// The expenses slice: unreachable while `module_expenses` is off (the
/// server's `404` is the security boundary).
final FeatureModule expensesFeature = FeatureModule(
  module: AppModule.expenses,
  routes: [
    GoRoute(
      path: ExpensesRoutes.list,
      builder: (context, state) => ExpensesScreen(
        initialPeriod: state.uri.queryParameters[recordMonthQuery],
      ),
      routes: [
        GoRoute(
          path: 'nuevo',
          builder: (context, state) => const ExpenseFormScreen(),
        ),
        GoRoute(
          path: ':expenseId/editar',
          builder: (context, state) => ExpenseEditScreen(
            expenseId: state.pathParameters['expenseId']!,
            initial: state.extra is Expense ? state.extra! as Expense : null,
          ),
        ),
        // After `:expenseId/editar`, so an edit location never stops here.
        GoRoute(
          path: ':expenseId',
          builder: (context, state) {
            final id = state.pathParameters['expenseId']!;
            final initial = state.extra is Expense
                ? state.extra! as Expense
                : null;
            return RedesignSwitch(
              cobalto: (_) =>
                  ExpenseDetailScreen(expenseId: id, initial: initial),
              legacy: (_) => ExpenseEditScreen(expenseId: id, initial: initial),
            );
          },
        ),
      ],
    ),
  ],
);

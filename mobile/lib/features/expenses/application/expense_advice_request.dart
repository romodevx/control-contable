import 'package:control_contable/api/generated/models/deductibility_advice_request.dart';
import 'package:control_contable/api/generated/models/expense.dart';

/// The "¿Es deducible?" question about a stored [expense] (DetalleGasto,
/// PLAN-redesign-cobalto RD-6.3): its facts as the server stored them.
/// The amount is the server's `total_cents` (the advisor needs the paid
/// total for the cash limit), never a sum made here.
DeductibilityAdviceRequest expenseAdviceRequest(Expense expense) =>
    DeductibilityAdviceRequest(
      regimeCode: expense.regimeCode,
      categoryCode: expense.categoryCode,
      description: expense.description ?? '',
      amountCents: expense.totalCents,
      paymentMethod: expense.paymentMethod,
      hasCfdi: expense.hasCfdi,
      paidOn: expense.paidOn,
    );

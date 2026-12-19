import 'package:control_contable/api/generated/models/deductibility_advice_request.dart';
import 'package:control_contable/api/generated/models/payment_method.dart';
import 'package:control_contable/features/expenses/application/expense_advice_request.dart';
import 'package:flutter_test/flutter_test.dart';

import 'expenses_fakes.dart';

void main() {
  test("RD-6.3 a stored expense asks with the server's facts as stored", () {
    final stored = expense(
      regime: '626',
      category: 'papeleria',
      amountCents: 125000,
      ivaCents: 20000,
      // One centavo off the sum on purpose: the server's total is sent.
      totalCents: 145001,
      paymentMethod: PaymentMethod.cash,
      paidOn: '2026-12-09',
      hasCfdi: false,
      description: 'Papelería Lumen',
    );

    expect(
      expenseAdviceRequest(stored),
      const DeductibilityAdviceRequest(
        regimeCode: '626',
        categoryCode: 'papeleria',
        description: 'Papelería Lumen',
        amountCents: 145001,
        paymentMethod: PaymentMethod.cash,
        hasCfdi: false,
        paidOn: '2026-12-09',
      ),
    );
  });

  test('RD-6.3 an expense without a description asks by its category', () {
    final request = expenseAdviceRequest(expense(description: null));

    expect(request.description, isEmpty);
    expect(request.categoryCode, 'software');
  });
}

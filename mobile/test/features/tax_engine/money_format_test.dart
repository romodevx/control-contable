import 'dart:io';

import 'package:control_contable/features/tax_engine/domain/money_format.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('formatMoney', () {
    test('formats centavos in es-MX with the peso sign', () {
      expect(formatMoney(228429), r'$2,284.29');
      expect(formatMoney(16633333), r'$166,333.33');
      expect(formatMoney(0), r'$0.00');
      expect(formatMoney(5), r'$0.05');
    });

    test('uses a real minus sign for negative amounts', () {
      expect(formatMoney(-92400), r'−$924.00');
    });

    test('never loses a centavo on large amounts (integer arithmetic)', () {
      expect(formatMoney(999999999999999), r'$9,999,999,999,999.99');
    });
  });

  test('re-exports nothing: spokenMoney comes from core/forms/money.dart', () {
    final source = File('lib/features/tax_engine/domain/money_format.dart')
        .readAsStringSync();

    expect(source, isNot(contains('export ')));
  });
}

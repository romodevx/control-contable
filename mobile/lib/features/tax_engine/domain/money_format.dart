import 'package:control_contable/core/forms/money.dart';

export 'package:control_contable/core/forms/money.dart' show spokenMoney;

/// The minus sign (U+2212) of negative amounts (DIRECTIONS.md "Numbers").
const String minusSign = '−';

/// [centavos] as es-MX money: `$2,284.29`, `−$924.00`. Integer arithmetic
/// only; the app formats and never rounds (MODULE-tax-engine §2.7).
String formatMoney(int centavos) {
  final sign = centavos < 0 ? minusSign : '';
  return '$sign\$${formatCentavos(centavos.abs())}';
}

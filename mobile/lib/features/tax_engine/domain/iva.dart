import 'package:control_contable/api/generated/models/iva_components.dart';
import 'package:control_contable/api/generated/models/regime_estimate_status.dart';
import 'package:control_contable/api/generated/models/tax_result_outcome.dart';
import 'package:control_contable/api/generated/models/taxpayer_estimate.dart';
import 'package:control_contable/api/generated/models/taxpayer_estimate_status.dart';
import 'package:control_contable/api/generated/models/taxpayer_iva_components.dart';

/// Whether a regime adds anything to the month's consolidated IVA: any of
/// its [components] is non-zero (MODULE-tax-engine §2.6).
bool contributesIva(IvaComponents? components) =>
    components != null &&
    (components.chargedCollectedCents != 0 ||
        components.creditablePaidCents != 0 ||
        components.withheldFromTaxpayerCents != 0 ||
        components.definitiveExcludedCents != 0);

/// How many regimes of [estimate] add to the month's consolidated IVA
/// (more than one: the totals say the IVA is consolidated). O(regimes).
int ivaContributorsOf(TaxpayerEstimate estimate) =>
    estimate.regimes.where((r) => contributesIva(r.ivaComponents)).length;

/// Whether [estimate]'s figures depend on missing inputs: any regime is
/// incomplete or, when the caller knows it, the [taxpayerStatus] (the
/// dashboard's trend point) says so. The server derives the taxpayer
/// status from the same regimes, so both agree; the status only adds a
/// mark the regimes may not carry, never removes one. O(regimes).
bool isEstimateIncomplete(
  TaxpayerEstimate estimate, {
  TaxpayerEstimateStatus? taxpayerStatus,
}) =>
    taxpayerStatus == TaxpayerEstimateStatus.incomplete ||
    estimate.regimes.any((r) => r.status == RegimeEstimateStatus.incomplete);

/// The note under the month's IVA equation.
enum IvaEquationNote {
  /// The deductions exceed the IVA charged: a saldo a favor.
  inFavor,

  /// IVA charged less IVA paid.
  payable,

  /// IVA charged less IVA paid and IVA already paid by withholdings.
  payableWithheld,
}

/// Which note explains the IVA equation of [outcome] with the server's
/// [components]: withholdings are named only when a line shows them.
IvaEquationNote ivaEquationNoteOf(
  TaxResultOutcome outcome,
  TaxpayerIvaComponents components,
) {
  if (outcome == TaxResultOutcome.inFavor) return IvaEquationNote.inFavor;
  final withholdings =
      components.withheldFromTaxpayerCents > 0 ||
      components.definitiveExcludedCents > 0;
  return withholdings
      ? IvaEquationNote.payableWithheld
      : IvaEquationNote.payable;
}

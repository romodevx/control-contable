import 'package:control_contable/api/generated/models/iva_components.dart';
import 'package:control_contable/api/generated/models/tax_result_outcome.dart';
import 'package:control_contable/api/generated/models/taxpayer_estimate_status.dart';
import 'package:control_contable/api/generated/models/taxpayer_iva_components.dart';
import 'package:control_contable/features/tax_engine/domain/iva.dart';
import 'package:flutter_test/flutter_test.dart';

import 'estimate_fixtures.dart';

IvaComponents _components({
  int charged = 0,
  int creditable = 0,
  int withheld = 0,
  int excluded = 0,
}) => IvaComponents(
  chargedCollectedCents: charged,
  creditablePaidCents: creditable,
  withheldFromTaxpayerCents: withheld,
  definitiveExcludedCents: excluded,
);

void main() {
  test('a regime with no IVA components does not contribute', () {
    expect(contributesIva(null), isFalse);
    expect(contributesIva(_components()), isFalse);
  });

  test('any non-zero component contributes to the month IVA', () {
    expect(contributesIva(_components(charged: 1)), isTrue);
    expect(contributesIva(_components(creditable: 1)), isTrue);
    expect(contributesIva(_components(withheld: 1)), isTrue);
    expect(contributesIva(_components(excluded: 1)), isTrue);
  });

  group('isEstimateIncomplete', () {
    final complete = estimateFrom(
      estimateJson(regimes: [regimeJson('612', isrCents: 100)]),
    );
    final oneIncomplete = estimateFrom(
      estimateJson(
        regimes: [
          regimeJson('612', isrCents: 100),
          regimeJson('625', isrCents: 100, status: 'incomplete'),
        ],
      ),
    );

    test('any regime missing inputs makes the estimate incomplete', () {
      expect(isEstimateIncomplete(complete), isFalse);
      expect(isEstimateIncomplete(oneIncomplete), isTrue);
    });

    test('a taxpayer-level "incomplete" marks it too, whatever the regimes '
        'say', () {
      expect(
        isEstimateIncomplete(
          complete,
          taxpayerStatus: TaxpayerEstimateStatus.incomplete,
        ),
        isTrue,
      );
      for (final status in [
        TaxpayerEstimateStatus.complete,
        TaxpayerEstimateStatus.partial,
        TaxpayerEstimateStatus.none,
      ]) {
        expect(
          isEstimateIncomplete(complete, taxpayerStatus: status),
          isFalse,
          reason: '$status',
        );
        expect(
          isEstimateIncomplete(oneIncomplete, taxpayerStatus: status),
          isTrue,
          reason: '$status',
        );
      }
    });
  });

  test('ivaContributorsOf counts the regimes adding to the month IVA', () {
    final estimate = estimateFrom(
      estimateJson(
        regimes: [
          regimeJson('612', isrCents: 100),
          regimeJson('625', isrCents: 100),
          regimeJson('605', iva: null),
          regimeJson(
            '606',
            iva: taxpayerIvaComponents(charged: 0, creditable: 0),
          ),
        ],
      ),
    );

    expect(ivaContributorsOf(estimate), 2);
    expect(ivaContributorsOf(estimateFrom(estimateJson(regimes: []))), 0);
  });

  group('ivaEquationNoteOf', () {
    TaxpayerIvaComponents taxpayer({int withheld = 0, int excluded = 0}) =>
        TaxpayerIvaComponents(
          chargedCollectedCents: 776000,
          creditablePaidCents: 197440,
          withheldFromTaxpayerCents: withheld,
          definitiveExcludedCents: excluded,
        );

    test('a saldo a favor explains the balance, whatever the lines', () {
      for (final components in [
        taxpayer(),
        taxpayer(withheld: 1),
        taxpayer(excluded: 1),
      ]) {
        expect(
          ivaEquationNoteOf(TaxResultOutcome.inFavor, components),
          IvaEquationNote.inFavor,
        );
      }
    });

    test('payable or zero: the plain note without withholdings', () {
      expect(
        ivaEquationNoteOf(TaxResultOutcome.payable, taxpayer()),
        IvaEquationNote.payable,
      );
      expect(
        ivaEquationNoteOf(TaxResultOutcome.zero, taxpayer()),
        IvaEquationNote.payable,
      );
    });

    test('payable with retained or definitive IVA names them', () {
      expect(
        ivaEquationNoteOf(TaxResultOutcome.payable, taxpayer(withheld: 1)),
        IvaEquationNote.payableWithheld,
      );
      expect(
        ivaEquationNoteOf(TaxResultOutcome.payable, taxpayer(excluded: 1)),
        IvaEquationNote.payableWithheld,
      );
    });
  });
}

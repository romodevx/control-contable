import 'package:control_contable/api/generated/models/person_type.dart';
import 'package:flutter/foundation.dart';

/// What the create-taxpayer form can take from a Constancia de Situación
/// Fiscal (CSF). Read on the device; never stored or sent as a whole.
@immutable
class CsfData {
  /// Creates the data read from one CSF.
  const new({
    required this.rfc,
    required this.personType,
    required this.displayName,
    required this.regimes,
    this.idCif,
  });

  /// Normalized RFC (upper-case, no separators).
  final String rfc;

  /// From the RFC length: 13 física, 12 moral.
  final PersonType personType;

  /// Full name (física) or razón social (moral), at most 80 characters.
  final String displayName;

  /// The CSF's `idCIF`: with the RFC it opens the SAT validation page.
  final String? idCif;

  /// Regimes still in force on the CSF (no Fecha Fin), in CSF order.
  final List<CsfRegime> regimes;

  @override
  bool operator ==(Object other) =>
      other is CsfData &&
      other.rfc == rfc &&
      other.personType == personType &&
      other.displayName == displayName &&
      other.idCif == idCif &&
      listEquals(other.regimes, regimes);

  @override
  int get hashCode =>
      Object.hash(rfc, personType, displayName, idCif, Object.hashAll(regimes));
}

/// One regime row of the CSF mapped to its SAT `c_RegimenFiscal` key.
@immutable
class CsfRegime {
  /// Creates a regime row.
  const new({required this.code, required this.satName, this.startDate});

  /// SAT `c_RegimenFiscal` key, for example `626`.
  final String code;

  /// The description as the CSF prints it.
  final String satName;

  /// The CSF's Fecha Inicio; information only (the app's `start_period` is
  /// the current month, MODULE-taxpayers §2.4).
  final DateTime? startDate;

  @override
  bool operator ==(Object other) =>
      other is CsfRegime &&
      other.code == code &&
      other.satName == satName &&
      other.startDate == startDate;

  @override
  int get hashCode => Object.hash(code, satName, startDate);
}

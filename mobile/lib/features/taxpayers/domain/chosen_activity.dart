import 'package:control_contable/api/generated/models/economic_activity_selection.dart';
import 'package:control_contable/features/taxpayers/domain/activity_text.dart';
import 'package:flutter/foundation.dart';

/// A SAT activity the user picked (catalog row or AI suggestion) with the
/// short label they confirm (owner decision D1: only the code and this
/// label are stored; the free-text description never is).
@immutable
class ChosenActivity {
  /// The activity [code] read as [satDescription], named [label].
  const new({
    required this.code,
    required this.satDescription,
    required this.label,
  });

  /// The SAT catalog code (Anexo 6).
  final String code;

  /// The SAT catalog description, shown next to the label.
  final String satDescription;

  /// The short label, as typed (cleaned when sent).
  final String label;

  /// What `economic_activity` sends: the code and the label on one line.
  EconomicActivitySelection get selection =>
      EconomicActivitySelection(code: code, label: singleLine(label));

  /// The same activity named [newLabel].
  ChosenActivity withLabel(String newLabel) => ChosenActivity(
    code: code,
    satDescription: satDescription,
    label: newLabel,
  );

  @override
  bool operator ==(Object other) =>
      other is ChosenActivity &&
      other.code == code &&
      other.satDescription == satDescription &&
      other.label == label;

  @override
  int get hashCode => Object.hash(code, satDescription, label);

  @override
  String toString() => 'ChosenActivity($code, $label)';
}

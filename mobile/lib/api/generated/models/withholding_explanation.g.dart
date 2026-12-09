// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'withholding_explanation.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

_WithholdingExplanation _$WithholdingExplanationFromJson(
  Map<String, dynamic> json,
) => _WithholdingExplanation(
  ruleId: json['rule_id'] as WithholdingRuleId,
  text: json['text'] as String,
);

Map<String, dynamic> _$WithholdingExplanationToJson(
  _WithholdingExplanation instance,
) => <String, dynamic>{'rule_id': instance.ruleId, 'text': instance.text};

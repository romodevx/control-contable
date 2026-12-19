import 'package:control_contable/core/flags/app_module.dart';
import 'package:flutter_test/flutter_test.dart';

/// One state of a module flag a flag-aware suite runs under: `enabled` is
/// what `GET /v1/flags` answers (pass it to `pumpControlContableApp`).
typedef FlagVariant = ({String name, bool isOn, Set<AppModule> enabled});

/// [module] ON, then OFF, each on top of [base] (the other modules the
/// screen needs). Flag-aware suites run every case under both
/// (`~/.claude/rules/testing.md`: each module with its flag ON and OFF).
List<FlagVariant> flagVariants(
  AppModule module, {
  Set<AppModule> base = const {},
}) => [
  (name: '${module.key} ON', isOn: true, enabled: {...base, module}),
  (name: '${module.key} OFF', isOn: false, enabled: {...base}..remove(module)),
];

/// Registers [body] as one widget test per [flagVariants] state, named
/// "[description] [<key> ON|OFF]".
void testWidgetsFlagOnOff(
  String description,
  AppModule module,
  Future<void> Function(WidgetTester tester, FlagVariant variant) body, {
  Set<AppModule> base = const {},
}) {
  for (final variant in flagVariants(module, base: base)) {
    testWidgets(
      '$description [${variant.name}]',
      (tester) => body(tester, variant),
    );
  }
}

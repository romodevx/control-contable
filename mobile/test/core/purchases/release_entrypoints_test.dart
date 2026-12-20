import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The in-memory store and the `cmd/rcfake` driver are dev tools: only the
/// dev entrypoint may reach them, so staging and prod builds never compile
/// them in (M7 epic gate m3).
const Set<String> _devOnly = {
  'lib/core/purchases/fake_purchases_gateway.dart',
  'lib/core/purchases/rcfake_purchases_gateway.dart',
  'lib/core/purchases/dev_purchases_gateway.dart',
};

final RegExp _directive = RegExp(
  r'''^\s*(?:import|export)\s+(['"])(.+?)\1''',
  multiLine: true,
);

/// The package-local files [path] imports or exports, as package-root paths.
Iterable<String> _localDeps(String path) sync* {
  for (final match in _directive.allMatches(File(path).readAsStringSync())) {
    final uri = match.group(2)!;
    if (uri.startsWith('package:control_contable/')) {
      yield 'lib/${uri.substring('package:control_contable/'.length)}';
    } else if (!uri.contains(':')) {
      yield Uri.parse(path).resolve(uri).path;
    }
  }
}

/// Every package-local file reachable from [entrypoint].
Set<String> _closure(String entrypoint) {
  final seen = <String>{};
  final pending = [entrypoint];
  while (pending.isNotEmpty) {
    final path = pending.removeLast();
    if (!seen.add(path)) continue;
    pending.addAll(_localDeps(path));
  }
  return seen;
}

void main() {
  for (final flavor in ['staging', 'prod']) {
    test('the $flavor entrypoint never reaches the purchase fakes', () {
      expect(_closure('lib/main_$flavor.dart').intersection(_devOnly), isEmpty);
    });
  }

  test('the dev entrypoint wires them (the check sees real imports)', () {
    expect(_closure('lib/main_dev.dart'), containsAll(_devOnly));
  });
}

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// `core/` is shared by every feature, so it never imports one. The router
/// is the composition point that knows the home feature (documented in
/// `app_router.dart`); it is the only exception.
const Set<String> _composesFeatures = {'lib/core/router/app_router.dart'};

void main() {
  test('no core file imports a feature', () {
    final offenders = [
      for (final file in Directory('lib/core').listSync(recursive: true))
        if (file is File &&
            file.path.endsWith('.dart') &&
            !_composesFeatures.contains(file.path) &&
            file.readAsStringSync().contains(
              "import 'package:control_contable/features/",
            ))
          file.path,
    ];

    expect(offenders, isEmpty);
  });
}

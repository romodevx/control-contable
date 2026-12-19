import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// `core/` is shared by every feature, so it never imports one. The router
/// is the composition point that knows the home feature (documented in
/// `app_router.dart`); it is the only exception.
const Set<String> _composesFeatures = {'lib/core/router/app_router.dart'};

/// An `import` or `export` directive and its URI, in either quote style.
final RegExp _directive = RegExp(
  r'''^\s*(?:import|export)\s+(['"])(.+?)\1''',
  multiLine: true,
);

/// Whether [source], the contents of the file at [path] (relative to the
/// package root), imports or exports anything under `lib/features/`, by
/// package URI or by a relative path.
bool reachesFeatures(String path, String source) => _directive
    .allMatches(source)
    .map((match) => match.group(2)!)
    .any((uri) => _isFeature(path, uri));

bool _isFeature(String path, String uri) {
  if (uri.startsWith('package:')) {
    return uri.startsWith('package:control_contable/features/');
  }
  if (uri.startsWith('dart:')) return false;
  return Uri.parse(path).resolve(uri).path.startsWith('lib/features/');
}

void main() {
  test('no core file imports a feature', () {
    final offenders = [
      for (final file in Directory('lib/core').listSync(recursive: true))
        if (file is File &&
            file.path.endsWith('.dart') &&
            !_composesFeatures.contains(file.path) &&
            reachesFeatures(file.path, file.readAsStringSync()))
          file.path,
    ];

    expect(offenders, isEmpty);
  });

  group('the check catches', () {
    const path = 'lib/core/widgets/thing.dart';
    final reaching = {
      'a package import': "import 'package:control_contable/features/a.dart';",
      'double quotes': 'import "package:control_contable/features/a.dart";',
      'an export': "export 'package:control_contable/features/a.dart';",
      'a relative import': "import '../../features/a/b.dart';",
      'a relative export': 'export "../../features/a.dart" show A;',
      'a prefixed import': "import '../../features/a.dart' as a;",
    };
    for (final MapEntry(key: name, value: source) in reaching.entries) {
      test(name, () => expect(reachesFeatures(path, source), isTrue));
    }

    final clean = {
      'core by package': "import 'package:control_contable/core/a.dart';",
      'core by relative path': "import '../flags/app_module.dart';",
      'the SDK': "import 'dart:io';",
      'another package': "import 'package:go_router/go_router.dart';",
      'a mention outside a directive':
          "// see 'package:control_contable/features/a.dart'",
    };
    for (final MapEntry(key: name, value: source) in clean.entries) {
      test('not $name', () => expect(reachesFeatures(path, source), isFalse));
    }
  });
}

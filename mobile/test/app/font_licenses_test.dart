import 'dart:io';

import 'package:control_contable/app/font_licenses.dart';
import 'package:control_contable/core/theme/directions/cobalto.dart';
import 'package:control_contable/core/theme/directions/confianza_sobria.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yaml/yaml.dart';

const _oflTitle = 'SIL Open Font License, Version 1.1';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  tearDown(LicenseRegistry.reset);

  test('every bundled face ships its OFL notice in the app licenses', () async {
    registerFontLicenses();

    final entries = await LicenseRegistry.licenses.toList();
    String noticeFor(String family) => entries
        .where((entry) => entry.packages.contains(family))
        .expand((entry) => entry.paragraphs)
        .map((paragraph) => paragraph.text)
        .join('\n');

    expect(
      bundledFontFamilies,
      containsAll([
        'Public Sans',
        'Source Serif 4',
        'BricolageGrotesque',
        'InstrumentSans',
      ]),
    );
    for (final family in bundledFontFamilies) {
      expect(noticeFor(family), contains(_oflTitle), reason: family);
    }
  });

  test('every face a direction uses is bundled, with its notice', () {
    final pubspec = loadYaml(File('pubspec.yaml').readAsStringSync()) as Map;
    final flutter = pubspec['flutter'] as Map;
    final registered = [
      for (final font in flutter['fonts'] as List) (font as Map)['family'],
    ];
    final assets = flutter['assets'] as List;
    final faces = {
      for (final direction in [confianzaSobria, cobalto])
        for (final tokens in [direction.light, direction.dark]) ...[
          tokens.typography.displayFamily,
          tokens.typography.bodyFamily,
        ],
    };

    expect(registered, containsAll(faces));
    expect(bundledFontFamilies, containsAll(faces));
    expect(
      assets,
      containsAll([
        'assets/fonts/BricolageGrotesque-OFL.txt',
        'assets/fonts/InstrumentSans-OFL.txt',
      ]),
    );
  });
}

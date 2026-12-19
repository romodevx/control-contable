import 'package:control_contable/core/theme/app_theme.dart';
import 'package:control_contable/core/theme/directions/cobalto.dart';
import 'package:control_contable/core/theme/directions/confianza_sobria.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const _tabular = FontFeature.tabularFigures();

void main() {
  final text = buildAppTheme(cobalto.light, Brightness.light).textTheme;

  test('headings and amounts are Bricolage Grotesque with tabular figures', () {
    for (final (name, style) in [
      ('displayLarge', text.displayLarge),
      ('headlineMedium', text.headlineMedium),
      ('titleLarge', text.titleLarge),
      ('titleMedium', text.titleMedium),
    ]) {
      expect(style?.fontFamily, 'BricolageGrotesque', reason: name);
      expect(style?.fontFeatures, contains(_tabular), reason: name);
    }
  });

  test('body text is Instrument Sans', () {
    for (final (name, style) in [
      ('bodyLarge', text.bodyLarge),
      ('bodyMedium', text.bodyMedium),
      ('bodySmall', text.bodySmall),
      ('labelLarge', text.labelLarge),
      ('labelSmall', text.labelSmall),
    ]) {
      expect(style?.fontFamily, 'InstrumentSans', reason: name);
    }
  });

  test('variable faces get their weight on the wght axis too', () {
    for (final (name, style) in [
      ('displayLarge', text.displayLarge),
      ('titleMedium', text.titleMedium),
      ('bodyMedium', text.bodyMedium),
      ('labelLarge', text.labelLarge),
    ]) {
      final weight = style!.fontWeight!.value.toDouble();
      expect(style.fontVariations, [
        FontVariation('wght', weight),
      ], reason: name);
    }
    expect(text.displayLarge?.fontWeight, FontWeight.w700);
    expect(text.bodyMedium?.fontWeight, FontWeight.w400);
  });

  test('button text follows the variable weight too', () {
    final theme = buildAppTheme(cobalto.light, Brightness.light);
    final style = theme.filledButtonTheme.style!.textStyle!.resolve({})!;

    expect(style.fontFamily, 'InstrumentSans');
    expect(style.fontVariations, [const FontVariation('wght', 600)]);
  });

  test('the static faces of the default direction stay untouched', () {
    final old = buildAppTheme(confianzaSobria.light, Brightness.light);

    expect(old.textTheme.displayLarge?.fontVariations, isNull);
    expect(old.textTheme.bodyMedium?.fontVariations, isNull);
    expect(
      old.filledButtonTheme.style!.textStyle!.resolve({})!.fontVariations,
      isNull,
    );
  });
}

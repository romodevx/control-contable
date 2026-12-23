import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kontla/core/widgets/kontla_mark.dart';

Widget _host(Widget child, {bool disableAnimations = false}) => MaterialApp(
  home: MediaQuery(
    data: MediaQueryData(disableAnimations: disableAnimations),
    child: Scaffold(body: Center(child: child)),
  ),
);

void main() {
  group('KontlaMark', () {
    test('draws the five facets of the logo in its colors', () {
      expect(kontlaMarkFacets, hasLength(5));
      expect(kontlaMarkFacets.map((f) => f.color).toSet(), {
        KontlaMarkColors.cobalt,
        KontlaMarkColors.indigoShade,
        KontlaMarkColors.cobaltShade,
        KontlaMarkColors.vermillion,
      });
    });

    testWidgets('is one image read out as its label, at the given size', (
      tester,
    ) async {
      await tester.pumpWidget(
        _host(const KontlaMark(size: 48, semanticLabel: 'Kontla')),
      );

      expect(find.bySemanticsLabel('Kontla'), findsOneWidget);
      expect(tester.getSize(find.byType(KontlaMark)), const Size(48, 48));
    });
  });

  group('KontlaMarkLoader', () {
    testWidgets('unfolds and refolds in a loop', (tester) async {
      await tester.pumpWidget(_host(const KontlaMarkLoader(size: 96)));

      expect(tester.hasRunningAnimations, isTrue);
      await tester.pump(KontlaMarkLoader.cycle ~/ 2);
      await tester.pump(KontlaMarkLoader.cycle);
      expect(tester.hasRunningAnimations, isTrue);
      expect(tester.takeException(), isNull);
    });

    testWidgets('stands still, fully drawn, under reduced motion', (
      tester,
    ) async {
      await tester.pumpWidget(
        _host(const KontlaMarkLoader(size: 96), disableAnimations: true),
      );

      expect(tester.hasRunningAnimations, isFalse);
      expect(find.byType(KontlaMark), findsOneWidget);
    });

    test('the fold-away moves the K as one piece, after the hold', () {
      expect(KontlaMarkLoader.isRefolding(0.6), isFalse);
      expect(KontlaMarkLoader.isRefolding(0.85), isTrue);
      final shares = {
        for (var i = 0; i < kontlaMarkFacets.length; i++)
          KontlaMarkLoader.facetProgress(i, 0.85),
      };
      expect(shares, hasLength(1));
    });

    test('every facet is fully unfolded mid-cycle and hidden at the start', () {
      expect(KontlaMarkLoader.facetProgress(0, 0), 0);
      for (var i = 0; i < kontlaMarkFacets.length; i++) {
        expect(KontlaMarkLoader.facetProgress(i, 0.6), closeTo(1, 0.001));
      }
    });
  });
}

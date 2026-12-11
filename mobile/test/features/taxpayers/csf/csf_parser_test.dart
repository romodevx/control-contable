import 'package:control_contable/api/generated/models/person_type.dart';
import 'package:control_contable/features/taxpayers/domain/csf/csf_parser.dart';
import 'package:control_contable/features/taxpayers/domain/csf/sat_regime_names.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('parseCsfText', () {
    test('parses a persona física and both active regimes', () {
      final result = parseCsfText(_pfText);

      expect(result, isA<CsfParsed>());
      final parsed = result as CsfParsed;
      expect(parsed.data.rfc, 'GOMA800101AB6');
      expect(parsed.data.personType, PersonType.fisica);
      expect(parsed.data.displayName, 'ANA GOMEZ RUIZ');
      expect(parsed.data.idCif, '12345678901');
      expect(parsed.data.regimes.map((regime) => regime.code), ['605', '626']);
      expect(parsed.unknownRegimeNames, isEmpty);
    });

    test('parses persona moral razón social and regime 601', () {
      final result = parseCsfText('''
CONSTANCIA DE SITUACIÓN FISCAL
RFC: ABC010101AB1
Denominación/Razón Social: EMPRESA EJEMPLO SA DE CV
Regímenes:
General de Ley Personas Morales     01/01/2020
Obligaciones:
''');

      expect(result, isA<CsfParsed>());
      final data = (result as CsfParsed).data;
      expect(data.personType, PersonType.moral);
      expect(data.displayName, 'EMPRESA EJEMPLO SA DE CV');
      expect(data.regimes.single.code, '601');
    });

    test('excludes regimes with a Fecha Fin', () {
      final result = parseCsfText('''
CONSTANCIA DE SITUACIÓN FISCAL
RFC: GOMA800101AB6
Nombre (s): ANA
Regímenes:
Régimen de Arrendamiento     01/01/2010     31/12/2019
Obligaciones:
''');

      expect((result as CsfParsed).data.regimes, isEmpty);
    });

    test('joins a wrapped regime name before reading its start date', () {
      final result = parseCsfText('''
CONSTANCIA DE SITUACIÓN FISCAL
RFC: GOMA800101AB6
Nombre (s): ANA
Regímenes:
Régimen de las Personas Físicas con Actividades Empresariales
 y Profesionales     01/01/2020
Obligaciones:
''');

      expect((result as CsfParsed).data.regimes.single.code, '612');
    });

    test('reports unsupported regime names', () {
      final result = parseCsfText('''
CONSTANCIA DE SITUACIÓN FISCAL
RFC: GOMA800101AB6
Regímenes:
Régimen Extraterrestre     01/01/2020
Obligaciones:
''');

      expect((result as CsfParsed).unknownRegimeNames, [
        'Régimen Extraterrestre',
      ]);
    });

    test('reads the unlaid-out text PDFium returns (values on next line)', () {
      final result = parseCsfText(_pfRawText);

      final data = (result as CsfParsed).data;
      expect(data.displayName, 'ANA GOMEZ RUIZ');
      expect(data.regimes.map((regime) => regime.code), ['605', '626']);
      expect(data.regimes.first.startDate, DateTime.utc(2015));
      expect(result.unknownRegimeNames, isEmpty);
    });

    test('drops a regime whose Fecha Fin comes on its own line', () {
      final result = parseCsfText('''
CONSTANCIA DE SITUACIÓN FISCAL
RFC:
GOMA800101AB6
Regímenes:
Régimen
Fecha Inicio
Régimen de Arrendamiento
01/01/2010
31/12/2019
Régimen Simplificado de Confianza
30/03/2026
Fecha Fin
Obligaciones:
''');

      expect((result as CsfParsed).data.regimes.map((regime) => regime.code), [
        '626',
      ]);
    });

    test('leaves a missing second surname out of the name', () {
      final result = parseCsfText('''
CONSTANCIA DE SITUACIÓN FISCAL
RFC:
GOMA800101AB6
Nombre (s):
ANA
Primer Apellido:
GOMEZ
Segundo Apellido:
Fecha inicio de operaciones:
01 DE ENERO DE 2015
''');

      expect((result as CsfParsed).data.displayName, 'ANA GOMEZ');
    });

    test('reports blank text', () {
      expect(parseCsfText(' \n\t '), isA<CsfNotRecognized>());
      expect(
        (parseCsfText('  ') as CsfNotRecognized).reason,
        CsfParseFailure.noText,
      );
    });

    test('reports random text as not a CSF', () {
      expect(
        (parseCsfText('random document') as CsfNotRecognized).reason,
        CsfParseFailure.notACsf,
      );
    });

    test('reports malformed RFC', () {
      final result = parseCsfText('CONSTANCIA DE SITUACIÓN FISCAL\nRFC: BAD\n');
      expect((result as CsfNotRecognized).reason, CsfParseFailure.invalidRfc);
    });

    test('truncates display name to 80 characters', () {
      final name = 'A' * 85;
      final result = parseCsfText('''
CONSTANCIA DE SITUACIÓN FISCAL
RFC: ABC010101AB1
Denominación/Razón Social: $name
''');
      expect((result as CsfParsed).data.displayName, hasLength(80));
    });
  });

  group('SAT regime catalog', () {
    test('normalizes accents, whitespace and prefix variations', () {
      expect(
        satRegimeCodeFor(
          '  RÉGIMEN   DE Sueldos y Salarios e Ingresos Asimilados a Salarios ',
        ),
        '605',
      );
      expect(satRegimeCodeFor('Arrendamiento'), '606');
      expect(satRegimeCodeFor('Régimen de Arrendamiento'), '606');
      expect(satRegimeCodeFor('Régimen Simplificado de Confianza'), '626');
      expect(
        satRegimeCodeFor(
          'Régimen de las Actividades Empresariales con ingresos a través de '
          'Plataformas Tecnológicas',
        ),
        '625',
      );
      expect(satRegimeCodeFor('Régimen de Incorporación Fiscal'), '621');
      expect(satRegimeCodeFor('General de Ley Personas Morales'), '601');
      expect(
        satRegimeCodeFor(
          'Régimen de las Personas Físicas con Actividades Empresariales y '
          'Profesionales',
        ),
        '612',
      );
      expect(satRegimeCodeFor('Régimen inventado'), isNull);
    });
  });
}

const _pfText = '''
CÉDULA DE IDENTIFICACIÓN FISCAL
GOMA800101AB6 CONSTANCIA DE SITUACIÓN FISCAL
Registro Federal de Contribuyentes
ANA
GOMEZ RUIZ
idCIF: 12345678901
Datos de Identificación del Contribuyente:
RFC:                     GOMA800101AB6
CURP:                    GOMA800101MJCMRN09
Nombre (s):              ANA
Primer Apellido:         GOMEZ
Segundo Apellido:        RUIZ
Regímenes:
Régimen de Sueldos y Salarios e Ingresos Asimilados a Salarios     01/01/2015

Régimen Simplificado de Confianza                                  30/03/2026
Obligaciones:
''';

const _pfRawText = '''
CÉDULA DE IDENTIFICACIÓN FISCAL
GOMA800101AB6
CONSTANCIA DE SITUACIÓN FISCAL
idCIF: 12345678901
RFC:

GOMA800101AB6

Nombre (s):

ANA

Primer Apellido:

GOMEZ

Segundo Apellido:

RUIZ

Regímenes:
Régimen

Fecha Inicio

Régimen de Sueldos y Salarios e Ingresos Asimilados a Salarios

01/01/2015

Régimen Simplificado de Confianza

30/03/2026

Fecha Fin

Obligaciones:
''';

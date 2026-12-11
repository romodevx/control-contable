/// SAT `c_RegimenFiscal` descriptions, as the CSF and the SAT validation page
/// print them, mapped to their keys. Keys are normalized with
/// [normalizeSatText] and without the leading "REGIMEN DE " words.
const Map<String, String> _codesByName = {
  'GENERAL DE LEY PERSONAS MORALES': '601',
  'PERSONAS MORALES CON FINES NO LUCRATIVOS': '603',
  'SUELDOS Y SALARIOS E INGRESOS ASIMILADOS A SALARIOS': '605',
  'ARRENDAMIENTO': '606',
  'ENAJENACION O ADQUISICION DE BIENES': '607',
  'DEMAS INGRESOS': '608',
  'RESIDENTES EN EL EXTRANJERO SIN ESTABLECIMIENTO PERMANENTE EN MEXICO': '610',
  'INGRESOS POR DIVIDENDOS (SOCIOS Y ACCIONISTAS)': '611',
  'INGRESOS POR DIVIDENDOS': '611',
  'LAS PERSONAS FISICAS CON ACTIVIDADES EMPRESARIALES Y PROFESIONALES': '612',
  'PERSONAS FISICAS CON ACTIVIDADES EMPRESARIALES Y PROFESIONALES': '612',
  'INGRESOS POR INTERESES': '614',
  'LOS INGRESOS POR OBTENCION DE PREMIOS': '615',
  'INGRESOS POR OBTENCION DE PREMIOS': '615',
  'SIN OBLIGACIONES FISCALES': '616',
  'SOCIEDADES COOPERATIVAS DE PRODUCCION QUE OPTAN POR DIFERIR SUS INGRESOS':
      '620',
  'INCORPORACION FISCAL': '621',
  'ACTIVIDADES AGRICOLAS, GANADERAS, SILVICOLAS Y PESQUERAS': '622',
  'OPCIONAL PARA GRUPOS DE SOCIEDADES': '623',
  'LOS COORDINADOS': '624',
  'COORDINADOS': '624',
  'LAS ACTIVIDADES EMPRESARIALES CON INGRESOS A TRAVES DE PLATAFORMAS '
          'TECNOLOGICAS':
      '625',
  'ACTIVIDADES EMPRESARIALES CON INGRESOS A TRAVES DE PLATAFORMAS '
          'TECNOLOGICAS':
      '625',
  'SIMPLIFICADO DE CONFIANZA': '626',
};

const Map<String, String> _plainLetters = {
  'Á': 'A',
  'É': 'E',
  'Í': 'I',
  'Ó': 'O',
  'Ú': 'U',
  'Ü': 'U',
  'Ñ': 'N',
};

final RegExp _accented = RegExp('[ÁÉÍÓÚÜÑ]');
final RegExp _whitespace = RegExp(r'\s+');
final RegExp _regimePrefix = RegExp('^REGIMEN( DE)? ');

/// [text] upper-cased, without accents and with single spaces, so CSF and
/// SAT page wording compare equal.
String normalizeSatText(String text) => text
    .toUpperCase()
    .replaceAllMapped(_accented, (m) => _plainLetters[m[0]]!)
    .replaceAll(_whitespace, ' ')
    .trim();

/// The `c_RegimenFiscal` key for a regime description, or `null` when the
/// description is not a known SAT regime. O(n) in the description length.
String? satRegimeCodeFor(String description) {
  final name = normalizeSatText(description).replaceFirst(_regimePrefix, '');
  return _codesByName[name];
}

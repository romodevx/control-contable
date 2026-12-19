// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Spanish Castilian (`es`).
class AppLocalizationsEs extends AppLocalizations {
  AppLocalizationsEs([String locale = 'es']) : super(locale);

  @override
  String get appTitle => 'Control Contable';

  @override
  String get navHome => 'Inicio';

  @override
  String get navIncome => 'Ingresos';

  @override
  String get navExpenses => 'Gastos';

  @override
  String get navHistory => 'Historial';

  @override
  String get navSettings => 'Ajustes';

  @override
  String get homePlaceholder => 'Aquí aparecerá el estimado del mes.';

  @override
  String get estimateLegend =>
      'Esto es un aproximado. No todos los gastos aplican para tu giro comercial.';

  @override
  String get estimateLegendCpaNote =>
      'Valídalo con tu contador antes de pagar.';

  @override
  String get cobaltoHeroDetail => 'Detalle';

  @override
  String get notFoundTitle => 'Página no encontrada';

  @override
  String get notFoundAction => 'Ir al inicio';

  @override
  String get bootLoading => 'Cargando…';

  @override
  String get loadRetry => 'Reintentar';

  @override
  String get formMarkOptional => '(opcional)';

  @override
  String get formMarkRequired => '(obligatorio)';

  @override
  String get formErrorRequired => 'Escribe este dato.';

  @override
  String get formErrorMoney => 'Escribe un monto, por ejemplo 1,234.50.';

  @override
  String get formErrorDate => 'Escribe una fecha como 31/01/2026.';

  @override
  String formErrorSummaryTitle(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Revisa $count datos antes de guardar',
      one: 'Revisa 1 dato antes de guardar',
    );
    return '$_temp0';
  }

  @override
  String formErrorSummaryItem(String label, String error) {
    return '$label: $error';
  }

  @override
  String get formSave => 'Guardar';

  @override
  String get formSaving => 'Guardando…';

  @override
  String get formSaveAndCreateAnother => 'Guardar y crear otro';

  @override
  String get formCancel => 'Cancelar';

  @override
  String get formDateHint => 'dd/mm/aaaa';

  @override
  String get formErrorNotAccepted => 'Marca esta casilla para continuar.';

  @override
  String get formShowPassword => 'Mostrar contraseña';

  @override
  String get formHidePassword => 'Ocultar contraseña';

  @override
  String get authSignOut => 'Cerrar sesión';

  @override
  String get authLoginTitle => 'Iniciar sesión';

  @override
  String get authLoginSubmit => 'Entrar';

  @override
  String get authLoginRejected => 'Correo o contraseña incorrectos.';

  @override
  String get authLoginNoAccount => '¿Aún no tienes cuenta?';

  @override
  String get authRegisterTitle => 'Crear cuenta';

  @override
  String get authRegisterIntro =>
      'Con una cuenta, los ingresos, gastos y estimados quedan guardados de forma segura.';

  @override
  String get authRegisterSubmit => 'Crear cuenta';

  @override
  String get authNameLabel => 'Nombre';

  @override
  String get authEmailLabel => 'Correo electrónico';

  @override
  String get authPasswordLabel => 'Contraseña';

  @override
  String get authPasswordHelp =>
      'Al menos 12 caracteres. Una frase fácil de recordar funciona bien.';

  @override
  String get authEmailInvalid => 'Escribe un correo como nombre@ejemplo.mx.';

  @override
  String get fieldInvisibleCharacters =>
      'Quita los caracteres invisibles o de formato; suelen llegar al copiar y pegar texto.';

  @override
  String get authNameTooLong => 'Escribe un nombre de hasta 120 caracteres.';

  @override
  String get authPasswordTooShort => 'Usa al menos 12 caracteres.';

  @override
  String get authPasswordTooLong => 'Usa como máximo 128 caracteres.';

  @override
  String get authPasswordPolicy =>
      'Esta contraseña es muy común o apareció en una filtración. Elige otra.';

  @override
  String get authFieldRejected => 'Revisa este dato.';

  @override
  String get authFormRejected => 'Revisa los datos e intenta de nuevo.';

  @override
  String get authConsentsHeading => 'Documentos legales';

  @override
  String get authConsentPrivacy => 'Acepto el aviso de privacidad';

  @override
  String get authConsentTerms => 'Acepto los términos y condiciones';

  @override
  String get authReadPrivacy => 'Leer el aviso de privacidad';

  @override
  String get authReadTerms => 'Leer los términos y condiciones';

  @override
  String get authDocumentsLoading => 'Cargando documentos legales…';

  @override
  String get authDocumentsFailed =>
      'No se pudieron cargar los documentos legales.';

  @override
  String get authDocumentsNotLoaded =>
      'Los documentos legales no se han cargado. Reintenta para continuar.';

  @override
  String get authDocumentsStale =>
      'Los documentos se actualizaron. Revísalos y acéptalos de nuevo.';

  @override
  String get authDocumentOpenFailed =>
      'No se pudo abrir el documento. Intenta de nuevo.';

  @override
  String authErrorRateLimited(int minutes) {
    String _temp0 = intl.Intl.pluralLogic(
      minutes,
      locale: localeName,
      other: 'Demasiados intentos. Espera $minutes min y vuelve a intentarlo.',
      one: 'Demasiados intentos. Espera 1 min y vuelve a intentarlo.',
    );
    return '$_temp0';
  }

  @override
  String get authErrorRateLimitedNoWait =>
      'Demasiados intentos. Espera unos minutos y vuelve a intentarlo.';

  @override
  String get authErrorUnreachable =>
      'No hay conexión con el servidor. Revisa la conexión a internet e intenta de nuevo.';

  @override
  String get authErrorUnavailable =>
      'Este servicio no está disponible por ahora.';

  @override
  String get authErrorUnexpected =>
      'Algo salió mal. Intenta de nuevo en unos minutos.';

  @override
  String get authVerifyTitle => 'Confirmar correo';

  @override
  String authVerifyIntro(String email) {
    return 'Enviamos un código de 6 dígitos a $email. Vence en 15 minutos.';
  }

  @override
  String get authVerifySpamHint =>
      'Si no aparece, conviene revisar la carpeta de correo no deseado.';

  @override
  String get authCodeLabel => 'Código de verificación';

  @override
  String get authCodeFormat => 'Escribe los 6 dígitos del código.';

  @override
  String get authCodeRejected =>
      'El código no es válido o ya venció. Revisa el correo o pide uno nuevo.';

  @override
  String get authVerifySubmit => 'Confirmar';

  @override
  String get authResend => 'Enviar otro código';

  @override
  String authResendWait(String time) {
    return 'Otro código disponible en $time.';
  }

  @override
  String get authResendSent =>
      'Si hay un registro pendiente con ese correo, enviamos un código nuevo.';

  @override
  String get authChangeEmail => 'Cambiar correo';

  @override
  String get authVerifyNoPending => 'No hay un registro en curso.';

  @override
  String get accountTitle => 'Mi cuenta';

  @override
  String get accountLoading => 'Cargando tu cuenta…';

  @override
  String get accountLoadFailed => 'No se pudo cargar tu cuenta.';

  @override
  String get accountEmailReadOnly => 'El correo no se puede cambiar.';

  @override
  String get accountSave => 'Guardar cambios';

  @override
  String get accountSaved => 'Guardamos tu nombre.';

  @override
  String get accountDeleteHeading => 'Eliminar cuenta';

  @override
  String get accountDeleteIntro =>
      'Borra tu cuenta y todos sus datos de forma permanente.';

  @override
  String get accountDeleteOpen => 'Eliminar mi cuenta';

  @override
  String get accountDeleteTitle => '¿Eliminar tu cuenta?';

  @override
  String get accountDeleteWhat =>
      'Se borrarán para siempre tu cuenta y todo lo que guardaste: contribuyentes, ingresos, gastos, estimados y recordatorios. No se puede deshacer.';

  @override
  String get accountDeleteTrial =>
      'La prueba gratuita no se reinicia: si vuelves a registrarte con este correo, no tendrás otra.';

  @override
  String get accountDeleteSubscription =>
      'Si pagas una suscripción, cancélala en la tienda de tu teléfono (App Store o Google Play): eliminar la cuenta no la cancela.';

  @override
  String get accountDeletePasswordLabel => 'Contraseña actual';

  @override
  String get accountDeleteConfirm => 'Eliminar cuenta';

  @override
  String get accountDeleting => 'Eliminando cuenta…';

  @override
  String get accountDeleteWrongPassword => 'La contraseña no es correcta.';

  @override
  String authRetryIn(String time) {
    return 'Podrás intentar de nuevo en $time.';
  }

  @override
  String get goodbyeTitle => 'Cuenta eliminada';

  @override
  String get goodbyeBody =>
      'Eliminamos tu cuenta y todos sus datos. Gracias por usar Control Contable.';

  @override
  String get goodbyeToLogin => 'Ir a iniciar sesión';

  @override
  String get sessionTokenLeftOnDevice =>
      'No pudimos borrar la sesión guardada en este teléfono. Cierra la app y vuelve a abrirla; si el aviso sigue, borra los datos de la app desde los ajustes del teléfono.';

  @override
  String get formErrorChoose => 'Elige una opción.';

  @override
  String get homeNoRegime => 'Agrega un régimen para ver tu estimado.';

  @override
  String get homeAddTaxpayer => 'Registrar contribuyente';

  @override
  String get onboardingTitle => 'Nuevo contribuyente';

  @override
  String onboardingProgress(int step, int total) {
    return 'Paso $step de $total';
  }

  @override
  String get onboardingNext => 'Siguiente';

  @override
  String get onboardingCreate => 'Crear contribuyente';

  @override
  String get onboardingContinue => 'Continuar';

  @override
  String get onboardingPersonTypeTitle => '¿Persona física o persona moral?';

  @override
  String get onboardingPersonTypeIntro =>
      'Elige cómo está dado de alta el contribuyente ante el SAT. No se puede cambiar después.';

  @override
  String get onboardingFisicaTitle => 'Persona física';

  @override
  String get onboardingFisicaBody =>
      'Una persona que trabaja por su cuenta: honorarios, rentas, ventas por plataformas digitales o un negocio propio. Su RFC tiene 13 caracteres.';

  @override
  String get onboardingMoralTitle => 'Persona moral';

  @override
  String get onboardingMoralBody =>
      'Una empresa o sociedad (S.A., S. de R.L., A.C. y otras). Su RFC tiene 12 caracteres.';

  @override
  String get onboardingIdentityTitle => 'RFC y nombre';

  @override
  String get onboardingDisplayNameLabel => 'Nombre para identificarlo';

  @override
  String get onboardingDisplayNameHelp =>
      'Así aparecerá en la app; por ejemplo, tu nombre o «Mi negocio».';

  @override
  String get onboardingDisplayNameTooLong =>
      'Escribe un nombre de hasta 80 caracteres.';

  @override
  String get onboardingRfcLabel => 'RFC';

  @override
  String get onboardingRfcHelpFisica =>
      '13 caracteres, como en la constancia de situación fiscal. Puede llevar espacios o guiones.';

  @override
  String get onboardingRfcHelpMoral =>
      '12 caracteres, como en la constancia de situación fiscal. Puede llevar espacios o guiones.';

  @override
  String get onboardingRfcLengthFisica =>
      'El RFC de una persona física tiene 13 caracteres.';

  @override
  String get onboardingRfcLengthMoral =>
      'El RFC de una persona moral tiene 12 caracteres.';

  @override
  String get onboardingRfcFormat =>
      'Revisa el RFC: primero las letras, luego los 6 números de la fecha y al final la homoclave.';

  @override
  String get onboardingRfcDate =>
      'Los 6 números del RFC no forman una fecha válida (año, mes y día).';

  @override
  String get onboardingRfcGeneric =>
      'Ese es un RFC genérico del SAT. Escribe el RFC propio del contribuyente.';

  @override
  String get onboardingRfcDuplicate =>
      'Ya registraste un contribuyente con este RFC. Si lo archivaste, puedes reactivarlo en Ajustes.';

  @override
  String get onboardingRfcCheckWarning => 'Revisa que tu RFC esté bien escrito';

  @override
  String get onboardingRfcCheckBody =>
      'El último carácter no coincide con el que calcula el SAT. Algunos RFC reales no coinciden: si el tuyo es igual al de tu constancia, continúa. Si no, corrígelo aquí.';

  @override
  String get onboardingRegimesTitle => 'Regímenes fiscales';

  @override
  String get onboardingRegimesIntroFisica =>
      'Elige todos los regímenes en los que está dado de alta. Aparecen en la constancia de situación fiscal.';

  @override
  String get onboardingRegimesIntroMoral =>
      'Elige el régimen de la empresa. Una persona moral tiene un solo régimen a la vez.';

  @override
  String get onboardingStartPeriodLabelSingle =>
      '¿Desde qué mes tributas en este régimen?';

  @override
  String get onboardingStartPeriodLabelMany =>
      '¿Desde qué mes tributas en estos regímenes?';

  @override
  String get onboardingStartPeriodHint =>
      'Solo podrás registrar ingresos y gastos desde el mes que elijas. Si ya tributabas antes de este mes, elige el mes en que empezaste, o enero de 2026 si empezaste antes de 2026.';

  @override
  String get onboardingStartPeriodRejected =>
      'Ese mes no se puede elegir. Elige un mes entre enero de 2026 y el mes actual.';

  @override
  String get onboardingRegimesLabel => 'Regímenes';

  @override
  String get onboardingRegimesRequired => 'Elige al menos un régimen.';

  @override
  String get onboardingRegimesConflict =>
      'Hay regímenes que no se pueden combinar.';

  @override
  String onboardingRegimeConflict(String code, String reason) {
    return 'No se puede combinar con el $code: $reason';
  }

  @override
  String get onboardingRegimesLoading => 'Cargando regímenes…';

  @override
  String get onboardingRegimesLoadFailed =>
      'No se pudieron cargar los regímenes.';

  @override
  String get onboardingRegimesEmpty =>
      'No hay regímenes disponibles para este tipo de persona.';

  @override
  String get onboardingRegimeCombinationRejected =>
      'Esta combinación de regímenes no se puede registrar. Revisa tu selección.';

  @override
  String get onboardingRegimeRejected =>
      'Uno de los regímenes elegidos no se aceptó. Revisa tu selección.';

  @override
  String get onboardingSupportFullTitle => 'Cálculo completo';

  @override
  String get onboardingSupportFullBody =>
      'La app estima cada mes el ISR y el IVA a pagar con los ingresos y gastos que registres.';

  @override
  String get onboardingSupportPartialTitle => 'Cálculo parcial';

  @override
  String get onboardingSupportPartialBody =>
      'La app estima solo una parte de los impuestos (por ejemplo, solo el IVA). Lo demás conviene revisarlo con un contador.';

  @override
  String get onboardingSupportInfoTitle => 'Solo explicación';

  @override
  String get onboardingSupportInfoBody =>
      'La app no calcula impuestos para estos regímenes: explica en palabras sencillas qué obligaciones tienen.';

  @override
  String get onboardingOptionsTitle => 'Opciones del régimen';

  @override
  String onboardingOptionsRegime(
    int current,
    int total,
    String code,
    String name,
  ) {
    return 'Régimen $current de $total: $code · $name';
  }

  @override
  String get onboardingOptionRejected => 'Revisa esta opción.';

  @override
  String onboardingRateHelp(String min, String max) {
    return 'Un número entre $min y $max, con punto decimal.';
  }

  @override
  String get onboardingRateInvalid =>
      'Escribe un número con punto decimal, por ejemplo 0.25.';

  @override
  String onboardingRateOutOfRange(String min, String max) {
    return 'Escribe un número entre $min y $max.';
  }

  @override
  String get optionValueBlind35 => 'Deducción ciega: 35 % de los ingresos';

  @override
  String get optionValueActual => 'Gastos reales con factura';

  @override
  String get optionValueTransportDelivery =>
      'Transporte de pasajeros o entrega de bienes';

  @override
  String get optionValueLodging => 'Hospedaje';

  @override
  String get optionValueGoodsServices =>
      'Venta de bienes y prestación de servicios';

  @override
  String optionValueRifYear(String year) {
    return 'Año $year';
  }

  @override
  String get onboardingErrorUnreachable =>
      'No hay conexión. Revisa tu internet e inténtalo de nuevo.';

  @override
  String get onboardingErrorRateLimited =>
      'Hubo demasiados cambios seguidos. Espera unos minutos e inténtalo de nuevo.';

  @override
  String get onboardingErrorLimit =>
      'Ya tienes 10 contribuyentes, el máximo por cuenta. Elimina uno que ya no uses para registrar otro.';

  @override
  String get onboardingErrorUnexpected => 'Algo salió mal. Inténtalo de nuevo.';

  @override
  String get onboardingPaywallTitle => 'Tu cuenta es de solo consulta';

  @override
  String get onboardingPaywallBody =>
      'Tu periodo de prueba terminó y no hay un plan activo. Puedes consultar, archivar y eliminar tu información, pero registrar un contribuyente requiere un plan.';

  @override
  String get onboardingLimitTitle => 'Llegaste al máximo de contribuyentes';

  @override
  String onboardingLimitBody(int cap) {
    return 'Ya tienes $cap contribuyentes, el máximo por cuenta; los archivados también cuentan. Para registrar otro, elimina uno que ya no uses.';
  }

  @override
  String listAnd(String head, String last) {
    return '$head y $last';
  }

  @override
  String get onboardingPaywallAction => 'Volver al inicio';

  @override
  String get onboardingReviewTitle => 'Revisa antes de continuar';

  @override
  String onboardingReviewCreated(String name, String rfc) {
    return 'Registramos a «$name», RFC $rfc.';
  }

  @override
  String onboardingCpaWarningBody(String regimes, String reason) {
    return 'Registraste juntos $regimes. $reason';
  }

  @override
  String get onboardingCpaWarningTitle =>
      'Combinación pendiente de revisión por un contador';

  @override
  String get onboardingInputsTitle => 'Datos para el cálculo';

  @override
  String onboardingInputsIntro(String year) {
    return 'Opcional. Con estos datos de $year el estimado es más preciso; puedes agregarlos después.';
  }

  @override
  String get onboardingInputsSkip => 'Omitir';

  @override
  String switcherLabel(String name) {
    return 'Contribuyente activo: $name. Cambiar';
  }

  @override
  String get switcherTitle => 'Contribuyentes';

  @override
  String get switcherShowArchived => 'Mostrar archivados';

  @override
  String get taxpayerArchivedBadge => 'Archivado';

  @override
  String taxpayerRfcSemantics(String start, String end) {
    return 'RFC $start, oculto, $end';
  }

  @override
  String taxpayerSettingsTooltip(String name) {
    return 'Ajustes de $name';
  }

  @override
  String get settingsTitle => 'Ajustes del contribuyente';

  @override
  String get settingsLoading => 'Cargando contribuyentes…';

  @override
  String get settingsLoadFailed => 'No se pudieron cargar tus contribuyentes.';

  @override
  String get settingsNotFound => 'Este contribuyente ya no existe.';

  @override
  String get settingsDataTitle => 'Datos';

  @override
  String get settingsEditName => 'Editar nombre';

  @override
  String get settingsCorrectRfc => 'Corregir RFC';

  @override
  String get settingsRfcHelp =>
      'Escribe el RFC completo, como en la constancia. Nunca lo mostramos completo.';

  @override
  String get settingsNameSaved => 'Guardamos el nombre.';

  @override
  String get settingsRfcCorrected => 'Corregimos el RFC.';

  @override
  String get settingsArchivedWrite =>
      'Este contribuyente está archivado. Desarchívalo para hacer cambios.';

  @override
  String get settingsRegimesTitle => 'Regímenes';

  @override
  String settingsRegimeSince(String start) {
    return 'Desde $start';
  }

  @override
  String settingsRegimeRange(String start, String end) {
    return 'De $start a $end';
  }

  @override
  String get settingsRegimeEnded => 'Terminado';

  @override
  String get settingsAddRegime => 'Agregar régimen';

  @override
  String get settingsEditOptions => 'Editar opciones';

  @override
  String get settingsEndRegime => 'Terminar régimen';

  @override
  String get settingsEndRegimeLabel => 'Último mes en este régimen';

  @override
  String get settingsEndRegimeConfirm => 'Terminar';

  @override
  String get settingsEndRegimeHasRecords =>
      'Este régimen tiene ingresos o gastos registrados. Se conservan y siguen contando hasta el mes que elijas.';

  @override
  String get settingsEndRegimeKeep => 'Terminar y conservar registros';

  @override
  String get settingsEndRegimeRecordsAfter =>
      'Hay registros después de ese mes. Elige el mes del último registro o uno posterior.';

  @override
  String get settingsLastRegime =>
      'Es su único régimen activo. Para dejar de usarlo, archiva al contribuyente.';

  @override
  String settingsRegimeEndedDone(String code) {
    return 'Terminamos el régimen $code.';
  }

  @override
  String get settingsManageTitle => 'Archivar o eliminar';

  @override
  String get settingsArchive => 'Archivar';

  @override
  String get settingsArchiveHelp =>
      'Lo ocultas de tu lista. Conservas su información y puedes desarchivarlo.';

  @override
  String settingsArchiveOneWayTitle(String name) {
    return '¿Archivar a «$name»?';
  }

  @override
  String get settingsArchiveOneWayBody =>
      'Tu cuenta es de solo consulta. Podrás seguir consultándolo, pero no podrás desarchivarlo hasta tener un plan.';

  @override
  String get settingsArchiveOneWayConfirm => 'Archivar de todos modos';

  @override
  String settingsArchived(String name) {
    return 'Archivaste a «$name».';
  }

  @override
  String get settingsUndo => 'Deshacer';

  @override
  String get settingsUnarchive => 'Desarchivar';

  @override
  String settingsUnarchived(String name) {
    return '«$name» volvió a tu lista.';
  }

  @override
  String get settingsArchivedBanner =>
      'Este contribuyente está archivado. Puedes consultarlo; para hacer cambios, desarchívalo.';

  @override
  String get settingsDelete => 'Eliminar';

  @override
  String get settingsDeleteHelp =>
      'Borra al contribuyente y todos sus registros. No se puede deshacer.';

  @override
  String settingsDeleteTitle(String name) {
    return '¿Eliminar a «$name»?';
  }

  @override
  String get settingsDeleteBody =>
      'Se borrarán sus ingresos y gastos, sus datos para el cálculo y su historial. No se puede deshacer. Si solo quieres ocultarlo, archívalo.';

  @override
  String get settingsDeleteConfirm => 'Eliminar definitivamente';

  @override
  String settingsDeleted(String name) {
    return 'Eliminaste a «$name».';
  }

  @override
  String get paywallWriteBody =>
      'Tu periodo de prueba terminó y no hay un plan activo. Puedes consultar, archivar y eliminar tu información, pero hacer cambios requiere un plan.';

  @override
  String get paywallClose => 'Entendido';

  @override
  String get addRegimeIntro =>
      'Elige el régimen que vas a agregar y el mes desde el que tributas en él.';

  @override
  String get addRegimeNoneLeft =>
      'Ya tiene todos los regímenes disponibles para su tipo de persona.';

  @override
  String addRegimeReopensFrom(String month) {
    return 'Lo reactivamos desde $month, el mes en que empezó.';
  }

  @override
  String addRegimeAdded(String code) {
    return 'Agregamos el régimen $code.';
  }

  @override
  String addRegimeCpaReview(String code, String reason) {
    return 'Agregamos el régimen $code. Un contador debe confirmar la combinación: $reason';
  }

  @override
  String addRegimeCpaReviewWith(String code, String partners, String reason) {
    return 'Agregamos el régimen $code. Un contador debe confirmar su combinación con $partners: $reason';
  }

  @override
  String get optionsEditWarning =>
      'El cambio aplica a todos los meses de este régimen, también a los anteriores.';

  @override
  String get optionsSaved => 'Guardamos las opciones.';

  @override
  String get addRegimeTitle => 'Nuevo régimen';

  @override
  String get recordsPreviousMonth => 'Mes anterior';

  @override
  String get recordsNextMonth => 'Mes siguiente';

  @override
  String get recordsFilterAll => 'Todos';

  @override
  String get recordsFilterLabel => 'Régimen';

  @override
  String get recordsUndo => 'Deshacer';

  @override
  String get recordsDelete => 'Eliminar';

  @override
  String get incomesNoTaxpayer =>
      'Registra un contribuyente para llevar sus ingresos.';

  @override
  String incomesEmptyTitle(String month) {
    return 'Sin ingresos en $month';
  }

  @override
  String get incomesEmptyBody =>
      'Registra tu primer ingreso y te mostramos cuánto podrías pagar.';

  @override
  String get incomesRecord => 'Registrar ingreso';

  @override
  String get incomesLoadFailed => 'No se pudieron cargar los ingresos.';

  @override
  String get incomesLoading => 'Cargando ingresos…';

  @override
  String incomesCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count ingresos',
      one: '1 ingreso',
    );
    return '$_temp0';
  }

  @override
  String get incomesTotalTitle => 'Total del mes con IVA';

  @override
  String get incomesTotalSubtotal => 'Sin IVA';

  @override
  String get incomesTotalIva => 'IVA';

  @override
  String get incomesTotalWithheld => 'Retenciones';

  @override
  String get incomesPendingCollection => 'Por cobrar';

  @override
  String incomesDeleteTooltip(String title) {
    return 'Eliminar ingreso: $title';
  }

  @override
  String incomesEditLabel(String title) {
    return 'Editar ingreso: $title';
  }

  @override
  String incomesDeleted(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count ingresos eliminados',
      one: 'Ingreso eliminado',
    );
    return '$_temp0';
  }

  @override
  String incomesRestored(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count ingresos restaurados',
      one: 'Ingreso restaurado',
    );
    return '$_temp0';
  }

  @override
  String incomesRestoredSome(int restored, int total) {
    String _temp0 = intl.Intl.pluralLogic(
      restored,
      locale: localeName,
      other: 'Se restauraron $restored de $total ingresos.',
      one: 'Se restauró 1 de $total ingresos.',
      zero: 'No se restauró ninguno de los $total ingresos.',
    );
    return '$_temp0';
  }

  @override
  String get incomesDeleteFailed => 'No se pudo eliminar el ingreso.';

  @override
  String get incomesRestoreFailed => 'No se pudo restaurar el ingreso.';

  @override
  String get incomesRestoreRegimeEnded =>
      'No se pudo restaurar: el régimen ya no cubre la fecha del ingreso.';

  @override
  String get counterpartyPersonaFisica => 'Persona física';

  @override
  String get counterpartyPersonaMoral => 'Persona moral';

  @override
  String get counterpartyPublicoGeneral => 'Público en general';

  @override
  String get counterpartyPlataforma => 'Plataforma digital';

  @override
  String get ivaRate16 => '16 %';

  @override
  String get ivaRate8 => '8 % (región fronteriza)';

  @override
  String get ivaRate0 => '0 %';

  @override
  String get ivaRateExempt => 'Exento';

  @override
  String get activityTransportDelivery => 'Transporte o entrega';

  @override
  String get activityLodging => 'Hospedaje';

  @override
  String get activityGoodsServices => 'Venta de bienes o servicios';

  @override
  String get incomeFormTitle => 'Nuevo ingreso';

  @override
  String get incomeEditTitle => 'Editar ingreso';

  @override
  String get incomeUpdated => 'Ingreso actualizado';

  @override
  String incomeUpdatedWithWarnings(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Ingreso actualizado, con $count avisos:',
      one: 'Ingreso actualizado, con un aviso:',
    );
    return '$_temp0';
  }

  @override
  String get incomeFieldCollectedOn => 'Fecha de cobro';

  @override
  String get incomeCollectedOnAccrualHelp =>
      'Decide el mes del IVA. Si aún no te pagan, déjala vacía: queda «Por cobrar».';

  @override
  String get incomeFieldInvoicedOn => 'Fecha de factura';

  @override
  String get incomeFieldDescription => 'Descripción';

  @override
  String get incomeFieldAmount => 'Monto sin IVA';

  @override
  String get incomeFieldIvaRate => 'Tasa de IVA';

  @override
  String get incomeFieldRegime => 'Régimen';

  @override
  String get incomeFieldActivity => 'Actividad en la plataforma';

  @override
  String get incomeFieldIvaAmount => 'IVA cobrado';

  @override
  String get incomeFieldCfdiUuid => 'Folio fiscal (UUID)';

  @override
  String get incomeSectionMore => 'Más detalles';

  @override
  String incomeSummaryTotal(String total) {
    return 'Total con IVA $total';
  }

  @override
  String get incomeInformationalRegime =>
      'Este régimen es informativo: el ingreso no cambia tu estimación.';

  @override
  String get incomeCfdiInvalid =>
      'Escribe el folio como aparece en el CFDI: 32 letras y números en grupos de 8-4-4-4-12.';

  @override
  String get incomeDefaultsFailed =>
      'No se pudieron cargar las tasas sugeridas. Puedes capturar los montos directamente.';

  @override
  String get incomeErrorOutOfRange =>
      'La fecha debe estar entre el 1 de enero de 2022 y hoy.';

  @override
  String get incomeErrorIvaMismatch =>
      'El IVA no corresponde a la tasa elegida. Revísalo en el CFDI.';

  @override
  String get incomeErrorRateNotValid =>
      'Esta tasa no está vigente en la fecha del ingreso.';

  @override
  String get incomeErrorWithholdingNotApplicable =>
      'Con este tipo de cliente no hay esta retención.';

  @override
  String get incomeErrorWithholdingExceedsBase =>
      'La retención no puede ser mayor que su base.';

  @override
  String get incomeErrorRegimeNotActive =>
      'El contribuyente no tenía este régimen en esa fecha.';

  @override
  String get incomeErrorActivityNotHeld =>
      'Esta actividad no está registrada en el régimen.';

  @override
  String get incomeErrorInvalid => 'Revisa este dato.';

  @override
  String get incomeSaveUnreachable =>
      'No se pudo guardar por falta de conexión. Vuelve a tocar Guardar: no se duplicará.';

  @override
  String get incomeSaveIdReused =>
      'Este ingreso ya se había guardado con otros datos. Revisa la lista de ingresos.';

  @override
  String get incomeSaveGone =>
      'Este ingreso ya no existe: se eliminó en otro lugar.';

  @override
  String get incomeSaveFailed =>
      'No se pudo guardar el ingreso. Intenta de nuevo.';

  @override
  String get incomeSaved => 'Ingreso guardado';

  @override
  String incomeSavedWithWarnings(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Ingreso guardado, con $count avisos:',
      one: 'Ingreso guardado, con un aviso:',
    );
    return '$_temp0';
  }

  @override
  String get incomeWarningDuplicateCfdi =>
      'Ya hay otro ingreso con este folio fiscal. Si es un pago parcial del mismo CFDI, está bien.';

  @override
  String get incomeWarningWithholdingDiffers =>
      'La retención es distinta de la tasa sugerida. Se guardó lo que escribiste: el CFDI manda.';

  @override
  String get incomeTrialCapTitle => 'Llegaste al límite de ingresos de prueba';

  @override
  String get incomeTrialCapBody =>
      'La prueba incluye 5 ingresos y ya los registraste. Para registrar más ingresos se necesita un plan. Lo que capturaste sigue en el formulario.';

  @override
  String get incomeDiscardTitle => '¿Descartar este ingreso?';

  @override
  String get recordDiscardBody => 'Lo que escribiste se perderá.';

  @override
  String get recordDiscardKeep => 'Seguir editando';

  @override
  String get recordDiscardConfirm => 'Descartar';

  @override
  String get homeOpenEstimate => 'Ver estimado del mes';

  @override
  String get estimateTitle => 'Estimado del mes';

  @override
  String get estimatePeriodLabel => 'Mes';

  @override
  String get estimatePeriodHelp =>
      'Se puede estimar desde enero de 2026 hasta el mes en curso. Los meses futuros aún no se pueden estimar y antes de 2026 no hay tarifas cargadas.';

  @override
  String get estimateCurrentMonth =>
      'Mes en curso: se calcula con lo registrado hasta hoy.';

  @override
  String get estimateLoading => 'Cargando el estimado…';

  @override
  String get estimateLoadFailed => 'No se pudo cargar el estimado.';

  @override
  String get estimateUnreachable =>
      'No hay conexión. Revisa tu internet e inténtalo de nuevo.';

  @override
  String get estimateParametersUnavailable =>
      'No hay tarifas cargadas para ese mes. Elige un mes desde enero de 2026.';

  @override
  String get estimateFutureMonth =>
      'Ese mes todavía no llega. Elige el mes en curso o uno anterior.';

  @override
  String get estimateNotFound =>
      'No se encontró este contribuyente. Puede haberse eliminado en otro dispositivo.';

  @override
  String get estimateNoTaxpayer =>
      'Agrega un contribuyente para ver su estimado.';

  @override
  String estimateNoRegimes(String month) {
    return 'Este contribuyente no tiene regímenes en $month. No hay nada que estimar.';
  }

  @override
  String get estimateIncomplete => 'Incompleto';

  @override
  String get estimateComplete => 'Completo';

  @override
  String get estimatePartial => 'Parcial';

  @override
  String get estimateInformational => 'Informativo';

  @override
  String get estimateTotalsIncomplete =>
      'Faltan datos en algún régimen; las cifras usan ceros donde faltan.';

  @override
  String get estimateIsrPayable => 'ISR a pagar';

  @override
  String get estimateIsrInFavor => 'ISR: saldo a favor';

  @override
  String get estimateIvaPayable => 'IVA a pagar';

  @override
  String get estimateIvaInFavor => 'IVA: saldo a favor';

  @override
  String get estimateWithholdingsToRemit => 'Retenciones a enterar';

  @override
  String get estimateTotalPayable => 'Total a pagar';

  @override
  String estimateDueDate(DateTime date) {
    final intl.DateFormat dateDateFormat = intl.DateFormat.yMMMMd(localeName);
    final String dateString = dateDateFormat.format(date);

    return 'Vence el $dateString';
  }

  @override
  String get estimateDueDateNote => 'Fecha sujeta a confirmación.';

  @override
  String estimateIvaConsolidated(int count) {
    return 'IVA consolidado de $count regímenes: se declara uno solo por RFC.';
  }

  @override
  String get estimateCpaBannerTitle => 'Requiere validación de un contador';

  @override
  String estimateRegimeCode(String code) {
    return 'Régimen $code';
  }

  @override
  String estimateIncompleteAmount(String label) {
    return '$label (incompleto)';
  }

  @override
  String get estimateIncompleteFigures =>
      'Cifras con datos faltantes: se usaron ceros.';

  @override
  String get estimateMissingTitle => 'Falta:';

  @override
  String get estimateCompleteInputs => 'Completa tus datos';

  @override
  String get estimateViewBreakdown => 'Ver desglose';

  @override
  String estimateCpaTopics(String topics) {
    return 'Pendiente de validar por un contador: $topics.';
  }

  @override
  String get estimateIvaCharged => 'IVA trasladado cobrado';

  @override
  String get estimateIvaCreditable => 'IVA acreditable';

  @override
  String get estimateIvaWithheld => 'IVA retenido por clientes';

  @override
  String get estimateIvaExcluded => 'IVA excluido por pago definitivo';

  @override
  String get estimateIvaContributes =>
      'Se suma al IVA del mes; no se paga por separado.';

  @override
  String get cpaTopicRifReduction => 'la reducción del RIF por año';

  @override
  String get cpaTopicRifBimonthlyIva => 'el IVA bimestral del RIF';

  @override
  String get cpaTopicPlatformDefinitiveIva =>
      'el IVA definitivo de plataformas';

  @override
  String get cpaTopicCrossRegimeIvaNetting =>
      'la compensación del IVA entre regímenes';

  @override
  String get cpaTopicResicoPmInterestWithholding =>
      'la retención de intereses en RESICO de personas morales';

  @override
  String get cpaTopicOther => 'otras reglas';

  @override
  String get breakdownTitle => 'Desglose';

  @override
  String get taxInputsTitle => 'Datos fiscales';

  @override
  String get recordErrorInvalid => 'Revisa este dato.';

  @override
  String get expensesNoTaxpayer =>
      'Registra un contribuyente para llevar sus gastos.';

  @override
  String expensesEmptyTitle(String month) {
    return 'Sin gastos en $month';
  }

  @override
  String get expensesEmptyBody =>
      'Registra tus gastos y te mostramos cuáles podrían bajar tus impuestos.';

  @override
  String get expensesRecord => 'Registrar gasto';

  @override
  String get expensesLoadFailed => 'No se pudieron cargar los gastos.';

  @override
  String get expensesLoading => 'Cargando gastos…';

  @override
  String expensesCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count gastos',
      one: '1 gasto',
    );
    return '$_temp0';
  }

  @override
  String get expensesTotalTitle => 'Total del mes con IVA';

  @override
  String get expensesTotalSubtotal => 'Sin IVA';

  @override
  String get expensesTotalIva => 'IVA pagado';

  @override
  String get expensesTotalWithheld => 'Retenciones a enterar';

  @override
  String get expensesNotDeductible => 'No deducible';

  @override
  String expensesDeleteTooltip(String title) {
    return 'Eliminar gasto: $title';
  }

  @override
  String expensesEditLabel(String title) {
    return 'Editar gasto: $title';
  }

  @override
  String expensesDeleted(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count gastos eliminados',
      one: 'Gasto eliminado',
    );
    return '$_temp0';
  }

  @override
  String expensesRestored(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count gastos restaurados',
      one: 'Gasto restaurado',
    );
    return '$_temp0';
  }

  @override
  String expensesRestoredSome(int restored, int total) {
    String _temp0 = intl.Intl.pluralLogic(
      restored,
      locale: localeName,
      other: 'Se restauraron $restored de $total gastos.',
      one: 'Se restauró 1 de $total gastos.',
      zero: 'No se restauró ninguno de los $total gastos.',
    );
    return '$_temp0';
  }

  @override
  String get expensesDeleteFailed => 'No se pudo eliminar el gasto.';

  @override
  String get expensesRestoreFailed => 'No se pudo restaurar el gasto.';

  @override
  String get expensesRestoreRegimeEnded =>
      'No se pudo restaurar: el régimen ya no cubre la fecha del gasto.';

  @override
  String get expenseFormTitle => 'Nuevo gasto';

  @override
  String get expenseEditTitle => 'Editar gasto';

  @override
  String get expenseFieldCategory => 'Categoría';

  @override
  String get expenseCategoryNone => 'Elige una categoría';

  @override
  String get expenseCategoryPickerTitle => 'Elige la categoría del gasto';

  @override
  String get expenseCategorySearch => 'Buscar categoría';

  @override
  String get expenseCategoryNoMatch =>
      'Ninguna categoría coincide con la búsqueda.';

  @override
  String get expenseCategoriesLoading => 'Cargando categorías…';

  @override
  String get expenseCategoriesLoadFailed =>
      'No se pudieron cargar las categorías.';

  @override
  String get expenseFieldAmount => 'Monto sin IVA';

  @override
  String get expenseFieldIvaRate => 'Tasa de IVA';

  @override
  String get expenseFieldPaidOn => 'Fecha de pago';

  @override
  String get expenseFieldPaymentMethod => 'Forma de pago';

  @override
  String get expenseFieldHasCfdi => '¿Tienes factura?';

  @override
  String get expenseHasCfdiYes => 'Sí';

  @override
  String get expenseHasCfdiNo => 'No';

  @override
  String get expenseFieldRegime => 'Régimen';

  @override
  String get expenseFieldIvaAmount => 'IVA pagado';

  @override
  String get expenseFieldDeductible => '¿Es deducible?';

  @override
  String get expenseDeductibleSuggested =>
      'Valor sugerido para esta categoría y forma de pago';

  @override
  String get expenseDeductibleUser => 'Lo elegiste tú';

  @override
  String get expenseDeductibleReset => 'Usar el valor sugerido';

  @override
  String get expenseFieldCfdiUuid => 'Folio fiscal (UUID)';

  @override
  String get expenseFieldDescription => 'Descripción';

  @override
  String get expenseSectionMore => 'Más detalles';

  @override
  String expenseSummaryTotal(String total) {
    return 'Total con IVA $total';
  }

  @override
  String get expenseHintDeductible => 'Normalmente deducible para tu régimen.';

  @override
  String get expenseHintPartial => 'Deducible sólo en parte para tu régimen.';

  @override
  String get expenseHintNotDeductible =>
      'Normalmente no es deducible para tu régimen.';

  @override
  String get expenseHintNotIsr => 'No reduce tu ISR en este régimen.';

  @override
  String get expenseHintResico => 'No reduce tu ISR en RESICO.';

  @override
  String get expenseHintResicoIva =>
      'En RESICO tus gastos no reducen tu ISR, pero el IVA que pagaste sí puede acreditarse.';

  @override
  String get expenseHintBlind35 =>
      'Con la deducción ciega del 35 % este gasto no cuenta.';

  @override
  String expenseHintBasis(String basis) {
    return 'Fundamento: $basis';
  }

  @override
  String expenseCashOverLimit(String limit) {
    return 'Los pagos en efectivo de más de $limit no son deducibles.';
  }

  @override
  String get expenseCashFuel =>
      'El combustible pagado en efectivo no es deducible.';

  @override
  String get expenseCashIva =>
      'El IVA de este pago en efectivo no es acreditable.';

  @override
  String get expenseNoCfdi => 'Sin factura, el gasto no es deducible.';

  @override
  String get expenseWarningNotIsrInRegime =>
      'En tu régimen este gasto no reduce el ISR, aunque lo marcaste como deducible.';

  @override
  String get expenseWarningCategoryNotDeductible =>
      'Esta categoría normalmente no es deducible; se guardó como la marcaste.';

  @override
  String get expenseWarningDuplicateCfdi =>
      'Ya hay otro gasto con este folio fiscal.';

  @override
  String get expenseWarningProvisional =>
      'Se usaron los parámetros fiscales del año anterior: los de este año aún no se publican.';

  @override
  String get expenseSaved => 'Gasto guardado';

  @override
  String expenseSavedWithWarnings(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Gasto guardado, con $count avisos:',
      one: 'Gasto guardado, con un aviso:',
    );
    return '$_temp0';
  }

  @override
  String get expenseUpdated => 'Gasto actualizado';

  @override
  String expenseUpdatedWithWarnings(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Gasto actualizado, con $count avisos:',
      one: 'Gasto actualizado, con un aviso:',
    );
    return '$_temp0';
  }

  @override
  String get expenseSaveUnreachable =>
      'No se pudo guardar por falta de conexión. Vuelve a tocar Guardar: no se duplicará.';

  @override
  String get expenseSaveIdReused =>
      'Este gasto ya se había guardado con otros datos. Revisa la lista de gastos.';

  @override
  String get expenseSaveGone =>
      'Este gasto ya no existe: se eliminó en otro lugar.';

  @override
  String get expenseSaveFailed =>
      'No se pudo guardar el gasto. Intenta de nuevo.';

  @override
  String get expenseTrialCapTitle => 'Llegaste al límite de gastos de prueba';

  @override
  String get expenseTrialCapBody =>
      'La prueba incluye 5 gastos y ya los registraste. Para registrar más gastos se necesita un plan. Lo que capturaste sigue en el formulario.';

  @override
  String get expenseDiscardTitle => '¿Descartar este gasto?';

  @override
  String get expenseErrorUnknownCategory => 'Elige una categoría de la lista.';

  @override
  String get expenseErrorHasCfdiMismatch =>
      'Si capturas el folio fiscal, indica que tienes factura.';

  @override
  String get expenseErrorRateNotValid =>
      'Esta tasa no está vigente en la fecha del gasto.';

  @override
  String get expenseErrorWithholdingNotApplicable =>
      'Sólo una persona moral retiene a sus proveedores.';

  @override
  String get paymentCash => 'Efectivo';

  @override
  String get paymentTransfer => 'Transferencia';

  @override
  String get paymentCardDebit => 'Tarjeta de débito';

  @override
  String get paymentCardCredit => 'Tarjeta de crédito';

  @override
  String get paymentCheck => 'Cheque';

  @override
  String get paymentEWallet => 'Monedero electrónico';

  @override
  String get paymentOther => 'Otro';

  @override
  String get breakdownLoading => 'Cargando el desglose…';

  @override
  String breakdownSubtitle(String code, String month) {
    return 'Régimen $code · $month';
  }

  @override
  String breakdownVersions(String year, String version, String engine) {
    return 'Parámetros $year v$version · Motor $engine';
  }

  @override
  String get breakdownGroupIsr => 'ISR';

  @override
  String get breakdownGroupIva => 'IVA';

  @override
  String get breakdownWithholdingsHelp =>
      'Lo que retuviste a otros y debes enterar al SAT. Se paga aparte de tus impuestos.';

  @override
  String get breakdownIvaHelp =>
      'El IVA del mes es uno solo: sumamos lo cobrado y lo pagado en todos tus regímenes y resulta un solo pago (LIVA 5-D).';

  @override
  String get breakdownIvaNettingUnverified =>
      'Esta suma entre regímenes aún no la valida un contador; tómala con reserva.';

  @override
  String breakdownRate(String rate) {
    return 'Tasa: $rate';
  }

  @override
  String get breakdownSourceRecords => 'De tus registros';

  @override
  String get breakdownSourceComputed => 'Calculado';

  @override
  String get breakdownSourceInput => 'Dato que capturaste';

  @override
  String get breakdownSourceParams => 'Tarifa oficial';

  @override
  String get breakdownCpaLine => 'Sin validar por un contador';

  @override
  String breakdownLegalBasis(String references) {
    return 'Fundamento: $references';
  }

  @override
  String breakdownReadLaw(String law) {
    return 'Leer: $law';
  }

  @override
  String get breakdownRoundingHelp =>
      'Cada línea se muestra redondeada al centavo; este ajuste hace que la suma coincida con el resultado. No es un cobro extra.';

  @override
  String get breakdownNoLines =>
      'Este régimen no tiene desglose: no estimamos su impuesto.';

  @override
  String get breakdownRegimeNotActive => 'No tenías este régimen en ese mes.';

  @override
  String get taxInputsLoading => 'Cargando tus datos fiscales…';

  @override
  String get taxInputsLoadFailed => 'No se pudieron cargar tus datos fiscales.';

  @override
  String taxInputsSubtitle(String code, String year) {
    return 'Régimen $code · Ejercicio $year';
  }

  @override
  String get taxInputsIntro =>
      'Datos del ejercicio que tu estimado necesita y no puede sacar de tus registros. Lo que no captures se calcula con cero y el estimado queda Incompleto.';

  @override
  String get taxInputsNeeded => 'Tu estimado lo necesita.';

  @override
  String get taxInputsMonthlyHelp =>
      'Lo que pagaste cada mes, no el estimado. Escribe 0 si no pagaste; un mes vacío cuenta como dato faltante.';

  @override
  String get taxInputsNoMonthsYet =>
      'Aún no hay meses pagados en este ejercicio.';

  @override
  String taxInputsSuggestion(String amount) {
    return 'Estimado por la app: $amount — confírmalo';
  }

  @override
  String get taxInputsUseSuggestion => 'Usar este monto';

  @override
  String taxInputsMonthLabel(String month) {
    return 'Pago de $month';
  }

  @override
  String taxInputsMonthsRange(String first, String last) {
    return '$first a $last';
  }

  @override
  String get taxInputsSaved => 'Guardamos tus datos. Tu estimado ya los usa.';

  @override
  String get taxInputsSaveFailed =>
      'No se pudieron guardar tus datos. Inténtalo de nuevo.';

  @override
  String get taxInputsArchived =>
      'Este contribuyente está archivado: sus datos fiscales no se pueden cambiar.';

  @override
  String get taxInputsRegimeNotActive =>
      'No tienes este régimen en ese ejercicio.';

  @override
  String get taxInputsUnknownInput => 'Este dato no aplica a este régimen.';

  @override
  String get taxInputsNegative => 'El monto no puede ser negativo.';

  @override
  String get taxInputsInvalid => 'Revisa este dato.';

  @override
  String get taxInputsDiscardTitle => '¿Descartar los cambios?';

  @override
  String get taxInputsDiscardBody => 'Lo que escribiste se perderá.';

  @override
  String get taxInputsDiscardKeep => 'Seguir editando';

  @override
  String get taxInputsDiscardConfirm => 'Descartar';

  @override
  String get dashboardLoading => 'Cargando el inicio…';

  @override
  String get dashboardLoadFailed => 'No se pudo cargar el inicio.';

  @override
  String get dashboardNoTaxpayer =>
      'Registre un contribuyente para ver su inicio.';

  @override
  String get dashboardCompleteOnboarding => 'Completar registro';

  @override
  String get dashboardEmpty =>
      'Aún no hay ingresos ni gastos registrados. El estimado aparece con el primer registro.';

  @override
  String get dashboardRegisterIncome => 'Registrar ingreso';

  @override
  String get dashboardRegisterExpense => 'Registrar gasto';

  @override
  String get dashboardSeeDetail => 'Ver detalle';

  @override
  String get dashboardCompleteData => 'Completa tus datos';

  @override
  String get dashboardInformational =>
      'Este régimen es informativo: la app no estima su impuesto';

  @override
  String get dashboardMonthTitle => 'Este mes';

  @override
  String get dashboardIncomeCollected => 'Ingresos cobrados';

  @override
  String get dashboardExpensePaid => 'Gastos pagados';

  @override
  String get dashboardDifference => 'Diferencia';

  @override
  String get dashboardBeforeIva =>
      'Montos antes de IVA, por fecha de cobro y de pago.';

  @override
  String dashboardTrendTitle(int count) {
    return 'Últimos $count meses';
  }

  @override
  String get dashboardViewTaxes => 'Impuestos';

  @override
  String get dashboardViewIncomeExpense => 'Ingresos y gastos';

  @override
  String get dashboardSeriesIva => 'IVA';

  @override
  String get dashboardSeriesIsr => 'ISR';

  @override
  String get dashboardSeriesWithholdings => 'Retenciones';

  @override
  String get dashboardTotal => 'Total';

  @override
  String get dashboardIvaInFavor => 'IVA: saldo a favor';

  @override
  String get dashboardMarkerKey => '▲ Mes incompleto o parcial';

  @override
  String get dashboardShowTable => 'Ver como tabla';

  @override
  String get dashboardShowChart => 'Ver como gráfica';

  @override
  String dashboardTaxSummary(
    int count,
    String month,
    String amount,
    String status,
  ) {
    return 'Impuestos estimados, últimos $count meses. $month: $amount$status.';
  }

  @override
  String dashboardTaxPeak(String month, String amount) {
    return ' Mes más alto: $month, $amount.';
  }

  @override
  String dashboardIncomeExpenseSummary(
    int count,
    String month,
    String current,
    String window,
  ) {
    return 'Ingresos y gastos, últimos $count meses. $month: $current. En el periodo: $window.';
  }

  @override
  String dashboardTrialBanner(int days) {
    String _temp0 = intl.Intl.pluralLogic(
      days,
      locale: localeName,
      other: 'quedan $days días',
      one: 'queda 1 día',
    );
    return 'Prueba gratuita: $_temp0';
  }

  @override
  String dashboardTrialRecords(int incomes, int expenses) {
    String _temp0 = intl.Intl.pluralLogic(
      incomes,
      locale: localeName,
      other: '$incomes ingresos',
      one: '1 ingreso',
    );
    String _temp1 = intl.Intl.pluralLogic(
      expenses,
      locale: localeName,
      other: '$expenses gastos',
      one: '1 gasto',
    );
    return ' · $_temp0 y $_temp1';
  }

  @override
  String get dashboardTrialScope =>
      'Los registros disponibles se cuentan entre todos sus contribuyentes.';

  @override
  String get dashboardReadOnlyBanner =>
      'Modo lectura: los datos siguen visibles. Para registrar, contrate un plan.';

  @override
  String get dashboardSeePlans => 'Ver planes';

  @override
  String get withholdingOperationProfessional =>
      'Servicios profesionales (honorarios): asesoría, consultoría, diseño, salud…';

  @override
  String get withholdingOperationBusiness =>
      'Otros servicios de tu negocio: reparación, mantenimiento, limpieza, comida…';

  @override
  String get withholdingOperationRentRealEstate =>
      'Renta de un inmueble (casa, local, oficina, terreno)';

  @override
  String get withholdingOperationRentMovable =>
      'Renta de equipo, maquinaria o vehículos';

  @override
  String get withholdingOperationGoods => 'Venta de productos o mercancía';

  @override
  String get withholdingOperationFreight =>
      'Flete: transporte de mercancía por carretera';

  @override
  String get withholdingOperationCommission => 'Comisiones por intermediación';

  @override
  String get withholdingOperationScrap =>
      'Desperdicios o reciclables (chatarra, cartón, PET…)';

  @override
  String get withholdingOperationOther => 'Otro';

  @override
  String get withholdingResidentialRent =>
      '¿Es una casa o departamento para vivir?';

  @override
  String get withholdingResidentialRentHelp =>
      'La renta de vivienda no lleva IVA.';

  @override
  String get withholdingYes => 'Sí';

  @override
  String get withholdingNo => 'No';

  @override
  String get withholdingHelpLabel => '¿Tu factura dice otra cantidad?';

  @override
  String get withholdingHelpText =>
      'La app calcula la retención que marca la ley para lo que nos dijiste. Si tu factura muestra otra, revisa con quién te facturó o con tu contador; la estimación usa la de la ley.';

  @override
  String get withholdingOffline =>
      'Sin conexión no podemos calcular la retención. Se calculará al guardar.';

  @override
  String get withholdingStale =>
      'No pudimos actualizar el cálculo. Se calculará de nuevo al guardar.';

  @override
  String get withholdingWarningCpaUnverified =>
      'Esta retención aún no la confirma un contador. Úsala como aproximado.';

  @override
  String get withholdingWarningForeign =>
      'Las operaciones con el extranjero pueden llevar otros impuestos que la app todavía no calcula.';

  @override
  String get withholdingWarningSupplierRegimeUnknown =>
      'Revisa el régimen en la factura de tu proveedor: cambia la retención.';

  @override
  String withholdingWarningDeduction(DateTime date) {
    final intl.DateFormat dateDateFormat = intl.DateFormat.MMMMd(localeName);
    final String dateString = dateDateFormat.format(date);

    return 'Este gasto solo es deducible si enteras las retenciones a más tardar el $dateString.';
  }

  @override
  String get withholdingWarningNoRfc =>
      'No le diste tu RFC a la plataforma: te retiene 20 % de ISR y todo el IVA.';

  @override
  String get incomeFieldCounterpartyKind => '¿A quién le facturaste?';

  @override
  String get counterpartyKindPm => 'Una empresa (persona moral)';

  @override
  String get counterpartyKindGovFederal =>
      'Gobierno federal (o un organismo federal)';

  @override
  String get counterpartyKindGovStateMunicipal =>
      'Gobierno estatal o municipal';

  @override
  String get counterpartyKindPfWithActivity =>
      'Una persona con negocio o profesión (persona física con actividad)';

  @override
  String get counterpartyKindPfPublic =>
      'Una persona sin negocio o público en general';

  @override
  String get counterpartyKindForeign => 'Alguien en el extranjero';

  @override
  String get incomeFieldOperationKind =>
      '¿Qué le vendiste o qué servicio diste?';

  @override
  String get incomeFieldViaPlatform =>
      '¿Lo cobraste a través de una plataforma digital (app de transporte, hospedaje o ventas)?';

  @override
  String incomeWithheldLine(String isr, String iva) {
    return 'Te retienen: ISR $isr · IVA $iva';
  }

  @override
  String incomeReceiveLine(String net) {
    return 'Recibes $net';
  }

  @override
  String get incomeNothingWithheld =>
      'Nadie te retiene impuestos en esta operación.';

  @override
  String get incomeWithholdingIncomplete =>
      'Escribe el monto y elige a quién le facturaste para ver si te retienen impuestos.';

  @override
  String get expenseSectionSupplier => 'Tu proveedor';

  @override
  String get expenseFieldSupplierKind =>
      '¿Quién te vendió o te dio el servicio?';

  @override
  String get supplierKindPm => 'Una empresa (persona moral)';

  @override
  String get supplierKindPf => 'Una persona física con negocio o profesión';

  @override
  String get supplierKindForeign => 'Alguien en el extranjero';

  @override
  String get expenseFieldSupplierRegime => '¿En qué régimen está tu proveedor?';

  @override
  String get expenseSupplierRegimeHelp =>
      'Viene en su factura, junto a su RFC.';

  @override
  String get supplierRegime612 => 'Actividad empresarial o profesional (612)';

  @override
  String get supplierRegime606 => 'Arrendamiento (606)';

  @override
  String get supplierRegime626 => 'RESICO (626)';

  @override
  String get supplierRegime625 => 'Plataformas digitales (625)';

  @override
  String get supplierRegime621 => 'RIF (621)';

  @override
  String get supplierRegimeUnknown => 'No sé';

  @override
  String get expenseFieldOperationKind =>
      '¿Qué te vendió o qué servicio te dio?';

  @override
  String expenseMustWithholdLine(String isr, String iva) {
    return 'Debes retener: ISR $isr · IVA $iva';
  }

  @override
  String expensePaySupplierLine(String net) {
    return 'Pagas a tu proveedor $net';
  }

  @override
  String expenseRemitLine(String total, DateTime date) {
    final intl.DateFormat dateDateFormat = intl.DateFormat.MMMMd(localeName);
    final String dateString = dateDateFormat.format(date);

    return 'Entregas al SAT $total a más tardar el $dateString.';
  }

  @override
  String get expenseNothingToWithhold =>
      'No debes retener impuestos en esta compra.';

  @override
  String get expenseWithholdingIncomplete =>
      'Escribe el monto y elige quién te vendió para ver qué debes retener.';

  @override
  String get expenseErrorSupplierNotApplicable =>
      'Una persona física no retiene a sus proveedores: no hace falta decir quién te vendió.';

  @override
  String get historyTitle => 'Historial';

  @override
  String get historyYearLabel => 'Ejercicio fiscal';

  @override
  String get historyLoading => 'Cargando el historial…';

  @override
  String get historyLoadFailed => 'No se pudo cargar el historial.';

  @override
  String get historyNoTaxpayer =>
      'Registre un contribuyente para ver su historial.';

  @override
  String get historyEmpty =>
      'Aún no hay registros. El historial se llena con su primer ingreso o gasto.';

  @override
  String get historyRegisterIncome => 'Registrar ingreso';

  @override
  String get historyCurrentMonth => 'Mes en curso';

  @override
  String get historyNoRegime => 'Sin régimen en este mes';

  @override
  String get historyNoRecords => 'Sin registros en este mes';

  @override
  String get historyChangedRecords =>
      'Cambió desde que lo viste: agregaste o cambiaste registros o datos fiscales.';

  @override
  String get historyChangedEngine =>
      'Cambió desde que lo viste: se corrigió el cálculo.';

  @override
  String historyViewedOn(DateTime date) {
    final intl.DateFormat dateDateFormat = intl.DateFormat.MMMd(localeName);
    final String dateString = dateDateFormat.format(date);

    return 'Visto el $dateString';
  }

  @override
  String historyTaxLine(String isr, String iva) {
    return 'ISR $isr · IVA $iva';
  }

  @override
  String historyTaxLineInFavor(String isr, String iva) {
    return 'ISR $isr · IVA: saldo a favor $iva';
  }

  @override
  String historyWithholdings(String amount) {
    return 'Retenciones a enterar $amount';
  }

  @override
  String get historyYearTotalsTitle => 'Suma de estimados mensuales';

  @override
  String get historyYearTotalsNote => 'No es la declaración anual.';

  @override
  String get historyViewIncomes => 'Ver ingresos';

  @override
  String historyViewIncomesOf(String month) {
    return 'Ver ingresos de $month';
  }

  @override
  String get historyViewExpenses => 'Ver gastos';

  @override
  String historyViewExpensesOf(String month) {
    return 'Ver gastos de $month';
  }

  @override
  String historyMonthOfYear(String month, String year) {
    return '$month de $year';
  }

  @override
  String historyMonthCurrentSpoken(String month) {
    return '$month, mes en curso';
  }

  @override
  String get annualTitle => 'Declaración anual';

  @override
  String get annualYearLabel => 'Ejercicio';

  @override
  String get annualYearHelp =>
      'Se puede estimar desde 2026 hasta el año en curso. Hasta el 30 de abril se muestra el año anterior, que es el que se declara.';

  @override
  String get annualLoading => 'Cargando la estimación anual…';

  @override
  String get annualLoadFailed => 'No se pudo cargar la estimación anual.';

  @override
  String get annualFutureYear =>
      'Ese año todavía no llega. Elige el año en curso o uno anterior.';

  @override
  String get annualParametersUnavailable =>
      'No hay tarifas cargadas para ese año. Elige un año desde 2026.';

  @override
  String get annualSectionNotPresent =>
      'Tu estimación de ese año no tiene esta sección.';

  @override
  String get annualNoTaxpayer =>
      'Agrega un contribuyente para ver su declaración anual.';

  @override
  String annualNoSections(String year) {
    return 'Este contribuyente no tiene regímenes en $year: no hay declaración anual que estimar.';
  }

  @override
  String get annualBalanceACargo => 'Saldo a cargo';

  @override
  String get annualBalanceAFavor => 'Saldo a favor';

  @override
  String get annualBalanceCero => 'Sin saldo';

  @override
  String annualSpokenHeading(String year) {
    return 'Declaración anual $year, estimación.';
  }

  @override
  String annualSpokenBalance(String kind, String amount) {
    return '$kind, $amount.';
  }

  @override
  String annualSpokenDeadline(DateTime date) {
    final intl.DateFormat dateDateFormat = intl.DateFormat.yMMMMd(localeName);
    final String dateString = dateDateFormat.format(date);

    return 'Vence el $dateString.';
  }

  @override
  String get annualSpokenIncomplete => 'Incompleto.';

  @override
  String get annualSpokenInProgress => 'Año en curso.';

  @override
  String get annualYearInProgress => 'Año en curso';

  @override
  String get annualNoHeadline => 'No hay saldo que estimar este año.';

  @override
  String get annualViewBreakdown => 'Ver cómo se calculó';

  @override
  String get annualSectionPfArt152 => 'Personas físicas: declaración anual';

  @override
  String get annualSectionResico => 'RESICO: revisión informativa';

  @override
  String get annualSectionPm601 => 'Personas morales: régimen general';

  @override
  String get annualSectionPmResico => 'Personas morales: RESICO';

  @override
  String annualSectionRegimes(String codes) {
    return 'Regímenes $codes';
  }

  @override
  String get annualAccumulableIncome => 'Ingresos acumulables';

  @override
  String get annualPersonalDeductions => 'Deducciones personales';

  @override
  String get annualBase => 'Base gravable';

  @override
  String get annualPmBase => 'Resultado fiscal';

  @override
  String get annualIsr => 'ISR del ejercicio';

  @override
  String get annualPayments => 'Pagos provisionales';

  @override
  String get annualWithholdings => 'Retenciones de ISR';

  @override
  String get annualSalaryIsr => 'ISR retenido por sueldos';

  @override
  String annualPaymentsLine(String parts) {
    return 'Pagos: $parts.';
  }

  @override
  String annualPaymentsFiled(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count meses confirmados',
      one: '1 mes confirmado',
    );
    return '$_temp0';
  }

  @override
  String annualPaymentsTaxInput(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count de tus datos fiscales',
      one: '1 de tus datos fiscales',
    );
    return '$_temp0';
  }

  @override
  String annualPaymentsByApp(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count estimados por la app',
      one: '1 estimado por la app',
    );
    return '$_temp0';
  }

  @override
  String get annualObligated => 'Estás obligado a presentarla.';

  @override
  String get annualOptional =>
      'No estás obligado, pero puedes presentarla para deducir tus gastos personales.';

  @override
  String get annualNotObligated => 'No estás obligado a presentarla.';

  @override
  String get annualRelieved =>
      'No presentas declaración anual por estos ingresos.';

  @override
  String annualDeadline(DateTime date) {
    final intl.DateFormat dateDateFormat = intl.DateFormat.yMMMMd(localeName);
    final String dateString = dateDateFormat.format(date);

    return 'Fecha límite: $dateString';
  }

  @override
  String get annualResicoIncome => 'Ingresos cobrados del año';

  @override
  String annualResicoRate(String rate) {
    return 'Tasa anual: $rate';
  }

  @override
  String get annualResicoIsr => 'ISR anual (art. 113-F)';

  @override
  String get annualResicoMonthly => 'Pagos mensuales de RESICO';

  @override
  String get annualResicoWithheld => 'Retenciones de 1.25 %';

  @override
  String get annualResicoDifference => 'Diferencia informativa';

  @override
  String get annualResicoDifferenceHelp =>
      'No es un saldo a cargo ni a favor: no se paga ni se devuelve.';

  @override
  String get annualPmExtrasTitle => 'Datos informativos';

  @override
  String get annualPtuBase => 'Base de PTU';

  @override
  String get annualPtuToDistribute => 'PTU a repartir';

  @override
  String annualSuggestedCu(String year, String cu) {
    return 'Coeficiente de utilidad sugerido para tus pagos de $year: $cu. Confírmalo con tu contador.';
  }

  @override
  String get annualBreakdownTitle => 'Cómo se calculó';

  @override
  String annualBreakdownSubtitle(String year, String codes) {
    return 'Ejercicio $year · Regímenes $codes';
  }

  @override
  String get annualBreakdownNoLines => 'Esta sección no tiene desglose.';

  @override
  String get annualBreakdownLoading => 'Cargando el desglose…';

  @override
  String get annualSourceSalary => 'De tus constancias de sueldos';

  @override
  String get annualSourceDeductions => 'De tus deducciones personales';

  @override
  String get annualSourceFacts => 'Dato anual que capturaste';

  @override
  String get annualSourceFiled => 'Pago presentado';

  @override
  String get annualSourceEstimated => 'Estimado por la app';

  @override
  String get cpaTopicPlatformNondefinitiveAnnual =>
      'la anual de plataformas sin pago definitivo';

  @override
  String get cpaTopicUmaForMinimumWage =>
      'el uso de la UMA en lugar del salario mínimo';

  @override
  String get cpaTopicDeductionCapResicoIncome =>
      'el tope de deducciones sin tus ingresos de RESICO';

  @override
  String get cpaTopicSalaryObligationBasis =>
      'la obligación de declarar por sueldos de más de \$400,000';

  @override
  String get cpaTopicCuRounding => 'el redondeo del coeficiente de utilidad';

  @override
  String get cpaTopicResicoPmPtuBase =>
      'la base de PTU en RESICO de personas morales';

  @override
  String get cpaTopicResicoPfReliefRenewal =>
      'la renovación de la facilidad de RESICO en la RMF 2027';

  @override
  String get cpaTopicPtuRate => 'la tasa de PTU';

  @override
  String get annualInputsTitle => 'Datos para tu anual';

  @override
  String get annualInputDeductions => 'Deducciones personales';

  @override
  String get annualInputSalary => 'Constancias de sueldos';

  @override
  String get annualInputFacts => 'Datos del año';

  @override
  String get annualInputPayments => 'Pagos provisionales presentados';

  @override
  String annualCountRegistered(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count registradas',
      one: '1 registrada',
      zero: 'Ninguna registrada',
    );
    return '$_temp0';
  }

  @override
  String get annualReadOnly =>
      'Tu periodo de prueba terminó: puedes consultar esta estimación, pero capturar o cambiar datos requiere un plan.';

  @override
  String get annualInputsReadOnlyNotice =>
      'Tu cuenta es de solo consulta: puedes ver y eliminar tus datos, pero capturar o cambiar algo requiere un plan.';

  @override
  String get annualWriteUnreachable =>
      'No se pudo guardar por falta de conexión. Vuelve a tocar Guardar: no se duplicará.';

  @override
  String get annualWriteFailed => 'No se pudo guardar. Intenta de nuevo.';

  @override
  String get annualWriteIdReused =>
      'Este registro ya se había guardado con otros datos. Revisa la lista.';

  @override
  String get annualWriteGone =>
      'Este registro ya no existe: se eliminó en otro lugar.';

  @override
  String get annualWritePersonType =>
      'Este dato es sólo para personas físicas.';

  @override
  String get annualWriteRegimeNotActive => 'En ese mes no tenías este régimen.';

  @override
  String get annualWriteInvalidText =>
      'Usa sólo letras, números y espacios, sin espacios al inicio ni al final.';

  @override
  String get annualDeductionsAdd => 'Agregar deducción';

  @override
  String get annualDeductionsLoading => 'Cargando tus deducciones personales…';

  @override
  String get annualDeductionsLoadFailed =>
      'No se pudieron cargar tus deducciones personales.';

  @override
  String get annualDeductionsRegisteredTotal => 'Registrado';

  @override
  String get annualDeductionsAppliedTotal => 'Aplicado en tu estimación';

  @override
  String get annualDeductionsAppliedHelp =>
      'Lo que la estimación toma después de los topes de ley y sin lo pagado en efectivo.';

  @override
  String get annualDeductionsCapsTitle => 'Tope aplicado';

  @override
  String annualDeductionsDeleted(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count deducciones eliminadas',
      one: 'Deducción eliminada',
    );
    return '$_temp0';
  }

  @override
  String annualDeductionsRestored(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count deducciones restauradas',
      one: 'Deducción restaurada',
    );
    return '$_temp0';
  }

  @override
  String get annualDeductionsRestoreFailed =>
      'No se pudo restaurar la deducción.';

  @override
  String get annualDeductionsRestoreFull =>
      'No se pudo restaurar: este año ya tiene 500 deducciones, el límite. Para restaurarla, elimina otra.';

  @override
  String get annualDeductionsDeleteFailed =>
      'No se pudo eliminar la deducción. Intenta de nuevo.';

  @override
  String get annualDeductionsFullOnSave =>
      'Llegaste al límite de 500 deducciones de este año. Para agregar otra, elimina alguna.';

  @override
  String annualDeductionsEmpty(String year) {
    return 'Aún no registras deducciones personales de $year.';
  }

  @override
  String annualDeductionsFull(String year) {
    return 'Llegaste al límite de 500 deducciones de $year. Para agregar otra, elimina alguna.';
  }

  @override
  String annualDeductionsGroupRegistered(String amount) {
    return 'Registrado: $amount';
  }

  @override
  String annualDeductionsGroupExcluded(String amount) {
    return 'No deducible por pago en efectivo: $amount';
  }

  @override
  String get annualDeductionsCashExcluded => 'En efectivo: no deducible';

  @override
  String annualDeductionsDeleteTooltip(String amount) {
    return 'Eliminar deducción de $amount';
  }

  @override
  String get annualDeductionFormTitle => 'Nueva deducción';

  @override
  String get annualDeductionDiscardTitle => '¿Descartar esta deducción?';

  @override
  String get annualDeductionSaved => 'Deducción guardada';

  @override
  String get annualDeductionCategory => 'Tipo de deducción';

  @override
  String get annualDeductionAmount => 'Monto';

  @override
  String get annualDeductionAmountHelp =>
      'El total de tu factura o constancia.';

  @override
  String get annualDeductionTuitionAmountHelp =>
      'Sólo la colegiatura, sin inscripción ni reinscripción.';

  @override
  String get annualDeductionPaidOn => 'Fecha de pago';

  @override
  String get annualDeductionYearEndHelp =>
      'Es una constancia anual: usamos el 31 de diciembre.';

  @override
  String annualDeductionDateOutOfYear(String year) {
    return 'La fecha debe ser de $year.';
  }

  @override
  String get annualDeductionElectronic =>
      'Pagué con tarjeta, transferencia o cheque';

  @override
  String get annualDeductionCashWarning =>
      'En efectivo no es deducible: la guardamos, pero la estimación la deja fuera.';

  @override
  String get annualDeductionBeneficiary => '¿Para quién fue?';

  @override
  String get annualBeneficiarySelf => 'Para mí';

  @override
  String get annualBeneficiarySpouse => 'Cónyuge o concubino(a)';

  @override
  String get annualBeneficiaryAscendant => 'Ascendiente (padres, abuelos)';

  @override
  String get annualBeneficiaryDescendant => 'Descendiente (hijos, nietos)';

  @override
  String annualDeductionAttest(String year) {
    return 'Confirmo que esta persona tuvo ingresos menores a una UMA anual en $year.';
  }

  @override
  String get annualDeductionDonee => '¿A quién donaste?';

  @override
  String get annualDoneeAuthorized => 'Donataria autorizada';

  @override
  String get annualDoneeGovernment => 'Gobierno';

  @override
  String get annualDeductionStudent => 'Alumno';

  @override
  String get annualDeductionStudentHelp =>
      'Un nombre para distinguirlo: el tope es por alumno.';

  @override
  String get annualDeductionStudentInvalid => 'Escribe hasta 40 caracteres.';

  @override
  String get annualDeductionLevel => 'Nivel escolar';

  @override
  String get annualLevelPreescolar => 'Preescolar';

  @override
  String get annualLevelPrimaria => 'Primaria';

  @override
  String get annualLevelSecundaria => 'Secundaria';

  @override
  String get annualLevelProfesionalTecnico => 'Profesional técnico';

  @override
  String get annualLevelBachillerato => 'Bachillerato';

  @override
  String get annualDeductionScholarship => 'Beca recibida';

  @override
  String get annualDeductionMore => 'Más datos';

  @override
  String get annualDeductionCfdi => 'Folio fiscal (UUID) del CFDI';

  @override
  String get annualDeductionCfdiInvalid =>
      'Escribe el folio completo: 32 letras y números en grupos 8-4-4-4-12.';

  @override
  String get annualCategoryMedical => 'Honorarios médicos y hospitalarios';

  @override
  String get annualCategoryMedicalDisability =>
      'Gastos médicos por incapacidad o discapacidad';

  @override
  String get annualCategoryFuneral => 'Gastos funerarios';

  @override
  String get annualCategoryDonation => 'Donativos';

  @override
  String get annualCategoryMortgage =>
      'Intereses reales de crédito hipotecario';

  @override
  String get annualCategoryRetirement =>
      'Aportaciones voluntarias para el retiro';

  @override
  String get annualCategoryHealthInsurance =>
      'Primas de seguros de gastos médicos';

  @override
  String get annualCategorySchoolTransport => 'Transporte escolar obligatorio';

  @override
  String get annualCategoryLocalPayrollTax => 'Impuesto local sobre salarios';

  @override
  String get annualCategoryTuition => 'Colegiaturas';

  @override
  String get annualCategoryOther => 'Otra deducción';

  @override
  String get annualSalaryAdd => 'Agregar constancia';

  @override
  String get annualSalaryLoading => 'Cargando tus constancias de sueldos…';

  @override
  String get annualSalaryLoadFailed =>
      'No se pudieron cargar tus constancias de sueldos.';

  @override
  String annualSalaryEmpty(String year) {
    return 'Aún no registras constancias de sueldos de $year.';
  }

  @override
  String get annualSalaryTotals => 'Total del año';

  @override
  String get annualSalaryAccumulable => 'Ingresos gravados (acumulables)';

  @override
  String get annualSalaryExempt => 'Ingresos exentos';

  @override
  String get annualSalaryIsrWithheld => 'ISR retenido';

  @override
  String get annualSalaryEmployer => 'Nombre del empleador';

  @override
  String get annualSalaryEmployerHelp =>
      'Sólo para que la reconozcas: no pedimos el RFC del empleador.';

  @override
  String annualSalaryUnnamed(int number) {
    return 'Constancia $number';
  }

  @override
  String get annualSalaryHelp =>
      'Copia los totales de tu constancia de sueldos (CFDI de retenciones).';

  @override
  String get annualSalaryFormTitle => 'Nueva constancia';

  @override
  String get annualSalaryEditTitle => 'Editar constancia';

  @override
  String get annualSalaryMore => 'Situaciones especiales';

  @override
  String get annualSalarySimultaneous =>
      'Trabajé para dos o más empleadores al mismo tiempo';

  @override
  String get annualSalaryLeft => 'Dejé de trabajar antes del 31 de diciembre';

  @override
  String get annualSalaryPayerNotWithholding =>
      'Mi empleador no estaba obligado a retenerme';

  @override
  String get annualSalarySaved => 'Constancia guardada';

  @override
  String get annualSalaryUpdated => 'Constancia actualizada';

  @override
  String get annualSalaryRegimeNotHeld =>
      'No tienes el régimen de sueldos (605) en tus datos: agrégalo para que tu anual lo considere completo.';

  @override
  String get annualSalaryFull =>
      'Llegaste al límite de 20 constancias de este año.';

  @override
  String get annualSalaryDiscardTitle => '¿Descartar esta constancia?';

  @override
  String annualSalaryDeleteTooltip(String name) {
    return 'Eliminar $name';
  }

  @override
  String annualSalaryDeleteTitle(String name) {
    return '¿Eliminar $name?';
  }

  @override
  String get annualSalaryDeleteBody => 'No se puede deshacer.';

  @override
  String get annualSalaryDeleteConfirm => 'Eliminar';

  @override
  String get annualSalaryDeleteKeep => 'Conservar';

  @override
  String get annualSalaryDeleted => 'Constancia eliminada';

  @override
  String get annualSalaryDeleteFailed =>
      'No se pudo eliminar la constancia. Intenta de nuevo.';

  @override
  String get annualPaymentsIntro =>
      'Escribe lo que pagaste cada mes según tus acuses. Los montos estimados los calculó la app.';

  @override
  String get annualPaymentsLoading => 'Cargando tus pagos provisionales…';

  @override
  String get annualPaymentsLoadFailed =>
      'No se pudieron cargar tus pagos provisionales.';

  @override
  String get annualPaymentsConfirmAll => 'Confirmar todos';

  @override
  String get annualPaymentsConfirmAllHelp =>
      'Guarda como pagados los montos que ves en los meses sin confirmar.';

  @override
  String get annualPaymentsSourceFiled => 'Confirmado';

  @override
  String get annualPaymentsSourceTaxInput =>
      'De tus datos fiscales — confírmalo';

  @override
  String get annualPaymentsSourceEstimated =>
      'Estimado por la app — confírmalo';

  @override
  String get annualPaymentsSourceIncomplete =>
      'Estimado con datos incompletos — confírmalo';

  @override
  String get annualPaymentsSourceNone =>
      'Sin estimación: escribe lo que pagaste';

  @override
  String get annualPaymentsOutOfWindow => 'No tenías este régimen en este mes.';

  @override
  String annualPaymentsTotal(String amount) {
    return 'Total del año: $amount';
  }

  @override
  String annualPaymentsSaved(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Pagos guardados: $count meses confirmados',
      one: 'Pagos guardados: 1 mes confirmado',
      zero: 'Pagos guardados: ningún mes confirmado',
    );
    return '$_temp0';
  }

  @override
  String get annualFactsLoading => 'Cargando los datos del año…';

  @override
  String get annualFactsLoadFailed =>
      'No se pudieron cargar los datos del año.';

  @override
  String annualFactsPriorYear(String year) {
    return 'Ingresos acumulables de $year';
  }

  @override
  String get annualFactsPriorYearHelp =>
      'Antes de deducciones personales; sirve para el tope de donativos (7 %). Déjalo vacío si no lo sabes.';

  @override
  String get annualFactsOtherExempt => 'Otros ingresos exentos';

  @override
  String get annualFactsOtherExemptHelp =>
      'Exentos que no registraste en la app; cuentan para el tope de 15 %.';

  @override
  String get annualFactsToldEmployer =>
      'Le avisé a mi empleador que presentaré mi declaración anual';

  @override
  String get annualFactsSaved => 'Datos del año guardados';

  @override
  String get annualFactsDiscardTitle => '¿Descartar los cambios?';

  @override
  String get annualFactsRegimeTitle => 'Datos de tus regímenes';

  @override
  String get annualFactsRegimeHelp =>
      'Pérdidas, PTU y depreciación se capturan en los datos fiscales de cada régimen.';

  @override
  String get annualFactsRegimeEmpty => 'Sin capturar';

  @override
  String annualFactsRegimeEdit(String label, String code) {
    return 'Editar $label, régimen $code';
  }

  @override
  String get annualFactsMoralNote =>
      'Las personas morales sólo capturan los datos de sus regímenes.';

  @override
  String get remindersTitle => 'Recordatorios';

  @override
  String get remindersLoading => 'Cargando sus recordatorios…';

  @override
  String get remindersLoadFailed => 'No se pudieron cargar sus recordatorios.';

  @override
  String get remindersEnabledLabel => 'Recibir recordatorios de pago';

  @override
  String get remindersEnabledHelp =>
      'Un aviso antes de cada fecha de pago mensual estimada, con la lista de sus contribuyentes.';

  @override
  String get remindersUnavailable =>
      'Notificaciones no disponibles en esta versión de la app.';

  @override
  String get remindersDenied =>
      'Las notificaciones están bloqueadas para Control Contable. Permítalas en los ajustes del sistema para recibir recordatorios.';

  @override
  String get remindersOpenSystemSettings => 'Abrir ajustes del sistema';

  @override
  String get remindersTurnOnFailed =>
      'No se pudieron activar los recordatorios. Inténtelo de nuevo.';

  @override
  String get remindersTurnOffFailed =>
      'No se pudieron desactivar los recordatorios. Inténtelo de nuevo.';

  @override
  String get remindersEarlyDayLabel => 'Recordatorio anticipado';

  @override
  String get remindersEarlyDayNone => 'Sin recordatorio anticipado';

  @override
  String remindersEarlyDayOption(int day) {
    return 'El día $day del mes de pago';
  }

  @override
  String get remindersOnDueDateLabel => 'Avisarme el día del vencimiento';

  @override
  String get remindersSendTimeLabel => 'Hora del aviso';

  @override
  String remindersSendTimeValue(String time) {
    return '$time (hora del centro de México)';
  }

  @override
  String get remindersSendTimeChange => 'Cambiar';

  @override
  String get remindersShowAmountsLabel =>
      'Mostrar montos en las notificaciones (se verán en la pantalla de bloqueo)';

  @override
  String get remindersPrivacyNote =>
      'Las notificaciones se ven en la pantalla de bloqueo. Muestran los nombres de sus contribuyentes, nunca su RFC; los montos sólo si usted lo elige.';

  @override
  String get remindersSaved => 'Guardado.';

  @override
  String get remindersSaveFailed =>
      'No se pudo guardar el cambio; se restauró el valor anterior. Inténtelo de nuevo.';

  @override
  String get remindersNoneSelected =>
      'Elija al menos un recordatorio: el anticipado o el del día del vencimiento.';

  @override
  String get remindersUpcomingTitle => 'Próximos vencimientos';

  @override
  String get remindersUpcomingLoading => 'Cargando fechas…';

  @override
  String get remindersUpcomingFailed => 'No se pudieron cargar las fechas.';

  @override
  String get remindersUpcomingEmpty => 'Sin fechas disponibles por ahora.';

  @override
  String remindersUpcomingDate(DateTime date) {
    final intl.DateFormat dateDateFormat = intl.DateFormat.yMMMMEEEEd(
      localeName,
    );
    final String dateString = dateDateFormat.format(date);

    return '$dateString';
  }

  @override
  String remindersUpcomingPeriod(DateTime month) {
    final intl.DateFormat monthDateFormat = intl.DateFormat.yMMMM(localeName);
    final String monthString = monthDateFormat.format(month);

    return 'Pago mensual de $monthString';
  }

  @override
  String get remindersMovedWeekend => 'Se recorre por fin de semana';

  @override
  String get remindersMovedHoliday => 'Se recorre por día inhábil';

  @override
  String get remindersSubjectToConfirmation => 'Fechas sujetas a confirmación.';

  @override
  String get cobaltoDayToday => 'Hoy';

  @override
  String get cobaltoDayYesterday => 'Ayer';

  @override
  String get cobaltoMovementIncome => 'Ingreso';

  @override
  String get cobaltoMovementExpense => 'Gasto';

  @override
  String cobaltoMovementIncomeSpoken(String amount) {
    return 'Más $amount';
  }

  @override
  String cobaltoMovementExpenseSpoken(String amount) {
    return 'Menos $amount';
  }

  @override
  String get cobaltoMovementReceipt => 'Con comprobante';

  @override
  String cobaltoStepOf(int step, int total) {
    return 'Paso $step de $total';
  }

  @override
  String cobaltoStepBack(int step) {
    return 'Regresar al paso $step';
  }

  @override
  String get cobaltoStepBackFirst => 'Regresar';

  @override
  String get cobaltoAiBadge => 'IA';

  @override
  String get cobaltoAiBadgeSpoken => 'Llenado con IA';

  @override
  String get cobaltoConfidenceHigh => 'Alta';

  @override
  String get cobaltoConfidenceMedium => 'Media';

  @override
  String get cobaltoConfidenceLow => 'Baja';

  @override
  String get cobaltoConfidenceHighSpoken => 'Confianza alta';

  @override
  String get cobaltoConfidenceMediumSpoken => 'Confianza media';

  @override
  String get cobaltoConfidenceLowSpoken => 'Confianza baja';

  @override
  String get cobaltoNavHome => 'Inicio';

  @override
  String get cobaltoNavMovements => 'Movimientos';

  @override
  String get cobaltoNavCapture => 'Capturar';

  @override
  String get cobaltoNavAnnual => 'Anual';

  @override
  String get cobaltoNavSettings => 'Ajustes';

  @override
  String get cobaltoNavLabel => 'Navegación principal';

  @override
  String get cobaltoCaptureTitle => '¿Qué quieres capturar?';

  @override
  String get cobaltoCaptureExpense => 'Gasto';

  @override
  String get cobaltoCaptureExpenseHint => 'Lo que pagaste para tu actividad';

  @override
  String get cobaltoCaptureIncome => 'Ingreso';

  @override
  String get cobaltoCaptureIncomeHint => 'Lo que cobraste por tu trabajo';

  @override
  String get cobaltoCaptureScan => 'Escanear comprobante';

  @override
  String get cobaltoCaptureScanHint =>
      'Toma foto o sube tu factura y llenamos el formulario';

  @override
  String get cobaltoMovementsEmpty => 'Aún no hay movimientos que mostrar.';

  @override
  String get cobaltoMovementsFilterLabel => 'Filtrar movimientos';

  @override
  String get cobaltoMovementsFilterAll => 'Todos';

  @override
  String get cobaltoMovementsFilterIncomes => 'Ingresos';

  @override
  String get cobaltoMovementsFilterExpenses => 'Gastos';

  @override
  String cobaltoMovementsCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count movimientos',
      one: '1 movimiento',
    );
    return '$_temp0';
  }

  @override
  String cobaltoMovementsSummaryAll(String movements, String incomes) {
    return '$movements · $incomes';
  }

  @override
  String cobaltoMovementsEmptyTitle(String month) {
    return 'Sin movimientos en $month';
  }

  @override
  String get cobaltoMovementsEmptyBody =>
      'Registra un ingreso o un gasto y aquí lo verás, del más reciente al más antiguo.';

  @override
  String get cobaltoMovementsLoading => 'Cargando movimientos…';

  @override
  String get cobaltoMovementsLoadFailed =>
      'No se pudieron cargar los movimientos.';

  @override
  String get cobaltoAnnualEmpty => 'Aún no hay información anual que mostrar.';

  @override
  String get cobaltoSettingsTaxpayer => 'Contribuyente';

  @override
  String get cobaltoHomeHeroLabel => 'A pagar este mes';

  @override
  String get cobaltoHomeHeroIsr => 'ISR';

  @override
  String get cobaltoHomeHeroIva => 'IVA';

  @override
  String get cobaltoHomeQuickIncome => 'Agregar ingreso';

  @override
  String get cobaltoHomeQuickExpense => 'Agregar gasto';

  @override
  String get cobaltoHomeEmptyTitle => 'Aún no tienes movimientos este mes';

  @override
  String get cobaltoHomeEmptyBody =>
      'Captura tu primer ingreso o gasto y aquí verás cuánto pagarías de impuestos.';

  @override
  String get cobaltoHomeInformationalTitle => 'Sin impuesto estimado este mes';

  @override
  String get aiScanAction => 'Escanear factura';

  @override
  String aiScanQuota(int used, int limit) {
    return 'Escaneos: $used/$limit';
  }

  @override
  String get aiScanTakePhoto => 'Tomar foto';

  @override
  String get aiScanChoosePhoto => 'Elegir foto';

  @override
  String get aiScanChooseFile => 'Elegir PDF o XML';

  @override
  String get aiScanPrivacyTitle => 'Aviso de privacidad';

  @override
  String get aiScanPrivacyBody =>
      'Para leer tu documento lo enviamos a Anthropic, un proveedor de inteligencia artificial en Estados Unidos. No lo guardamos en nuestros servidores. El proveedor no lo usa para entrenar modelos y puede conservarlo por un tiempo limitado según sus políticas.';

  @override
  String get aiScanReadPrivacy => 'Leer aviso de privacidad';

  @override
  String get aiScanAccept => 'Aceptar y continuar';

  @override
  String get aiScanCancel => 'Cancelar';

  @override
  String get aiScanProgress => 'Leyendo factura…';

  @override
  String get aiScanReviewPrompt =>
      'Factura leída. Revisa los datos antes de guardar.';

  @override
  String get aiScanOtherForm =>
      'La factura parece corresponder al otro formulario.';

  @override
  String get aiScanUseData => 'Usar datos';

  @override
  String get aiScanUpgrade => 'Mejora tu plan';

  @override
  String get aiScanRetry => 'Reintentar';

  @override
  String get aiScanManualEntry => 'Capturar manualmente';

  @override
  String get aiScanErrorPhotoTooLarge => 'El archivo debe pesar 5 MB o menos';

  @override
  String get aiScanErrorXmlTooLarge => 'El archivo XML debe pesar 1 MB o menos';

  @override
  String get aiScanErrorConsent =>
      'No pudimos guardar tu consentimiento. Intenta de nuevo.';

  @override
  String get aiScanErrorQuota =>
      'No pudimos consultar tus escaneos disponibles. Intenta de nuevo.';

  @override
  String get aiScanErrorConnection =>
      'No pudimos conectar. Revisa tu conexión y reintenta.';

  @override
  String get aiScanErrorUnreadable =>
      'No pudimos leer el documento; intenta con mejor luz o captura manual';

  @override
  String get aiScanErrorUnsupported =>
      'No es un CFDI válido o el archivo no es compatible';

  @override
  String get aiDraftReadFromInvoice => 'Leído de la factura';

  @override
  String aiDraftReviewField(String field) {
    return 'Revisa este dato: $field';
  }

  @override
  String get aiDraftFieldDate => 'fecha';

  @override
  String get aiDraftFieldIssuerRfc => 'RFC del emisor';

  @override
  String get aiDraftFieldIssuerName => 'nombre del emisor';

  @override
  String get aiDraftFieldReceiverRfc => 'RFC del receptor';

  @override
  String get aiDraftFieldReceiverName => 'nombre del receptor';

  @override
  String get aiDraftFieldSubtotal => 'subtotal';

  @override
  String get aiDraftFieldIva => 'IVA';

  @override
  String get aiDraftFieldIsrWithheld => 'ISR retenido';

  @override
  String get aiDraftFieldIvaWithheld => 'IVA retenido';

  @override
  String get aiDraftFieldTotal => 'total';

  @override
  String get aiDraftFieldCfdiUuid => 'UUID del CFDI';

  @override
  String get aiDraftFieldPaymentMethod => 'forma de pago';

  @override
  String get aiScanErrorAlreadyProcessed =>
      'Este documento ya se procesó o se está procesando. Revisa tus movimientos antes de escanearlo de nuevo.';

  @override
  String get aiScanErrorUploadTooLarge => 'El archivo es demasiado grande';

  @override
  String get aiScanErrorQuotaExhausted => 'Agotaste tus escaneos disponibles.';

  @override
  String get aiScanErrorQuotaUpgrade =>
      'Agotaste tus escaneos disponibles. Mejora tu plan.';

  @override
  String aiScanErrorRateLimited(int seconds) {
    return 'Demasiados intentos, espera $seconds segundos';
  }

  @override
  String get aiScanErrorServiceUnavailable =>
      'El servicio no está disponible; puedes capturar manualmente';

  @override
  String get aiScanErrorManualCapture =>
      'No pudimos leer el documento; puedes capturarlo manualmente.';

  @override
  String get aiAdviceAction => '¿Es deducible?';

  @override
  String get aiAdviceProgress => 'Revisando tu gasto…';

  @override
  String get aiAdviceVerdictDeducible => 'Deducible';

  @override
  String get aiAdviceVerdictParcial => 'Parcialmente deducible';

  @override
  String get aiAdviceVerdictNoDeducible => 'No deducible';

  @override
  String get aiAdviceVerdictIncierto => 'No estoy seguro';

  @override
  String get aiAdviceConditions => 'Condiciones';

  @override
  String get aiAdviceMissingFacts =>
      'Captura el monto y la fecha, y elige una categoría o escribe una descripción.';

  @override
  String get aiAdvicePrivacyBody =>
      'Para clasificar tu gasto enviamos la descripción que escribiste a Anthropic, un proveedor de inteligencia artificial en Estados Unidos. No la guardamos en nuestros servidores. El proveedor no la usa para entrenar modelos y puede conservarla por un tiempo limitado según sus políticas.';

  @override
  String get aiAdviceErrorAlreadyProcessed =>
      'Esta consulta ya se procesó. Vuelve a preguntar.';

  @override
  String get aiAdviceErrorQuotaExhausted =>
      'Agotaste tus consultas con IA. Elige una categoría para consultar sin IA.';

  @override
  String get aiAdviceErrorQuotaUpgrade =>
      'Agotaste tus consultas con IA. Mejora tu plan o elige una categoría.';

  @override
  String get aiAdviceErrorInvalid =>
      'Revisa el régimen, la fecha y la categoría del gasto.';

  @override
  String get aiAdviceErrorUnavailable =>
      'El servicio no está disponible. Intenta más tarde.';

  @override
  String get aiAdviceErrorUnexpected =>
      'No pudimos consultar. Intenta de nuevo.';

  @override
  String get aiAdviceClose => 'Cerrar';

  @override
  String aiAdviceLegalBasis(String basis) {
    return 'Fundamento: $basis';
  }

  @override
  String aiAdviceQuota(int used, int limit) {
    return 'Consultas con IA: $used/$limit';
  }

  @override
  String aiAdviceQuotaUsed(int used, int limit) {
    return 'Usaste $used de $limit consultas con IA.';
  }

  @override
  String aiAdviceQuotaResets(String date) {
    return 'Se renuevan el $date.';
  }

  @override
  String get aiAdviceQuotaChooseCategory =>
      'Elige una categoría para consultar sin IA.';

  @override
  String get aiAdviceQuotaUpgrade =>
      'Mejora tu plan o elige una categoría para consultar sin IA.';

  @override
  String get cobaltoMonthIncome => 'Ingresos cobrados (sin IVA)';

  @override
  String get cobaltoMonthExpense => 'Gastos pagados (sin IVA)';

  @override
  String get cobaltoMonthIvaCharged => 'IVA cobrado';

  @override
  String get cobaltoMonthIvaCreditable => 'IVA pagado (acreditable)';

  @override
  String get cobaltoIvaEquationTitle => 'Cómo se calcula tu IVA del mes';

  @override
  String get cobaltoIvaEquationCharged => 'IVA que cobraste';

  @override
  String get cobaltoIvaEquationCreditable => 'IVA que pagaste en gastos';

  @override
  String get cobaltoIvaEquationWithheld => 'IVA que te retuvieron';

  @override
  String get cobaltoIvaEquationExcluded =>
      'IVA ya pagado por retención definitiva';

  @override
  String get cobaltoIvaEquationPayable => 'IVA a pagar';

  @override
  String get cobaltoIvaEquationInFavor => 'IVA a favor';

  @override
  String cobaltoIvaEquationLess(String line) {
    return 'menos $line';
  }

  @override
  String cobaltoIvaEquationEquals(String line) {
    return 'igual a $line';
  }

  @override
  String get cobaltoIvaEquationPayableNote =>
      'Pagas al SAT la diferencia entre el IVA que cobraste y el IVA acreditable que pagaste en tus gastos.';

  @override
  String get cobaltoIvaEquationPayableWithheldNote =>
      'Pagas al SAT el IVA que cobraste menos el que pagaste en tus gastos y el que ya se pagó por retenciones.';

  @override
  String get cobaltoIvaEquationInFavorNote =>
      'Este mes lo que se descuenta es mayor al IVA que cobraste: la diferencia es un saldo a favor.';

  @override
  String get cobaltoClose => 'Cerrar';

  @override
  String get cobaltoBack => 'Regresar';

  @override
  String get cobaltoIncomeFormTitle => 'Agregar ingreso';

  @override
  String get cobaltoIncomeSave => 'Guardar ingreso';

  @override
  String get cobaltoIncomeDataSection => 'Datos del ingreso';

  @override
  String get cobaltoAmountsSection => 'Montos';

  @override
  String get cobaltoExpenseFormTitle => 'Capturar gasto';

  @override
  String get cobaltoExpenseSave => 'Guardar gasto';

  @override
  String get cobaltoExpenseDataSection => 'Datos del gasto';

  @override
  String get cobaltoDeductibleSection => '¿Es deducible?';

  @override
  String get cobaltoExpenseDetailTitle => 'Gasto';

  @override
  String get cobaltoExpensePaid => 'Pagaste';

  @override
  String get cobaltoDeductible => 'Deducible';

  @override
  String get cobaltoNotDeductible => 'No deducible';

  @override
  String get cobaltoDetailEdit => 'Editar';

  @override
  String get cobaltoDetailDelete => 'Eliminar';

  @override
  String get cobaltoDetailSubtotal => 'Subtotal';

  @override
  String get cobaltoDetailIsrWithheld => 'Retención de ISR';

  @override
  String get cobaltoDetailIvaWithheld => 'Retención de IVA';

  @override
  String get cobaltoDetailTotal => 'Total';

  @override
  String get cobaltoDetailCfdi => 'Folio fiscal';

  @override
  String get cobaltoDetailNoCfdi => 'Sin CFDI';

  @override
  String get cobaltoDetailWithCfdi => 'Con CFDI';

  @override
  String get cobaltoDetailFacts => 'Datos';

  @override
  String cobaltoDetailIva(String rate) {
    return 'IVA $rate';
  }

  @override
  String cobaltoEquationPlus(String line) {
    return 'más $line';
  }

  @override
  String get cobaltoEstimateTitle => 'Cómo se calcula';

  @override
  String get cobaltoEstimateIvaTitle => 'IVA del mes';

  @override
  String cobaltoEstimateIvaPeriod(String month) {
    return 'Solo $month';
  }

  @override
  String get cobaltoEstimateTotalLabel => 'Total a pagar';

  @override
  String get cobaltoEstimateBreakdown => 'Ver cálculo paso a paso';

  @override
  String get cobaltoEstimateInputs => 'Tus datos';

  @override
  String cobaltoBreakdownSubtitle(String month, String code) {
    return '$month · Régimen $code';
  }

  @override
  String get cobaltoTaxInputsTitle => 'Tus datos fiscales';

  @override
  String get cobaltoTaxInputsCard => 'Datos que necesita tu estimado';

  @override
  String get cobaltoTaxInputsSave => 'Guardar y recalcular';

  @override
  String get cobaltoOptionsIntro =>
      'Con estas opciones calculamos bien tus impuestos.';

  @override
  String get cobaltoOptionsCard => 'Opciones';

  @override
  String get cobaltoAdviceAsk => 'Preguntar a la IA';

  @override
  String get cobaltoLoginTagline => 'Tus impuestos del mes, claros y a tiempo.';

  @override
  String get cobaltoLoginHeading => 'Entra a tu cuenta';

  @override
  String get cobaltoLoginEncrypted => 'Tu información viaja cifrada';

  @override
  String get cobaltoRegisterTitle => 'Crea tu cuenta';

  @override
  String get cobaltoRegisterCard => 'Tus datos de acceso';

  @override
  String get cobaltoVerifyTitle => 'Confirma tu correo';

  @override
  String get cobaltoOnboardingTitle => 'Alta de contribuyente';

  @override
  String get cobaltoPersonTypeHint =>
      '¿No sabes cuál eres? Revisa tu constancia de situación fiscal: ahí aparece.';

  @override
  String get cobaltoIdentityCard => 'Datos del contribuyente';

  @override
  String get cobaltoRegimesCard => 'Regímenes ante el SAT';

  @override
  String get cobaltoActivityTitle => '¿A qué te dedicas?';

  @override
  String get cobaltoActivityIntro =>
      'Descríbelo con tus palabras y te sugerimos tu actividad ante el SAT, o búscala en el catálogo.';

  @override
  String get cobaltoActivityLabel => 'Tu actividad';

  @override
  String get cobaltoActivityHelp =>
      'Por ejemplo: diseño gráfico para pequeños negocios, desde casa.';

  @override
  String get cobaltoActivityMatchesTitle => 'Sugerencias de la IA';

  @override
  String get cobaltoActivitySkip => 'Omitir por ahora';

  @override
  String get cobaltoActivityIntroCatalog =>
      'Busca tu actividad en el catálogo del SAT. Es opcional.';

  @override
  String get activitySuggest => 'Sugerir con IA';

  @override
  String get activitySuggesting => 'Buscando tu actividad…';

  @override
  String get activitySuggestionsHint =>
      'Elige la que mejor te describa y revísala antes de seguir.';

  @override
  String get activityChosenTitle => 'Tu actividad ante el SAT';

  @override
  String activityCode(String code) {
    return 'Código SAT $code';
  }

  @override
  String get activityLabelField => 'Nombre corto';

  @override
  String get activityLabelHelp =>
      'Así la verás en la app. Máximo 80 caracteres.';

  @override
  String get activityLabelTooLong => 'Usa máximo 80 caracteres.';

  @override
  String get activityBrowse => 'Buscar en el catálogo del SAT';

  @override
  String get activityChooseOther => '¿No es correcto? Elegir otra';

  @override
  String get activityChangeLater => 'Puedes cambiarla después en Ajustes.';

  @override
  String get activityRejected =>
      'Esa actividad ya no está en el catálogo del SAT. Elige otra o sigue sin ella.';

  @override
  String get activityPickerTitle => 'Catálogo de actividades del SAT';

  @override
  String get activityPickerSearch => 'Buscar actividad';

  @override
  String get activityPickerSearchHint =>
      'Por ejemplo: diseño, panadería, consultoría';

  @override
  String get activityPickerClose => 'Cerrar';

  @override
  String get activityPickerMore => 'Ver más';

  @override
  String get activityPickerEmpty =>
      'No encontramos actividades con esa búsqueda. Prueba con otra palabra.';

  @override
  String get activityPickerLoading => 'Cargando actividades…';

  @override
  String activityPickerRateLimited(String wait) {
    return 'Hiciste muchas búsquedas seguidas. Intenta de nuevo en $wait.';
  }

  @override
  String get activityPickerFailed =>
      'No pudimos cargar el catálogo. Intenta de nuevo.';

  @override
  String get activityOffline =>
      'Sin conexión. Revisa tu internet e intenta de nuevo.';

  @override
  String get activityErrorTooShort =>
      'Escribe al menos 3 letras para sugerir tu actividad.';

  @override
  String get activityErrorNoMatch =>
      'No encontramos una actividad con esa descripción. Descríbela de otra forma o búscala en el catálogo.';

  @override
  String get activityErrorInvalid =>
      'Escribe tu actividad en una sola línea, sin símbolos especiales.';

  @override
  String get activityErrorAlreadyProcessed =>
      'Esta solicitud ya se procesó. Vuelve a intentarlo.';

  @override
  String activityErrorRateLimited(String wait) {
    return 'Hiciste muchas solicitudes seguidas. Intenta de nuevo en $wait.';
  }

  @override
  String activityErrorQuota(String wait) {
    return 'Llegaste al límite de consultas con IA. Busca tu actividad en el catálogo o intenta de nuevo en $wait.';
  }

  @override
  String get activityErrorUnavailable =>
      'La sugerencia con IA no está disponible ahora. Busca tu actividad en el catálogo.';

  @override
  String get activityErrorConsentSave =>
      'No pudimos guardar tu aceptación. Intenta de nuevo.';

  @override
  String get activityErrorUnexpected =>
      'No pudimos sugerir tu actividad. Intenta de nuevo.';

  @override
  String activityWaitSeconds(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count segundos',
      one: '1 segundo',
    );
    return '$_temp0';
  }

  @override
  String activityWaitMinutes(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count minutos',
      one: '1 minuto',
    );
    return '$_temp0';
  }

  @override
  String get aiActivityPrivacyBody =>
      'Para sugerir tu actividad enviamos la descripción que escribiste a Anthropic, un proveedor de inteligencia artificial en Estados Unidos. No la guardamos en nuestros servidores. El proveedor no la usa para entrenar modelos y puede conservarla por un tiempo limitado según sus políticas.';

  @override
  String get activitySettingsTitle => 'Actividad';

  @override
  String get activitySettingsNone => 'Sin actividad registrada.';

  @override
  String get activitySettingsChoose => 'Elegir actividad';

  @override
  String get activitySettingsChange => 'Cambiar';

  @override
  String get activitySettingsRemove => 'Quitar';

  @override
  String get activitySettingsSaved => 'Actividad guardada';

  @override
  String get activitySettingsRemoved => 'Actividad quitada';

  @override
  String cobaltoAnnualTitle(String year) {
    return 'Anual $year';
  }

  @override
  String get cobaltoAnnualSubtitle => 'ISR + IVA de cada mes';

  @override
  String get cobaltoAnnualChart =>
      'Gráfica del ISR + IVA estimado de cada mes. El detalle de cada mes está en la lista Por mes.';

  @override
  String get cobaltoAnnualEstimated => 'Estimado';

  @override
  String cobaltoAnnualMonthDue(DateTime date) {
    final intl.DateFormat dateDateFormat = intl.DateFormat.yMMMMd(localeName);
    final String dateString = dateDateFormat.format(date);

    return 'Estimado · vence el $dateString';
  }

  @override
  String get cobaltoAnnualMonthNoFigure => 'Sin estimado';

  @override
  String get cobaltoAnnualYearTaxes => 'Impuestos del año';

  @override
  String get cobaltoAnnualYearTaxesNote =>
      'Suma de tus estimados mensuales. No es la declaración anual.';

  @override
  String get cobaltoAnnualMonths => 'Por mes';

  @override
  String cobaltoAnnualDeclarationBody(String year) {
    return 'La preparamos con tus movimientos de $year.';
  }

  @override
  String get cobaltoAnnualDeclarationChip => 'Se presenta en abril';

  @override
  String cobaltoAnnualDetailTitle(String year) {
    return 'Declaración anual $year';
  }

  @override
  String get cobaltoAnnualLinesTitle => 'Paso a paso';

  @override
  String get cobaltoFiledPaymentsTitle => 'Pagos presentados';

  @override
  String cobaltoFiledPaymentsSubtitle(String year, String code) {
    return 'ISR mensual $year · régimen $code';
  }

  @override
  String cobaltoDeductionsSubtitle(String year) {
    return '$year · bajan tu ISR anual';
  }

  @override
  String get cobaltoDeductionFormCard => 'Datos de la deducción';

  @override
  String get cobaltoDeductionSave => 'Guardar deducción';

  @override
  String cobaltoSalarySubtitle(String year) {
    return '$year · si también recibiste sueldo';
  }

  @override
  String get cobaltoSalaryList => 'Tus constancias';

  @override
  String cobaltoSettingsAccountLabel(String name, String email) {
    return 'Mi cuenta: $name, $email';
  }

  @override
  String get cobaltoSettingsTaxpayers => 'Contribuyentes';

  @override
  String get cobaltoSettingsActive => 'Activo';

  @override
  String get cobaltoSettingsNoRegime => 'Sin régimen vigente';

  @override
  String get cobaltoSettingsArchived => 'Archivado';

  @override
  String get cobaltoSettingsAccountSection => 'Cuenta';

  @override
  String get cobaltoSettingsPlan => 'Plan';

  @override
  String get cobaltoPlanTrial => 'Prueba gratuita';

  @override
  String get cobaltoPlanPro => 'Suscripción activa';

  @override
  String get cobaltoPlanComp => 'Acceso otorgado';

  @override
  String get cobaltoPlanReadOnly => 'Solo consulta: tu prueba terminó';

  @override
  String get cobaltoSettingsRemindersHint =>
      'Avisos antes de tus fechas de pago';

  @override
  String get cobaltoSettingsAi => 'Asistente con IA';

  @override
  String cobaltoSettingsAiQuota(int used, int limit) {
    return 'Usaste $used de $limit escaneos';
  }

  @override
  String get cobaltoSettingsPrivacy => 'Aviso de privacidad';

  @override
  String get cobaltoDiscardChangesTitle => '¿Descartar los cambios?';

  @override
  String get cobaltoProfileDataCard => 'Tus datos';

  @override
  String get cobaltoProfileSecurityCard => 'Seguridad y datos';

  @override
  String get cobaltoTaxpayerTabs => 'Elige contribuyente';

  @override
  String get cobaltoRemindersHow => 'Cómo y cuándo te avisamos';

  @override
  String cobaltoPlanTrialDays(int days) {
    String _temp0 = intl.Intl.pluralLogic(
      days,
      locale: localeName,
      other: 'Prueba gratuita · quedan $days días',
      one: 'Prueba gratuita · queda 1 día',
    );
    return '$_temp0';
  }

  @override
  String get adviceFundamentoTitle => 'Fundamento';

  @override
  String adviceCitationTitle(String document, String reference) {
    return '$document · $reference';
  }

  @override
  String adviceCitationAnnex(String number) {
    return 'RMF Anexo $number';
  }

  @override
  String get adviceCitationShowText => 'Ver texto';

  @override
  String get adviceCitationHideText => 'Ocultar texto';

  @override
  String get adviceCitationOfficialSource => 'Ver en fuente oficial';

  @override
  String get adviceCitationOpenFailed =>
      'No pudimos abrir la fuente oficial. Intenta más tarde.';

  @override
  String adviceCitationPublished(DateTime date) {
    final intl.DateFormat dateDateFormat = intl.DateFormat.yMMMMd(localeName);
    final String dateString = dateDateFormat.format(date);

    return 'Publicación oficial: $dateString';
  }

  @override
  String adviceCorpusStamp(String year, String version) {
    return 'Textos legales del ejercicio $year · versión $version';
  }

  @override
  String adviceCorpusVersion(String version) {
    return 'Versión del fundamento: $version';
  }

  @override
  String get adviceActivityRelated =>
      'Este gasto parece relacionado con tu actividad.';

  @override
  String get adviceActivityUnrelated =>
      'Este gasto no parece relacionado con tu actividad.';

  @override
  String get adviceActivityUnclear =>
      'No está claro si este gasto se relaciona con tu actividad.';

  @override
  String get plansHeadline => 'Tus impuestos claros, todo el año';

  @override
  String get plansIntroTrial =>
      'Al terminar la prueba puedes consultar tu información, pero registrar movimientos requiere un plan.';

  @override
  String get plansIntroReadOnly =>
      'Tu información sigue disponible para consulta; registrar movimientos requiere un plan.';

  @override
  String get plansIntroActive =>
      'Tu plan está activo. Para cambiarlo o cancelarlo, usa la tienda donde lo compraste.';

  @override
  String plansChipTrialDays(int days) {
    String _temp0 = intl.Intl.pluralLogic(
      days,
      locale: localeName,
      other: 'Prueba gratuita: quedan $days días',
      one: 'Prueba gratuita: queda 1 día',
    );
    return '$_temp0';
  }

  @override
  String get plansChipTrialEnded => 'Tu prueba terminó';

  @override
  String get plansGroupLabel => 'Plan';

  @override
  String get planNameWeekly => 'Semanal';

  @override
  String get planNameMonthly => 'Mensual';

  @override
  String get planNameYearly => 'Anual';

  @override
  String planPerWeek(String currency) {
    return '$currency a la semana';
  }

  @override
  String planPerMonth(String currency) {
    return '$currency al mes';
  }

  @override
  String planPerYear(String currency) {
    return '$currency al año';
  }

  @override
  String get planNoteCancelAnytime => 'Cancela cuando quieras';

  @override
  String planNoteMonthlyEquivalent(String price) {
    return 'Equivale a $price al mes';
  }

  @override
  String planSavings(int percent) {
    return 'Ahorra $percent %';
  }

  @override
  String get plansPerksTitle => 'Incluye';

  @override
  String get plansPerkRecordsTitle => 'Ingresos y gastos ilimitados,';

  @override
  String get plansPerkRecordsBody => 'sin el tope de la prueba.';

  @override
  String get plansPerkEstimateTitle => 'Estimado mensual de ISR e IVA';

  @override
  String get plansPerkEstimateBody => 'con la fecha límite de pago.';

  @override
  String get plansPerkAiTitle => 'Captura con IA:';

  @override
  String get plansPerkAiBody =>
      '300 escaneos y 300 consultas de “¿Es deducible?” al mes.';

  @override
  String get plansPerkRemindersTitle => 'Recordatorios';

  @override
  String get plansPerkRemindersBody => 'antes de cada fecha de pago.';

  @override
  String get plansSubscribe => 'Suscribirme';

  @override
  String get plansRestore => 'Restaurar compras';

  @override
  String get plansPeriodWeek => 'semana';

  @override
  String get plansPeriodMonth => 'mes';

  @override
  String get plansPeriodYear => 'año';

  @override
  String plansLegalAppStore(String price, String period) {
    return 'Se cobra $price a tu cuenta de Apple al confirmar la compra. La suscripción se renueva automáticamente cada $period por $price, salvo que la canceles al menos 24 horas antes de que termine el periodo actual. Adminístrala o cancélala en Ajustes > Apple ID > Suscripciones.';
  }

  @override
  String plansLegalPlayStore(String price, String period) {
    return 'Se cobra $price a tu cuenta de Google Play. La suscripción se renueva automáticamente cada $period por $price hasta que la canceles. Puedes cancelarla en cualquier momento en Google Play > Pagos y suscripciones; conservas el acceso hasta el fin del periodo pagado.';
  }

  @override
  String get plansTerms => 'Términos y condiciones';

  @override
  String get plansPrivacy => 'Aviso de privacidad';

  @override
  String get plansLoading => 'Cargando planes';

  @override
  String get plansOffline =>
      'Sin conexión. Revisa tu internet e intenta de nuevo.';

  @override
  String get plansLoadFailed => 'No pudimos cargar los planes de la tienda.';

  @override
  String get plansRetry => 'Reintentar';

  @override
  String get plansEmpty =>
      'Por ahora la tienda no tiene planes disponibles. Intenta más tarde.';

  @override
  String get plansPurchaseCancelled =>
      'Compra cancelada. No se hizo ningún cargo.';

  @override
  String get plansPurchasePending =>
      'Tu compra está pendiente de aprobación en la tienda. Cuando la confirme, activaremos tu plan.';

  @override
  String get plansPurchaseFailedNetwork =>
      'No pudimos conectar con la tienda. Revisa tu internet e intenta de nuevo.';

  @override
  String get plansPurchaseNotAllowed =>
      'Las compras están desactivadas en este dispositivo.';

  @override
  String get plansStoreUnavailable =>
      'Las compras no están disponibles en esta versión de la app.';

  @override
  String get plansPurchaseFailed =>
      'La tienda no pudo completar la operación. Intenta de nuevo.';

  @override
  String get plansActivated => '¡Listo! Tu plan está activo.';

  @override
  String get plansBusy => 'Procesando';

  @override
  String get plansSyncFailed =>
      'La tienda confirmó tu compra, pero no pudimos activarla todavía. Reintenta en un momento.';

  @override
  String get plansRestored => 'Restauramos tu plan.';

  @override
  String get plansNothingToRestore =>
      'No encontramos una suscripción activa para restaurar en esta cuenta de la tienda.';

  @override
  String get cobaltoSettingsManage => 'Administrar suscripción';

  @override
  String get cobaltoSettingsManageHint =>
      'Eliminar tu cuenta no cancela tu suscripción.';

  @override
  String get cobaltoSettingsManageFailed =>
      'No pudimos abrir la tienda. Intenta de nuevo.';

  @override
  String get billingIssueBanner =>
      'Hubo un problema con el pago de tu plan. Actualiza tu método de pago en la tienda para no perder el acceso.';

  @override
  String get registerTrialNote => 'Prueba gratis 7 días. Sin tarjeta.';

  @override
  String get plansLegalFailed =>
      'No pudimos cargar los términos y el aviso de privacidad. Reintenta para poder suscribirte.';
}

/// The translations for Spanish Castilian, as used in Mexico (`es_MX`).
class AppLocalizationsEsMx extends AppLocalizationsEs {
  AppLocalizationsEsMx() : super('es_MX');
}

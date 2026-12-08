import 'package:flutter/material.dart';

import '../../../core/api/api_client.dart';

import '../../../core/theme/eunora_typography.dart';

abstract final class EunoraAccountColors {
  static const purple = Color(0xFF8A78C7);
  static const purpleBorder = Color(0xFFC8BFFF);
  static const purpleSurface = Color(0xFFF7F5FF);
  static const teal = Color(0xFF176B66);
  static const tealButton = Color(0xFF58B9A9);
  static const tealBorder = Color(0xFF9ADAC8);
  static const tealSurface = Color(0xFFF0FBF8);
  static const title = Color(0xFF26385A);
  static const secondary = Color(0xFF7C879A);
  static const border = Color(0xFFD7DEE8);
}

abstract final class EunoraAccountAssets {
  static const background =
      'assets/images/backgrounds/06_botanical_background_onboarding.png';
  static const back = 'assets/icons/actions/back.png';
  static const root = 'assets/';
}

class EunoraAccountBackdrop extends StatelessWidget {
  const EunoraAccountBackdrop({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      body: Stack(
        fit: StackFit.expand,
        children: [
          Image.asset(
            EunoraAccountAssets.background,
            fit: BoxFit.cover,
            alignment: Alignment.center,
            filterQuality: FilterQuality.high,
          ),
          SafeArea(child: child),
        ],
      ),
    );
  }
}

class EunoraAccountBackButton extends StatelessWidget {
  const EunoraAccountBackButton({super.key, this.onPressed});

  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 44,
      height: 44,
      child: IconButton(
        key: const Key('account-back'),
        onPressed: onPressed ?? () => Navigator.maybePop(context),
        padding: const EdgeInsets.all(11),
        icon: Image.asset(
          EunoraAccountAssets.back,
          width: 22,
          height: 22,
          fit: BoxFit.contain,
        ),
      ),
    );
  }
}

class EunoraAccountPrimaryButton extends StatelessWidget {
  const EunoraAccountPrimaryButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.backgroundColor = EunoraAccountColors.purple,
    this.buttonKey,
  });

  final String label;
  final VoidCallback? onPressed;
  final Color backgroundColor;
  final Key? buttonKey;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      height: 48,
      child: ElevatedButton(
        key: buttonKey,
        onPressed: onPressed,
        style: ElevatedButton.styleFrom(
          elevation: 0,
          backgroundColor: backgroundColor,
          foregroundColor: Colors.white,
          disabledBackgroundColor: backgroundColor.withValues(alpha: 0.55),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
          ),
          textStyle: EunoraTypography.sectionTitleStyle,
        ),
        child: Text(label),
      ),
    );
  }
}

class EunoraAccountField extends StatelessWidget {
  const EunoraAccountField({
    super.key,
    required this.controller,
    required this.hint,
    required this.iconPath,
    this.fieldKey,
    this.keyboardType,
    this.textInputAction,
    this.obscureText = false,
    this.suffix,
    this.onSubmitted,
    this.enabled = true,
    this.autofillHints,
  });

  final TextEditingController controller;
  final String hint;
  final String iconPath;
  final Key? fieldKey;
  final TextInputType? keyboardType;
  final TextInputAction? textInputAction;
  final bool obscureText;
  final Widget? suffix;
  final ValueChanged<String>? onSubmitted;
  final bool enabled;
  final Iterable<String>? autofillHints;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 50,
      child: TextField(
        key: fieldKey,
        controller: controller,
        enabled: enabled,
        autofillHints: autofillHints,
        keyboardType: keyboardType,
        textInputAction: textInputAction,
        obscureText: obscureText,
        onSubmitted: onSubmitted,
        style: EunoraTypography.bodyStyle.copyWith(
          color: EunoraAccountColors.title,
        ),
        decoration: InputDecoration(
          hintText: hint,
          hintStyle: EunoraTypography.bodyStyle.copyWith(
            color: EunoraAccountColors.secondary,
          ),
          filled: true,
          fillColor: Colors.white.withValues(alpha: 0.92),
          contentPadding: const EdgeInsets.symmetric(vertical: 14),
          prefixIcon: Padding(
            padding: const EdgeInsets.fromLTRB(15, 13, 12, 13),
            child: Image.asset(
              iconPath,
              width: 22,
              height: 22,
              fit: BoxFit.contain,
              color: EunoraAccountColors.secondary,
              colorBlendMode: BlendMode.srcIn,
              filterQuality: FilterQuality.high,
            ),
          ),
          prefixIconConstraints: const BoxConstraints(minWidth: 50),
          suffixIcon: suffix,
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: const BorderSide(color: EunoraAccountColors.border),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: const BorderSide(
              color: EunoraAccountColors.purple,
              width: 1.2,
            ),
          ),
        ),
      ),
    );
  }
}

class EunoraPasswordEye extends StatelessWidget {
  const EunoraPasswordEye({super.key, required this.onPressed, this.eyeKey});

  final VoidCallback? onPressed;
  final Key? eyeKey;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      key: eyeKey,
      onPressed: onPressed,
      padding: const EdgeInsets.all(12),
      icon: Image.asset(
        'assets/icons/features/eye.png',
        width: 23,
        height: 16,
        color: EunoraAccountColors.secondary,
        colorBlendMode: BlendMode.srcIn,
        filterQuality: FilterQuality.high,
      ),
    );
  }
}

Future<void> showEunoraAccountInformation(
  BuildContext context, {
  required String title,
  required List<String> paragraphs,
}) => showDialog<void>(
  context: context,
  builder: (dialogContext) => AlertDialog(
    backgroundColor: const Color(0xFFF9FBFA),
    surfaceTintColor: Colors.transparent,
    insetPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 28),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
    titlePadding: const EdgeInsets.fromLTRB(22, 20, 18, 8),
    contentPadding: const EdgeInsets.fromLTRB(22, 8, 22, 2),
    title: Row(
      children: [
        Container(
          width: 38,
          height: 38,
          decoration: const BoxDecoration(
            color: EunoraAccountColors.tealSurface,
            shape: BoxShape.circle,
          ),
          child: const Icon(
            Icons.shield_outlined,
            color: EunoraAccountColors.teal,
            size: 21,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            title,
            style: EunoraTypography.pageTitleStyle.copyWith(
              color: EunoraAccountColors.title,
            ),
          ),
        ),
      ],
    ),
    content: DecoratedBox(
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.72),
        borderRadius: BorderRadius.circular(14),
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: 520,
          maxHeight: MediaQuery.sizeOf(context).height * 0.68,
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 4),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final paragraph in paragraphs)
                Padding(
                  padding: const EdgeInsets.only(bottom: 14),
                  child: Text(
                    paragraph,
                    textAlign: TextAlign.left,
                    style: EunoraTypography.bodyStyle.copyWith(
                      color: EunoraAccountColors.title,
                      height: 1.45,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(dialogContext),
        style: TextButton.styleFrom(
          foregroundColor: EunoraAccountColors.teal,
          textStyle: EunoraTypography.sectionTitleStyle,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        ),
        child: const Text('Entendido'),
      ),
    ],
  ),
);

Future<void> showEunoraPrivacyInformation(BuildContext context) =>
    showEunoraAccountInformation(
      context,
      title: 'Política de privacidad',
      paragraphs: const [
        'Qué es esta política. Explica qué información puede tratar Eunora, para qué se usa, qué controles tienes y qué información puede permanecer solo en tu teléfono. Se aplica al crear una cuenta, iniciar sesión y usar las funciones conectadas.',
        'Responsable y contacto. Eunora es responsable de las decisiones sobre el tratamiento de los datos que solicita. Para consultar, corregir o eliminar información, utiliza el canal de privacidad y soporte disponible desde Perfil; allí se indicará el medio vigente para recibir tu solicitud.',
        'Datos de cuenta. Podemos tratar tu nombre o apodo, correo, identificador de cuenta y, si eliges Google, el identificador y correo verificado que entrega Google. La contraseña se procesa de forma protegida y no se guarda en texto claro.',
        'Datos que eliges registrar. Eunora puede guardar objetivos, hábitos, tareas, actividades, sesiones de enfoque, pausas, mensajes, preferencias y respuestas de bienestar. Algunos títulos, notas y etiquetas pueden permanecer solo en el dispositivo y no son un respaldo automático.',
        'Uso de aplicaciones y bienestar. Si lo autorizas, Eunora puede recibir categorías, tiempos y aperturas agregadas de uso de aplicaciones, además de registros de ánimo, energía y bienestar. No se necesitan estos datos para crear una cuenta y el permiso de Android es independiente del consentimiento de procesamiento.',
        'Finalidades y base. Usamos los datos para iniciar sesión, prestar y sincronizar las funciones que pidas, mostrar agenda y objetivos, calcular resúmenes, adaptar sugerencias, enviar recordatorios activados, proteger el servicio y responder solicitudes. El tratamiento se basa en tu consentimiento, en la prestación de la función solicitada y, cuando corresponda, en obligaciones legales o de seguridad.',
        'Consentimientos y elecciones. Puedes aceptar o rechazar por separado el procesamiento de uso, bienestar, sugerencias, notificaciones y otras opciones disponibles. Retirar un consentimiento detiene el uso futuro correspondiente; puede impedir una función, pero no borra automáticamente información que ya fue registrada.',
        'Proveedores y transferencias. Para operar Eunora pueden intervenir servicios de autenticación, correo, alojamiento, base de datos, notificaciones y otras herramientas técnicas, incluso fuera de Chile. Solo reciben la información necesaria para cumplir su función y se aplican medidas contractuales y técnicas razonables.',
        'Datos técnicos. Podemos registrar información mínima para seguridad, diagnóstico y funcionamiento, como versión de la aplicación, sistema operativo, identificadores técnicos y registros de errores. No usamos estos datos para crear un perfil publicitario ni vendemos información personal.',
        'Conservación y seguridad. Conservamos cada categoría durante el tiempo necesario para la finalidad informada, mientras mantengas la cuenta o exista una obligación legal. Aplicamos controles de acceso, cifrado cuando corresponde, copias y medidas de prevención; ningún sistema conectado puede garantizar riesgo cero.',
        'Tus derechos. Puedes solicitar información, acceso o copia, corrección, actualización, eliminación, oposición, retiro de consentimiento y, cuando corresponda, portabilidad. Desde Perfil puedes exportar tus datos, revisar tus decisiones de privacidad o eliminar tu perfil.',
        'Incidentes, reclamos y cambios. Si ocurre un incidente relevante, se activará el procedimiento interno, se contendrá y documentará el evento y se realizarán las comunicaciones que exija la normativa aplicable. Si no estás conforme, puedes solicitar revisión por el canal de soporte y ejercer los reclamos ante la autoridad competente. Si cambia esta política, mostraremos una nueva versión y pediremos revisar las decisiones que lo requieran.',
        'Decisiones automatizadas. Las sugerencias y resúmenes de Eunora son orientativos; no producen por sí solos decisiones legales, financieras, laborales, académicas o de acceso a servicios.',
        'Menores y salud. Eunora no es un servicio de emergencia ni entrega diagnóstico o tratamiento. Si eres menor de edad, usa la aplicación solo con la autorización y supervisión que corresponda según tu situación y la normativa aplicable.',
      ],
    );

Future<void> showEunoraTermsInformation(BuildContext context) =>
    showEunoraAccountInformation(
      context,
      title: 'Términos de uso',
      paragraphs: const [
        'Qué ofrece Eunora. Eunora es una herramienta de bienestar digital para organizar actividades, objetivos y hábitos, observar tu relación con el tiempo y ofrecer pausas o sugerencias. Tú decides si las usas y qué acciones realizar.',
        'No es atención médica. Las sugerencias, ejercicios, resúmenes y orientaciones son informativos y no sustituyen diagnóstico, tratamiento, terapia, atención de urgencia ni consejo profesional. Si existe una emergencia o riesgo para tu salud, contacta a los servicios correspondientes.',
        'Cuenta y acceso. Debes entregar información veraz, mantener tus credenciales bajo control y no compartir tu cuenta. En cuentas tradicionales, la recuperación depende del correo verificado y de las funciones disponibles. En cuentas de Google debes usar el acceso de Google. Un perfil sin cuenta puede no recuperarse si pierdes su credencial del dispositivo.',
        'Uso permitido. No debes intentar acceder a cuentas ajenas, alterar el servicio, interferir con sus medidas de seguridad, automatizar abusos, subir contenido ilegal o utilizar Eunora para tomar decisiones médicas, laborales, académicas o financieras sobre otra persona.',
        'Contenido personal. Conservas los derechos sobre tus textos y registros. Nos concedes solo los permisos técnicos necesarios para almacenar, sincronizar y mostrar el contenido dentro de las funciones que solicites. Parte del contenido puede permanecer únicamente en el teléfono y no constituye un respaldo completo.',
        'Disponibilidad y terceros. Eunora puede requerir conexión, permisos del teléfono y servicios de terceros como autenticación, correo, alojamiento y notificaciones. Puede haber interrupciones, mantenimiento, cambios de compatibilidad o retrasos. No prometemos que cada aviso llegue ni que el servicio esté disponible sin interrupciones.',
        'Notificaciones y permisos. Las notificaciones, captura de uso y demás permisos se activan solo según tus elecciones y las capacidades de Android. Puedes desactivarlos desde Eunora o desde el sistema; hacerlo puede limitar algunas funciones.',
        'Privacidad y seguridad. Debes usar Eunora respetando la privacidad de otras personas y no ingresar datos de terceros sin autorización. No intentes acceder a cuentas ajenas, vulnerar sistemas ni evadir controles de seguridad.',
        'Cambios y cierre. Podemos actualizar funciones, textos o estos términos. Informaremos los cambios relevantes y, cuando corresponda, pediremos una nueva aceptación. Puedes dejar de usar Eunora, cerrar sesión o solicitar la eliminación de tu perfil según las opciones disponibles.',
        'Soporte y responsabilidad. Puedes revisar tus datos, permisos y decisiones desde las opciones disponibles en Perfil. En la medida permitida por la ley, Eunora no garantiza resultados personales ni responde por decisiones tomadas exclusivamente a partir de una sugerencia orientativa.',
      ],
    );

Future<bool> confirmEunoraAccountSwitch(
  BuildContext context,
  AnonymousSessions sessions,
) async {
  if (sessions.accountEmail != null) return true;
  final current = await sessions.localProfileId();
  if (!context.mounted) return false;
  if (current == null) return true;
  return await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('¿Cambiar a tu cuenta?'),
          content: const Text(
            'Este perfil anónimo no se combinará con la cuenta. Para conservar su acceso, crea una cuenta vinculada a él antes de cambiar. Los envíos pendientes de este perfil se detendrán al completar el cambio.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Cambiar de cuenta'),
            ),
          ],
        ),
      ) ??
      false;
}

Future<bool> confirmEunoraGooglePrivacy(BuildContext context) async =>
    await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Privacidad y acceso con Google'),
        scrollable: true,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Eunora usa tu correo verificado y el identificador de Google para identificar tu cuenta. '
              'Al registrarte, guarda tu apodo local si vinculas un perfil anónimo, o tu nombre de Google. '
              'Si ya tienes una cuenta, conserva su nombre guardado. '
              'Esto no activa captura de uso, entrenamiento ni avisos sin sus permisos y consentimientos. '
              'Los títulos y notas privados permanecen en el dispositivo.',
              style: EunoraTypography.bodyStyle,
            ),
            TextButton(
              onPressed: () => showEunoraPrivacyInformation(dialogContext),
              child: const Text('Política de privacidad'),
            ),
            TextButton(
              onPressed: () => showEunoraTermsInformation(dialogContext),
              child: const Text('Términos de uso'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Aceptar y continuar'),
          ),
        ],
      ),
    ) ??
    false;

Future<bool> showEunoraGoogleSessionDialog(
  BuildContext context, {
  required bool simulated,
}) async {
  final shouldContinue = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (dialogContext) => AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      title: Text(
        'Sesión iniciada',
        textAlign: TextAlign.center,
        style: EunoraTypography.pageTitleStyle.copyWith(
          color: EunoraAccountColors.title,

          fontWeight: FontWeight.w700,
        ),
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 48,
            height: 48,
            padding: const EdgeInsets.all(10),
            decoration: const BoxDecoration(
              color: Color(0xFFF5F6F9),
              shape: BoxShape.circle,
            ),
            child: Image.asset(
              'assets/icons/external/google.png',
              fit: BoxFit.contain,
              filterQuality: FilterQuality.high,
            ),
          ),
          const SizedBox(height: 14),
          Text(
            simulated
                ? 'El inicio con Google se completó de forma simulada. '
                      'Este mismo botón quedará conectado al backend más adelante.'
                : 'Tu cuenta de Google se vinculó correctamente con Eunora.',
            textAlign: TextAlign.center,
            style: EunoraTypography.secondaryStyle.copyWith(
              color: EunoraAccountColors.secondary,
            ),
          ),
        ],
      ),
      actionsAlignment: MainAxisAlignment.center,
      actions: [
        SizedBox(
          width: 150,
          child: ElevatedButton(
            key: const Key('google-session-continue'),
            onPressed: () => Navigator.pop(dialogContext, true),
            style: ElevatedButton.styleFrom(
              elevation: 0,
              backgroundColor: EunoraAccountColors.purple,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
            child: const Text('Continuar'),
          ),
        ),
      ],
    ),
  );
  return shouldContinue ?? false;
}

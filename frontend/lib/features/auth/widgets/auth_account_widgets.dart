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
    insetPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 28),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
    titlePadding: const EdgeInsets.fromLTRB(22, 22, 22, 8),
    contentPadding: const EdgeInsets.fromLTRB(22, 8, 22, 4),
    title: Text(
      title,
      style: EunoraTypography.pageTitleStyle.copyWith(
        color: EunoraAccountColors.title,
      ),
    ),
    content: ConstrainedBox(
      constraints: BoxConstraints(
        maxWidth: 520,
        maxHeight: MediaQuery.sizeOf(context).height * 0.68,
      ),
      child: SingleChildScrollView(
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
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(dialogContext),
        style: TextButton.styleFrom(
          foregroundColor: EunoraAccountColors.teal,
          textStyle: EunoraTypography.sectionTitleStyle,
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
        'Responsable y contacto. El responsable del tratamiento es el equipo que opera Eunora. Antes de publicar la aplicación debe incorporarse aquí su razón social, domicilio, país y un correo de privacidad o soporte que funcione para solicitudes y reclamos.',
        'Datos de cuenta. Podemos tratar tu nombre o apodo, correo, identificador de cuenta y, si eliges Google, el identificador y correo verificado que entrega Google. La contraseña se procesa de forma protegida y no se guarda en texto claro.',
        'Datos que eliges registrar. Eunora puede guardar objetivos, hábitos, tareas, actividades, sesiones de enfoque, pausas, mensajes, preferencias y respuestas de bienestar. Algunos títulos, notas y etiquetas pueden permanecer solo en el dispositivo y no son un respaldo automático.',
        'Uso de aplicaciones y bienestar. Si lo autorizas, Eunora puede recibir categorías, tiempos y aperturas agregadas de uso de aplicaciones, además de registros de ánimo, energía y bienestar. No se necesitan estos datos para crear una cuenta y el permiso de Android es independiente del consentimiento de procesamiento.',
        'Finalidades. Usamos estos datos para iniciar sesión, sincronizar tu progreso cuando corresponda, mostrar agenda y objetivos, calcular resúmenes, adaptar sugerencias, enviar recordatorios que actives, proteger el servicio y atender solicitudes. No usamos una autorización del teléfono como permiso general para cualquier otra finalidad.',
        'Consentimientos y elecciones. Puedes aceptar o rechazar por separado el procesamiento de uso, bienestar, sugerencias, notificaciones y otras opciones disponibles. Retirar un consentimiento detiene el uso futuro correspondiente; puede impedir una función, pero no borra automáticamente información que ya fue registrada.',
        'Proveedores. Para operar Eunora pueden intervenir proveedores de autenticación, correo, alojamiento, base de datos, notificaciones y servicios técnicos. Antes de publicar deben identificarse los proveedores concretos, sus funciones, ubicación y las garantías aplicables a transferencias internacionales.',
        'Conservación y seguridad. Conservamos cada categoría solo durante el tiempo necesario para la finalidad informada o mientras exista una obligación legal. Aplicamos controles de acceso, cifrado cuando corresponde, copias y medidas de prevención; ningún sistema conectado puede garantizar riesgo cero.',
        'Tus derechos. Puedes solicitar información, acceso o copia, corrección, actualización, eliminación, oposición, retiro de consentimiento y, cuando corresponda, portabilidad. Desde Perfil puedes exportar o eliminar el perfil. Para solicitudes que no estén disponibles en pantalla, usa el canal de privacidad que debe publicarse junto con esta política.',
        'Incidentes y cambios. Si ocurre un incidente relevante, se activará el procedimiento interno y se realizarán las comunicaciones que exija la normativa aplicable. Si cambia esta política, mostraremos una nueva versión y te pediremos revisar nuevamente las decisiones que lo requieran.',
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
        'Cambios y cierre. Podemos actualizar funciones, textos o estos términos. Informaremos los cambios relevantes y, cuando corresponda, pediremos una nueva aceptación. Puedes dejar de usar Eunora, cerrar sesión o solicitar la eliminación de tu perfil según las opciones disponibles.',
        'Soporte y responsabilidad. Para consultas, errores, seguridad o ejercicio de derechos utiliza el canal de contacto publicado por el equipo de Eunora. En la medida permitida por la ley, Eunora no garantiza resultados personales ni responde por decisiones tomadas exclusivamente a partir de una sugerencia orientativa.',
        'Ley aplicable. Estos términos deben completarse con la identidad legal del proveedor, domicilio, reglas de consumo aplicables, procedimiento de reclamos y ley o tribunal competente antes de publicarse para usuarios en Chile.',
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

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
        content: const Text(
          'Eunora usa tu correo verificado y el identificador de Google para recuperar tu cuenta. '
          'Al registrarte, guarda tu apodo local si vinculas un perfil anónimo, o tu nombre de Google. '
          'Si ya tienes una cuenta, conserva su nombre guardado. '
          'Esto no activa captura de uso, entrenamiento ni avisos sin sus permisos y consentimientos. '
          'Los títulos y notas privados permanecen en el dispositivo.',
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

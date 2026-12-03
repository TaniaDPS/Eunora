import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../../../core/api/api_client.dart';
import '../../../core/theme/eunora_typography.dart';
import '../domain/auth_account_models.dart';
import '../widgets/auth_account_widgets.dart';
import 'email_code_page.dart';

class EunoraOnboardingCreateAccountPage extends StatefulWidget {
  const EunoraOnboardingCreateAccountPage({
    super.key,
    this.onBack,
    required this.onFinished,
    required this.onSignIn,
    required this.onAnonymous,
    this.onGoogleSignIn,
    this.onRegister,
    this.emailSessions,
    this.beforeEmailVerification,
    this.initialDisplayName,
  });

  final String? initialDisplayName;
  final AnonymousSessions? emailSessions;
  final Future<void> Function()? beforeEmailVerification;
  final VoidCallback? onBack;
  final ValueChanged<EunoraOnboardingAccountResult> onFinished;
  final VoidCallback onSignIn;
  final VoidCallback onAnonymous;
  final EunoraGoogleSignInHandler? onGoogleSignIn;
  final Future<void> Function(String name, String email, String password)?
  onRegister;

  @override
  State<EunoraOnboardingCreateAccountPage> createState() =>
      _EunoraOnboardingCreateAccountPageState();
}

class _EunoraOnboardingCreateAccountPageState
    extends State<EunoraOnboardingCreateAccountPage> {
  late final _nameController = TextEditingController(
    text: widget.initialDisplayName,
  );
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmController = TextEditingController();

  late final TapGestureRecognizer _privacyLink = TapGestureRecognizer()
    ..onTap = () {
      if (!_busy) showEunoraPrivacyInformation(context);
    };
  late final TapGestureRecognizer _termsLink = TapGestureRecognizer()
    ..onTap = () {
      if (!_busy) showEunoraTermsInformation(context);
    };

  bool _acceptedTerms = false;
  bool _busy = false;
  bool _showPassword = false;
  bool _showConfirmation = false;
  String? _error;

  bool get _showGoogle =>
      widget.onGoogleSignIn != null || widget.onRegister == null;

  @override
  void dispose() {
    _privacyLink.dispose();
    _termsLink.dispose();
    _nameController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    _confirmController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy) return;
    FocusScope.of(context).unfocus();
    final name = _nameController.text.trim();
    final email = _emailController.text.trim();
    final password = _passwordController.text;
    final confirmation = _confirmController.text;

    String? validationError;
    if (name.isEmpty ||
        email.isEmpty ||
        password.isEmpty ||
        confirmation.isEmpty) {
      validationError = 'Completa todos los campos para continuar.';
    } else if (name.length > 40) {
      validationError = 'El nombre debe tener hasta 40 caracteres.';
    } else if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email)) {
      validationError = 'Ingresa un correo electrónico válido.';
    } else if (password.length < 8 || password.length > 24) {
      validationError = 'La contraseña debe tener entre 8 y 24 caracteres.';
    } else if (password != confirmation) {
      validationError = 'Las contraseñas no coinciden.';
    } else if (!_acceptedTerms) {
      validationError = 'Acepta la política de privacidad y los términos de uso para continuar.';
    }

    if (validationError != null) {
      setState(() => _error = validationError);
      return;
    }

    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final sessions = widget.emailSessions;
      if (sessions != null) {
        await widget.beforeEmailVerification?.call();
        final status = await sessions.emailVerificationStatus();
        if (!mounted) return;
        if (status.enabled) {
          final owner = sessions.profileId!;
          final verified = await Navigator.of(context).push<bool>(
            MaterialPageRoute<bool>(
              builder: (_) => EunoraEmailCodePage(
                sessions: sessions,
                email: email,
                expectedProfileId: owner,
              ),
            ),
          );
          if (!mounted) return;
          if (verified != true) {
            setState(() => _busy = false);
            return;
          }
        }
      }
      await widget.onRegister?.call(name, email, password);
    } catch (error) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = error is ApiException
              ? switch (error.status) {
                  409 => 'Ese correo ya tiene una cuenta o este perfil ya está vinculado. Puedes iniciar sesión.',
                  422 => 'Revisa el correo y la contraseña. La contraseña debe tener entre 8 y 24 caracteres.',
                  _ => error.message,
                }
              : 'No pudimos crear la cuenta. Reintenta.';
        });
      }
      return;
    }
    if (!mounted) return;
    setState(() => _busy = false);
    widget.onFinished(
      EunoraOnboardingAccountResult(
        mode: EunoraAccountMode.email,
        displayName: name,
        email: email,
      ),
    );
  }

  Future<void> _finishWithGoogle() async {
    if (_busy) return;
    if (widget.onRegister != null && widget.onGoogleSignIn == null) {
      setState(
        () => _error =
            'El acceso con Google todavía no está disponible. Usa tu correo.',
      );
      return;
    }
    FocusScope.of(context).unfocus();
    final handler = widget.onGoogleSignIn;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (handler != null && !await confirmEunoraGooglePrivacy(context)) return;
      if (!mounted) return;
      final result = handler == null
          ? const EunoraOnboardingAccountResult(mode: EunoraAccountMode.google)
          : await handler();
      if (!mounted || result == null) return;
      final shouldContinue = await showEunoraGoogleSessionDialog(
        context,
        simulated: handler == null,
      );
      if (mounted && shouldContinue) widget.onFinished(result);
    } catch (error) {
      if (mounted) {
        setState(
          () => _error = error is ApiException
              ? error.message
              : 'No pudimos confirmar el acceso con Google. Reintenta.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return EunoraAccountBackdrop(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final horizontal = constraints.maxWidth < 360 ? 18.0 : 22.0;
          final compact = constraints.maxHeight < 720;

          return SingleChildScrollView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: EdgeInsets.fromLTRB(horizontal, 0, horizontal, 28),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minHeight: constraints.maxHeight - 28,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Transform.translate(
                    offset: const Offset(-11, 0),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: EunoraAccountBackButton(
                        onPressed: () {
                          if (!_busy) {
                            (widget.onBack ??
                                () => Navigator.maybePop(context))();
                          }
                        },
                      ),
                    ),
                  ),
                  SizedBox(height: compact ? 10 : 23),
                  Text(
                    'Crear cuenta',
                    textAlign: TextAlign.center,
                    style: EunoraTypography.pageTitleStyle.copyWith(
                      color: EunoraAccountColors.title,
                      fontSize: 26,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Recupera tu progreso en otros dispositivos. Algunos textos privados quedan en este dispositivo.',
                    textAlign: TextAlign.center,
                    style: EunoraTypography.sectionTitleStyle.copyWith(
                      color: EunoraAccountColors.secondary,
                    ),
                  ),
                  SizedBox(height: compact ? 22 : 34),
                  if (_showGoogle) ...[
                    SizedBox(
                      height: 50,
                      child: OutlinedButton(
                        key: const Key('create-google'),
                        onPressed: _busy ? null : _finishWithGoogle,
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          foregroundColor: EunoraAccountColors.title,
                          side: const BorderSide(
                            color: EunoraAccountColors.border,
                          ),
                          backgroundColor: Colors.white.withValues(alpha: 0.92),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                          textStyle: EunoraTypography.bodyStyle.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        child: Stack(
                          alignment: Alignment.center,
                          children: [
                            Align(
                              alignment: Alignment.centerLeft,
                              child: Image.asset(
                                'assets/icons/external/google.png',
                                width: 24,
                                height: 24,
                                filterQuality: FilterQuality.high,
                              ),
                            ),
                            const Center(child: Text('Continuar con Google')),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 18),
                    Row(
                      children: [
                        const Expanded(
                          child: Divider(color: EunoraAccountColors.border),
                        ),
                        Expanded(
                          flex: 5,
                          child: Padding(
                            padding: EdgeInsets.symmetric(
                              horizontal: constraints.maxWidth < 340 ? 6 : 12,
                            ),
                            child: Text(
                              constraints.maxWidth < 340
                                  ? 'o usa tu correo'
                                  : 'o crea tu cuenta con tu correo',
                              textAlign: TextAlign.center,
                              style: EunoraTypography.captionStyle.copyWith(
                                color: EunoraAccountColors.secondary,
                              ),
                            ),
                          ),
                        ),
                        const Expanded(
                          child: Divider(color: EunoraAccountColors.border),
                        ),
                      ],
                    ),
                    const SizedBox(height: 18),
                  ],
                  EunoraAccountField(
                    fieldKey: const Key('create-name'),
                    controller: _nameController,
                    enabled: !_busy,
                    hint: 'Nombre o apodo',
                    iconPath: 'assets/icons/navigation/profile.png',
                    textInputAction: TextInputAction.next,
                  ),
                  const SizedBox(height: 10),
                  EunoraAccountField(
                    fieldKey: const Key('create-email'),
                    controller: _emailController,
                    enabled: !_busy,
                    hint: 'Correo electrónico',
                    iconPath: 'assets/icons/features/envelope.png',
                    keyboardType: TextInputType.emailAddress,
                    textInputAction: TextInputAction.next,
                  ),
                  const SizedBox(height: 10),
                  EunoraAccountField(
                    fieldKey: const Key('create-password'),
                    controller: _passwordController,
                    enabled: !_busy,
                    hint: 'Contraseña',
                    iconPath: 'assets/icons/features/lock.png',
                    obscureText: !_showPassword,
                    textInputAction: TextInputAction.next,
                    suffix: EunoraPasswordEye(
                      eyeKey: const Key('create-toggle-password'),
                      onPressed: _busy
                          ? null
                          : () =>
                                setState(() => _showPassword = !_showPassword),
                    ),
                  ),
                  const SizedBox(height: 10),
                  EunoraAccountField(
                    fieldKey: const Key('create-confirm-password'),
                    controller: _confirmController,
                    enabled: !_busy,
                    hint: 'Confirmar contraseña',
                    iconPath: 'assets/icons/features/lock.png',
                    obscureText: !_showConfirmation,
                    textInputAction: TextInputAction.done,
                    onSubmitted: (_) => _submit(),
                    suffix: EunoraPasswordEye(
                      eyeKey: const Key('create-toggle-confirmation'),
                      onPressed: _busy
                          ? null
                          : () => setState(
                              () => _showConfirmation = !_showConfirmation,
                            ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Semantics(
                        checked: _acceptedTerms,
                        label: 'Acepto la política de privacidad y los términos de uso',
                        child: InkWell(
                          key: const Key('create-consent'),
                          onTap: _busy
                              ? null
                              : () => setState(
                                  () => _acceptedTerms = !_acceptedTerms,
                                ),
                          borderRadius: BorderRadius.circular(8),
                          child: SizedBox(
                            width: 44,
                            height: 44,
                            child: Center(
                              child: AnimatedContainer(
                                duration: const Duration(milliseconds: 150),
                                width: 20,
                                height: 20,
                                decoration: BoxDecoration(
                                  color: _acceptedTerms
                                      ? EunoraAccountColors.tealButton
                                      : Colors.white.withValues(alpha: 0.9),
                                  border: Border.all(
                                    color: _acceptedTerms
                                        ? EunoraAccountColors.tealButton
                                        : EunoraAccountColors.border,
                                  ),
                                  borderRadius: BorderRadius.circular(5),
                                ),
                                child: _acceptedTerms
                                    ? const Icon(
                                        Icons.check_rounded,
                                        size: 15,
                                        color: Colors.white,
                                      )
                                    : null,
                              ),
                            ),
                          ),
                        ),
                      ),
                      Expanded(
                        child: Text.rich(
                          TextSpan(
                            text: 'Acepto la ',
                            children: [
                              TextSpan(
                                text: 'política de privacidad',
                                recognizer: _busy ? null : _privacyLink,
                                style: EunoraTypography.captionStyle.copyWith(
                                  color: EunoraAccountColors.teal,
                                  fontWeight: FontWeight.w600,
                                  decoration: TextDecoration.underline,
                                ),
                              ),
                              const TextSpan(text: ' y los '),
                              TextSpan(
                                text: 'términos de uso',
                                recognizer: _busy ? null : _termsLink,
                                style: EunoraTypography.captionStyle.copyWith(
                                  color: EunoraAccountColors.teal,
                                  fontWeight: FontWeight.w600,
                                  decoration: TextDecoration.underline,
                                ),
                              ),
                              const TextSpan(text: '.'),
                            ],
                          ),
                          style: EunoraTypography.captionStyle.copyWith(
                            color: EunoraAccountColors.secondary,
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      _error!,
                      key: const Key('create-error'),
                      textAlign: TextAlign.center,
                      style: EunoraTypography.captionStyle.copyWith(
                        color: Color(0xFFC75C6B),
                      ),
                    ),
                  ],
                  const SizedBox(height: 14),
                  EunoraAccountPrimaryButton(
                    label: _busy ? 'Creando cuenta…' : 'Crear cuenta',
                    buttonKey: const Key('create-submit'),
                    backgroundColor: EunoraAccountColors.tealButton,
                    onPressed: _busy ? null : _submit,
                  ),
                  const SizedBox(height: 13),
                  Wrap(
                    alignment: WrapAlignment.center,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 2,
                    children: [
                      Text(
                        '¿Ya tienes una cuenta?',
                        style: EunoraTypography.secondaryStyle.copyWith(
                          color: EunoraAccountColors.secondary,
                        ),
                      ),
                      TextButton(
                        key: const Key('create-sign-in'),
                        onPressed: _busy ? null : widget.onSignIn,
                        style: TextButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          visualDensity: VisualDensity.compact,
                        ),
                        child: const Text('Iniciar sesión'),
                      ),
                    ],
                  ),
                  Center(
                    child: TextButton(
                      key: const Key('create-anonymous'),
                      onPressed: _busy ? null : widget.onAnonymous,
                      style: TextButton.styleFrom(
                        foregroundColor: EunoraAccountColors.purple,
                        visualDensity: VisualDensity.compact,
                        textStyle: EunoraTypography.secondaryStyle.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      child: const Text('Prefiero crear un perfil anónimo'),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

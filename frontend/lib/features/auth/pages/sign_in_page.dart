import 'package:flutter/material.dart';

import '../../../core/api/api_client.dart';
import '../../../core/theme/eunora_typography.dart';
import '../domain/auth_account_models.dart';
import '../widgets/auth_account_widgets.dart';
import 'email_code_page.dart';

class EunoraOnboardingSignInPage extends StatefulWidget {
  const EunoraOnboardingSignInPage({
    super.key,
    this.onBack,
    required this.onFinished,
    this.onGoogleSignIn,
    this.onLogin,
    this.emailSessions,
    this.onCreateAccount,
  });

  final VoidCallback? onBack;
  final ValueChanged<EunoraOnboardingAccountResult> onFinished;
  final EunoraGoogleSignInHandler? onGoogleSignIn;
  final Future<void> Function(String email, String password)? onLogin;
  final VoidCallback? onCreateAccount;
  final AnonymousSessions? emailSessions;

  @override
  State<EunoraOnboardingSignInPage> createState() =>
      _EunoraOnboardingSignInPageState();
}

class _EunoraOnboardingSignInPageState
    extends State<EunoraOnboardingSignInPage> {
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  bool _obscurePassword = true;
  bool _busy = false;
  String? _error;

  bool get _showGoogle =>
      widget.onGoogleSignIn != null || widget.onLogin == null;

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _finishWithGoogle() async {
    if (_busy) return;
    if (widget.onLogin != null && widget.onGoogleSignIn == null) {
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

  Future<void> _recoverPassword() async {
    final sessions = widget.emailSessions;
    if (sessions == null) {
      await showEunoraAccountInformation(
        context,
        title: 'Recuperar contraseña',
        paragraphs: const [
          'La recuperación de contraseña no está disponible en este modo. No se enviará ningún correo.',
          'Si creaste tu cuenta con Google, utiliza ese mismo método.',
        ],
      );
      return;
    }
    FocusScope.of(context).unfocus();
    final recovered = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => EunoraEmailCodePage(
          sessions: sessions,
          email: _emailController.text.trim(),
          resetPassword: true,
        ),
      ),
    );
    if (!mounted || recovered != true) return;
    _passwordController.clear();
    setState(() => _error = null);
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Contraseña actualizada. Inicia sesión.')),
    );
  }

  Future<void> _submitEmail() async {
    if (_busy) return;
    FocusScope.of(context).unfocus();
    final email = _emailController.text.trim();
    final password = _passwordController.text;

    if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email)) {
      setState(() => _error = 'Ingresa un correo electrónico válido.');
      return;
    }
    if (password.length < 8 || password.length > 128) {
      setState(
        () => _error = 'La contraseña debe tener entre 8 y 128 caracteres.',
      );
      return;
    }

    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.onLogin?.call(email, password);
    } catch (error) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = error is ApiException
              ? error.message
              : 'No pudimos confirmar el acceso. Reintenta.';
        });
      }
      return;
    }
    if (!mounted) return;
    setState(() => _busy = false);
    widget.onFinished(
      EunoraOnboardingAccountResult(
        mode: EunoraAccountMode.email,
        email: email,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return EunoraAccountBackdrop(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final horizontal = constraints.maxWidth < 360 ? 18.0 : 22.0;
          final compact = constraints.maxHeight < 700;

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
                  SizedBox(height: compact ? 18 : 38),
                  Text(
                    'Iniciar sesión',
                    textAlign: TextAlign.center,
                    style: EunoraTypography.pageTitleStyle.copyWith(
                      color: EunoraAccountColors.title,
                      fontSize: 26,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    'Accede a tu progreso y continúa en otros dispositivos. Algunos textos privados quedan en este dispositivo.',
                    textAlign: TextAlign.center,
                    style: EunoraTypography.sectionTitleStyle.copyWith(
                      color: EunoraAccountColors.secondary,
                    ),
                  ),
                  SizedBox(height: compact ? 25 : 42),
                  if (_showGoogle) ...[
                    SizedBox(
                      height: 50,
                      child: OutlinedButton(
                        key: const Key('sign-in-google'),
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
                                  : 'o ingresa con tu correo',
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
                    fieldKey: const Key('sign-in-email-field'),
                    controller: _emailController,
                    enabled: !_busy,
                    hint: 'Correo electrónico',
                    iconPath: 'assets/icons/features/envelope.png',
                    keyboardType: TextInputType.emailAddress,
                    textInputAction: TextInputAction.next,
                  ),
                  const SizedBox(height: 12),
                  EunoraAccountField(
                    fieldKey: const Key('sign-in-password-field'),
                    controller: _passwordController,
                    enabled: !_busy,
                    hint: 'Contraseña',
                    iconPath: 'assets/icons/features/lock.png',
                    obscureText: _obscurePassword,
                    textInputAction: TextInputAction.done,
                    onSubmitted: (_) => _submitEmail(),
                    suffix: EunoraPasswordEye(
                      eyeKey: const Key('sign-in-toggle-password'),
                      onPressed: _busy
                          ? null
                          : () => setState(
                              () => _obscurePassword = !_obscurePassword,
                            ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton(
                      key: const Key('sign-in-password-recovery'),
                      onPressed: _busy ? null : _recoverPassword,
                      style: TextButton.styleFrom(
                        foregroundColor: EunoraAccountColors.teal,
                        textStyle: EunoraTypography.secondaryStyle,
                      ),
                      child: const Text('¿Olvidaste tu contraseña?'),
                    ),
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: 10),
                    Text(
                      _error!,
                      key: const Key('sign-in-error'),
                      textAlign: TextAlign.center,
                      style: EunoraTypography.captionStyle.copyWith(
                        color: Color(0xFFC75C6B),
                      ),
                    ),
                  ],
                  const SizedBox(height: 18),
                  EunoraAccountPrimaryButton(
                    label: _busy ? 'Iniciando sesión…' : 'Iniciar sesión',
                    buttonKey: const Key('sign-in-submit'),
                    backgroundColor: EunoraAccountColors.tealButton,
                    onPressed: _busy ? null : _submitEmail,
                  ),
                  if (widget.onCreateAccount != null)
                    TextButton(
                      onPressed: _busy ? null : widget.onCreateAccount,
                      child: const Text(
                        '¿No tienes una cuenta? Crear una cuenta',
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

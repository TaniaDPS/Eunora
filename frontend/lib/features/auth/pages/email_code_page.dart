import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/api/api_client.dart';
import '../../../core/theme/eunora_typography.dart';
import '../widgets/auth_account_widgets.dart';

/// Shared code flow for registration, legacy account verification and recovery.
/// The reset flow is public; verification remains bound to the original profile.
class EunoraEmailCodePage extends StatefulWidget {
  const EunoraEmailCodePage({
    super.key,
    required this.sessions,
    required this.email,
    this.resetPassword = false,
    this.expectedProfileId,
  }) : assert(resetPassword || expectedProfileId != null);

  final AnonymousSessions sessions;
  final String email;
  final bool resetPassword;
  final String? expectedProfileId;

  @override
  State<EunoraEmailCodePage> createState() => _EunoraEmailCodePageState();
}

class _EunoraEmailCodePageState extends State<EunoraEmailCodePage> {
  late final _email = TextEditingController(text: widget.email);
  final _code = TextEditingController();
  final _password = TextEditingController();
  final _confirmation = TextEditingController();
  bool _sent = false;
  bool _deliveryConfirmed = false;
  String? _resetToken;
  bool _busy = false;
  bool _showPassword = false;
  bool _showConfirmation = false;
  String? _error;
  DateTime? _resendAfter;
  DateTime? _confirmAfter;
  Timer? _timer;

  int get _remaining {
    final milliseconds =
        _resendAfter?.difference(DateTime.now()).inMilliseconds ?? 0;
    return milliseconds > 0 ? (milliseconds / 1000).ceil() : 0;
  }

  int get _confirmRemaining {
    final milliseconds =
        _confirmAfter?.difference(DateTime.now()).inMilliseconds ?? 0;
    return milliseconds > 0 ? (milliseconds / 1000).ceil() : 0;
  }

  String _durationLabel(int remaining) {
    final minutes = remaining ~/ 60;
    final seconds = remaining % 60;
    return minutes > 0
        ? '$minutes min ${seconds.toString().padLeft(2, '0')} s'
        : '$seconds s';
  }

  @override
  void dispose() {
    _timer?.cancel();
    _email.dispose();
    _code.dispose();
    _password.dispose();
    _confirmation.dispose();
    super.dispose();
  }

  void _cooldown([
    Duration duration = const Duration(seconds: 60),
    bool confirming = false,
  ]) {
    _timer?.cancel();
    if (confirming) {
      _confirmAfter = DateTime.now().add(duration);
    } else {
      _resendAfter = DateTime.now().add(duration);
    }
    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted || (_remaining == 0 && _confirmRemaining == 0)) {
        timer.cancel();
      }
      if (mounted) setState(() {});
    });
  }

  String _message(Object error, {required bool confirming}) {
    if (error is ApiException) {
      if (widget.resetPassword && !confirming && error.code != null) {
        return error.message;
      }
      switch (error.status) {
        case 401:
          return confirming
              ? 'El código no es válido, venció o la sesión ya no está disponible.'
              : 'La sesión ya no está disponible. Vuelve a iniciar este proceso.';
        case 404:
        case 503:
          return 'La función no está disponible en este momento. Intenta más tarde.';
        case 409:
          return 'No pudimos verificar este correo para el perfil actual.';
        case 422:
          return 'Revisa los datos ingresados.';
        case 429:
          return 'Alcanzaste el límite de solicitudes. Espera antes de reintentar.';
      }
      return error.message;
    }
    return 'No pudimos completar la solicitud. Intenta nuevamente.';
  }

  Future<void> _send() async {
    if (_busy || _remaining > 0) return;
    final email = _email.text.trim();
    if (email.length > 254 ||
        !RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email)) {
      setState(() => _error = 'Ingresa un correo electrónico válido.');
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      var deliveryConfirmed = false;
      if (widget.resetPassword) {
        deliveryConfirmed = await widget.sessions.requestPasswordReset(email);
      } else {
        await widget.sessions.verifyEmailCode(
          email,
          expectedProfileId: widget.expectedProfileId!,
        );
      }
      if (!mounted) return;
      setState(() {
        _sent = true;
        _deliveryConfirmed = deliveryConfirmed;
        _code.clear();
        _cooldown();
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = _message(error, confirming: false);
        if (error is ApiException && error.status == 429) {
          _cooldown(error.retryAfter ?? const Duration(seconds: 60));
        }
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _confirm() async {
    if (_busy || !_sent || _confirmRemaining > 0) return;
    final code = _code.text.trim();
    final password = _password.text;
    String? error;
    if (_resetToken == null && !RegExp(r'^[0-9]{6}$').hasMatch(code)) {
      error = 'Ingresa los seis dígitos del código.';
    } else if (_resetToken != null) {
      if (password.length < 8 || password.length > 24) {
        error = 'La contraseña debe tener entre 8 y 24 caracteres.';
      } else if (password != _confirmation.text) {
        error = 'Las contraseñas no coinciden.';
      }
    }
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (widget.resetPassword) {
        final token = _resetToken;
        if (token == null) {
          final nextToken = await widget.sessions.verifyPasswordReset(
            _email.text.trim(),
            code,
          );
          if (!mounted) return;
          setState(() {
            _resetToken = nextToken;
            _code.clear();
          });
          return;
        }
        await widget.sessions.confirmPasswordReset(
          _email.text.trim(),
          token,
          password,
        );
      } else {
        await widget.sessions.verifyEmailCode(
          _email.text.trim(),
          expectedProfileId: widget.expectedProfileId!,
          code: code,
        );
      }
      if (!mounted) return;
      setState(() => _busy = false);
      Navigator.of(context).pop(true);
    } catch (error) {
      if (mounted) {
        setState(() {
          if (_resetToken != null &&
              error is ApiException &&
              error.status == 401) {
            _resetToken = null;
            _sent = false;
            _password.clear();
            _confirmation.clear();
            _error = 'La autorización venció o ya fue utilizada. Solicita otro código.';
          } else {
            _error = _message(error, confirming: true);
            if (error is ApiException && error.status == 429) {
              _cooldown(error.retryAfter ?? const Duration(seconds: 60), true);
            }
          }
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_busy,
    child: EunoraAccountBackdrop(
      child: LayoutBuilder(
        builder: (context, constraints) => SingleChildScrollView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: EdgeInsets.fromLTRB(
            constraints.maxWidth < 360 ? 18 : 22,
            0,
            constraints.maxWidth < 360 ? 18 : 22,
            28,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Align(
                alignment: Alignment.centerLeft,
                child: EunoraAccountBackButton(
                  onPressed: () {
                    if (!_busy) Navigator.of(context).pop();
                  },
                ),
              ),
              const SizedBox(height: 16),
              Text(
                widget.resetPassword
                    ? (_resetToken != null
                          ? 'Nueva contraseña'
                          : _sent
                          ? 'Verifica tu código'
                          : 'Recuperar contraseña')
                    : 'Verifica tu correo',
                textAlign: TextAlign.center,
                style: EunoraTypography.pageTitleStyle.copyWith(
                  color: EunoraAccountColors.title,
                  fontSize: 26,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 12),
              Text(
                widget.resetPassword
                    ? (_resetToken != null
                          ? 'Código verificado. Crea una nueva contraseña en los próximos 10 minutos.'
                          : 'Si tu cuenta tradicional tiene un correo verificado, podrás recuperar tu contraseña. Si utilizas Google, accede con Google.')
                    : 'Confirma que este correo te pertenece para proteger tu cuenta.',
                textAlign: TextAlign.center,
                style: EunoraTypography.bodyStyle.copyWith(
                  color: EunoraAccountColors.secondary,
                ),
              ),
              if (widget.resetPassword) ...[
                const SizedBox(height: 8),
                Text(
                  'Paso ${_resetToken != null
                      ? 3
                      : _sent
                      ? 2
                      : 1} de 3',
                  textAlign: TextAlign.center,
                  style: EunoraTypography.captionStyle,
                ),
              ],
              const SizedBox(height: 26),
              if (widget.resetPassword && !_sent)
                EunoraAccountField(
                  fieldKey: const Key('email-code-email'),
                  controller: _email,
                  hint: 'Correo electrónico',
                  iconPath: 'assets/icons/features/envelope.png',
                  enabled: !_busy,
                  keyboardType: TextInputType.emailAddress,
                )
              else
                Text(
                  _email.text.trim(),
                  textAlign: TextAlign.center,
                  style: EunoraTypography.sectionTitleStyle.copyWith(
                    color: EunoraAccountColors.title,
                  ),
                ),
              const SizedBox(height: 16),
              if (!_sent)
                EunoraAccountPrimaryButton(
                  buttonKey: const Key('email-code-send'),
                  label: _busy
                      ? 'Enviando…'
                      : _remaining > 0
                      ? 'Espera ${_durationLabel(_remaining)}'
                      : 'Enviar código',
                  onPressed: _busy || _remaining > 0 ? null : _send,
                )
              else ...[
                if (_resetToken == null) ...[
                  Text(
                    widget.resetPassword && !_deliveryConfirmed
                        ? 'Si tu cuenta admite recuperación, recibirás un código.'
                        : 'Enviamos un código de seis dígitos a tu correo.',
                    textAlign: TextAlign.center,
                    style: EunoraTypography.bodyStyle,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Vence en 10 minutos. Si no llega, revisa el correo no deseado (spam).',
                    textAlign: TextAlign.center,
                    style: EunoraTypography.captionStyle.copyWith(
                      color: EunoraAccountColors.secondary,
                    ),
                  ),
                  const SizedBox(height: 16),
                  EunoraAccountField(
                    fieldKey: const Key('email-code-value'),
                    controller: _code,
                    hint: 'Código de seis dígitos',
                    iconPath: 'assets/icons/features/lock.png',
                    enabled: !_busy,
                    keyboardType: TextInputType.number,
                    autofillHints: const [AutofillHints.oneTimeCode],
                  ),
                ],
                if (_resetToken != null) ...[
                  const SizedBox(height: 12),
                  EunoraAccountField(
                    fieldKey: const Key('email-code-password'),
                    controller: _password,
                    hint: 'Nueva contraseña',
                    iconPath: 'assets/icons/features/lock.png',
                    enabled: !_busy,
                    obscureText: !_showPassword,
                    suffix: EunoraPasswordEye(
                      onPressed: () =>
                          setState(() => _showPassword = !_showPassword),
                    ),
                  ),
                  const SizedBox(height: 12),
                  EunoraAccountField(
                    fieldKey: const Key('email-code-confirm-password'),
                    controller: _confirmation,
                    hint: 'Confirmar contraseña',
                    iconPath: 'assets/icons/features/lock.png',
                    enabled: !_busy,
                    obscureText: !_showConfirmation,
                    suffix: EunoraPasswordEye(
                      onPressed: () => setState(
                        () => _showConfirmation = !_showConfirmation,
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 16),
                EunoraAccountPrimaryButton(
                  buttonKey: const Key('email-code-confirm'),
                  label: _busy
                      ? 'Procesando…'
                      : _confirmRemaining > 0
                      ? 'Espera ${_durationLabel(_confirmRemaining)}'
                      : _resetToken != null
                      ? 'Cambiar contraseña'
                      : widget.resetPassword
                      ? 'Verificar código'
                      : 'Verificar correo',
                  onPressed: _busy || _confirmRemaining > 0 ? null : _confirm,
                ),
                if (_resetToken == null)
                  TextButton(
                    key: const Key('email-code-resend'),
                    onPressed: _busy || _remaining > 0 ? null : _send,
                    child: Text(
                      _remaining > 0
                          ? 'Reenviar en ${_durationLabel(_remaining)}'
                          : 'Reenviar código',
                    ),
                  ),
                if (widget.resetPassword)
                  TextButton(
                    onPressed: _busy
                        ? null
                        : () => setState(() {
                            _sent = false;
                            _resetToken = null;
                            _error = null;
                            _code.clear();
                            _password.clear();
                            _confirmation.clear();
                          }),
                    child: const Text('Cambiar correo'),
                  ),
              ],
              if (_error != null) ...[
                const SizedBox(height: 12),
                Text(
                  _error!,
                  key: const Key('email-code-error'),
                  textAlign: TextAlign.center,
                  style: EunoraTypography.captionStyle.copyWith(
                    color: Theme.of(context).colorScheme.error,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    ),
  );
}

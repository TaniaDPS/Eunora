import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../../../core/theme/eunora_typography.dart';
import '../../../core/api/api_client.dart';

import '../domain/auth_account_models.dart';
import '../widgets/auth_account_widgets.dart';

class EunoraOnboardingAnonymousProfilePage extends StatefulWidget {
  const EunoraOnboardingAnonymousProfilePage({
    super.key,
    this.onBack,
    required this.onFinished,
    this.onConnect,
    this.onConnectWithName,
  });

  final VoidCallback? onBack;
  final ValueChanged<EunoraOnboardingAccountResult> onFinished;
  final Future<void> Function()? onConnect;
  final Future<void> Function(String)? onConnectWithName;

  @override
  State<EunoraOnboardingAnonymousProfilePage> createState() =>
      _EunoraOnboardingAnonymousProfilePageState();
}

class _EunoraOnboardingAnonymousProfilePageState
    extends State<EunoraOnboardingAnonymousProfilePage> {
  final _nameController = TextEditingController();
  TapGestureRecognizer? _privacyLink;
  TapGestureRecognizer? _termsLink;
  final _nameFieldKey = GlobalKey();
  final _noticeCardKey = GlobalKey();
  String? _nameError;
  String? _noticeError;
  String? _connectionError;
  bool _busy = false;
  bool _noticeAccepted = false;

  bool get _requiresConnection =>
      widget.onConnect != null || widget.onConnectWithName != null;

  @override
  void initState() {
    super.initState();
    _privacyLink ??= TapGestureRecognizer()..onTap = _openPrivacy;
    _termsLink ??= TapGestureRecognizer()..onTap = _openTerms;
    _nameController.addListener(_refreshAvatar);
  }

  @override
  void dispose() {
    _nameController
      ..removeListener(_refreshAvatar)
      ..dispose();
    _privacyLink?.dispose();
    _termsLink?.dispose();
    super.dispose();
  }

  void _openPrivacy() {
    if (_busy) return;
    FocusScope.of(context).unfocus();
    showEunoraPrivacyInformation(context);
  }

  void _openTerms() {
    if (_busy) return;
    FocusScope.of(context).unfocus();
    showEunoraTermsInformation(context);
  }

  void _refreshAvatar() => setState(() => _nameError = null);

  String get _initial {
    final value = _nameController.text.trim();
    return value.isEmpty ? '?' : value.substring(0, 1).toUpperCase();
  }

  void _revealError(GlobalKey target) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final fieldContext = target.currentContext;
      if (fieldContext != null) {
        Scrollable.ensureVisible(
          fieldContext,
          duration: const Duration(milliseconds: 180),
        );
      }
    });
  }

  Future<void> _submit() async {
    if (_busy) return;
    FocusScope.of(context).unfocus();
    final name = _nameController.text.trim();
    if (name.isEmpty) {
      setState(() => _nameError = 'Escribe un nombre o apodo para continuar.');
      _revealError(_nameFieldKey);
      return;
    }
    if (name.length > 40) {
      setState(() => _nameError = 'El nombre debe tener hasta 40 caracteres.');
      _revealError(_nameFieldKey);
      return;
    }
    if (_requiresConnection) {
      if (!_noticeAccepted) {
        setState(
          () => _noticeError = 'Para continuar, confirma que leíste cómo se guardan tus datos y las reglas de uso.',
        );
        _revealError(_noticeCardKey);
        return;
      }
      setState(() {
        _busy = true;
        _nameError = null;
        _noticeError = null;
        _connectionError = null;
      });
      try {
        if (widget.onConnectWithName != null) {
          await widget.onConnectWithName!(name);
        } else {
          await widget.onConnect!();
        }
      } catch (error) {
        if (mounted) {
          setState(() {
            _busy = false;
            _connectionError = error is ApiException ? error.message : 'No pudimos guardar la sesión en este dispositivo. Intenta nuevamente.';
          });
        }
        return;
      }
      if (!mounted) return;
      setState(() => _busy = false);
    }
    widget.onFinished(
      EunoraOnboardingAccountResult(
        mode: EunoraAccountMode.anonymous,
        displayName: name,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return EunoraAccountBackdrop(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final horizontal = constraints.maxWidth < 360 ? 18.0 : 24.0;
          final compact = constraints.maxHeight < 680;

          return Column(
            children: [
              Expanded(
                child: SingleChildScrollView(
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  padding: EdgeInsets.fromLTRB(horizontal, 0, horizontal, 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Transform.translate(
                        offset: const Offset(-11, 0),
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: EunoraAccountBackButton(
                            onPressed: widget.onBack,
                          ),
                        ),
                      ),
                      SizedBox(height: compact ? 14 : 24),
                      Text(
                        'Tu nombre en Eunora',
                        textAlign: TextAlign.center,
                        style: EunoraTypography.pageTitleStyle.copyWith(
                          color: EunoraAccountColors.title,
                          fontSize: 26,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'No tiene que ser tu nombre real.',
                        textAlign: TextAlign.center,
                        style: EunoraTypography.sectionTitleStyle.copyWith(
                          color: EunoraAccountColors.secondary,
                        ),
                      ),
                      SizedBox(height: compact ? 14 : 20),
                      Container(
                        key: _nameFieldKey,
                        constraints: const BoxConstraints(minHeight: 190),
                        padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
                        decoration: BoxDecoration(
                          color: EunoraAccountColors.purpleSurface,
                          border: Border.all(
                            color: EunoraAccountColors.purpleBorder,
                          ),
                          borderRadius: BorderRadius.circular(18),
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Align(
                              alignment: Alignment.centerLeft,
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 5,
                                ),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFE8E1FF),
                                  borderRadius: BorderRadius.circular(14),
                                ),
                                child: Text(
                                  'Modo sin cuenta',
                                  style: EunoraTypography.captionStyle.copyWith(
                                    color: EunoraAccountColors.purple,

                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ),
                            Transform.translate(
                              offset: const Offset(0, -2),
                              child: Center(
                                child: Stack(
                                  clipBehavior: Clip.none,
                                  children: [
                                    Container(
                                      width: 64,
                                      height: 64,
                                      alignment: Alignment.center,
                                      decoration: const BoxDecoration(
                                        color: EunoraAccountColors.purple,
                                        shape: BoxShape.circle,
                                      ),
                                      child: Text(
                                        _initial,
                                        key: const Key(
                                          'anonymous-avatar-initial',
                                        ),
                                        style: EunoraTypography.pageTitleStyle
                                            .copyWith(
                                              color: Colors.white,
                                              fontSize: 26,
                                            ),
                                      ),
                                    ),
                                    Positioned(
                                      right: -3,
                                      bottom: -2,
                                      child: Container(
                                        width: 22,
                                        height: 22,
                                        padding: const EdgeInsets.all(5),
                                        decoration: const BoxDecoration(
                                          color: Colors.white,
                                          shape: BoxShape.circle,
                                        ),
                                        child: Image.asset(
                                          'assets/icons/navigation/profile.png',
                                          color: EunoraAccountColors.purple,
                                          colorBlendMode: BlendMode.srcIn,
                                          filterQuality: FilterQuality.high,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            const SizedBox(height: 5),
                            Text(
                              'Nombre o apodo',
                              style: EunoraTypography.captionStyle.copyWith(
                                color: EunoraAccountColors.title,

                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 6),
                            SizedBox(
                              height: 38,
                              child: TextField(
                                key: const Key('anonymous-name'),
                                controller: _nameController,
                                enabled: !_busy,
                                textInputAction: TextInputAction.done,
                                onSubmitted: (_) => _submit(),
                                style: EunoraTypography.bodyStyle.copyWith(
                                  color: EunoraAccountColors.title,
                                ),
                                decoration: InputDecoration(
                                  hintText: 'Ej. Alex',
                                  hintStyle: EunoraTypography.bodyStyle
                                      .copyWith(color: Color(0xFFB8C0CC)),
                                  filled: true,
                                  fillColor: Colors.white.withValues(
                                    alpha: 0.9,
                                  ),
                                  contentPadding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 8,
                                  ),
                                  enabledBorder: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(9),
                                    borderSide: const BorderSide(
                                      color: EunoraAccountColors.border,
                                    ),
                                  ),
                                  focusedBorder: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(9),
                                    borderSide: const BorderSide(
                                      color: EunoraAccountColors.purple,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              _nameError ??
                                  'Podrás cambiarlo después desde Perfil.',
                              key: const Key('anonymous-helper'),
                              textAlign: TextAlign.center,
                              style: EunoraTypography.captionStyle.copyWith(
                                color: _nameError == null
                                    ? EunoraAccountColors.secondary
                                    : const Color(0xFFC75C6B),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 11),
                      Container(
                        constraints: const BoxConstraints(minHeight: 75),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 12,
                        ),
                        decoration: BoxDecoration(
                          color: EunoraAccountColors.tealSurface,
                          border: Border.all(
                            color: EunoraAccountColors.tealBorder,
                          ),
                          borderRadius: BorderRadius.circular(18),
                        ),
                        child: Row(
                          children: [
                            Container(
                              width: 36,
                              height: 36,
                              padding: const EdgeInsets.all(8),
                              decoration: const BoxDecoration(
                                color: Color(0xFFDDF4EC),
                                shape: BoxShape.circle,
                              ),
                              child: Image.asset(
                                'assets/icons/navigation/profile.png',
                                color: EunoraAccountColors.teal,
                                colorBlendMode: BlendMode.srcIn,
                                filterQuality: FilterQuality.high,
                              ),
                            ),
                            const SizedBox(width: 13),
                            Expanded(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    _requiresConnection
                                        ? 'Sin correo, con perfil anónimo'
                                        : 'Modo sin cuenta',
                                    style: EunoraTypography.captionStyle
                                        .copyWith(
                                          color: EunoraAccountColors.title,

                                          fontWeight: FontWeight.w700,
                                        ),
                                  ),
                                  SizedBox(height: 5),
                                  Text(
                                    _requiresConnection
                                        ? 'Se crea un perfil anónimo en Eunora. Tu apodo y tus textos privados quedan en este teléfono.'
                                        : 'En el modo local no necesitas correo ni contraseña.',
                                    style: EunoraTypography.captionStyle
                                        .copyWith(color: Color(0xFF5F708F)),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (_requiresConnection) ...[
                        const SizedBox(height: 10),
                        _buildPrivacyNotice(context),
                      ],
                    ],
                  ),
                ),
              ),
              Padding(
                padding: EdgeInsets.fromLTRB(
                  horizontal,
                  6,
                  horizontal,
                  compact ? 12 : 20,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (_connectionError != null) ...[
                      Text(
                        _connectionError!,
                        key: const Key('anonymous-connection-error'),
                        textAlign: TextAlign.center,
                        style: EunoraTypography.captionStyle.copyWith(
                          color: const Color(0xFFC75C6B),
                        ),
                      ),
                      const SizedBox(height: 6),
                    ],
                    EunoraAccountPrimaryButton(
                      label: _busy ? 'Conectando…' : 'Comenzar sin cuenta',
                      buttonKey: const Key('anonymous-submit'),
                      onPressed: _busy ? null : _submit,
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildPrivacyNotice(BuildContext context) {
    final hasError = _noticeError != null;
    return Container(
      key: _noticeCardKey,
      padding: const EdgeInsets.fromLTRB(10, 6, 10, 8),
      decoration: BoxDecoration(
        color: hasError ? const Color(0xFFFFF4F5) : Colors.white,
        border: Border.all(
          color: hasError
              ? const Color(0xFFC75C6B)
              : EunoraAccountColors.border,
        ),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Material(
            type: MaterialType.transparency,
            child: CheckboxListTile(
              key: const Key('anonymous-privacy-notice'),
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              activeColor: EunoraAccountColors.purple,
              dense: true,
              value: _noticeAccepted,
              onChanged: _busy
                  ? null
                  : (value) => setState(() {
                      _noticeAccepted = value ?? false;
                      _noticeError = null;
                    }),
              title: Text.rich(
                TextSpan(
                  text: 'He leído la ',
                  style: EunoraTypography.cardTitleStyle.copyWith(
                    color: EunoraAccountColors.title,
                  ),
                  children: [
                    TextSpan(
                      text: 'política de privacidad',
                      recognizer: _privacyLink,
                      style: const TextStyle(
                        color: EunoraAccountColors.teal,
                        decoration: TextDecoration.underline,
                      ),
                    ),
                    const TextSpan(text: ' y los '),
                    TextSpan(
                      text: 'términos de uso',
                      recognizer: _termsLink,
                      style: const TextStyle(
                        color: EunoraAccountColors.teal,
                        decoration: TextDecoration.underline,
                      ),
                    ),
                    const TextSpan(text: '.'),
                  ],
                ),
              ),
              subtitle: Padding(
                padding: const EdgeInsets.only(top: 3),
                child: Text(
                  'Explican qué ocurre con este perfil sin cuenta y cómo usar Eunora.',
                  style: EunoraTypography.captionStyle.copyWith(
                    color: EunoraAccountColors.secondary,
                  ),
                ),
              ),
            ),
          ),
          TextButton(
            key: const Key('anonymous-storage-detail'),
            onPressed: _busy
                ? null
                : () {
                    FocusScope.of(context).unfocus();
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const _AnonymousStorageDetailPage(),
                      ),
                    );
                  },
            style: TextButton.styleFrom(
              foregroundColor: EunoraAccountColors.teal,
              alignment: Alignment.centerLeft,
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              minimumSize: Size.zero,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              textStyle: EunoraTypography.captionStyle.copyWith(
                fontWeight: FontWeight.w600,
                decoration: TextDecoration.underline,
              ),
            ),
            child: const Text('Cómo se guardan los datos sin una cuenta'),
          ),
          if (hasError)
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 0, 8, 4),
              child: Text(
                _noticeError!,
                key: const Key('anonymous-notice-error'),
                style: EunoraTypography.captionStyle.copyWith(
                  color: const Color(0xFFC75C6B),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _AnonymousStorageDetailPage extends StatelessWidget {
  const _AnonymousStorageDetailPage();

  Widget _card(String title, String description, Color color, Color border) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: color,
        border: Border.all(color: border),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: EunoraTypography.cardTitleStyle.copyWith(
              color: EunoraAccountColors.title,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            description,
            style: EunoraTypography.secondaryStyle.copyWith(
              color: EunoraAccountColors.title,
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => EunoraAccountBackdrop(
    child: LayoutBuilder(
      builder: (context, constraints) {
        final pad = constraints.maxWidth < 360 ? 18.0 : 24.0;
        return Column(
          children: [
            Expanded(
              child: SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(pad, 0, pad, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Align(
                      alignment: Alignment.centerLeft,
                      child: EunoraAccountBackButton(),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      'Cómo se guardan tus datos',
                      textAlign: TextAlign.center,
                      style: EunoraTypography.pageTitleStyle.copyWith(
                        color: EunoraAccountColors.title,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Modo sin cuenta',
                      textAlign: TextAlign.center,
                      style: EunoraTypography.bodyStyle.copyWith(
                        color: EunoraAccountColors.secondary,
                      ),
                    ),
                    const SizedBox(height: 18),
                    _card(
                      'En este teléfono',
                      'Tu apodo, tus notas y los textos que escribes para ti se quedan en este teléfono.',
                      Colors.white,
                      EunoraAccountColors.border,
                    ),
                    const SizedBox(height: 10),
                    _card(
                      'En Eunora',
                      'Se guarda un perfil anónimo y parte de tu progreso, como objetivos, hábitos, actividades e intención elegida, para que la app pueda funcionar.',
                      EunoraAccountColors.tealSurface,
                      EunoraAccountColors.tealBorder,
                    ),
                    const SizedBox(height: 10),
                    _card(
                      'Si después creas una cuenta',
                      'Podrás recuperar parte de tu progreso en otros dispositivos. Tus notas y textos privados seguirán quedándose en este teléfono.',
                      EunoraAccountColors.purpleSurface,
                      EunoraAccountColors.purpleBorder,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'Este aviso no activa estadísticas de uso ni otras opciones. Eso se decide por separado.',
                      textAlign: TextAlign.center,
                      style: EunoraTypography.captionStyle.copyWith(
                        color: EunoraAccountColors.secondary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(pad, 6, pad, 12),
              child: EunoraAccountPrimaryButton(
                label: 'Entendido',
                buttonKey: const Key('anonymous-storage-done'),
                onPressed: () => Navigator.of(context).pop(),
              ),
            ),
          ],
        );
      },
    ),
  );
}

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
  String? _error;
  bool _busy = false;
  bool _noticeAccepted = false;

  bool get _requiresConnection =>
      widget.onConnect != null || widget.onConnectWithName != null;

  @override
  void initState() {
    super.initState();
    _nameController.addListener(_refreshAvatar);
  }

  @override
  void dispose() {
    _nameController
      ..removeListener(_refreshAvatar)
      ..dispose();
    super.dispose();
  }

  void _refreshAvatar() => setState(() => _error = null);

  String get _initial {
    final value = _nameController.text.trim();
    return value.isEmpty ? '?' : value.substring(0, 1).toUpperCase();
  }

  Future<void> _submit() async {
    if (_busy) return;
    FocusScope.of(context).unfocus();
    final name = _nameController.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'Escribe un nombre o apodo para continuar.');
      return;
    }
    if (name.length > 40) {
      setState(() => _error = 'El nombre debe tener hasta 40 caracteres.');
      return;
    }
    if (_requiresConnection) {
      if (!_noticeAccepted) {
        setState(() => _error = 'Lee y confirma el aviso para continuar.');
        return;
      }
      setState(() {
        _busy = true;
        _error = null;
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
            _error = error is ApiException ? error.message : 'No pudimos guardar la sesión en este dispositivo. Intenta nuevamente.';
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
                      child: EunoraAccountBackButton(onPressed: widget.onBack),
                    ),
                  ),
                  SizedBox(height: compact ? 18 : 39),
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
                  const SizedBox(height: 22),
                  Container(
                    constraints: const BoxConstraints(minHeight: 219),
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 18),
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
                                    key: const Key('anonymous-avatar-initial'),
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
                            textInputAction: TextInputAction.done,
                            onSubmitted: (_) => _submit(),
                            style: EunoraTypography.bodyStyle.copyWith(
                              color: EunoraAccountColors.title,
                            ),
                            decoration: InputDecoration(
                              hintText: 'Ej. Alex',
                              hintStyle: EunoraTypography.bodyStyle.copyWith(
                                color: Color(0xFFB8C0CC),
                              ),
                              filled: true,
                              fillColor: Colors.white.withValues(alpha: 0.9),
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
                          _error ?? 'Podrás cambiarlo después desde Perfil.',
                          key: const Key('anonymous-helper'),
                          textAlign: TextAlign.center,
                          style: EunoraTypography.captionStyle.copyWith(
                            color: _error == null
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
                      border: Border.all(color: EunoraAccountColors.tealBorder),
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
                                'Solo se guarda en este dispositivo',
                                style: EunoraTypography.captionStyle.copyWith(
                                  color: EunoraAccountColors.title,

                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              SizedBox(height: 5),
                              Text(
                                'No necesitas correo ni contraseña.',
                                style: EunoraTypography.captionStyle.copyWith(
                                  color: Color(0xFF5F708F),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  SizedBox(height: compact ? 48 : 112),
                  if (_requiresConnection)
                    CheckboxListTile(
                      key: const Key('anonymous-privacy-notice'),
                      contentPadding: EdgeInsets.zero,
                      value: _noticeAccepted,
                      onChanged: _busy
                          ? null
                          : (value) => setState(
                              () => _noticeAccepted = value ?? false,
                            ),
                      title: const Text('He leído el aviso de privacidad.'),
                      subtitle: const Text(
                        'Eunora creará un perfil técnico anónimo en el servidor para guardar tus registros. '
                        'Tu apodo permanece local mientras uses un perfil anónimo. '
                        'Los textos privados de hábitos y objetivos permanecen en este dispositivo. '
                        'Los mensajes personales se guardan en el servidor. '
                        'Esto no autoriza el procesamiento de estadísticas de uso.',
                      ),
                    ),
                  EunoraAccountPrimaryButton(
                    label: _busy ? 'Conectando…' : 'Comenzar sin cuenta',
                    buttonKey: const Key('anonymous-submit'),
                    onPressed: _busy ? null : _submit,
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

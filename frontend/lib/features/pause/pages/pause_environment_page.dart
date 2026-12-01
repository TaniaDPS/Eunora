import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/theme/eunora_tokens.dart';
import '../../../core/theme/eunora_typography.dart';
import '../widgets/pause_recording.dart';

class EunoraPauseEnvironmentPage extends StatefulWidget {
  const EunoraPauseEnvironmentPage({super.key});

  @override
  State<EunoraPauseEnvironmentPage> createState() =>
      _EunoraPauseEnvironmentPageState();
}

class _EunoraPauseEnvironmentPageState
    extends State<EunoraPauseEnvironmentPage> {
  // Configuración fija y recursos.
  static const String _backgroundAsset =
      'assets/images/backgrounds/05_botanical_background_desconnect.png';

  static const String _environmentIcon =
      'assets/images/ilustration/ambient.png';

  static const int _initialSeconds = 5 * 60;

  // Estado y temporizador.
  Timer? _timer;
  int _remainingSeconds = _initialSeconds;
  bool _started = false;
  bool _finished = false;

  // Datos derivados del estado.
  String _formatTime(int seconds) {
    final minutes = seconds ~/ 60;
    final remainingSeconds = seconds % 60;

    return '${minutes.toString().padLeft(2, '0')}:'
        '${remainingSeconds.toString().padLeft(2, '0')}';
  }

  // Ciclo de vida.
  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  // Acciones del usuario.
  Future<void> _startOrPause() async {
    if (_finished) {
      PauseRecording.finish(context);
      return;
    }

    if (_started) {
      _timer?.cancel();
      PauseRecording.playing(context, false);

      setState(() {
        _started = false;
      });

      return;
    }

    if (!await PauseRecording.start(context) || !mounted) return;
    PauseRecording.playing(context, true);
    setState(() {
      _started = true;
    });

    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (_remainingSeconds <= 1) {
        _timer?.cancel();

        setState(() {
          _remainingSeconds = 0;
          _started = false;
          _finished = true;
        });

        PauseRecording.playing(context, false);
        return;
      }

      setState(() {
        _remainingSeconds--;
      });
    });
  }

  // Composición visual principal.
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: EunoraTokens.background,
      body: Stack(
        fit: StackFit.expand,
        children: [
          Image.asset(
            _backgroundAsset,
            fit: BoxFit.cover,
            errorBuilder: (_, _, _) {
              return const ColoredBox(color: EunoraTokens.coral50);
            },
          ),

          SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(10, 8, 10, 14),
              child: Column(
                children: [
                  _header(context),

                  const SizedBox(height: 14),

                  _pill('Pausa de 5 minutos'),

                  const SizedBox(height: 12),

                  _environmentIllustration(),

                  const SizedBox(height: 12),

                  Text(
                    _formatTime(_remainingSeconds),
                    style: EunoraTypography.pageTitleStyle.copyWith(
                      color: EunoraTokens.coral700,
                      fontSize: 30,
                      fontWeight: FontWeight.w800,
                    ),
                  ),

                  const SizedBox(height: 4),

                  Text(
                    'Prueba un cambio pequeño',
                    textAlign: TextAlign.center,
                    style: EunoraTypography.pageTitleStyle.copyWith(
                      color: EunoraTokens.coral700,
                    ),
                  ),

                  const SizedBox(height: 6),

                  Text(
                    'Moverte a otro espacio puede ayudar a cortar\n'
                    'el piloto automático.',
                    textAlign: TextAlign.center,
                    style: EunoraTypography.captionStyle.copyWith(
                      color: EunoraTokens.textSecondary,
                    ),
                  ),

                  const SizedBox(height: 14),

                  _stepsCard(),

                  const SizedBox(height: 8),

                  Text(
                    'No necesitas salir de casa',
                    textAlign: TextAlign.center,
                    style: EunoraTypography.captionStyle.copyWith(
                      color: EunoraTokens.textSecondary,
                    ),
                  ),

                  const SizedBox(height: 16),

                  _mainButton(),

                  const SizedBox(height: 4),

                  TextButton(
                    onPressed: () {
                      _timer?.cancel();
                      Navigator.of(context).maybePop();
                    },
                    child: Text(
                      'Terminar antes',
                      style: EunoraTypography.captionStyle.copyWith(
                        color: EunoraTokens.teal700,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  // Secciones visuales en el orden en que aparecen.
  Widget _header(BuildContext context) {
    return Row(
      children: [
        IconButton(
          onPressed: () {
            _timer?.cancel();
            Navigator.of(context).maybePop();
          },
          icon: const Icon(Icons.arrow_back),
          color: EunoraTokens.ink,
          iconSize: 25,
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints(minWidth: 42, minHeight: 42),
        ),

        const SizedBox(width: 4),

        Text(
          'Cambiar de ambiente',
          style: EunoraTypography.sectionTitleStyle.copyWith(
            color: EunoraTokens.ink,
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    );
  }

  Widget _pill(String text) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 7),
      decoration: BoxDecoration(
        color: EunoraTokens.coral100,
        borderRadius: BorderRadius.circular(22),
      ),
      child: Text(
        text,
        style: EunoraTypography.captionStyle.copyWith(
          color: EunoraTokens.coral700,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }

  Widget _environmentIllustration() {
    return SizedBox(
      width: double.infinity,
      height: 190,
      child: Center(
        child: Stack(
          alignment: Alignment.center,
          children: [
            Container(
              width: 190,
              height: 190,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: EunoraTokens.coral100.withValues(alpha: 0.88),
              ),
            ),

            Container(
              width: 162,
              height: 162,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: EunoraTokens.coral200.withValues(alpha: 0.82),
              ),
            ),

            Container(
              width: 136,
              height: 136,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: EunoraTokens.coral300.withValues(alpha: 0.70),
              ),
            ),

            Image.asset(
              _environmentIcon,
              width: 132,
              height: 132,
              fit: BoxFit.contain,
              errorBuilder: (_, _, _) {
                return const Icon(
                  Icons.door_front_door_outlined,
                  size: 86,
                  color: EunoraTokens.coral700,
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _stepsCard() {
    const steps = [
      'Levántate con calma',
      'Ve a otro lugar cercano',
      'Busca un poco de luz o aire',
    ];

    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.88),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: EunoraTokens.coral300, width: 1),
      ),
      child: Column(
        children: [
          for (int index = 0; index < steps.length; index++)
            _stepRow(
              number: index + 1,
              text: steps[index],
              showDivider: index < steps.length - 1,
            ),
        ],
      ),
    );
  }

  Widget _stepRow({
    required int number,
    required String text,
    required bool showDivider,
  }) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
      decoration: BoxDecoration(
        border: showDivider
            ? const Border(
                bottom: BorderSide(color: EunoraTokens.coral200, width: 1),
              )
            : null,
      ),
      child: Row(
        children: [
          Container(
            width: 22,
            height: 22,
            alignment: Alignment.center,
            decoration: const BoxDecoration(
              shape: BoxShape.circle,
              color: EunoraTokens.coral100,
            ),
            child: Text(
              '$number',
              style: EunoraTypography.captionStyle.copyWith(
                color: EunoraTokens.coral700,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),

          const SizedBox(width: 11),

          Expanded(
            child: Text(
              text,
              style: EunoraTypography.captionStyle.copyWith(
                color: EunoraTokens.coral700,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _mainButton() {
    String text;

    if (_finished) {
      text = 'Continuar';
    } else if (_started) {
      text = 'Pausar';
    } else {
      text = 'Iniciar';
    }

    return SizedBox(
      width: double.infinity,
      height: 50,
      child: FilledButton(
        onPressed: _startOrPause,
        style: FilledButton.styleFrom(
          backgroundColor: EunoraTokens.coral500,
          foregroundColor: Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(26),
          ),
        ),
        child: Text(
          text,
          style: EunoraTypography.secondaryStyle.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }
}

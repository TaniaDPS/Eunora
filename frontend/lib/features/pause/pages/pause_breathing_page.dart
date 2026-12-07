import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/theme/eunora_tokens.dart';
import '../../../core/theme/eunora_typography.dart';
import '../widgets/pause_recording.dart';

enum _BreathingPhase { inhale, hold, exhale }

class EunoraPauseBreathingPage extends StatefulWidget {
  const EunoraPauseBreathingPage({super.key});

  @override
  State<EunoraPauseBreathingPage> createState() =>
      _EunoraPauseBreathingPageState();
}

class _EunoraPauseBreathingPageState extends State<EunoraPauseBreathingPage>
    with SingleTickerProviderStateMixin {
  // Configuración fija, controladores y estado.
  static const _lungsAsset = 'assets/images/ilustration/breathe.png';
  static const _totalSeconds = 120;

  late final AnimationController _breathingController;
  Timer? _timer;
  Timer? _phaseTimer;

  int _secondsRemaining = _totalSeconds;
  bool _started = false;
  bool _playing = false;
  _BreathingPhase _phase = _BreathingPhase.inhale;
  int _phaseSeconds = 4;

  // Datos derivados del estado actual.
  String get _timerText {
    final minutes = _secondsRemaining ~/ 60;
    final seconds = _secondsRemaining % 60;
    return '${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}';
  }

  String get _headline => switch (_phase) {
    _BreathingPhase.inhale => 'Inhala lentamente',
    _BreathingPhase.hold => 'Mantén el aire',
    _BreathingPhase.exhale => 'Exhala lentamente',
  };

  String get _description => switch (_phase) {
    _BreathingPhase.inhale => 'Inhala por la nariz durante 4 segundos',
    _BreathingPhase.hold => 'Mantén el aire durante 2 segundos',
    _BreathingPhase.exhale => 'Exhala por la boca durante 6 segundos',
  };

  // Ciclo de vida.
  @override
  void initState() {
    super.initState();
    _breathingController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 4),
      lowerBound: 0,
      upperBound: 1,
      value: 0,
    );
  }

  @override
  void dispose() {
    _timer?.cancel();
    _phaseTimer?.cancel();
    _breathingController.dispose();
    super.dispose();
  }

  // Acciones y temporizadores.
  Future<void> _start() async {
    if (!await PauseRecording.start(context) || !mounted) return;
    setState(() {
      _started = true;
      _playing = true;
    });
    _startTimer();
    _startPhaseTimer();
    _breathingController.forward();
  }

  void _togglePlaying() {
    if (!_started) {
      _start();
      return;
    }

    setState(() => _playing = !_playing);
    PauseRecording.playing(context, _playing);
    if (_playing) {
      _startTimer();
      _startPhaseTimer();
      _resumeAnimation();
    } else {
      _timer?.cancel();
      _phaseTimer?.cancel();
      _breathingController.stop();
    }
  }

  void _startTimer() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted ||
          !_playing ||
          PauseRecording.of(context)?.helpOpen == true) {
        return;
      }
      if (_secondsRemaining <= 1) {
        _finish();
        return;
      }
      setState(() => _secondsRemaining -= 1);
    });
  }

  void _startPhaseTimer() {
    _phaseTimer?.cancel();
    _phaseTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted ||
          !_playing ||
          PauseRecording.of(context)?.helpOpen == true) {
        return;
      }

      setState(() {
        _phaseSeconds -= 1;
        if (_phaseSeconds > 0) return;

        switch (_phase) {
          case _BreathingPhase.inhale:
            _phase = _BreathingPhase.hold;
            _phaseSeconds = 2;
            _breathingController.stop();
          case _BreathingPhase.hold:
            _phase = _BreathingPhase.exhale;
            _phaseSeconds = 6;
            _breathingController.duration = const Duration(seconds: 6);
            _breathingController.reverse();
          case _BreathingPhase.exhale:
            _phase = _BreathingPhase.inhale;
            _phaseSeconds = 4;
            _breathingController.duration = const Duration(seconds: 4);
            _breathingController.forward(from: 0);
        }
      });
    });
  }

  void _resumeAnimation() {
    switch (_phase) {
      case _BreathingPhase.inhale:
        _breathingController.duration = Duration(seconds: _phaseSeconds);
        _breathingController.forward();
      case _BreathingPhase.hold:
        _breathingController.stop();
      case _BreathingPhase.exhale:
        _breathingController.duration = Duration(seconds: _phaseSeconds);
        _breathingController.reverse();
    }
  }

  void _finish() {
    _timer?.cancel();
    _phaseTimer?.cancel();
    if (!mounted) return;
    PauseRecording.finish(context);
  }

  // Composición visual principal.
  @override
  Widget build(BuildContext context) => Scaffold(
    body: Stack(
      fit: StackFit.expand,
      children: [
        Positioned.fill(
          child: Image.asset(
            'assets/images/backgrounds/05_botanical_background_calm_down.png',
            fit: BoxFit.cover,
          ),
        ),
        SafeArea(
          child: Column(
            children: [
              _header(),
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(18, 10, 18, 22),
                  child: Column(
                    children: [
                      _badge(),
                      const SizedBox(height: 18),
                      _visual(),
                      const SizedBox(height: 42),
                      Text(
                        _timerText,

                        style: EunoraTypography.pageTitleStyle.copyWith(
                          color: EunoraTokens.purple700,
                          fontSize: 34,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        _headline,
                        textAlign: TextAlign.center,

                        style: EunoraTypography.pageTitleStyle.copyWith(
                          color: EunoraTokens.purple700,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        _description,
                        textAlign: TextAlign.center,

                        style: EunoraTypography.secondaryStyle.copyWith(
                          color: EunoraTokens.textSecondary,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      const SizedBox(height: 18),

                      Text(
                        'Sigue el ritmo del círculo',
                        style: EunoraTypography.captionStyle.copyWith(
                          color: EunoraTokens.textSecondary,
                        ),
                      ),

                      const SizedBox(height: 22),
                      _primaryButton(),
                      if (_started) ...[
                        const SizedBox(height: 6),
                        TextButton(
                          onPressed: () =>
                              PauseRecording.finish(context, completed: false),

                          child: Text(
                            'Terminar antes',
                            style: EunoraTypography.captionStyle.copyWith(
                              color: EunoraTokens.purple700,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );

  // Secciones visuales en el orden en que aparecen.
  Widget _header() => Padding(
    padding: const EdgeInsets.fromLTRB(10, 4, 18, 0),
    child: Row(
      children: [
        IconButton(
          onPressed: () => Navigator.maybePop(context),
          icon: const Icon(Icons.arrow_back),
        ),

        Expanded(
          child: Text(
            'Respiración guiada',
            style: EunoraTypography.pageTitleStyle.copyWith(
              color: const Color(0xFF102A31),
            ),
          ),
        ),
        const PauseHelpButton(),
      ],
    ),
  );

  Widget _badge() => Container(
    padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 6),
    decoration: BoxDecoration(
      color: EunoraTokens.purple100,
      borderRadius: BorderRadius.circular(14),
    ),
    child: Text(
      'Pausa de 2 minutos',
      style: EunoraTypography.captionStyle.copyWith(
        color: EunoraTokens.purple700,
      ),
    ),
  );

  Widget _visual() => SizedBox(
    width: 300,
    height: 300,
    child: AnimatedBuilder(
      animation: _breathingController,
      builder: (context, child) => Transform.scale(
        scale: .82 + (_breathingController.value * .22),
        child: child,
      ),
      child: Container(
        width: 252,
        height: 252,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: EunoraTokens.purple100.withValues(alpha: .88),
          boxShadow: [
            BoxShadow(
              color: EunoraTokens.purple700.withValues(alpha: .20),
              blurRadius: 32,
              spreadRadius: 14,
            ),
          ],
        ),
        child: Center(
          child: Image.asset(
            _lungsAsset,
            width: 320,
            height: 320,
            fit: BoxFit.contain,
          ),
        ),
      ),
    ),
  );

  Widget _primaryButton() => SizedBox(
    width: double.infinity,
    height: 50,
    child: FilledButton(
      onPressed: _togglePlaying,
      style: FilledButton.styleFrom(
        backgroundColor: EunoraTokens.purple700,
        shape: const StadiumBorder(),
      ),
      child: Text(
        !_started
            ? 'Iniciar'
            : _playing
            ? 'Pausar'
            : 'Reanudar',

        style: EunoraTypography.bodyStyle.copyWith(
          color: Colors.white,
          fontWeight: FontWeight.w600,
        ),
      ),
    ),
  );
}

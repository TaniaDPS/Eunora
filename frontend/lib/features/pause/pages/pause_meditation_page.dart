import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/theme/eunora_tokens.dart';
import '../../../core/theme/eunora_typography.dart';
import '../widgets/pause_recording.dart';

class EunoraPauseMeditationPage extends StatefulWidget {
  const EunoraPauseMeditationPage({super.key});

  @override
  State<EunoraPauseMeditationPage> createState() =>
      _EunoraPauseMeditationPageState();
}

class _EunoraPauseMeditationPageState extends State<EunoraPauseMeditationPage> {
  // Configuración fija y estado.
  static const int _totalSeconds = 300;
  static const String _meditationIconAsset =
      'assets/images/ilustration/meditation.png';

  Timer? _timer;
  int _secondsRemaining = _totalSeconds;
  bool _started = false;
  bool _playing = false;

  // Datos derivados del estado.
  int get _elapsedSeconds => _totalSeconds - _secondsRemaining;

  int get _currentAdviceIndex {
    if (_elapsedSeconds < 60) return 0;
    if (_elapsedSeconds < 120) return 1;
    if (_elapsedSeconds < 195) return 2;
    if (_elapsedSeconds < 270) return 3;
    return 4;
  }

  static const _advice = [
    (
      title: 'Acomódate y llega al momento',
      description: 'Busca una postura cómoda y permite que tu cuerpo se quede tranquilo\n Intenta cerrar tus ojos',
    ),
    (
      title: 'Observa tu respiración',
      description:
          'Siente el aire entrar y salir sin intentar cambiar su ritmo',
    ),
    (
      title: 'Relaja tu cuerpo',
      description:
          'Suelta poco a poco la tensión de tus hombros, mandíbula y manos',
    ),
    (
      title: 'Observa tus pensamientos',
      description:
          'Déjalos pasar sin perseguirlos y vuelve suavemente a tu respiración',
    ),
    (
      title: 'Vuelve poco a poco',
      description:
          'Nota tu entorno y abre los ojos cuando te sientas preparado',
    ),
  ];

  String get _timerText {
    final minutes = _secondsRemaining ~/ 60;
    final seconds = _secondsRemaining % 60;
    return '${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}';
  }

  double get _progress =>
      ((_totalSeconds - _secondsRemaining) / _totalSeconds).clamp(0.0, 1.0);

  // Ciclo de vida.
  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  // Acciones y temporizador.
  Future<void> _start() async {
    if (!await PauseRecording.start(context) || !mounted) return;
    setState(() {
      _started = true;
      _playing = true;
    });
    _startTimer();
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
    } else {
      _timer?.cancel();
    }
  }

  void _startTimer() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || !_playing) return;
      if (_secondsRemaining <= 1) {
        _timer?.cancel();
        _finish();
        return;
      }
      setState(() => _secondsRemaining -= 1);
    });
  }

  void _skip(int seconds) {
    if (!_started) return;
    setState(() {
      _secondsRemaining = (_secondsRemaining - seconds)
          .clamp(1, _totalSeconds)
          .toInt();
    });
  }

  void _rewind(int seconds) {
    if (!_started) return;
    setState(() {
      _secondsRemaining = (_secondsRemaining + seconds)
          .clamp(1, _totalSeconds)
          .toInt();
    });
  }

  void _finish() {
    _timer?.cancel();
    if (!mounted) return;
    PauseRecording.finish(context);
  }

  // Composición visual principal.
  @override
  Widget build(BuildContext context) {
    final advice = _advice[_currentAdviceIndex];

    return Scaffold(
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
                    padding: const EdgeInsets.fromLTRB(18, 8, 18, 22),
                    child: Column(
                      children: [
                        _badge(),
                        const SizedBox(height: 16),
                        _meditationVisual(),
                        const SizedBox(height: 12),
                        Text(
                          _timerText,
                          style: EunoraTypography.pageTitleStyle.copyWith(
                            color: EunoraTokens.purple700,
                            fontSize: 34,
                          ),
                        ),
                        const SizedBox(height: 4),
                        AnimatedSwitcher(
                          duration: const Duration(milliseconds: 250),
                          child: Column(
                            key: ValueKey(_currentAdviceIndex),
                            children: [
                              Text(
                                advice.title,
                                textAlign: TextAlign.center,
                                style: EunoraTypography.pageTitleStyle.copyWith(
                                  color: EunoraTokens.purple700,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                advice.description,
                                textAlign: TextAlign.center,
                                style: EunoraTypography.secondaryStyle.copyWith(
                                  color: EunoraTokens.textSecondary,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 100),
                        _progressBar(),
                        const SizedBox(height: 14),
                        _playerControls(),
                        const SizedBox(height: 14),
                        if (_started)
                          TextButton(
                            onPressed: _finish,
                            child: Text(
                              'Terminar antes',
                              style: EunoraTypography.captionStyle.copyWith(
                                color: EunoraTokens.purple700,
                              ),
                            ),
                          ),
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
  }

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
            'Meditación breve',
            style: EunoraTypography.pageTitleStyle.copyWith(
              color: const Color(0xFF102A31),
            ),
          ),
        ),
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
      'Pausa de 5 minutos',
      style: EunoraTypography.captionStyle.copyWith(
        color: EunoraTokens.purple700,
      ),
    ),
  );

  Widget _meditationVisual() => SizedBox(
    width: 270,
    height: 270,
    child: Image.asset(_meditationIconAsset, fit: BoxFit.contain),
  );

  Widget _progressBar() => ClipRRect(
    borderRadius: BorderRadius.circular(10),
    child: LinearProgressIndicator(
      minHeight: 7,
      value: _progress,
      backgroundColor: EunoraTokens.purple200,
      color: EunoraTokens.purple500,
    ),
  );

  Widget _playerControls() => Row(
    mainAxisAlignment: MainAxisAlignment.center,
    children: [
      IconButton.filledTonal(
        onPressed: _started ? () => _rewind(15) : null,
        icon: const Icon(Icons.skip_previous_rounded),
        style: IconButton.styleFrom(
          backgroundColor: EunoraTokens.neutral200,
          foregroundColor: EunoraTokens.purple700,
          minimumSize: const Size(52, 52),
        ),
      ),
      const SizedBox(width: 18),
      IconButton.filled(
        onPressed: _togglePlaying,
        style: IconButton.styleFrom(
          backgroundColor: EunoraTokens.teal600,
          foregroundColor: Colors.white,
          minimumSize: const Size(68, 68),
        ),
        icon: Icon(
          !_started || !_playing ? Icons.play_arrow : Icons.pause,
          size: 35,
        ),
      ),
      const SizedBox(width: 18),
      IconButton.filledTonal(
        onPressed: _started ? () => _skip(15) : null,
        icon: const Icon(Icons.skip_next_rounded),
        style: IconButton.styleFrom(
          backgroundColor: EunoraTokens.neutral200,
          foregroundColor: EunoraTokens.purple700,
          minimumSize: const Size(52, 52),
        ),
      ),
    ],
  );
}

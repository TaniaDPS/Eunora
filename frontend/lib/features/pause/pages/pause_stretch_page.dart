import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/theme/eunora_tokens.dart';
import '../../../core/theme/eunora_typography.dart';
import '../widgets/pause_recording.dart';

import 'package:flutter/foundation.dart';

class EunoraPauseStretchPage extends StatefulWidget {
  const EunoraPauseStretchPage({super.key});

  @override
  State<EunoraPauseStretchPage> createState() => _EunoraPauseStretchPageState();
}

class _EunoraPauseStretchPageState extends State<EunoraPauseStretchPage> {
  // Contenido fijo de la actividad.
  static const _backgroundAsset =
      'assets/images/backgrounds/05_botanical_background_move.png';
  static const _stretchImages = [
    'assets/images/ilustration/relax.png',
    'assets/images/ilustration/stretch_neck.png',
    'assets/images/ilustration/stretch_back.png',
  ];
  static const _steps = [
    (
      'Suelta los hombros',
      'Inhala, sube los hombros y suéltalos despacio al exhalar.',
    ),
    (
      'Relaja el cuello',
      'Inclina suavemente la cabeza hacia cada lado sin forzar.',
    ),
    (
      'Alarga la espalda',
      'Estira la espalda con calma y vuelve lentamente al centro.',
    ),
  ];
  static const _stepSeconds = 60;

  // Estado y temporizador.
  Timer? _timer;
  int _step = 0;
  int _remaining = _stepSeconds;
  bool _started = false;
  bool _paused = false;

  // Datos derivados del estado.
  String get _timeText =>
      '${(_remaining ~/ 60).toString().padLeft(2, '0')}:${(_remaining % 60).toString().padLeft(2, '0')}';

  // Ciclo de vida.
  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  // Acciones del usuario.
  Future<void> _start() async {
    if (!await PauseRecording.start(context) || !mounted) return;
    setState(() {
      _started = true;
      _paused = false;
    });
    _runTimer();
  }

  void _runTimer() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || _paused || PauseRecording.of(context)?.helpOpen == true) {
        return;
      }
      if (_remaining <= 1) {
        _timer?.cancel();
        setState(() => _remaining = 0);
        PauseRecording.playing(context, false);
        return;
      }
      setState(() => _remaining--);
    });
  }

  void _togglePause() {
    if (!_started || _remaining == 0) return;
    setState(() => _paused = !_paused);
    PauseRecording.playing(context, !_paused);
    if (!_paused) _runTimer();
  }

  void _debugAdvance() {
    if (!kDebugMode || !_started) return;
    _timer?.cancel();
    setState(() => _remaining = 0);
    _continueStep();
  }

  void _continueStep() {
    if (!_started || _remaining > 0) return;
    if (_step == _steps.length - 1) {
      PauseRecording.finish(context);
      return;
    }
    setState(() {
      _step++;
      _remaining = _stepSeconds;
      _paused = false;
    });
    PauseRecording.playing(context, true);
    _runTimer();
  }

  // Composición visual principal.
  @override
  Widget build(BuildContext context) {
    final current = _steps[_step];
    return Scaffold(
      backgroundColor: EunoraTokens.background,
      body: Stack(
        fit: StackFit.expand,
        children: [
          Image.asset(
            _backgroundAsset,
            fit: BoxFit.cover,
            errorBuilder: (_, _, _) =>
                const ColoredBox(color: EunoraTokens.teal50),
          ),
          SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(32, 12, 32, 20),
              child: Column(
                children: [
                  _header(context),
                  const SizedBox(height: 22),
                  _pill('Paso ${_step + 1} de ${_steps.length}'),
                  const SizedBox(height: 18),
                  _imagePlaceholder(_stretchImages[_step]),
                  const SizedBox(height: 18),
                  Text(
                    current.$1,
                    textAlign: TextAlign.center,
                    style: EunoraTypography.pageTitleStyle.copyWith(
                      color: EunoraTokens.ink,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    current.$2,
                    textAlign: TextAlign.center,
                    style: EunoraTypography.captionStyle.copyWith(
                      color: EunoraTokens.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 20),
                  _timerChip(),
                  const SizedBox(height: 12),
                  _dots(),
                  const SizedBox(height: 28),
                  _primaryButton(),
                  const SizedBox(height: 10),
                  _pauseButton(),
                  const SizedBox(height: 12),
                  TextButton(
                    onPressed: _started
                        ? () => PauseRecording.finish(context, completed: false)
                        : null,
                    child: const Text('Terminar antes'),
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
  Widget _header(BuildContext context) => Row(
    children: [
      IconButton(
        onPressed: () => Navigator.of(context).maybePop(),
        icon: const Icon(Icons.arrow_back),
        color: EunoraTokens.ink,
      ),
      const SizedBox(width: 4),
      Flexible(
        child: Text(
          'Estiramiento suave',
          style: EunoraTypography.sectionTitleStyle.copyWith(
            color: EunoraTokens.ink,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
      PauseHelpButton(onDebugAdvance: _debugAdvance),
    ],
  );

  Widget _pill(String text) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 6),
    decoration: BoxDecoration(
      color: EunoraTokens.blue100,
      borderRadius: BorderRadius.circular(20),
    ),
    child: Text(
      text,
      style: EunoraTypography.captionStyle.copyWith(
        color: EunoraTokens.blue700,
        fontWeight: FontWeight.w700,
      ),
    ),
  );

  Widget _imagePlaceholder(String asset) => AspectRatio(
    aspectRatio: 1.18,
    child: ClipRRect(
      borderRadius: BorderRadius.circular(22),
      child: Image.asset(
        asset,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => Container(
          color: EunoraTokens.blue100,
          alignment: Alignment.center,
          child: const Icon(
            Icons.image_outlined,
            size: 64,
            color: EunoraTokens.blue500,
          ),
        ),
      ),
    ),
  );

  Widget _timerChip() => Container(
    padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
    decoration: BoxDecoration(
      color: EunoraTokens.blue100,
      borderRadius: BorderRadius.circular(24),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,

      children: [
        Image.asset(
          'assets/icons/features/clock.png',
          width: 24,
          height: 24,
          fit: BoxFit.contain,
        ),
        const SizedBox(width: 8),
        Text(
          _timeText,
          style: EunoraTypography.pageTitleStyle.copyWith(
            color: EunoraTokens.ink,
          ),
        ),
      ],
    ),
  );

  Widget _dots() => Row(
    mainAxisAlignment: MainAxisAlignment.center,
    children: List.generate(
      _steps.length,
      (index) => Container(
        width: 18,
        height: 18,
        margin: const EdgeInsets.symmetric(horizontal: 8),
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: index == _step
              ? EunoraTokens.blue400
              : EunoraTokens.neutral300,
        ),
      ),
    ),
  );

  Widget _primaryButton() => SizedBox(
    width: double.infinity,
    height: 48,
    child: FilledButton(
      onPressed: !_started ? _start : (_remaining == 0 ? _continueStep : null),
      style: FilledButton.styleFrom(
        backgroundColor: EunoraTokens.blue500,
        foregroundColor: Colors.white,
      ),
      child: Text(
        !_started
            ? 'Iniciar'
            : (_remaining == 0
                  ? (_step == _steps.length - 1 ? 'Terminar' : 'Continuar')
                  : 'Continúa estirando'),
      ),
    ),
  );

  Widget _pauseButton() => SizedBox(
    width: double.infinity,
    height: 48,
    child: OutlinedButton(
      onPressed: _started && _remaining > 0 ? _togglePause : null,
      style: OutlinedButton.styleFrom(
        foregroundColor: EunoraTokens.blue500,
        side: const BorderSide(color: EunoraTokens.blue400),
      ),
      child: Text(_paused ? 'Reanudar' : 'Pausar'),
    ),
  );
}

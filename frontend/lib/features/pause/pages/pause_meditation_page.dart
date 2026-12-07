import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';

import '../../../core/theme/eunora_tokens.dart';
import '../../../core/theme/eunora_typography.dart';
import '../widgets/pause_recording.dart';

class EunoraPauseMeditationPage extends StatefulWidget {
  const EunoraPauseMeditationPage({super.key});

  @override
  State<EunoraPauseMeditationPage> createState() =>
      _EunoraPauseMeditationPageState();
}

class _EunoraPauseMeditationPageState extends State<EunoraPauseMeditationPage>
    with WidgetsBindingObserver {
  static const _totalSeconds = 300;
  final _player = AudioPlayer();
  final _clock = Stopwatch();
  Timer? _ticker;
  Timer? _previewTimer;
  StreamSubscription<PlayerState>? _stateSubscription;
  StreamSubscription<PlayerException>? _errorSubscription;
  int _elapsedSeconds = 0;
  int? _previewAdviceIndex;
  int _operation = 0;
  bool _started = false;
  bool _playing = false;
  bool _busy = false;
  bool _finishing = false;
  bool _muted = false;
  bool _audioReady = false;
  bool _audioFailed = false;

  static const _advice = [
    (
      title: 'Acomódate y llega al momento',
      description: 'Busca una postura cómoda. Mantén los ojos abiertos y una mirada suave para leer las indicaciones. \n\n Puedes realizar una meditación personal con ojos cerrados si gustas.',
    ),
    (
      title: 'Observa tu respiración',
      description: 'Nota cómo entra y sale el aire. Respira a tu ritmo, sin forzar ni intentar hacerlo perfecto.',
    ),
    (
      title: 'Suelta un poco la tensión',
      description: 'Observa tus hombros, mandíbula y manos. Si puedes, aflójalos suavemente y siente el apoyo de tu cuerpo.',
    ),
    (
      title: 'Da espacio a tus pensamientos',
      description: 'Si aparece un pensamiento, reconócelo sin resolverlo ahora. Vuelve con amabilidad a tu respiración.',
    ),
    (
      title: 'Vuelve a tu entorno',
      description: 'Mira a tu alrededor y mueve suavemente las manos. Nota cómo estás, sin exigirte sentir algo diferente.',
    ),
  ];

  int get _adviceIndex {
    if (_previewAdviceIndex != null) return _previewAdviceIndex!;
    if (_elapsedSeconds < 15) return 0;
    if (_elapsedSeconds < 90) return 1;
    if (_elapsedSeconds < 165) return 2;
    if (_elapsedSeconds < 270) return 3;
    return 4;
  }

  String get _timerText {
    final remaining = _totalSeconds - _elapsedSeconds;
    return '${remaining ~/ 60}:${(remaining % 60).toString().padLeft(2, '0')}';
  }

  String get _musicStatus {
    if (_audioFailed) return 'Música no disponible · puedes seguir en silencio';
    if (_muted) return 'Música silenciada';
    if (_busy) return 'Preparando la pausa…';
    if (!_started) return 'Música de fondo al iniciar';
    if (!_playing) return 'Música en pausa';
    if (_player.processingState == ProcessingState.completed) {
      return 'La música terminó · continúa a tu ritmo';
    }
    if (_player.playing && _player.processingState == ProcessingState.ready) {
      return 'Música de fondo reproduciéndose';
    }
    return 'Preparando la música…';
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _stateSubscription = _player.playerStateStream.listen((state) {
      if (!mounted || _finishing) return;
      if (state.playing && !_playing && !_busy) {
        unawaited(_pauseAudio());
      } else if (!state.playing &&
          _playing &&
          !_busy &&
          !_audioFailed &&
          state.processingState == ProcessingState.ready) {
        _pause();
      }
      if (mounted) setState(() {});
    });
    _errorSubscription = _player.errorStream.listen((_) => _audioError());
    _ticker = Timer.periodic(const Duration(milliseconds: 200), (_) {
      if (!mounted || !_playing || _finishing) return;
      final seconds = _clock.elapsed.inSeconds.clamp(0, _totalSeconds);
      if (seconds != _elapsedSeconds) {
        setState(() => _elapsedSeconds = seconds);
      }
      if (seconds == _totalSeconds) unawaited(_finish(completed: true));
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed && mounted) _pause();
  }

  Future<void> _pauseAudio() async {
    try {
      await _player.pause();
    } catch (_) {
      if (mounted) setState(() => _audioFailed = true);
    }
  }

  void _pause() {
    _operation++;
    _clock.stop();
    _playing = false;
    if (mounted) {
      PauseRecording.playing(context, false);
      setState(() {});
    }
    unawaited(_pauseAudio());
  }

  void _audioError() {
    if (!mounted || _finishing || _audioFailed) return;
    setState(() => _audioFailed = true);
    unawaited(_pauseAudio());
  }

  Future<void> _playAudio() async {
    try {
      await _player.play();
      if (mounted &&
          _playing &&
          !_player.playing &&
          _player.processingState != ProcessingState.completed) {
        _pause();
      }
    } catch (_) {
      _audioError();
    }
  }

  Future<void> _resume() async {
    if (_busy || _finishing) return;
    final operation = ++_operation;
    setState(() => _busy = true);
    try {
      if (!_started) {
        final started = await PauseRecording.start(context);
        if (!mounted) return;
        if (!started) return;
        _started = true;
        PauseRecording.playing(context, false);
      }
      if (operation != _operation || !mounted) return;
      if (!_audioReady && !_audioFailed) {
        try {
          await _player.setAsset('assets/audio/meditacion.mp3');
          _audioReady = true;
        } catch (_) {
          _audioFailed = true;
        }
      }
      if (!mounted || operation != _operation) return;
      if (_audioReady && !_audioFailed) {
        try {
          await _player.setVolume(_muted ? 0 : 0.65);
        } catch (_) {
          _audioFailed = true;
        }
      }
      if (!mounted || operation != _operation) return;
      setState(() => _playing = true);
      _clock.start();
      PauseRecording.playing(context, true);
      if (_audioReady &&
          !_audioFailed &&
          _player.processingState != ProcessingState.completed) {
        unawaited(_playAudio());
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _toggleMute() async {
    if (_busy || _finishing || _audioFailed) return;
    setState(() => _muted = !_muted);
    if (!_audioReady) return;
    try {
      await _player.setVolume(_muted ? 0 : 0.65);
    } catch (_) {
      _audioError();
    }
  }

  void _openHelp() {
    _pause();
    PauseRecording.of(context)?.openHelp();
  }

  Future<void> _finish({required bool completed}) async {
    if (_busy || _finishing) return;
    setState(() => _finishing = true);
    _operation++;
    _clock.stop();
    _playing = false;
    PauseRecording.playing(context, false);
    await _pauseAudio();
    if (!mounted) return;
    try {
      await PauseRecording.finish(context, completed: completed);
    } finally {
      if (mounted) setState(() => _finishing = false);
    }
  }

  @override
  void dispose() {
    _operation++;
    WidgetsBinding.instance.removeObserver(this);
    _ticker?.cancel();
    _clock.stop();
    unawaited(_stateSubscription?.cancel());
    unawaited(_errorSubscription?.cancel());
    unawaited(_player.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final advice = _advice[_adviceIndex];
    final disabled = _busy || _finishing;
    return PopScope(
      onPopInvokedWithResult: (didPop, result) {
        if (mounted) _pause();
      },
      child: Scaffold(
        body: Stack(
          fit: StackFit.expand,
          children: [
            Image.asset(
              'assets/images/backgrounds/05_botanical_background_calm_down.png',
              fit: BoxFit.cover,
            ),
            SafeArea(
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    child: Row(
                      children: [
                        IconButton(
                          tooltip: 'Volver',
                          onPressed: disabled
                              ? null
                              : () => _finish(completed: false),
                          icon: const Icon(Icons.arrow_back),
                        ),
                        Expanded(
                          child: Text(
                            'Meditación breve',
                            style: EunoraTypography.sectionTitleStyle.copyWith(
                              color: EunoraTokens.ink,
                            ),
                          ),
                        ),
                        Semantics(
                          button: true,
                          label: 'Ayuda de la pausa',
                          child: InkWell(
                            borderRadius: BorderRadius.circular(24),
                            onTap: disabled ? null : _openHelp,
                            onLongPress: kDebugMode && _started && !disabled
                                ? () => _finish(completed: true)
                                : null,
                            child: const SizedBox(
                              width: 48,
                              height: 48,
                              child: Icon(
                                Icons.help_outline,
                                color: EunoraTokens.purple700,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: LayoutBuilder(
                      builder: (context, constraints) => SingleChildScrollView(
                        padding: const EdgeInsets.symmetric(horizontal: 20),
                        child: ConstrainedBox(
                          constraints: BoxConstraints(
                            minHeight: constraints.maxHeight,
                          ),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Text(
                                'Pausa de 5 minutos',
                                style: EunoraTypography.captionStyle.copyWith(
                                  color: EunoraTokens.purple700,
                                ),
                              ),
                              const SizedBox(height: 8),
                              Image.asset(
                                'assets/images/ilustration/meditation.png',
                                height: (constraints.maxHeight * .4).clamp(
                                  110.0,
                                  230.0,
                                ),
                                fit: BoxFit.contain,
                                excludeFromSemantics: true,
                              ),
                              const SizedBox(height: 8),
                              TextButton.icon(
                                onPressed: disabled
                                    ? null
                                    : () {
                                        _previewTimer?.cancel();
                                        setState(() {
                                          _previewAdviceIndex =
                                              (_adviceIndex + 1) %
                                              _advice.length;
                                        });
                                        _previewTimer = Timer(
                                          const Duration(seconds: 5),
                                          () {
                                            if (mounted) {
                                              setState(
                                                () =>
                                                    _previewAdviceIndex = null,
                                              );
                                            }
                                          },
                                        );
                                      },
                                icon: const Icon(
                                  Icons.skip_next_rounded,
                                  size: 18,
                                ),
                                label: const Text('Ver siguiente guía'),
                                style: TextButton.styleFrom(
                                  foregroundColor: EunoraTokens.purple700,
                                  textStyle: EunoraTypography.captionStyle,
                                  visualDensity: VisualDensity.compact,
                                ),
                              ),
                              Text(
                                _timerText,
                                style: EunoraTypography.pageTitleStyle.copyWith(
                                  color: EunoraTokens.purple700,
                                  fontSize: 32,
                                ),
                              ),
                              const SizedBox(height: 14),
                              Container(
                                width: double.infinity,
                                padding: const EdgeInsets.all(18),
                                decoration: BoxDecoration(
                                  color: Colors.white.withValues(alpha: .92),
                                  borderRadius: BorderRadius.circular(22),
                                  border: Border.all(
                                    color: EunoraTokens.purple200,
                                  ),
                                ),
                                child: AnimatedSwitcher(
                                  duration:
                                      MediaQuery.of(context).disableAnimations
                                      ? Duration.zero
                                      : const Duration(milliseconds: 250),
                                  switchInCurve: Curves.easeOut,
                                  switchOutCurve: Curves.easeIn,
                                  child: ConstrainedBox(
                                    key: ValueKey(_adviceIndex),
                                    constraints: const BoxConstraints(
                                      minHeight: 112,
                                    ),
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      children: [
                                        Text(
                                          advice.title,
                                          textAlign: TextAlign.center,
                                          style: EunoraTypography
                                              .sectionTitleStyle
                                              .copyWith(
                                                color: EunoraTokens.purple700,
                                                fontWeight: FontWeight.w700,
                                              ),
                                        ),
                                        const SizedBox(height: 8),
                                        Text(
                                          advice.description,
                                          textAlign: TextAlign.center,
                                          style: EunoraTypography.bodyStyle
                                              .copyWith(
                                                color:
                                                    EunoraTokens.textSecondary,
                                                height: 1.4,
                                              ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 12),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 10, 20, 4),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(10),
                          child: LinearProgressIndicator(
                            value: _elapsedSeconds / _totalSeconds,
                            minHeight: 6,
                            semanticsLabel: 'Progreso de la meditación',
                            semanticsValue:
                                '${(_elapsedSeconds / _totalSeconds * 100).round()} %',
                            backgroundColor: EunoraTokens.purple200,
                            color: EunoraTokens.purple500,
                          ),
                        ),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Icon(
                              _muted || _audioFailed
                                  ? Icons.volume_off_outlined
                                  : Icons.music_note_outlined,
                              color: EunoraTokens.purple700,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                _musicStatus,
                                style: EunoraTypography.captionStyle.copyWith(
                                  color: EunoraTokens.textSecondary,
                                ),
                              ),
                            ),
                            IconButton(
                              tooltip: _muted ? 'Activar sonido' : 'Silenciar',
                              onPressed: disabled || _audioFailed
                                  ? null
                                  : _toggleMute,
                              icon: Icon(
                                _muted ? Icons.volume_off : Icons.volume_up,
                                color: EunoraTokens.purple700,
                              ),
                            ),
                          ],
                        ),
                        FilledButton.icon(
                          onPressed: disabled
                              ? null
                              : () {
                                  if (_playing) {
                                    _pause();
                                  } else {
                                    unawaited(_resume());
                                  }
                                },
                          style: FilledButton.styleFrom(
                            backgroundColor: EunoraTokens.purple500,
                            foregroundColor: Colors.white,
                            minimumSize: const Size.fromHeight(48),
                          ),
                          icon: Icon(_playing ? Icons.pause : Icons.play_arrow),
                          label: Text(
                            _busy
                                ? 'Preparando…'
                                : !_started
                                ? 'Iniciar'
                                : _playing
                                ? 'Pausar'
                                : 'Continuar',
                          ),
                        ),
                        TextButton(
                          onPressed: disabled
                              ? null
                              : () => _finish(completed: false),
                          child: Text(
                            _started ? 'Terminar antes' : 'Volver',
                            style: const TextStyle(
                              color: EunoraTokens.purple700,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

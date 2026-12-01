import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/theme/eunora_tokens.dart';
import '../data/pause_catalog_data.dart';
import '../models/pause_models.dart';

part '../widgets/activity/pause_activity_widgets.dart';

enum BreathingPhase { inhale, hold, exhale }

class EunoraPauseActivityPage extends StatefulWidget {
  const EunoraPauseActivityPage({super.key, required this.kind});

  final PauseKind kind;

  @override
  State<EunoraPauseActivityPage> createState() =>
      _EunoraPauseActivityPageState();
}

class _EunoraPauseActivityPageState extends State<EunoraPauseActivityPage>
    with SingleTickerProviderStateMixin {
  // Controladores y estado de la pausa.
  late final AnimationController _breathingController;
  Timer? _timer;
  Timer? _breathingTimer;
  final TextEditingController _note = TextEditingController();

  int _step = 0;
  late int _secondsRemaining;
  bool _started = false;
  bool _playing = false;
  BreathingPhase _breathingPhase = BreathingPhase.inhale;
  int _breathingPhaseSeconds = 4;
  String? _selectedSensory;
  String? _selectedEnvironment;
  final Set<int> _screenBreakChecks = {};
  final Set<String> _selectedZones = {};

  // Datos derivados del tipo y estado actual.
  String get _backgroundAsset => switch (widget.kind) {
    PauseKind.breathing =>
      'assets/images/backgrounds/05_botanical_background_calm_down.png',
    PauseKind.meditation =>
      'assets/images/backgrounds/05_botanical_background_calm_down.png',
    PauseKind.sensory =>
      'assets/images/backgrounds/05_botanical_background_clear.png',
    PauseKind.mentalDump =>
      'assets/images/backgrounds/05_botanical_background_clear.png',
    PauseKind.stretch =>
      'assets/images/backgrounds/05_botanical_background_move.png',
    PauseKind.walk =>
      'assets/images/backgrounds/05_botanical_background_move.png',
    PauseKind.emotion =>
      'assets/images/backgrounds/05_botanical_background_feel.png',
    PauseKind.situation =>
      'assets/images/backgrounds/05_botanical_background_feel.png',
    PauseKind.screenBreak =>
      'assets/images/backgrounds/05_botanical_background_desconnect.png',
    PauseKind.environment =>
      'assets/images/backgrounds/05_botanical_background_desconnect.png',
  };

  PauseSpec get _spec => pauseSpecs[widget.kind.index];

  bool get _isBreathing => widget.kind == PauseKind.breathing;

  String get _badge => switch (widget.kind) {
    PauseKind.breathing => 'Pausa de 2 minutos',
    PauseKind.meditation => 'Pausa de 5 minutos',
    PauseKind.sensory => 'Pausa 5-4-3-2-1',
    PauseKind.mentalDump => '3 minutos sugeridos',
    PauseKind.stretch => 'Paso ${(_step + 1).clamp(1, 3)} de 3',
    PauseKind.walk => 'Caminata de 10 minutos',
    PauseKind.emotion => 'Paso ${(_step + 1).clamp(1, 3)} de 3',
    PauseKind.situation => 'Paso ${(_step + 1).clamp(1, 3)} de 3',
    PauseKind.screenBreak => 'Descanso de 5 minutos',
    PauseKind.environment => 'Pausa de 5 minutos',
  };

  String get _headline {
    if (_isBreathing) {
      return switch (_breathingPhase) {
        BreathingPhase.inhale => 'Inhala lentamente',
        BreathingPhase.hold => 'Mantén el aire',
        BreathingPhase.exhale => 'Exhala lentamente',
      };
    }
    if (widget.kind == PauseKind.sensory) {
      return const [
        'Encuentra 5 cosas que puedas ver',
        'Nota 4 cosas que puedas tocar',
        'Escucha 3 sonidos a tu alrededor',
        'Reconoce 2 aromas',
        'Nota 1 sabor o sensación',
      ][_step.clamp(0, 4)];
    }
    if (widget.kind == PauseKind.stretch) {
      return const [
        'Suelta los hombros',
        'Estira suavemente',
        'Respira y afloja',
      ][_step.clamp(0, 2)];
    }
    if (widget.kind == PauseKind.emotion) {
      return const [
        '¿Dónde lo notas?',
        '¿Qué emoción se acerca?',
        '¿Qué necesitas ahora?',
      ][_step.clamp(0, 2)];
    }
    if (widget.kind == PauseKind.situation) {
      return const [
        '¿Qué ocurrió?',
        '¿Qué pensaste?',
        '¿Qué necesitas ahora?',
      ][_step.clamp(0, 2)];
    }
    if (widget.kind == PauseKind.screenBreak) {
      return 'Aleja la mirada de la pantalla';
    }
    if (widget.kind == PauseKind.environment) return 'Prueba un cambio pequeño';
    return _spec.headline;
  }

  String get _description {
    if (_isBreathing) {
      return switch (_breathingPhase) {
        BreathingPhase.inhale => 'Inhala por la nariz durante 4 segundos',
        BreathingPhase.hold => 'Mantén el aire durante 2 segundos',
        BreathingPhase.exhale => 'Exhala por la boca durante 6 segundos',
      };
    }
    if (widget.kind == PauseKind.screenBreak) {
      return 'Completa estos pasos en la misma pantalla, sin volver a mirar el teléfono.';
    }
    if (widget.kind == PauseKind.environment) {
      return 'Elige un cambio posible y hazlo antes de continuar.';
    }
    return _spec.description;
  }

  bool get _showsTimer => const {
    PauseKind.breathing,
    PauseKind.meditation,
    PauseKind.stretch,
    PauseKind.walk,
  }.contains(widget.kind);

  String get _timerText {
    final minutes = _secondsRemaining ~/ 60;
    final seconds = _secondsRemaining % 60;
    return '${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}';
  }

  // Ciclo de vida.
  @override
  void initState() {
    super.initState();
    _secondsRemaining = switch (widget.kind) {
      PauseKind.breathing => 120,
      PauseKind.meditation => 300,
      PauseKind.stretch => 180,
      PauseKind.walk => 600,
      PauseKind.screenBreak => 300,
      PauseKind.environment => 300,
      _ => 0,
    };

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
    _breathingTimer?.cancel();
    _breathingController.dispose();
    _note.dispose();
    super.dispose();
  }

  // Acciones, temporizadores y navegación.
  void _startPause() {
    setState(() {
      _started = true;
      _playing = true;
    });

    if (_secondsRemaining > 0) _startTimer();
    if (_isBreathing) _startBreathingCycle();
    if (_isBreathing) _breathingController.forward();
  }

  void _togglePlaying() {
    if (!_started) {
      _startPause();
      return;
    }

    setState(() => _playing = !_playing);
    if (_playing) {
      if (_secondsRemaining > 0) _startTimer();
      if (_isBreathing) {
        _startBreathingCycle();
        _resumeBreathingAnimation();
      }
    } else {
      _timer?.cancel();
      _breathingTimer?.cancel();
      _breathingController.stop();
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

  void _startBreathingCycle() {
    _breathingTimer?.cancel();
    _breathingTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || !_playing) return;

      setState(() {
        _breathingPhaseSeconds -= 1;
        if (_breathingPhaseSeconds > 0) return;

        switch (_breathingPhase) {
          case BreathingPhase.inhale:
            _breathingPhase = BreathingPhase.hold;
            _breathingPhaseSeconds = 2;
            _breathingController.stop();
          case BreathingPhase.hold:
            _breathingPhase = BreathingPhase.exhale;
            _breathingPhaseSeconds = 6;
            _breathingController.duration = const Duration(seconds: 6);
            _breathingController.reverse();
          case BreathingPhase.exhale:
            _breathingPhase = BreathingPhase.inhale;
            _breathingPhaseSeconds = 4;
            _breathingController.duration = const Duration(seconds: 4);
            _breathingController.forward(from: 0);
        }
      });
    });
  }

  void _resumeBreathingAnimation() {
    switch (_breathingPhase) {
      case BreathingPhase.inhale:
        _breathingController.duration = Duration(
          seconds: _breathingPhaseSeconds,
        );
        _breathingController.forward();
      case BreathingPhase.hold:
        _breathingController.stop();
      case BreathingPhase.exhale:
        _breathingController.duration = Duration(
          seconds: _breathingPhaseSeconds,
        );
        _breathingController.reverse();
    }
  }

  void _finish() {
    _timer?.cancel();
    _breathingTimer?.cancel();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Pausa registrada. Gracias por este momento.'),
      ),
    );
    Navigator.pop(context);
  }

  void _selectSensory(String value) {
    setState(() => _selectedSensory = value);
  }

  void _setScreenBreakCheck(int index, bool value) {
    setState(() {
      if (value) {
        _screenBreakChecks.add(index);
      } else {
        _screenBreakChecks.remove(index);
      }
    });
  }

  void _selectEnvironment(String value) {
    setState(() => _selectedEnvironment = value);
  }

  void _toggleEmotionValue(String value) {
    setState(() {
      if (_selectedZones.contains(value)) {
        _selectedZones.remove(value);
      } else {
        _selectedZones.add(value);
      }
    });
  }

  void _handlePrimaryAction() {
    if (!_started) {
      _startPause();
      return;
    }
    if (widget.kind == PauseKind.sensory) {
      if (_step == 4) {
        _finish();
      } else {
        setState(() {
          _step += 1;
          _selectedSensory = null;
        });
      }
      return;
    }
    if (widget.kind == PauseKind.screenBreak ||
        widget.kind == PauseKind.environment) {
      _finish();
      return;
    }
    if (widget.kind == PauseKind.stretch) {
      if (_step == 2) {
        _finish();
      } else {
        setState(() => _step += 1);
      }
      return;
    }
    if (widget.kind == PauseKind.emotion ||
        widget.kind == PauseKind.situation) {
      if (_step == 2) {
        _finish();
      } else {
        setState(() {
          _step += 1;
          _selectedZones.clear();
          _note.clear();
        });
      }
      return;
    }
    _togglePlaying();
  }

  // Composición visual principal.
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Stack(
        fit: StackFit.expand,
        children: [
          Positioned.fill(
            child: Image.asset(_backgroundAsset, fit: BoxFit.cover),
          ),
          ColoredBox(color: Colors.white.withValues(alpha: .18)),
          SafeArea(
            child: Column(
              children: [
                _header(),
                Expanded(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(18, 10, 18, 24),
                    child: Column(
                      children: [
                        _badgeWidget(),
                        const SizedBox(height: 18),
                        _HeroVisual(
                          spec: _spec,
                          breathingAnimation: _breathingController,
                        ),
                        const SizedBox(height: 52),
                        if (_showsTimer) ...[
                          Text(
                            _timerText,
                            style: TextStyle(
                              color: _spec.color,
                              fontSize: 34,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 8),
                        ],
                        Text(
                          _headline,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: _spec.color,
                            fontSize: 23,
                            height: 1.15,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          _description,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: EunoraTokens.textSecondary,
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                        const SizedBox(height: 20),
                        _interactiveContent(),
                        const SizedBox(height: 22),
                        _controls(),
                        const SizedBox(height: 6),
                        if (_started &&
                            const {
                              PauseKind.breathing,
                              PauseKind.meditation,
                              PauseKind.stretch,
                              PauseKind.walk,
                            }.contains(widget.kind))
                          TextButton(
                            onPressed: _finish,
                            child: const Text('Terminar antes'),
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
            _spec.title,
            style: const TextStyle(
              color: Color(0xFF102A31),
              fontSize: 16,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    ),
  );

  Widget _badgeWidget() => Container(
    padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 6),
    decoration: BoxDecoration(
      color: _spec.softColor,
      borderRadius: BorderRadius.circular(14),
    ),
    child: Text(_badge, style: TextStyle(color: _spec.color, fontSize: 10)),
  );

  Widget _interactiveContent() {
    switch (widget.kind) {
      case PauseKind.breathing:
        return const Text(
          'Sigue el ritmo del círculo',
          style: TextStyle(color: EunoraTokens.textSecondary, fontSize: 12),
        );
      case PauseKind.sensory:
        return _sensoryContent();
      case PauseKind.screenBreak:
        return _screenBreakContent();
      case PauseKind.environment:
        return _environmentContent();
      case PauseKind.mentalDump:
        return TextField(
          controller: _note,
          minLines: 6,
          maxLines: 9,
          decoration: InputDecoration(
            hintText: 'Tengo dando vueltas...',
            filled: true,
            fillColor: Colors.white.withValues(alpha: .88),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(16),
              borderSide: BorderSide(color: _spec.color),
            ),
          ),
        );
      case PauseKind.emotion:
        return _emotionContent();
      case PauseKind.situation:
        return TextField(
          controller: _note,
          minLines: 5,
          maxLines: 8,
          decoration: InputDecoration(
            hintText: 'Escribe aquí...',
            filled: true,
            fillColor: Colors.white.withValues(alpha: .9),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: BorderSide(color: _spec.color),
            ),
          ),
        );
      case PauseKind.meditation:
      case PauseKind.stretch:
      case PauseKind.walk:
        return const SizedBox.shrink();
    }
  }

  Widget _sensoryContent() {
    const options = [
      ['Un objeto', 'Un color', 'Una forma'],
      ['La textura de tu ropa', 'Tus pies en el suelo', 'La temperatura'],
      ['Una voz', 'Un sonido lejano', 'Un sonido cercano'],
      ['Un aroma agradable', 'El aire', 'No noto ninguno'],
      ['Un sabor', 'Tu respiración', 'Otra sensación'],
    ];
    final current = options[_step];
    return Column(
      children: [
        // Espacio reservado para el banner de Figma de esta pausa.
        Container(
          width: double.infinity,
          height: 84,
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: .44),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: _spec.color.withValues(alpha: .22)),
          ),
          alignment: Alignment.center,
          child: Icon(Icons.visibility_outlined, size: 34, color: _spec.color),
        ),
        const SizedBox(height: 14),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          alignment: WrapAlignment.center,
          children: current
              .map(
                (label) => ChoiceChip(
                  label: Text(label, textAlign: TextAlign.center),
                  selected: _selectedSensory == label,
                  onSelected: (_) => _selectSensory(label),
                  selectedColor: _spec.softColor,
                  side: BorderSide(color: _spec.color.withValues(alpha: .5)),
                  labelStyle: TextStyle(color: _spec.color, fontSize: 11),
                ),
              )
              .toList(),
        ),
      ],
    );
  }

  Widget _screenBreakContent() {
    const items = [
      'Deja el teléfono boca abajo',
      'Mira un punto lejano durante unos segundos',
      'Respira y observa tu entorno',
      'Vuelve cuando te sientas listo',
    ];
    return _ChecklistCard(
      items: items,
      checked: _screenBreakChecks,
      color: _spec.color,
      softColor: _spec.softColor,
      onChanged: _setScreenBreakCheck,
    );
  }

  Widget _environmentContent() {
    const options = [
      'Otra habitación',
      'Ventana o exterior',
      'Un lugar con luz',
    ];
    return Column(
      children: [
        // Espacio reservado para reemplazar por el icono de ambiente de Figma.
        Container(
          width: 118,
          height: 118,
          decoration: BoxDecoration(
            color: _spec.softColor,
            shape: BoxShape.circle,
          ),
          child: Icon(
            Icons.door_front_door_outlined,
            size: 54,
            color: _spec.color,
          ),
        ),
        const SizedBox(height: 14),
        ...options.map(
          (option) => Padding(
            padding: const EdgeInsets.only(bottom: 9),
            child: _SelectableTile(
              label: option,
              selected: _selectedEnvironment == option,
              color: _spec.color,
              softColor: _spec.softColor,
              onTap: () => _selectEnvironment(option),
            ),
          ),
        ),
      ],
    );
  }

  Widget _emotionContent() {
    final values = _step == 0
        ? [
            'Cabeza o mandíbula',
            'Garganta',
            'Pecho',
            'Estómago',
            'Hombros o cuello',
          ]
        : _step == 1
        ? ['Alegría', 'Calma', 'Tristeza', 'Enojo', 'Miedo', 'Cansancio']
        : [
            'Descansar',
            'Hablar con alguien',
            'Moverme',
            'Respirar',
            'Estar a solas',
          ];
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      alignment: WrapAlignment.center,
      children: values
          .map(
            (value) => FilterChip(
              label: Text(value),
              selected: _selectedZones.contains(value),
              onSelected: (_) => _toggleEmotionValue(value),
              selectedColor: _spec.softColor,
              side: BorderSide(color: _spec.color.withValues(alpha: .5)),
            ),
          )
          .toList(),
    );
  }

  Widget _controls() {
    if (widget.kind == PauseKind.mentalDump) {
      return Column(
        children: [
          _PrimaryButton(
            label: _started ? 'Terminar y borrar' : 'Iniciar',
            color: _spec.color,
            onPressed: _started ? _finish : _startPause,
          ),
          const SizedBox(height: 10),
          OutlinedButton(
            onPressed: _started ? _finish : null,
            child: const Text('Terminar y guardar'),
          ),
        ],
      );
    }

    final interactive =
        widget.kind == PauseKind.sensory ||
        widget.kind == PauseKind.screenBreak ||
        widget.kind == PauseKind.environment;
    final canContinue = widget.kind == PauseKind.sensory
        ? _selectedSensory != null
        : widget.kind == PauseKind.screenBreak
        ? _screenBreakChecks.length == 4
        : _selectedEnvironment != null;

    final label = !_started
        ? 'Iniciar'
        : interactive
        ? 'Continuar'
        : _playing
        ? 'Pausar'
        : 'Reanudar';

    return _PrimaryButton(
      label: label,
      color: _spec.color,
      enabled: !_started || !interactive || canContinue,
      onPressed: _handlePrimaryAction,
    );
  }
}

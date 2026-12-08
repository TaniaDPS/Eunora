import 'package:flutter/material.dart';

import '../../../core/theme/eunora_tokens.dart';
import '../../../core/api/api_pause_executions.dart';
import '../../../core/api/api_client.dart';
import '../widgets/pause_recording.dart';
import '../data/pause_catalog_data.dart';
import '../models/pause_models.dart';
import 'pause_breathing_page.dart';
import 'pause_emotion_page.dart';
import 'pause_environment_page.dart';
import 'pause_meditation_page.dart';
import 'pause_mental_dump_page.dart';
import 'pause_screen_break_page.dart';
import 'pause_sensory_page.dart';
import 'pause_situation_page.dart';
import 'pause_stretch_page.dart';
import 'pause_walk_page.dart';
import '../../../core/theme/eunora_typography.dart';

part '../widgets/catalog/pause_catalog_widgets.dart';

class EunoraPauseCatalogPage extends StatefulWidget {
  const EunoraPauseCatalogPage({
    super.key,
    this.api,
    this.interventionId,
    this.focusSessionId,
    this.recommendedKind,
  });
  final ApiPauseExecutions? api;
  final String? interventionId, focusSessionId;
  final PauseKind? recommendedKind;
  @override
  State<EunoraPauseCatalogPage> createState() => _EunoraPauseCatalogPageState();
}

class _EunoraPauseCatalogPageState extends State<EunoraPauseCatalogPage> {
  bool _loading = true;
  String? _error;
  Json? _pending;
  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (widget.api == null) {
      setState(() => _loading = false);
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final catalog = await widget.api!.catalog();
      for (final spec in pauseSpecs) {
        final match = catalog
            .where((row) => row['id'] == spec.kind.name)
            .single;
        if (match['duration_seconds'] != spec.durationSeconds) {
          throw const FormatException('Incompatible pause catalog');
        }
      }
      await widget.api!.closeInterrupted();
      final waiting = await widget.api!.pending();
      if (!mounted) return;
      setState(() {
        _pending = waiting;
      });
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'No pudimos recuperar las pausas. Reintenta.');
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  List<Widget> _records() => [
    if (_loading) const LinearProgressIndicator(),
    if (_error != null) ...[
      Text(_error!),
      TextButton(
        onPressed: _loading ? null : _load,
        child: const Text('Reintentar'),
      ),
    ],
  ];

  // Navegación hacia la pausa seleccionada.
  Future<void> _open(BuildContext context, PauseKind kind) async {
    if (widget.api != null &&
        (_loading || _error != null || _pending != null)) {
      return;
    }
    await Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) {
          final child = _activity(kind);
          return RecordedPausePage(
            api: widget.api,
            exerciseId: kind.name,
            interventionId: widget.interventionId,
            focusSessionId: widget.focusSessionId,
            startOnOpen: const {
              PauseKind.mentalDump,
              PauseKind.emotion,
              PauseKind.situation,
            }.contains(kind),
            child: child,
          );
        },
      ),
    );
    if (mounted) await _load();
  }

  Widget _activity(PauseKind kind) => switch (kind) {
    PauseKind.breathing => const EunoraPauseBreathingPage(),
    PauseKind.meditation => const EunoraPauseMeditationPage(),
    PauseKind.sensory => const EunoraPauseSensoryPage(),
    PauseKind.mentalDump => const EunoraPauseMentalDumpPage(),
    PauseKind.stretch => const EunoraPauseStretchPage(),
    PauseKind.walk => const EunoraPauseWalkPage(),
    PauseKind.screenBreak => const EunoraPauseScreenBreakPage(),
    PauseKind.environment => const EunoraPauseEnvironmentPage(),
    PauseKind.emotion => const EunoraPauseEmotionPage(),
    PauseKind.situation => const EunoraPauseSituationPage(),
  };

  // Catálogo visual en el mismo orden que aparece en pantalla.
  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: const Color(0xFFF7FAF9),
    body: Stack(
      fit: StackFit.expand,
      children: [
        const ColoredBox(color: Color(0xFFF7FAF9)),

        Positioned.fill(
          child: IgnorePointer(
            child: Opacity(
              opacity: 0.5,
              child: Image.asset(
                'assets/images/backgrounds/05_botanical_background_aura_pause.png',
                fit: BoxFit.cover,
                alignment: Alignment.topCenter,
                errorBuilder: (_, _, _) => const SizedBox.shrink(),
              ),
            ),
          ),
        ),

        Positioned.fill(
          child: IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  stops: const [0.0, 0.55, 0.85, 1.0],
                  colors: [
                    const Color(0xFFF7FAF9).withValues(alpha: 0.10),
                    const Color(0xFFF7FAF9).withValues(alpha: 0.0),
                    const Color(0xFFF7FAF9).withValues(alpha: 0.85),
                    const Color(0xFFF7FAF9),
                  ],
                ),
              ),
            ),
          ),
        ),

        SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(18, 12, 18, 28),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    IconButton(
                      onPressed: () => Navigator.maybePop(context),
                      icon: const Icon(
                        Icons.arrow_back,
                        color: Color(0xFF2E446B),
                      ),
                    ),
                    const SizedBox(width: 4),
                    Text(
                      'Pausa consciente',
                      style: EunoraTypography.pageTitleStyle.copyWith(
                        color: const Color(0xFF102A31),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Center(
                  child: Column(
                    children: [
                      Text(
                        'Elige una pausa según cómo te sientas.',
                        textAlign: TextAlign.center,
                        style: EunoraTypography.bodyStyle.copyWith(
                          color: EunoraTokens.muted,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Pequeñas pausas también cuentan.',
                        textAlign: TextAlign.center,
                        style: EunoraTypography.captionStyle.copyWith(
                          color: EunoraTokens.muted,
                        ),
                      ),
                    ],
                  ),
                ),
                ..._records(),
                const SizedBox(height: 20),
                Text(
                  widget.recommendedKind == null
                      ? '¿Qué necesitas ahora?'
                      : 'Pausa recomendada',
                  style: EunoraTypography.sectionTitleStyle.copyWith(
                    color: EunoraTokens.ink,
                  ),
                ),
                const SizedBox(height: 10),
                if (widget.recommendedKind case final kind?)
                  _CategoryCard(
                    title: 'Sugerencia de Eunora',
                    color: EunoraTokens.teal100,
                    items: [kind],
                    onOpen: (kind) => _open(context, kind),
                  )
                else ...[
                  _CategoryCard(
                    title: 'Calmarme',
                    color: EunoraTokens.purple100,
                    items: const [PauseKind.breathing, PauseKind.meditation],
                    onOpen: (kind) => _open(context, kind),
                  ),
                  _CategoryCard(
                    title: 'Despejar mi mente',
                    color: EunoraTokens.teal100,
                    items: const [PauseKind.sensory, PauseKind.mentalDump],
                    onOpen: (kind) => _open(context, kind),
                  ),
                  _CategoryCard(
                    title: 'Moverme un poco',
                    color: EunoraTokens.blue100,
                    items: const [PauseKind.stretch, PauseKind.walk],
                    onOpen: (kind) => _open(context, kind),
                  ),
                  _CategoryCard(
                    title: 'Entender lo que siento',
                    color: EunoraTokens.pink100,
                    items: const [PauseKind.emotion, PauseKind.situation],
                    onOpen: (kind) => _open(context, kind),
                  ),
                  _CategoryCard(
                    title: 'Desconectarme',
                    color: EunoraTokens.coral100,
                    items: const [PauseKind.screenBreak, PauseKind.environment],
                    onOpen: (kind) => _open(context, kind),
                  ),
                ],
              ],
            ),
          ),
        ),
      ],
    ),
  );
}

import 'package:flutter/material.dart';

import '../../../core/theme/eunora_typography.dart';

import 'package:flutter_svg/flutter_svg.dart';

import '../../../core/api/api_focus_sessions.dart';
import '../../../core/api/focus_sync_notice.dart';

import '../domain/focus_session_progress.dart';

part '../widgets/focus_result_page_widgets.dart';

/// Figma 02.5 · Enfoque · Resultado (nodo 1:125, 360 × 800).
/// Shows local demo progress or the persisted API result and synchronization state.
class EunoraFocusResultPage extends StatefulWidget {
  const EunoraFocusResultPage({
    super.key,
    required this.progress,
    this.sessions,
    required this.onContinue,
    this.onTabSelected,
    this.onPreparationRefresh,
  });

  final FocusSessionProgress progress;
  final ApiFocusSessions? sessions;

  /// Callback con el contexto ACTIVO de Resultado (no el del timer reemplazado).
  final ValueChanged<BuildContext> onContinue;
  final ValueChanged<int>? onTabSelected;
  final VoidCallback? onPreparationRefresh;

  @override
  State<EunoraFocusResultPage> createState() => _EunoraFocusResultPageState();
}

class _EunoraFocusResultPageState extends State<EunoraFocusResultPage> {
  static const _green = Color(0xFF176B66);
  static const _ink = Color(0xFF102A31);
  static const _secondary = Color(0xFF667980);
  static const _bg = Color(0xFFF7FAF9);
  static const _border = Color(0xFFE4E9F0);
  static const _assets = 'assets/images/enfoque/';
  bool _leaving = false;
  bool _dismissing = false;
  late final String? _resultSessionId;

  @override
  void initState() {
    super.initState();
    _resultSessionId = widget.sessions?.nativeSessionId;
    widget.sessions?.addListener(_refresh);
  }

  void _refresh() {
    if (_leaving || _dismissing) return;
    final sessions = widget.sessions!;
    if (sessions.nativeSessionId != _resultSessionId) return;
    widget.progress.restoreDuration(
      sessions.workElapsed,
      sessions.completedBlocks,
      known: sessions.timingKnown,
      rest: sessions.totalRestElapsed,
    );
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    widget.sessions?.removeListener(_refresh);
    super.dispose();
  }

  Future<void> _selectTab(int tab) async {
    if (_leaving || _dismissing) return;
    setState(() => _dismissing = true);
    if (!await _dismiss()) {
      if (mounted) setState(() => _dismissing = false);
      return;
    }
    if (!mounted) return;
    // PopScope must rebuild with canPop=true BEFORE popUntil, otherwise
    // Navigator repeatedly tries to pop a route that vetoes the pop.
    setState(() => _leaving = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final callback = widget.onTabSelected;
      if (callback != null) {
        Navigator.of(context).popUntil((route) => route.isFirst);
        callback(tab);
      } else {
        widget.onContinue(context);
      }
    });
  }

  Future<void> _toggleStep(String id) async {
    if (_leaving || _dismissing) return;
    if (widget.sessions == null) {
      setState(() => widget.progress.toggleStep(id));
      return;
    }
    try {
      await widget.sessions!.toggleTask(id);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('No pudimos guardar la tarea. Reintenta.'),
          ),
        );
      }
    }
  }

  Future<bool> _dismiss() async {
    try {
      await widget.sessions?.dismiss(sessionId: _resultSessionId);
      return true;
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('No pudimos guardar el cierre en este dispositivo.'),
          ),
        );
      }
      return false;
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: _leaving,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) _selectTab(0);
    },
    child: Scaffold(
      backgroundColor: _bg,
      body: Stack(
        fit: StackFit.expand,
        children: [
          // Fondo extendido a toda la pantalla.
          Positioned.fill(
            child: IgnorePointer(
              child: Opacity(
                opacity: 0.20,
                child: Image.asset(
                  'assets/images/backgrounds/01_botanical_background_focus.png',
                  fit: BoxFit.cover,
                  alignment: Alignment.topCenter,
                ),
              ),
            ),
          ),

          // Degradado continuo hacia el fondo claro.
          Positioned.fill(
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    stops: const [0.0, 0.55, 0.85, 1.0],
                    colors: [
                      _bg.withValues(alpha: 0.35),
                      _bg.withValues(alpha: 0.20),
                      _bg.withValues(alpha: 0.90),
                      _bg,
                    ],
                  ),
                ),
              ),
            ),
          ),

          SafeArea(
            child: Column(
              children: [
                if (widget.sessions != null)
                  FocusSyncNotice(sessions: widget.sessions!),
                Expanded(child: _canvas()),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

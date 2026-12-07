import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/pause_catalog_data.dart';
import '../models/pause_models.dart';
import 'pause_guidance.dart';
import '../../../core/api/api_client.dart';
import '../../../core/api/api_pause_executions.dart';

import 'package:flutter/foundation.dart';

/// Shares the same recorder across the existing ten activity screens.
class PauseRecording extends InheritedWidget {
  const PauseRecording({super.key, required this.state, required super.child});
  final RecordedPausePageState state;
  static RecordedPausePageState? of(BuildContext context) =>
      context.getInheritedWidgetOfExactType<PauseRecording>()?.state;
  static Future<bool> start(BuildContext context) async =>
      await of(context)?.start() ?? true;
  static void playing(BuildContext context, bool value) =>
      of(context)?.playing(value);
  static Future<String> privateDraftKey(BuildContext context) async =>
      await of(context)?.widget.api?.privateDraftKey() ??
      'eunora.demo.pause.private-draft';
  static Future<void> finish(
    BuildContext context, {
    bool completed = true,
  }) async {
    final recorder = of(context);
    if (recorder == null) {
      Navigator.of(context).pop();
    } else {
      await recorder.finish(completed: completed);
    }
  }

  @override
  bool updateShouldNotify(PauseRecording oldWidget) => false;
}

class PauseHelpButton extends StatelessWidget {
  const PauseHelpButton({super.key, this.onDebugAdvance});

  final VoidCallback? onDebugAdvance;

  @override
  Widget build(BuildContext context) {
    final recorder = PauseRecording.of(context);
    if (recorder == null) return const SizedBox.shrink();

    return Tooltip(
      message: 'Ayuda de la pausa',
      triggerMode: TooltipTriggerMode.manual,
      child: Semantics(
        button: true,
        label: 'Ayuda de la pausa',
        child: InkWell(
          borderRadius: BorderRadius.circular(24),
          onTap: recorder.openHelp,
          onLongPress: kDebugMode
              ? () {
                  if (recorder._busy ||
                      recorder._rating ||
                      recorder._error != null) {
                    return;
                  }

                  if (!recorder._active) return;

                  if (onDebugAdvance != null) {
                    onDebugAdvance!();
                  } else {
                    recorder.finish(completed: true);
                  }
                }
              : null,
          child: SizedBox(
            width: 48,
            height: 48,
            child: Icon(Icons.help_outline, color: recorder.spec.color),
          ),
        ),
      ),
    );
  }
}

class RecordedPausePage extends StatefulWidget {
  const RecordedPausePage({
    super.key,
    required this.api,
    required this.exerciseId,
    required this.child,
    this.interventionId,
    this.focusSessionId,
    this.startOnOpen = false,
  });
  final ApiPauseExecutions? api;
  final String exerciseId;
  final String? interventionId, focusSessionId;
  final bool startOnOpen;
  final Widget child;
  @override
  State<RecordedPausePage> createState() => RecordedPausePageState();
}

class RecordedPausePageState extends State<RecordedPausePage> {
  final _elapsed = Stopwatch();
  bool _active = false, _busy = false, _allowPop = false;
  String? _error;
  String? _owner;

  Future<void> _sameOwner() async {
    if (widget.api == null) return;
    final profile = await widget.api!.profileId();
    _owner ??= profile;
    if (_owner != profile) {
      throw const SessionRecoveryException(
        'El perfil cambió; conservamos la pausa original.',
      );
    }
  }

  @override
  void initState() {
    super.initState();
    _prepare();
  }

  PauseSpec get spec =>
      pauseSpecs.firstWhere((s) => s.kind.name == widget.exerciseId);
  bool helpOpen = false;
  bool _ready = false, _rating = false, _resumeClock = false;
  int? _choice;
  String get _helpKey => 'eunora.pause.help.v1.${widget.exerciseId}';
  Future<void> _prepare() async {
    bool seen = false;
    try {
      seen = (await SharedPreferences.getInstance()).getBool(_helpKey) == true;
    } catch (_) {
      seen = false;
    }
    if (!mounted) return;
    setState(() {
      _ready = true;
      helpOpen = !seen;
    });
    if (!helpOpen && widget.startOnOpen) await start();
  }

  void openHelp() {
    _resumeClock = _elapsed.isRunning;
    _elapsed.stop();
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => helpOpen = true);
  }

  Future<void> closeHelp() async {
    if (!helpOpen) return;
    final key = _helpKey;
    setState(() => helpOpen = false);
    if (_resumeClock) _elapsed.start();
    if (widget.startOnOpen && !_active) await start();
    try {
      await (await SharedPreferences.getInstance()).setBool(key, true);
    } catch (_) {
      return;
    }
  }

  Future<bool> start() async {
    if (_busy) return false;
    if (_active) {
      _elapsed.start();
      return true;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await _sameOwner();
      await widget.api?.start(
        widget.exerciseId,
        interventionId: widget.interventionId,
        focusSessionId: widget.focusSessionId,
      );
      _active = true;
      _elapsed.start();
      return mounted;
    } catch (error) {
      if (mounted) setState(() => _error = _message(error));
      return false;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _message(Object error) => error is ApiException
      ? error.message
      : 'No pudimos confirmar la pausa. Conservamos el registro para reintentar.';

  void playing(bool value) {
    if (!_active) return;
    if (value) {
      _elapsed.start();
    } else {
      _elapsed.stop();
    }
  }

  Future<void> finish({required bool completed}) async {
    if (_busy || _allowPop || _rating || _error != null) return;
    _elapsed.stop();
    if (_active && completed) {
      setState(() => _rating = true);
      return;
    }
    await _submit(false);
  }

  Future<void> _submit(bool completed, [int? helpfulness]) async {
    if (_busy || _allowPop || _error != null) return;
    if (!_active) {
      _pop();
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await _sameOwner();
      await widget.api?.finish(
        helpfulness: helpfulness,
        completed: completed,
        effectiveSeconds: _elapsed.elapsed.inSeconds,
      );
      if (!mounted) return;
      _pop();
    } catch (error) {
      if (mounted) setState(() => _error = _message(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _retry() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await _sameOwner();
      final row = await widget.api!.retry();
      if (!mounted) return;
      if (row?['status'] == 'active') {
        _active = true;
        if (widget.startOnOpen) _elapsed.start();
        // Start was rejected locally: allow its original screen's start button again.
      } else {
        _pop();
      }
    } catch (error) {
      if (mounted) setState(() => _error = _message(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _pop() {
    setState(() => _allowPop = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Navigator.of(context).pop();
    });
  }

  @override
  void dispose() {
    _elapsed.stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: _allowPop,
    onPopInvokedWithResult: (didPop, _) {
      if (didPop || _busy || _allowPop || _error != null || !_ready) return;
      if (helpOpen) {
        closeHelp();
      } else if (_rating) {
        _submit(true);
      } else {
        finish(completed: false);
      }
    },
    child: PauseRecording(
      state: this,
      child: Stack(
        children: [
          AbsorbPointer(
            absorbing: _busy || _error != null,
            child: _rating
                ? PauseCompletion(
                    choice: _choice,
                    select: (value) => setState(() => _choice = value),
                    save: () => _submit(true, _choice),
                    skip: () => _submit(true),
                  )
                : !_ready || widget.startOnOpen && !_active
                ? Scaffold(
                    body: SizedBox.expand(
                      child: Image.asset(
                        spec.backgroundAsset,
                        fit: BoxFit.cover,
                      ),
                    ),
                  )
                : widget.child,
          ),
          if (helpOpen)
            Positioned.fill(
              child: PauseHelp(spec: spec, close: closeHelp),
            ),
          if (_busy)
            const Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: SafeArea(child: LinearProgressIndicator()),
            ),
          if (_error != null)
            Positioned(
              left: 16,
              right: 16,
              bottom: 20,
              child: SafeArea(
                child: Material(
                  elevation: 8,
                  borderRadius: BorderRadius.circular(12),
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(_error!),
                        TextButton(
                          onPressed: _busy ? null : _retry,
                          child: const Text('Reintentar sincronización'),
                        ),
                        TextButton(
                          onPressed: _busy ? null : _pop,
                          child: const Text('Volver y conservar pendiente'),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    ),
  );
}

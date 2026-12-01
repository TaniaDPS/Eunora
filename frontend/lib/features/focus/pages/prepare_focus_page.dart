import 'package:flutter/material.dart';

import '../../../core/theme/eunora_typography.dart';

import 'package:flutter/services.dart';

import '../../../core/api/api_focus_sessions.dart';

import '../../home/domain/home_dashboard.dart';
import '../domain/focus_preparation.dart';
import '../domain/focus_preparation_repository.dart';
import '../domain/focus_repository.dart';
import '../domain/focus_session_plan.dart';
import '../domain/focus_session_progress.dart';
import '../domain/focus_task_completion_store.dart';
import 'focus_timer_page.dart';
import '../presentation/focus_labels.dart';
import '../widgets/focus_activity_tile.dart';
import '../widgets/focus_canvas_viewport.dart';

part '../widgets/prepare_focus_page_widgets.dart';

/// Figma 02.2 · Preparar sesión (nodo 1:222; lienzo de 360 x 800).
/// Los textos personales/tareas no se definen aquí, sino en el repositorio.
/// Uses the API focus protocol when supplied; demo keeps its local timer.
class EunoraPrepareFocusPage extends StatefulWidget {
  const EunoraPrepareFocusPage({
    super.key,
    required this.repository,
    this.sessions,
    required this.selectedActivity,
    required this.eligibleActivities,
    this.taskCompletionStore,
    this.onTabSelected,
    this.activityRepository,
    this.onActivityChanged,
  });

  final FocusPreparationRepository repository;
  final ApiFocusSessions? sessions;
  final AgendaActivity? selectedActivity;
  final List<AgendaActivity> eligibleActivities;
  final FocusTaskCompletionStore? taskCompletionStore;
  final ValueChanged<int>? onTabSelected;
  final FocusRepository? activityRepository;
  final ValueChanged<AgendaActivity?>? onActivityChanged;

  @override
  State<EunoraPrepareFocusPage> createState() => _EunoraPrepareFocusPageState();
}

class _EunoraPrepareFocusPageState extends State<EunoraPrepareFocusPage>
    with WidgetsBindingObserver {
  static const _green = Color(0xFF176B66);
  static const _ink = Color(0xFF102A31);
  static const _secondary = Color(0xFF667980);
  static const _background = Color(0xFFF7FAF9);
  static const _border = Color(0xFFE4E9F0);
  static const _soft = Color(0xFFE3F6EF);

  FocusPreparation? _data;
  AgendaActivity? _activity;
  bool _loading = true;
  bool _starting = false;
  bool _error = false;
  bool _preferQuiet = false;
  int _focusMinutes = 30;
  int _breakMinutes = 10;
  // Los tres presets mantienen siempre sus valores originales.
  // La configuración a medida se guarda como cuarta opción independiente.
  final Map<String, (int, int)> _presets = {
    'Clásico': (25, 5),
    'Equilibrado': (30, 10),
    'Profundo': (45, 15),
  };

  (int, int)? _customDuration;
  String _selectedPreset = 'Equilibrado';
  String? _message;
  int _requestVersion = 0;
  bool _foreground = true;
  bool _supportVisible = false;
  bool _choosingActivity = false;

  @override
  void initState() {
    super.initState();
    _foreground =
        WidgetsBinding.instance.lifecycleState == null ||
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
    WidgetsBinding.instance.addObserver(this);
    _activity = widget.selectedActivity;
    _load();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final foreground = state == AppLifecycleState.resumed;
    if (foreground == _foreground) return;
    _foreground = foreground;
    if (foreground) {
      _load(preserveUserChoices: true);
    } else {
      _requestVersion++;
      setState(() => _supportVisible = false);
    }
  }

  @override
  void dispose() {
    _requestVersion++;
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> _load({bool preserveUserChoices = false}) async {
    if (!_foreground) return;
    final preserve =
        preserveUserChoices &&
        _data != null &&
        _data!.activity?.id == _activity?.id;
    final currentRequest = ++_requestVersion;
    setState(() {
      if (!preserve) _loading = true;
      _supportVisible = false;
      _error = false;
    });
    try {
      final loaded = await widget.repository.load(activity: _activity);
      if (!mounted || !_foreground || currentRequest != _requestVersion) return;
      setState(() {
        _data = loaded;
        // La sugerencia de Eunora se muestra por separado. La duración
        // configurada por el usuario no se pierde al cambiar actividad.
        if (!preserve) {
          final selectedDuration = _selectedPreset == 'Personalizado'
              ? _customDuration ?? _presets['Equilibrado']!
              : _presets[_selectedPreset]!;
          _focusMinutes = selectedDuration.$1;
          _breakMinutes = selectedDuration.$2;
          _preferQuiet = loaded.preferQuietNotifications;
          _message = loaded.personalMessage;
        }
        _supportVisible = true;
        _loading = false;
      });
    } catch (_) {
      if (!mounted || !_foreground || currentRequest != _requestVersion) return;
      setState(() {
        _error = true;
        _loading = false;
      });
    }
  }

  void _back() => Navigator.of(context).pop(_activity);

  Future<void> _startFocus() async {
    final preparation = _data;
    if (preparation == null ||
        !_foreground ||
        _loading ||
        _error ||
        _starting) {
      return;
    }
    final plan = FocusSessionPlan(
      preparation: preparation,
      focusMinutes: _focusMinutes,
      breakMinutes: _breakMinutes,
      quietNotificationsRequested: widget.sessions == null && _preferQuiet,
      message: _message,
    );
    setState(() => _starting = true);
    try {
      if (widget.sessions != null && !widget.sessions!.recoverable) {
        await widget.sessions!.start(plan);
      }
      if (!mounted) return;
    } catch (_) {
      if (mounted) {
        setState(() => _starting = false);
        _notice('No pudimos guardar el inicio. Reintenta.');
      }
      return;
    }
    final actualPlan = widget.sessions?.plan ?? plan;
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => EunoraFocusTimerPage(
          plan: actualPlan,
          sessions: widget.sessions,
          progress:
              widget.sessions?.progress() ??
              FocusSessionProgress(
                plan,
                taskCompletionStore: widget.taskCompletionStore,
              ),
          onTabSelected: widget.onTabSelected,
          onPreparationRefresh: () {
            if (mounted) setState(() {});
          },
        ),
      ),
    );
    // Re-read the shared task store when Android Back returns to 02.2.
    if (!mounted) return;
    setState(() => _starting = false);
  }

  void _notice(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(message), duration: const Duration(seconds: 3)),
      );
  }

  Future<void> _changeActivity() async {
    if (_choosingActivity) return;
    _choosingActivity = true;
    var activities = widget.eligibleActivities;
    try {
      if (widget.activityRepository != null) {
        activities = (await widget.activityRepository!.loadOverview())
            .eligibleActivities;
      }
    } catch (_) {
      activities = [];
      if (mounted) {
        _notice(
          'No pudimos cargar tus objetivos. Puedes usar Enfoque libre o volver a intentar.',
        );
      }
    }
    if (!mounted) return;
    final selected = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: _background,
      builder: (sheetContext) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(sheetContext).height * .7,
          ),
          child: ListView(
            shrinkWrap: true,
            children: [
              ListTile(
                title: Text(
                  'Cambiar actividad de enfoque',
                  style: EunoraTypography.bodyStyle.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              for (final item in activities)
                FocusActivityTile(
                  activity: item,
                  activities: activities,
                  selected: _activity?.id == item.id,
                  onTap: () => Navigator.of(sheetContext).pop(item.id),
                ),
              ListTile(
                title: const Text('Enfoque libre'),
                onTap: () => Navigator.of(sheetContext).pop('__free__'),
              ),
            ],
          ),
        ),
      ),
    );
    _choosingActivity = false;
    if (!mounted) return;
    if (selected == null) return; // El usuario canceló el selector.
    final nextActivity = selected == '__free__'
        ? null
        : activities.where((item) => item.id == selected).firstOrNull;
    if (selected != '__free__' && nextActivity == null) return;
    if (nextActivity?.id != _activity?.id) {
      _activity = nextActivity;
      widget.onActivityChanged?.call(nextActivity);
      await _load();
    }
  }

  void _selectDuration(String preset) {
    final duration = preset == 'Personalizado'
        ? _customDuration
        : _presets[preset];
    if (duration == null) return;

    setState(() {
      _selectedPreset = preset;
      _focusMinutes = duration.$1;
      _breakMinutes = duration.$2;
    });
  }

  Future<void> _customizeDuration() async {
    // Los campos administran sus propios controladores mientras el diálogo
    // esté montado. No liberar controladores al resolverse showDialog:
    // la animación de salida todavía puede estar activa.
    final formKey = GlobalKey<FormState>();
    var focusText = '$_focusMinutes';
    var breakText = '$_breakMinutes';
    final selection = await showDialog<(int, int)>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Personalizar sesión'),
        content: Form(
          key: formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                initialValue: focusText,
                onChanged: (value) => focusText = value,
                decoration: const InputDecoration(
                  labelText: 'Minutos de enfoque',
                ),
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                validator: (text) {
                  final n = int.tryParse(text ?? '');
                  return n == null || n < 1 || n > 180
                      ? 'Elige entre 1 y 180 minutos'
                      : null;
                },
              ),
              TextFormField(
                initialValue: breakText,
                onChanged: (value) => breakText = value,
                decoration: const InputDecoration(
                  labelText: 'Minutos de descanso',
                ),
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                validator: (text) {
                  final n = int.tryParse(text ?? '');
                  return n == null || n < 0 || n > 60
                      ? 'Elige entre 0 y 60 minutos'
                      : null;
                },
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancelar'),
          ),
          TextButton(
            onPressed: () {
              if (!(formKey.currentState?.validate() ?? false)) return;
              Navigator.pop(dialogContext, (
                int.parse(focusText),
                int.parse(breakText),
              ));
            },
            child: const Text('Guardar'),
          ),
        ],
      ),
    );
    if (!mounted || selection == null) return;

    setState(() {
      _customDuration = (selection.$1, selection.$2);
      _selectedPreset = 'Personalizado';
      _focusMinutes = selection.$1;
      _breakMinutes = selection.$2;
    });
  }

  Future<void> _editMessage() async {
    // TextFormField mantiene el controlador durante toda la vida del diálogo.
    var messageText = _message ?? '';
    final result = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Mi mensaje'),
        content: TextFormField(
          initialValue: messageText,
          onChanged: (value) => messageText = value,
          maxLength: 180,
          minLines: 2,
          maxLines: 4,
          decoration: const InputDecoration(
            hintText: '¿Qué quieres recordarte?',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancelar'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, messageText.trim()),
            child: const Text('Guardar'),
          ),
        ],
      ),
    );
    if (result == null || !mounted) return;
    try {
      await widget.repository.saveMessage(activity: _activity, message: result);
      if (!mounted) return;
      setState(() => _message = result.isEmpty ? null : result);
    } catch (_) {
      if (mounted) _notice('No se pudo guardar el mensaje.');
    }
  }

  void _toggleQuietPreference() {
    setState(() => _preferQuiet = !_preferQuiet);
    _notice(
      'Preferencia de demostración: todavía no cambia '
      'las notificaciones de Android.',
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(
        backgroundColor: _background,
        body: SafeArea(
          child: Center(child: CircularProgressIndicator(color: _green)),
        ),
      );
    }
    if (_error || _data == null) {
      return Scaffold(
        backgroundColor: _background,
        body: SafeArea(
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('No pudimos preparar la sesión.'),
                TextButton(
                  onPressed: () => _load(preserveUserChoices: _data != null),
                  child: const Text('Reintentar'),
                ),
                TextButton(onPressed: _back, child: const Text('Volver')),
              ],
            ),
          ),
        ),
      );
    }
    return Scaffold(
      backgroundColor: _background,
      body: SafeArea(
        child: FocusIntrinsicCanvasViewport(child: _canvas(_data!)),
      ),
    );
  }
}

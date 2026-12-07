import 'package:flutter/material.dart';

import '../../../core/theme/eunora_typography.dart';
import '../../../shared/widgets/eunora_loading_indicator.dart';
import '../../goals/widgets/goal_support_message_picker.dart';
import '../../messages_interventions/domain/messages_interventions.dart';

import 'package:flutter/services.dart';

import '../../../core/api/api_client.dart' show ApiException;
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
import '../widgets/focus_activity_picker.dart';
import '../domain/focus_overview.dart';

part '../widgets/prepare_focus_page_widgets.dart';

/// Borrador en memoria, propiedad de la pantalla de Enfoque de esta cuenta.
/// No comparte elecciones entre cuentas ni las convierte en preferencias globales.
class FocusPreparationDraft {
  String preset = 'Equilibrado';
  String? activityId;
  bool free = false;
  (int, int)? customDuration;
  final Map<String, (String?, String?)> messages = {};
}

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
    this.messagesRepository,
    this.draft,
  });

  final FocusPreparationRepository repository;
  final ApiFocusSessions? sessions;
  final AgendaActivity? selectedActivity;
  final List<AgendaActivity> eligibleActivities;
  final FocusTaskCompletionStore? taskCompletionStore;
  final ValueChanged<int>? onTabSelected;
  final FocusRepository? activityRepository;
  final ValueChanged<AgendaActivity?>? onActivityChanged;
  final MessagesInterventionsRepository? messagesRepository;
  final FocusPreparationDraft? draft;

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
  bool _refreshing = false;
  bool _editingMessage = false;
  FocusPreparation? _supportData;
  late final FocusPreparationDraft _draft;
  String? _messageId;
  String get _messageKey => _activity?.id ?? '__free__';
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
    _draft = widget.draft ?? FocusPreparationDraft();
    _draft.customDuration = null;
    if (_draft.preset == 'Personalizado') {
      _draft.preset = 'Equilibrado';
    }
    _customDuration = _draft.customDuration;
    _selectedPreset = _draft.preset;
    final duration = _selectedPreset == 'Personalizado'
        ? _customDuration ?? _presets['Equilibrado']!
        : _presets[_selectedPreset]!;
    _focusMinutes = duration.$1;
    _breakMinutes = duration.$2;
    _restoreDraftMessage();
    _load();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final foreground = state == AppLifecycleState.resumed;
    if (foreground == _foreground) return;
    _foreground = foreground;
    if (foreground) {
      _load();
    } else {
      _requestVersion++;
    }
  }

  @override
  void dispose() {
    _requestVersion++;
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  void _restoreDraftMessage() {
    final message = _draft.messages[_messageKey];
    _message = message?.$1;
    _messageId = message?.$2;
  }

  Future<void> _load({bool refreshPreparation = false}) async {
    if (!_foreground) return;
    final preserve =
        !refreshPreparation &&
        _data != null &&
        _data!.activity?.id == _activity?.id;
    final currentRequest = ++_requestVersion;
    final activity = _activity;
    setState(() {
      _loading = !preserve;
      _refreshing = preserve;
      if (!preserve) _supportVisible = false;
      _error = false;
      if (!preserve) _supportData = null;
    });
    try {
      final loaded = await widget.repository.load(activity: activity);
      if (!mounted || !_foreground || currentRequest != _requestVersion) return;
      setState(() {
        // El bloque de contexto se renueva; el formulario nunca se reinicializa.
        if (!preserve) _data = loaded;
        _supportData = loaded;
        if (!preserve && !_draft.messages.containsKey(_messageKey)) {
          _message = loaded.personalMessage?.trim().isNotEmpty == true
              ? loaded.personalMessage
              : null;
        }
        _supportVisible = true;
        _loading = false;
        _refreshing = false;
      });
    } catch (_) {
      if (!mounted || !_foreground || currentRequest != _requestVersion) return;
      setState(() {
        _error = true;
        _loading = false;
        _refreshing = false;
      });
    }
  }

  void _back() => Navigator.of(context).pop(_activity);

  Future<void> _startFocus() async {
    final preparation = _data;
    if (preparation == null ||
        !_foreground ||
        _loading ||
        _refreshing ||
        _editingMessage ||
        _error ||
        _starting) {
      return;
    }
    final plan = FocusSessionPlan(
      preparation: preparation,
      focusMinutes: _focusMinutes,
      breakMinutes: _breakMinutes,
      quietNotificationsRequested: false,
      message: _message,
    );
    setState(() => _starting = true);
    try {
      final sessions = widget.sessions;
      if (sessions != null) {
        // Starting always creates a new cycle. The previous journal is
        // closed and synchronized first, without opening its timer or result.
        await sessions.startFresh(plan);
      }
      if (!mounted) return;
    } catch (error) {
      if (mounted) {
        setState(() => _starting = false);
        _notice(
          error is ApiException
              ? error.message
              : 'No pudimos guardar el inicio. Reintenta.',
        );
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
    try {
      final selected = await showFocusActivityPicker(
        context: context,
        load: () async => widget.activityRepository == null
            ? FocusOverview(eligibleActivities: widget.eligibleActivities)
            : await widget.activityRepository!.loadOverview(),
        selectedId: _activity?.id,
      );
      if (!mounted || selected == null) return;
      final nextActivity = selected.activity;
      if (nextActivity.id != _activity?.id) {
        _activity = nextActivity;
        _draft.activityId = nextActivity.id;
        _draft.free = false;
        _restoreDraftMessage();
        widget.onActivityChanged?.call(nextActivity);
      }
      // Even the same goal may have new or removed tasks since preparation.
      await _load(refreshPreparation: true);
    } finally {
      _choosingActivity = false;
    }
  }

  void _useSuggestedDuration(int focus, int rest) {
    setState(() {
      _customDuration = (focus, rest);
      _selectedPreset = 'Personalizado';
      _focusMinutes = focus;
      _breakMinutes = rest;
      _draft.customDuration = _customDuration;
      _draft.preset = _selectedPreset;
    });
  }

  void _selectDuration(String preset) {
    final duration = preset == 'Personalizado'
        ? _customDuration
        : _presets[preset];
    if (duration == null) return;

    setState(() {
      _selectedPreset = preset;
      _draft.preset = preset;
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
      _draft.preset = _selectedPreset;
      _draft.customDuration = _customDuration;
      _focusMinutes = selection.$1;
      _breakMinutes = selection.$2;
    });
  }

  Future<void> _editMessage() async {
    if (_editingMessage || _starting) return;
    setState(() => _editingMessage = true);
    final activity = _activity;
    try {
      String? text;
      String? id;
      if (widget.messagesRepository == null) {
        text = await _writeMessage();
        if (text == null) return;
      } else {
        final choice = await showGoalSupportMessagePicker(
          context: context,
          repository: widget.messagesRepository,
          selectedId: _messageId,
          selectedText: _message,
          allowCustom: true,
        );
        if (!mounted || choice == null) return;
        if (choice.custom) {
          text = await _writeMessage();
          if (text == null) return;
        } else {
          text = choice.message?.text ?? '';
          id = choice.message?.id;
        }
      }
      if (!mounted || activity?.id != _activity?.id) return;
      final selectedText = text.trim();
      setState(() {
        _message = selectedText.isEmpty ? null : selectedText;
        _messageId = id;
        _draft.messages[_messageKey] = (_message, id);
      });
      // La decisión queda en el borrador incluso si falla el guardado local.
      await widget.repository.saveMessage(
        activity: activity,
        message: selectedText,
      );
    } catch (_) {
      if (mounted) {
        _notice(
          'No se pudo guardar el mensaje. Se conserva en esta preparación.',
        );
      }
    } finally {
      if (mounted) setState(() => _editingMessage = false);
    }
  }

  Future<String?> _writeMessage() async {
    // TextFormField mantiene el controlador durante toda la vida del diálogo.
    var messageText = _message ?? '';
    return showDialog<String>(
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
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(
        backgroundColor: _background,
        body: SafeArea(
          child: Center(
            child: EunoraLoadingIndicator(label: 'Preparando enfoque…'),
          ),
        ),
      );
    }
    if (_data == null || _data!.activity?.id != _activity?.id) {
      return Scaffold(
        backgroundColor: _background,
        body: SafeArea(
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('No pudimos preparar la sesión.'),
                TextButton(
                  onPressed: () => _load(),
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
      body: SafeArea(child: _canvas(_data!)),
    );
  }
}

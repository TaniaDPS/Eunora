part of '../profile.dart';

class EunoraNotificationsPage extends StatefulWidget {
  const EunoraNotificationsPage({
    super.key,
    this.onTabSelected,
    this.settings,
    this.reminders,
    this.onOpenPermissions,
  });

  final ValueChanged<int>? onTabSelected;
  final ApiSettings? settings;
  final LocalReminders? reminders;
  final Future<void> Function()? onOpenPermissions;

  @override
  State<EunoraNotificationsPage> createState() =>
      _EunoraNotificationsPageState();
}

class _EunoraNotificationsPageState extends State<EunoraNotificationsPage>
    with WidgetsBindingObserver {
  Json _choices = {...reminderDefaults};
  Json _access = {'permission': 'checking'};
  Json _preferences = {};
  bool _busy = false;
  bool _ready = false;
  String? _owner;
  String? _error;
  int _generation = 0;

  bool get _editable =>
      _ready && !_busy && widget.settings != null && widget.reminders != null;

  Json get _daily => {
    'version': 1,
    'habits_enabled': false,
    'habits_time': '20:00',
    'goals_enabled': false,
    'goals_time': '19:00',
    ...?(_choices['daily_reminder_draft'] as Map?)?.cast<String, dynamic>(),
  };

  bool get _quiet =>
      _preferences['quiet_start'] != null && _preferences['quiet_end'] != null;

  String _clock(Object? value, String fallback) {
    final text = value is String ? value : fallback;
    return text.length >= 5 ? text.substring(0, 5) : fallback;
  }

  TimeOfDay _time(String value) {
    final parts = value.split(':');
    return TimeOfDay(hour: int.parse(parts[0]), minute: int.parse(parts[1]));
  }

  String _encode(TimeOfDay value) =>
      '${value.hour.toString().padLeft(2, '0')}:'
      '${value.minute.toString().padLeft(2, '0')}';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.settings?.api.sessions.addListener(_sessionChanged);
    _load();
  }

  @override
  void dispose() {
    _generation++;
    WidgetsBinding.instance.removeObserver(this);
    widget.settings?.api.sessions.removeListener(_sessionChanged);
    super.dispose();
  }

  void _sessionChanged() {
    _generation++;
    if (!mounted) return;
    setState(() {
      _ready = false;
      _owner = null;
      _choices = {...reminderDefaults};
      _preferences = {};
    });
    _load();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && !_busy) _load();
  }

  Future<void> _load() async {
    final generation = ++_generation;
    setState(() {
      _busy = true;
      _ready = false;
      _error = null;
    });

    try {
      final access =
          await widget.reminders?.platform.status() ??
          {'permission': 'unsupported'};
      if (!mounted || generation != _generation) return;
      setState(() => _access = access);

      final settings = widget.settings;
      if (settings == null || widget.reminders == null) {
        throw StateError('No settings connection');
      }

      final owner = await settings.api.sessions.localProfileId();
      if (owner == null || settings.api.sessions.canStartNew) {
        throw StateError('No active profile');
      }

      final choices = await LocalContent(settings.api)
          .read('reminders', 'settings');
      final preferences = await settings.preferences();

      if (!mounted || generation != _generation) return;
      if (await settings.api.sessions.localProfileId() != owner) return;
      if (!mounted || generation != _generation) return;

      setState(() {
        _owner = owner;
        _choices = {...reminderDefaults, ...choices};
        _preferences = preferences;
        _ready = true;
      });
    } catch (_) {
      if (mounted && generation == _generation) {
        setState(() {
          _error = 'No pudimos cargar tus ajustes. Inténtalo nuevamente.';
        });
      }
    } finally {
      if (mounted && generation == _generation) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _commit(Future<void> Function() action) async {
    if (!_editable) return;
    final owner = _owner;
    setState(() {
      _busy = true;
      _error = null;
    });

    String? failure;
    try {
      final sessions = widget.settings!.api.sessions;
      if (owner == null ||
          await sessions.localProfileId() != owner ||
          sessions.canStartNew) {
        throw StateError('Profile changed');
      }
      await action();
    } catch (_) {
      failure = 'No pudimos confirmar el cambio. Revisa el estado e inténtalo otra vez.';
    }

    if (!mounted) return;
    await _load();
    if (mounted && _owner == owner && failure != null) {
      setState(() => _error = failure);
    }
  }

  Future<void> _saveChoices(Json changes) => _commit(() async {
    await widget.reminders!.saveChoices({..._choices, ...changes});
  });

  Future<void> _saveDaily(Json changes) => _commit(() async {
    final daily = {..._daily, ...changes};

    if ((daily['habits_enabled'] == true || daily['goals_enabled'] == true) &&
        _preferences['notifications_enabled'] != true) {
      await widget.settings!.updatePreferences({'notifications_enabled': true});
    }

    await widget.reminders!.saveChoices({
      ..._choices,
      'habits': false,
      'daily_reminder_draft': daily,
    });
  });

  Future<void> _toggleScheduled(String key, bool value) => _commit(() async {
    await widget.reminders!.saveChoices({..._choices, key: value});
    if (value && _preferences['notifications_enabled'] != true) {
      await widget.settings!.updatePreferences({'notifications_enabled': true});
      await widget.reminders!.refresh();
    }
  });

  Future<void> _openSettings() async {
    final open = widget.onOpenPermissions;
    if (_busy || open == null) return;

    await open();
    if (mounted) await _load();
  }

  Future<void> _chooseLead() async {
    final selected = await showEunoraSelectionPage<int>(
      context: context,
      builder: (sheetContext) => ListView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: IconButton(
              tooltip: 'Cerrar',
              onPressed: () => Navigator.pop(sheetContext),
              icon: const Icon(Icons.arrow_back, color: EunoraTokens.ink),
            ),
          ),
          const Padding(
            padding: EdgeInsets.all(16),
            child: Text(
              '¿Cuándo recordar la actividad?',
              textAlign: TextAlign.center,
              style: EunoraTypography.cardTitleStyle,
            ),
          ),
          for (final minutes in [0, 5, 10, 15, 30, 60])
            ListTile(
              title: Text(
                minutes == 0 ? 'Al comenzar' : '$minutes minutos antes',
              ),
              trailing: _choices['lead_minutes'] == minutes
                  ? const Icon(Icons.check, color: EunoraTokens.brandTeal)
                  : null,
              onTap: () => Navigator.pop(sheetContext, minutes),
            ),
        ],
      ),
    );
    if (selected != null && mounted) {
      await _saveChoices({'lead_minutes': selected});
    }
  }

  Future<void> _chooseDailyTime(String kind) async {
    final selected = await showTimePicker(
      context: context,
      initialTime: _time(_daily['${kind}_time'] as String),
      helpText: kind == 'habits'
          ? 'Hora del recordatorio de hábitos'
          : 'Hora del recordatorio de objetivos',
    );
    if (selected != null && mounted) {
      await _saveDaily({'${kind}_time': _encode(selected)});
    }
  }

  Future<void> _chooseQuiet() async {
    final from = await showTimePicker(
      context: context,
      initialTime: _time(_clock(_preferences['quiet_start'], '22:00')),
      helpText: 'Dejar de recibir sugerencias desde',
    );
    if (from == null || !mounted) return;

    final until = await showTimePicker(
      context: context,
      initialTime: _time(_clock(_preferences['quiet_end'], '08:00')),
      helpText: 'Volver a recibir sugerencias desde',
    );
    if (until == null || !mounted) return;

    if (from == until) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Elige una hora de inicio y otra de término.'),
        ),
      );
      return;
    }

    await _commit(() async {
      await widget.settings!.updatePreferences({
        'quiet_start': '${_encode(from)}:00',
        'quiet_end': '${_encode(until)}:00',
      });
      await widget.reminders!.refresh();
    });
  }

  Future<void> _toggleQuiet(bool value) async {
    if (value) {
      await _chooseQuiet();
    } else {
      await _commit(() async {
        await widget.settings!.updatePreferences({
          'quiet_start': null,
          'quiet_end': null,
        });
        await widget.reminders!.refresh();
      });
    }
  }

  Widget _heading(String title, [String? subtitle]) => Padding(
    padding: const EdgeInsets.only(top: 24, bottom: 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: EunoraTypography.sectionTitleStyle),
        if (subtitle != null) ...[
          const SizedBox(height: 8),
          Text(subtitle, style: EunoraTypography.secondaryStyle),
        ],
      ],
    ),
  );

  Widget _row({
    required String title,
    required String subtitle,
    required String icon,
    required bool value,
    required ValueChanged<bool> onChanged,
    VoidCallback? onTap,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Material(
      color: Colors.white,
      shape: RoundedRectangleBorder(
        side: const BorderSide(color: EunoraTokens.border),
        borderRadius: BorderRadius.circular(16),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: _editable ? onTap : null,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
          child: Row(
            children: [
              _AssetIcon(path: icon, background: EunoraTokens.purple50),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: EunoraTypography.cardTitleStyle),
                    const SizedBox(height: 7),
                    Text(subtitle, style: EunoraTypography.secondaryStyle),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Switch(
                value: value,
                activeTrackColor: EunoraTokens.brandTeal,
                onChanged: _editable ? onChanged : null,
              ),
            ],
          ),
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final lead = _choices['lead_minutes'] as int;
    return EunoraProfileSubpage(
      title: 'Notificaciones',
      subtitle: 'Elige qué avisos quieres recibir.',
      onTabSelected: widget.onTabSelected,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _SettingsFeedback(busy: _busy, error: _error, onRetry: _load),
          _PermissionItem(
            title: 'Permiso del teléfono',
            subtitle: 'Android decide si Eunora puede mostrar notificaciones.',
            iconPath: _notificationIcon,
            background: EunoraTokens.purple50,
            border: EunoraTokens.purple300,
            iconColor: EunoraTokens.brandPurple,
            nativeStatus: _access['permission'] as String? ?? 'unknown',
            onTap: _busy || widget.onOpenPermissions == null
                ? null
                : _openSettings,
          ),
          if (_access['permission'] == 'denied') ...[
            const SizedBox(height: 12),
            const Text(
              'Tus horarios se conservan. Para recibir avisos, '
              'permite las notificaciones en los ajustes del teléfono.',
              style: EunoraTypography.secondaryStyle,
            ),
          ],
          if (widget.settings != null && widget.reminders != null) ...[
            _heading('Sugerencias de bienestar'),
            _row(
              title: 'Intervenciones en el teléfono',
              subtitle: 'Recibe una notificación cuando Eunora tenga una sugerencia para ti.',
              icon: _interventionIcon,
              value:
                  _preferences['notifications_enabled'] == true &&
                  _choices['interventions'] == true,
              onChanged: (value) => _commit(() async {
                if (value && _preferences['notifications_enabled'] != true) {
                  await widget.settings!.updatePreferences({
                    'notifications_enabled': true,
                  });
                }
                await widget.reminders!.saveChoices({
                  ..._choices,
                  'interventions': value,
                  'postponed': value,
                });
              }),
            ),
            if (_access['permission'] == 'granted' &&
                _access['intervention_heads_up'] != true)
              TextButton(
                onPressed: !_editable
                    ? null
                    : () => _commit(
                        widget.reminders!.platform.openInterventionSettings,
                      ),
                child: const Text('Configurar avisos emergentes en Android'),
              ),
          ],
          _heading(
            'Recordatorios que programas',
            'Toca una opción para cambiar su horario.',
          ),
          _row(
            title: 'Agenda',
            subtitle: lead == 0
                ? 'Al comenzar una actividad con horario'
                : '$lead minutos antes de una actividad',
            icon: _calendarIcon,
            value: _choices['agenda'] == true,
            onChanged: (value) => _toggleScheduled('agenda', value),
            onTap: _chooseLead,
          ),
          _row(
            title: 'Hábitos',
            subtitle: 'Pendientes de hoy · ${_daily['habits_time']}',
            icon: _habitIcon,
            value: _daily['habits_enabled'] == true,
            onChanged: (value) => _saveDaily({'habits_enabled': value}),
            onTap: () => _chooseDailyTime('habits'),
          ),
          _row(
            title: 'Objetivos',
            subtitle: 'Objetivos pendientes · ${_daily['goals_time']}',
            icon: _goalIcon,
            value: _daily['goals_enabled'] == true,
            onChanged: (value) => _saveDaily({'goals_enabled': value}),
            onTap: () => _chooseDailyTime('goals'),
          ),
          _heading('Silencio de Eunora'),
          _row(
            title: 'Horario sin sugerencias',
            subtitle: _quiet
                ? '${_clock(_preferences['quiet_start'], '22:00')} – '
                      '${_clock(_preferences['quiet_end'], '08:00')}'
                : 'Desactivado · Toca para elegir el horario',
            icon: _moonIcon,
            value: _quiet,
            onChanged: _toggleQuiet,
            onTap: _chooseQuiet,
          ),
          const Text(
            'Durante este horario no recibirás sugerencias ni '
            'intervenciones automáticas. Tus recordatorios seguirán activos.',
            style: EunoraTypography.secondaryStyle,
          ),
          if (widget.reminders?.error != null) ...[
            const SizedBox(height: 16),
            const Text(
              'La programación de avisos necesita volver a comprobarse.',
              style: EunoraTypography.secondaryStyle,
            ),
            TextButton(
              onPressed: !_editable
                  ? null
                  : () => _commit(() => widget.reminders!.refresh()),
              child: const Text('Reintentar programación'),
            ),
          ],
        ],
      ),
    );
  }
}

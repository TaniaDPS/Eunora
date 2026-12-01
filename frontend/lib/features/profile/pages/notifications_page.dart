part of '../profile.dart';

class EunoraNotificationsPage extends StatefulWidget {
  const EunoraNotificationsPage({
    super.key,
    this.onTabSelected,
    this.settings,
    this.reminders,
  });

  final ValueChanged<int>? onTabSelected;
  final ApiSettings? settings;
  final LocalReminders? reminders;

  @override
  State<EunoraNotificationsPage> createState() =>
      _EunoraNotificationsPageState();
}

class _EunoraNotificationsPageState extends State<EunoraNotificationsPage>
    with WidgetsBindingObserver {
  // Estado local de las preferencias.
  bool enabled = _ProfileDefaults.notificationsEnabled;
  bool interventions = _ProfileDefaults.interventionNotifications;
  bool habits = _ProfileDefaults.habitNotifications;
  bool weeklySummary = _ProfileDefaults.weeklySummaryNotifications;
  bool silentHours = _ProfileDefaults.silentHoursEnabled;
  TimeOfDay silentFrom = const TimeOfDay(
    hour: _ProfileDefaults.silentFromHour,
    minute: 0,
  );
  TimeOfDay silentUntil = const TimeOfDay(
    hour: _ProfileDefaults.silentUntilHour,
    minute: 0,
  );

  bool _busy = false;
  String? _error;
  Json _choices = {}, _access = {};
  bool get _api => widget.settings != null;
  bool get _available =>
      widget.reminders != null && _access['permission'] != 'unsupported';
  bool _channel(String name) => (_access['channels'] as Map?)?[name] != false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (_api) {
      enabled = interventions = habits = weeklySummary = silentHours = false;
      _load();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_api && state == AppLifecycleState.resumed && !_busy) _load();
  }

  Future<void> _load() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final preferences = await widget.settings!.preferences();
      final choices = await LocalContent(widget.settings!.api)
          .read('reminders', 'settings');
      final access =
          await widget.reminders?.platform.status() ??
          {'permission': 'unsupported'};
      if (!mounted) return;
      setState(() {
        _choices = {...reminderDefaults, ...choices};
        _access = access;
        _error = widget.reminders?.error;
        enabled =
            preferences['notifications_enabled'] == true &&
            access['permission'] == 'granted' &&
            _error == null;
        interventions =
            (_choices['interventions'] == true ||
                _choices['postponed'] == true) &&
            _channel('intervention');
        habits =
            (_choices['habits'] == true || _choices['agenda'] == true) &&
            _channel('agenda');
        weeklySummary = false;
        silentHours =
            preferences['quiet_start'] != null &&
            preferences['quiet_end'] != null;
        if (silentHours) {
          TimeOfDay clock(String value) => TimeOfDay(
            hour: int.parse(value.split(':')[0]),
            minute: int.parse(value.split(':')[1]),
          );
          silentFrom = clock(preferences['quiet_start'] as String);
          silentUntil = clock(preferences['quiet_end'] as String);
        }
      });
    } catch (error) {
      if (mounted) {
        setState(() {
          enabled = false;
          _error = _settingsError(error);
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _retry() async {
    if (_busy) return;
    await _commit(() async {
      await widget.reminders?.refresh();
    });
  }

  Future<void> _commit(Future<void> Function() action) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    Object? failure;
    try {
      await action();
    } catch (error) {
      failure = error;
    }
    if (!mounted) return;
    await _load();
    if (mounted && failure != null) {
      setState(() => _error = _settingsError(failure!));
    }
  }

  Future<void> _preferences(Json changes) => _commit(() async {
    await widget.settings!.updatePreferences(changes);
    await widget.reminders?.refresh();
  });

  Future<void> _choicesChanged(Json changes) =>
      _commit(() => widget.reminders!.saveChoices({..._choices, ...changes}));

  Future<void> _details() async {
    await showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Opciones de avisos'),
        content: SizedBox(
          width: 400,
          child: SingleChildScrollView(
            child: ReminderControls(
              controller: widget.reminders!,
              enabled: !_busy,
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('Cerrar'),
          ),
        ],
      ),
    );
    if (mounted) await _load();
  }

  Future<void> _silentChanged(bool value) async {
    if (!_api) {
      setState(() => silentHours = value);
      return;
    }
    if (value) {
      await _chooseSilentHours();
    } else {
      await _preferences({'quiet_start': null, 'quiet_end': null});
    }
  }

  // Acciones del usuario.
  Future<void> _setNotificationsEnabled(bool value) async {
    if (_api) {
      await _commit(() async {
        if (value) {
          final access = await widget.reminders!.platform.requestPermission();
          if (access['permission'] != 'granted') {
            throw const ApiException(null, 'Permission denied');
          }
        }
        await widget.settings!.updatePreferences({
          'notifications_enabled': value,
        });
        await widget.reminders?.refresh();
      });
      return;
    }
    if (!value) {
      setState(() => enabled = false);
      return;
    }
    final allowed = await _requestSimulatedPermission(
      context,
      title: 'Permitir notificaciones',
      text: 'Eunora usará avisos solo para los recordatorios que elijas. Este permiso está simulado por ahora.',
    );
    if (allowed && mounted) setState(() => enabled = true);
  }

  Future<void> _chooseSilentHours() async {
    final from = await showTimePicker(
      context: context,
      initialTime: silentFrom,
      helpText: 'Comenzar silencio',
    );
    if (from == null || !mounted) return;
    final until = await showTimePicker(
      context: context,
      initialTime: silentUntil,
      helpText: 'Finalizar silencio',
    );
    if (until == null || !mounted) return;
    if (_api) {
      String clock(TimeOfDay value) =>
          '${value.hour.toString().padLeft(2, '0')}:${value.minute.toString().padLeft(2, '0')}:00';
      await _preferences({
        'quiet_start': clock(from),
        'quiet_end': clock(until),
      });
      return;
    }
    setState(() {
      silentFrom = from;
      silentUntil = until;
      silentHours = true;
    });
  }

  // Composición visual de la página.
  @override
  Widget build(BuildContext context) => EunoraProfileSubpage(
    title: 'Notificaciones',
    subtitle: 'Recordatorios y pausas suaves.',
    onTabSelected: widget.onTabSelected,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_api)
          _SettingsFeedback(busy: _busy, error: _error, onRetry: _retry),
        _MasterPreference(
          iconPath: _notificationIcon,
          title: 'Permitir notificaciones',
          value: enabled,
          onChanged: _api && (_busy || _error != null || !_available)
              ? null
              : _setNotificationsEnabled,
        ),
        if (_api && _available && _access['permission'] != 'granted')
          Text(
            'Permiso de Android pendiente o denegado. Activa el control para solicitarlo.',
            style: EunoraTypography.captionStyle,
          ),
        if (_api && _available)
          TextButton(
            onPressed: _busy
                ? null
                : () => _commit(widget.reminders!.platform.openSettings),
            child: const Text('Ajustes de Android'),
          ),
        if (_api && !_available)
          Text(
            'Avisos disponibles en Android.',
            style: EunoraTypography.captionStyle,
          ),
        const SizedBox(height: 18),
        const _SectionTitle('Qué quieres recibir'),
        const SizedBox(height: 8),
        EunoraProfileToggleRow(
          iconPath: _lotusIcon,
          title: 'Intervenciones',
          subtitle: _api && !_channel('intervention')
              ? 'Canal desactivado en Android'
              : 'Pausas cuando podrían ayudarte',
          value: interventions && enabled,
          onChanged: _api
              ? (_busy ||
                        _error != null ||
                        !enabled ||
                        !_channel('intervention')
                    ? null
                    : (value) => _choicesChanged({
                        'interventions': value,
                        'postponed': value,
                      }))
              : (value) => setState(() => interventions = value),
        ),
        EunoraProfileToggleRow(
          iconPath: _habitIcon,
          title: 'Hábitos y actividades',
          subtitle: 'Avisos de lo que elegiste hacer',
          value: habits && enabled,
          onChanged: _api
              ? (_busy || _error != null || !enabled || !_channel('agenda')
                    ? null
                    : (value) =>
                          _choicesChanged({'habits': value, 'agenda': value}))
              : (value) => setState(() => habits = value),
        ),
        EunoraProfileToggleRow(
          iconPath: _analyticIcon,
          title: 'Resumen semanal',
          subtitle: _api ? 'Aún no disponible' : 'Un vistazo a tus avances',
          value: weeklySummary && enabled,
          onChanged: _api
              ? null
              : (value) => setState(() => weeklySummary = value),
        ),
        const SizedBox(height: 10),
        const _SectionTitle('Momentos de silencio'),
        const SizedBox(height: 8),
        _SilentHoursRow(
          iconPath: _moonIcon,
          subtitle: silentHours
              ? '${silentFrom.format(context)} a ${silentUntil.format(context)}'
              : 'Desactivado',
          value: silentHours && (_api || enabled),
          onChanged: (_api || enabled) && !_busy && _error == null
              ? _silentChanged
              : null,
          onEdit: (_api || enabled) && !_busy && _error == null
              ? _chooseSilentHours
              : null,
        ),
        const SizedBox(height: 12),
        if (_api && widget.reminders != null)
          TextButton.icon(
            onPressed: _busy ? null : _details,
            icon: const Icon(Icons.info_outline),
            label: const Text('Permisos y opciones de avisos'),
          ),
        EunoraProfileInfoCard(
          iconPath: _alertIcon,
          text: 'Eunora no enviará avisos fuera de lo que elijas.',
          textAlign: TextAlign.center,
          color: EunoraTokens.purple50,
          borderColor: EunoraTokens.purple300,
          iconBackground: Colors.white,
        ),
      ],
    ),
  );
}

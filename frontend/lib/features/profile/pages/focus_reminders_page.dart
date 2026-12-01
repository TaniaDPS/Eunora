part of '../profile.dart';

class EunoraFocusRemindersPage extends StatefulWidget {
  const EunoraFocusRemindersPage({
    super.key,
    this.onTabSelected,
    this.settings,
    this.reminders,
  });

  final ValueChanged<int>? onTabSelected;
  final ApiSettings? settings;
  final LocalReminders? reminders;

  @override
  State<EunoraFocusRemindersPage> createState() =>
      _EunoraFocusRemindersPageState();
}

class _EunoraFocusRemindersPageState extends State<EunoraFocusRemindersPage>
    with WidgetsBindingObserver {
  // Estado local de los recordatorios.
  bool enabled = _ProfileDefaults.focusRemindersEnabled;
  bool postponedSession = _ProfileDefaults.postponedSessionReminder;
  bool afterPause = _ProfileDefaults.afterPauseReminder;
  String frequency = _ProfileDefaults.focusReminderFrequency;
  int activityLeadMinutes = _ProfileDefaults.activityLeadMinutes;

  bool _busy = false;
  String? _error;
  Json _choices = {};
  bool _canRemind = false;
  bool _focusChannel = false;
  int? _limit;
  bool get _api => widget.settings != null;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (_api) {
      enabled = postponedSession = afterPause = false;
      frequency = '';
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
        _error = widget.reminders?.error;
        _canRemind =
            widget.reminders != null &&
            preferences['notifications_enabled'] == true &&
            access['permission'] == 'granted' &&
            _error == null;
        _focusChannel = (access['channels'] as Map?)?['focus'] != false;
        enabled = _canRemind && _choices['focus'] == true && _focusChannel;
        activityLeadMinutes = _choices['lead_minutes'] as int;
        postponedSession = false;
        afterPause = enabled;
        _limit = preferences['max_per_24_hours'] as int;
        frequency = switch (preferences['max_per_24_hours']) {
          1 => 'Suave',
          4 => 'Equilibrada',
          6 => 'Frecuente',
          _ => '',
        };
      });
    } catch (error) {
      if (mounted) {
        setState(() {
          enabled = false;
          _canRemind = false;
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

  // Datos derivados del estado.
  String get _activityLeadLabel => activityLeadMinutes == 0
      ? 'Al comenzar la actividad'
      : activityLeadMinutes == 60
      ? '1 hora antes'
      : '$activityLeadMinutes minutos antes';

  // Acciones del usuario.
  Future<void> _chooseActivityLeadTime() async {
    const options = <int>[0, 5, 10, 15, 30, 60];
    final selected = await showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                '¿Cuándo quieres que te recordemos?',
                textAlign: TextAlign.center,
                style: EunoraTypography.pageTitleStyle.copyWith(
                  color: EunoraTokens.blue700,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'Elige con cuánta anticipación quieres recibir el aviso.',
                textAlign: TextAlign.center,
                style: EunoraTypography.bodyStyle.copyWith(
                  color: EunoraTokens.muted,
                ),
              ),
              const SizedBox(height: 10),
              for (final minutes in options)
                ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 8),
                  title: Text(
                    minutes == 0
                        ? 'Al comenzar'
                        : minutes == 60
                        ? '1 hora antes'
                        : '$minutes minutos antes',
                    style: EunoraTypography.bodyStyle,
                  ),
                  trailing: minutes == activityLeadMinutes
                      ? const Icon(
                          Icons.check_circle_rounded,
                          color: EunoraTokens.brandTeal,
                        )
                      : null,
                  onTap: () => Navigator.pop(sheetContext, minutes),
                ),
            ],
          ),
        ),
      ),
    );
    if (selected != null && mounted) {
      if (_api) {
        await _commit(
          () => widget.reminders!.saveChoices({
            ..._choices,
            'lead_minutes': selected,
          }),
        );
      } else {
        setState(() => activityLeadMinutes = selected);
      }
    }
  }

  void _setEnabled(bool value) {
    if (_api) {
      _commit(
        () => widget.reminders!.saveChoices({..._choices, 'focus': value}),
      );
      return;
    }
    setState(() => enabled = value);
  }

  void _setPostponedSession(bool value) {
    setState(() => postponedSession = value);
  }

  void _setAfterPause(bool value) {
    setState(() => afterPause = value);
  }

  void _setFrequency(String value) {
    if (_api) {
      _commit(() async {
        await widget.settings!.updatePreferences({
          'max_per_24_hours': {
            'Suave': 1,
            'Equilibrada': 4,
            'Frecuente': 6,
          }[value],
        });
        await widget.reminders?.refresh();
      });
      return;
    }
    setState(() => frequency = value);
  }

  // Composición visual de la página.
  @override
  Widget build(BuildContext context) => EunoraProfileSubpage(
    title: 'Recordatorios de foco',
    subtitle: 'Apoyo suave para empezar y retomar.',
    onTabSelected: widget.onTabSelected,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_api)
          _SettingsFeedback(busy: _busy, error: _error, onRetry: _retry),
        if (_api && !_canRemind)
          Text(
            'Activa Notificaciones y su permiso Android para recibir avisos.',
            style: EunoraTypography.captionStyle,
          ),
        if (_api && _canRemind && !_focusChannel)
          Text(
            'El canal de foco está desactivado en los ajustes de Android.',
            style: EunoraTypography.captionStyle,
          ),
        // Interruptor principal.
        Container(
          width: double.infinity,
          constraints: const BoxConstraints(minHeight: 74),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: Colors.white,
            border: Border.all(color: EunoraTokens.border),
            borderRadius: BorderRadius.circular(18),
          ),
          child: Row(
            children: [
              const _FocusIconCircle(
                iconPath: _focusreminderIcon,
                backgroundColor: EunoraTokens.blue50,
                iconColor: EunoraTokens.blue700,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      'Usar recordatorios de foco',
                      style: EunoraTypography.bodyStyle.copyWith(
                        color: EunoraTokens.blue700,

                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    SizedBox(height: 3),
                    Text(
                      enabled ? 'Activados' : 'Desactivados',
                      style: EunoraTypography.secondaryStyle.copyWith(
                        color: EunoraTokens.muted,
                      ),
                    ),
                  ],
                ),
              ),
              Switch(
                value: enabled,
                onChanged:
                    _api &&
                        (_busy ||
                            _error != null ||
                            !_canRemind ||
                            !_focusChannel)
                    ? null
                    : _setEnabled,
                activeThumbColor: Colors.white,
                activeTrackColor: EunoraTokens.brandTeal,
                inactiveThumbColor: Colors.white,
                inactiveTrackColor: EunoraTokens.neutral200,
              ),
            ],
          ),
        ),

        const SizedBox(height: 18),
        const _SectionTitle('Cuándo recordarme'),
        const SizedBox(height: 8),

        // Antes de una actividad: solo lleva flecha.
        _FocusReminderRow(
          iconPath: _calendarIcon,
          iconBackground: EunoraTokens.blue50,
          iconColor: EunoraTokens.blue700,
          title: 'Antes de una actividad',
          subtitle: _activityLeadLabel,
          onTap: _api
              ? (!_busy &&
                        _error == null &&
                        _canRemind &&
                        _choices['agenda'] == true
                    ? _chooseActivityLeadTime
                    : null)
              : enabled
              ? _chooseActivityLeadTime
              : null,
        ),

        const SizedBox(height: 2),

        // Sesión postergada: lleva interruptor.
        _FocusReminderRow(
          iconPath: _resumeIcon,
          iconBackground: EunoraTokens.teal50,
          iconColor: EunoraTokens.teal700,
          title: 'Si postergo una sesión',
          subtitle: _api ? 'A\u00fan no disponible' : 'Recordar una sola vez',
          switchValue: postponedSession && enabled,
          onSwitchChanged: !_api && enabled ? _setPostponedSession : null,
        ),

        const SizedBox(height: 2),

        // Después de una pausa: lleva interruptor.
        _FocusReminderRow(
          iconPath: _pauseIcon,
          iconBackground: EunoraTokens.purple50,
          iconColor: EunoraTokens.purple700,
          title: 'Después de una pausa',
          subtitle: _api ? 'Incluido con foco' : 'Preguntar si quiero retomar',
          switchValue: afterPause && enabled,
          onSwitchChanged: !_api && enabled ? _setAfterPause : null,
        ),

        const SizedBox(height: 18),
        const _SectionTitle('Frecuencia'),
        const SizedBox(height: 10),

        // Botones de frecuencia.
        Row(
          children: [
            Expanded(
              child: _FrequencyButton(
                label: 'Suave',
                selected: frequency == 'Suave',
                onPressed: _busy || _error != null
                    ? null
                    : () => _setFrequency('Suave'),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _FrequencyButton(
                label: 'Equilibrada',
                selected: frequency == 'Equilibrada',
                onPressed: _busy || _error != null
                    ? null
                    : () => _setFrequency('Equilibrada'),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _FrequencyButton(
                label: 'Frecuente',
                selected: frequency == 'Frecuente',
                onPressed: _busy || _error != null
                    ? null
                    : () => _setFrequency('Frecuente'),
              ),
            ),
          ],
        ),

        const SizedBox(height: 8),
        Text(
          _api
              ? 'Hasta ${_limit ?? '—'} sugerencias en 24 horas. No cambia los avisos de actividades o fin de foco.'
              : switch (frequency) {
                  'Suave' => 'Pocos recordatorios, solo en los momentos más importantes.',
                  'Frecuente' => 'Más apoyo durante el día, respetando siempre tus momentos de silencio.',
                  _ => 'Un equilibrio entre acompañarte y dejarte avanzar a tu ritmo.',
                },
          textAlign: TextAlign.center,
          style: EunoraTypography.secondaryStyle.copyWith(
            color: EunoraTokens.muted,
          ),
        ),

        const SizedBox(height: 16),

        // Tarjeta informativa inferior.
        Container(
          width: double.infinity,
          constraints: const BoxConstraints(minHeight: 68),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            color: EunoraTokens.purple50,
            border: Border.all(color: EunoraTokens.purple300),
            borderRadius: BorderRadius.circular(16),
          ),
          child: Row(
            children: [
              Container(
                width: 36,
                height: 36,
                padding: const EdgeInsets.all(8),
                decoration: const BoxDecoration(
                  color: Colors.white,
                  shape: BoxShape.circle,
                ),

                child: Image.asset(
                  _sparklesIcon,
                  fit: BoxFit.contain,
                  errorBuilder: (_, _, _) => const Icon(
                    Icons.auto_awesome_outlined,
                    color: EunoraTokens.purple700,
                    size: 22,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  'Tus recordatorios se adaptan a tus actividades, no crean obligaciones.',
                  style: EunoraTypography.bodyStyle.copyWith(
                    color: EunoraTokens.purple700,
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

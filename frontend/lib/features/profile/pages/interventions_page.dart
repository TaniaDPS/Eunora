part of '../profile.dart';

class EunoraInterventionsPage extends StatefulWidget {
  const EunoraInterventionsPage({
    super.key,
    this.onTabSelected,
    this.onOpenHistory,
    this.settings,
    this.reminders,
  });

  final ValueChanged<int>? onTabSelected;
  final ApiSettings? settings;
  final LocalReminders? reminders;
  final Future<void> Function()? onOpenHistory;

  @override
  State<EunoraInterventionsPage> createState() =>
      _EunoraInterventionsPageState();
}

class _EunoraInterventionsPageState extends State<EunoraInterventionsPage> {
  static const _areas = {
    'enfoque': ('Enfoque', 'Te distraes mientras intentas concentrarte.'),
    'redes': ('Tiempo en apps', 'Acumulas mucho tiempo en aplicaciones.'),
    'descanso': (
      'Sueño',
      'Registras poca energía o usas el teléfono hasta tarde.',
    ),
    'bienestar': (
      'Emociones',
      'Tus registros de ánimo muestran un momento difícil.',
    ),
    'organizacion': ('Objetivos', 'Tienes objetivos pendientes de retomar.'),
  };

  static const _frequencies = [
    ('Más frecuente', 4, 'frequent'),
    ('Equilibrada', 2, 'balanced'),
    ('Más tranquila', 1, 'calm'),
  ];

  bool _busy = false;
  bool _ready = false;
  bool _enabled = false;
  int? _limit;
  int _generation = 0;
  String? _owner;
  String? _error;
  Json? _intention;
  Json _generalPreferences = {};

  bool get _editable => _ready && !_busy && widget.settings != null;

  String? get _category {
    for (final entry in intentionApiAreas.entries) {
      if (entry.value == _intention?['area']) return entry.key;
    }
    return null;
  }

  @override
  void initState() {
    super.initState();
    widget.settings?.api.sessions.addListener(_sessionChanged);
    _load();
  }

  @override
  void dispose() {
    _generation++;
    widget.settings?.api.sessions.removeListener(_sessionChanged);
    super.dispose();
  }

  void _sessionChanged() {
    if (!mounted) return;
    setState(() {
      _owner = null;
      _ready = false;
      _enabled = false;
      _limit = null;
      _intention = null;
      _generalPreferences = {};
    });
    _load();
  }

  Future<void> _load() async {
    final generation = ++_generation;
    setState(() {
      _busy = true;
      _ready = false;
      _error = null;
    });

    try {
      final settings = widget.settings;
      if (settings == null) throw StateError('No settings connection');

      final owner = await settings.api.sessions.localProfileId();
      if (owner == null || settings.api.sessions.canStartNew) {
        throw StateError('No active profile');
      }

      final preferences = await settings.preferences();
      Json? intention;
      try {
        intention = await settings.api.request(
          'GET',
          'guiding-intentions/current',
          expectedProfileId: owner,
        ) as Json;
      } on ApiException catch (error) {
        if (error.status != 404) rethrow;
      }

      if (!mounted || generation != _generation) return;
      if (await settings.api.sessions.localProfileId() != owner) return;
      if (!mounted || generation != _generation) return;

      setState(() {
        _owner = owner;
        _intention = intention;
        _generalPreferences = preferences;
        _enabled = preferences['suggestions_enabled'] == true;
        _limit = preferences['max_per_24_hours'] as int;
        _ready = true;
      });
    } catch (_) {
      if (mounted && generation == _generation) {
        setState(() {
          _error = 'No pudimos cargar tus preferencias. Inténtalo nuevamente.';
        });
      }
    } finally {
      if (mounted && generation == _generation) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _run(Future<void> Function(String owner) action) async {
    if (!_editable) return;
    final owner = _owner!;
    setState(() {
      _busy = true;
      _error = null;
    });

    String? failure;
    try {
      final sessions = widget.settings!.api.sessions;
      if (await sessions.localProfileId() != owner || sessions.canStartNew) {
        throw StateError('Profile changed');
      }
      await action(owner);
    } catch (_) {
      failure = 'No pudimos confirmar el cambio. Revisa el estado guardado.';
    }

    if (!mounted) return;
    await _load();
    if (mounted && _owner == owner && failure != null) {
      setState(() => _error = failure);
    }
  }

  Future<void> _setEnabled(bool value) => _run((_) async {
    await widget.settings!.updatePreferences({
      'suggestions_enabled': value,
      if (value) ...{
        'intention_deviation_enabled': true,
        'support_style': 'brief',
      },
    });
  });

  Future<void> _setFrequency(int limit) async {
    if (!_editable || _limit == limit) return;

    final settings = widget.settings!;
    final owner = _owner!;
    final previous = _limit;
    final generation = ++_generation;

    setState(() {
      _limit = limit;
      _busy = true;
      _error = null;
    });

    try {
      if (await settings.api.sessions.localProfileId() != owner ||
          settings.api.sessions.canStartNew) {
        throw StateError('Profile changed');
      }

      final saved = await settings.updatePreferences({
        'max_per_24_hours': limit,
      });

      if (!mounted || generation != _generation || _owner != owner) return;

      setState(() {
        _limit = saved['max_per_24_hours'] as int;
      });
    } catch (_) {
      if (!mounted || generation != _generation || _owner != owner) return;

      setState(() {
        _limit = previous;
        _ready = false;
        _error =
            'No pudimos confirmar la frecuencia. '
            'Pulsa Reintentar para consultar el valor guardado.';
      });
    } finally {
      if (mounted && generation == _generation && _owner == owner) {
        setState(() => _busy = false);
      }
    }
  }

  bool get _generalRulesSupported =>
      (_generalPreferences['general_usage_capture'] as Map?)?['supported'] ==
      true;

  TimeOfDay? _readRuleTime(Object? raw) {
    if (raw is! String) return null;
    final parts = raw.split(':');
    if (parts.length < 2) return null;
    final hour = int.tryParse(parts[0]);
    final minute = int.tryParse(parts[1]);
    if (hour == null ||
        minute == null ||
        hour < 0 ||
        hour > 23 ||
        minute < 0 ||
        minute > 59) {
      return null;
    }
    return TimeOfDay(hour: hour, minute: minute);
  }

  String _ruleClock(TimeOfDay time) =>
      '${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}:00';

  Future<void> _editGeneralRule() async {
    if (!_editable || !_generalRulesSupported) return;
    final owner = _owner;
    final sleep = _category == 'descanso';
    final key = sleep
        ? 'rest_minimum_usage_seconds'
        : 'recreational_daily_limit_seconds';
    final seconds = _generalPreferences[key] as int?;
    var start = _readRuleTime(_generalPreferences['rest_start']);
    var end = _readRuleTime(_generalPreferences['rest_end']);
    var minutes = seconds == null ? '' : (seconds / 60).ceil().toString();
    final selected = await showDialog<Json>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, update) {
          final count = int.tryParse(minutes);
          final valid =
              count != null &&
              count >= 1 &&
              count <= 1440 &&
              (!sleep || (start != null && end != null && start != end));
          return AlertDialog(
            title: Text(sleep ? 'Horario de descanso' : 'Límite recreativo'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    sleep
                        ? 'Elige tu horario y el mínimo de uso observado para sugerir una pausa.'
                        : 'Elige los minutos de uso recreativo observado al día que deseas tomar como referencia. No bloquea aplicaciones.',
                  ),
                  if (sleep) ...[
                    Text(
                      'Zona: ${_generalPreferences['time_zone'] ?? 'Sin confirmar'}',
                    ),
                    TextButton(
                      onPressed: () async {
                        final result = await showTimePicker(
                          context: context,
                          initialTime:
                              start ?? const TimeOfDay(hour: 22, minute: 0),
                        );
                        if (result != null && context.mounted) {
                          update(() => start = result);
                        }
                      },
                      child: Text(
                        'Inicio: ${start?.format(context) ?? 'Elegir'}',
                      ),
                    ),
                    TextButton(
                      onPressed: () async {
                        final result = await showTimePicker(
                          context: context,
                          initialTime:
                              end ?? const TimeOfDay(hour: 8, minute: 0),
                        );
                        if (result != null && context.mounted) {
                          update(() => end = result);
                        }
                      },
                      child: Text(
                        'Término: ${end?.format(context) ?? 'Elegir'}',
                      ),
                    ),
                  ],
                  TextFormField(
                    initialValue: minutes,
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(
                      labelText: sleep
                          ? 'Mínimo de uso (minutos)'
                          : 'Límite diario (minutos)',
                    ),
                    onChanged: (value) => update(() => minutes = value),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Las sugerencias respetan tus consentimientos, frecuencia y preferencias. No se activan por configurar este valor.',
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('Cancelar'),
              ),
              if (seconds != null)
                TextButton(
                  onPressed: () =>
                      Navigator.pop(dialogContext, <String, dynamic>{
                        key: null,
                        if (sleep) ...{'rest_start': null, 'rest_end': null},
                      }),
                  child: const Text('Quitar'),
                ),
              FilledButton(
                onPressed: !valid
                    ? null
                    : () => Navigator.pop(dialogContext, <String, dynamic>{
                        key: int.parse(minutes) * 60,
                        if (sleep) ...{
                          'rest_start': _ruleClock(start!),
                          'rest_end': _ruleClock(end!),
                        },
                      }),
                child: const Text('Guardar'),
              ),
            ],
          );
        },
      ),
    );
    if (!mounted || selected == null || owner != _owner) return;
    await _run((_) async {
      await widget.settings!.updatePreferences(selected);
    });
  }

  Widget _generalRuleCard() {
    final sleep = _category == 'descanso';
    final seconds =
        _generalPreferences[sleep
                ? 'rest_minimum_usage_seconds'
                : 'recreational_daily_limit_seconds']
            as int?;
    final start = _readRuleTime(_generalPreferences['rest_start']);
    final end = _readRuleTime(_generalPreferences['rest_end']);
    final subtitle =
        seconds == null || (sleep && (start == null || end == null))
        ? 'Sin configurar'
        : sleep
        ? '${start!.format(context)} – ${end!.format(context)} · ${(seconds / 60).ceil()} min'
        : '${(seconds / 60).ceil()} min al día';
    return EunoraProfileCard(
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  sleep ? 'Horario de descanso' : 'Límite recreativo',
                  style: EunoraTypography.cardTitleStyle,
                ),
                Text(subtitle, style: EunoraTypography.secondaryStyle),
              ],
            ),
          ),
          TextButton(
            onPressed: _editable ? _editGeneralRule : null,
            child: const Text('Editar'),
          ),
        ],
      ),
    );
  }

  Future<void> _changeIntention() async {
    if (!_editable) return;

    final settings = widget.settings!;
    await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => EunoraMiIntencionPage(
          repository: ApiIntentionRepository(
            settings.api,
            LocalContent(settings.api),
          ),
        ),
      ),
    );

    if (mounted) await _load();
  }

  String? get _intentionMessage {
    final category = _category;
    if (category == null || _intention == null) return null;

    return intentionPresetTitle(
      category,
      _intention!['statement_key'] as String?,
    );
  }

  (String, Color, Color) _appearance(String? category) => switch (category) {
    'enfoque' => (
      _compassIcon,
      const Color(0xFFDDF4EB),
      const Color(0xFF176B66),
    ),
    'redes' => (
      _analyticIcon,
      const Color(0xFFE6EEFF),
      const Color(0xFF456AA3),
    ),
    'descanso' => (_moonIcon, const Color(0xFFEEE7FF), const Color(0xFF7660AD)),
    'bienestar' => (
      _emotionIcon,
      const Color(0xFFFFE5EF),
      const Color(0xFFB46588),
    ),
    'organizacion' => (
      _goalIcon,
      const Color(0xFFFFEFCB),
      const Color(0xFF9C762E),
    ),
    _ => (_compassIcon, EunoraTokens.purple50, EunoraTokens.brandPurple),
  };

  Widget _intentionIcon(String? category, {double size = 40}) {
    final appearance = _appearance(category);
    return Container(
      width: size,
      height: size,
      padding: EdgeInsets.all(size * 0.22),
      decoration: BoxDecoration(color: appearance.$2, shape: BoxShape.circle),
      child: Image.asset(
        appearance.$1,
        color: appearance.$3,
        fit: BoxFit.contain,
      ),
    );
  }

  Widget _heading(String title) => Padding(
    padding: const EdgeInsets.only(top: 14, bottom: 8),
    child: Text(title, style: EunoraTypography.sectionTitleStyle),
  );

  @override
  Widget build(BuildContext context) => EunoraProfileSubpage(
    title: 'Intervenciones y sugerencias',
    subtitle: 'Elige cómo quieres que Eunora te acompañe.',
    onTabSelected: widget.onTabSelected,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: 16,
          child: _busy
              ? const Align(
                  alignment: Alignment.topCenter,
                  child: LinearProgressIndicator(
                    minHeight: 3,
                    color: EunoraTokens.brandTeal,
                  ),
                )
              : null,
        ),
        _SettingsFeedback(busy: false, error: _error, onRetry: _load),
        EunoraProfileCard(
          color: EunoraTokens.purple50,
          child: Row(
            children: [
              _AssetIcon(path: _notificationIcon, background: Colors.white),
              const SizedBox(width: 12),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Recibir intervenciones',
                      style: EunoraTypography.cardTitleStyle,
                    ),
                    SizedBox(height: 7),
                    Text(
                      'Puedes cambiarlo cuando quieras.',
                      style: EunoraTypography.secondaryStyle,
                    ),
                  ],
                ),
              ),
              Switch(
                value: _enabled,
                activeTrackColor: EunoraTokens.brandTeal,
                onChanged: _editable ? _setEnabled : null,
              ),
            ],
          ),
        ),
        const SizedBox(height: 6),
        EunoraProfileCard(
          child: InkWell(
            onTap: _editable ? _changeIntention : null,
            borderRadius: BorderRadius.circular(16),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      _intentionIcon(_category, size: 44),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Tu intención actual',
                              style: EunoraTypography.cardTitleStyle,
                            ),
                            const SizedBox(height: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 5,
                              ),
                              decoration: BoxDecoration(
                                color: _appearance(_category).$2,
                                borderRadius: BorderRadius.circular(20),
                              ),
                              child: Text(
                                !_ready
                                    ? 'Consultando'
                                    : _areas[_category]?.$1 ??
                                          'Sin seleccionar',
                                style: EunoraTypography.secondaryStyle.copyWith(
                                  color: _appearance(_category).$3,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      TextButton(
                        onPressed: _editable ? _changeIntention : null,
                        child: const Text('Cambiar'),
                      ),
                    ],
                  ),
                  if (_ready && _intentionMessage != null) ...[
                    const SizedBox(height: 16),
                    const Divider(height: 1),
                    const SizedBox(height: 14),
                    Text(
                      _intentionMessage!,
                      style: EunoraTypography.bodyStyle.copyWith(
                        color: EunoraTokens.ink,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 12),
        EunoraProfileCard(
          child: ExpansionTile(
            key: const PageStorageKey('intervention-explanations'),
            initiallyExpanded: false,
            maintainState: true,
            tilePadding: EdgeInsets.zero,
            childrenPadding: const EdgeInsets.only(bottom: 8),
            shape: const Border(),
            collapsedShape: const Border(),
            iconColor: EunoraTokens.brandTeal,
            collapsedIconColor: EunoraTokens.brandTeal,
            title: const Text(
              '¿Cuándo puede intervenir Eunora?',
              style: EunoraTypography.cardTitleStyle,
            ),
            children: [
              const Padding(
                padding: EdgeInsets.only(top: 8, bottom: 12),
                child: Text(
                  'Según tu intención actual y la información disponible.',
                  style: EunoraTypography.secondaryStyle,
                ),
              ),
              for (final entry in _areas.entries) ...[
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _intentionIcon(entry.key),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              entry.value.$1,
                              style: EunoraTypography.cardTitleStyle.copyWith(
                                color: EunoraTokens.ink,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              entry.value.$2,
                              style: EunoraTypography.secondaryStyle.copyWith(
                                color: EunoraTokens.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                if (entry.key != _areas.keys.last)
                  const Divider(height: 1, color: Color(0xFFEBEDF7)),
              ],
            ],
          ),
        ),
        if (_ready &&
            _generalRulesSupported &&
            (_category == 'redes' || _category == 'descanso')) ...[
          const SizedBox(height: 12),
          _generalRuleCard(),
        ],
        _heading('Frecuencia de sugerencias'),
        EunoraProfileCard(
          child: Column(
            children: [
              for (final option in _frequencies)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 1),
                  child: Material(
                    color: _limit == option.$2
                        ? const Color(0xFFDDF4EB)
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(12),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: _editable ? () => _setFrequency(option.$2) : null,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 10,
                        ),
                        child: Row(
                          children: [
                            Icon(
                              _limit == option.$2
                                  ? Icons.radio_button_checked
                                  : Icons.radio_button_unchecked,
                              size: 22,
                              color: _limit == option.$2
                                  ? EunoraTokens.brandTeal
                                  : EunoraTokens.muted,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Wrap(
                                alignment: WrapAlignment.spaceBetween,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                spacing: 12,
                                runSpacing: 4,
                                children: [
                                  Text(
                                    option.$1,
                                    style: EunoraTypography.bodyStyle.copyWith(
                                      fontWeight: _limit == option.$2
                                          ? FontWeight.w700
                                          : FontWeight.w500,
                                    ),
                                  ),
                                  Text(
                                    'Máximo ${option.$2} en 24 h',
                                    style: EunoraTypography.secondaryStyle,
                                  ),
                                ],
                              ),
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
        if (_ready && !_frequencies.any((option) => option.$2 == _limit))
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              'Tu límite guardado es $_limit. Elige una opción si quieres cambiarlo.',
              style: EunoraTypography.secondaryStyle,
            ),
          ),
        const SizedBox(height: 16),
        const EunoraProfileInfoCard(
          iconPath: _alertIcon,
          text:
              'La frecuencia es un máximo. Los avisos respetan tus permisos '
              'y el horario sin sugerencias de Notificaciones.',
          color: EunoraTokens.purple50,
          borderColor: EunoraTokens.purple300,
          spacious: true,
        ),
        if (widget.onOpenHistory != null) ...[
          const SizedBox(height: 16),
          OutlinedButton(
            onPressed: _busy ? null : widget.onOpenHistory,
            child: const Text('Ver mis intervenciones'),
          ),
        ],
      ],
    ),
  );
}

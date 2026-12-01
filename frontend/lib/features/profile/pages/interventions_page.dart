part of '../profile.dart';

class EunoraInterventionsPage extends StatefulWidget {
  const EunoraInterventionsPage({
    super.key,
    this.onTabSelected,
    this.onOpenHistory,
    this.settings,
  });

  final ValueChanged<int>? onTabSelected;
  final ApiSettings? settings;
  final Future<void> Function()? onOpenHistory;

  @override
  State<EunoraInterventionsPage> createState() =>
      _EunoraInterventionsPageState();
}

class _EunoraInterventionsPageState extends State<EunoraInterventionsPage> {
  // Estado local de las preferencias.
  bool enabled = _ProfileDefaults.interventionsEnabled;
  bool intentionDeviation = _ProfileDefaults.intentionDeviation;
  bool longSession = _ProfileDefaults.longSession;
  bool helpfulPattern = _ProfileDefaults.helpfulPattern;
  final selectedSupport = <String>{..._ProfileDefaults.selectedSupport};

  bool _busy = false;
  String? _error;
  String _supportStyle = '';
  bool get _api => widget.settings != null;

  @override
  void initState() {
    super.initState();
    if (_api) {
      enabled = intentionDeviation = longSession = helpfulPattern = false;
      selectedSupport.clear();
      _load();
    }
  }

  Future<void> _load() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final preferences = await widget.settings!.preferences();
      if (!mounted) return;
      setState(() {
        enabled = preferences['suggestions_enabled'] == true;
        intentionDeviation = preferences['intention_deviation_enabled'] == true;
        longSession = false;
        helpfulPattern = false;
        selectedSupport.clear();
        _supportStyle = preferences['support_style'] as String;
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

  Future<void> _save(Json changes) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    Object? failure;
    try {
      await widget.settings!.updatePreferences(changes);
    } catch (error) {
      failure = error;
    }
    if (!mounted) return;
    await _load();
    if (mounted && failure != null) {
      setState(() => _error = _settingsError(failure!));
    }
  }

  // Acciones del usuario.
  void _toggleSupport(String value) {
    setState(() {
      if (selectedSupport.contains(value)) {
        selectedSupport.remove(value);
      } else {
        selectedSupport.add(value);
      }
    });
  }

  Future<void> _openInterventionsHistory() async {
    final openHistory = widget.onOpenHistory;
    if (openHistory == null) {
      _showMessage(
        context,
        'Historial de intervenciones',
        'El historial estará disponible al conectar Analítica.',
      );
      return;
    }
    await openHistory();
  }

  // Composición visual de la página.
  @override
  Widget build(BuildContext context) => EunoraProfileSubpage(
    title: 'Intervenciones y sugerencias',
    subtitle: 'Tú decides cuándo puede acompañarte Eunora.',
    onTabSelected: widget.onTabSelected,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_api) _SettingsFeedback(busy: _busy, error: _error, onRetry: _load),
        _MasterPreference(
          iconPath: _sparklesIcon,
          title: 'Permitir sugerencias',
          value: enabled,
          onChanged: _busy || _error != null
              ? null
              : _api
              ? (value) => _save({'suggestions_enabled': value})
              : (value) => setState(() => enabled = value),
        ),
        if (_api)
          Text(
            'Las sugerencias requieren consentimiento vigente. Los avisos también dependen de Notificaciones.',
            style: EunoraTypography.captionStyle,
          ),
        const SizedBox(height: 18),
        const _SectionTitle('Cuándo sugerir una pausa'),
        const SizedBox(height: 8),
        EunoraProfileToggleRow(
          iconPath: _compassIcon,
          title: 'Al desviarme de mi intención',
          subtitle: 'Según el límite que elegiste',
          value: intentionDeviation && enabled,
          onChanged: _busy || _error != null || (_api && !enabled)
              ? null
              : _api
              ? (value) => _save({'intention_deviation_enabled': value})
              : (value) => setState(() => intentionDeviation = value),
        ),
        EunoraProfileToggleRow(
          iconPath: _focusreminderIcon,
          title: 'Después de mucho tiempo seguido',
          subtitle: _api
              ? 'A\u00fan no disponible'
              : 'Cuando llevas un rato sin descansar',
          value: longSession && enabled,
          onChanged: _api
              ? null
              : (value) => setState(() => longSession = value),
        ),
        EunoraProfileToggleRow(
          iconPath: _analyticIcon,
          title: 'Si noto un patrón que puede ayudarte',
          subtitle: _api ? 'A\u00fan no disponible' : 'Basado en tus registros',
          value: helpfulPattern && enabled,
          onChanged: _api
              ? null
              : (value) => setState(() => helpfulPattern = value),
        ),
        const SizedBox(height: 18),

        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const _SectionTitle('Qué tipo de apoyo prefieres'),
              const SizedBox(height: 10),

              // Opciones centradas.
              _ChoiceGroup(
                options: const [
                  'Calmarme',
                  'Despejarme',
                  'Moverme',
                  'Entenderme',
                  'Desconectarme',
                ],
                selected: selectedSupport,
                multiSelect: true,
                onSelected: _api ? null : _toggleSupport,
              ),

              if (_api) ...[
                Text(
                  'Estos tipos de apoyo a\u00fan no son configurables. Puedes elegir el estilo disponible:',
                  style: EunoraTypography.captionStyle,
                ),
                const SizedBox(height: 8),
                _ChoiceGroup(
                  options: const [
                    'Breve',
                    'Reflexivo',
                    'Pr\u00e1ctico',
                    'Sin apoyo autom\u00e1tico',
                  ],
                  selected:
                      const {
                        'brief': 'Breve',
                        'reflective': 'Reflexivo',
                        'practical': 'Pr\u00e1ctico',
                        'disabled': 'Sin apoyo autom\u00e1tico',
                      }[_supportStyle] ??
                      '',
                  onSelected: _busy || _error != null
                      ? null
                      : (value) => _save({
                          'support_style': const {
                            'Breve': 'brief',
                            'Reflexivo': 'reflective',
                            'Pr\u00e1ctico': 'practical',
                            'Sin apoyo autom\u00e1tico': 'disabled',
                          }[value],
                        }),
                ),
                TextButton(
                  onPressed: _busy
                      ? null
                      : () async {
                          await Navigator.of(context).push<void>(
                            MaterialPageRoute(
                              builder: (_) => EunoraApiSettingsPage(
                                settings: widget.settings!,
                                onTabSelected: widget.onTabSelected,
                              ),
                            ),
                          );
                          if (mounted) _load();
                        },
                  child: const Text(
                    'Frecuencia, silencio y pausa de sugerencias',
                  ),
                ),
              ],
              const SizedBox(height: 16),

              // Botón como aparece en Figma.
              SizedBox(
                width: double.infinity,
                height: 50,
                child: OutlinedButton(
                  onPressed: _api && widget.onOpenHistory == null
                      ? null
                      : _openInterventionsHistory,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: EunoraTokens.brandPurple,
                    backgroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    side: const BorderSide(
                      color: EunoraTokens.purple300,
                      width: 1.2,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                  ),
                  child: Row(
                    children: [
                      SizedBox(width: 28),
                      Expanded(
                        child: Text(
                          'Ver mis intervenciones',
                          textAlign: TextAlign.center,
                          style: EunoraTypography.secondaryStyle.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      Icon(
                        Icons.chevron_right_rounded,
                        size: 28,
                        color: EunoraTokens.brandPurple,
                      ),
                    ],
                  ),
                ),
              ),

              const SizedBox(height: 10),

              // Tarjeta informativa inferior.
              Container(
                width: double.infinity,
                constraints: const BoxConstraints(minHeight: 70),
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 12,
                ),
                decoration: BoxDecoration(
                  color: EunoraTokens.purple50,
                  borderRadius: BorderRadius.circular(16),
                ),

                child: Row(
                  children: [
                    CircleAvatar(
                      radius: 18,
                      backgroundColor: Colors.white,
                      child: Image.asset(
                        _alertIcon,
                        width: 22,
                        height: 22,
                        fit: BoxFit.contain,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        'Siempre puedes posponer o descartar una sugerencia.',
                        style: EunoraTypography.secondaryStyle.copyWith(
                          color: EunoraTokens.blue700,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

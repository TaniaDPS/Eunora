import 'package:flutter/material.dart';

import '../../../core/theme/eunora_tokens.dart';
import '../../../core/theme/eunora_typography.dart';
import '../domain/analytics_report.dart';
import '../../../core/usage/usage_capture_controller.dart';

class RealAnalyticsPanel extends StatefulWidget {
  const RealAnalyticsPanel({
    super.key,
    required this.repository,
    this.usageCapture,
  });
  final AnalyticsHistoryRepository repository;
  final UsageCaptureController? usageCapture;
  @override
  State<RealAnalyticsPanel> createState() => _RealAnalyticsPanelState();
}

class _RealAnalyticsPanelState extends State<RealAnalyticsPanel> {
  AnalyticsReportData? _report;
  String _period = 'week';
  bool _loading = true;
  bool _failed = false;
  DateTimeRange? _range;
  DateTime? _today;
  int _request = 0;
  static const _periods = {
    'today': 'Hoy',
    'week': 'Esta semana',
    'month': 'Este mes',
    'custom': 'Elegir fechas',
  };
  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant RealAnalyticsPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.repository != widget.repository) _load();
  }

  Future<void> _load({bool refreshCapture = false}) async {
    final request = ++_request;
    setState(() {
      _loading = true;
      _failed = false;
    });
    try {
      if (refreshCapture) {
        await widget.usageCapture?.refresh();
        if (!mounted || request != _request) return;
      }
      final report = await widget.repository.loadReport(
        period: _period == 'custom' ? 'week' : _period,
        start: _period == 'custom' ? _range?.start : null,
        end: _period == 'custom' ? _range?.end : null,
      );
      if (_period != 'custom' && request == _request) _today = report.last;
      if (mounted && request == _request) {
        setState(() {
          _report = report;
          _loading = false;
        });
      }
    } catch (_) {
      if (mounted && request == _request) {
        setState(() {
          _failed = true;
          _loading = false;
        });
      }
    }
  }

  Future<void> _select(String period) async {
    if (period == 'custom') {
      if (_report == null) return;
      final today = _today ?? _report!.last;
      final range = await showDateRangePicker(
        context: context,
        firstDate: DateTime(today.year - 1),
        lastDate: today,
        initialDateRange:
            _range ?? DateTimeRange(start: _report!.first, end: today),
      );
      if (!mounted || range == null) return;
      final count =
          DateTime.utc(range.end.year, range.end.month, range.end.day)
              .difference(
                DateTime.utc(
                  range.start.year,
                  range.start.month,
                  range.start.day,
                ),
              )
              .inDays +
          1;
      if (count > 31) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Elige hasta 31 fechas.')));
        return;
      }
      _range = range;
    }
    setState(() => _period = period);
    await _load();
  }

  Widget _value(String label, String value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: Text(label)),
        const SizedBox(width: 12),
        Flexible(
          child: Text(
            value,
            textAlign: TextAlign.right,
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
        ),
      ],
    ),
  );
  String _count(dynamic value) => value?.toString() ?? 'Sin dato';
  Widget _metric(String label, String value, Color color, IconData icon) =>
      Expanded(
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: EunoraTokens.surface,
            border: Border.all(color: EunoraTokens.border),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              CircleAvatar(
                radius: 16,
                backgroundColor: color.withValues(alpha: 0.18),
                child: Icon(icon, size: 20, color: color),
              ),
              const SizedBox(height: 8),
              Text(label, style: EunoraTypography.secondaryStyle),
              const SizedBox(height: 4),
              Text(value, style: EunoraTypography.sectionTitleStyle),
            ],
          ),
        ),
      );

  // The report is server data; capture diagnostics are live and must not be
  // mistaken for a zero-duration report or a complete day of phone usage.
  Widget _captureStatus(UsageCaptureController controller) => AnimatedBuilder(
    animation: controller,
    builder: (context, _) {
      final state = controller.snapshot;
      final upload = controller.uploader?.snapshot;
      final message = switch (state['permission']) {
        'denied' => 'Falta el permiso de uso de aplicaciones de Android.',
        'unsupported' => 'La captura de uso está disponible en Android.',
        'locked' => 'Desbloquea el teléfono para comprobar el acceso de uso.',
        'granted' => switch (state['state']) {
          'consent_required' => 'Falta autorizar el procesamiento de estadísticas en Privacidad y permisos.',
          'paused' =>
            'La captura está pausada. Puedes reanudarla desde Perfil.',
          'capturing' =>
            state['running'] == true
                ? 'Captura activa durante el bloque de enfoque.'
                : 'La captura todavía no está confirmada.',
          'no_active_focus' => 'No hay un bloque de enfoque activo. Fuera del enfoque no se registra uso.',
          'starting' => 'Iniciando la captura durante el enfoque…',
          'confirmation_required' =>
            'La captura espera una autorización vigente.',
          _ => 'La captura no está confirmada. Revisa su estado en Perfil.',
        },
        _ => 'Aún no se ha confirmado el permiso de uso del teléfono.',
      };
      final pending = upload?['pending'] as int? ?? 0;
      final uploadState = upload?['state'];
      return _section('Estado actual de la captura', [
        Text(message, key: const ValueKey('analytics_capture_status')),
        if (pending > 0 && state['permission'] == 'granted')
          const Text(
            'Hay registros pendientes de envío. Aún no aparecen en las estadísticas.',
          ),
        if (const [
          'conflict',
          'invalid_data',
          'storage_error',
        ].contains(uploadState))
          const Text(
            'No se pudo completar el envío. Revisa la captura en Perfil.',
          ),
        const Text(
          'Puedes gestionar los permisos desde Perfil → Privacidad y permisos.',
        ),
      ]);
    },
  );

  // Refresh only through the existing policy/queue; never force a POST or
  // bypass consent, context, backoff or coverage checks.
  Future<void> _refreshReport() => _load(refreshCapture: true);

  Widget _updatedAt(AnalyticsReportData report) {
    final raw = report.data['generated_at'];
    final updated = raw is String ? DateTime.tryParse(raw)?.toLocal() : null;
    final localizations = MaterialLocalizations.of(context);
    final label = updated == null
        ? 'Sin fecha de actualización confirmada'
        : 'Última actualización: ${localizations.formatShortDate(updated)} · '
              '${localizations.formatTimeOfDay(TimeOfDay.fromDateTime(updated))}';
    return Text(
      label,
      key: const ValueKey('analytics_updated_at'),
      style: EunoraTypography.captionStyle,
    );
  }

  Widget _summary(Map<String, dynamic> data) => Padding(
    padding: const EdgeInsets.only(top: 12),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _metric(
          'Uso observado',
          analyticsDuration(data['usage_seconds'] as int?),
          EunoraTokens.blue400,
          Icons.phone_android_outlined,
        ),
        const SizedBox(width: 8),
        _metric(
          'Foco efectivo',
          analyticsDuration(data['focus_effective_seconds'] as int?),
          EunoraTokens.teal400,
          Icons.timer_outlined,
        ),
      ],
    ),
  );

  Widget _chart(AnalyticsReportData report) {
    final days = report.daily;
    var maximum = 1;
    for (final day in days) {
      for (final key in ['usage_seconds', 'focus_effective_seconds']) {
        final seconds = day[key] as int?;
        if (seconds != null && seconds > maximum) maximum = seconds;
      }
    }
    final data = report.period;
    final elapsed = DateTime.parse(data['end'] as String)
        .difference(DateTime.parse(data['start'] as String))
        .inSeconds;
    final partial =
        (data['usage_complete_coverage_seconds'] as int? ?? 0) < elapsed ||
        (data['usage_excluded_windows'] as int? ?? 0) > 0 ||
        (data['usage_boundary_windows'] as int? ?? 0) > 0 ||
        (data['usage_partial_windows'] as int? ?? 0) > 0 ||
        (data['focus_unknown_sessions'] as int? ?? 0) > 0;
    return _section('Uso observado vs. enfoque', [
      Wrap(
        spacing: 16,
        runSpacing: 6,
        children: [
          _legend(EunoraTokens.blue400, 'Uso observado'),
          _legend(EunoraTokens.teal400, 'Enfoque'),
        ],
      ),
      const SizedBox(height: 12),
      if (days.isEmpty ||
          days.every(
            (d) =>
                d['usage_seconds'] == null &&
                d['focus_effective_seconds'] == null,
          ))
        const Text(
          'Aún no hay registros diarios suficientes para este período.',
        ),
      if (days.isNotEmpty)
        LayoutBuilder(
          builder: (context, constraints) {
            final width = days.length * 40.0 > constraints.maxWidth
                ? days.length * 40.0
                : constraints.maxWidth;
            return SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: SizedBox(
                width: width,
                height: 142,
                child: Stack(
                  children: [
                    for (final top in [0.0, 32.0, 64.0, 96.0])
                      Positioned(
                        top: top,
                        left: 0,
                        right: 0,
                        child: const Divider(
                          height: 1,
                          color: EunoraTokens.border,
                        ),
                      ),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (final day in days)
                          Expanded(
                            child: Column(
                              children: [
                                SizedBox(
                                  height: 100,
                                  child: Row(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    crossAxisAlignment: CrossAxisAlignment.end,
                                    children: [
                                      _bar(
                                        day,
                                        'usage_seconds',
                                        maximum,
                                        EunoraTokens.blue400,
                                      ),
                                      const SizedBox(width: 3),
                                      _bar(
                                        day,
                                        'focus_effective_seconds',
                                        maximum,
                                        EunoraTokens.teal400,
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  days.length <= 7
                                      ? const [
                                          'L',
                                          'M',
                                          'X',
                                          'J',
                                          'V',
                                          'S',
                                          'D',
                                        ][DateTime.parse(day['label'] as String)
                                                .weekday -
                                            1]
                                      : '${DateTime.parse(day['label'] as String).day}',
                                  style: EunoraTypography.captionStyle,
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      const Text(
        'Uso registrado durante observaciones; no representa todo el tiempo de pantalla.',
      ),
      if (partial) ...[
        const SizedBox(height: 8),
        const Text(
          'Los registros de este período son parciales. Algunos días pueden estar incompletos.',
          key: ValueKey('analytics_partial_coverage'),
        ),
      ],
    ]);
  }

  Widget _legend(Color color, String label) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      CircleAvatar(radius: 4, backgroundColor: color),
      const SizedBox(width: 5),
      Text(label, style: EunoraTypography.captionStyle),
    ],
  );

  Widget _bar(
    Map<String, dynamic> day,
    String metric,
    int maximum,
    Color color,
  ) {
    final seconds = day[metric] as int?;
    final label = metric == 'usage_seconds' ? 'Uso observado' : 'Enfoque';
    final description =
        '${day['label']} · $label: ${analyticsDuration(seconds)}';
    return Tooltip(
      message: description,
      child: Semantics(
        label: description,
        child: seconds == null
            ? const SizedBox(
                width: 12,
                child: Text('—', textAlign: TextAlign.center),
              )
            : Container(
                key: ValueKey('analytics_${metric}_${day['label']}'),
                width: 12,
                height: seconds == 0 ? 1 : 96 * seconds / maximum,
                decoration: BoxDecoration(
                  color: color,
                  borderRadius: BorderRadius.circular(5),
                ),
              ),
      ),
    );
  }

  Widget _trends(AnalyticsReportData report) {
    final focus = report.data['focus_change_percent'] as num?;
    final usage = report.data['usage_change_percent'] as num?;
    String percent(num? value) => value == null
        ? 'Sin datos comparables'
        : '${value > 0 ? '+' : ''}$value%';
    return _section('Comparado con el periodo anterior de igual duración', [
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _metric(
            'Cambio de enfoque',
            percent(focus),
            EunoraTokens.teal500,
            Icons.timer_outlined,
          ),
          const SizedBox(width: 8),
          _metric(
            'Cambio de uso observado',
            percent(usage),
            EunoraTokens.blue500,
            Icons.swap_vert,
          ),
        ],
      ),
      if (focus == null || usage == null) ...[
        const SizedBox(height: 8),
        const Text(
          'Aún no hay suficientes registros para mostrar todas las comparaciones de este período.',
        ),
      ],
    ]);
  }

  Widget _categories(Map<String, dynamic> data) {
    final categories = data['usage_by_category'] as Map<String, dynamic>;
    // Percentages refer to attributed category seconds, not total screen time.
    final total = categories.values.fold<int>(
      0,
      (sum, value) => sum + (value as int),
    );
    return _section('Tiempo por categoría', [
      if (categories.isEmpty)
        const Text('Aún no hay uso registrado por categoría.'),
      for (final category in categories.entries) ...[
        Row(
          children: [
            CircleAvatar(
              radius: 14,
              backgroundColor: EunoraTokens.teal50,
              child: Icon(
                switch (category.key) {
                  'study' => Icons.menu_book_outlined,
                  'work' => Icons.work_outline,
                  'social' || 'communication' => Icons.chat_bubble_outline,
                  'video' || 'entertainment' => Icons.play_arrow_outlined,
                  'rest' || 'wellbeing' => Icons.spa_outlined,
                  _ => Icons.category_outlined,
                },
                size: 17,
                color: EunoraTokens.brandTeal,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(switch (category.key) {
                'study' => 'Estudio',
                'work' => 'Trabajo',
                'social' => 'Redes sociales',
                'video' => 'Videos',
                'entertainment' => 'Entretenimiento',
                'communication' => 'Comunicación',
                'other' => 'Otras actividades',
                'rest' => 'Descanso',
                'wellbeing' => 'Bienestar',
                'unknown' => 'Categoría desconocida',
                _ => 'Categoría: ${category.key}',
              }),
            ),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                analyticsDuration(category.value as int),
                textAlign: TextAlign.end,
              ),
            ),
            if (total > 0) ...[
              const SizedBox(width: 8),
              Text(
                '${(100 * (category.value as int) / total).toStringAsFixed(0)}%',
              ),
            ],
          ],
        ),
        const Divider(color: EunoraTokens.border),
      ],
      if (total > 0)
        Text(
          'Porcentajes sobre el uso atribuido a categorías.',
          style: EunoraTypography.captionStyle,
        ),
    ]);
  }

  Widget _section(String title, List<Widget> children) => Container(
    margin: const EdgeInsets.only(top: 12),
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(18),
      border: Border.all(color: EunoraTokens.border),
    ),
    child: Material(
      type: MaterialType.transparency,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(title, style: EunoraTypography.sectionTitleStyle),
          const SizedBox(height: 8),
          ...children,
        ],
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final report = _report;
    final data = report?.period;
    final responses =
        data?['intervention_responses'] as Map<String, dynamic>? ?? {};
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 6,
          runSpacing: 4,
          children: [
            for (final period in _periods.entries)
              ChoiceChip(
                key: ValueKey('real_period_${period.key}'),
                label: Text(period.value),
                selectedColor: EunoraTokens.brandTeal,
                backgroundColor: EunoraTokens.teal100,
                showCheckmark: false,
                side: const BorderSide(color: EunoraTokens.teal300),
                labelStyle: EunoraTypography.captionStyle.copyWith(
                  color: _period == period.key
                      ? EunoraTokens.surface
                      : EunoraTokens.brandTeal,
                ),
                selected: _period == period.key,
                onSelected: _loading ? null : (_) => _select(period.key),
              ),
          ],
        ),
        if (widget.usageCapture case final capture?) _captureStatus(capture),
        if (_loading)
          const Padding(
            padding: EdgeInsets.all(24),
            child: Center(child: CircularProgressIndicator()),
          )
        else if (_failed)
          TextButton(
            onPressed: _load,
            child: const Text('No pudimos cargar las estadísticas. Reintentar'),
          )
        else if (report != null && data != null) ...[
          Text(
            '${report.data['start_date']} a ${report.data['end_date']} · ${report.zone}',
            key: const ValueKey('real_analytics_range'),
          ),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              onPressed: _refreshReport,
              icon: const Icon(Icons.refresh),
              label: const Text('Actualizar'),
            ),
          ),
          _updatedAt(report),
          if (data['usage_seconds'] == null)
            const Text(
              'No hay uso observado confirmado para este período. No significa que hayas usado el teléfono cero minutos.',
            ),
          _summary(data),
          _chart(report),
          _trends(report),
          _categories(data),
          _section('Más sobre tus registros', [
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              title: const Text('Ver detalle de actividad'),
              children: [
                _section('Días en la zona elegida', [
                  for (final day in report.daily) ...[
                    _value(
                      day['label'] as String,
                      'Uso ${analyticsDuration(day['usage_seconds'] as int?)} · Foco ${analyticsDuration(day['focus_effective_seconds'] as int?)}',
                    ),
                    if ((day['usage_boundary_windows'] as int) > 0)
                      const Text(
                        'Distribución diaria incompleta: una ventana cruza medianoche.',
                      ),
                  ],
                ]),
                if (report.first == report.last)
                  _section('Horas observadas', [
                    for (final hour in report.hourly)
                      _value(
                        hour['label'] as String,
                        'Uso ${analyticsDuration(hour['usage_seconds'] as int?)} · Foco ${analyticsDuration(hour['focus_effective_seconds'] as int?)}',
                      ),
                  ]),
                _section('Pausas e intervenciones', [
                  _value(
                    'Pausas completadas',
                    _count(data['pauses_completed']),
                  ),
                  _value(
                    'Pausas abandonadas',
                    _count(data['pauses_abandoned']),
                  ),
                  _value(
                    'Tiempo efectivo de pausas atribuible',
                    analyticsDuration(data['pause_effective_seconds'] as int?),
                  ),
                  _value(
                    'Intervenciones generadas',
                    _count(data['interventions_generated']),
                  ),
                  _value(
                    'Respuestas aceptadas',
                    _count(responses['accepted'] ?? 0),
                  ),
                  _value(
                    'Uso intencional declarado',
                    _count(responses['intentional_use'] ?? 0),
                  ),
                  const Text(
                    'Aceptar una intervención y completar una pausa son registros distintos.',
                  ),
                ]),
                _section('Progreso registrado', [
                  _value(
                    'Hábitos cumplidos por fecha registrada',
                    _count(data['habits_completed']),
                  ),
                  _value(
                    'Finalizaciones de objetivos',
                    _count(data['goals_completed_events']),
                  ),
                  _value(
                    'Reaperturas de objetivos',
                    _count(data['goals_reopened_events']),
                  ),
                  _value(
                    'Finalizaciones de tareas',
                    _count(data['tasks_completed_events']),
                  ),
                  _value(
                    'Reaperturas de tareas',
                    _count(data['tasks_reopened_events']),
                  ),
                  const Text(
                    'Se muestran los cambios registrados, sin reconstruir actividades anteriores.',
                  ),
                ]),
              ],
            ),
          ]),
        ],
      ],
    );
  }
}

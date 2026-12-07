part of '../pages/analytics_wellbeing_page.dart';

const double _wellbeingAxisIconSize = 30;
const double _wellbeingPlotHeight = 160;

extension _AnalyticsWellbeingPageWidgets on _WellbeingState {
  Widget _body() {
    final records = _records;

    // Los patrones son históricos: a diferencia del gráfico no cambian al
    // seleccionar Hoy/Semana/Mes. Tarjeta y detalle usan la MISMA fuente.
    final patternRecords = _all;
    final patterns = WellbeingAnalysis(patternRecords)
        .patterns(patternRecords)
        .take(5)
        .toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.moodEnergyStore != null) ...[
          _registerCard(),
          const SizedBox(height: 8),
        ],
        if (widget.moodEnergyStore?.analyticsMessage != null)
          Text(widget.moodEnergyStore!.analyticsMessage!),
        _periodTabs(),
        const SizedBox(height: 14),
        if ((_loading || _failed) && widget.moodEnergyStore != null)
          _historyLink(),
        if (_loading)
          const Padding(
            padding: EdgeInsets.all(44),
            child: Center(child: CircularProgressIndicator()),
          )
        else if (_failed)
          Center(
            child: TextButton(
              onPressed: _load,
              child: const Text('No se pudo cargar. Reintentar'),
            ),
          )
        else ...[
          if (_period == WellbeingPeriod.today) ...[
            _todayEntries(),
            if (widget.moodEnergyStore != null) _historyLink(),
          ] else ...[
            _chart(records),
            const SizedBox(height: 6),
            _chartControls(),
          ],
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: Text(
                  'Patrones que te ayudan',
                  style: _style(14, weight: FontWeight.w600),
                ),
              ),
              TextButton(
                key: const ValueKey('wellbeing_view_all'),
                onPressed: _openAllPatterns,
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  minimumSize: const Size(0, 24),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  visualDensity: VisualDensity.compact,
                ),
                child: Text(
                  'Ver todos',
                  style: _style(10, color: _WellbeingState._teal),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            'Los patrones consideran todo tu historial, no solo el período del gráfico.',
            style: _style(9, color: _WellbeingState._muted),
          ),
          const SizedBox(height: 4),
          if (patterns.isEmpty)
            _info('Aún no hay registros suficientes para identificar patrones.')
          else
            for (final pattern in patterns) ...[
              _pattern(pattern, patternRecords),
              const SizedBox(height: 10),
            ],
        ],
      ],
    );
  }

  Widget _chartControls() {
    if (widget.moodEnergyStore == null) return _metricSwitch();
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < 310 ||
            MediaQuery.textScalerOf(context).scale(14) > 17) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [_metricSwitch(), _historyLink()],
          );
        }
        return Row(
          children: [
            Expanded(child: _historyLink()),
            const SizedBox(width: 8),
            SizedBox(width: 164, child: _metricSwitch()),
          ],
        );
      },
    );
  }

  Widget _historyLink() => Align(
    alignment: Alignment.centerLeft,
    child: TextButton.icon(
      key: const ValueKey('wellbeing_manage'),
      icon: const Icon(Icons.history, size: 18),
      label: const Text('Ver historial'),
      style: TextButton.styleFrom(
        foregroundColor: EunoraTokens.brandTeal,
        textStyle: EunoraTypography.secondaryStyle,
      ),
      onPressed: () async {
        await Navigator.of(context).push<void>(
          MaterialPageRoute<void>(
            builder: (_) =>
                WellbeingHistoryPage(store: widget.moodEnergyStore!),
          ),
        );
        if (mounted) _load();
      },
    ),
  );

  Widget _registerCard() => Material(
    color: EunoraTokens.pink100,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(16),
      side: const BorderSide(color: EunoraTokens.pink200),
    ),
    clipBehavior: Clip.antiAlias,
    child: Padding(
      padding: const EdgeInsets.all(12),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final description = Row(
            children: [
              Container(
                width: 36,
                height: 36,
                padding: const EdgeInsets.all(7),
                decoration: const BoxDecoration(
                  color: EunoraTokens.pink200,
                  shape: BoxShape.circle,
                ),
                child: Image.asset(
                  'assets/icons/emotions/emotion.png',
                  color: EunoraTokens.pink700,
                  colorBlendMode: BlendMode.srcIn,
                  fit: BoxFit.contain,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      '¿Cómo te sientes hoy?',
                      style: EunoraTypography.cardTitleStyle.copyWith(
                        color: _WellbeingState._ink,
                      ),
                    ),
                    Text(
                      'Registra tu ánimo y energía',
                      style: EunoraTypography.captionStyle.copyWith(
                        color: _WellbeingState._muted,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          );
          final button = FilledButton(
            key: const ValueKey('wellbeing_register_mood'),
            onPressed: _openMoodEnergy,
            style: FilledButton.styleFrom(
              backgroundColor: _WellbeingState._teal,
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              textStyle: EunoraTypography.bodyStyle.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            child: const Text('Registrar'),
          );
          if (constraints.maxWidth < 285 ||
              MediaQuery.textScalerOf(context).scale(14) > 17) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [description, const SizedBox(height: 8), button],
            );
          }
          return Row(
            children: [
              Expanded(child: description),
              const SizedBox(width: 8),
              button,
            ],
          );
        },
      ),
    ),
  );

  Widget _todayEntries() {
    final now = _calendarNow;
    final store = widget.moodEnergyStore;
    final entries = store == null
        ? _all
              .where(
                (r) =>
                    r.recordedAt != null &&
                    _sameDay(_localTime(r.recordedAt!), now),
              )
              .map(
                (r) => MoodEnergyEntry(
                  recordedAt: _localTime(r.recordedAt!),
                  mood: r.mood ?? 0,
                  energy: r.energy ?? 0,
                ),
              )
              .toList()
        : store.entries
              .where((e) => _sameDay(_localTime(e.recordedAt), now))
              .toList();
    entries.sort((a, b) => b.recordedAt.compareTo(a.recordedAt));

    return Container(
      key: const ValueKey('wellbeing_today_entries'),
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(color: _WellbeingState._border),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Registros de hoy',
            textAlign: TextAlign.center,
            style: _style(14, weight: FontWeight.w600),
          ),
          AnalyticsPeriodCaption(
            key: const ValueKey('wellbeing_period_caption'),
            label: _periodCaption,
          ),
          const SizedBox(height: 8),
          Text(
            'Cada registro conserva la hora, el ánimo y la energía.',
            style: _style(10, color: _WellbeingState._muted),
          ),
          const SizedBox(height: 12),
          if (entries.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: Text(
                'Aún no hay registros de ánimo y energía hoy.',
                textAlign: TextAlign.center,
                style: _style(11, color: _WellbeingState._muted),
              ),
            )
          else
            for (var i = 0; i < entries.length; i++) ...[
              _todayEntry(entries[i], i),
              if (i + 1 < entries.length) const SizedBox(height: 10),
            ],
        ],
      ),
    );
  }

  Widget _todayEntry(MoodEnergyEntry entry, int index) {
    final at = _localTime(entry.recordedAt);
    final time =
        '${at.hour.toString().padLeft(2, '0')}:'
        '${at.minute.toString().padLeft(2, '0')}';
    return WellbeingEntryCard(
      key: ValueKey('wellbeing_today_entry_$index'),
      entry: entry,
      dateLabel: time,
    );
  }

  Widget _periodTabs() => AnalyticsPeriodSelector(
    selectedIndex: _period.index,
    keyPrefix: 'wellbeing_period',
    onSelect: _choosePeriod,
  );

  Widget _chart(List<WellbeingRecord> records) {
    final buckets = _chartBuckets(records);
    final hasValues = buckets.any((bucket) => bucket.value != null);
    final labels = _chartAxisLabels(buckets);

    final isMood = _metric == WellbeingMetric.mood;
    final metricLabel = isMood ? 'Estado de ánimo' : 'Nivel de energía';
    final periodLabel = switch (_period) {
      WellbeingPeriod.today => 'por hora',
      WellbeingPeriod.week => 'esta semana',
      WellbeingPeriod.month => 'este mes',
      WellbeingPeriod.custom => 'en el período',
    };

    final emptyMessage = _period == WellbeingPeriod.today
        ? 'Sin registros por hora para este día.'
        : 'Sin registros para este período.';

    return Container(
      key: const ValueKey('wellbeing_chart'),
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(color: _WellbeingState._border),
        borderRadius: BorderRadius.circular(18),
      ),
      constraints: const BoxConstraints(minHeight: 162),
      padding: const EdgeInsets.fromLTRB(15, 8, 15, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Center(
            child: Text(
              '$metricLabel $periodLabel',
              textAlign: TextAlign.center,
              style: _style(13, weight: FontWeight.w600),
            ),
          ),
          const SizedBox(height: 6),
          AnalyticsPeriodCaption(
            key: const ValueKey('wellbeing_period_caption'),
            label: _periodCaption,
          ),
          const SizedBox(height: 8),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: _wellbeingAxisIconSize,
                height: _wellbeingPlotHeight,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: isMood
                      ? [
                          _face('happy', 5),
                          _face('neutral', 3),
                          _face('bad', 1),
                        ]
                      : [
                          _battery(Icons.battery_full, 5),
                          _battery(Icons.battery_3_bar, 3),
                          _battery(Icons.battery_1_bar, 1),
                        ],
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  children: [
                    SizedBox(
                      height: _wellbeingPlotHeight,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          CustomPaint(
                            key: const ValueKey('wellbeing_plot'),
                            painter: _WellbeingPainter(buckets, _metric),
                          ),
                          if (!hasValues)
                            Center(
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 4,
                                ),
                                color: Colors.white.withValues(alpha: .88),
                                child: Text(
                                  emptyMessage,
                                  textAlign: TextAlign.center,
                                  style: _style(
                                    9,
                                    color: _WellbeingState._muted,
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 4),
                    SizedBox(
                      height: _period == WellbeingPeriod.month ? 34 : 24,
                      child: Row(
                        children: [
                          for (var i = 0; i < labels.length; i++)
                            Expanded(
                              child: _period == WellbeingPeriod.month
                                  ? FittedBox(
                                      fit: BoxFit.scaleDown,
                                      child: Text(
                                        labels[i],
                                        textAlign: TextAlign.center,
                                        style: _style(
                                          9,
                                          color: _WellbeingState._muted,
                                        ),
                                      ),
                                    )
                                  : Text(
                                      _period == WellbeingPeriod.today &&
                                              i % 4 != 0
                                          ? ''
                                          : labels[i],
                                      textAlign: TextAlign.center,
                                      maxLines: 1,
                                      overflow: TextOverflow.clip,
                                      style: _style(
                                        9,
                                        color: _WellbeingState._muted,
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
        ],
      ),
    );
  }

  List<_WellbeingChartBucket> _chartBuckets(List<WellbeingRecord> records) {
    final now = _calendarNow;
    final today = DateTime(now.year, now.month, now.day);

    switch (_period) {
      case WellbeingPeriod.today:
        return List.generate(24, (hour) {
          final values = records
              .where((record) {
                final timestamp = record.recordedAt == null
                    ? null
                    : _localTime(record.recordedAt!);
                return timestamp != null &&
                    _sameDay(timestamp, today) &&
                    timestamp.hour == hour;
              })
              .map(_metricValue)
              .whereType<int>()
              .where((value) => value >= 1 && value <= 5)
              .toList();

          return _WellbeingChartBucket(
            label: hour.toString().padLeft(2, '0'),
            value: _chartValue(_average(values)),
          );
        });

      case WellbeingPeriod.week:
        final monday = DateTime(
          today.year,
          today.month,
          today.day - today.weekday + 1,
        );
        const labels = ['L', 'M', 'X', 'J', 'V', 'S', 'D'];

        return List.generate(7, (index) {
          final date = DateTime(monday.year, monday.month, monday.day + index);
          return _WellbeingChartBucket(
            label: labels[index],
            value: _chartValue(_dailyValue(date, records)),
          );
        });

      case WellbeingPeriod.month:
        final daysInMonth = DateTime(today.year, today.month + 1, 0).day;
        final weekCount = (daysInMonth + 6) ~/ 7;

        return List.generate(weekCount, (weekIndex) {
          final values = <double>[];

          for (var day = 1; day <= daysInMonth; day++) {
            final index = (day - 1) ~/ 7;
            if (index != weekIndex) continue;

            final value = _dailyValue(
              DateTime(today.year, today.month, day),
              records,
            );
            if (value != null) values.add(value);
          }

          return _WellbeingChartBucket(
            label: 'Semana\n${weekIndex + 1}',
            value: values.isEmpty
                ? null
                : _chartValue(values.reduce((a, b) => a + b) / values.length),
          );
        });

      case WellbeingPeriod.custom:
        if (_custom == null) return const [];

        final start = DateTime(
          _custom!.start.year,
          _custom!.start.month,
          _custom!.start.day,
        );
        final end = DateTime(
          _custom!.end.year,
          _custom!.end.month,
          _custom!.end.day,
        );
        final totalDays =
            DateTime.utc(end.year, end.month, end.day)
                .difference(DateTime.utc(start.year, start.month, start.day))
                .inDays +
            1;

        if (totalDays <= 7) {
          return List.generate(totalDays, (index) {
            final date = DateTime(start.year, start.month, start.day + index);
            return _WellbeingChartBucket(
              label: date.day.toString(),
              value: _chartValue(_dailyValue(date, records)),
            );
          });
        }

        final weekCount = (totalDays + 6) ~/ 7;
        return List.generate(weekCount, (weekIndex) {
          final values = <double>[];
          final first = DateTime(
            start.year,
            start.month,
            start.day + weekIndex * 7,
          );
          final last = math.min(6, totalDays - weekIndex * 7 - 1).toInt();

          for (var offset = 0; offset <= last; offset++) {
            final value = _dailyValue(
              DateTime(first.year, first.month, first.day + offset),
              records,
            );
            if (value != null) values.add(value);
          }

          return _WellbeingChartBucket(
            label: 'S${weekIndex + 1}',
            value: values.isEmpty
                ? null
                : _chartValue(values.reduce((a, b) => a + b) / values.length),
          );
        });
    }
  }

  List<String> _chartAxisLabels(List<_WellbeingChartBucket> buckets) {
    if (_period == WellbeingPeriod.today) {
      return List.generate(24, (hour) => hour.toString().padLeft(2, '0'));
    }
    return buckets.map((bucket) => bucket.label).toList();
  }

  double? _dailyValue(DateTime date, List<WellbeingRecord> records) {
    final personal =
        widget.moodEnergyStore?.entries
            .where((e) => _sameDay(_localTime(e.recordedAt), date))
            .map((e) => _metric == WellbeingMetric.mood ? e.mood : e.energy)
            .toList() ??
        const <int>[];
    if (personal.isNotEmpty) return _average(personal);

    final sameDay = records
        .where((record) => _sameDay(record.day, date))
        .toList();

    // Si hay observaciones con hora, se promedian esas observaciones.
    // Si no, se utiliza el resumen diario. Nunca se mezclan ambos niveles.
    final timed = sameDay.where((record) => record.recordedAt != null).toList();
    final source = timed.isNotEmpty
        ? timed
        : sameDay.where((record) => record.recordedAt == null).toList();

    final values = source
        .map(_metricValue)
        .whereType<int>()
        .where((value) => value >= 1 && value <= 5)
        .toList();

    return _average(values);
  }

  int? _metricValue(WellbeingRecord record) {
    return _metric == WellbeingMetric.mood ? record.mood : record.energy;
  }

  double? _average(List<int> values) {
    if (values.isEmpty) return null;
    return values.reduce((a, b) => a + b) / values.length;
  }

  double? _chartValue(double? value) {
    if (value == null) return null;
    return value.clamp(1.0, 5.0).roundToDouble();
  }

  bool _sameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  Widget _face(String icon, int level) => Semantics(
    label: 'Ánimo ${MoodEnergyStore.moodLabel(level)}',
    child: Container(
      key: ValueKey('wellbeing_mood_axis_$level'),
      width: _wellbeingAxisIconSize,
      height: _wellbeingAxisIconSize,
      decoration: const BoxDecoration(
        color: EunoraTokens.pink200,
        shape: BoxShape.circle,
      ),
      padding: const EdgeInsets.all(5),
      child: Image.asset(
        'assets/icons/emotions/$icon.png',
        fit: BoxFit.contain,
        color: EunoraTokens.pink600,
        colorBlendMode: BlendMode.srcIn,
      ),
    ),
  );

  Widget _battery(IconData icon, int level) => Semantics(
    label: 'Energía ${MoodEnergyStore.energyLabel(level)}',
    child: Container(
      key: ValueKey('wellbeing_energy_axis_$level'),
      width: _wellbeingAxisIconSize,
      height: _wellbeingAxisIconSize,
      decoration: const BoxDecoration(
        color: EunoraTokens.teal200,
        shape: BoxShape.circle,
      ),
      child: RotatedBox(
        quarterTurns: 1,
        child: Icon(icon, size: 21, color: EunoraTokens.teal700),
      ),
    ),
  );

  Widget _metricSwitch() {
    return Align(
      alignment: Alignment.centerRight,
      child: Container(
        height: 26,
        width: 164,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(13),
          color: const Color(0xFFC1E7DA),
        ),
        child: Row(
          children: [
            for (final metric in WellbeingMetric.values)
              Expanded(
                child: InkWell(
                  key: ValueKey('wellbeing_metric_${metric.name}'),
                  onTap: () => _selectMetric(metric),
                  borderRadius: BorderRadius.circular(13),
                  child: Container(
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(13),
                      color: _metric == metric
                          ? _WellbeingState._teal
                          : Colors.transparent,
                    ),
                    child: Text(
                      metric == WellbeingMetric.mood ? 'Ánimo' : 'Energía',
                      style: _style(
                        13,
                        weight: FontWeight.w500,
                        color: _metric == metric
                            ? Colors.white
                            : _WellbeingState._teal,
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

  Widget _pattern(
    WellbeingPattern pattern,
    List<WellbeingRecord> patternRecords,
  ) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: pattern.id == 'best-focus-hours'
            ? () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => EunoraAnalyticsFocusPatternPage(
                    records: patternRecords,
                    pattern: pattern,
                    onTabSelected: (index) {
                      Navigator.of(context).popUntil((route) => route.isFirst);
                      widget.onTabSelected(index);
                    },
                  ),
                ),
              )
            : null,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          key: ValueKey('wellbeing_pattern_${pattern.id}'),
          constraints: const BoxConstraints(minHeight: 56),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: Colors.white,
            border: Border.all(color: _WellbeingState._border),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: _patternColor(pattern.id),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(8),
                  child: Image.asset(
                    pattern.iconAsset,
                    fit: BoxFit.contain,
                    color: Color(pattern.iconColorValue),
                    colorBlendMode: BlendMode.srcIn,
                    errorBuilder: (_, _, _) => Icon(
                      _patternFallback(pattern.id),
                      color: Color(pattern.iconColorValue),
                      size: 22,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      pattern.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: _style(10, weight: FontWeight.w600),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      pattern.description,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: _style(9, color: _WellbeingState._muted),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Color _patternColor(String id) => switch (id) {
    'best-focus-hours' => const Color(0xFFFFEDCC),
    'rest' => const Color(0xFFE5F0FF),
    'meditation' => const Color(0xFFEEE5FF),
    _ => const Color(0xFFFFEAF2),
  };

  IconData _patternFallback(String id) => switch (id) {
    'best-focus-hours' => Icons.star_border,
    'rest' => Icons.nightlight_outlined,
    'meditation' => Icons.spa_outlined,
    _ => Icons.favorite_border,
  };

  Widget _info(String message) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 20),
      child: Text(
        message,
        style: _style(11, color: _WellbeingState._muted),
        textAlign: TextAlign.center,
      ),
    );
  }
}

class _WellbeingChartBucket {
  const _WellbeingChartBucket({required this.label, required this.value});

  final String label;
  final double? value;
}

/// Dibuja únicamente los valores disponibles. Los huecos de datos no se
/// interpolan ni se conectan con líneas ficticias.
class _WellbeingPainter extends CustomPainter {
  const _WellbeingPainter(this.buckets, this.metric);

  final List<_WellbeingChartBucket> buckets;
  final WellbeingMetric metric;

  @override
  void paint(Canvas canvas, Size size) {
    final isMood = metric == WellbeingMetric.mood;
    final tone = isMood ? EunoraTokens.pink500 : EunoraTokens.teal600;
    final grid = Paint()
      ..color = isMood ? EunoraTokens.pink300 : EunoraTokens.teal300
      ..strokeWidth = 1;
    final line = Paint()
      ..color = tone
      ..strokeWidth = 2
      ..style = PaintingStyle.stroke;
    final point = Paint()
      ..color = tone
      ..style = PaintingStyle.fill;

    const top = _wellbeingAxisIconSize / 2;
    final chartBottom = size.height - top;
    // References for levels 5, 3 and 1 share the same scale as the points.
    for (final index in const [0, 2, 4]) {
      final y = top + (chartBottom - top) * index / 4;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), grid);
    }

    if (buckets.isEmpty) return;

    final path = Path();
    final points = <Offset>[];
    var previousIndex = -2;

    for (var index = 0; index < buckets.length; index++) {
      final value = buckets[index].value;
      if (value == null || value < 1 || value > 5) {
        previousIndex = -2;
        continue;
      }

      // Match the center of each equally sized horizontal axis label.
      final x = size.width * (index + 0.5) / buckets.length;
      final y = top + (5 - value) * (chartBottom - top) / 4;
      final pointOffset = Offset(x, y);

      if (previousIndex != index - 1) {
        path.moveTo(pointOffset.dx, pointOffset.dy);
      } else {
        path.lineTo(pointOffset.dx, pointOffset.dy);
      }

      previousIndex = index;
      points.add(pointOffset);
    }

    canvas.drawPath(path, line);
    for (final offset in points) {
      canvas.drawCircle(offset, 5, point);
    }
  }

  @override
  bool shouldRepaint(covariant _WellbeingPainter oldDelegate) =>
      oldDelegate.buckets != buckets || oldDelegate.metric != metric;
}

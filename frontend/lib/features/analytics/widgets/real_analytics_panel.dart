import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/calendar_zone.dart';
import '../../../core/theme/eunora_tokens.dart';
import '../../../core/theme/eunora_typography.dart';
import '../../../core/usage/usage_capture_controller.dart';
import '../domain/analytics_calendar.dart';
import '../domain/analytics_report.dart';
import 'analytics_period_selector.dart';
import 'analytics_capture_help.dart';

class RealAnalyticsPanel extends StatefulWidget {
  const RealAnalyticsPanel({
    super.key,
    required this.repository,
    this.usageCapture,
  });

  final AnalyticsHistoryRepository repository;
  final UsageCaptureController? usageCapture;

  @override
  State<RealAnalyticsPanel> createState() => RealAnalyticsPanelState();
}

class RealAnalyticsPanelState extends State<RealAnalyticsPanel> {
  AnalyticsReportData? _report;
  String _period = 'week';
  bool _loading = true;
  bool _failed = false;
  DateTimeRange? _range;
  int _request = 0;
  int _confirmed = 0;
  bool _reloadAfterRequest = false;
  bool _waitingForCapture = false;
  bool _recreationalOnly = false;
  bool _allCategories = false;
  String? _selectedDayLabel;
  String? _selectedMetric;
  bool _selectInitialDay = true;

  static const _recreationalCategories = {'social', 'video', 'entertainment'};
  static const _periods = {
    'today': 'Hoy',
    'week': 'Esta semana',
    'month': 'Este mes',
    'custom': 'Personalizar',
  };

  int get _confirmedUploads =>
      (widget.usageCapture?.uploader?.snapshot['confirmed'] as int?) ?? 0;

  @override
  void initState() {
    super.initState();
    _confirmed = _confirmedUploads;
    widget.usageCapture?.addListener(_captureChanged);
    _load(refreshCapture: widget.usageCapture != null);
  }

  @override
  void didUpdateWidget(covariant RealAnalyticsPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    final captureChanged = oldWidget.usageCapture != widget.usageCapture;
    if (captureChanged) {
      oldWidget.usageCapture?.removeListener(_captureChanged);
      _confirmed = _confirmedUploads;
      widget.usageCapture?.addListener(_captureChanged);
    }
    if (oldWidget.repository != widget.repository || captureChanged) {
      _report = null;
      _clearSelection();
      _selectInitialDay = true;
      _load(refreshCapture: widget.usageCapture != null);
    }
  }

  @override
  void dispose() {
    widget.usageCapture?.removeListener(_captureChanged);
    _request++;
    super.dispose();
  }

  void _captureChanged() {
    final confirmed = _confirmedUploads;
    final increased = confirmed > _confirmed;
    _confirmed = confirmed;
    if (!mounted) return;
    if (!increased) {
      setState(() {});
      return;
    }
    if (_loading) {
      // A report that has not started yet will already include this upload.
      // Only an acknowledgement during the actual report read needs a reread.
      if (!_waitingForCapture) {
        _reloadAfterRequest = true;
      }
    } else {
      _load();
    }
  }

  /// Called by the parent scroll view's RefreshIndicator.
  Future<void> refresh() async {
    await _load(refreshCapture: true);
    if (!mounted ||
        _failed ||
        _loading ||
        ModalRoute.of(context)?.isCurrent == false) {
      return;
    }
    final uploader = widget.usageCapture?.uploader;
    final upload = uploader?.snapshot;
    final pending =
        (upload?['pending'] as int? ?? 0) > 0 ||
        (upload?['buffered_windows'] as int? ?? 0) > 0;
    if (uploader?.error != null ||
        const {
          'conflict',
          'storage_error',
          'invalid_data',
        }.contains(upload?['state']) ||
        widget.usageCapture?.error != null ||
        widget.usageCapture?.snapshot['read_failed'] == true ||
        widget.usageCapture?.snapshot['reader_error'] != null) {
      return; // Existing inline errors remain visible.
    }
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          key: const ValueKey('analytics_refresh_notice'),
          behavior: SnackBarBehavior.floating,
          margin: const EdgeInsets.fromLTRB(16, 0, 16, 68),
          duration: const Duration(seconds: 2),
          content: Text(
            pending ? 'Sincronizando datos recientes…' : 'Datos actualizados.',
          ),
        ),
      );
  }

  Future<void> _load({bool refreshCapture = false}) async {
    final request = ++_request;
    _waitingForCapture = refreshCapture;
    _reloadAfterRequest = false;
    setState(() {
      _loading = true;
      _failed = false;
    });
    try {
      if (refreshCapture) {
        try {
          await widget.usageCapture?.refreshForAnalytics();
        } catch (_) {}
        if (!mounted || request != _request) {
          return;
        }
      }
      _waitingForCapture = false;
      _reloadAfterRequest = false;
      final report = await widget.repository.loadReport(
        period: _period == 'custom' ? 'week' : _period,
        start: _period == 'custom' ? _range?.start : null,
        end: _period == 'custom' ? _range?.end : null,
      );
      if (!mounted || request != _request) {
        return;
      }
      setState(() {
        _report = report;
        _loading = false;
        _ensureSelection(report);
      });
    } catch (_) {
      if (!mounted || request != _request) {
        return;
      }
      setState(() {
        _failed = true;
        _loading = false;
      });
    } finally {
      if (mounted && request == _request && _reloadAfterRequest) {
        _reloadAfterRequest = false;
        unawaited(_load());
      }
    }
  }

  void _clearSelection() {
    _selectedDayLabel = null;
    _selectedMetric = null;
  }

  int? _metricSeconds(Map<String, dynamic> day, String metric) =>
      metric == 'usage' ? _usage(day) : day['focus_effective_seconds'] as int?;

  void _ensureSelection(AnalyticsReportData report) {
    // Select a recent observed day on first load only. Refreshing must not
    // undo an intentional deselection.
    if (_selectInitialDay) {
      _selectInitialDay = false;
      _clearSelection();
      for (final day in _chartBuckets(report).reversed) {
        if (_usage(day) != null || _metricSeconds(day, 'focus') != null) {
          _selectedDayLabel = day['label'] as String;
          _selectedMetric = _usage(day) != null ? 'usage' : 'focus';
          break;
        }
      }
      return;
    }
    final day = _selectedDay(report);
    final metric = _selectedMetric;
    if (day == null || metric == null || _metricSeconds(day, metric) == null) {
      _clearSelection();
    }
  }

  void _toggleSelection(String label, String metric) {
    setState(() {
      _selectInitialDay = false;
      if (_selectedDayLabel == label && _selectedMetric == metric) {
        _clearSelection();
      } else {
        _selectedDayLabel = label;
        _selectedMetric = metric;
      }
    });
  }

  Map<String, dynamic>? _cardDay(AnalyticsReportData report, String metric) {
    final selected = _selectedDay(report);
    if (selected != null && _metricSeconds(selected, metric) != null) {
      return selected;
    }
    // Without a selected day (or without this metric on that day), choose
    // the most recent day with real data for the requested metric.
    for (final day in _chartBuckets(report).reversed) {
      if (_metricSeconds(day, metric) != null) return day;
    }
    return null;
  }

  void _toggleMetricCard(AnalyticsReportData report, String metric) {
    final day = _cardDay(report, metric);
    if (day != null) _toggleSelection(day['label'] as String, metric);
  }

  Future<void> _select(String period) async {
    if (period == 'custom') {
      if (_report == null) {
        return;
      }
      final today = _report!.last;
      final range = await showDateRangePicker(
        context: context,
        firstDate: DateTime(today.year - 1),
        lastDate: today,
        initialDateRange:
            _range ?? DateTimeRange(start: _report!.first, end: today),
      );
      if (!mounted || range == null) {
        return;
      }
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
    setState(() {
      _period = period;
      _report = null;
      _clearSelection();
      _selectInitialDay = true;
    });
    await _load();
  }

  int? _usage(Map<String, dynamic> bucket) {
    final observed = bucket['usage_seconds'] as int?;
    if (!_recreationalOnly || observed == null) {
      return observed;
    }
    final categories = bucket['usage_by_category'] as Map<String, dynamic>?;
    if (categories == null ||
        categories.values.fold<int>(0, (sum, value) => sum + (value as int)) !=
            observed) {
      return null;
    }
    return _recreationalCategories.fold<int>(
      0,
      (sum, category) => sum + (categories[category] as int? ?? 0),
    );
  }

  String get _usageLabel =>
      _recreationalOnly ? 'Uso recreativo observado' : 'Uso observado';

  String _dateLabel(DateTime date) =>
      '${date.year.toString().padLeft(4, '0')}-'
      '${date.month.toString().padLeft(2, '0')}-'
      '${date.day.toString().padLeft(2, '0')}';

  List<Map<String, dynamic>> _chartBuckets(AnalyticsReportData report) {
    if (_period == 'today') {
      final hourly = report.hourly;
      return List.generate(6, (index) {
        final startHour = index * 4;
        final endHour = startHour + 4;
        int? usage;
        int? focus;
        var categoriesComplete = true;
        final categories = <String, int>{};
        for (final bucket in hourly) {
          final start = bucket['start'] as String? ?? bucket['label'] as String;
          final hour = CalendarZone.at(DateTime.parse(start), report.zone).hour;
          if (hour < startHour || hour >= endHour) continue;
          final observed = bucket['usage_seconds'] as int?;
          if (observed != null) {
            usage = (usage ?? 0) + observed;
            final breakdown =
                bucket['usage_by_category'] as Map<String, dynamic>?;
            if (breakdown == null ||
                breakdown.values.fold<int>(
                      0,
                      (sum, value) => sum + (value as int),
                    ) !=
                    observed) {
              categoriesComplete = false;
            } else {
              for (final entry in breakdown.entries) {
                categories[entry.key] =
                    (categories[entry.key] ?? 0) + (entry.value as int);
              }
            }
          }
          final effective = bucket['focus_effective_seconds'] as int?;
          if (effective != null) focus = (focus ?? 0) + effective;
        }
        final label = '${_dateLabel(report.first)}-slot-$index';
        return <String, dynamic>{
          'label': label,
          'display_label':
              '${startHour.toString().padLeft(2, '0')}–${endHour.toString().padLeft(2, '0')} h',
          'readable_label':
              'entre ${startHour.toString().padLeft(2, '0')}:00 y ${endHour.toString().padLeft(2, '0')}:00',
          'usage_seconds': usage,
          'focus_effective_seconds': focus,
          'usage_by_category': categoriesComplete ? categories : null,
        };
      });
    }

    if (_period == 'week') {
      final first = report.first;
      final byLabel = {
        for (final day in report.daily) day['label'] as String: day,
      };
      return List.generate(7, (index) {
        final date = DateTime(first.year, first.month, first.day + index);
        final label = _dateLabel(date);
        final existing = byLabel[label];
        return existing ?? {'label': label};
      });
    }

    if (_period == 'month') {
      final original = report.daily;
      final first = report.first;
      final daysInMonth = DateTime(first.year, first.month + 1, 0).day;
      final weekCount = (daysInMonth + 6) ~/ 7;
      return List.generate(weekCount, (index) {
        final startDay = index * 7 + 1;
        final endDay = (startDay + 6).clamp(1, daysInMonth).toInt();
        int? usage;
        int? focus;
        var categoriesComplete = true;
        final categories = <String, int>{};
        for (final day in original) {
          final date = DateTime.parse(day['label'] as String);
          if (date.year != first.year ||
              date.month != first.month ||
              date.day < startDay ||
              date.day > endDay) {
            continue;
          }
          final observed = day['usage_seconds'] as int?;
          if (observed != null) {
            usage = (usage ?? 0) + observed;
            final breakdown = day['usage_by_category'] as Map<String, dynamic>?;
            if (breakdown == null ||
                breakdown.values.fold<int>(
                      0,
                      (sum, value) => sum + (value as int),
                    ) !=
                    observed) {
              categoriesComplete = false;
            } else {
              for (final entry in breakdown.entries) {
                categories[entry.key] =
                    (categories[entry.key] ?? 0) + (entry.value as int);
              }
            }
          }
          final effective = day['focus_effective_seconds'] as int?;
          if (effective != null) focus = (focus ?? 0) + effective;
        }
        return <String, dynamic>{
          'label': _dateLabel(DateTime(first.year, first.month, startDay)),
          'week_number': index + 1,
          'week_end': endDay,
          'usage_seconds': usage,
          'focus_effective_seconds': focus,
          'usage_by_category': categoriesComplete ? categories : null,
        };
      });
    }

    final original = report.daily;
    if (original.isNotEmpty) return original;
    final first = report.first;
    final last = report.last;
    return [
      for (
        var date = first;
        !date.isAfter(last);
        date = DateTime(date.year, date.month, date.day + 1)
      )
        {'label': _dateLabel(date)},
    ];
  }

  String _dayShortLabel(Map<String, dynamic> bucket) {
    final explicit = bucket['display_label'] as String?;
    if (explicit != null) return explicit;
    final week = bucket['week_number'] as int?;
    if (week != null) return 'Semana\n$week';
    final date = DateTime.parse(bucket['label'] as String);
    if (_period == 'week') {
      return const ['L', 'M', 'X', 'J', 'V', 'S', 'D'][date.weekday - 1];
    }
    return '${date.day}';
  }

  String _bucketReadableLabel(Map<String, dynamic> bucket) {
    final readable = bucket['readable_label'] as String?;
    if (readable != null) return readable;
    final label = bucket['label'] as String;
    final week = bucket['week_number'] as int?;
    if (week == null) return _dayReadableLabel(label);
    final start = DateTime.parse(label);
    return 'en la semana $week (${start.day}–${bucket['week_end']})';
  }

  String _dayReadableLabel(String isoDate) {
    final date = DateTime.parse(isoDate);
    final weekdays = const [
      'lunes',
      'martes',
      'miércoles',
      'jueves',
      'viernes',
      'sábado',
      'domingo',
    ];
    final months = const [
      'enero',
      'febrero',
      'marzo',
      'abril',
      'mayo',
      'junio',
      'julio',
      'agosto',
      'septiembre',
      'octubre',
      'noviembre',
      'diciembre',
    ];
    return '${weekdays[date.weekday - 1]} ${date.day} de ${months[date.month - 1]}';
  }

  Map<String, dynamic>? _selectedDay(AnalyticsReportData report) {
    if (_selectedDayLabel == null) {
      return null;
    }
    for (final day in _chartBuckets(report)) {
      if (day['label'] == _selectedDayLabel) {
        return day;
      }
    }
    return null;
  }

  Widget _periodSelector() => AnalyticsPeriodSelector(
    selectedIndex: _periods.keys.toList().indexOf(_period),
    keyPrefix: 'real_period',
    keySuffixes: _periods.keys.toList(),
    enabled: !_loading,
    onSelect: (index) => _select(_periods.keys.elementAt(index)),
  );

  Widget _recreationalCard() => Container(
    margin: const EdgeInsets.only(bottom: 8),
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
    decoration: BoxDecoration(
      color: EunoraTokens.teal50,
      borderRadius: BorderRadius.circular(18),
      border: Border.all(color: EunoraTokens.teal200),
    ),
    child: Row(
      children: [
        Container(
          width: 30,
          height: 30,
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(20),
          ),
          child: Icon(
            _recreationalOnly ? Icons.check : Icons.remove,
            size: 18,
            color: EunoraTokens.brandTeal,
          ),
        ),
        const SizedBox(width: 10),
        const Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Tiempo recreativo', style: EunoraTypography.cardTitleStyle),
              SizedBox(height: 2),
              Text(
                'Excluye apps productivas',
                style: EunoraTypography.captionStyle,
              ),
            ],
          ),
        ),
        Switch.adaptive(
          key: const ValueKey('analytics_recreational_filter'),
          value: _recreationalOnly,
          onChanged: (_) => setState(() {
            _recreationalOnly = !_recreationalOnly;
            final report = _report;
            if (report != null) _ensureSelection(report);
          }),
          activeThumbColor: EunoraTokens.brandTeal,
        ),
      ],
    ),
  );

  Widget _combinedChart(AnalyticsReportData report) {
    final chartDays = _chartBuckets(report);
    final periodData = report.period;
    var maximum = 1;
    for (final day in chartDays) {
      final usage = _usage(day);
      final focus = day['focus_effective_seconds'] as int?;
      if (usage != null && usage > maximum) {
        maximum = usage;
      }
      if (focus != null && focus > maximum) {
        maximum = focus;
      }
    }

    final selected = _selectedDay(report);
    final selectedUsage = selected == null
        ? _usage(periodData)
        : _usage(selected);
    final selectedFocus = selected == null
        ? periodData['focus_effective_seconds'] as int?
        : selected['focus_effective_seconds'] as int?;
    final selectedLabel = selected == null
        ? 'este período'
        : _bucketReadableLabel(selected);

    final title = _recreationalOnly
        ? 'Pantalla recreativa vs. enfoque'
        : 'Uso de apps vs. enfoque';

    return _section(title, [
      AnalyticsPeriodCaption(
        key: const ValueKey('real_period_caption'),
        label: AnalyticsCalendar.periodLabel(
          _period,
          report.first,
          report.last,
        ),
      ),
      const SizedBox(height: 12),
      if (chartDays.isNotEmpty)
        LayoutBuilder(
          builder: (context, constraints) {
            final fixedWidth =
                _period == 'month' || _period == 'today' || _period == 'week';
            final preferredSlotWidth = _period == 'month'
                ? 30.0
                : _period == 'today'
                ? 52.0
                : 44.0;
            final width = fixedWidth
                ? constraints.maxWidth
                : (chartDays.length * preferredSlotWidth > constraints.maxWidth
                      ? chartDays.length * preferredSlotWidth
                      : constraints.maxWidth);
            final slotWidth = width / chartDays.length;
            final chart = SizedBox(
              width: width,
              height: _period == 'month' ? 160 : 154,
              child: Stack(
                children: [
                  for (final top in [0.0, 28.0, 56.0, 84.0, 112.0])
                    Positioned(
                      top: top,
                      left: 0,
                      right: 0,
                      child: Divider(
                        height: 1,
                        color: EunoraTokens.border.withValues(
                          alpha: top == 112 ? 0.85 : 0.65,
                        ),
                      ),
                    ),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (var index = 0; index < chartDays.length; index++)
                        SizedBox(
                          width: slotWidth,
                          child: _chartSlot(
                            day: chartDays[index],
                            maximum: maximum,
                            tickLabel: _dayShortLabel(chartDays[index]),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            );
            return fixedWidth
                ? chart
                : SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: chart,
                  );
          },
        ),
      if (chartDays.every(
        (day) => _usage(day) == null && _metricSeconds(day, 'focus') == null,
      ))
        const Text(
          'Aún no hay información suficiente para mostrar este período.',
          style: EunoraTypography.captionStyle,
        ),
      const SizedBox(height: 10),
      Text(
        _period == 'month'
            ? 'Toca una barra o tarjeta para consultar una semana. Toca de nuevo para ver el total.'
            : _period == 'today'
            ? 'Toca una barra o tarjeta para consultar un tramo horario. Toca de nuevo para ver el total.'
            : 'Toca una barra o tarjeta para consultar un día. Toca de nuevo para ver el total.',
        style: EunoraTypography.captionStyle,
      ),
      const SizedBox(height: 10),
      IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _metricCard(
              metric: 'usage',
              label: _recreationalOnly ? 'Tiempo recreativo' : 'Uso de apps',
              value: analyticsDuration(selectedUsage),
              subtitle: selected == null
                  ? 'Lo observado en este período.'
                  : 'Lo observado $selectedLabel.',
              color: EunoraTokens.blue400,
              selected: _selectedMetric == 'usage',
              onTap: _cardDay(report, 'usage') == null
                  ? null
                  : () => _toggleMetricCard(report, 'usage'),
            ),
            const SizedBox(width: 10),
            _metricCard(
              metric: 'focus',
              label: 'Tiempo de enfoque',
              value: analyticsDuration(selectedFocus),
              subtitle: selected == null
                  ? 'Tu avance durante este período.'
                  : 'Tu avance $selectedLabel.',
              color: EunoraTokens.teal400,
              selected: _selectedMetric == 'focus',
              onTap: _cardDay(report, 'focus') == null
                  ? null
                  : () => _toggleMetricCard(report, 'focus'),
            ),
          ],
        ),
      ),
    ], centerTitle: true);
  }

  Widget _chartSlot({
    required Map<String, dynamic> day,
    required int maximum,
    required String tickLabel,
  }) {
    return Column(
      children: [
        SizedBox(
          height: 112,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              _bar(
                day: day,
                metric: 'usage',
                seconds: _usage(day),
                maximum: maximum,
                color: EunoraTokens.blue400,
              ),
              const SizedBox(width: 4),
              _bar(
                day: day,
                metric: 'focus',
                seconds: day['focus_effective_seconds'] as int?,
                maximum: maximum,
                color: EunoraTokens.teal400,
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        SizedBox(
          height: _period == 'month' ? 34 : 24,
          child: Center(
            child: Text(
              tickLabel,
              textAlign: TextAlign.center,
              maxLines: _period == 'month' ? 2 : 1,
              overflow: TextOverflow.ellipsis,
              style: EunoraTypography.captionStyle,
            ),
          ),
        ),
      ],
    );
  }

  Widget _bar({
    required Map<String, dynamic> day,
    required String metric,
    required int? seconds,
    required int maximum,
    required Color color,
  }) {
    final label = day['label'] as String;
    final selected = _selectedDayLabel == label && _selectedMetric == metric;
    final description =
        '${_bucketReadableLabel(day)} · ${metric == 'usage' ? _usageLabel : 'Enfoque'}: ${analyticsDuration(seconds)}';
    final height = seconds == null
        ? 0.0
        : (100.0 * seconds / maximum).clamp(4.0, 100.0).toDouble();
    final selectedFill = metric == 'usage'
        ? EunoraTokens.blue500
        : EunoraTokens.teal500;
    final selectedOutline = metric == 'usage'
        ? EunoraTokens.blue700
        : EunoraTokens.teal700;
    return Semantics(
      key: ValueKey('analytics_bar_${metric}_$label'),
      button: seconds != null,
      selected: selected,
      label: description,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: seconds == null ? null : () => _toggleSelection(label, metric),
        child: Tooltip(
          message: description,
          excludeFromSemantics: true,
          child: SizedBox(
            width: 12,
            height: 112,
            child: Align(
              alignment: Alignment.bottomCenter,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 160),
                key: ValueKey('analytics_bar_fill_${metric}_$label'),
                width: 12,
                height: height,
                decoration: BoxDecoration(
                  color: seconds == null
                      ? Colors.transparent
                      : selected
                      ? selectedFill
                      : color.withValues(alpha: 0.85),
                  borderRadius: BorderRadius.circular(999),
                  border: selected && seconds != null
                      ? Border.all(color: selectedOutline, width: 1.5)
                      : null,
                  boxShadow: selected && seconds != null
                      ? [
                          BoxShadow(
                            color: selectedFill.withValues(alpha: 0.25),
                            blurRadius: 4,
                            offset: const Offset(0, 1),
                          ),
                        ]
                      : null,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _metricCard({
    required String metric,
    required String label,
    required String value,
    required String subtitle,
    required Color color,
    required bool selected,
    required VoidCallback? onTap,
  }) => Expanded(
    child: Semantics(
      key: ValueKey('analytics_metric_$metric'),
      button: onTap != null,
      selected: selected,
      child: Material(
        color: Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(
            color: selected ? color : EunoraTokens.border,
            width: selected ? 1.5 : 1,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Row(
                  children: [
                    CircleAvatar(
                      radius: 12,
                      backgroundColor: color.withValues(alpha: 0.18),
                      child: Icon(Icons.circle, size: 10, color: color),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        label,
                        style: EunoraTypography.cardTitleStyle,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(value, style: EunoraTypography.sectionTitleStyle),
                const SizedBox(height: 4),
                Text(subtitle, style: EunoraTypography.captionStyle),
              ],
            ),
          ),
        ),
      ),
    ),
  );

  Widget _categoryIcon(String category) {
    final (asset, color) = switch (category) {
      'social' => (
        'assets/icons/features/social_media.png',
        EunoraTokens.coral400,
      ),
      'video' || 'entertainment' => (
        'assets/icons/decorative/sparkles.png',
        EunoraTokens.amber300,
      ),
      'study' => ('assets/icons/features/book.png', EunoraTokens.blue300),
      'work' => ('assets/icons/features/task.png', EunoraTokens.purple400),
      'communication' => (
        'assets/icons/features/comunication.png',
        EunoraTokens.teal400,
      ),
      _ => ('assets/icons/actions/otros.png', EunoraTokens.neutral500),
    };
    return Container(
      width: 25,
      height: 25,
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(5),
      ),
      child: Image.asset(asset, fit: BoxFit.contain),
    );
  }

  Widget _categories(Map<String, dynamic> data) {
    final categories = data['usage_by_category'] as Map<String, dynamic>;
    // Keep `unknown` for diagnostics in the payload, but present it as
    // `Otros` so the user does not see two visually identical buckets.
    final grouped = <String, dynamic>{...categories};
    final unknown = grouped.remove('unknown');
    if (unknown is int) {
      grouped['other'] = (grouped['other'] as int? ?? 0) + unknown;
    }
    final total = grouped.values.fold<int>(
      0,
      (sum, value) => sum + (value as int),
    );
    final ordered = grouped.entries.toList()
      ..sort((a, b) => (b.value as int).compareTo(a.value as int));
    return _section('Tiempo por categoría', [
      if (grouped.isEmpty)
        const Text('Aún no hay uso registrado por categoría.'),
      for (final category in (_allCategories ? ordered : ordered.take(5))) ...[
        Row(
          children: [
            _categoryIcon(category.key),
            const SizedBox(width: 8),
            Expanded(
              child: Text(switch (category.key) {
                'study' => 'Estudio',
                'work' => 'Productividad',
                'social' => 'Redes sociales',
                'video' => 'Videos',
                'entertainment' => 'Entretenimiento',
                'communication' => 'Comunicación',
                'other' => 'Otros',
                'rest' => 'Descanso',
                'wellbeing' => 'Bienestar',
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
      if (ordered.length > 5)
        Align(
          alignment: Alignment.centerRight,
          child: TextButton(
            onPressed: () => setState(() => _allCategories = !_allCategories),
            child: Text(_allCategories ? 'Ver menos' : 'Ver todas'),
          ),
        ),
    ]);
  }

  Widget _section(
    String title,
    List<Widget> children, {
    bool centerTitle = false,
  }) => Container(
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
          Text(
            title,
            textAlign: centerTitle ? TextAlign.center : TextAlign.start,
            style: EunoraTypography.sectionTitleStyle,
          ),
          const SizedBox(height: 8),
          ...children,
        ],
      ),
    ),
  );

  Widget _pausedCaptureBanner() => Container(
    key: const ValueKey('analytics_capture_paused'),
    width: double.infinity,
    margin: const EdgeInsets.only(bottom: 4),
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: EunoraTokens.amber50,
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: EunoraTokens.amber200),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 36,
          height: 36,
          padding: const EdgeInsets.all(8),
          decoration: const BoxDecoration(
            color: EunoraTokens.amber100,
            shape: BoxShape.circle,
          ),
          child: Image.asset(
            'assets/icons/actions/pause.png',
            color: EunoraTokens.amber700,
            colorBlendMode: BlendMode.srcIn,
            fit: BoxFit.contain,
            excludeFromSemantics: true,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Captura pausada',
                style: EunoraTypography.cardTitleStyle.copyWith(
                  color: EunoraTokens.amber700,
                ),
              ),
              const SizedBox(height: 4),
              const Text(
                'No se registran nuevos tiempos de uso. Tus datos anteriores se conservan.',
                style: EunoraTypography.secondaryStyle,
              ),
              const SizedBox(height: 6),
              Text(
                'Reanuda el registro en Perfil > Datos y privacidad.',
                style: EunoraTypography.captionStyle.copyWith(
                  color: EunoraTokens.amber700,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );

  Widget _captureStatus() {
    final controller = widget.usageCapture;
    final upload = controller?.uploader?.snapshot;
    final uploadError =
        controller?.uploader?.error != null ||
        const {
          'conflict',
          'storage_error',
          'invalid_data',
        }.contains(upload?['state']);
    final captureError =
        controller?.error != null ||
        controller?.snapshot['read_failed'] == true ||
        controller?.snapshot['reader_error'] != null;
    final state = controller?.snapshot;
    // A revoked consent can also set the native pause guard. Do not present
    // that as a voluntary pause with a misleading instruction to resume.
    final paused =
        state?['state'] == 'paused' ||
        (state?['paused'] == true &&
            state?['permission'] == 'granted' &&
            const {
              'no_active_focus',
              'notification_required',
              'checking',
            }.contains(state?['state']));
    final showCaptureStatus =
        state != null &&
        (state['permission'] != 'granted' ||
            !const {
              'capturing',
              'starting',
              'no_active_focus',
            }.contains(state['state']) ||
            (state['state'] == 'no_active_focus' &&
                (state['general_authorized'] != true ||
                    state['general_available'] != true)));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (paused) _pausedCaptureBanner(),
        if (controller != null &&
            showCaptureStatus &&
            (!paused ||
                state['permission'] != 'granted' ||
                state['state'] == 'notification_required'))
          Text(
            captureSummary(controller),
            style: EunoraTypography.captionStyle,
          ),
        if (captureError)
          const Text(
            'No pudimos comprobar la captura.',
            key: ValueKey('analytics_capture_error'),
          ),
        if (uploadError)
          const Text(
            'No pudimos enviar el uso observado.',
            key: ValueKey('analytics_upload_error'),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final report = _report;
    final data = report?.period;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _recreationalCard(),
        _periodSelector(),
        const SizedBox(height: 8),
        _captureStatus(),
        if (_loading) ...[
          const LinearProgressIndicator(),
          const SizedBox(height: 8),
          const Text(
            'Cargando tus tiempos…',
            style: EunoraTypography.captionStyle,
          ),
        ],
        if (_failed)
          TextButton(
            onPressed: () => _load(refreshCapture: true),
            child: Text(
              report == null
                  ? 'No pudimos cargar las estadísticas. Reintentar'
                  : 'Mostramos los últimos datos confirmados. Reintentar',
            ),
          ),
        if (report != null && data != null) ...[
          _combinedChart(report),
          _categories(data),
        ],
      ],
    );
  }
}

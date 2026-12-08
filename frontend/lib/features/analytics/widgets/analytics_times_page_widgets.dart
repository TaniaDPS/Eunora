part of '../pages/analytics_times_page.dart';

extension _AnalyticsTimesPageWidgets on _EunoraAnalyticsTimesPageState {
  Widget _content() => widget.historyRepository != null
      ? RealAnalyticsPanel(
          key: _reportKey,
          repository: widget.historyRepository!,
          usageCapture: widget.usageCapture,
        )
      : Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _filter(),
            const SizedBox(height: 8),
            _periods(),
            const SizedBox(height: 11),
            if (_showWeeklyDemo) ...[
              _chartCard(),
              const SizedBox(height: 10),
              Text(
                'Tiempo por categoría',
                style: _style(11, weight: FontWeight.w600),
              ),
              const SizedBox(height: 6),
              _categories(),
            ] else
              _emptyPeriod(),
          ],
        );

  Widget _periods() => AnalyticsPeriodSelector(
    selectedIndex: _period,
    keyPrefix: 'times_period',
    onSelect: _selectPeriod,
  );

  Widget _filter() => Container(
    key: const ValueKey('times_filter'),
    constraints: const BoxConstraints(minHeight: 52),
    decoration: BoxDecoration(
      color: const Color(0xFFF0FBF8),
      border: Border.all(color: const Color(0xFF9ADAC8)),
      borderRadius: BorderRadius.circular(14),
    ),
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
    child: Row(
      children: [
        Container(
          width: 30,
          height: 30,
          decoration: const BoxDecoration(
            shape: BoxShape.circle,
            color: Colors.white,
          ),
          child: Center(
            child: Image.asset(
              'assets/icons/actions/check.png',
              width: 22,
              height: 22,
              fit: BoxFit.contain,
              color: _EunoraAnalyticsTimesPageState._teal,
              colorBlendMode: BlendMode.srcIn,
            ),
          ),
        ),
        const SizedBox(width: 11),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Tiempo recreativo',
                style: _style(11, weight: FontWeight.w600),
              ),
              Text(
                _excludeProductive
                    ? 'Excluye apps productivas'
                    : 'Incluye todas las apps',
                style: _style(
                  9,
                  color: _EunoraAnalyticsTimesPageState._secondary,
                ),
              ),
            ],
          ),
        ),
        TextButton(
          key: const ValueKey('times_filter_edit'),
          onPressed: () => showModalBottomSheet<void>(
            context: context,
            showDragHandle: true,
            builder: (sheetContext) => SafeArea(
              child: SwitchListTile(
                title: const Text('Excluir aplicaciones productivas'),
                subtitle: const Text('Preferencia local de vista previa.'),
                value: _excludeProductive,
                onChanged: (v) {
                  _setExcludeProductive(v);
                  Navigator.pop(sheetContext);
                },
              ),
            ),
          ),
          child: Text(
            'Editar',
            style: _style(10, color: _EunoraAnalyticsTimesPageState._teal),
          ),
        ),
      ],
    ),
  );

  Widget _chartCard() => Container(
    key: const ValueKey('times_chart'),
    constraints: const BoxConstraints(minHeight: 162),
    padding: const EdgeInsets.fromLTRB(15, 9, 15, 9),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(18),
      border: Border.all(color: _EunoraAnalyticsTimesPageState._border),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Center(
          child: Text(
            'Pantalla recreativa vs. enfoque',
            textAlign: TextAlign.center,
            style: _style(13, weight: FontWeight.w600),
          ),
        ),
        Center(
          child: Text(
            'Semana de ejemplo',
            style: _style(9, color: _EunoraAnalyticsTimesPageState._teal),
          ),
        ),
        const SizedBox(height: 10),
        SizedBox(height: 110, child: _bars()),
        const SizedBox(height: 8),
        Row(
          children: [
            _demoMetric(
              'Tiempo recreativo',
              '14h 20m',
              _EunoraAnalyticsTimesPageState._blue,
            ),
            const SizedBox(width: 8),
            _demoMetric(
              'Tiempo de enfoque',
              '6h 20m',
              _EunoraAnalyticsTimesPageState._focus,
            ),
          ],
        ),
      ],
    ),
  );

  Widget _demoMetric(String label, String value, Color color) => Expanded(
    child: Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        border: Border.all(color: _EunoraAnalyticsTimesPageState._border),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CircleAvatar(radius: 5, backgroundColor: color),
              const SizedBox(width: 6),
              Expanded(child: Text(label, style: _style(10))),
            ],
          ),
          const SizedBox(height: 6),
          Text(value, style: _style(13, weight: FontWeight.w600)),
        ],
      ),
    ),
  );

  Widget _bars() {
    const recreation = [28.0, 38, 30, 48, 58, 42, 36];
    const focus = [14.0, 22, 18, 30, 37, 25, 29];
    const days = ['L', 'M', 'X', 'J', 'V', 'S', 'D'];
    return Stack(
      children: [
        Positioned.fill(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: List.generate(
              4,
              (_) => const Divider(
                height: 1,
                thickness: 1,
                color: Color(0xFFE3EDEB),
              ),
            ),
          ),
        ),
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            for (var i = 0; i < 7; i++)
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    SizedBox(
                      height: 68,
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          _bar(
                            recreation[i].toDouble(),
                            _EunoraAnalyticsTimesPageState._blue,
                          ),
                          const SizedBox(width: 3),
                          _bar(
                            focus[i].toDouble(),
                            _EunoraAnalyticsTimesPageState._focus,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      days[i],
                      style: _style(
                        9,
                        color: _EunoraAnalyticsTimesPageState._secondary,
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ],
    );
  }

  Widget _bar(double height, Color color) => Container(
    width: 12,
    height: height,
    decoration: BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(5),
    ),
  );

  Widget _categories() {
    // Categoría, tiempo, porcentaje, icono, color e icono oficial.
    const rows = <(String, String, String, String, Color, bool)>[
      (
        'Redes sociales',
        '6h 12m',
        '38%',
        'assets/icons/features/social_media.png',
        Color(0xFFE996A6),
        true,
      ),
      (
        'Entretenimiento',
        '4h 18m',
        '26%',
        'assets/icons/decorative/sparkles.png',
        Color(0xFFEBC879),
        false,
      ),
      (
        'Productividad',
        '2h 36m',
        '16%',
        'assets/icons/features/task.png',
        Color(0xFFC8BFFF),
        true,
      ),
      (
        'Comunicación',
        '1h 40m',
        '11%',
        'assets/icons/features/comunication.png',
        Color(0xFF6CC1AE),
        true,
      ),
      (
        'Otros',
        '1h 26m',
        '9%',
        'assets/icons/actions/otros.png',
        Color(0xFF667980),
        false,
      ),
    ];

    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(color: _EunoraAnalyticsTimesPageState._border),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        children: [
          for (var i = 0; i < rows.length; i++) ...[
            if (i > 0)
              const Divider(
                height: 1,
                thickness: 1,
                color: _EunoraAnalyticsTimesPageState._border,
              ),
            Material(
              color: Colors.transparent,
              child: InkWell(
                key: ValueKey('times_category_$i'),
                onTap: () => _notice('Detalle de ${rows[i].$1}: próximamente.'),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    vertical: 7,
                    horizontal: 12,
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 23,
                        height: 23,
                        decoration: BoxDecoration(
                          color: rows[i].$5,
                          borderRadius: BorderRadius.circular(4),
                        ),
                        padding: const EdgeInsets.all(3),
                        child: Image.asset(
                          rows[i].$4,
                          fit: BoxFit.contain,
                          color: rows[i].$6 ? Colors.white : null,
                          colorBlendMode: BlendMode.srcIn,
                          errorBuilder: (_, _, _) => const Icon(
                            Icons.category_outlined,
                            size: 13,
                            color: Colors.white,
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          rows[i].$1,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: _style(11),
                        ),
                      ),
                      SizedBox(
                        width: 62,
                        child: Text(rows[i].$2, style: _style(10)),
                      ),
                      SizedBox(
                        width: 42,
                        child: Text(rows[i].$3, style: _style(10)),
                      ),
                      const Icon(
                        Icons.chevron_right,
                        color: _EunoraAnalyticsTimesPageState._secondary,
                        size: 16,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _emptyPeriod() => Container(
    key: const ValueKey('times_empty'),
    padding: const EdgeInsets.symmetric(vertical: 40, horizontal: 20),
    child: Column(
      children: [
        const Icon(
          Icons.bar_chart_outlined,
          size: 42,
          color: _EunoraAnalyticsTimesPageState._secondary,
        ),
        const SizedBox(height: 12),
        Text(
          widget.isDemo
              ? 'Sin datos de demostración para este período.'
              : 'Aún no hay datos de tiempo y enfoque.',
          textAlign: TextAlign.center,
          style: _style(12, color: _EunoraAnalyticsTimesPageState._secondary),
        ),
      ],
    ),
  );
}

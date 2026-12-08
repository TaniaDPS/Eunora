part of '../pages/analytics_page.dart';

extension _AnalyticsPageWidgets on _EunoraAnalyticsPageState {
  Widget _content({required bool compact}) {
    final summary = _summary;
    return Padding(
      // En pantallas compactas eliminamos huecos decorativos: el scroll solo
      // aparece si el contenido real excede el área visible.
      padding: EdgeInsets.fromLTRB(16, 0, 16, compact ? 0 : 14),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_loading)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 80),
              child: Center(
                child: CircularProgressIndicator(
                  color: _EunoraAnalyticsPageState._teal,
                ),
              ),
            )
          else if (_failed)
            _messageState('No pudimos cargar tu progreso.', 'Reintentar', _load)
          else if (summary == null || !summary.hasData)
            _messageState(
              'Aún no hay estadísticas disponibles. Cuando se integren tus '
                  'datos de uso y enfoque, podrás ver tu progreso aquí.',
              'Actualizar',
              _load,
            )
          else ...[
            _hero(summary.isDemo),
            const SizedBox(height: 8),
            _metrics(summary),
            const SizedBox(height: 18),
            _patternsHeading(),
            const SizedBox(height: 8),
            if (summary.patterns.isEmpty)
              Container(
                key: const ValueKey('analytics_patterns_empty'),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.white,
                  border: Border.all(color: _EunoraAnalyticsPageState._border),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Text(
                  'Aún no hay registros suficientes para identificar patrones.',
                  style: _style(
                    10,
                    FontWeight.w400,
                    color: _EunoraAnalyticsPageState._muted,
                  ),
                ),
              )
            else
              for (var i = 0; i < summary.patterns.length; i++) ...[
                _patternCard(summary.patterns[i]),
                if (i != summary.patterns.length - 1) const SizedBox(height: 8),
              ],
            if (summary.usageChange != null ||
                summary.focusChange != null ||
                summary.bestDay != null) ...[
              SizedBox(height: compact ? 14 : 24),
              _comparison(summary),
            ],
          ],
        ],
      ),
    );
  }

  Widget _hero(bool demo) => Container(
    key: const ValueKey('analytics_hero'),
    constraints: const BoxConstraints(minHeight: 88),
    padding: const EdgeInsets.fromLTRB(15, 8, 18, 8),
    decoration: BoxDecoration(
      color: const Color(0xFFF0FBF8),
      border: Border.all(color: const Color(0xFF9ADAC8)),
      borderRadius: BorderRadius.circular(18),
    ),
    child: Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                demo ? 'Vas por buen camino' : 'Tu progreso semanal',
                style: _style(14, FontWeight.w600),
              ),
              const SizedBox(height: 7),
              Text(
                demo
                    ? 'Has mantenido un equilibrio entre tus objetivos, tu foco y tu bienestar.'
                    : 'Consulta aquí la evolución de tus objetivos, tu foco y tu bienestar.',
                style: _style(
                  10,
                  FontWeight.w400,
                  color: _EunoraAnalyticsPageState._muted,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 9),
        Image.asset(
          'assets/images/analitica/hojas.png',
          width: 52,
          height: 72,
          fit: BoxFit.contain,
          errorBuilder: (_, _, _) => const SizedBox(width: 52),
        ),
      ],
    ),
  );

  Widget _metrics(AnalyticsSummary data) {
    final cards = [
      _metricCard(
        key: const ValueKey('analytics_summary_goals'),
        onTap: _openGoals,
        icon: 'assets/icons/features/goal.png',
        tone: const Color(0xFFFFF0D4),
        value: '${data.goalsThisWeek ?? '—'}',
        label: 'Objetivos cumplidos',
        detail: '',
        valueFontSize: 24,
      ),
      _metricCard(
        key: const ValueKey('analytics_summary_focus'),
        onTap: _openTimes,
        icon: 'assets/icons/features/clock.png',
        tone: const Color(0xFFE7F0FC),
        value: data.focusTotal ?? '—',
        label: 'Tiempo de enfoque',
        detail: data.focusThisWeek?.startsWith('Parcial:') == true
            ? 'Registro parcial'
            : '',
        valueFontSize: 24,
      ),
      _metricCard(
        key: const ValueKey('analytics_summary_pauses'),
        onTap: () => _openHistory(1),
        icon: 'assets/icons/decorative/lotus.png',
        tone: const Color(0xFFDDF4ED),
        value: '${data.pausesCompleted ?? '—'}',
        label: 'Pausas realizadas',
        detail: '',
        valueFontSize: 24,
      ),
      _metricCard(
        key: const ValueKey('analytics_summary_interventions'),
        onTap: () => _openHistory(2),
        icon: 'assets/icons/features/intervention.png',
        tone: const Color(0xFFEEE8FF),
        value: '${data.interventionsResponded ?? '—'}',
        label: data.requestedInterventionsResponded != null
            ? 'Automáticas respondidas'
            : data.interventionsResponded == 1
            ? 'Intervención respondida'
            : 'Intervenciones respondidas',
        detail: data.requestedInterventionsResponded == null
            ? ''
            : 'Voluntarias respondidas: ${data.requestedInterventionsResponded}',
        valueFontSize: 24,
      ),
    ];
    return Column(
      children: [
        for (var i = 0; i < cards.length; i += 2) ...[
          if (i > 0) const SizedBox(height: 10),
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(child: cards[i]),
                const SizedBox(width: 10),
                Expanded(child: cards[i + 1]),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _metricCard({
    required Key key,
    required VoidCallback onTap,
    required String icon,
    required Color tone,
    required String value,
    required String label,
    required String detail,
    required double valueFontSize,
  }) => Material(
    color: Colors.white,
    shape: RoundedRectangleBorder(
      side: const BorderSide(color: _EunoraAnalyticsPageState._border),
      borderRadius: BorderRadius.circular(10),
    ),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      key: key,
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(minHeight: 108),
        padding: const EdgeInsets.fromLTRB(12, 9, 10, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 41,
              height: 41,
              alignment: Alignment.center,
              decoration: BoxDecoration(color: tone, shape: BoxShape.circle),

              child: Image.asset(
                icon,
                width: 29,
                height: 29,
                fit: BoxFit.contain,
                color: switch (icon) {
                  'assets/icons/features/goal.png' => const Color(0xFF7E581F),

                  'assets/icons/features/clock.png' => const Color(0xFF456EAB),

                  'assets/icons/decorative/lotus.png' => const Color(
                    0xFF176B66,
                  ),

                  'assets/icons/features/intervention.png' => const Color(
                    0xFF574B96,
                  ),

                  _ => _EunoraAnalyticsPageState._teal,
                },
                colorBlendMode: BlendMode.srcIn,
                errorBuilder: (_, _, _) => const SizedBox.shrink(),
              ),
            ),
            const SizedBox(height: 5),
            Text(
              value,
              maxLines: 3,
              softWrap: true,
              style: _style(valueFontSize, FontWeight.w600),
            ),
            Text(label, style: _style(10, FontWeight.w500)),
            if (detail.isNotEmpty) ...[
              const SizedBox(height: 2),
              Text(
                detail,
                style: _style(
                  9,
                  FontWeight.w400,
                  color: _EunoraAnalyticsPageState._muted,
                ),
              ),
            ],
          ],
        ),
      ),
    ),
  );

  void _openPatterns() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => EunoraAnalyticsPatternsPage(
          repository: _wellbeingRepository,
          summaryPatterns: _summary?.isDemo == false
              ? _summary?.patterns
              : null,
          onTabSelected: (index) {
            Navigator.of(context).popUntil((route) => route.isFirst);
            widget.onTabSelected(index);
          },
        ),
      ),
    );
  }

  Widget _patternsHeading() => Row(
    children: [
      Expanded(
        child: Text('Patrones relevantes', style: _style(14, FontWeight.w600)),
      ),
      TextButton(
        key: const ValueKey('analytics_patterns_all'),
        onPressed: _openPatterns,
        style: TextButton.styleFrom(
          foregroundColor: _EunoraAnalyticsPageState._teal,
          minimumSize: const Size(58, 30),
          padding: EdgeInsets.zero,
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        ),
        child: Text(
          'Ver patrones',
          style: _style(
            10,
            FontWeight.w500,
            color: _EunoraAnalyticsPageState._teal,
          ),
        ),
      ),
    ],
  );

  Widget _patternCard(AnalyticsPattern pattern) => Material(
    color: Colors.transparent,
    child: InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: () => showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text(pattern.title),
          content: Text(pattern.description),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('Entendido'),
            ),
          ],
        ),
      ),
      child: Container(
        key: ValueKey('analytics_pattern_${pattern.id}'),
        constraints: const BoxConstraints(minHeight: 56),
        padding: const EdgeInsets.fromLTRB(12, 7, 12, 7),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: _EunoraAnalyticsPageState._border),
        ),
        child: Row(
          children: [
            // El círculo pastel pertenece a Flutter. El PNG contiene SOLO el
            // símbolo original de Figma (fondo alfa/transparente).
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: switch (pattern.id) {
                  'best-focus-hours' => const Color(0xFFFFF0D4),
                  'rest' => const Color(0xFFE7F0FC),
                  'mood' => const Color(0xFFFCEAF5),
                  _ => const Color(0xFFF0FBF8),
                },
                shape: BoxShape.circle,
              ),
              alignment: Alignment.center,
              child: Image.asset(
                pattern.iconAsset,
                key: ValueKey('analytics_pattern_icon_${pattern.id}'),
                width: 22,
                height: 22,
                fit: BoxFit.contain,
                errorBuilder: (_, _, _) => const Icon(
                  Icons.broken_image_outlined,
                  size: 20,
                  color: _EunoraAnalyticsPageState._muted,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(pattern.title, style: _style(11, FontWeight.w600)),
                  const SizedBox(height: 2),
                  Text(
                    pattern.description,
                    style: _style(
                      9,
                      FontWeight.w400,
                      color: _EunoraAnalyticsPageState._muted,
                    ),
                    softWrap: true,
                  ),
                ],
              ),
            ),
            const Icon(
              Icons.chevron_right,
              color: _EunoraAnalyticsPageState._teal,
            ),
          ],
        ),
      ),
    ),
  );

  Widget _comparison(AnalyticsSummary data) => Container(
    key: const ValueKey('analytics_comparison'),
    constraints: const BoxConstraints(minHeight: 95),
    padding: const EdgeInsets.fromLTRB(15, 7, 12, 6),
    decoration: BoxDecoration(
      color: Colors.white.withValues(alpha: .94),
      border: Border.all(color: _EunoraAnalyticsPageState._border),
      borderRadius: BorderRadius.circular(16),
    ),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          data.comparisonKind == AnalyticsComparisonKind.previousWeek
              ? 'Comparado con la semana anterior'
              : 'Comparado con el periodo anterior de igual duración',
          style: _style(
            9,
            FontWeight.w500,
            color: _EunoraAnalyticsPageState._muted,
          ),
        ),
        const SizedBox(height: 7),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: _comparisonValue(
                data.usageChange ?? '—',
                data.usageKind == AnalyticsUsageKind.observed
                    ? 'Uso observado'
                    : 'Tiempo recreativo',
              ),
            ),
            const SizedBox(width: 5),
            Expanded(
              child: _comparisonValue(
                data.focusChange ?? '—',
                'Variación de enfoque',
              ),
            ),
            const SizedBox(width: 5),
            Expanded(child: _comparisonValue(data.bestDay ?? '—', 'Mejor día')),
          ],
        ),
        if (data.usageKind == AnalyticsUsageKind.recreational) ...[
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Image.asset(
                'assets/icons/actions/check.png',
                width: 14,
                height: 14,
                fit: BoxFit.contain,
                color: _EunoraAnalyticsPageState._teal,
                colorBlendMode: BlendMode.srcIn,
              ),
              const SizedBox(width: 4),
              Flexible(
                child: Text(
                  'Apps productivas no cuentan como tiempo recreativo.',
                  style: _style(
                    8,
                    FontWeight.w400,
                    color: _EunoraAnalyticsPageState._muted,
                  ),
                  textAlign: TextAlign.center,
                ),
              ),
            ],
          ),
        ],
      ],
    ),
  );

  Widget _comparisonValue(String value, String label) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisSize: MainAxisSize.min,
    children: [
      Text(
        value,
        style: _style(
          18,
          FontWeight.bold,
          color: _EunoraAnalyticsPageState._teal,
        ),
      ),
      const SizedBox(height: 1),
      Text(
        label,
        style: _style(
          9,
          FontWeight.w400,
          color: _EunoraAnalyticsPageState._muted,
        ),
      ),
    ],
  );

  Widget _messageState(String message, String action, VoidCallback callback) =>
      Container(
        key: const ValueKey('analytics_empty_state'),
        margin: const EdgeInsets.only(top: 6),
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: Colors.white,
          border: Border.all(color: _EunoraAnalyticsPageState._border),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Column(
          children: [
            Text(
              message,
              textAlign: TextAlign.center,
              style: _style(
                12,
                FontWeight.w400,
                color: _EunoraAnalyticsPageState._muted,
              ),
            ),
            const SizedBox(height: 12),
            TextButton(onPressed: callback, child: Text(action)),
          ],
        ),
      );

  TextStyle _style(
    double size,
    FontWeight weight, {
    Color color = _EunoraAnalyticsPageState._ink,
  }) {
    double fontSize;

    if (size >= 24) {
      fontSize = size;
    } else if (size >= 18) {
      fontSize = EunoraTokens.fontTitle;
    } else if (size >= 14) {
      fontSize = EunoraTokens.fontSection;
    } else if (size >= 11) {
      fontSize = EunoraTokens.fontBody;
    } else {
      fontSize = EunoraTokens.fontCaption;
    }

    return EunoraTypography.bodyStyle.copyWith(
      fontSize: fontSize,
      fontWeight: weight,
      height: 1.35,
      color: color,
    );
  }
}

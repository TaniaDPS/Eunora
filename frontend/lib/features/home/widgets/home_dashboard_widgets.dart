part of '../pages/home_page.dart';

extension _HomeDashboardWidgets on _EunoraHomePageState {
  Widget _homeCanvas(
    HomeDashboard dashboard,
    List<AgendaActivity> activities,
    double intentionHeight,
    String message,
  ) {
    final intention = dashboard.currentIntention;
    final metrics = dashboard.metrics;
    // La agenda resumida del inicio solo muestra actividades con horario.
    // Las actividades sin hora siguen disponibles en la agenda completa.
    final scheduledActivities = activities
        // Las actividades de agenda sin hora no ocupan el resumen de Inicio.
        // Los hábitos, en cambio, siguen visibles para poder marcarlos hoy.
        .where((activity) => activity.hasFixedTime || !activity.isAgendaItem)
        .toList(growable: false);
    final extraHeight = intentionHeight - 96;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        // Encabezado del diseño original; el nombre puede ser anónimo.
        _at(
          10,
          24,
          40,
          40,
          Image.asset('assets/images/ilustration/eunora.png'),
        ),
        _text(
          HomeFormatters.greeting(
            widget.userStore?.savedDisplayName ?? dashboard.displayName,
          ),
          57,
          26,
          18,
          FontWeight.w600,
          width: 285,
        ),
        _text(
          'Hoy es un buen día para elegir.',
          57,
          46,
          11,
          FontWeight.w400,
          color: _EunoraHomePageState._secondary,
        ),

        // The intention grows with its text. The remaining canvas moves down
        // by exactly the added height, without changing other shortcuts.
        _at(17, 72, 324, intentionHeight, _intentionCard(intention, message)),
        Positioned.fill(
          top: extraHeight,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              _text(
                'Menos prisa.\nMás intención.',
                17,
                181,
                22,
                FontWeight.w600,
                height: 1.13,
              ),

              _metric(
                8,
                243,
                HomeFormatters.habits(metrics),
                'Hábitos clave',
                'assets/icons/features/habit.png',
                iconX: 12,
                iconY: 14,
                iconW: 22,
                iconH: 20,
                onTap: _openHabits,
              ),
              _metric(
                184,
                243,
                HomeFormatters.focus(metrics),
                'Enfoque total',
                'assets/icons/features/clock.png',
                iconX: 13,
                iconY: 14,
                iconW: 20,
                iconH: 20,
                onTap: _openFocusTimes,
                tapKey: const ValueKey('home_metric_focus_total'),
              ),
              _metric(
                8,
                301,
                _moodEnergySummary(metrics),
                'Ánimo y energía',
                'assets/icons/emotions/emotion.png',
                iconX: 14,
                iconY: 15,
                iconW: 18,
                iconH: 18,
                onTap: _openMoodEnergy,
                tapKey: const ValueKey('home_metric_mood_energy'),
              ),
              _metric(
                184,
                301,
                _activeGoals?.toString() ?? '—',
                'Mis objetivos',
                'assets/icons/features/goal.png',
                iconX: 12,
                iconY: 13,
                iconW: 23,
                iconH: 22,
                textX: 45,
                onTap: _openGoals,
                tapKey: const ValueKey('home_metric_goals'),
                valueKey: const ValueKey('home_active_goal_count'),
              ),

              _at(
                8,
                359,
                341,
                50,
                _card(
                  background: EunoraTokens.purple50,
                  border: EunoraTokens.purple300,
                  radius: 14,
                ),
              ),
              _at(17, 369, 28, 28, _circle(EunoraTokens.purple100, radius: 14)),
              _at(
                20,
                372,
                22,
                22,
                Image.asset(
                  'assets/icons/decorative/lotus.png',
                  fit: BoxFit.contain,
                  color: EunoraTokens.purple700,
                  colorBlendMode: BlendMode.srcIn,
                ),
              ),
              _text('Pausa consciente', 55, 367, 14, FontWeight.w600),
              _text(
                '¿Necesitas un momento?',
                55,
                386,
                10,
                FontWeight.w400,
                color: _EunoraHomePageState._secondary,
              ),
              _at(
                218,
                372,
                113,
                22,
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: EunoraTokens.purple200,
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
              _text(
                'Reconectar contigo',
                228,
                377,
                10,
                FontWeight.w400,
                color: EunoraTokens.purple700,
              ),
              _at(8, 359, 341, 50, _hitTarget(_openPause)),

              _text('Mi agenda de hoy', 17, 421, 14, FontWeight.w600),
              _text(
                'Ver todo',
                289,
                422,
                11,
                FontWeight.w500,
                color: _EunoraHomePageState._green,
              ),
              _at(279, 415, 68, 27, _hitTarget(_openAgenda)),
              if (scheduledActivities.isEmpty)
                _at(
                  17,
                  445,
                  324,
                  86,
                  Material(
                    color: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                      side: const BorderSide(
                        color: _EunoraHomePageState._border,
                      ),
                    ),
                    child: Center(
                      child: Text(
                        'No tienes actividades programadas para hoy',
                        textAlign: TextAlign.center,
                        style: EunoraTypography.captionStyle.copyWith(
                          color: _EunoraHomePageState._secondary,
                        ),
                      ),
                    ),
                  ),
                ),
              for (var i = 0; i < scheduledActivities.length; i++)
                _agendaRow(scheduledActivities[i], 445 + i * 54.0),
            ],
          ),
        ),
      ],
    );
  }

  String _intentionTitle(ActiveIntention? intention) => intention == null
      ? 'Aún no tienes una intención'
      : intention.title ?? 'Texto de intención no disponible';

  String _moodEnergySummary(HomeMetrics metrics) {
    final store = widget.moodEnergyStore;
    if (store == null) return HomeFormatters.labelOrEmpty(metrics.energyLabel);

    final now = DateTime.now();
    final today = store.entries
        .where((entry) => DateUtils.isSameDay(entry.recordedAt, now))
        .toList(growable: false);
    if (today.isEmpty) return HomeFormatters.labelOrEmpty(metrics.energyLabel);

    final mood =
        today.map((entry) => entry.mood).reduce((a, b) => a + b) / today.length;
    final energy =
        today.map((entry) => entry.energy).reduce((a, b) => a + b) /
        today.length;
    final average = (mood + energy) / 2;

    if ((mood - energy).abs() >= 1.5) return 'Con cambios';
    if (average < 2.5) return 'A tu ritmo';
    if (average >= 4) return 'Con impulso';
    return 'Con calma';
  }

  String _intentionMessage(
    ActiveIntention? intention,
    String? contextualMessage,
  ) {
    final message = contextualMessage?.trim();
    if (message != null && message.isNotEmpty) return message;
    if (intention == null) return 'Puedes crear una cuando quieras';
    if (intention.title == null) {
      return 'Puedes revisarla o elegir otra intención';
    }
    // In connected mode, only the contextual selector supplies personal text.
    // Use neutral intention guidance when no personal message is available.
    // This does not bypass the contextual selector's frequency limit.
    if (widget.contextSupport != null) {
      return 'Puedes retomar a tu ritmo.';
    }
    final fallback = intention.supportingMessage?.trim();
    return fallback == null || fallback.isEmpty || fallback == '—'
        ? 'Puedes retomar a tu ritmo.'
        : fallback;
  }

  TextStyle get _intentionLabelStyle =>
      _style(11, FontWeight.w500, color: _EunoraHomePageState._green);

  TextStyle get _intentionTitleStyle => _style(14, FontWeight.w600);

  TextStyle get _intentionMessageStyle => _style(
    12,
    FontWeight.w400,
    color: _EunoraHomePageState._secondary,
    height: 1.15,
  );

  // Measure in the original 360-wide canvas, at the current accessibility
  // text scale, using the same styles and widths as the rendered card.
  double _intentionCardHeight(
    BuildContext context,
    ActiveIntention? intention,
    String message,
  ) {
    double measure(String text, TextStyle style) {
      final painter = TextPainter(
        text: TextSpan(
          text: text,
          style: DefaultTextStyle.of(context).style.merge(style),
        ),
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
        locale: Localizations.maybeLocaleOf(context),
      )..layout(maxWidth: 245);
      final height = painter.height;
      painter.dispose();
      return height;
    }

    final requiredHeight =
        30 +
        3 +
        measure('Tu intención actual', _intentionLabelStyle) +
        measure(_intentionTitle(intention), _intentionTitleStyle) +
        3 +
        measure(message, _intentionMessageStyle);
    // Preserve 15 units of bottom padding even when the icon is taller.
    const minimumHeight = 70.0;
    return requiredHeight > minimumHeight
        ? requiredHeight.ceilToDouble()
        : minimumHeight;
  }

  Widget _intentionCard(ActiveIntention? intention, String message) => Stack(
    children: [
      Positioned.fill(child: _card(radius: 18)),
      _at(13, 17, 38, 38, _circle(const Color(0xFFDDF4EC), radius: 19)),
      _at(
        20,
        25,
        25,
        25,
        Transform.translate(
          offset: const Offset(-0.5, -1.5),
          child: Image.asset(
            'assets/icons/features/compass.png',
            fit: BoxFit.contain,
            color: const Color(0xFF4A9A86),
            colorBlendMode: BlendMode.srcIn,
          ),
        ),
      ),
      Positioned(
        left: 61,
        top: 15,
        width: 245,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('Tu intención actual', style: _intentionLabelStyle),
            const SizedBox(height: 3),
            Text(
              _intentionTitle(intention),
              key: const ValueKey('home_intention_title'),
              softWrap: true,
              overflow: TextOverflow.visible,
              style: _intentionTitleStyle,
            ),
            const SizedBox(height: 3),
            Text(
              message,
              key: const ValueKey('home_intention_message'),
              softWrap: true,
              style: _intentionMessageStyle,
            ),
          ],
        ),
      ),
      Positioned.fill(
        child: KeyedSubtree(
          key: const ValueKey('home_current_intention'),
          child: _hitTarget(_openIntention),
        ),
      ),
    ],
  );

  Widget _metric(
    double x,
    double y,
    String value,
    String label,
    String iconName, {
    required double iconX,
    required double iconY,
    required double iconW,
    required double iconH,
    double textX = 47,
    VoidCallback? onTap,
    Key? tapKey,
    Key? valueKey,
  }) => Positioned(
    left: x,
    top: y,
    width: 165,
    height: 50,
    child: Stack(
      children: [
        Positioned.fill(child: _card(radius: 14)),
        Positioned(
          left: 9,
          top: 10,
          child: _circle(const Color(0xFFDDF4EC), radius: 14),
        ),
        Positioned(
          left: iconX,
          top: iconY,
          width: iconW,
          height: iconH,
          child: Image.asset(
            iconName.startsWith('assets/')
                ? iconName
                : '${_EunoraHomePageState._imageDir}$iconName',
            fit: BoxFit.contain,
            color: const Color(0xFF4A9A86),
            colorBlendMode: BlendMode.srcIn,
          ),
        ),
        Positioned(
          left: textX,
          top: value == 'En equilibrio' ? 10 : 8,
          width: 165 - textX - 5,
          child: Text(
            value,
            key: valueKey,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: _style(14, FontWeight.w600),
          ),
        ),
        Positioned(
          left: textX,
          top: 27,
          width: 165 - textX - 5,
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: _style(
              10,
              FontWeight.w400,
              color: _EunoraHomePageState._secondary,
            ),
          ),
        ),
        if (onTap != null)
          Positioned.fill(
            child: Material(
              color: Colors.transparent,
              borderRadius: BorderRadius.circular(14),
              child: InkWell(
                key: tapKey,
                onTap: onTap,
                borderRadius: BorderRadius.circular(14),
                child: const SizedBox.expand(),
              ),
            ),
          ),
      ],
    ),
  );

  Widget _agendaRow(AgendaActivity activity, double top) {
    final busy = _savingActivityIds.contains(activity.id);
    return Stack(
      children: [
        _text(
          activity.hasFixedTime
              ? HomeFormatters.time(activity.startsAt)
              : 'Sin hora',
          15,
          top + 8,
          activity.hasFixedTime ? 11 : 9,
          FontWeight.w500,
          color: _EunoraHomePageState._secondary,
          width: 45,
          maxLines: 1,
        ),
        _at(
          61,
          top,
          280,
          48,
          Material(
            color: Colors.white,
            shape: const RoundedRectangleBorder(
              side: BorderSide(color: _EunoraHomePageState._border),
              borderRadius: BorderRadius.only(
                topRight: Radius.circular(10),
                bottomRight: Radius.circular(10),
              ),
            ),
            child: InkWell(
              key: ValueKey('home_activity_${activity.id}'),
              onTap: busy ? null : () => _toggleActivity(activity),
              child: Stack(
                children: [
                  Positioned(
                    left: 0,
                    top: 0,
                    bottom: 0,
                    width: 4,
                    child: ColoredBox(color: _stripeColor(activity.category)),
                  ),
                  Positioned(
                    left: 13,
                    top: 7,
                    width: 221,
                    child: Text(
                      activity.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: _style(12, FontWeight.w600),
                    ),
                  ),
                  Positioned(
                    left: 13,
                    top: 25,
                    width: 221,
                    child: Text(
                      HomeFormatters.category(activity.category),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: _style(
                        10,
                        FontWeight.w400,
                        color: _EunoraHomePageState._secondary,
                      ),
                    ),
                  ),
                  Positioned(
                    right: 10,
                    top: 13,
                    child: SizedBox(
                      width: 20,
                      height: 20,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: Colors.white,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: _EunoraHomePageState._green,
                            width: 1,
                          ),
                        ),
                        child: busy
                            ? const Padding(
                                padding: EdgeInsets.all(3),
                                child: CircularProgressIndicator(
                                  strokeWidth: 1,
                                  color: _EunoraHomePageState._green,
                                ),
                              )
                            : activity.completed
                            ? const Icon(
                                Icons.check,
                                size: 14,
                                color: _EunoraHomePageState._green,
                              )
                            : null,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Color _stripeColor(AgendaCategory category) => switch (category) {
    AgendaCategory.personal => EunoraTokens.pink300,
    AgendaCategory.study => EunoraTokens.blue400,
    AgendaCategory.wellbeing => const Color(0xFFA9A1F6),
    AgendaCategory.habits => EunoraTokens.teal400,
    AgendaCategory.other => EunoraTokens.neutral400,
    AgendaCategory.work => EunoraTokens.teal400,
  };

  Widget _at(
    double left,
    double top,
    double width,
    double height,
    Widget child,
  ) => Positioned(
    left: left,
    top: top,
    width: width,
    height: height,
    child: child,
  );

  Widget _text(
    String text,
    double left,
    double top,
    double size,
    FontWeight weight, {
    Color color = _EunoraHomePageState._ink,
    double height = 1.17,
    double? width,
    int? maxLines,
  }) => Positioned(
    left: left,
    top: top,
    width: width,
    child: Text(
      text,
      maxLines: maxLines,
      overflow: width == null ? null : TextOverflow.ellipsis,
      style: _style(size, weight, color: color, height: height),
    ),
  );

  TextStyle _style(
    double size,
    FontWeight weight, {
    Color color = _EunoraHomePageState._ink,
    double height = 1.17,
  }) => EunoraTypography.bodyStyle.copyWith(
    color: color,

    fontSize: size,
    fontWeight: weight,
    height: height,
  );

  Widget _card({
    Color background = Colors.white,
    Color border = _EunoraHomePageState._border,
    double radius = 14,
  }) => DecoratedBox(
    decoration: BoxDecoration(
      color: background,
      border: Border.all(color: border, width: 1),
      borderRadius: BorderRadius.circular(radius),
    ),
  );

  Widget _circle(Color color, {double radius = 14}) => SizedBox(
    height: radius * 2,
    width: radius * 2,
    child: DecoratedBox(
      decoration: BoxDecoration(color: color, shape: BoxShape.circle),
    ),
  );

  Widget _hitTarget(VoidCallback onTap) => Material(
    color: Colors.transparent,
    child: InkWell(onTap: onTap),
  );
}

import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/theme/eunora_typography.dart';
import '../../../shared/widgets/eunora_bottom_nav.dart';
import '../domain/wellbeing_data.dart';

/// Figma 03.5 · Detalle de patrón: Horario de mayor foco.
///
/// El gráfico representa MINUTOS registrados por hora de inicio y muestra
/// proporciones respecto a la hora con más minutos, nunca porcentajes de
/// sesiones completadas (información aún ausente del modelo).
class EunoraAnalyticsFocusPatternPage extends StatelessWidget {
  const EunoraAnalyticsFocusPatternPage({
    super.key,
    required this.records,
    required this.onTabSelected,
    required this.pattern,
  });

  final List<WellbeingRecord> records;
  final ValueChanged<int> onTabSelected;
  final WellbeingPattern pattern;

  static const _ink = Color(0xFF26385A);
  static const _muted = Color(0xFF667980);
  static const _border = Color(0xFFD7E4E0);

  TextStyle _style(
    double size, {
    FontWeight weight = FontWeight.w400,
    Color color = _ink,
  }) {
    return EunoraTypography.bodyStyle.copyWith(
      fontSize: size,
      color: color,
      fontWeight: weight,
    );
  }

  @override
  Widget build(BuildContext context) {
    final insight = FocusHoursInsight.fromRecords(records);

    return Scaffold(
      backgroundColor: const Color(0xFFF7FAF9),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Positioned.fill(
                    child: IgnorePointer(
                      child: Opacity(
                        opacity: 0.20,
                        child: Image.asset(
                          'assets/images/backgrounds/02_botanical_background_analytic.png',
                          fit: BoxFit.cover,
                          alignment: Alignment.topCenter,
                          errorBuilder: (_, _, _) => const SizedBox.shrink(),
                        ),
                      ),
                    ),
                  ),

                  Positioned.fill(
                    child: IgnorePointer(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            stops: const [0.0, 0.55, 0.85, 1.0],
                            colors: [
                              const Color(0xFFF7FAF9).withValues(alpha: 0.10),
                              const Color(0xFFF7FAF9).withValues(alpha: 0.0),
                              const Color(0xFFF7FAF9).withValues(alpha: 0.85),
                              const Color(0xFFF7FAF9),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),

                  Column(
                    children: [
                      _header(context),
                      Expanded(
                        child: SingleChildScrollView(
                          key: const ValueKey('focus_pattern_scroll'),
                          physics: const ClampingScrollPhysics(),
                          child: Center(
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 440),
                              child: Padding(
                                padding: const EdgeInsets.fromLTRB(
                                  18,
                                  0,
                                  18,
                                  24,
                                ),
                                child: insight == null
                                    ? _empty()
                                    : Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.stretch,
                                        children: [
                                          _insightCard(insight),
                                          const SizedBox(height: 12),
                                          _chartCard(insight),
                                          const SizedBox(height: 19),

                                          _explanationCard(
                                            key: const ValueKey(
                                              'focus_pattern_observation',
                                            ),
                                            title: 'Lo que observamos',
                                            description:
                                                'Alrededor de esa hora acumulaste más minutos '
                                                'de enfoque en tus registros.',
                                            image:
                                                'assets/icons/features/eye.png',
                                            imageWidth: 26,
                                            imageHeight: 26,
                                            iconColor: const Color(0xFF456EAB),
                                            background: const Color(0xFFE7F0FC),
                                          ),

                                          const SizedBox(height: 12),

                                          _explanationCard(
                                            key: const ValueKey(
                                              'focus_pattern_advice',
                                            ),
                                            title: 'Qué puede ayudarte',
                                            description:
                                                'Reserva ahí las tareas que necesitan '
                                                'más concentración.',
                                            image: 'assets/icons/decorative/leaves.png',
                                            imageWidth: 26,
                                            imageHeight: 26,
                                            iconColor: const Color(0xFF176B66),
                                            background: const Color(0xFFD8F3EA),
                                          ),

                                          const SizedBox(height: 16),
                                          _note(),
                                        ],
                                      ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            SizedBox(
              height: 56,
              child: EunoraBottomNav(
                selectedIndex: 2,
                onDestinationSelected: onTabSelected,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _header(BuildContext context) {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 20, 18, 20),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              IconButton(
                key: const ValueKey('focus_pattern_back'),
                onPressed: () => Navigator.of(context).maybePop(),
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints.tightFor(
                  width: 28,
                  height: 28,
                ),

                icon: Image.asset(
                  'assets/icons/actions/back.png',
                  width: 22,
                  height: 22,
                  fit: BoxFit.contain,
                  colorBlendMode: BlendMode.srcIn,
                  errorBuilder: (_, _, _) =>
                      const Icon(Icons.arrow_back, size: 22, color: _ink),
                ),
              ),
              const SizedBox(width: 17),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Horario de mayor foco',
                      key: const ValueKey('focus_pattern_title'),
                      style: _style(18, weight: FontWeight.w600),
                    ),
                    const SizedBox(height: 2),
                    Text('Patrón de foco', style: _style(10, color: _muted)),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _insightCard(FocusHoursInsight insight) {
    final hour = insight.bestHour.toString().padLeft(2, '0');
    final days = insight.daysWithFocus;
    return Container(
      key: const ValueKey('focus_pattern_insight'),
      constraints: const BoxConstraints(minHeight: 98),
      padding: const EdgeInsets.fromLTRB(15, 15, 13, 15),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF9F0),
        border: Border.all(color: const Color(0xFFEBC879)),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          Container(
            height: 52,
            width: 52,
            decoration: const BoxDecoration(
              color: Color(0xFFFFF0D4),
              shape: BoxShape.circle,
            ),
            child: Center(
              child: Image.asset(
                pattern.iconAsset,
                width: 30,
                height: 30,
                fit: BoxFit.contain,
                errorBuilder: (_, _, _) => const Icon(
                  Icons.access_time_outlined,
                  size: 30,
                  color: Color(0xFF9B8548),
                ),
              ),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Tu mayor actividad de enfoque suele ser alrededor de las $hour:00',
                  style: _style(15, weight: FontWeight.w600),
                ),
                const SizedBox(height: 8),
                Text(
                  'Basado en $days ${days == 1 ? 'día registrado' : 'días registrados'}',
                  style: _style(10, color: _muted),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _chartCard(FocusHoursInsight insight) {
    final hours = insight.displayHours;
    final maxMinutes = insight.bestHourMinutes;
    return Container(
      key: const ValueKey('focus_pattern_chart'),
      constraints: const BoxConstraints(minHeight: 194),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(color: _border),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Concentración por horario',
            style: _style(12, weight: FontWeight.w500),
          ),
          const SizedBox(height: 4),
          Text(
            'Minutos de enfoque registrados según hora de inicio',
            style: _style(10, color: _muted),
          ),
          const SizedBox(height: 14),
          SizedBox(
            height: 136,
            child: Row(
              children: [
                SizedBox(
                  width: 28,
                  height: 111,
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '100%',
                        style: _style(7, color: const Color(0xFFA9B4C4)),
                      ),
                      Text(
                        '50%',
                        style: _style(7, color: const Color(0xFFA9B4C4)),
                      ),
                      Text(
                        '25%',
                        style: _style(7, color: const Color(0xFFA9B4C4)),
                      ),
                      Text(
                        '0%',
                        style: _style(7, color: const Color(0xFFA9B4C4)),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 2),
                Expanded(
                  child: Column(
                    children: [
                      SizedBox(
                        height: 112,
                        child: LayoutBuilder(
                          builder: (_, constraints) {
                            final barWidth = math.min(
                              34.0,
                              constraints.maxWidth / 7,
                            );
                            return Stack(
                              fit: StackFit.expand,
                              children: [
                                CustomPaint(painter: _FocusGridPainter()),
                                Row(
                                  crossAxisAlignment: CrossAxisAlignment.end,
                                  children: [
                                    for (
                                      var index = 0;
                                      index < hours.length;
                                      index++
                                    )
                                      Expanded(
                                        child: Align(
                                          alignment: Alignment.bottomCenter,
                                          child: _focusBar(
                                            width: barWidth,
                                            height:
                                                insight.minutesForHour(
                                                      hours[index],
                                                    ) ==
                                                    0
                                                ? 0
                                                : 112 *
                                                      insight.minutesForHour(
                                                        hours[index],
                                                      ) /
                                                      maxMinutes,
                                            highlighted:
                                                hours[index] ==
                                                insight.bestHour,
                                            index: index,
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              ],
                            );
                          },
                        ),
                      ),
                      const SizedBox(height: 5),
                      SizedBox(
                        height: 18,
                        child: Row(
                          children: [
                            for (final hour in hours)
                              Expanded(
                                child: Text(
                                  hour.toString().padLeft(2, '0'),
                                  textAlign: TextAlign.center,
                                  style: _style(9, color: _muted),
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
          ),
        ],
      ),
    );
  }

  Widget _focusBar({
    required double width,
    required double height,
    required bool highlighted,
    required int index,
  }) {
    const shades = [
      Color(0xFFE7F0FC),
      Color(0xFFCFE1FA),
      Color(0xFF5F92DA),
      Color(0xFF87B8FF),
      Color(0xFFE7F0FC),
    ];
    return Container(
      key: ValueKey('focus_pattern_bar_$index'),
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: highlighted ? const Color(0xFF5F92DA) : shades[index],
        borderRadius: const BorderRadius.vertical(top: Radius.circular(10)),
      ),
    );
  }

  Widget _explanationCard({
    required Key key,
    required String title,
    required String description,
    required String image,
    required double imageWidth,
    required double imageHeight,
    required Color background,
    required Color iconColor,
  }) {
    return Container(
      key: key,
      constraints: const BoxConstraints(minHeight: 78),
      padding: const EdgeInsets.fromLTRB(13, 13, 12, 13),
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(color: _border),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: background,
              shape: BoxShape.circle,
            ),
            child: Center(
              child: Image.asset(
                image,
                width: imageWidth,
                height: imageHeight,
                fit: BoxFit.contain,
                color: iconColor,
                colorBlendMode: BlendMode.srcIn,
                errorBuilder: (_, _, _) =>
                    Icon(Icons.spa_outlined, size: 24, color: iconColor),
              ),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: _style(13, weight: FontWeight.w600)),
                const SizedBox(height: 4),
                Text(description, style: _style(10, color: _muted)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _note() {
    return Container(
      key: const ValueKey('focus_pattern_note'),
      constraints: const BoxConstraints(minHeight: 45),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: const Color(0xFFEEE9FF),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          Container(
            width: 28,
            height: 28,
            decoration: const BoxDecoration(
              color: Colors.white,
              shape: BoxShape.circle,
            ),
            child: Center(
              child: Image.asset(
                'assets/icons/features/info.png',
                width: 20,
                height: 19,
                fit: BoxFit.contain,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'Esto es una tendencia, no una regla.',
              style: _style(10),
            ),
          ),
        ],
      ),
    );
  }

  Widget _empty() {
    return Container(
      key: const ValueKey('focus_pattern_empty'),
      padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 32),
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(color: _border),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Text(
        'Aún no hay registros suficientes para identificar tu horario de mayor foco.',
        textAlign: TextAlign.center,
        style: _style(12, color: _muted),
      ),
    );
  }
}

/// Agregado a partir de registros diarios; no se suponen sesiones completadas.
class FocusHoursInsight {
  const FocusHoursInsight._({
    required this.bestHour,
    required this.bestHourMinutes,
    required this.minutesByHour,
    required this.daysWithFocus,
  });

  final int bestHour;
  final int bestHourMinutes;
  final Map<int, int> minutesByHour;
  final int daysWithFocus;

  static FocusHoursInsight? fromRecords(List<WellbeingRecord> records) {
    final daily = records.where((record) => record.recordedAt == null).toList();
    final source = daily.isNotEmpty ? daily : records;
    final valid = source.where((record) {
      final hour = record.focusStartHour;
      return hour != null &&
          hour >= 0 &&
          hour <= 23 &&
          (record.focusMinutes ?? 0) > 0;
    }).toList();
    if (valid.length < 4) return null;

    final minutes = <int, int>{};
    for (final record in valid) {
      final hour = record.focusStartHour!;
      minutes.update(
        hour,
        (total) => total + record.focusMinutes!,
        ifAbsent: () => record.focusMinutes!,
      );
    }
    final ranking = minutes.entries.toList()
      ..sort((a, b) {
        final byMinutes = b.value.compareTo(a.value);
        return byMinutes == 0 ? a.key.compareTo(b.key) : byMinutes;
      });
    final days = valid
        .map(
          (record) =>
              DateTime(record.day.year, record.day.month, record.day.day),
        )
        .toSet()
        .length;
    return FocusHoursInsight._(
      bestHour: ranking.first.key,
      bestHourMinutes: ranking.first.value,
      minutesByHour: Map.unmodifiable(minutes),
      daysWithFocus: days,
    );
  }

  List<int> get displayHours {
    final start = math.max(0, math.min(19, bestHour - 2));
    return List.generate(5, (index) => start + index);
  }

  int minutesForHour(int hour) => minutesByHour[hour] ?? 0;
}

class _FocusGridPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = const Color(0xFFDCE5F1)
      ..strokeWidth = 1;
    for (final fraction in [0.0, .5, .75, 1.0]) {
      final y = size.height * fraction;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), paint);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/theme/eunora_typography.dart';
import 'focus_ring_painter.dart';

const _ink = Color(0xFF102A31);
const _green = Color(0xFF176B66);
const _secondary = Color(0xFF667980);

TextStyle _style(double size, FontWeight weight, {Color color = _ink}) =>
    EunoraTypography.bodyStyle.copyWith(
      fontSize: size,
      fontWeight: weight,
      color: color,
      height: 1.2,
    );

/// Contenido común de enfoque y descanso. El reloj se dimensiona a partir
/// de la altura de la pantalla, no de la cantidad de tareas ni del estado de red.
/// El objetivo y la lista forman un solo bloque de altura natural al pie.
class FocusSessionContent extends StatelessWidget {
  const FocusSessionContent({
    super.key,
    required this.title,
    required this.backLabel,
    required this.onBack,
    required this.message,
    required this.clockLabel,
    required this.clockValue,
    required this.fraction,
    required this.activity,
    this.expandedTasks,
    this.statusMessage,
  });

  final String title;
  final String backLabel;
  final VoidCallback onBack;
  final String? message;
  final String clockLabel;
  final String clockValue;
  final double fraction;
  final Widget activity;
  final Widget? expandedTasks;
  final String? statusMessage;

  @override
  Widget build(BuildContext context) {
    final personalMessage = message?.trim();
    final largeText = MediaQuery.textScalerOf(context).scale(16) > 20;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
      child: LayoutBuilder(
        builder: (context, constraints) {
          // En pantallas estrechas, reservar espacio para el estado en pausa
          // y los controles de descanso, sin reducir la tipografía. El reloj
          // depende del ancho, no de la altura: los insets de Android cambian
          // al abrir notificaciones o la navegación del sistema.
          final compact = constraints.maxWidth <= 300;
          final diameter = math.min(
            260.0,
            math.max(190.0, constraints.maxWidth - (compact ? 24 : 32)),
          );
          return Column(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.start,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Semantics(
                        label: backLabel,
                        button: true,
                        child: Material(
                          color: Colors.transparent,
                          child: InkWell(
                            borderRadius: BorderRadius.circular(24),
                            onTap: onBack,
                            child: SizedBox(
                              width: 48,
                              height: 48,
                              child: Center(
                                child: Image.asset(
                                  'assets/icons/actions/back.png',
                                  width: 22,
                                  height: 22,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                      Expanded(
                        child: Text(
                          title,
                          textAlign: TextAlign.center,
                          style: _style(18, FontWeight.w600),
                        ),
                      ),
                      const SizedBox(width: 48),
                    ],
                  ),
                  ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 72),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: personalMessage == null || personalMessage.isEmpty
                          ? const SizedBox.shrink()
                          : Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  'Mi mensaje',
                                  style: _style(
                                    12,
                                    FontWeight.w500,
                                    color: _green,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Tooltip(
                                  message: personalMessage,
                                  child: Text(
                                    '“$personalMessage”',
                                    textAlign: TextAlign.center,
                                    maxLines: largeText ? null : 2,
                                    overflow: largeText
                                        ? TextOverflow.visible
                                        : TextOverflow.ellipsis,
                                    style: _style(15, FontWeight.w600),
                                  ),
                                ),
                              ],
                            ),
                    ),
                  ),
                ],
              ),
              Padding(
                padding: EdgeInsets.symmetric(vertical: compact ? 2 : 8),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _SessionClock(
                      label: clockLabel,
                      value: clockValue,
                      fraction: fraction,
                      diameter: diameter,
                    ),
                    // Reservamos una línea de estado también durante la marcha,
                    // para que Pausar/Reanudar no redimensionen el reloj.
                    const SizedBox(height: 12),
                    Text(
                      statusMessage ?? ' ',
                      textAlign: TextAlign.center,
                      style: _style(14, FontWeight.w500),
                    ),
                  ],
                ),
              ),
              Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: EdgeInsets.fromLTRB(
                      8,
                      compact ? 2 : 12,
                      8,
                      compact ? 2 : 8,
                    ),
                    child: activity,
                  ),
                  if (expandedTasks != null) ...[
                    const SizedBox(height: 4),
                    expandedTasks!,
                  ],
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}

class _SessionClock extends StatelessWidget {
  const _SessionClock({
    required this.label,
    required this.value,
    required this.fraction,
    required this.diameter,
  });

  final String label;
  final String value;
  final double fraction;
  final double diameter;

  @override
  Widget build(BuildContext context) {
    final scale = MediaQuery.textScalerOf(context).scale(32) / 32;
    final minDiameter = math.max(116.0, 116 * scale);
    return Stack(
      alignment: Alignment.center,
      children: [
        SizedBox.square(
          key: const ValueKey('focus_session_ring'),
          dimension: diameter,
          child: diameter >= minDiameter
              ? CustomPaint(painter: FocusRingPainter(fraction: fraction))
              : null,
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                label,
                textAlign: TextAlign.center,
                style: _style(12, FontWeight.w400, color: _secondary),
              ),
              Text(
                value,
                key: const ValueKey('focus_session_clock'),
                textAlign: TextAlign.center,
                style: _style(32, FontWeight.w700),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Acciones persistentes sobre el área segura inferior. Las dos acciones
/// principales tienen la misma altura y pueden crecer con la letra del sistema.
class FocusSessionControls extends StatelessWidget {
  const FocusSessionControls({
    super.key,
    required this.pauseLabel,
    required this.onPause,
    required this.finishLabel,
    required this.onFinish,
    this.pauseKey,
    this.finishKey,
    this.onSkip,
    this.skipEnabled = true,
    this.skipLabel = 'Saltar descanso',
  });

  final String pauseLabel;
  final VoidCallback? onPause;
  final String finishLabel;
  final VoidCallback onFinish;
  final Key? pauseKey;
  final Key? finishKey;
  final VoidCallback? onSkip;
  final bool skipEnabled;
  final String skipLabel;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (onSkip != null)
          TextButton(
            key: const ValueKey('break_skip'),
            onPressed: skipEnabled ? onSkip : null,
            style: TextButton.styleFrom(
              foregroundColor: _green,
              minimumSize: const Size(48, 48),
            ),
            child: Text(
              skipLabel,
              textAlign: TextAlign.center,
              style: _style(
                14,
                FontWeight.w600,
                color: _green,
              ).copyWith(decoration: TextDecoration.underline),
            ),
          ),
        if (onSkip != null) const SizedBox(height: 8),
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: _action(
                  key: pauseKey,
                  label: pauseLabel,
                  onTap: onPause,
                  primary: false,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _action(
                  key: finishKey,
                  label: finishLabel,
                  onTap: onFinish,
                  primary: true,
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );

  Widget _action({
    Key? key,
    required String label,
    required VoidCallback? onTap,
    required bool primary,
  }) => Material(
    color: primary ? _green : Colors.white,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(16),
      side: const BorderSide(color: _green),
    ),
    child: InkWell(
      key: key,
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
          child: Center(
            child: Text(
              label,
              textAlign: TextAlign.center,
              style: _style(
                14,
                FontWeight.w600,
                color: primary ? Colors.white : _green,
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

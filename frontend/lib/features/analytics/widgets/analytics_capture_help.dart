import 'package:flutter/material.dart';

import '../../../core/theme/eunora_typography.dart';
import '../../../core/usage/usage_capture_controller.dart';

String captureSummary(UsageCaptureController? controller) {
  if (controller == null) {
    return 'Eunora todavía no pudo comprobar la captura de uso en este dispositivo.';
  }
  final state = controller.snapshot;
  return switch (state['permission']) {
    'denied' =>
      'Falta el permiso de uso de Android. Puedes activarlo desde Perfil.',
    'unsupported' => 'Esta función está disponible solo en Android.',
    'locked' => 'Desbloquea el teléfono para confirmar el acceso de uso.',
    'granted' => switch (state['state']) {
      'consent_required' => 'Falta autorizar el uso de apps desde Perfil.',
      'paused' =>
        'Captura pausada. Revisa su estado en Perfil > Datos y privacidad.',
      'capturing' =>
        state['capture_context'] == 'general_usage_v1'
            ? 'Eunora está observando tu uso cotidiano de apps cuando el sistema lo permite.'
            : 'Eunora está observando el uso de apps durante tus bloques de Enfoque.',
      'no_active_focus'
          when state['general_authorized'] == true &&
              state['general_available'] == false =>
        'El uso cotidiano está autorizado, pero el servidor aún no lo tiene habilitado. Puedes registrar uso durante Enfoque.',
      'no_active_focus' =>
        state['general_authorized'] == true
            ? 'La observación de uso cotidiano depende de Android, de la autorización dada y de que existan periodos medidos.'
            : 'Tu autorización anterior solo cubre Enfoque. Actualízala en Estadísticas de uso, desde Perfil.',
      'starting' => 'Eunora está preparando la observación del uso de apps.',
      'notification_required' => 'Activa las notificaciones para ayudar a que Android mantenga la observación de uso.',
      'confirmation_required' => 'Eunora está comprobando automáticamente tu autorización. El registro continúa cuando pueda verificarla.',
      'session_required' || 'profile_changed' =>
        'Necesitamos confirmar tu sesión antes de seguir registrando uso.',
      'unavailable' ||
      'storage_or_platform_error' ||
      'service_stopped' ||
      'clock_changed' ||
      'background_unavailable' => 'Por ahora no pudimos mantener la observación del uso. Eso no significa que tu tiempo sea cero.',
      _ => 'Los tiempos reflejan solo lo que Eunora pudo observar y confirmar.',
    },
    _ => 'Los tiempos reflejan solo lo que Eunora pudo observar y confirmar.',
  };
}

Future<void> showAnalyticsCaptureHelp(
  BuildContext context,
  UsageCaptureController? controller, {
  bool isDemo = false,
  bool canRefresh = true,
}) async {
  final upload = controller?.uploader?.snapshot;
  final pending =
      (upload?['pending'] as int? ?? 0) > 0 ||
      (upload?['buffered_windows'] as int? ?? 0) > 0;
  await showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('¿Cómo se observan estos tiempos?'),
      content: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (isDemo) ...[
              const Text(
                'Esta vista muestra datos de ejemplo, no tu uso real.',
              ),
              const SizedBox(height: 12),
            ],
            const Text(
              'Uso de apps: tiempo observado y confirmado por Eunora. '
              'No equivale necesariamente al tiempo total de pantalla del teléfono.',
            ),
            const SizedBox(height: 12),
            const Text(
              'Tiempo recreativo: solo incluye las categorías Redes sociales, '
              'Videos y Entretenimiento. Las demás categorías quedan fuera. '
              'Si no se puede confirmar el desglose, se muestra «Sin datos».',
            ),
            const SizedBox(height: 12),
            const Text(
              'Tiempo de enfoque: tiempo efectivo de trabajo registrado en tus '
              'sesiones, sin contar las pausas ni los descansos. No mide tu concentración.',
            ),
            const SizedBox(height: 12),
            const Text(
              'El uso cotidiano requiere el permiso de acceso de uso de Android, '
              'la autorización de Estadísticas de uso y que la función esté habilitada. '
              'Una autorización anterior puede limitarse a Enfoque. '
              'Puedes revisar estas opciones en Perfil.',
            ),
            const SizedBox(height: 12),
            const Text(
              'Sin datos significa que no hay información confirmada suficiente; '
              'no significa cero minutos.',
            ),
            if (canRefresh) ...[
              const SizedBox(height: 8),
              const Text('Desliza hacia abajo para actualizar.'),
            ],
            if (!isDemo) ...[
              const SizedBox(height: 12),
              Text(
                captureSummary(controller),
                style: EunoraTypography.secondaryStyle,
              ),
            ],
            if (pending) ...[
              const SizedBox(height: 8),
              const Text('Hay registros pendientes de actualización.'),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Entendido'),
        ),
      ],
    ),
  );
}

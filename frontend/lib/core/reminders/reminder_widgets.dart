import 'package:flutter/material.dart';

import 'local_reminders.dart';
import '../theme/eunora_tokens.dart';
import '../theme/eunora_typography.dart';

class ReminderControls extends StatelessWidget {
  const ReminderControls({
    super.key,
    required this.controller,
    required this.enabled,
  });
  final LocalReminders controller;
  final bool enabled;

  Future<void> _run(
    BuildContext context,
    Future<void> Function() action,
  ) async {
    try {
      await action();
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('No pudimos actualizar los avisos. Reintenta.'),
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: controller,
    builder: (context, _) {
      final granted = controller.status['permission'] == 'granted';
      final supported = controller.status['permission'] != 'unsupported';
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Card(
            color: EunoraTokens.purple50,
            elevation: 0,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(18),
              side: const BorderSide(color: EunoraTokens.purple300),
            ),
            child: ExpansionTile(
              title: Text(
                'Permisos y entrega de avisos',
                style: EunoraTypography.cardTitleStyle,
              ),
              subtitle: Text(
                granted
                    ? 'Permiso Android concedido'
                    : supported
                    ? 'Revisa el permiso de Android'
                    : 'Disponible en Android',
                style: EunoraTypography.captionStyle,
              ),
              children: [
                ListTile(
                  key: const Key('reminder-permission'),
                  title: Text(
                    granted
                        ? 'Permiso Android concedido'
                        : supported
                        ? 'Permiso Android pendiente o denegado'
                        : 'Avisos disponibles en Android',
                  ),
                  subtitle: const Text(
                    'El permiso del sistema y tu elección de recibir avisos son independientes. Los canales también pueden desactivarse desde Android.',
                  ),
                ),
                if (controller.status['channels'] is Map &&
                    (controller.status['channels'] as Map).values.contains(
                      false,
                    ))
                  const Text(
                    'Hay canales desactivados por Android. Revísalos en los ajustes del sistema para recibir esos avisos.',
                  ),
                if (supported) ...[
                  ListTile(
                    key: const Key('intervention-heads-up-status'),
                    title: const Text('Avisos emergentes de intervención'),
                    subtitle: Text(
                      controller.status['intervention_heads_up'] == true
                          ? 'El canal permite avisos emergentes. Android decide si muestra el banner según sus ajustes y No molestar.'
                          : 'Para mostrar el banner sobre otra app, habilita las notificaciones y los avisos emergentes en el canal de intervenciones de Android.',
                    ),
                  ),
                  TextButton(
                    key: const Key('intervention-heads-up-settings'),
                    onPressed: !enabled
                        ? null
                        : () => _run(
                            context,
                            controller.platform.openInterventionSettings,
                          ),
                    child: const Text('Configurar avisos emergentes'),
                  ),
                ],
                if (supported)
                  Wrap(
                    spacing: 8,
                    children: [
                      TextButton(
                        onPressed: !enabled
                            ? null
                            : () => _run(context, controller.requestPermission),
                        child: const Text('Solicitar permiso Android'),
                      ),
                      TextButton(
                        onPressed: !enabled
                            ? null
                            : () => _run(
                                context,
                                controller.platform.openSettings,
                              ),
                        child: const Text('Abrir ajustes Android'),
                      ),
                      TextButton(
                        onPressed: !enabled
                            ? null
                            : () => _run(context, controller.refresh),
                        child: const Text('Sincronizar avisos'),
                      ),
                    ],
                  ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          for (final entry in const {
            'agenda': 'Actividades de agenda',
            'habits': 'Hábitos con horario',
            'focus': 'Fin de enfoque y descanso',
            'interventions': 'Intervenciones recibidas',
            'postponed': 'Sugerencias pospuestas',
          }.entries)
            Card(
              margin: const EdgeInsets.only(bottom: 8),
              color: Colors.white,
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
                side: const BorderSide(color: EunoraTokens.border),
              ),
              child: SwitchListTile(
                key: Key('reminder-${entry.key}'),
                secondary: CircleAvatar(
                  backgroundColor: EunoraTokens.purple50,
                  child: Image.asset(
                    'assets/icons/${switch (entry.key) {
                      'agenda' => 'navigation/calendar',
                      'habits' => 'features/habit',
                      'focus' => 'features/clock',
                      'interventions' => 'features/intervention',
                      _ => 'features/notification',
                    }}.png',
                    width: 24,
                    height: 24,
                  ),
                ),
                title: Text(
                  entry.value,
                  style: EunoraTypography.bodyStyle.copyWith(
                    color: EunoraTokens.ink,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                activeThumbColor: EunoraTokens.brandPurple,
                activeTrackColor: EunoraTokens.brandPurpleSoft,
                value: controller.choices[entry.key] == true,
                onChanged: enabled && supported
                    ? (value) => _run(
                        context,
                        () => controller.saveChoices({
                          ...controller.choices,
                          entry.key: value,
                        }),
                      )
                    : null,
              ),
            ),
          DropdownButtonFormField<int>(
            key: ValueKey(
              'reminder-lead-${controller.choices['lead_minutes']}',
            ),
            isExpanded: true,
            initialValue: controller.choices['lead_minutes'] as int,
            decoration: const InputDecoration(
              labelText: 'Aviso antes de la actividad',
              filled: true,
              fillColor: Colors.white,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.all(Radius.circular(16)),
              ),
            ),
            items: [
              for (final minutes in [0, 5, 10, 15, 30, 60])
                DropdownMenuItem(
                  value: minutes,
                  child: Text(
                    minutes == 0 ? 'Al comenzar' : '$minutes minutos antes',
                  ),
                ),
            ],
            onChanged: enabled && supported
                ? (value) => _run(
                    context,
                    () => controller.saveChoices({
                      ...controller.choices,
                      'lead_minutes': value,
                    }),
                  )
                : null,
          ),
          if (controller.error != null)
            Text(controller.error!, key: const Key('reminder-error')),
          const SizedBox(height: 12),
          ExpansionTile(
            title: Text(
              'Sobre los recordatorios',
              style: EunoraTypography.captionStyle,
            ),
            children: [
              const Text(
                'Android puede retrasar los avisos. Se programan hasta 180 ocurrencias de las próximas 24 horas y se renuevan al abrir o sincronizar. No se recuperan avisos atrasados más de una hora.',
              ),
              const SizedBox(height: 8),
              const Text(
                'Las intervenciones nuevas se conocen al sincronizar, cada minuto con Eunora visible. Sin push ni ejecución en segundo plano no hay entrega inmediata. El silencio se configura en Intervenciones y sugerencias. No molestar se administra desde Android.',
              ),
            ],
          ),
        ],
      );
    },
  );
}

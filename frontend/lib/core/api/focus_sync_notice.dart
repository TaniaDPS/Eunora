import 'package:flutter/material.dart';

import 'api_focus_sessions.dart';

class FocusSyncNotice extends StatelessWidget {
  const FocusSyncNotice({super.key, required this.sessions});
  final ApiFocusSessions sessions;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: sessions,
    builder: (context, _) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (!sessions.timingKnown)
            Text(
              sessions.startConfirmed
                  ? 'Esta sesión anterior no tiene una duración efectiva conocida.'
                  : 'Inicio pendiente de confirmar. Sincroniza para comenzar el conteo.',
            ),
          if (sessions.error != null || sessions.pending)
            Text(sessions.error ?? 'Pendiente de sincronizar.'),
          if (sessions.busy) const LinearProgressIndicator(),
          if (!sessions.busy && (sessions.error != null || sessions.pending))
            TextButton(
              onPressed: () async {
                try {
                  await sessions.retry();
                } catch (_) {
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text(
                          'No pudimos recuperar la sesión. Reintenta.',
                        ),
                      ),
                    );
                  }
                }
              },
              child: const Text('Reintentar sincronización'),
            ),
          if (!sessions.busy &&
              (sessions.blocked ||
                  (!sessions.startConfirmed && sessions.pending)))
            TextButton(
              onPressed: () async {
                if (!sessions.startConfirmed) {
                  try {
                    await sessions.recoverServerState();
                    if (context.mounted && sessions.startConfirmed) {
                      Navigator.of(context).popUntil((route) => route.isFirst);
                    }
                  } catch (_) {
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text(
                            'No pudimos comprobar el inicio. Conservamos la operación.',
                          ),
                        ),
                      );
                    }
                  }
                  return;
                }
                final confirmed = await showDialog<bool>(
                  context: context,
                  builder: (c) => AlertDialog(
                    title: const Text('¿Recuperar el estado confirmado?'),
                    content: const Text(
                      'Se descartarán los cambios de foco pendientes de este dispositivo y se recuperará el estado del servidor. Los datos confirmados se conservan.',
                    ),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(c, false),
                        child: const Text('Cancelar'),
                      ),
                      FilledButton(
                        onPressed: () => Navigator.pop(c, true),
                        child: const Text('Recuperar'),
                      ),
                    ],
                  ),
                );
                if (confirmed != true) return;
                try {
                  await sessions.recoverServerState();
                  if (context.mounted) {
                    Navigator.of(context).popUntil((route) => route.isFirst);
                  }
                } catch (_) {
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text(
                          'No pudimos recuperar el estado. Conservamos los cambios pendientes.',
                        ),
                      ),
                    );
                  }
                }
              },
              child: Text(
                sessions.startConfirmed
                    ? 'Recuperar estado del servidor'
                    : 'Comprobar inicio en el servidor',
              ),
            ),
          if (sessions.canDiscardStart && !sessions.busy)
            TextButton(
              onPressed: () async {
                final confirmed = await showDialog<bool>(
                  context: context,
                  builder: (c) => AlertDialog(
                    title: const Text('¿Descartar este inicio rechazado?'),
                    content: const Text(
                      'Volveremos a comprobar que la sesión no existe. Solo se eliminará este inicio pendiente del dispositivo.',
                    ),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(c, false),
                        child: const Text('Cancelar'),
                      ),
                      FilledButton(
                        onPressed: () => Navigator.pop(c, true),
                        child: const Text('Descartar inicio'),
                      ),
                    ],
                  ),
                );
                if (confirmed != true) return;
                try {
                  await sessions.discardRejectedStart();
                  if (context.mounted) {
                    Navigator.of(context).popUntil((route) => route.isFirst);
                  }
                } catch (_) {
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text(
                          'No pudimos confirmar el descarte. Conservamos el inicio.',
                        ),
                      ),
                    );
                  }
                }
              },
              child: const Text('Descartar inicio rechazado'),
            ),
        ],
      ),
    ),
  );
}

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
          if (sessions.notificationDenied && !sessions.ended)
            const Text(
              'Activa las notificaciones de Eunora en Android para ver el temporizador fuera de la app.',
            ),
          if (sessions.interrupted)
            const Text(
              'Android interrumpió la sesión. El tiempo registrado se conservó. Reanuda para continuar.',
            ),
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
                          'No pudimos sincronizar los datos. Reintenta.',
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
                    title: const Text(
                      '¿Resolver el conflicto de sincronización?',
                    ),
                    content: const Text(
                      'Se descartarán los cambios de foco pendientes de este dispositivo y se conservarán los datos confirmados por el servidor.',
                    ),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(c, false),
                        child: const Text('Cancelar'),
                      ),
                      FilledButton(
                        onPressed: () => Navigator.pop(c, true),
                        child: const Text('Resolver conflicto'),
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
                          'No pudimos resolver el conflicto. Conservamos los cambios pendientes.',
                        ),
                      ),
                    );
                  }
                }
              },
              child: Text(
                sessions.startConfirmed
                    ? 'Resolver conflicto de sincronización'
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
                if (!context.mounted) return;
                final navigator = Navigator.of(context);
                final route = ModalRoute.of(context);
                try {
                  await sessions.discardRejectedStart();
                  // The notice may disappear when its journal is cleared.
                  // Use the route captured before the write, not its old context.
                  if (navigator.mounted &&
                      route?.isCurrent == true &&
                      !sessions.exists &&
                      navigator.canPop()) {
                    navigator.pop();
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

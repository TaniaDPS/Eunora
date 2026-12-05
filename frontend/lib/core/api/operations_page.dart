import 'package:flutter/material.dart';

import '../../features/profile/profile.dart' show EunoraProfileSubpage;

import 'api_client.dart';

class OperationsPage extends StatefulWidget {
  const OperationsPage({super.key, required this.operations});
  final DurableOperations operations;
  @override
  State<OperationsPage> createState() => _OperationsPageState();
}

class _OperationsPageState extends State<OperationsPage> {
  String? _error;
  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      await widget.operations.reload();
    } catch (_) {
      if (mounted) {
        setState(
          () => _error = 'Recupera tu sesión para consultar sus pendientes.',
        );
      }
    }
  }

  Future<void> _retry(String? id) async {
    try {
      await widget.operations.retryAll(id: id);
    } catch (_) {
      if (mounted) {
        setState(
          () => _error = 'No pudimos sincronizar. Conservamos las operaciones.',
        );
      }
    }
  }

  Future<void> _discard(String id) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('¿Cancelar los próximos intentos?'),
        content: const Text(
          'Esto detiene los envíos de esta operación. Los cambios que el servidor ya haya aplicado no se deshacen. Revisa el recurso antes de editarlo de nuevo.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Volver'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Cancelar intentos'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      try {
        await widget.operations.discard(id);
      } catch (_) {
        if (mounted) {
          setState(() => _error = 'No pudimos cancelar los intentos.');
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) => EunoraProfileSubpage(
    title: 'Sincronización',
    subtitle: 'Tus cambios, conservados hasta confirmarlos.',
    child: ListenableBuilder(
      listenable: widget.operations,
      builder: (context, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_error != null) Text(_error!),
          if (widget.operations.stopped)
            const Text('Los envíos de este perfil están detenidos.'),
          const Text(
            'Una operación pendiente no significa que esté guardada en el servidor. Los conflictos requieren revisar el estado actual.',
          ),
          TextButton(
            onPressed: widget.operations.busy || widget.operations.stopped
                ? null
                : () => _retry(null),
            child: const Text('Sincronizar pendientes'),
          ),
          for (final row in widget.operations.entries.reversed)
            ListTile(
              title: Text(_label(row['kind'] as String)),
              subtitle: Text(
                '${_entryState(row)}${row['http_status'] == null ? '' : ' · HTTP ${row['http_status']}'}',
              ),
              trailing: ['confirmed', 'cancelled'].contains(row['state'])
                  ? null
                  : Wrap(
                      children: [
                        IconButton(
                          tooltip: 'Reintentar la misma operación',
                          onPressed:
                              widget.operations.busy ||
                                  widget.operations.stopped
                              ? null
                              : () => _retry(row['id'] as String),
                          icon: const Icon(Icons.sync),
                        ),
                        IconButton(
                          tooltip: 'Cancelar futuros intentos',
                          onPressed: widget.operations.busy
                              ? null
                              : () => _discard(row['id'] as String),
                          icon: const Icon(Icons.close),
                        ),
                      ],
                    ),
            ),
          if (widget.operations.entries.isEmpty)
            const Text('No hay operaciones pendientes.'),
        ],
      ),
    ),
  );
  String _entryState(Json row) {
    if (row['state'] == 'cancelled' && row['http_status'] == 422) {
      if (row['error_code'] == 'habit_future_date') {
        return 'Rechazada: fecha futura';
      }
      if (row['error_code'] == 'habit_completion_invalid') {
        return 'Rechazada: cumplimiento no válido';
      }
    }
    return _state(row['state'] as String);
  }

  String _label(String kind) => switch (kind.split('.').first) {
    'goal' => 'Objetivo',
    'task' => 'Tarea',
    'habit' => 'Hábito',
    'agenda' => 'Agenda',
    'message' => 'Mensaje personal',
    'intention' => 'Intención',
    'consent' => 'Consentimiento',
    'settings' => 'Ajustes',
    _ => 'Operación',
  };
  String _state(String state) => switch (state) {
    'confirmed' => 'Confirmada',
    'cancelled' => 'Intentos cancelados',
    'sending' => 'Enviando',
    'blocked' => 'Requiere revisión',
    'auth' => 'Sesión pendiente de recuperación',
    _ => 'Pendiente de confirmación',
  };
}

class OperationStatus extends StatelessWidget {
  const OperationStatus({super.key, required this.operations});
  final DurableOperations operations;
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: operations,
    builder: (context, _) {
      final count = operations.entries
          .where((e) => !['confirmed', 'cancelled'].contains(e['state']))
          .length;
      if (count == 0) return const SizedBox.shrink();
      return SafeArea(
        child: Material(
          elevation: 4,
          borderRadius: BorderRadius.circular(12),
          child: ListTile(
            title: Text('$count operaciones pendientes'),
            trailing: const Icon(Icons.sync),
            onTap: () => Navigator.of(context).push<void>(
              MaterialPageRoute(
                builder: (_) => OperationsPage(operations: operations),
              ),
            ),
          ),
        ),
      );
    },
  );
}

import 'package:flutter/material.dart';

import '../../../core/api/api_agenda_store.dart';
import '../../../core/api/api_client.dart';
import '../../../core/api/local_content.dart';
import '../../../core/config/app_config.dart';
import '../domain/agenda_item.dart';
import '../widgets/agenda_shared_widgets.dart';

/// Select actual server resources, review a signed proposal, then apply it.
class EunoraAgendaServerReplanPage extends StatefulWidget {
  const EunoraAgendaServerReplanPage({
    super.key,
    required this.store,
    required this.day,
  });
  final ApiAgendaStore store;
  final DateTime day;

  @override
  State<EunoraAgendaServerReplanPage> createState() => _ServerReplanState();
}

class _ServerReplanState extends State<EunoraAgendaServerReplanPage> {
  String _zone = AppConfig.timeZone;
  TimeOfDay _start = const TimeOfDay(hour: 8, minute: 0);
  TimeOfDay _end = const TimeOfDay(hour: 20, minute: 0);
  final _selected = <String>{};
  final _preferred = <String, TimeOfDay>{};
  final _habitEnds = <String, TimeOfDay>{};
  Json? _conflicts;
  List<Json> _proposals = [];
  int _choice = 0;
  bool _busy = true;
  bool _pending = false;
  String? _error;

  List<AgendaItem> get _items => widget.store.items
      .where((item) => DateUtils.isSameDay(item.scheduledDate, widget.day))
      .toList();
  List<AgendaItem> get _inZone => _items
      .where((item) => item.timeZone == _zone && item.time != null)
      .toList();
  List<String> get _zones => {
    AppConfig.timeZone,
    ..._items.map((item) => item.timeZone).whereType<String>(),
  }.toList();
  String _title(String id) =>
      _items
          .where((item) => item.id == id || item.habitId == id)
          .firstOrNull
          ?.title ??
      'Elemento no disponible';
  String _time(Object? value) => value?.toString() ?? 'Sin horario';

  @override
  void initState() {
    super.initState();
    _initialize();
  }

  Future<void> _initialize() async {
    await _run(() async {
      final pending = await widget.store.pendingApplication();
      _pending = pending.isNotEmpty;
      if (_pending) {
        _proposals = [pending['proposal'] as Json];
        _zone = (_proposals.first['context'] as Json)['time_zone'] as String;
      } else {
        await widget.store.loadDay(widget.day);
        _conflicts = await widget.store.conflicts(widget.day, _zone);
      }
    });
  }

  Future<void> _run(Future<void> Function() action) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
    } catch (error) {
      if (mounted) {
        setState(
          () => _error = error is ApiException && error.status == 422
              ? 'Revisa fecha, zona y horarios. Las horas inexistentes, ambiguas o que cruzan un cambio de hora no se admiten.'
              : '$error',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pick(TimeOfDay current, void Function(TimeOfDay) save) async {
    if (_busy || _pending) return;
    final value = await showTimePicker(context: context, initialTime: current);
    if (value != null && mounted) {
      setState(() {
        save(value);
        _proposals = [];
      });
    }
  }

  Future<void> _preview() => _run(() async {
    if (_selected.isEmpty || _selected.length > 25) {
      throw const ApiException(null, 'Selecciona entre una y 25 actividades.');
    }
    final result = await widget.store.preview({
      'date': localDate(widget.day),
      'time_zone': _zone,
      'movable_item_ids': _selected.toList(),
      'window_start': ApiAgendaStore.timeValue(_start),
      'window_end': ApiAgendaStore.timeValue(_end),
      'preferred_starts': [
        for (final id in _selected)
          if (_preferred[id] != null)
            {
              'agenda_item_id': id,
              'start_time': ApiAgendaStore.timeValue(_preferred[id]!),
            },
      ],
      'habit_blocks': [
        for (final entry in _habitEnds.entries)
          {
            'habit_id': entry.key,
            'end_time': ApiAgendaStore.timeValue(entry.value),
          },
      ],
    });
    _conflicts = result;
    _proposals = (result['proposals'] as List).cast<Json>();
    _choice = 0;
    if (_proposals.isEmpty) {
      _error = switch (result['reason']) {
        'habit_duration_required' => 'Indica a qué hora termina cada hábito programado; no asumiremos su duración.',
        'fixed_conflicts' =>
          'Hay actividades fijas que se cruzan. Revisa cuáles permites mover.',
        _ => 'No cabe todo en esta ventana. Amplía el horario o cambia la selección.',
      };
    }
  });

  Future<void> _apply() => _run(() async {
    try {
      if (_pending) {
        await widget.store.recoverApplication();
      } else {
        await widget.store.applyProposal(_proposals[_choice]);
      }
      if (mounted) Navigator.pop(context);
    } on ApiException catch (error) {
      final pending = await widget.store.pendingApplication();
      _pending = pending.isNotEmpty;
      if (_pending) {
        _proposals = [pending['proposal'] as Json];
        _choice = 0;
      }
      if (!_pending) {
        _proposals = [];
        if (error.status == 409 || error.status == 404) {
          _selected.clear();
          _preferred.clear();
          _conflicts = null;
          await widget.store.loadDay(widget.day);
          _conflicts = await widget.store.conflicts(widget.day, _zone);
          throw const ApiException(
            409,
            'La propuesta venció o cambió la agenda. Revisa la selección y solicita otra propuesta.',
          );
        }
      }
      rethrow;
    }
  });

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: AgendaBackground(
        child: Column(
          children: [
            const AgendaHeader(
              title: 'Reorganizar mi día',
              subtitle: 'Elige qué se puede mover y confirma los horarios.',
            ),
            if (_busy) const LinearProgressIndicator(),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text('${localDate(widget.day)} · $_zone'),
                    if (_pending)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 12),
                        child: Text(
                          'Hay una aplicación pendiente de confirmar. Recupera su resultado antes de hacer otra propuesta.',
                        ),
                      ),
                    if (!_pending) ...[
                      DropdownButtonFormField<String>(
                        key: ValueKey('replan_zone_$_zone'),
                        initialValue: _zone,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Zona horaria',
                        ),
                        items: [
                          for (final zone in _zones)
                            DropdownMenuItem(value: zone, child: Text(zone)),
                        ],
                        onChanged: _busy
                            ? null
                            : (zone) {
                                if (zone == null) return;
                                setState(() {
                                  _zone = zone;
                                  _selected.clear();
                                  _preferred.clear();
                                  _habitEnds.clear();
                                  _proposals = [];
                                });
                                _initialize();
                              },
                      ),
                      ListTile(
                        title: const Text('Inicio de la ventana'),
                        trailing: Text(_start.format(context)),
                        onTap: () => _pick(_start, (value) => _start = value),
                      ),
                      ListTile(
                        title: const Text('Fin de la ventana'),
                        trailing: Text(_end.format(context)),
                        onTap: () => _pick(_end, (value) => _end = value),
                      ),
                      const Text(
                        'Solo se moverán las actividades seleccionadas. El servidor comprueba que todavía no hayan comenzado.',
                      ),
                      for (final item in _inZone.where(
                        (item) =>
                            item.source != AgendaSource.habit &&
                            !item.completed,
                      )) ...[
                        CheckboxListTile(
                          key: ValueKey('replan_move_${item.id}'),
                          contentPadding: EdgeInsets.zero,
                          title: Text(item.title),
                          subtitle: Text(
                            '${_time(item.startTimeValue)}–${_time(item.endTimeValue)}',
                          ),
                          value: _selected.contains(item.id),
                          onChanged: _busy
                              ? null
                              : (selected) => setState(() {
                                  if (selected == true) {
                                    _selected.add(item.id);
                                  } else {
                                    _selected.remove(item.id);
                                    _preferred.remove(item.id);
                                  }
                                  _proposals = [];
                                }),
                        ),
                        if (_selected.contains(item.id))
                          ListTile(
                            title: Text(
                              _preferred[item.id] == null
                                  ? 'Buscar horario disponible'
                                  : 'Hora elegida: ${_preferred[item.id]!.format(context)}',
                            ),
                            trailing: _preferred[item.id] == null
                                ? const Icon(Icons.schedule)
                                : IconButton(
                                    tooltip: 'Volver a horario automático',
                                    icon: const Icon(Icons.clear),
                                    onPressed: _busy
                                        ? null
                                        : () => setState(() {
                                            _preferred.remove(item.id);
                                            _proposals = [];
                                          }),
                                  ),
                            onTap: () => _pick(
                              _preferred[item.id] ?? item.time!,
                              (value) => _preferred[item.id] = value,
                            ),
                          ),
                      ],
                      for (final item in _inZone.where(
                        (item) => item.source == AgendaSource.habit,
                      ))
                        ListTile(
                          key: ValueKey('replan_habit_${item.habitId}'),
                          title: Text(item.title),
                          subtitle: Text(
                            'Empieza ${_time(item.startTimeValue)} · Fin: ${_habitEnds[item.habitId]?.format(context) ?? 'Por indicar'}',
                          ),
                          onTap: () => _pick(
                            item.time!,
                            (value) => _habitEnds[item.habitId!] = value,
                          ),
                        ),
                      if (_conflicts != null) ...[
                        Text(
                          '${(_conflicts!['conflicts'] as List).length} cruces detectados',
                        ),
                        for (final conflict
                            in (_conflicts!['conflicts'] as List).cast<Json>())
                          Text(
                            '${_title(conflict['first_id'] as String)} / ${_title(conflict['second_id'] as String)} · ${_time(conflict['start_time'])}–${_time(conflict['end_time'])}',
                          ),
                        if ((_conflicts!['unresolved_habit_ids'] as List)
                            .isNotEmpty)
                          const Text(
                            'Los hábitos necesitan una hora de fin para comprobar sus cruces.',
                          ),
                      ],
                      const SizedBox(height: 12),
                      FilledButton(
                        key: const ValueKey('replan_preview'),
                        onPressed: _busy || _conflicts == null
                            ? null
                            : _preview,
                        child: const Text('Ver propuestas'),
                      ),
                      if (_conflicts == null && !_busy)
                        TextButton(
                          onPressed: _initialize,
                          child: const Text('Reintentar consulta'),
                        ),
                    ],
                    if (_error != null)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        child: Text(
                          _error!,
                          key: const ValueKey('replan_error'),
                          style: const TextStyle(color: Colors.red),
                        ),
                      ),
                    for (var index = 0; index < _proposals.length; index++)
                      Card(
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              if (!_pending)
                                CheckboxListTile(
                                  title: Text('Propuesta ${index + 1}'),
                                  value: _choice == index,
                                  onChanged: _busy
                                      ? null
                                      : (_) => setState(() => _choice = index),
                                ),
                              Text(
                                'Fecha: ${(_proposals[index]['context'] as Json)['date']} · Zona: ${(_proposals[index]['context'] as Json)['time_zone']}',
                              ),
                              for (final move
                                  in (_proposals[index]['moves'] as List)
                                      .cast<Json>())
                                Padding(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 6,
                                  ),
                                  child: Text(
                                    '${_title(move['agenda_item_id'] as String)}\n${_time(move['previous_start_time'])}–${_time(move['previous_end_time'])} → ${_time(move['start_time'])}–${_time(move['end_time'])}',
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    if (_proposals.isNotEmpty)
                      FilledButton(
                        key: const ValueKey('replan_apply'),
                        onPressed: _busy ? null : _apply,
                        child: Text(
                          _pending
                              ? 'Recuperar aplicación'
                              : 'Confirmar y aplicar propuesta ${_choice + 1}',
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

part of '../profile.dart';

class EunoraDataPage extends StatefulWidget {
  const EunoraDataPage({
    super.key,
    this.onTabSelected,
    this.privacy,
    this.category,
    this.initialSnapshot,
  });
  final ValueChanged<int>? onTabSelected;
  final ProfilePrivacy? privacy;
  final int? category;
  final Json? initialSnapshot;

  @override
  State<EunoraDataPage> createState() => _EunoraDataPageState();
}

class _EunoraDataPageState extends State<EunoraDataPage> {
  Json? _snapshot;
  String? _error;
  bool _loading = true;
  bool _refreshing = false;
  int _revision = 0;
  int _visible = 20;

  @override
  void initState() {
    super.initState();
    widget.privacy?.api.sessions.addListener(_invalidate);
    widget.privacy?.addListener(_privacyChanged);
    _load(snapshot: widget.initialSnapshot);
  }

  void _privacyChanged() {
    if (widget.privacy!.pending || widget.privacy!.receipt != null) {
      _invalidate();
    }
  }

  void _invalidate() {
    _revision++;
    if (mounted) {
      setState(() {
        _snapshot = null;
        _loading = false;
        _refreshing = false;
        _error = 'La sesión cambió. Vuelve a consultar tus datos.';
      });
    }
  }

  @override
  void dispose() {
    _revision++;
    widget.privacy?.api.sessions.removeListener(_invalidate);
    widget.privacy?.removeListener(_privacyChanged);
    super.dispose();
  }

  Future<void> _refreshData() async {
    if (_loading) return;
    await _load(refreshing: true);
  }

  Future<void> _load({
    Json? snapshot,
    bool refreshing = false,
  }) async {
    final revision = ++_revision;

    setState(() {
      _loading = true;
      _refreshing = refreshing;
      _error = null;
      if (!refreshing) _snapshot = null;
    });

    try {
      final privacy = widget.privacy;
      if (privacy == null) throw StateError('No profile');

      final result =
          snapshot ??
              jsonDecode(await privacy.exportJson(includeLocalTexts: true)) as Json;

      final owner = await privacy.api.sessions.localProfileId();

      if (privacy.pending ||
          privacy.receipt != null ||
          privacy.api.sessions.canStartNew ||
          owner == null ||
          (result['remote'] as Json)['profile_id'] != owner) {
        if (mounted && revision == _revision) {
          setState(() => _snapshot = null);
        }
        throw StateError('Profile changed');
      }

      if (mounted && revision == _revision) {
        setState(() => _snapshot = result);
      }
    } catch (_) {
      if (mounted && revision == _revision) {
        setState(() {
          _error = _snapshot == null
              ? 'No pudimos consultar tus datos.'
              : 'No pudimos actualizar. Se muestran los últimos datos consultados.';
        });
      }
    } finally {
      if (mounted && revision == _revision) {
        setState(() {
          _loading = false;
          _refreshing = false;
        });
      }
    }
  }


  List<Json> _rows(String name) =>
      (((_snapshot?['remote'] as Json?)?['data'] as Json?)?[name] as List? ??
              [])
          .cast<Json>();

  List<_KnowledgeGroup> _groups() {
    final device = _snapshot?['device'] as Json? ?? {};
    final localWellbeing = (device['wellbeing_check_ins'] as List? ?? [])
        .cast<Json>();
    final wellbeing = <String, Json>{};
    for (final row in _rows('wellbeing_check_ins')) {
      wellbeing['${row['id']}'] = {...row, 'location': 'Compartido con Eunora'};
    }
    for (final row in localWellbeing) {
      final id = '${row['id']}';
      wellbeing[id] = {
        ...row,
        'location': wellbeing.containsKey(id)
            ? 'En este teléfono y compartido'
            : 'En este teléfono',
      };
    }
    Json record(Json row, String kind) {
      final local = device['local_texts'] as Json? ?? {};
      final id =
          row[switch (kind) {
            'goals' => 'client_goal_id',
            'habits' => 'client_habit_id',
            'agenda' => 'client_agenda_item_id',
            'guiding_intentions' => 'client_guiding_intention_id',
            _ => 'id',
          }] ??
          row['id'];
      return {
        ...row,
        ...?(local['${kind == 'guiding_intentions' ? 'intentions' : kind}.$id']
            as Json?),
        '_kind': kind,
      };
    }

    final goals = _rows('goals'), habits = _rows('habits');
    return [
      _KnowledgeGroup(
        'Tus preferencias',
        _compassIcon,
        'Para adaptar tu acompañamiento.',
        [
          ..._rows('profile').map((r) => record(r, 'profile')),
          ..._rows('preferences').map((r) => record(r, 'preferences')),
          ..._rows('guiding_intentions')
              .map((r) => record(r, 'guiding_intentions')),
        ],
      ),
      _KnowledgeGroup(
        'Objetivos y hábitos',
        _goalIcon,
        'Para organizar lo que quieres lograr.',
        [
          ...goals.map((r) => record(r, 'goals')),
          ...habits.map((r) => record(r, 'habits')),
        ],
        summary:
            '${goals.length} ${goals.length == 1 ? 'objetivo' : 'objetivos'} · ${habits.length} ${habits.length == 1 ? 'hábito' : 'hábitos'}',
      ),
      _KnowledgeGroup(
        'Tu agenda',
        _calendarIcon,
        'Para consultar tu planificación.',
        _rows('agenda').map((r) => record(r, 'agenda')).toList(),
      ),
      _KnowledgeGroup(
        'Sesiones de enfoque',
        _focusreminderIcon,
        'Para mostrar tus tiempos de enfoque.',
        _rows('focus_sessions')
            .map((r) => record(r, 'focus_sessions'))
            .toList(),
      ),
      _KnowledgeGroup(
        'Bienestar',
        _emotionIcon,
        'Para consultar cómo te has sentido.',
        wellbeing.values.map((r) => record(r, 'wellbeing')).toList(),
      ),
      _KnowledgeGroup(
        'Estadísticas de uso',
        _analyticIcon,
        'Para comparar el uso durante el enfoque.',
        _rows('usage_metrics').map((r) => record(r, 'usage_metrics')).toList(),
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final groups = _snapshot == null ? <_KnowledgeGroup>[] : _groups();
    final selected = widget.category == null
        ? null
        : groups.elementAtOrNull(widget.category!);
    return EunoraProfileSubpage(
      title: selected?.title ?? 'Lo que Eunora conoce',
      subtitle: 'Consulta los principales datos disponibles en tu perfil.',
      onTabSelected: widget.onTabSelected,
      onRefresh: _refreshData,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_loading && !_refreshing)
            const Center(child: CircularProgressIndicator()),
          if (_error != null) ...[
            Text(_error!),
            TextButton(
              onPressed: _loading ? null : _refreshData,
              child: const Text('Reintentar'),
            ),
          ],
          if (_snapshot != null && selected == null) ...[
            Text(
              'Los registros compartidos se consultan junto con los datos disponibles en este teléfono. La copia JSON contiene más detalles.',
              style: EunoraTypography.secondaryStyle,
            ),
            const SizedBox(height: 12),
            for (var index = 0; index < groups.length; index++)
              EunoraProfileCard(
                child: ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                  leading: _AssetIcon(
                    path: groups[index].icon,
                    background: EunoraTokens.teal100,
                  ),
                  title: Text(
                    groups[index].title,
                    style: EunoraTypography.bodyStyle.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  subtitle: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        groups[index].summary ??
                            '${groups[index].records.length} ${groups[index].records.length == 1 ? 'registro' : 'registros'}',
                        style: EunoraTypography.secondaryStyle,
                      ),
                      Text(
                        groups[index].purpose,
                        style: EunoraTypography.captionStyle,
                      ),
                    ],
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.of(context).push<void>(
                    MaterialPageRoute(
                      builder: (_) => EunoraDataPage(
                        privacy: widget.privacy,
                        category: index,
                        initialSnapshot: _snapshot,
                        onTabSelected: widget.onTabSelected,
                      ),
                    ),
                  ),
                ),
              ),
          ],
          if (selected != null) ...[
            Text(selected.purpose, style: EunoraTypography.secondaryStyle),
            const SizedBox(height: 12),
            if (selected.records.isEmpty)
              const Text('Aún no hay registros en esta categoría.'),
            for (final row in selected.records.take(_visible))
              _KnowledgeRecord(row: row),
            if (selected.records.length > _visible)
              TextButton(
                onPressed: () => setState(() => _visible += 20),
                child: const Text('Ver más registros'),
              ),
          ],
        ],
      ),
    );
  }
}

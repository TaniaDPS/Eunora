part of '../../profile.dart';

class _StatusChip extends StatelessWidget {
  const _StatusChip({required this.active, this.label});

  final bool active;
  final String? label;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
    decoration: BoxDecoration(
      color: active ? EunoraTokens.teal200 : EunoraTokens.coral100,
      borderRadius: BorderRadius.circular(12),
    ),
    child: Text(
      label ?? (active ? 'Concedido' : 'No conectado'),
      style: EunoraTypography.captionStyle.copyWith(
        color: active ? EunoraTokens.teal700 : EunoraTokens.coral700,

        fontWeight: FontWeight.w600,
      ),
    ),
  );
}

class _KnowledgeGroup {
  const _KnowledgeGroup(
    this.title,
    this.icon,
    this.purpose,
    this.records, {
    this.summary,
  });
  final String title, icon, purpose;
  final List<Json> records;
  final String? summary;
}

class _KnowledgeRecord extends StatelessWidget {
  const _KnowledgeRecord({required this.row});
  final Json row;

  String _date(dynamic value) {
    final date = DateTime.tryParse('$value')?.toLocal();
    return date == null
        ? '$value'
        : '${date.day.toString().padLeft(2, '0')}/${date.month.toString().padLeft(2, '0')}/${date.year}';
  }

  String _label(dynamic value) => switch (value) {
    'focus' || 'focus_study' || 'study' || 'enfoque' => 'Estudio y enfoque',
    'work' => 'Trabajo',
    'rest' || 'descanso' => 'Descanso',
    'social' ||
    'social_media_relationship' ||
    'social_media' ||
    'redes' => 'Redes sociales',
    'organization_goals' || 'organizacion' => 'Organización y objetivos',
    'wellbeing' ||
    'emotional_wellbeing' ||
    'bienestar' => 'Bienestar emocional',
    'video' => 'Videos',
    'entertainment' => 'Entretenimiento',
    'communication' => 'Comunicación',
    'presence' => 'Estar presente',
    'self_relationship' => 'Relación contigo',
    'other' => 'Otra actividad',
    'unknown' => 'Categoría no identificada',
    'completed' => 'Completada',
    'abandoned' => 'Interrumpida',
    'active' => 'Activo',
    'calm' => 'Suave',
    'balanced' => 'Equilibrada',
    'frequent' => 'Frecuente',
    true => 'Sí',
    false => 'No',
    _ => 'Sin especificar',
  };

  @override
  Widget build(BuildContext context) {
    final kind = row['_kind'];
    final title =
        row['title'] as String? ??
        switch (kind) {
          'goals' => 'Objetivo sin título local',
          'habits' => 'Hábito sin título local',
          'agenda' => 'Actividad sin título local',
          'focus_sessions' => 'Sesión de enfoque',
          'wellbeing' => 'Registro de bienestar',
          'usage_metrics' => 'Registro de uso',
          'guiding_intentions' => 'Tu intención',
          'profile' => 'Tu perfil',
          _ => 'Preferencias de acompañamiento',
        };
    final details = <String>[
      if (row['display_name'] != null) 'Nombre: ${row['display_name']}',
      if (row['improvement_areas'] is List)
        'Áreas elegidas: ${(row['improvement_areas'] as List).map(_label).join(', ')}',
      if (row['area'] != null) 'Área: ${_label(row['area'])}',
      if (row['suggestion_frequency'] != null)
        'Frecuencia: ${_label(row['suggestion_frequency'])}',
      if (row['max_per_24_hours'] != null)
        'Máximo de sugerencias al día: ${row['max_per_24_hours']}',
      if (kind == 'goals' || kind == 'habits')
        row['archived_at'] != null
            ? 'Archivado'
            : row['completed_at'] != null
            ? 'Completado'
            : row['is_active'] == false
            ? 'Inactivo'
            : 'Activo',
      if (row['scheduled_date'] != null)
        'Fecha: ${_date(row['scheduled_date'])}',
      if (row['start_time'] != null)
        'Horario: ${row['start_time']} – ${row['end_time'] ?? ''}',
      if (row['recorded_at'] != null) 'Fecha: ${_date(row['recorded_at'])}',
      if (row['started_at'] != null) 'Inicio: ${_date(row['started_at'])}',
      if (row['created_at'] != null) 'Registro: ${_date(row['created_at'])}',
      if (row['mood'] != null) 'Ánimo: ${row['mood']} de 5',
      if (row['energy'] != null) 'Energía: ${row['energy']} de 5',
      if (row['location'] != null) '${row['location']}',
      if (row['category'] != null) 'Actividad: ${_label(row['category'])}',
      if (row['planned_duration_seconds'] is num)
        'Tiempo planificado: ${(row['planned_duration_seconds'] as num) ~/ 60} min',
      if (row['observed_category'] != null)
        'Categoría de uso: ${_label(row['observed_category'])}',
      if (row['window_start'] != null) 'Fecha: ${_date(row['window_start'])}',
      if (row['observed_duration_seconds'] is num)
        'Tiempo registrado: ${(row['observed_duration_seconds'] as num) ~/ 60} min',
      if (row['opening_count'] != null) 'Aperturas: ${row['opening_count']}',
    ];
    return EunoraProfileCard(
      child: Padding(
        padding: const EdgeInsets.all(4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              title,
              style: EunoraTypography.bodyStyle.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 6),
            for (final detail in details)
              Text(detail, style: EunoraTypography.secondaryStyle),
          ],
        ),
      ),
    );
  }
}

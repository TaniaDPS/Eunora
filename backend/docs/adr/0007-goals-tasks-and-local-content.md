# ADR-0007: objetivos, tareas y privacidad del contenido personal

Estado: aceptada para BE-S24. Fecha: 30 de octubre de 2026.

BE-5 amplía el contrato para los títulos de objetivos y hábitos de cuentas
registradas. [Contrato vigente y condiciones de habilitación](../be5-synced-titles.md).

BE-15 añade la categoría y el plazo del objetivo, el título de la tarea y
la categoría del hábito para cuentas registradas con elección informada.
[Contrato y condiciones de BE-15](../be15-synced-content.md).

## Contexto

BE-S23 está fusionado por PR #28; base `59531a1546e787586760c3a586f82adb50aa9b11`.
Eunora necesita metas y tareas sin cambiar Intention o GuidingIntention ni transmitir
texto personal que puede permanecer en Flutter. No existe catálogo versionado nuevo
de historias o criterios que permita atribuir esta entrega a una HU completa.

## Decisión

- Goal y GoalTask separados, etiquetas técnicas preset/custom_local con la validación
  reutilizada de hábitos; texto libre local. Sin profile_id público ni campos internos
  editables. OpenAPI marca timestamps y progreso como readOnly.
- Finalización explícita mediante is_completed en PATCH; completed_at es del servidor.
  El 100 % de tareas no completa la meta. Archivo conserva historia y congela cambios.
- Progreso agregado sobre tareas no archivadas, sin columna de porcentaje y sin N+1;
  entero más cercano, empate hacia arriba, vacío=0.
- Posiciones no negativas, repetibles, con desempate por created_at e id. No se mueve
  una tarea entre objetivos ni se reordena implícitamente a sus hermanas.
- Fingerprint original inmutable por UUID de cliente y perfil. En tareas incluye
  goal_id. Replay conserva cambios y archivo; un UUID con otro payload da 409.
- Lock común de perfil antes de recursos hijos, reutilizando BE-S23. Todos los
  cambios de un perfil se serializan; no se implementa concurrencia entre sus hijos.
- FK compuesta desde tareas y hábitos a goals(id, profile_id). Las tareas se eliminan
  por cascada; los hábitos impiden borrar físicamente una meta vinculada. El borrado
  de perfil sigue eliminando todos los recursos y sus realizaciones.
- goal_id opcional en hábitos: omitido/null mantiene el fingerprint canónico BE-S23;
  un vínculo original no nulo sí participa. Archivo conserva vínculos existentes,
  impide nuevos y permite desvincular hábitos activos.
- Migración lineal 0010 desde 0009, sin datos inventados ni backfill. El rollback
  preserva hábitos pero pierde metas, tareas y relaciones BE-S24. Se documenta el
  límite de replay con backend antiguo para hábitos nuevos creados con goal_id.

## Consecuencias

Flutter debe conservar textos y correspondencias UUID; el backend no puede recuperar
ese contenido. El formato técnico de clave no constituye un catálogo semántico
cerrado. No hay desarchivo ni snapshots de progreso. Los objetivos completados siguen
siendo editables hasta archivarlos. Las metas no habilitan mensajes, notificaciones,
calendario, foco ni nuevas variables IA. BE-S20/21 y aprobación real del modelo siguen
pendientes. Detalles y ejemplos en el [contrato](../goals.md).

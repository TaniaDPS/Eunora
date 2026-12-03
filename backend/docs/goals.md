# Objetivos personales y tareas — BE-S24

`Goal` representa una meta personal; `GoalTask`, una tarea de esa meta. No sustituyen
`Intention` (contexto técnico) ni `GuidingIntention` (dirección del onboarding). No se
incorporan al detector, sesiones de foco, consentimiento, snapshots o IA.

## Privacidad y propiedad

Cada operación exige Bearer anónimo y deriva el propietario de la sesión. No acepta
ni devuelve `profile_id`. Las FK compuestas de tareas y hábitos hacia
`goals(id, profile_id)` impiden asociaciones cruzadas incluso por SQL directo.
Recursos ajenos e inexistentes del mismo tipo producen idéntico `404`.

Se reutiliza el contrato privado de etiquetas de BE-S23:

- `label_kind=preset` requiere `label_key`, clave técnica de 1–64 caracteres con
  patrón `^[a-z][a-z0-9]*(?:[._-][a-z0-9]+)*$`.
- `label_kind=custom_local` exige `label_key=null` u omitida. Flutter conserva el
  texto personalizado, el catálogo y la correspondencia con los UUID del backend.
- No hay títulos, descripciones, notas ni texto personal en estas tablas. Campos
  desconocidos, `profile_id`, timestamps o progreso enviados por el cliente reciben
  `422`. Los errores no reproducen los valores recibidos y no se registran payloads.

Las claves siguen un formato técnico, no un catálogo semántico cerrado; no deben
usarse para codificar información personal. No hay sincronización de texto local
entre dispositivos ni recuperación mediante cuentas tradicionales.

## Contrato HTTP

| Método y ruta | Comportamiento |
| --- | --- |
| POST `/api/v1/goals` | Crear: 201; replay original: 200; UUID reutilizado con distinto payload: 409 |
| GET `/api/v1/goals` | Listado paginado, `state=active/completed/all` (all por defecto); siempre excluye archivados |
| GET `/api/v1/goals/{goal_id}` | Detalle propio, incluidos completados y archivados, con progreso calculado |
| PATCH `/api/v1/goals/{goal_id}` | Cambiar etiqueta y/o `is_completed`; estado completo validado antes de mutar |
| DELETE `/api/v1/goals/{goal_id}` | Archivo lógico idempotente: 204 sin cuerpo |
| POST `/api/v1/goals/{goal_id}/tasks` | Crear tarea: 201; replay: 200; conflicto de UUID: 409 |
| GET `/api/v1/goals/{goal_id}/tasks` | Listado paginado sin tareas archivadas, también consultable si la meta está archivada |
| GET `/api/v1/goals/{goal_id}/tasks/{task_id}` | Detalle propio, incluso de tarea archivada |
| PATCH `/api/v1/goals/{goal_id}/tasks/{task_id}` | Etiqueta, `position` y/o `is_completed` |
| DELETE `/api/v1/goals/{goal_id}/tasks/{task_id}` | Archivo lógico idempotente: 204 |

Errores comunes: 401 sin sesión, 404 recurso ajeno/inexistente, 409 conflicto de
estado/idempotencia, 422 validación y 429 con `Retry-After`. Escrituras reutilizan
las cuotas PostgreSQL por perfil: `goal-write` 120/hora, `goal-task-write` 240/hora.
La infraestructura puede devolver 503 cuando no está disponible.

Listados usan `limit=50` (1–100), `offset=0` (0–2147483647), con `X-Total-Count`,
`X-Limit`, `X-Offset`. Objetivos se ordenan por `created_at DESC, id DESC`.
Tareas: `position ASC, created_at ASC, id ASC`; posiciones repetidas son válidas.
No se renumeran otras tareas al mover una. `position` es entero estricto entre
0 y 2147483647. Reasignar una tarea a otro objetivo no está permitido.

Ejemplo de creación de objetivo:

```json
{
  "client_goal_id": "cdba4822-c07f-4d44-a81a-1575be5372a5",
  "label_kind": "preset",
  "label_key": "wellbeing.learn.v1"
}
```

Ejemplo de tarea personalizada sin transmitir su texto:

```json
{
  "client_task_id": "b6a31657-f6cd-4da6-8e94-66de19c2fc2c",
  "label_kind": "custom_local",
  "position": 0
}
```

Completar y reabrir son PATCH explícitos: `{"is_completed": true}` y
`{"is_completed": false}`. Solo el servidor asigna `completed_at` UTC o lo limpia.
Repetir la misma acción conserva el timestamp y el estado; `{}` no cambia nada.
Los campos no anulables pueden omitirse en PATCH, pero no recibir null. Cambiar a
custom_local desde preset requiere enviar también `label_key:null`.

Los objetivos completados permiten tareas y cambios posteriores; terminar todas
las tareas nunca completa ni reabre automáticamente un objetivo. Archivar conserva
el estado, las subtareas y los eventos de progreso. Las actividades de agenda
vinculadas a sus subtareas conservan su relación y quedan fuera de los listados
operativos. Un objetivo archivado bloquea PATCH y nuevas tareas o relaciones.
Sus tareas se conservan para consulta histórica y quedan congeladas. Una tarea
archivada bloquea PATCH. No hay desarchivo en esta entrega.

## Progreso e idempotencia

Todas las respuestas de objetivos incluyen `total_tasks`, `completed_tasks` y
`progress_percentage`. Solo cuentan tareas no archivadas, sin incluir hábitos ni
cumplimientos. Sin tareas: 0 %. Se redondea al entero más cercano, con .5 hacia arriba:
`(completed * 200 + total) // (2 * total)`, por ejemplo 1/3=33, 2/3=67, 1/8=13.
No se persiste progreso duplicado. Una consulta agregada obtiene los contadores
de todos los objetivos de la página; no hay consultas por cada objetivo (N+1).
El progreso describe las tareas actuales, no una serie histórica de porcentajes.

UUID de creación único por perfil para cada recurso. La tarea incluye el goal_id
en su fingerprint; el mismo client_task_id no puede usarse en otro objetivo del
mismo perfil. Otro perfil tiene su propio espacio de UUID.

El fingerprint del payload normalizado de creación es inmutable. Replay devuelve
el recurso actual con el mismo ID, incluidos cambios posteriores, archivo y progreso
actual; no revierte PATCH ni crea tareas nuevas. Replay exacto ya existente sigue
permitido si el objetivo se archivó. Una solicitud nueva sobre un archivado da 409.

Las escrituras adquieren primero el lock de perfil y después los recursos
correspondientes. Hábitos y mensajes personales usan el mismo lock antes de
validar la relación. Esto serializa creación, completar/reabrir, archivo y
asociación por propietario. Unicidades y FK refuerzan las garantías. El manejador
existente convierte IntegrityError en 409 genérico, sin SQL interno.

## Archivado y relaciones opcionales

POST y PATCH de `/api/v1/habits` aceptan `goal_id: UUID|null`; se devuelve también en
detalle, listados y resumen de hábitos. Omitirlo al actualizar conserva el vínculo;
enviar null lo elimina. Para un objetivo ajeno o inexistente, idéntico 404.

Solo un objetivo propio no archivado permite una asociación nueva. El DELETE
del objetivo pone `goal_id` en null en todos sus hábitos y mensajes personales
propios, incluso inactivos y hábitos previamente archivados. Cada recurso
desvinculado actualiza su `updated_at`. Los estados, realizaciones, contenido,
disparadores e intenciones de los mensajes se conservan. El archivado y las dos
actualizaciones por conjunto comparten una transacción. Los filtros coinciden
con los índices por perfil y objetivo de las dependencias.

Repetir DELETE devuelve 204 y conserva el primer `archived_at`. Si quedan
relaciones de un archivado realizado antes de BE-4, la misma solicitud las
desvincula en ese momento. Los objetivos históricos sin otro DELETE conservan
sus relaciones pendientes hasta que el propietario vuelva a solicitar el
archivado. No hay conciliación masiva ni escritura al consultar el objetivo.

Compatibilidad: goal_id omitido/null se excluye del payload canónico del fingerprint
de hábitos, manteniendo exactamente BE-S23. Un UUID no nulo forma parte del payload
original; cambiarlo en PATCH no modifica el fingerprint. Para hábitos y mensajes,
un replay exacto devuelve el recurso con su vínculo actual antes de validar si el
objetivo original ahora está archivado. El recibo de creación del mensaje se
conserva, incluso si más adelante se elimina el mensaje por su propia ruta.
Los hábitos no contribuyen al porcentaje de tareas y no existe acoplamiento
de sus estados de finalización.

## Migración, verificación y límites

Head `20261030_0010`, desde `20261029_0009`. Crea goals y goal_tasks, timestamps,
índices, unicidades, checks de etiquetas/posición y FK compuestas. Añade a habits
goal_id nullable sin backfill ni objetivos ficticios; los registros existentes quedan
en null, con fingerprints y cumplimientos intactos.

El perfil conserva cascadas a todos sus recursos. Borrar físicamente un objetivo
vinculado a un hábito está impedido por FK NO ACTION; DELETE HTTP solo archiva.
Downgrade elimina primero la relación/columna de hábitos y luego las tablas BE-S24,
preservando todos los hábitos y cumplimientos. Descarta datos exclusivos BE-S24,
incluidos vínculos: no es respaldo. Un hábito creado en BE-S24 con goal_id no nulo
conserva ese fingerprint tras downgrade; el backend BE-S23 no puede reproducir ese
payload y podría devolver 409 a su replay. No se reescriben fingerprints históricos.

Pruebas: [locales](../tests/test_goals.py), [PostgreSQL](../tests/integration/test_goals.py)
y [aislamiento/autenticación](../tests/test_owner_isolation.py). PostgreSQL, locks,
cascadas y Alembic check se ejecutan en CI; no se usó Docker ni PostgreSQL local.

Pendientes: pantallas y texto de Flutter, mensajes contextuales, cuentas, calendario,
notificaciones, rachas, relación con foco y objetivos dentro de IA. BE-S20 y BE-S21
siguen pendientes; Random Forest no está aprobado para uso real.

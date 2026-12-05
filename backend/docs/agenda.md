# Agenda, calendario y replanificación (BE-S25/BE-S26)

Eunora combina planificaciones persistidas, hábitos proyectados y tareas pendientes.
Todas las operaciones requieren el Bearer anónimo existente y aíslan al propietario.
No hay títulos, notas, descripciones ni ubicaciones libres: Flutter conserva el texto.

## Contrato HTTP

| Método y ruta bajo `/api/v1/agenda` | Comportamiento |
| --- | --- |
| POST `/items` | Crear con UUID del cliente; 201 nuevo, 200 replay exacto, 409 contenido distinto |
| GET `/items` | Paginación `limit` 1–100 (50 por defecto), `offset` >= 0; headers X-Total-Count/X-Limit/X-Offset |
| GET `/items/{agenda_item_id}` | Detalle propio, incluso archivado; mismo 404 para ajeno e inexistente |
| PATCH `/items/{agenda_item_id}` | Fecha, ambas horas, zona, posición, etiqueta personal, `is_completed` |
| POST `/items/{agenda_item_id}/replace` | Sustituye una planificación de tarea por otra en una única transacción |
| DELETE `/items/{agenda_item_id}` | Archivo lógico idempotente; 204 sin contenido |
| GET `/day?date=YYYY-MM-DD` | Agenda de una fecha local |
| GET `/range?from=YYYY-MM-DD&to=YYYY-MM-DD` | Fechas inclusivas ordenadas, máximo 31; 422 si invertido o demasiado amplio |
| GET `/unscheduled?date=YYYY-MM-DD` | Actividades y hábitos sin hora de esa fecha, hábitos flexibles y backlog de tareas |

`GET /items` excluye planificaciones archivadas y relaciones con tareas u objetivos
archivados. Filtros combinables: `date`, `scheduled=true/false`, `completed=true/false`
y `source_kind=personal_activity/goal_task`. Orden: fecha, hora (nulos al final),
posición, creación e ID. El estado completado de tareas se consulta en GoalTask.

Ejemplo de actividad (omitir ambas horas produce una actividad sin horario):

```json
{
  "client_agenda_item_id": "c340488e-af58-41d7-b8af-4cc38ed36358",
  "source_kind": "personal_activity",
  "label_kind": "preset",
  "label_key": "wellbeing.walk.v1",
  "scheduled_date": "2026-11-02",
  "start_time": "08:00:00",
  "end_time": "08:30:00",
  "time_zone": "America/Santiago",
  "position": 0
}
```

Para `custom_local`, `label_key` es null. Las claves preset respetan el patrón técnico
de BE-S22/23/24; no constituyen un catálogo semántico cerrado. Para planificar una
tarea, usar `source_kind=goal_task` y `goal_task_id` propio; omitir o enviar null en
ambos campos de etiqueta. La respuesta incluye `task` con su configuración original,
sin copiar la etiqueta a AgendaItem. UUID y fingerprint originales permanecen
inmutables: replay tras PATCH, completado o archivo devuelve el estado actual.
La tarea relacionada forma parte del fingerprint de creación.

PATCH es parcial real. `{"start_time":null,"end_time":null}` retira el horario;
agregar o cambiar horas exige ambas claves en la solicitud. Se valida la configuración
completa antes de tocar el ORM. Fecha, zona, posición e `is_completed` no admiten null.
Una solicitud vacía no cambia timestamps funcionales. No se permite modificar
fuente, tarea relacionada, IDs, propietario, timestamps ni fingerprint.
No se aceptan modificaciones de etiquetas en planificaciones de tareas.

Para cambiar la tarea de una planificación existente, usar `POST /items/{agenda_item_id}/replace`.
El cuerpo conserva el contrato de `AgendaCreate` (`source_kind=goal_task`, una nueva
`client_agenda_item_id`, una tarea diferente y la configuración horaria) y agrega
`expected_updated_at` con el timestamp de la planificación original. La operación
archiva la planificación original y crea la nueva dentro de una sola transacción.
No cambia el estado de cumplimiento de las tareas ni sus objetivos. Una tarea ya
planificada, completada, archivada, ajena o una versión obsoleta se rechazan antes de
archivar la original. El replay idéntico devuelve 200 con la misma planificación;
la primera creación devuelve 201. Comparte el límite `agenda-write` del CRUD.

## Fechas locales, zonas y proyecciones

`scheduled_date` es una fecha del calendario local, no un instante UTC.
Las horas no llevan offset y la zona debe existir en IANA. Ambas horas están presentes
o ausentes; la hora final es posterior a la inicial en la misma fecha. No hay cruce
de medianoche ni conversión automática al cambiar zona. Se permiten superposiciones.
Se guardan horas de pared. P-07 rechaza con 422 las horas inexistentes o ambiguas
durante DST y los intervalos que atraviesan un cambio de offset. La persona debe
elegir otro intervalo; no se convierte ni desplaza el horario silenciosamente.
Las filas antiguas siguen siendo consultables y pueden corregirse por PATCH.
Los replays ya confirmados se consultan antes de esta validación temporal.

La fecha solicitada se interpreta como fecha local de cada elemento/hábito en su
propia zona, igual que el resumen BE-S23. No se convierte toda la agenda a una zona
común. Flutter debe presentar la zona y pasar explícitamente la fecha deseada.
`unscheduled` usa la fecha UTC actual cuando se omite `date`; las tareas sin
planificación siempre son un backlog global del propietario, independiente de fecha.

Las respuestas diarias contienen secciones separadas:

- `scheduled_items`: actividades y tareas planificadas con ambas horas.
- `unscheduled_items`: planificaciones sin hora, ordenadas por posición/creación/ID.
- `scheduled_habits`: hábitos aplicables con hora, ordenados por hora/creación/ID.
- `unscheduled_habits`: hábitos diarios o de días específicos aplicables sin hora.
- `flexible_habits`: hábitos `times_per_week` sin hora; conservan progreso semanal.
- `unplanned_tasks`: tareas pendientes no archivadas, de objetivos no archivados,
  sin ninguna planificación activa, aunque esté en otra fecha.

Los hábitos flexibles con hora aparecen en `scheduled_habits` y conservan frecuencia,
objetivo semanal, completado del día y total de lunes a domingo. Los específicos usan
días ISO 1–7. Inactivos y archivados no se proyectan; las realizaciones no se borran.
No hay filas diarias de hábitos ni recurrencia nueva para actividades.

`limit` y `offset` se aplican **independientemente a cada sección de cada día**;
`totals` informa el total antes de paginar para cada sección. Los límites son los
mismos que en las colecciones existentes. El rango devuelve `from_date`, `to_date`
y `days`; cada día mantiene estas secciones y metadatos. El backlog se repite como
sección independiente en cada día. `unscheduled` mantiene el mismo esquema con las
dos secciones programadas vacías. No hay colecciones ilimitadas en la respuesta.
Los límites no producen una instantánea estable entre peticiones concurrentes.

La proyección carga por lotes planificaciones con tarea, hábitos, cumplimientos de
las semanas involucradas y backlog. El número de consultas es constante para 1–31
fechas, sin consultas por tarea, hábito o día. El trabajo en memoria depende de las
configuraciones del propietario; la paginación de proyecciones se realiza tras el
cálculo de recurrencia y totales. No se persisten proyecciones ni porcentajes.

## Consistencia y seguridad

Las escrituras bloquean primero el perfil, compartido con tareas, hábitos y borrado.
Después bloquean AgendaItem o la tarea. Completar/reabrir una planificación actualiza
GoalTask en la misma transacción; AgendaItem conserva null en su propio completed_at
para esta fuente. La respuesta y filtros reflejan la tarea real. Una actividad
personal mantiene su propio completed_at del servidor. Archivar planificación no
archiva tarea y libera la unicidad activa; se puede crear otra con otro UUID.
No se permite nueva planificación ni PATCH si tarea u objetivo está archivado.
El detalle y replay histórico siguen disponibles. DELETE permite retirar una
planificación cuya tarea/objetivo ya fue archivado.

Errores uniformes: 401 sin sesión; 404 indistinguible; 409 por UUID reutilizado,
planificación duplicada o archivo; 422 configuración/campos/rango inválidos;
429 por cuota; 503 si no se puede verificar la cuota. Scope `agenda-write`:
240 escrituras por perfil/hora, compartido por POST/PATCH/DELETE y entre workers.
Errores SQL esperados usan el manejador existente sin mostrar PostgreSQL.

La FK compuesta `(goal_task_id, profile_id)` referencia `(id, profile_id)` en
GoalTask; un índice único parcial impide dos planificaciones no archivadas de la
misma tarea. Cada UUID de cliente es único por perfil. Checks validan fuente,
etiquetas, intervalo y posición; cascadas eliminan agenda con el perfil. La API
valida IANA y patrón de clave. Respuestas y esquemas públicos omiten profile_id y
fingerprint. Campos desconocidos se rechazan sin eco de valores ni log de bodies.

## Migración y validación

`20261102_0011` sigue a `20261030_0010`, crea agenda e índices y añade unicidad
`uq_task_id_profile` para la FK. No crea filas ni modifica objetivos, tareas,
hábitos o cumplimientos previos. Actualiza la revisión esperada en configuración,
ejemplo de entorno, CI y pruebas; `.env` no se modifica. Para desplegar, actualizar
también la revisión esperada del entorno; BE-S26 la lleva a `20261102_0012`.
Downgrade retira agenda y esa unicidad: **descarta planificaciones y actividades**,
conservando todas las entidades anteriores. No es una estrategia de respaldo.

Pruebas locales en `tests/test_agenda.py`; PostgreSQL, migraciones, restricciones y
carreras en `tests/integration/test_agenda.py`, ejecutadas exclusivamente por CI en
esta entrega. Resultados actuales en el PR; recolectar no equivale a ejecutar.
No se usa Docker ni PostgreSQL local.

BE-S26 añade el flujo explícito de replanificación documentado a continuación.
Siguen fuera de alcance notificaciones, Google Calendar, optimización, ánimo,
mensajes, IA, cuentas, sincronización, Flutter/Figma y el renombrado técnico BE-S33.
BE-S20 y BE-S21 permanecen pendientes.

## Replanificación revisable (BE-S26)

| Método y ruta bajo `/api/v1/agenda` | Comportamiento |
| --- | --- |
| GET `/conflicts?date=YYYY-MM-DD&time_zone=Zona/IANA` | Solapamientos reales de planificaciones propias y hábitos con duración sin resolver |
| POST `/replanning/preview` | Recomendaciones deterministas; no modifica agenda ni persiste propuestas |
| POST `/replanning/apply` | Aplica exactamente una propuesta revisada; 201 nuevo, 200 replay, 409 obsoleta, alterada o vencida |

Se conserva íntegro el CRUD BE-S25. El modelo no tiene una bandera de flexibilidad:
`movable_item_ids` identifica explícitamente 1–25 planificaciones que la persona
permite mover; todas las demás son fijas. No se infiere flexibilidad de etiquetas,
fuentes ni categorías. Las seleccionadas deben estar activas, tener ambas horas,
pertenecer a la fecha/zona pedida, no estar completadas y no haber comenzado. Una
tarea o su objetivo archivados tampoco son elegibles. Recursos ajenos e inexistentes
producen el mismo 404. Los elementos propios no elegibles producen 409.

La solicitud de preview contiene `date`, `time_zone`, `movable_item_ids`,
`window_start` y `window_end` (ambas horas locales, sin cruce de medianoche). Puede
añadir `max_proposals` 1–5 (defecto 3), `slot_step_minutes` 1–120 (defecto 15),
`preferred_starts` y `habit_blocks`. Se rechazan campos desconocidos y duplicados.
No se admiten títulos, notas ni texto libre.

«Organizar por mí» usa el primer hueco disponible dentro de la ventana, desde el
inicio original o la hora futura mínima, ordenando por inicio original e ID. Mantiene
la duración completa con precisión de microsegundos; los intervalos son `[inicio, fin)`:
terminar a las 11:00 permite comenzar otra actividad a las 11:00. Los elementos
fijos no se mueven. Las alternativas avanzan el inicio de la primera actividad según
el paso pedido y vuelven a colocar las demás; el algoritmo es determinista y voraz,
sin búsqueda exhaustiva ni garantía de óptimo global. No usa actividades, conflictos,
fechas o IDs de ejemplo. Si no cabe todo, devuelve `unavailable` con
`no_available_schedule`. Si dos elementos fijos se solapan en la ventana futura,
devuelve `fixed_conflicts` para que la persona revise su selección.

El cliente puede elegir cualquiera de las propuestas devueltas. Para pedir otra
hora concreta, vuelve a previsualizar con
`preferred_starts=[{"agenda_item_id":"UUID","start_time":"HH:MM:SS"}]`.
La hora explícita puede ser anterior a la original si sigue siendo futura y libre;
una elección explícita devuelve como máximo una propuesta y nunca se sustituye por
otra hora silenciosamente. No se acepta editar una propuesta firmada antes de aplicar.

Cada propuesta devuelve contexto, movimientos completos (ID, fecha/zona, horas
anteriores y nuevas), `issued_at`, `expires_at` y `preview_token` opaco. Dura 15 minutos.
Para confirmar, enviar `client_application_id` UUID y la `proposal` exacta. El backend
verifica una firma HMAC ligada al propietario, contexto, movimientos y estado real de
la agenda/hábitos. No devuelve snapshots, fingerprints internos ni profile_id. Usa la
clave existente de protección con separación de dominio `agenda-preview-v1`; todos
los workers requieren la misma clave. Rotarla invalida propuestas pendientes.

Preview toma el lock común de perfil para obtener una lectura coherente, sin INSERT,
UPDATE, DELETE ni commit de datos funcionales. El rate limiter conserva sus contadores
operativos en su transacción independiente. Apply bloquea perfil antes de AgendaItem,
comprueba todos los datos antes de mutar y confirma movimientos y recibo en una sola
transacción. **No llama al planificador** al confirmar. Nuevos elementos, movimientos,
archivo, completados o cambios relevantes de hábitos entre preview y apply producen
409; no se sobrescriben cambios recientes. También vuelve a comprobar que las
actividades no hayan empezado y que el token no haya vencido.

El recibo se guarda en `agenda_replan_applications`: UUID del servidor/cliente,
propietario interno, fingerprint original, movimientos técnicos confirmados y fecha
del servidor. Un UUID de cliente es único por propietario. Replay exacto devuelve
el recibo original aun si luego se editó la agenda o venció la propuesta; no reaplica
movimientos ni revierte cambios posteriores. Reutilizarlo con otro contenido da 409.
Los recibos se eliminan en cascada con el perfil. No se guardan propuestas rechazadas
ni previsualizaciones. La tabla es necesaria para idempotencia durable entre workers,
reinicios y cambios posteriores; no se añadió una columna de flexibilidad.

### Hábitos y límites temporales

La planificación trabaja en **una fecha y una zona IANA exactas**. No compara instantes
entre zonas ni convierte horarios automáticamente. Ventana, intervalos existentes,
bloques de hábitos y propuestas respetan la validación DST de P-07. Actividades
sin horario y backlog no ocupan intervalos y no se les inventa
duración. No incluye una acción «Pasar para mañana» ni movimientos automáticos entre días.

Los hábitos se proyectan con sus frecuencias reales y siguen siendo fijos. Como
Habit solo tiene `scheduled_time`, no se inventa una duración: si un hábito aplicable
comienza antes del fin de la ventana y falta su final explícito, preview devuelve
`habit_duration_required` con `unresolved_habit_ids`. `habit_blocks` permite aportar
`[{"habit_id":"UUID","end_time":"HH:MM:SS"}]`; se usa el inicio real del hábito,
se valida un final posterior y se bloquea ese intervalo. Este dato pertenece a la
propuesta, no modifica Habit. Incluye también hábitos que empiezan antes de la ventana,
porque podrían extenderse dentro de ella. GET conflicts devuelve los conflictos
conocidos de AgendaItem y señala hábitos cuya duración no puede determinar; una lista
vacía de conflictos con hábitos sin resolver no certifica que todo esté libre.

Por contexto se admiten hasta 500 planificaciones activas y 100 hábitos activos de
esa zona; hasta 1000 conflictos. Excederlos da 422, sin truncar silenciosamente la
evaluación. Las lecturas son por lotes, sin consulta por actividad. Preview y conflicts
comparten scope `agenda-plan` de 120 solicitudes/perfil/hora; apply comparte
`agenda-write` de 240 con el CRUD. Conservan 401/404/409/422/429/503 uniformes.

### Migración BE-S26 y verificación

Head `20261102_0012` desde `20261102_0011`: añade solo recibos, unicidad e índice por
propietario/fecha y FK en cascada. No altera filas existentes de agenda, objetivos,
tareas, hábitos o cumplimientos. Downgrade elimina recibos y conserva los horarios
aplicados; no deshace movimientos. Al perder los recibos se pierde la memoria de
idempotencia: conservar respaldo antes de revertir. Actualizar EXPECTED_DB_REVISION
del servicio al desplegar; `.env` no se modifica ni publica.

Pruebas en `tests/test_agenda_planning.py` y `tests/integration/test_agenda_planning.py`:
intervalos, duración, alternativas, elección explícita, preview sin escritura,
propiedad, firmas, propuestas obsoletas, carreras de confirmación/edición/archivo,
rollback tras flush, cascadas y migración con preservación de datos. PostgreSQL se
ejecuta exclusivamente en CI; resultados de esta entrega en el PR BE-S26.

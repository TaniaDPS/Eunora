# Arquitectura del backend corregido

## Límite Android–API

El límite previsto asigna a Android nombres visibles de intenciones, eventos detallados, paquetes, permisos, monitoreo, caché y almacenamiento seguro de la credencial de sesión. La app y UsageStats real todavía no están implementados en este repositorio. FastAPI recibe categorías controladas, versión de taxonomía, horarios, duraciones, aperturas agregadas, respuestas, feedback y consentimientos; calcula y persiste sus propias decisiones de detección.

## Duración máxima de intenciones (P-12)

Las intenciones con un intervalo definido admiten una duración máxima
de 86.400 segundos (24 horas).

Este límite es coherente con la planificación diaria y evita que la
duración calculada para las métricas exceda el rango persistible del
campo `planned_duration_seconds`, almacenado como Integer en PostgreSQL.

Las solicitudes de creación y actualización que superan el máximo
devuelven HTTP 422 antes de insertar o modificar datos.

Se permiten los límites exactos y se conserva la posibilidad de crear
intenciones sin `ends_at`. Estas últimas no generan una duración
planificada hasta disponer de una fecha de término válida.

La validación se aplica tanto a intervalos completos como a
actualizaciones parciales, considerando los valores persistidos.

No se modifica el esquema de datos ni se requieren migraciones Alembic.

## Flujo de detección

```text
credencial -> perfil -> consentimiento vigente
                         |
client_metric_id -> idempotencia -> contexto propio (intención o foco)
                                      |
                                      v
categoría declarada + categoría observada + duraciones + aperturas
                                      |
                              DetectionStrategy
                                      |
                          decisión versionada + intervención
```

La duración planificada se deriva del contexto almacenado. El cliente no envía una duración esperada. Una referencia inexistente o de otro perfil devuelve 404; un contexto ausente, cancelado, abandonado, fuera de ventana o con versión incompatible produce `insufficient_context`.

### Validación temporal del contexto (P-11)

Una métrica solo dispone de contexto temporal válido cuando su ventana
completa está contenida en el intervalo de la intención o sesión de foco.

Se admiten límites exactos: el inicio de la métrica puede coincidir con
el inicio del contexto, y su término con el término del contexto.

Un solapamiento parcial, incluso si abarca casi toda la ventana, no
permite atribuir al contexto toda la duración observada. En esos casos
se conserva la métrica original y su referencia contextual para
trazabilidad, pero la detección devuelve `insufficient_context` y
no genera una intervención.

No se recortan ni prorratean duraciones agregadas, porque el backend
no dispone de eventos suficientemente detallados para conocer qué
parte del uso ocurrió dentro del intervalo.

`app/services/metrics.py` bloquea primero la fila de `AnonymousProfile` con `SELECT ... FOR UPDATE`. Después de adquirir el bloqueo valida el consentimiento y comprueba el client ID y valida solapamientos antes de ejecutar el detector. El bloqueo se mantiene hasta terminar la transacción, incluida la comprobación del límite de intervenciones y su inserción. Es serialización por perfil en PostgreSQL, no un lock en memoria. El riesgo histórico del límite diario se precisa en [limitaciones](limitations-and-risks.md#riesgos-abiertos).

Una métrica antigua conserva su detección y nunca genera intervención actual; una vigente solo interviene si el detector lo indica y las preferencias lo permiten. [Métricas antiguas](old-metrics.md) y [Ventanas superpuestas](metric-overlaps.md) detallan fronteras, idempotencia y conflictos. `rules-v1.1` sigue siendo provisional; el score es intensidad de señal, no probabilidad, BE-S07 tiene implementación técnica revisada y Random Forest optativo, no aprobado para uso real. BE-S20 y BE-S21 siguen pendientes.

## Consentimiento

`privacy_notice` registra conocimiento del aviso. No habilita métricas. El último evento de `usage_metrics_processing`, con la versión vigente, determina si `POST /api/v1/usage-metrics` puede procesar y persistir, también en replays. `model_training` es independiente y opcional; BE-S19 exige consentimiento vigente para extracción de candidatos. La infraestructura técnica de entrenamiento no autoriza uso real ni extracción automática. El acuse técnico no demuestra presentación ni aceptación explícita del contenido del aviso. Véase [Versionamiento de consentimientos](consent-versioning.md).

El [ADR-0002](adr/0002-anonymous-identity-and-deletion.md#ciclo-de-vida-de-la-sesión) documenta autenticación, rotación, revocación y eliminación; cerrar una sesión conserva el perfil, mientras eliminarlo invalida todas sus sesiones.

## Capas

- `app/api`: transporte, autenticación y propiedad.
- `app/schemas`: contratos estrictos con campos adicionales prohibidos.
- `app/services`: consentimiento, detección, idempotencia y estados.
- `app/models`: persistencia y restricciones.
- `alembic`: revisiones de esquema con guardas de seguridad.
- `docs/adr`: decisiones y límites.

## Respuestas y feedback

### Contrato de respuesta

`POST /api/v1/interventions/{intervention_id}/responses` exige Bearer y `client_response_id` UUID. No envía `profile_id`. El cuerpo usa `InterventionResponse`; una respuesta válida devuelve 200 con `InterventionRead`, no con el evento del historial.

```json
{
  "client_response_id": "9db61d58-c0f4-4c11-958f-d877d21598e8",
  "action": "accepted"
}
```

Genera una clave nueva para cada decisión lógica y conserva exactamente esa clave, intervención, acción y posposición en los reintentos. La clave de este ejemplo no se debe reutilizar para decisiones distintas del mismo perfil.

| Estado actual | Respuesta nueva permitida |
| --- | --- |
| `pending` | `accepted`, `postponed`, `dismissed`, `rejected`, `intentional_use` |
| `postponed` antes de `postponed_until` | Ninguna: 409 |
| `postponed` con plazo vencido, incluida igualdad con el instante actual | Las cinco acciones anteriores |
| `accepted`, `dismissed`, `rejected`, `intentional_use` | Ninguna transición nueva: 409 |

`postponed_until` debe incluir zona horaria y es obligatorio solo con `action=postponed`; incluirlo en otra acción devuelve 422. Una posposición nueva con fecha no futura devuelve 409 desde el servicio, después de comprobar idempotencia. `pending` no es una acción de respuesta y se rechaza con 422.

`app/services/interventions.py` consulta por intervención y propietario, usa `SELECT ... FOR UPDATE` y `populate_existing=True`, y busca un evento por `(profile_id, client_response_id)` antes de validar una transición nueva:

- Sin evento existente, valida estado/plazo, modifica la intervención e inserta un evento en la misma transacción; responde 200 tras commit.
- Con la misma intervención, acción y `postponed_until`, responde 200 sin insertar otro evento ni cambiar timestamps. Este replay funciona aunque la intervención sea final o haya vencido la fecha de la posposición original.
- Con la misma clave del perfil pero intervención, acción o fecha diferentes, devuelve 409. Se exige propiedad de la intervención de destino antes de buscar la clave; una intervención ajena o inexistente devuelve 404.

La restricción `uq_response_profile_client_response_id` de Alembic `20261006_0004` protege la unicidad por perfil. El bloqueo se toma sobre la intervención: las pruebas de concurrencia cubren solicitudes a la misma intervención, no todos los escenarios entre intervenciones distintas. Dos respuestas idénticas concurrentes a la misma intervención dejan un evento y ambas reciben 200. Si compiten dos respuestas finales distintas, una recibe 200 y la otra 409; no se extiende esa regla a todas las combinaciones de acciones.

El replay devuelve el **estado actual** de la intervención; no garantiza un cuerpo idéntico al de una respuesta histórica si otra transición válida ocurrió después. Cada transición nueva crea un evento; los replays no crean transiciones. `GET /api/v1/interventions/{intervention_id}/responses` devuelve el historial paginado del propietario, sin incluir `client_response_id` en `InterventionResponseEventRead`.

### Feedback

`PUT /api/v1/interventions/{intervention_id}/feedback` exige Bearer y admite:

```json
{
  "rating": "useful",
  "false_positive": false
}
```

`rating` puede ser `useful`, `not_useful` o `incorrect`; `false_positive` es opcional y por defecto false. Devuelve 200 con `FeedbackRead` tanto al crear como al actualizar. La ruta bloquea la intervención propia antes de buscar feedback y confirma en una sola transacción; una restricción única sobre `intervention_id` evita filas duplicadas.

Dos PUT concurrentes sobre la misma intervención se serializan y conservan una fila; el contenido final depende del orden efectivo de ejecución. Actualizar conserva el ID y `created_at` originales. No añade un evento de respuesta ni adapta por sí solo futuras decisiones del detector. No hay GET dedicado para consultar el detalle de feedback; el resumen solo agrega falsos positivos y la eliminación de perfil lo elimina en cascada.

### Evidencia de respuestas

`tests/test_openapi_contract.py::test_intervention_response_requires_uuid_client_response_id` valida obligatoriedad/formato del client ID; `tests/test_intervention_state.py::test_pending_accepts_every_documented_response` prueba la función de transición. Ninguna sustituye al flujo HTTP persistente.

Las pruebas de `tests/integration/test_intervention_responses.py` comprueban respuesta, replay, conflicto, aislamiento, dos respuestas concurrentes y feedback único. `tests/integration/test_anonymous_flow.py::test_postponement_history_and_final_state` cubre historial y posposición. Se reconoce la ejecución PG previa reportada por el PR #10; esta revisión documental no las reejecuta. Las brechas específicas de HTTP/PG se mantienen en [traceability.md](traceability.md).

## Preferencias de intervención

`GET /api/v1/profiles/me/intervention-preferences` devuelve las preferencias propias con 200, o 404 si falta su fila. `PUT /api/v1/profiles/me/intervention-preferences` crea o actualiza la fila propia y devuelve 200. Todas requieren Bearer.

**PUT reemplaza los valores del contrato, no aplica un parche parcial**: los campos omitidos adoptan los valores predeterminados siguientes, incluso al actualizar una fila existente.

| Campo | Predeterminado | Efecto actual |
| --- | --- | --- |
| `paused_until` | null | Bloquea nuevas intervenciones mientras sea posterior a `now`. En igualdad deja de pausar. Exige fecha con zona horaria si se proporciona. |
| `quiet_start`, `quiet_end` | null | Ambos horarios deben enviarse juntos o ambos null. Sin ellos no hay periodo silencioso. |
| `time_zone` | `UTC` | Nombre IANA válido usado para convertir el instante actual al horario local. |
| `max_per_24_hours` | 4 | Entero de 0 a 20. Cero desactiva nuevas intervenciones, no el registro de métricas. |

### Horarios locales sin offset (P-13)

`quiet_start` y `quiet_end` representan horas civiles locales, sin
información de zona horaria. No se aceptan sufijos como `Z`, `+00:00`
o `-03:00`; las solicitudes que los contienen devuelven HTTP 422.

`time_zone` es la única fuente de zona horaria y debe contener un
identificador IANA válido, por ejemplo `America/Santiago`.

Para evaluar el horario silencioso, el backend convierte el instante
actual a esa zona y compara únicamente horas locales sin offset.
Esto permite respetar los cambios de horario de verano mediante
la información de la zona IANA.

No se realiza una conversión automática de horas con offset porque
el contrato no define una fecha asociada que permita resolverla.

Como protección adicional, una preferencia heredada con horas
que contienen información de zona silencia las intervenciones
en lugar de realizar comparaciones incompatibles.

Ejemplo de horario silencioso nocturno, manteniendo el resto del contrato explícito:

```json
{
  "paused_until": null,
  "quiet_start": "22:00:00",
  "quiet_end": "07:00:00",
  "time_zone": "America/Santiago",
  "max_per_24_hours": 4
}
```

Se evalúa el reloj local de la zona indicada, con su offset aplicable en ese instante; los horarios se envían como horas locales sin offset. El intervalo incluye el inicio y excluye el fin. Si inicio es menor que fin, aplica `[inicio, fin)` ese día; si inicio es mayor, cruza medianoche. Por ejemplo, 22:00–07:00 bloquea a las 22:00 y a las 06:59, y permite a las 07:00. **Inicio igual a fin produce un intervalo vacío**, no una pausa de 24 horas.

El límite cuenta intervenciones del perfil con `generated_at >= now - 24 horas`, independientemente de su estado; descartar una no libera una plaza. No es un contador que se reinicie a medianoche. Para «resto del día», el cliente debe calcular el próximo inicio de día local y enviar ese instante con zona en `paused_until`; no existe una opción textual para ello.

Pausa, horario, límite alcanzado o ausencia de preferencias impiden crear una intervención nueva, pero la métrica válida sigue guardándose con su detección. Las métricas antiguas omiten esas consultas. No se modifica una intervención que ya existe ni se elimina con el cambio de preferencias. Un replay de métrica conserva la intervención que ya estaba asociada.

`tests/test_owner_isolation.py::test_self_profile_and_preferences_update_only_authenticated_owner` cubre actualización/aislamiento y `tests/test_old_metrics.py::test_current_metrics_keep_intervention_preferences` prueba supresión al registrar métricas. Faltan pruebas dedicadas de la creación de preferencias ausentes y de todos los bordes del horario. La concurrencia del límite diario queda cubierta mediante una prueba de integración PostgreSQL con dos métricas distintas compitiendo por la última plaza disponible. No hay adaptación por feedback ni traducción acordada de las frecuencias del mockup al campo numérico.

## Resumen semanal

`GET /api/v1/summaries/weekly` requiere Bearer y devuelve `WeeklySummary` con 200. La ruta no expone parámetros para elegir periodo: toma el instante actual en UTC y calcula los siete días previos. El intervalo es `[period_start, period_end)`: inicio inclusivo y fin exclusivo. No es una semana de calendario ni cambia por `time_zone` de preferencias. `period_end` configurable existe solo en la función interna `build_weekly_summary`, para pruebas y uso interno.

| Campo | Cálculo y fecha aplicada |
| --- | --- |
| `period_start`, `period_end` | Límites UTC del intervalo. |
| `observed_usage_seconds` | Suma de `observed_duration_seconds` de métricas cuyo `window_end` cae en el intervalo. Se incluye su duración completa; no se prorratea una ventana que cruza el inicio. |
| `focus_sessions_started` | Focos cuyo `started_at` cae en el intervalo, cualquiera sea su resultado actual. |
| `focus_sessions_completed` | Focos con `outcome=completed` cuyo `ended_at` cae en el intervalo, aunque se iniciaran antes. |
| `interventions_generated` | Intervenciones automáticas cuyo `generated_at` cae en el intervalo, sin filtrar estado actual. |
| `interventions_accepted` | Eventos `accepted` de intervenciones automáticas cuyo `responded_at` cae en el intervalo. No cuenta por el estado actual. |
| `intentional_use_responses` | Eventos `intentional_use` de intervenciones automáticas por `responded_at` dentro del intervalo. |
| `feedback_false_positives` | Feedback de intervenciones automáticas actualmente marcado `false_positive=true` por `created_at`. No usa la fecha de actualización. |
| `data_note` | Nota que distingue métricas aportadas por Android y respuestas del usuario, sin conclusión clínica ni causal. |

Cada consulta se filtra por propietario. Los contadores sin datos son cero. Como inicio y finalización usan fechas distintas, completadas puede superar iniciadas en el mismo intervalo; no constituyen un porcentaje directamente. Actualizar un feedback conserva su `created_at`, por lo que el resumen puede cambiar según el valor actual del registro. No cuenta actividades/intenciones como colección propia ni mide retorno efectivo al foco, y no produce reflexión IA.

`tests/test_weekly_summary.py::test_weekly_summary_assigns_counters_to_correct_fields`, `tests/test_weekly_summary.py::test_weekly_summary_uses_inclusive_start_and_exclusive_end`, `tests/test_weekly_summary.py::test_weekly_summary_filters_every_query_by_owner` y `tests/test_weekly_summary.py::test_weekly_summary_route_preserves_response_json` verifican asignación, fronteras, filtros y contrato. El máximo de cinco consultas comprobado por `tests/test_weekly_summary.py::test_weekly_summary_performs_at_most_five_queries` no demuestra cumplimiento de una latencia en segundos.

## Paginación de colecciones

Las cinco colecciones de la siguiente tabla utilizan `limit=50` y
`offset=0` por defecto. El límite máximo por solicitud es 100.

| Operación | Orden estable |
| --- | --- |
| `GET /api/v1/intentions` | `starts_at DESC, id DESC` |
| `GET /api/v1/usage-metrics` | `window_end DESC, id DESC` |
| `GET /api/v1/interventions` | `generated_at DESC, id DESC` |
| `GET /api/v1/interventions/{intervention_id}/responses` | `responded_at ASC, id ASC`; valida propiedad del padre antes del total. |
| `GET /api/v1/privacy/consent-events` | `occurred_at DESC, id DESC`; historial paginado desde la primera solicitud. |

Cuando hay paginación, `1 <= limit <= 100` y `0 <= offset <= 2147483647`. Valores fuera de rango, fracciones, texto, parámetros vacíos o el literal `null` devuelven 422. `offset` cuenta filas a omitir, no número de página; para datos estables, la siguiente página usa `offset_actual + limit`.

Ejemplo HTTP de la forma de una página vacía fuera de rango; los números son ilustrativos:

```http
GET /api/v1/intentions?limit=2&offset=10 HTTP/1.1
Authorization: Bearer <session_token>
```

```http
HTTP/1.1 200 OK
Content-Type: application/json
X-Total-Count: 3
X-Limit: 2
X-Offset: 10

[]
```

`X-Total-Count` cuenta todas las filas propias que cumplen la consulta, antes de paginar; no el tamaño de la página. La colección vacía devuelve total 0. Una página fuera de rango devuelve `[]` con el total real y conserva límite y offset. Un 401 no expone totales; una intervención padre ajena o ausente devuelve 404 sin contarlos.

Para consultar datos y cabeceras con PowerShell, conserva `$apiBase` y `$headers` del [README](../README.md#primeras-solicitudes). Este ejemplo lee la primera página y consulta la segunda cuando el total lo permite:

```powershell
$page = Invoke-WebRequest -UseBasicParsing -Uri "$apiBase/intentions?limit=2&offset=0" -Headers $headers
$items = @($page.Content | ConvertFrom-Json)
$total = [int]$page.Headers['X-Total-Count']
$items

if ($total -gt 2) {
    Invoke-WebRequest -UseBasicParsing -Uri "$apiBase/intentions?limit=2&offset=2" -Headers $headers
}
```

### Historial completo de consentimientos

| Solicitud | Resultado |
| --- | --- |
| `GET /api/v1/privacy/consent-events` | Primera página de hasta 50 eventos. |
| `GET /api/v1/privacy/consent-events?limit=7` | Hasta 7 eventos desde offset 0. |
| `GET /api/v1/privacy/consent-events?offset=50` | Hasta 50 eventos desde offset 50. |
| `GET /api/v1/privacy/consent-events?limit=100&offset=100` | Hasta 100 eventos de la página siguiente. |

La paginación está siempre activa. Omitir `limit` aplica 50
y omitir `offset` aplica 0. Para recuperar más de 100 eventos,
el cliente debe solicitar páginas sucesivas.

`GET /api/v1/privacy/consents` conserva los tres estados fijos y
`GET /api/v1/exercises` mantiene su catálogo completo. Ninguno
de estos dos endpoints utiliza paginación.

El desempate por ID hace determinista el orden para datos sin cambios; LIMIT/OFFSET no garantiza una instantánea entre solicitudes. Inserciones o borrados concurrentes pueden desplazar filas y cambiar el total. El recorrido local de las cinco colecciones está cubierto por `tests/test_pagination.py::test_custom_pages_cover_all_rows_once_in_stable_order`; `tests/test_pagination.py::test_consent_history_pagination_with_only_one_parameter` comprueba la activación opcional. No hay una prueba PG específica de todo ese recorrido.


## BE-S22: dirección personal y contexto técnico

`GuidingIntention` expresa la dirección personal de Eunora; `Intention` conserva categoría, intervalo y estados del contexto técnico. No sustituye categorías ni habilita detección sin contexto técnico. Véanse [contratos](guiding-intentions.md) y [ADR-0005](adr/0005-guiding-intentions.md).

La activación usa el lock de perfil compartido con métricas y consentimientos; comprueba replay antes de mutar, cierra la fila vigente, hace flush y crea la siguiente. El índice único parcial impide dos vigentes por perfil. El cierre y la frecuencia se confirman en una transacción; se conserva historial, no texto libre.

`frequent`, `balanced` y `calm` asignan máximos de 4, 2 y 1 intervenciones por 24 horas (BE-10); conservan pausa, horarios y zona. Un replay no altera preferencias posteriores. No cambian score, decisión, snapshots, versión de características ni dataset de BE-S19. Ver [transición y compatibilidad](intervention-preferences.md).

Las métricas nuevas derivan `guiding_intention_id` por propietario y contención completa; cruzar un cambio produce NULL. Las existentes conservan NULL. Head al entregar BE-S22: `20261029_0008`, desde `20261025_0007`; BE-S23 agrega `20261029_0009`. BE-S20 y BE-S21 siguen pendientes.


## BE-S23: hábitos privados y cumplimiento local

`app/models/habits.py`, `app/schemas/habits.py`, `app/services/habits.py` y el router de hábitos separan esta capacidad de intenciones, métricas y detector. El perfil tiene hábitos en cascada; las realizaciones usan una FK compuesta `(habit_id, profile_id)` para asegurar propiedad en PostgreSQL. La nueva revisión es `20261029_0009`.

Las escrituras bloquean perfil antes de hábito. El fingerprint original y las restricciones únicas por clave de cliente permiten reintentos sin restaurar estados anteriores. La fecha local es única por hábito; el archivo conserva realizaciones, y el desmarcado las elimina explícitamente. PATCH valida primero toda la configuración resultante.

Tres frecuencias, máscara interna de días ISO, horario sin offset y zona IANA permiten programados y flexibles. La fecha del resumen se interpreta como calendario local de cada hábito. Dos consultas calculan estados diarios y totales semanales de lunes a domingo, incluyendo realizaciones fuera de día programado. No se versionan horarios, no se crean push ni rachas. El [contrato](habits.md) define filtros, máximos de consulta, porcentaje y semántica tras desmarcar; [ADR-0006](adr/0006-habit-storage-and-scheduling.md) expone las decisiones.

Flutter todavía debe implementar pantallas y almacenamiento local del texto. Al entregar BE-S23 los objetivos relacionados estaban pendientes; BE-S24 los incorpora; no se usan Intention ni GuidingIntention como sustitutos. Hábitos no afectan variables IA, FEATURE_VERSION, snapshots, dataset BE-S19, consentimiento ni preferencias 6/4/1. BE-S20 y BE-S21 siguen pendientes y Random Forest no está aprobado para uso real.

## BE-S24: objetivos y tareas

Los módulos `app/models/goals.py`, `app/schemas/goals.py`, `app/services/goals.py` y `app/api/routes/goals.py` implementan diez operaciones protegidas. `LocalLabelConfig` reutiliza el contrato de privacidad de hábitos. `services/ownership.py` centraliza el lock de perfil usado por objetivos, tareas y hábitos. La FK compuesta refuerza propiedad de tareas y vínculos opcionales de hábitos.

Progreso agregado para toda la página, además del listado y su total, sin N+1 ni porcentajes almacenados. Timestamps de completar/archivo del servidor. Archivo congela tareas y conserva hábitos/cumplimientos. Head al entregar BE-S24: `20261030_0010` desde `20261029_0009`. Sin cambios en detector, IA, snapshots, consentimientos ni foco. [Contrato](goals.md), [ADR-0007](adr/0007-goals-tasks-and-local-content.md).

## BE-S25: agenda local y proyecciones

AgendaItem persiste actividades personales y planificación de GoalTask; Habit se proyecta sin copias por día. La FK compuesta de tarea/propietario y un índice único parcial protegen asociaciones y planificación activa. Completar/reabrir escribe GoalTask atómicamente; el estado leído y filtrado siempre procede de la tarea. Lock común de perfil antes de filas hijas, incluido el borrado de perfil.

Cuatro consultas por lotes combinan planificaciones con tarea, hábitos, cumplimientos de semanas involucradas y backlog, independientemente del número de días. Rango inclusivo máximo 31 fechas y paginación independiente por sección con totales. Horas locales sin offset y zonas IANA; no hay conversión automática ni resolución DST. Head al entregar BE-S25: `20261102_0011`. Véanse [contrato](agenda.md) y [ADR-0008](adr/0008-local-agenda-projections-and-privacy.md).

## BE-S26: propuestas verificables y aplicación transaccional

`domain/agenda_planning.py` calcula intervalos y propuestas deterministas; el servicio
carga datos propios por lotes, firma previews sin persistirlos y aplica solo movimientos
revisados. La solicitud elige IDs movibles, sin inferencias de flexibilidad. Se mantiene
el lock común perfil→agenda, con snapshot firmado para detectar propuestas obsoletas.
`agenda_replan_applications` registra recibos idempotentes en la misma transacción;
head lineal `20261102_0012`. No cambia la semántica de tareas, hábitos ni intenciones.
Véanse los [contratos y límites de BE-S26](agenda.md#replanificación-revisable-be-s26).

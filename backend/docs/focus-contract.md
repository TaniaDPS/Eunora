# P-04 — Contrato backend de foco

Fecha: **7 de noviembre de 2026**. Amplía los contratos de
[inicio idempotente](focus-start-idempotency.md) e
[invariantes de intención](focus-intention-invariants.md). Conserva las rutas
existentes y no requiere cambiar el frontend en esta tarea.

## Lectura y recuperación

Todas las rutas requieren Bearer anónimo y aplican propietario desde la credencial.
Un ID ajeno o inexistente devuelve el mismo 404.

| Operación | Resultado |
| --- | --- |
| `POST /focus-sessions` | 201 al crear, 200 al repetir la misma clave y contenido, 409 ante otra sesión sin finalizar o contenido diferente. |
| `GET /focus-sessions/active` | Sesión sin finalizar, incluidas pausas y descansos; 404 si no existe. |
| `GET /focus-sessions` | Historia paginada, orden `started_at DESC, id DESC`. |
| `GET /focus-sessions/{id}` | Detalle propio, con fase y duración efectiva. |
| `GET /focus-sessions/{id}/events` | Historia de eventos paginada, por secuencia ascendente. |
| `POST /focus-sessions/{id}/events` | 201 al registrar, 200 al repetir la misma clave y contenido. |
| `PATCH /focus-sessions/{id}/finish` | Finalización/abandono, con replay recuperable si incluye clave. |

Las colecciones conservan `limit=50`, máximo 100, `offset` y cabeceras
`X-Total-Count`, `X-Limit`, `X-Offset`. La historia admite `client_focus_id` UUID,
`outcome` (`active`, `completed`, `abandoned`), `started_from` inclusivo y
`started_until` exclusivo. Los instantes requieren zona; un rango invertido da 422.
La búsqueda por clave permite recuperar un alta cuya respuesta se perdió.

El POST conserva categoría, taxonomía, duración e intención técnica opcional. Añade
una referencia opcional: `goal_task_id` **o** `agenda_item_id`, propios y disponibles.
No admite ambas. Una planificación de tarea exige también tarea/objetivo disponibles.
Las FK compuestas impiden asociar recursos de otro propietario. El replay de creación
se resuelve antes de revalidar recursos luego archivados; cambiar la referencia con
la misma clave da 409. Finalizar foco no completa automáticamente la tarea.

## Eventos y fases

Ejemplo: `{"client_event_id":"UUID","action":"pause"}`. `occurred_at` es opcional:
si se omite, el servidor fija el instante inicial y lo conserva en el replay.

| Fase actual | Acción | Fase siguiente |
| --- | --- | --- |
| `work` | `pause` | `paused_work` |
| `paused_work` | `resume` | `work` |
| `work` | `start_rest` | `rest` |
| `rest` | `pause` | `paused_rest` |
| `paused_rest` | `resume` | `rest` |
| `rest` | `end_rest` | `work` |
| Cualquiera sin finalizar | `/finish` | `ended` |

`outcome=active` sigue significando **sin finalizar**, también estando pausado.
Se conserva su índice único por perfil. Una acción fuera de la tabla da 409.
El inicio genera un evento `start`; el cierre registra `completed` o `abandoned`.
Cada evento expone clave, secuencia, acción, fase posterior, instante del evento e
instante de recepción. Se conservan solo datos técnicos, sin títulos ni notas.

Los cambios comparten el lock de perfil de métricas/consentimientos e inicios.
La clave de evento es única por perfil, también entre sesiones y cierres. Su replay
idéntico se resuelve antes de validar la fase actual; no vuelve a aplicar la transición.
Otro contenido con esa clave da 409. La secuencia es única por sesión.

Los instantes deben estar entre el inicio y la hora actual del servidor. Se tolera
un adelanto del reloj del dispositivo de hasta **2 segundos**, guardando la hora
del servidor en vez de un límite futuro; un adelanto mayor sigue dando 422.
El fingerprint conserva el cuerpo original para que el replay no cambie de identidad.
Deben llegar en orden cronológico; tiempos iguales se
ordenan por secuencia y no agregan duración. Un evento anterior al inicio da 422;
un retroceso respecto del último evento da 409. Offsets distintos que representan
el mismo instante se consideran el mismo contenido.

La cola futura debe sincronizar eventos antes de enviar métricas del intervalo.
Una pausa/cierre atrasado no puede cambiar intervalos ya usados por métricas
aceptadas: si precede su último `window_end`, da 409. El reintento idéntico de un
evento ya registrado conserva su respuesta incluso después de métricas o del cierre.

## Fin recuperable y compatibilidad

Ejemplo: `{"outcome":"completed","client_finish_id":"UUID"}`.
Puede incluir `ended_at` con zona para recuperar un cierre offline; ese campo exige
la clave. Un replay con la misma clave/cuerpo devuelve el cierre confirmado; otro
contenido devuelve 409. Se comparte el espacio de claves con los eventos de esa persona.
Conservar el cuerpo completo al reintentar, incluido si se omitió el instante.

El cuerpo anterior, solo `outcome`, sigue aceptado para clientes existentes.
Sin clave, un segundo cierre conserva su 409 histórico y no cambia el resultado.
No se declara ese modo recuperable. No se reabre una sesión finalizada.

## Tiempo efectivo y contexto de métricas

`phase` informa el estado del temporizador. `effective_duration_seconds` suma
únicamente intervalos `work`, con precisión de microsegundos y redondeo hacia abajo
al final. En una sesión en curso incluye el intervalo abierto hasta la consulta;
en una sesión finalizada usa el cierre persistido. Nunca suma pausas/descansos.
**10 minutos de trabajo + 5 de pausa + 10 de trabajo = 1.200 segundos efectivos.**
La duración declarada es un plan; no recorta la duración efectiva registrada.

Para sesiones `focus-v1`, una ventana de métricas debe caber entera en **un**
intervalo de trabajo respaldado por eventos, dentro de los límites de la sesión.
`planned_duration_seconds` conserva el plan declarado, que puede representar un
bloque individual; el trabajo acumulado no invalida ventanas de bloques posteriores.
Una ventana durante pausa/descanso o que cruza una transición se guarda con contexto insuficiente,
sin intervención. Las capturas retrasadas pueden usar un intervalo histórico completo.
Si existe intención técnica, su intervalo/categoría/taxonomía siguen aplicando:
la ventana no puede empezar antes de `starts_at`; `ends_at = null` representa
una intención abierta y el límite superior solo se aplica cuando tiene valor.
Pausar no amplía una intención con término. Se conserva la abstención de focos abandonados.
No se agregan variables ML ni se modifican snapshots históricos.

## Migración y sesiones anteriores

Head **`20261107_0016`**, desde `20261107_0015`: añade la tabla `focus_events`,
tres columnas nullable de foco (versión y referencias), unicidades de propietario
y FK compuestas. No genera eventos ni duraciones para registros anteriores.

Los inicios nuevos usan `timing_version=focus-v1`. Los anteriores conservan
versión null y duración efectiva null; mantienen el contexto heredado mientras
no reciban nuevos eventos. Al registrar un evento/cierre pasan a `legacy-partial`:
se conoce la nueva fase, pero el total sigue siendo desconocido y las métricas
se abstienen al carecer de una historia de trabajo completa. El cierre sigue permitido.

El downgrade elimina los eventos, referencias y versión nuevos, conservando las
sesiones y sus resultados. No preserva el historial agregado por esta migración.
Readiness/configuración/CI requieren la revisión nueva; un `.env` anterior debe
actualizar `EXPECTED_DB_REVISION` al migrar. El grafo de borrado del perfil incluye
eventos y referencias mediante las cascadas existentes.

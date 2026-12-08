# BE-15 · Contenido sincronizado entre dispositivos

BE-15 amplía [BE-5](be5-synced-titles.md) en las rutas existentes. La API
valida la sesión activa, la cuenta registrada y la propiedad del recurso.
Flutter debe aplicar la elección informada antes de enviar contenido
personalizado, incluida la carga desde instalaciones anteriores.

## Campos y rutas

Todas las rutas usan `/api/v1` y el token Bearer de la sesión activa.

| Colección para POST y GET | Detalle para GET y PATCH | Campos de BE-15 |
| --- | --- | --- |
| `/goals` | `/goals/{goal_id}` | `category`, `timeframe`. `title` sigue el contrato de BE-5. |
| `/goals/{goal_id}/tasks` | `/goals/{goal_id}/tasks/{task_id}` | `title`. |
| `/habits` | `/habits/{habit_id}` | `category`. `title` sigue el contrato de BE-5. |
| `/agenda/items` | `/agenda/items/{agenda_item_id}` | `title`, `category` y `goal_id` para `personal_activity`. `estimated_duration_minutes` para actividades o planificaciones de tarea sin intervalo. |

Las categorías de interfaz son `wellbeing`, `study`, `personal`, `work` y
`other`. Flutter debe mapear las etiquetas de hábito `Bienestar`, `Estudio`,
`Personal`, `Trabajo` y `Otro` a esos valores. Los títulos siguen la validación
BE-5 de 1 a 200 puntos de código Unicode y requieren texto distinto de espacios.
`timeframe` admite `thisWeek`, `thisMonth`, `date`, `noDate` y `continuous`.
El modo `date` requiere una fecha civil `YYYY-MM-DD`. Los demás devuelven
`"date": null`. Un modo `noDate` representa una elección distinta de un
`timeframe` ausente. Los plazos relativos conservan su modo original.

Cuerpos completos de ejemplo para crear las cuatro entidades.

```http
POST /api/v1/goals
{"client_goal_id":"11111111-1111-4111-8111-111111111111","label_kind":"custom_local","title":"Preparar examen","category":"study","timeframe":{"mode":"date","date":"2026-12-18"}}

POST /api/v1/goals/{goal_id}/tasks
{"client_task_id":"22222222-2222-4222-8222-222222222222","label_kind":"custom_local","position":0,"title":"Resolver ejercicios"}

POST /api/v1/habits
{"client_habit_id":"33333333-3333-4333-8333-333333333333","label_kind":"custom_local","title":"Leer","category":"study","frequency_type":"daily","time_zone":"America/Santiago"}

POST /api/v1/agenda/items
{"client_agenda_item_id":"44444444-4444-4444-8444-444444444444","source_kind":"personal_activity","label_kind":"custom_local","scheduled_date":"2026-12-09","time_zone":"America/Santiago","title":"Ordenar materiales","category":"personal","estimated_duration_minutes":25}
```

La creación devuelve `201`. Enviar el mismo UUID de cliente y cuerpo de
creación devuelve `200` con el estado actual. Cambiar el contenido de esa
creación manteniendo el UUID devuelve `409`. Los campos nuevos omitidos o
nulos conservan el fingerprint de la creación anterior al cambio. Las
ediciones y cargas históricas conservan el fingerprint original.

## Edición y recuperación histórica

Enviar `If-Match` con el `updated_at` visto al comenzar la edición, sin
redondear la fecha ni sustituirla por una versión leída al reintentar.

```http
PATCH /api/v1/goals/{goal_id}
If-Match: "2026-12-07T15:00:00.123456Z"

{"category":"work","timeframe":{"mode":"thisMonth"}}
```

Omitir un campo conserva su valor. `title: null` también conserva su valor,
como en BE-5. Para borrar categoría, plazo, vínculo de actividad o estimación,
enviar `null` con `If-Match`. Las lecturas de objetivo, hábito y Agenda
incluyen `cleared_content_fields`. Cada campo de esa lista fue borrado
deliberadamente. Por ejemplo, `{"goal_id": null}` desvincula una actividad
personal y añade `goal_id` a la lista. Una edición posterior con un valor
retira la marca. Se mantienen los estados y los IDs de los recursos.

Para recuperar datos históricos, usar el ID de servidor en la ruta y enviar
`content_if_missing` como único campo del cuerpo, con los valores reales
que conserva el dispositivo original. El servidor rellena solo campos
ausentes sin marca de borrado. El cuerpo acepta los campos de cada fila de
la tabla y, para objetivos y hábitos, el título de BE-5.

```http
PATCH /api/v1/goals/{goal_id}/tasks/{task_id}

{"content_if_missing":{"title":"Resolver ejercicios"}}
```

La carga puede omitir `If-Match` y devuelve `200` con el estado vigente. Un
reintento que no cambia datos conserva la versión. Sigue disponible
`{"title_if_missing":"Resolver ejercicios"}` como cuerpo independiente.
Dos escrituras con la misma versión se arbitran bajo el bloqueo del
propietario. Un contenido ya editado o borrado prevalece frente a una carga
histórica. Los recursos archivados conservan el contenido para lectura y
exportación y devuelven `409` al intentar actualizarlo.

| Respuesta | Acción del cliente |
| --- | --- |
| `401` | Detener el envío y recuperar la sesión del mismo perfil. |
| `403 account_required` | Conservar el contenido en el dispositivo. |
| `404` | El recurso o vínculo está ausente o pertenece a otro perfil. Consultar la lista vigente antes de modificar la referencia. |
| `409` | Recargar y reconciliar versión, estado de archivo o conflicto del UUID. Si se perdió una respuesta, comprobar primero si la edición quedó aplicada. |
| `422` | Corregir el formato, el dato, la cabecera o la combinación de campos. |

## Agenda y proyecciones

- Las actividades personales pueden asociarse a un objetivo disponible del
  mismo propietario. El archivo del objetivo conserva ese vínculo histórico
  de Agenda. Una actividad activa puede desvincularse con `goal_id: null`.
  Los hábitos y mensajes siguen el comportamiento de BE-4 al archivar un
  objetivo.
- El contenido de una tarea planificada viene de `task.title` y del objetivo
  referenciado por `task.goal_id`. Las tareas pendientes se leen en
  `unplanned_tasks`. Los hábitos proyectados incluyen el título y la categoría
  del hábito en `scheduled_habits`, `unscheduled_habits` o
  `flexible_habits`. Leer estas secciones en `GET /agenda/day?date=YYYY-MM-DD`,
  `/agenda/range?from=YYYY-MM-DD&to=YYYY-MM-DD` o `/agenda/unscheduled`.
- `estimated_duration_minutes` es un entero entre 1 y 1439. Se puede aportar
  cuando el elemento carece de intervalo. En un PATCH que quita ambas horas
  se puede aportar la estimación en el mismo cuerpo. Si ya hay inicio y fin,
  la duración que se muestra y replantea se calcula del intervalo. Una
  estimación anterior se conserva al planificar y replanificar. Una carga
  histórica omite la estimación de un elemento que ya adquirió horario.
- `POST /agenda/items/{agenda_item_id}/replace` sigue usando
  `expected_updated_at` y las reglas de reemplazo de una tarea por otra.
  Omitir la estimación hereda la del elemento anterior, incluida su marca de
  borrado. Para una planificación nueva sin horas se puede aportar otra
  estimación. Un `null` explícito borra la estimación heredada y participa
  en el fingerprint del reemplazo.

## Pasos para Tania y Facundo antes de habilitar envíos

1. Actualizar la política y el aviso de Google en `auth_account_widgets.dart`,
   la vinculación del perfil anónimo, la elección de cuenta en onboarding
   y el resumen de privacidad de Perfil. Explicar los campos, la finalidad,
   la carga histórica, la exportación y el borrado. Registrar una elección
   informada, desactivada por defecto y específica para sincronizar
   contenido. El consentimiento para métricas de uso tiene su propia
   finalidad.
2. Completar BE-5 en las lecturas y escrituras de Flutter. En la base
   `b8bc024eaae4133ae285706575f7f26ecf572e80`, `LocalContent.readLabel` aún
   ignora los títulos remotos, y los repositorios de objetivos y hábitos
   omiten enviarlos. Ajustar también `ApiAgendaStore` para leer títulos y
   categorías remotas de las tres fuentes. Mostrar primero el valor remoto,
   respetar las marcas de borrado y usar caché local o catálogo solo cuando
   el campo permanezca desconocido.
3. Leer el contenido original con `LocalContent.read` para el perfil
   activo y con los IDs de cliente `client_goal_id`, `client_task_id`,
   `client_habit_id` y `client_agenda_item_id`. Conservar el ID de servidor
   para el PATCH. Convertir la fecha local a `YYYY-MM-DD`, y subir
   `duration_minutes` como estimación solo si falta el intervalo. Evitar
   enviar los textos de respaldo o los valores inventados por el lector.
   Si el original se perdió, el campo sigue ausente.
4. Congelar el cuerpo, el UUID, la versión observada y el perfil en la cola
   durable. Verificar el perfil y la autorización al enviar y reintentar.
   Expresar de forma específica la excepción de `If-Match` para los
   cuerpos de carga histórica. Preservar la exclusión de textos personales
   de logs y telemetría del cliente.
5. Crear las cuatro entidades en A, cargar al menos un registro histórico
   y entrar en B con la misma cuenta desde una instalación limpia. Revisar
   títulos, categorías, plazos y Agenda. Editar y borrar en B, reintentar la
   carga histórica desde A y comprobar que no reaparezcan valores. Repetir
   con otra cuenta y con un perfil sin cuenta.

## Migración y privacidad operativa

Aplicar Alembic `20261207_0031` desde `20261207_0030`. Las columnas nuevas
son anulables y no se rellenan en la migración. El downgrade descarta los
datos nuevos y las marcas de borrado. Conserva UUID, relaciones previas,
fingerprints e historial, incluidos los títulos de objetivos y hábitos de
BE-5. Un cliente anterior puede obtener `409` si intenta reintentar una
creación o un reemplazo cuyo fingerprint incluía campos de BE-15.

El contenido sincronizado aparece en la exportación privada del perfil,
incluidos los registros archivados. La eliminación del perfil incluye
estos datos mediante las cascadas existentes. La firma de replanificación
mantiene la estructura previa y excluye los nuevos campos, incluso dentro
de la tarea anidada. Cambiar una fila que participa en la firma puede
invalidar una vista previa por el cambio de versión. Los títulos y demás
campos nuevos quedan fuera de los logs de solicitudes, la telemetría y
los datasets y predictores de ML.

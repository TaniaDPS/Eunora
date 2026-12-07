# BE-S23: hábitos y registro de cumplimiento

## Frontera y privacidad

`Habit` contiene configuración estructurada, identidad, propietario y timestamps.
`HabitCompletion` contiene UUID de cliente y servidor, propietario, hábito, fecha local
y registro UTC del servidor. Un hábito puede tener un `title` sincronizado en una
cuenta registrada según [el contrato BE-5](be5-synced-titles.md). Flutter conserva
localmente los títulos de perfiles anónimos y resuelve las claves `preset` mediante
el catálogo. `wellbeing.read_book.v1` ilustra el formato de una clave.

`label_kind=preset` requiere `label_key` de 1–64 caracteres con patrón
`^[a-z][a-z0-9]*(?:[._-][a-z0-9]+)*$`. `custom_local` exige NULL u omisión.
Los cuerpos públicos usan `extra="forbid"`. `profile_id`, timestamps, `name`,
`description`, `habit_text` y campos desconocidos reciben 422 sin reproducir
sus valores en respuestas ni logs.

## Operaciones

Todas requieren Bearer anónimo. Los recursos ajenos e inexistentes producen el mismo
404. Ninguna respuesta contiene `profile_id` o el fingerprint interno.

| Operación bajo `/api/v1` | Contrato |
| --- | --- |
| POST `/habits` | 201 nuevo; 200 replay de creación; 409 UUID reutilizado con otro contenido |
| GET `/habits` | Lista paginada, `state=active/inactive/all`, predeterminado `all`; siempre excluye archivados |
| GET `/habits/{habit_id}` | Detalle propio, incluso inactivo o archivado |
| PATCH `/habits/{habit_id}` | Edición parcial validada como configuración completa; archivado devuelve 409 |
| DELETE `/habits/{habit_id}` | Archivo lógico idempotente; 204 sin cuerpo; desactiva sin borrar realizaciones |
| POST `/habits/{habit_id}/completions` | 201 nuevo; 200 replay; 409 duplicado o conflicto; 422 fecha futura local |
| DELETE `/habits/{habit_id}/completions/{completed_on}` | Desmarcado idempotente, 204 sin cuerpo |
| GET `/habits/{habit_id}/completions` | Historial propio paginado, incluso tras archivar |
| GET `/habits/daily-summary?date=YYYY-MM-DD` | Resumen con fecha local requerida, ruta estática anterior al UUID |

Las escrituras reutilizan cuotas compartidas: `habit-write=120/hora` y
`habit-completion-write=240/hora` cuando el limitador está activo. Respuestas 429 y 503
siguen el contrato común. Los errores funcionales y ambos éxitos de POST están en OpenAPI.

Ejemplo de creación:

```json
{
  "client_habit_id": "17d21443-9a30-45ec-8c19-d38f87470f4b",
  "label_kind": "preset",
  "label_key": "wellbeing.read_book.v1",
  "frequency_type": "specific_days",
  "days_of_week": [1, 3, 5],
  "scheduled_time": "08:30:00",
  "time_zone": "America/Santiago",
  "is_active": true
}
```

Ejemplo de cumplimiento:

```json
{
  "client_completion_id": "da747a9b-aab5-4bb2-b940-6d44f151b673",
  "completed_on": "2026-10-28"
}
```

## Frecuencia, horarios y edición

| frequency_type | Configuración | Objetivo semanal |
| --- | --- | --- |
| daily | `days_of_week` y `times_per_week` NULL u omitidos | 7 |
| specific_days | Días ISO únicos, lista no vacía; lunes=1, domingo=7; sin times_per_week | Número de días |
| times_per_week | Entero 1–7; sin días específicos | Valor elegido; hábito flexible |

El HTTP devuelve días ordenados. Internamente se guardan en una máscara de siete bits;
los bools y cadenas no se aceptan como días/cantidades. Horario NULL significa «Sin
horario». Un horario presente es una hora local sin offset, acompañado de zona IANA
válida; `+03:00` o `08:30:00Z` no sustituyen esa configuración. No se envían push.

PATCH permite campos de configuración, `is_active` y, para cuentas registradas,
operaciones de título. Usa `exclude_unset` y valida el estado resultante antes de
escribir. Para cambiar de specific_days a
times_per_week deben enviarse `days_of_week: null` y la cantidad semanal. Cambiar a
custom_local requiere limpiar `label_key`. Una actualización inválida no cambia datos.
No se editan UUID de creación, propietario, archivo ni timestamps. El archivo no se
puede revertir por PATCH o replay: una nueva configuración requiere otro hábito.

## Idempotencia, locks e integridad

La creación conserva un hash canónico inmutable de su solicitud original, con días
ordenados y valores predeterminados explícitos. El mismo UUID por propietario solo
acepta la solicitud original: devuelve el estado actual sin revertir ediciones,
reactivar ni desarchivar. La misma clave en otro perfil es independiente.

Las escrituras bloquean primero el perfil y luego el hábito propio cuando corresponde.
Así se serializan UUID de cumplimiento incluso entre hábitos distintos. PostgreSQL
impone unicidad `(profile_id, client_habit_id)`, `(profile_id, client_completion_id)`
y `(habit_id, completed_on)`. Una FK compuesta a `(habits.id, habits.profile_id)` impide
que una escritura directa asocie una realización al hábito de otro dueño.

El replay de cumplimiento compara hábito y fecha antes de validar si sigue activo.
No crea una realización nueva para un hábito inactivo/archivado. Otro UUID para una
fecha ya realizada devuelve 409, sin duplicar. Se admite realizar en días no programados.
La fecha máxima se calcula con el instante UTC del servidor convertido a la zona actual
del hábito; nunca con la fecha UTC sin conversión. Se permiten registros retroactivos.

Desmarcar elimina explícitamente ese cumplimiento y conserva la configuración del hábito.
La idempotencia de su UUID dura mientras existe ese registro: tras desmarcar, un POST
es una nueva operación y Flutter debe generar otro UUID. No se implementa un ledger de
solicitudes eliminadas ni un historial de desmarcados. Archivar, en cambio, conserva
todos los cumplimientos. Eliminar el perfil los elimina junto con sus hábitos en cascada.

## Listas y resumen diario/semanal

Paginación común: limit=50, máximo 100; offset=0; cabeceras `X-Total-Count`, `X-Limit`,
`X-Offset`. Hábitos: `created_at DESC, id DESC`; cumplimientos: `completed_on DESC, id DESC`.
Historial admite `from` y `to` inclusivos, ordenados, máximo **366 fechas**. Si falta `to`,
usa hoy en la zona del hábito; si falta `from`, usa los 89 días previos al término.

La fecha requerida del resumen se interpreta como fecha de calendario **local a cada
hábito**, no como medianoche UTC que deba convertirse. Cada elemento incluye su zona
y horario; las realizaciones ya guardan fechas locales. Flutter debe elegir la fecha
que presenta y todavía debe implementar las pantallas y persistencia del texto local.

- `scheduled_habits`: daily y specific_days que incluyen ese día ISO.
- `flexible_habits`: todos los times_per_week activos, incluso si ya cumplieron el objetivo.
- Solo participan hábitos activos y no archivados.
- Cada elemento incluye `completed_on_date`, `completed_this_week` y `target_this_week`.
- La semana es lunes a domingo e incluye días de otro año calendario cuando corresponde.
- Una realización fuera del día programado cuenta en el total semanal; no convierte
  ese día en programado ni agrega artificialmente el hábito al resumen de ese día.
- `total_habits` es scheduled+flexible. `completed_habits` cuenta cuáles tienen registro
  en la fecha consultada; el porcentaje es entero, redondeado al más cercano con .5 hacia
  arriba, y 0 cuando no hay hábitos. No es el porcentaje del objetivo semanal.
- El total semanal no se limita artificialmente al objetivo: un hábito flexible puede
  superar su meta. No se inventan realizaciones en fechas vacías ni se calculan rachas.

El resumen usa dos consultas por perfil, sin consultas por cada hábito. Emplea la
configuración actual: cambiar frecuencia/zona no reescribe fechas históricas, pero puede
cambiar los objetivos o la selección de un resumen histórico. No existe versionado de
configuraciones históricas. El resumen no está paginado; la historia y listas sí lo están.

## Migración y límites

Migración propia BE-S23: `20261029_0009`, desde `20261029_0008`. Crea solo `habits` y
`habit_completions`, índices, checks y FK; sin backfill. Downgrade retira esas tablas,
descarta únicamente datos BE-S23 y conserva datos anteriores, snapshots y relaciones.

BE-S24 incorpora `goal_id` opcional y nullable hacia objetivos propios; [contrato y compatibilidad](goals.md). Head vigente: `20261030_0010`. No hay relación con `Intention` o `GuidingIntention`. No se alteran consentimientos, preferencias, frecuencias
6/4/1 de BE-S22, detector, score, características, FEATURE_VERSION, snapshots, artefactos
o dataset BE-S19. Hábitos no son variables de IA; BE-S20 y BE-S21 siguen pendientes y
Random Forest no está aprobado para uso real.

Pruebas locales: `tests/test_habits.py`; integración: `tests/integration/test_habits.py`.
PostgreSQL, locks y migraciones reales se validan exclusivamente por el CI del PR.
La recolección de casos y la inspección de `alembic heads` no equivalen a ejecutarlos.

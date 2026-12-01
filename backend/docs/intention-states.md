# BE-S02 — Estados y servicio de intenciones

Alcance BE-S22: `Intention` sigue siendo el contexto técnico y temporal del detector. La dirección personal de Eunora usa `GuidingIntention`, entidad separada; véase [ADR-0005](adr/0005-guiding-intentions.md).

`app/services/intentions.py` concentra la búsqueda por UUID y propietario, el
bloqueo de actualización, la combinación de campos parciales, las validaciones,
la mutación y `commit`/`refresh` asíncronos. GET reutiliza la búsqueda sin bloqueo;
PATCH delega al servicio.

## Estados

| Estado almacenado | PATCH a `planned` | PATCH a `completed` | PATCH a `cancelled` | Cambiar datos | `{}` |
|---|---|---|---|---|---|
| `planned` | 200 | 200 | 200 | 200 | 200 |
| `completed` | 409 | 409 | 409 | 409 | 200 |
| `cancelled` | 409 | 409 | 409 | 409 | 200 |

Las respuestas 200 suponen datos válidos. Los estados terminales rechazan cualquier
cuerpo no vacío, incluso uno que repita el estado o los valores actuales. Una
actualización vacía conserva todos los valores y timestamps. Se confirma la
transacción también en ese caso para liberar el bloqueo de la fila.

No hay estados nuevos ni transiciones automáticas por horario. Una intención
`planned` puede actualizar sus datos y finalizarse en una misma solicitud.

## Bloqueo y validación

La consulta de PATCH filtra conjuntamente `intention_id` y `profile_id`, y usa
`SELECT ... FOR UPDATE`. `populate_existing=True` recarga los valores aunque la
sesión ya contenga esa intención, evitando validar un estado antiguo después de
que otra transacción la haya finalizado.

El servicio verifica el estado antes de modificar la intención o validar fechas
combinadas. Los conflictos usan `ConflictError`; una solicitud rechazada no
muta el objeto ni confirma cambios. La dependencia de base de datos cierra la
sesión y libera la transacción cuando falla la solicitud.

## Contrato HTTP

Se conserva `PATCH /api/v1/intentions/{intention_id}` con Bearer anónimo y el
esquema público `IntentionRead`. BE-S01 conserva `exclude_unset`, `ends_at: null`,
categoría y versión juntas, campos internos prohibidos y el esquema OpenAPI sin
nullable para campos que rechazan null explícito.

- `200`: actualización válida o cuerpo vacío.
- `401`: credencial anónima ausente, inválida o revocada.
- `404`: intención inexistente o ajena, con el mismo cuerpo de error.
- `409 conflict`: actualización no vacía de una intención terminal.
- `422 validation_error`: cuerpo inválido o fechas combinadas inconsistentes en
  una intención `planned`. La validación Pydantic del cuerpo ocurre antes de la
  ejecución del servicio, también para intenciones terminales.

## Pruebas

La suite de API conserva los casos de BE-S01 y agrega la matriz de estados,
inmutabilidad ante 409, cuerpos vacíos y comprobación de SQL con `FOR UPDATE`.
La suite PostgreSQL comprueba persistencia desde otra sesión, estados terminales,
timestamps de operaciones vacías y recarga de una intención previamente leída
antes de que otra transacción la finalice.

Ejecuta integración dentro del contenedor `api` mediante los comandos del README,
con una base exclusiva terminada en `_test`; PostgreSQL no publica 5432 al host.

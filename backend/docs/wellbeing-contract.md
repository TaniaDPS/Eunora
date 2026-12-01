# P-12 — Historial optativo de ánimo y energía

El propósito `wellbeing_history`, aviso inicial `wellbeing-v1`, permite conservar
valoraciones declaradas por la persona para su historia propia. Es independiente
del procesamiento de uso y de entrenamiento. No habilita inferencias emocionales,
intervenciones ni variables ML. La nota libre permanece en Flutter.

## Contrato

Todas las rutas requieren Bearer; la propiedad se deriva de la sesión.

| Método y ruta `/api/v1` | Semántica |
| --- | --- |
| `PUT /wellbeing-check-ins/{uuid}` | UUID cliente por perfil; crea o reproduce idéntico (201); reutilizar con cambios da 409. Requiere consentimiento vigente, incluso para replay. |
| `GET /wellbeing-check-ins` | Historia propia, rango UTC `[since, until)`, máximo 90 días. Orden descendente por instante/UUID. |
| `GET /wellbeing-check-ins/{uuid}` | Detalle propio; ausente/ajeno/vencido da 404. |
| `GET /wellbeing-check-ins/export` | Mismo rango/paginación; `{schema_version: "wellbeing-v1", check_ins: [...]}`. |
| `DELETE /wellbeing-check-ins/{uuid}` | Borrado físico propio, idempotente: 204 también ausente/ajeno, sin revelar existencia. |

Entrada: `recorded_at` con offset, `time_zone` IANA, `mood` y `energy` enteros
estrictos 1–5. Se rechazan booleanos, strings numéricos, notas y campos adicionales.
El UUID está en la ruta y sale como `id`. No se acepta `profile_id` del cliente.
La fecha debe estar dentro de los últimos 90 días, con tolerancia futura de 2 s.
No se reconstruyen instantes ni zonas a partir de la configuración actual.

Historia y exportación tienen `limit` (50 por defecto, máximo 100), `offset` y
cabeceras `X-Total-Count`, `X-Limit`, `X-Offset`. Una exportación completa requiere
todas las páginas. Sin rango se consultan los últimos 90 días. Revocar impide
nuevas escrituras, pero permite consultar, exportar y eliminar la historia existente.
Los valores vencidos no aparecen en lecturas aunque la limpieza esté retrasada.

Las escrituras y los eventos de consentimiento usan el mismo lock de perfil para
serializar revocación, concurrencia y borrado. El borrado del perfil elimina la tabla
por FK `ON DELETE CASCADE`. No se exportan credenciales, perfil interno ni consentimientos
de terceros. La exportación integral del resto del producto pertenece a P-17.

## Flutter

En modo API el almacenamiento se particiona por servidor y perfil. En modos
locales se particiona por modo. Se conserva UUID/instante/zona/valores/nota antes
del envío opcional. Guardar sin compartir no hace solicitudes de bienestar.

Cada registro exige elegir compartir sus números después de leer el aviso actual;
conceder el propósito no envía retroactivamente registros locales. La cola conserva
payload e identificador tras respuesta perdida y comprueba la confirmación remota.
Una revocación o un nuevo evento de concesión cancela el envío pendiente anterior;
reintentar nunca concede por sí solo el propósito. Un error mantiene visible el
registro local y el estado pendiente. Los borrados pendientes solo conservan UUID,
y se reintentan aun después de revocar. Se conserva la posibilidad de borrado remoto
si una escritura perdió su respuesta.

Bienestar → Gestionar registros permite consultar todas las páginas del servidor,
combinar por UUID sin sustituir notas, revisar estado, borrar cualquier fecha y
copiar un JSON. La exportación del dispositivo funciona sin red; la exportación
combinada primero recupera la historia remota y falla explícitamente si no puede
obtenerla. Incluir notas exige una elección adicional y no las transmite a la API.
La zona del nuevo registro usa `EUNORA_TIME_ZONE` (predeterminada America/Santiago),
igual que la configuración existente de la app; no se afirma detección automática.

## Migración y retención

Head `20261110_0019`, desde P-11 `20261110_0018`: añade tabla/índices y amplía la
restricción de propósitos de consentimiento; sin backfill ni concesión implícita.
Configurar `EXPECTED_DB_REVISION=20261110_0019`; el aviso puede versionarse mediante
`WELLBEING_NOTICE_VERSION`. Downgrade elimina check-ins y eventos del propósito
nuevo, preservando los recursos y consentimientos anteriores.

La política remota es 90 días desde `recorded_at`. Docker Compose inicia
`wellbeing-retention` después de migrar: limpia al iniciar y cada 24 h, reintentando
fallos en una hora sin registrar valores personales. Otros despliegues deben
ejecutar diariamente `python -m scripts.purge_wellbeing` o mantener su proceso
`--daily`. Las notas/registros locales permanecen hasta borrado explícito del
registro/datos de app; no se promete recuperación tras desinstalar. El borrado local
integral del perfil y los respaldos se completan con P-17.

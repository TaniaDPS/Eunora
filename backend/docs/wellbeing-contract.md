# P-12 — Historial optativo de ánimo y energía

El propósito `wellbeing_history`, aviso vigente `wellbeing-v2`, permite conservar
valoraciones declaradas por la persona para su historia propia. Es independiente
del procesamiento de uso y de entrenamiento. No habilita inferencias emocionales,
intervenciones ni variables ML. La nota libre permanece en Flutter.

## Contrato

Todas las rutas requieren Bearer; la propiedad se deriva de la sesión.

| Método y ruta `/api/v1` | Semántica |
| --- | --- |
| `PUT /wellbeing-check-ins/{uuid}` | UUID cliente por perfil; crea o reproduce idéntico (201); reutilizar con cambios da 409. Requiere la misma concesión vigente al capturar y recibir, incluso para replay. |
| `GET /wellbeing-check-ins` | Historia propia, rango UTC `[since, until)`, máximo 90 días. Orden descendente por instante/UUID. |
| `GET /wellbeing-check-ins/{uuid}` | Detalle propio; ausente/ajeno/vencido da 404. |
| `GET /wellbeing-check-ins/export` | Mismo rango/paginación; `{schema_version: "wellbeing-v1", check_ins: [...]}`. |
| `DELETE /wellbeing-check-ins/{uuid}` | Borrado físico propio, idempotente: 204 también ausente/ajeno, sin revelar existencia. |

Entrada: `recorded_at` con offset, `time_zone` IANA, `mood` y `energy` enteros
estrictos 1–5, `consent_event_at` (instante del evento de concesión obtenido del GET de consentimientos) y `consent_notice_version`. Ambos datos de autorización se validan bajo el lock del perfil: deben coincidir con la última concesión vigente y su instante no puede ser posterior a `recorded_at`. No se almacenan en check-ins ni se incluyen en lecturas/exportaciones. Se rechazan booleanos, strings numéricos, notas y campos adicionales.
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
del envío opcional. Guardar fija el instante de captura antes de cualquier espera, conserva el registro local y consulta el consentimiento. Solo se comparte si la concesión es anterior o simultánea a la captura.

La autorización se gestiona desde onboarding y Privacidad. Al guardar se consulta
el consentimiento vigente y solo se envían los nuevos registros autorizados.
Guardar nunca concede ni renueva el propósito. Si no se puede comprobar el
consentimiento, el registro queda local sin cola de envío. Conceder el propósito
no envía retroactivamente registros locales. La cola conserva
payload e identificador tras respuesta perdida y comprueba la confirmación remota.
Una revocación (incluida una revocación pendiente en la cola local) o un nuevo evento de concesión cancela el envío pendiente anterior;
reintentar nunca concede por sí solo el propósito. Un error transitorio mantiene visible el registro local y el estado pendiente. Un rechazo de consentimiento cancela el envío sin borrar el registro local. Los borrados pendientes solo conservan UUID,
y se reintentan aun después de revocar. Se conserva la posibilidad de borrado remoto
si una escritura perdió su respuesta.

Bienestar → Ver historial carga los registros locales y consulta automáticamente
las páginas del servidor, combina por UUID sin sustituir notas y permite borrar
registros de cualquier fecha con confirmación. Reintenta las operaciones pendientes
al abrir el historial y ofrece Reintentar únicamente cuando no pudo actualizarlo.
La descarga se centraliza en Perfil → Datos y privacidad: la copia reúne el
snapshot remoto y el historial numérico local del perfil. Incluir textos y notas
exige una elección explícita y no los transmite a la API. La descarga general
requiere acceso al servidor; consultar el historial local no requiere conexión.
La zona del nuevo registro usa `EUNORA_TIME_ZONE` (predeterminada America/Santiago),
igual que la configuración existente de la app; no se afirma detección automática.

## Migración y retención

Head `20261110_0019`, desde P-11 `20261110_0018`: añade tabla/índices y amplía la
restricción de propósitos de consentimiento; sin backfill ni concesión implícita.
Configurar `EXPECTED_DB_REVISION=20261110_0019`; el aviso puede versionarse mediante
`WELLBEING_NOTICE_VERSION` (usar `wellbeing-v2` al coordinar frontend/backend). La versión nueva exige aceptación explícita por el cambio a sincronización automática; las autorizaciones v1 y colas antiguas no se renuevan automáticamente. El esquema de exportación sigue siendo `wellbeing-v1`. No se requiere una nueva migración para este control. Coordinar el despliegue con clientes compatibles: los clientes anteriores no envían los campos obligatorios del nuevo contrato y no deben utilizarse para aceptar el aviso v2. Mantener Gmail y `20261203_0026` pendientes de su plan separado. Downgrade elimina check-ins y eventos del propósito
nuevo, preservando los recursos y consentimientos anteriores.

La política remota es 90 días desde `recorded_at`. Docker Compose inicia
`wellbeing-retention` después de migrar: limpia al iniciar y cada 24 h, reintentando
fallos en una hora sin registrar valores personales. Otros despliegues deben
ejecutar diariamente `python -m scripts.purge_wellbeing` o mantener su proceso
`--daily`. Las notas/registros locales permanecen hasta borrado explícito del
registro/datos de app; no se promete recuperación tras desinstalar. El borrado local
integral del perfil y los respaldos se completan con P-17.

### Compatibilidad de clientes al conceder consentimiento

Para `POST /privacy/consent-events` con `consent_type=wellbeing_history` y
`action=granted`, el cliente debe enviar `presented_notice_version` con la
versión del aviso incorporado en su aplicación (actualmente `wellbeing-v2`).
Debe coincidir con `notice_version`, que a su vez debe ser la versión vigente
para una nueva concesión. No se debe obtener `presented_notice_version` de
`required_notice_version` devuelto por el servidor. Si falta o no coincide,
el servidor devuelve 409 `consent_version_mismatch` sin crear un evento.
La revocación sigue disponible sin este campo, incluso desde clientes antiguos.
El campo es un control de compatibilidad, no una prueba criptográfica de lectura;
no se persiste ni modifica el esquema de exportación. No requiere migración.
Antes de activar el aviso v2 en Railway, desplegar este control. Si ya se
hubiera aceptado v2 con clientes incompatibles, no se puede distinguir esas
concesiones históricas: coordinar una nueva versión y aceptación explícita.

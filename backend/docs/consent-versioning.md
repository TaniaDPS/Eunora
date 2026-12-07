# BE-S05 — Versionamiento de consentimientos

BE-8 conserva esta infraestructura y el aviso histórico de Enfoque. Añade un
alcance ampliado dentro del **mismo** tipo/historial de métricas, con versión
distinta y `presented_notice_version` obligatorio al concederlo. El procesamiento
general/desconocido está apagado por defecto. La resolución de estado admite
ambos avisos para Enfoque sin ampliar el alcance del antiguo. Las políticas que
solicitan una versión exacta conservan esa restricción.
Véase [alcance BE-8, configuración y contrato frontend](general-usage-consent-scope.md).

## Versiones por tipo

El servidor configura una versión vigente independiente para cada tipo:

| Tipo | Variable | Valor inicial |
| --- | --- | --- |
| `privacy_notice` | `PRIVACY_NOTICE_VERSION` | `privacy-v1` |
| `usage_metrics_processing` | `USAGE_METRICS_NOTICE_VERSION` | `consent-v1` |
| `usage_metrics_processing` (alcance ampliado BE-8) | `USAGE_METRICS_GENERAL_NOTICE_VERSION` | `usage-general-v1` |
| `model_training` | `MODEL_TRAINING_NOTICE_VERSION` | `consent-v1` |

Los identificadores tienen entre 1 y 30 caracteres. Se comparan por igualdad
exacta, respetando mayúsculas, espacios y ceros iniciales. No se recortan,
convierten en números ni interpretan como SemVer. `01`, `1` y `01.0` son
versiones distintas. Una versión desconocida, antigua o futura simplemente
no coincide con la configuración vigente.

`current_notice_version` en `app/services/consents.py` centraliza el mapeo
entre `ConsentType` y las propiedades de versión de `Settings`, incluido
`wellbeing_notice_version` desde P-12. Las rutas y el
servicio de sesiones usan esa validación central.

## Historial, vigencia y actividad

Para cada perfil y tipo se consulta el último evento, ordenando siempre por
`occurred_at DESC, id DESC`. No se filtra por versión al buscar el último
evento: una revocación de otra versión debe afectar al tipo completo.

El evento es vigente (`is_current=true`) cuando su `notice_version` coincide
exactamente con la versión configurada. Además, solo está activo
(`is_active=true`) cuando su acción es `acknowledged` para `privacy_notice`
o `granted` para los otros dos tipos.

| Último evento | Versión del evento | Versión requerida | `is_current` | `is_active` |
| --- | --- | --- | --- | --- |
| `granted` | `v1` | `v1` | true | true |
| `granted` | `v1` | `v2` | false | false |
| `revoked` | `v1` | `v2` | false | false |
| `revoked` | `v2` | `v2` | true | false |
| Sin evento | null | `v2` | false | false |

Las consultas filtran por `profile_id` del perfil autenticado. Una
concesión de otro perfil nunca habilita operaciones del perfil actual.
El consentimiento de entrenamiento es independiente del procesamiento de
métricas; concederlo no habilita métricas, y cambiar su versión no invalida
una concesión vigente de métricas.

## Registro y revocación

El registro de `POST /api/v1/privacy/consent-events` se realiza en el
servicio de consentimientos. Antes de construir o agregar el evento,
`acknowledged` y `granted` requieren la versión vigente de su tipo. Si la
versión no coincide, se devuelve **409**, sin persistir ni modificar eventos:

```json
{
  "error": {
    "code": "consent_version_mismatch",
    "message": "The submitted notice version is not current"
  }
}
```

La revocación de los consentimientos controlados (`usage_metrics_processing`
y `model_training`) se acepta aunque la versión enviada no sea vigente.
Retirar permiso debe ser posible desde un cliente que conserve un aviso
anterior, sin exigir que acepte el nuevo. Se agrega un evento `revoked`
con la versión enviada y el tipo queda inactivo, sin borrar concesiones.
La versión sigue siendo obligatoria y debe cumplir el contrato existente
de 1 a 30 caracteres; una versión vacía se rechaza con **422**.
El contrato de acciones de `privacy_notice` conserva solo `acknowledged`.

## Orden cronológico y concurrencia

El registro valida la versión antes de acceder al historial o tomar bloqueos.
Después ejecuta `SELECT anonymous_profiles.id ... WHERE id = :profile_id
FOR UPDATE`, consulta el último evento del mismo `profile_id` y `consent_type`,
calcula `occurred_at`, agrega el evento y hace commit. Si el perfil desapareció
después de autenticarse, devuelve el **404** del proyecto (`not_found`,
`Profile was not found`) sin insertar ni confirmar eventos.

El bloqueo pertenece a la transacción de base de datos y se conserva hasta
commit o rollback. Serializa las escrituras del perfil entre procesos de
FastAPI, incluso cuando todavía no hay eventos del tipo que se registra.
No depende de bloqueos en memoria. Con el aislamiento predeterminado de
PostgreSQL (`READ COMMITTED`), la consulta del historial después del bloqueo
ve el evento que confirmó la operación anterior mientras esta esperaba.

Se lee una sola vez la hora actual consciente en UTC. Sin evento previo se
usa esa hora; si supera la fecha anterior también se usa directamente.
Si el reloj repite un instante o retrocede, se usa la fecha del último evento
más un microsegundo. Así los eventos del servicio tienen timestamps
estrictamente crecientes por perfil y tipo, aunque el reloj de distintos
procesos esté desfasado. Cada tipo conserva su propia historia.

La creación inicial de una sesión conserva su único reconocimiento automático;
un reconocimiento posterior detecta ese evento y le asigna una fecha mayor.
El servicio normaliza a UTC las fechas recuperadas; en SQLite de pruebas,
una fecha sin `tzinfo` se interpreta como el valor UTC guardado. Esto no
relaja los contratos públicos que exigen fechas conscientes.

Las lecturas conservan `occurred_at DESC, id DESC`. El UUID aleatorio solo
es un desempate defensivo para eventos históricos o insertados directamente
con fechas iguales; no determina la cronología de las operaciones nuevas.
No se modifican modelos ni se necesitan migraciones.

## Cambio de versión y reconsentimiento

Cambiar una variable de versión no modifica ningún evento existente.
Al aplicar la nueva configuración al servidor, el último evento de la
versión anterior deja de estar vigente y activo. Los procesos de la API
deben cargar la misma configuración; las variables de entorno se leen al
iniciar el proceso.

El cliente puede consultar `required_notice_version` en el estado de
consentimientos, presentar el aviso correspondiente y registrar un nuevo
`granted` o `acknowledged` con esa versión. Ese nuevo evento restaura la
actividad. Los eventos anteriores permanecen disponibles para auditoría.

`GET /api/v1/privacy/consent-events` devuelve el historial del perfil
autenticado mediante paginación obligatoria, con `limit=50` y `offset=0`
por defecto. El máximo permitido es 100 eventos por solicitud.

Todas las respuestas exitosas incluyen `X-Total-Count`, `X-Limit` y
`X-Offset`. El total representa todos los eventos del perfil, antes
de aplicar el límite y desplazamiento.

El orden es `occurred_at DESC, id DESC`, incluyendo versiones anteriores.
El historial completo puede recuperarse recorriendo páginas sucesivas,
sin una consulta ilimitada.

No se modifican, eliminan ni migran eventos.

## Sesiones y métricas

`POST /api/v1/sessions/anonymous` valida la versión de privacidad antes de
generar el token, construir el perfil, la sesión, las preferencias o el
evento y antes de realizar commit. Una versión no vigente devuelve el
mismo **409** y no crea filas. Una sesión válida conserva el reconocimiento
automático de `privacy_notice` con la versión enviada y vigente.

`require_usage_metrics_consent` solo admite una última concesión de métricas
con un aviso admitido para Enfoque; el aviso ampliado incluye ese alcance.
La captura general exige además su versión específica y habilitación del servidor.
Una concesión incompatible o una revocación bloquean
`POST /api/v1/usage-metrics` con el **403** existente:

```json
{
  "error": {
    "code": "usage_metrics_consent_required",
    "message": "Active consent is required to process usage metrics"
  }
}
```

Esto también se aplica a métricas antiguas y replays: el consentimiento
se comprueba antes de procesar cualquier solicitud de métricas. Conceder
de nuevo la versión vigente restablece el acceso. Se conservan BE-S03,
BE-S04, sus preferencias, detección, idempotencia y aislamiento; no cambian
la agregación de resúmenes ni la eliminación en cascada.

## Estado público y OpenAPI

`ConsentStateRead` conserva `consent_type`, `is_active`, `last_action`,
`notice_version` y `occurred_at`, y agrega:

- `required_notice_version: str`: versión configurada como vigente.
- `is_current: bool`: el último evento usa esa versión.

`notice_version` sigue representando la versión histórica del último
evento, incluso cuando no es vigente. Sin eventos, `notice_version`,
`last_action` y `occurred_at` son null, mientras `is_current` e `is_active`
son false. `required_notice_version` siempre informa la versión requerida.

Los dos campos nuevos se incluyen en OpenAPI como campos de respuesta
obligatorios de tipo string y boolean. No se cambian los esquemas de
solicitud, los códigos existentes de falta de consentimiento ni las
acciones permitidas por tipo. La columna `notice_version` ya existe:
no se modifican modelos, enums ni migraciones Alembic.

## Pruebas

`tests/test_consent_versioning.py` cubre configuración, comparación opaca,
mapeo por tipo, vigencia y actividad, historial entre versiones, orden con
timestamps empatados como desempate defensivo, revocación antigua,
reconsentimiento, aislamiento,
sesiones rechazadas antes de generar tokens y acceso a métricas nuevas o
antiguas. Ejecuta los servicios y rutas con una sesión simulada que delega
las operaciones a SQLite en memoria. No demuestra comportamiento de
PostgreSQL. `tests/test_openapi_contract.py` comprueba la extensión pública.

Los fixtures existentes de sesiones y consentimientos usan ahora las
versiones configuradas; sus comprobaciones se conservan, incluidas las
de BE-S03, BE-S04, resúmenes y eliminación en cascada.

`tests/integration/test_consent_versioning.py` prepara pruebas PostgreSQL
de cambio de versión, historial inmutable, revocaciones antiguas,
reconsentimiento, sesiones sin filas al rechazarse, independencia de
entrenamiento, aislamiento y orden determinista. Las pruebas del servicio
congelan el reloj, sin fabricar fechas crecientes en fixtures, y comprueban
revocación con UUID menor, reconsentimiento, relojes atrasados, UTC/SQLite,
historias separadas, 404 sin escritura, 409 antes del bloqueo y el orden
exacto de validación, bloqueo, consulta, inserción y commit. La consulta de
bloqueo también se compila para PostgreSQL y se verifica `FOR UPDATE`.

Los dos casos concurrentes parametrizados ejecutan solicitudes HTTP mediante
`asyncio.gather`, con sesiones y conexiones independientes. Eventos coordinan
la primera adquisición del bloqueo y el segundo intento; una tercera conexión
comprueba con `pg_blocking_pids` que la segunda realmente espera antes de
permitir el commit. Con reloj congelado se verifican fechas almacenadas
estrictamente crecientes, historial completo y estado final acorde con la
segunda operación, tanto para revocación como para reconsentimiento.

Comandos desde el entorno `.venv` del repositorio:

```powershell
$env:Path = "$PWD\.venv\Scripts;$env:Path"
ruff check app tests alembic
ruff format --check app tests alembic
mypy app
python -m pytest -m "not integration"
git diff --check

python -m pytest tests/integration/test_consent_versioning.py --collect-only -q
$env:RUN_INTEGRATION = "1"
$env:TEST_POSTGRES_DB = "bienestar_test"
python -m pytest -m integration -x --tb=short
# Ejecutar únicamente BE-S05 en el entorno PostgreSQL de pruebas:
python -m pytest tests/integration/test_consent_versioning.py -m integration -x --tb=short
```

## Registro histórico y evidencia posterior

En la entrega de BE-S05, el intento del 2026-10-03, también fuera del
sandbox, falló durante el fixture inicial con
`psycopg.errors.ConnectionTimeout` para `localhost:5432` (IPv4 e IPv6).
Ningún cuerpo de integración se ejecutó en ese intento. Los 16 casos BE-S05
de aquella entrega, incluidos los dos casos concurrentes, solo se
recopilaron. Los resultados de ese momento se informaron en el PR #7.

Posteriormente, la descripción del [PR #10](https://github.com/sebastiancortes98/bienestar-digital-backend/pull/10)
registra 147 pruebas de integración PostgreSQL aprobadas para la suite
completa y 651 locales. Esa es evidencia previa reportada por otro PR;
no se reejecutó PostgreSQL en BE-S14 ni en esta corrección documental.
La incidencia de 2026-10-03 no describe la conectividad actual ni deja
sin efecto ese resultado posterior. El alcance y las brechas se distinguen
en [trazabilidad](traceability.md) y [limitaciones](limitations-and-risks.md#evidencia-de-validación-y-alcance-temporal).

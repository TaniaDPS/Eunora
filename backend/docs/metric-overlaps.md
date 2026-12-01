# BE-S04 — Control de métricas duplicadas y superpuestas

## Serie lógica e intervalos

Una serie se identifica por la combinación de `profile_id`,
`observed_category` y `category_taxonomy_version`. El contexto no separa la
serie: cambiar entre `intention_id` y `focus_session_id`, o no enviar contexto,
no permite almacenar dos veces una misma observación.

Las ventanas son intervalos semiabiertos `[window_start, window_end)`.
La consulta exige simultáneamente la misma serie y:

```text
existing.window_start < payload.window_end
AND existing.window_end > payload.window_start
```

Se rechazan ventanas idénticas, parcialmente superpuestas y contenidas en
cualquier dirección. Las comparaciones estrictas permiten ventanas
adyacentes: `[10:00, 10:10)` y `[10:10, 10:20)` pueden coexistir.
Las fechas conservan la validación de zona horaria y PostgreSQL compara
`timestamptz` por instante. No se utiliza `client_metric_id` ni el contexto
para decidir superposición.

Una misma ventana puede existir para categorías observadas diferentes,
versiones de taxonomía diferentes o perfiles diferentes. Ninguna consulta
expone métricas de otro perfil.

## Replay y conflicto

Autenticación y consentimiento siguen precediendo al procesamiento. Se
calcula el fingerprint y se busca por `profile_id` y `client_metric_id`.
Si el identificador ya existe con contenido idéntico, se devuelve **200**,
`replayed=true`, la métrica y la intervención originales, sin detector ni
control de superposición. El contenido distinto conserva el **409** con
`client_metric_id was already used with different content`.

Para un identificador nuevo, una ventana superpuesta devuelve **409**:

```json
{
  "error": {
    "code": "conflict",
    "message": "Usage metric window overlaps existing data"
  }
}
```

Ese conflicto no es un replay. No agrega objetos, ejecuta el detector,
confirma la transacción ni crea intervenciones. Tampoco modifica la métrica
existente ni incluye sus datos en el mensaje de error.

## Bloqueo y orden transaccional

Después de la búsqueda inicial, el servicio adquiere un bloqueo de la fila
del perfil con `SELECT anonymous_profiles.id ... FOR UPDATE`. El bloqueo
es de PostgreSQL y funciona entre múltiples procesos de FastAPI.
Si el perfil dejó de existir, se devuelve **404** antes de escribir.

El bloqueo se mantiene en la misma transacción hasta commit o rollback.
Al terminar una solicitud rechazada, el cierre de la sesión de `get_db`
revierte la transacción y libera el bloqueo. Un replay encontrado después
del bloqueo también libera la transacción al cerrar la sesión.

Con el aislamiento PostgreSQL predeterminado `READ COMMITTED`, la siguiente
solicitud espera el fin de la transacción anterior y sus nuevas consultas
ven los datos confirmados. Se repite la búsqueda de `client_metric_id`
después de adquirir el bloqueo: una solicitud que inicialmente no encontró
el identificador puede descubrir entonces un replay o un conflicto de
contenido.

Para las métricas que siguen siendo nuevas, el orden es:

1. Resolver y autorizar la intención o sesión de foco. Los contextos
   inexistentes o ajenos conservan **404**, antes de consultar superposición.
2. Consultar superposición de la misma serie y devolver **409** si existe.
3. Evaluar antigüedad según BE-S03, capturando `now` una sola vez.
4. Ejecutar detector, persistir y crear intervención si corresponde.

El bloqueo se toma por perfil, incluso para categorías diferentes. Esto
serializa sus escrituras mientras permite que otros perfiles escriban en
paralelo. No se utilizan bloqueos en memoria.

## Compatibilidad y límite de la protección

Las métricas antiguas también cumplen la regla de superposición. Si su
ventana está disponible, BE-S03 sigue almacenando la detección histórica
sin consultar preferencias ni crear una intervención. Las métricas
vigentes mantienen pausas, horarios silenciosos y límite de intervenciones.
La validación de fechas y clock skew continúa en el esquema existente.

No cambian `UsageMetricResult`, otros contratos públicos, modelos, enums ni
migraciones. No se agrega una restricción de exclusión ni una columna.

La protección depende de que las escrituras de métricas pasen por
`record_metric_and_detect` y respeten su transacción. Inserciones SQL
directas o procesos que omitan el servicio podrían introducir
superposiciones; el bloqueo por perfil y la consulta no son una restricción
de integridad aplicada automáticamente por la base.

## Pruebas

`tests/test_metric_overlaps.py` comprueba duplicados, superposiciones,
contención, adyacencia, separación por categoría/perfil/taxonomía, cambio
de contexto, métricas antiguas, precedencia de replay y consentimiento,
autorización de contexto y orden de las consultas. La consulta real de
superposición se ejecuta sobre una tabla SQLite en memoria; el bloqueo se
comprueba mediante compilación para PostgreSQL. SQLite no demuestra el
comportamiento concurrente del bloqueo.

Se adaptaron los resultados simulados de las consultas en
`tests/test_old_metrics.py` para incluir el bloqueo, la segunda búsqueda
idempotente y la consulta de superposición. Sus comprobaciones de BE-S03
se conservan.

`tests/integration/test_metric_overlaps.py` prepara verificaciones con
PostgreSQL real, incluidos resúmenes sin duración duplicada. Las pruebas
concurrentes lanzan dos solicitudes mediante `asyncio.gather`, con sesiones
independientes. Una barrera obliga a que ambas búsquedas iniciales terminen
sin encontrar el identificador. Un evento mantiene la primera transacción
en la resolución de contexto hasta que la segunda intente adquirir el
bloqueo del perfil. Las consultas y los commits son reales.

Se comprueba que el segundo bloqueo se adquiere después de comenzar el
commit del primero, que solo se ejecuta una detección y que se persiste
una métrica con como máximo una intervención. Los tres casos concurrentes
cubren identificadores distintos con ventanas superpuestas (**201/409**),
retry idéntico (**201/200**) y retry con contenido distinto (**201/409**).
Se usan barreras y eventos con timeouts, sin sleeps ni sesiones secuenciales.

Comandos desde el entorno `.venv` del repositorio:

```powershell
$env:Path = "$PWD\.venv\Scripts;$env:Path"
ruff check app tests alembic
ruff format --check app tests alembic
mypy app
python -m pytest -m "not integration"
git diff --check

python -m pytest tests/integration/test_metric_overlaps.py --collect-only -q
$env:RUN_INTEGRATION = "1"
$env:TEST_POSTGRES_DB = "bienestar_test"
python -m pytest -m integration -x --tb=short
# Ejecutar únicamente BE-S04 en el entorno PostgreSQL de pruebas:
python -m pytest tests/integration/test_metric_overlaps.py -m integration -x --tb=short
```

## Evidencia posterior y alcance del bloqueo

La descripción del [PR #10](https://github.com/sebastiancortes98/bienestar-digital-backend/pull/10),
ya fusionado, registra 147 pruebas de integración PostgreSQL aprobadas en la
suite completa y 651 locales. Es evidencia previa reportada por ese PR;
no una ejecución de la entrega original de BE-S04 ni de esta actualización
documental, que no ejecuta Docker ni PostgreSQL.

El bloqueo por perfil de `record_metric_and_detect` cubre también el conteo
e inserción de nuevas intervenciones dentro de la misma transacción. Las
pruebas concurrentes de ventanas superpuestas/idempotencia no constituyen
una prueba específica del límite diario: falta el escenario de dos ventanas
distintas y válidas que compitan por la última plaza. Se precisa ese alcance
en [limitaciones y riesgos](limitations-and-risks.md#riesgos-abiertos).

## Registro histórico de validación (2026-10-02)

El árbol estaba limpio en `dev/sebastian`. Se ejecutó
`git fetch origin main` y un fast-forward a `c90bd96`, que contiene el merge
del PR #5 de BE-S03. La línea base pasó Ruff, formato (62 archivos), Mypy
(41 archivos) y Pytest: **154 passed, 72 deselected**.

Resultados finales con Python 3.12.15 de `.venv`:

| Comando ejecutado | Resultado |
| --- | --- |
| `ruff check app tests alembic` | `All checks passed!` |
| `ruff format --check app tests alembic` | `64 files already formatted` |
| `mypy app` | `Success: no issues found in 41 source files` |
| `python -m pytest -m "not integration"` | `182 passed, 91 deselected` |
| `git diff --check` | Salida 0, sin errores de whitespace |
| `python -m pytest tests/integration/test_metric_overlaps.py --collect-only -q` | `19 tests collected` |

Se ejecutaron las **28 pruebas unitarias nuevas** y todas las existentes,
incluidas las 34 de BE-S03. Las **19 pruebas PostgreSQL nuevas**, incluidos
los tres casos concurrentes, solo se recopilaron: sus cuerpos **no se
ejecutaron** contra una base real.

La comprobación PostgreSQL de la línea base usó `RUN_INTEGRATION=1`,
`TEST_POSTGRES_DB=bienestar_test` y
`.venv\Scripts\python.exe -m pytest -m integration -x --tb=short`, fuera del
sandbox. El fixture del primer caso existente
`test_tokens_are_hashed_and_intentions_are_isolated` falló antes de ejecutar
los cuerpos de las pruebas con:

```text
sqlalchemy.exc.OperationalError: (psycopg.errors.ConnectionTimeout) connection timeout expired
Multiple connection attempts failed. All failures were:
- host: 'localhost', port: 5432, hostaddr: '::1': connection timeout expired
- host: 'localhost', port: 5432, hostaddr: '127.0.0.1': connection timeout expired
```

Resultado de esa comprobación previa: **154 deselected, 2 warnings, 1 error**.
Los warnings fueron `PytestCacheWarning` por acceso denegado a
`.pytest_cache`. La falta de conexión y los warnings ya estaban presentes
en BE-S03; no son errores introducidos por BE-S04. Ese intento no acreditó
el bloqueo ni la concurrencia en PostgreSQL. La evidencia posterior del
PR #10 se distingue del registro de esta entrega, sin reescribir su resultado.

Durante la revisión se corrigieron la comparación ordenada de los códigos
HTTP en la prueba concurrente y el registro del orden real de adquisición
del bloqueo, que puede diferir del orden de las solicitudes. Ruff normalizó
el formato. Se actualizaron los mocks de BE-S03 para las consultas nuevas
sin retirar ni debilitar sus comprobaciones. No se detectaron errores
previos de aplicación en la línea base disponible.

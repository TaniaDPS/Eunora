# BE-S03 — Tratamiento de métricas antiguas

Una métrica nueva es antigua cuando el instante UTC de `window_end` es
estrictamente anterior a `now - metric_intervention_max_age_seconds`.
El servicio captura `now` una sola vez, después de comprobar la idempotencia,
y lo reutiliza para la antigüedad y los controles de intervenciones.
Las fechas deben incluir zona horaria; los distintos offsets se comparan por
su instante en UTC.

La configuración `METRIC_INTERVENTION_MAX_AGE_SECONDS` tiene un valor
predeterminado de **900 segundos (15 minutos)** y admite valores desde **60**
hasta **86400 segundos**, ambos incluidos. Los valores fuera de ese rango
impiden cargar la configuración. `.env.example` declara el valor de 900.

Si `window_end` es exactamente igual al límite, la métrica sigue vigente.
Por ejemplo, con `now = 12:00:00Z` y el límite predeterminado, una ventana que
termine a las `11:45:00Z` puede generar intervención; una que termine a las
`11:44:59.999999Z` no puede hacerlo. La validación existente de desfase de reloj
para ventanas futuras sigue aplicándose.

## Conservación del historial

Android puede sincronizar métricas con retraso. La antigüedad por sí sola no
rechaza el dato: se resuelve el contexto, se ejecuta el detector y se persiste
la métrica para resúmenes, auditoría y análisis histórico.

Se conservan `strategy_name`, `strategy_version`, `divergence_detected`,
`detection_score` y `detection_reason`. Si el detector encuentra divergencia,
`divergence_detected` sigue siendo `true`, aunque no se cree una intervención.
El resultado histórico de la detección no se sustituye por una razón temporal.

Una ventana antigua no describe necesariamente la actividad actual del
usuario, por lo que nunca crea una `Intervention`, incluso si el detector
devuelve `should_intervene=True`. Tampoco consulta `InterventionPreference`
ni cuenta intervenciones recientes. Se confirma la transacción y se responde
**201** con la métrica persistida, `intervention=null` y `replayed=false`.

Las métricas vigentes mantienen el detector, las preferencias, las pausas,
los horarios silenciosos y el máximo de intervenciones por 24 horas.

## Seguridad e idempotencia

Se mantienen la autenticación y el consentimiento explícito para procesar
métricas. Sin consentimiento vigente se responde **403** antes de almacenar.
La antigüedad no omite `_resolve_context`: una intención o sesión de foco
inexistente o de otro perfil conserva el **404**. Sin contexto asociado o con
contexto propio insuficiente se mantiene el comportamiento del detector.
La validación de integridad y la recuperación existente de conflictos de
persistencia siguen aplicándose.

Antes de evaluar la antigüedad, se busca una métrica por `profile_id` y
`client_metric_id`. Una repetición idéntica devuelve **200**, `replayed=true`,
la misma métrica y su intervención original, si existía. No vuelve a ejecutar
el detector, evaluar la antigüedad ni escribir datos. Por eso una métrica
originalmente vigente conserva su intervención cuando se repite días después.
Reutilizar el identificador con contenido distinto devuelve **409**.

## Contrato y pruebas

No se modifican el contrato público, los esquemas, los enums, los modelos ni
las migraciones Alembic. No se agrega una columna para registrar antigüedad.

`tests/test_old_metrics.py` comprueba el servicio y la ruta HTTP sin una base
real, con el detector existente y una sesión SQLAlchemy simulada. Incluye la
frontera exacta y un microsegundo anterior, offsets UTC, el límite configurado,
repeticiones, conflictos, consentimiento, autenticación, contextos propios y
los controles de preferencias para métricas vigentes.

`tests/integration/test_old_metrics.py` prepara verificaciones independientes
con PostgreSQL real: persistencia de detección, ausencia de intervenciones,
fronteras y offsets, idempotencia sin duplicados, aislamiento del propietario,
consentimiento y desfase de reloj. Usa el fixture existente de integración,
que exige una base de pruebas cuyo nombre termine en `_test`.

Para ejecutar en PowerShell desde el entorno Python del repositorio:

```powershell
$env:Path = "$PWD\.venv\Scripts;$env:Path"
ruff check app tests alembic
ruff format --check app tests alembic
mypy app
python -m pytest -m "not integration"
git diff --check

$env:RUN_INTEGRATION = "1"
$env:TEST_POSTGRES_DB = "bienestar_test"
python -m pytest -m integration -x --tb=short
# Ejecutar únicamente BE-S03:
python -m pytest tests/integration/test_old_metrics.py -m integration -x --tb=short
```

## Evidencia posterior

La descripción del [PR #10](https://github.com/sebastiancortes98/bienestar-digital-backend/pull/10),
ya fusionado, registra 147 pruebas de integración PostgreSQL aprobadas para
la suite completa y 651 locales. Se reconoce como evidencia previa reportada
por ese PR, no como una ejecución de la entrega original de BE-S03 ni de esta
corrección documental. No se ejecuta PostgreSQL en esta actualización.

## Validación histórica de la entrega (2026-10-02)

Se trabajó en `dev/sebastian` con el árbol inicialmente limpio, se ejecutó
`git fetch origin main` y se actualizó la rama mediante fast-forward a
`64faef0`, el merge del PR #4 de BE-S02. No se modificó directamente `main`.

La línea base pasó Ruff, formato (60 archivos), Mypy (41 archivos) y Pytest
sin integración (**120 passed, 51 deselected**). No hubo errores previos en
esas comprobaciones.

Resultados finales con Python 3.12.15 del entorno `.venv`:

| Comando | Resultado |
| --- | --- |
| `ruff check app tests alembic` | `All checks passed!` |
| `ruff format --check app tests alembic` | `62 files already formatted` |
| `mypy app` | `Success: no issues found in 41 source files` |
| `python -m pytest -m "not integration"` | `154 passed, 72 deselected` |
| `git diff --check` | Código de salida 0, sin errores de whitespace |

Las 34 pruebas unitarias nuevas se ejecutaron y aprobaron. Las 21 pruebas
PostgreSQL nuevas se recopilaron con `--collect-only`; su comportamiento
contra una base real **no se pudo ejecutar**.

Con `RUN_INTEGRATION=1` y `TEST_POSTGRES_DB=bienestar_test`, se ejecutó
`python -m pytest -m integration -x --tb=short`, usando
`.venv\Scripts\python.exe`. La ejecución final seleccionó 72 casos y terminó
con **154 deselected, 2 warnings, 1 error**, antes de ejecutar los cuerpos de
las pruebas. El fixture falló en
`test_tokens_are_hashed_and_intentions_are_isolated` con:

```text
sqlalchemy.exc.OperationalError: (psycopg.errors.ConnectionTimeout) connection timeout expired
Multiple connection attempts failed. All failures were:
- host: 'localhost', port: 5432, hostaddr: '::1': connection timeout expired
- host: 'localhost', port: 5432, hostaddr: '127.0.0.1': connection timeout expired
```

El mismo fallo de conexión ya apareció en la línea base y persistió al
reintentar fuera del sandbox. Los dos warnings de la ejecución externa son
`PytestCacheWarning` por acceso denegado a `.pytest_cache`; no corresponden al
código de métricas. En aquella entrega no se obtuvo una ejecución PostgreSQL
aprobada; el resultado posterior se distingue en la sección anterior.

Durante el desarrollo se corrigió un fixture nuevo que usaba
`FocusOutcome.IN_PROGRESS`: el estado existente correcto es
`FocusOutcome.ACTIVE`. Ruff corrigió el formato del archivo de pruebas y los
finales de línea mezclados introducidos al editar archivos CRLF. No se
cambiaron enums ni se debilitaron pruebas.

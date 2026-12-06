# Validación técnica BE-9

Base: `51b86cc405a1bde9771ceb0ab8110538991a4fd1`, `origin/develop` actualizada antes
de crear `feat/guiding-intention-detection`. Auditoría, arquitectura, contratos y
límites: [general-usage-rules.md](general-usage-rules.md).

## Resultados

| Comprobación | Resultado |
| --- | --- |
| BE-9 y ciclo de privacidad, selección final | 102 aprobadas, sin omitidas |
| BE-8 y extracción de aceptación BE-6 | 97 aprobadas, sin omitidas |
| Regresiones BE-1/BE-2, consentimiento, preferencias, apoyo, estados y OpenAPI | 489 casos cubiertos; 446 aprobados en la selección inicial y archivo de métricas completo repetido con 43 aprobados tras actualizar sus expectativas |
| PostgreSQL 16: reglas, particiones, consentimiento, BE-2, frecuencia, BE-6, intención, respuestas, preferencias y apoyo | 70 casos únicos verificados mediante selecciones focalizadas, sin omitidos finales |
| Ruff | Aprobado sobre app, tests, scripts y alembic |
| Formato | 262 archivos conformes |
| Mypy | Sin errores en 125 archivos |
| Alembic | Head único `20261206_0027`; upgrade/downgrade/reupgrade con datos anteriores preservados; `command.check` aprobado |
| Inventario API | Regenerado y comprobado contra OpenAPI; mismas rutas y estados |
| Whitespace del diff | `git diff --check` aprobado |

Son **688 casos únicos unitarios/HTTP y 70 PostgreSQL** en las selecciones
indicadas, no una ejecución de todas las suites del repositorio. Los recuentos
de ejecuciones sucesivas se solapan y no deben sumarse entre sí.

La selección inicial de regresión mostró 13 fallos de expectativas de mocks:
esperaban `db.get` sin `populate_existing=True`. La lectura ahora se refresca
después del bloqueo; se actualizaron las cuatro aserciones correspondientes y
el archivo completo pasó sus 43 casos. No se debilitaron las comprobaciones de
persistencia, detección, antigüedad o preferencias.

La primera ejecución PostgreSQL tuvo 50 aprobadas y un fallo del fixture nuevo
por omitir `updated_at`, obligatorio ya antes de BE-9. Corregido el fixture, los
siete casos originales BE-9 pasaron. Otra selección obtuvo 24 aprobadas y un fallo
del snapshot de preferencias anterior: faltaban los cinco campos aditivos null.
Se actualizó la expectativa y el caso de migración pasó, incluyendo comprobación
de esquema antes y después de downgrade/reupgrade. Se añadió después una carrera
específica de Sueño, aprobada. Dos fallos de preparación de tests adicionales
(importación y `bind` del doble SQLite) se corrigieron; la selección final de 102
pasó completa. Ningún fallo pendiente se presenta como aprobado.

La revisión final fijó el mismo instante de decisión en `created_at` de la métrica
general y `generated_at` de su intervención, para no invertir su cronología. Los
seis órdenes de categorías y las 43 regresiones de métricas pasaron nuevamente
(49 casos solapados con los anteriores). El flujo histórico conserva sus defaults.
Tras ese ajuste final también se repitieron los ocho casos PostgreSQL BE-9:
ocho aprobados, sin omitidos, incluida la migración y las dos reglas concurrentes.

## Reproducción unitaria

Desde `backend`, con `.venv/Scripts/python.exe -m`:

```text
pytest -q --tb=short tests/test_general_usage_rules.py tests/test_privacy_lifecycle.py
pytest -q --tb=short tests/test_general_usage.py tests/test_acceptance_dataset.py
pytest -q --tb=short tests/test_old_metrics.py
ruff check app tests scripts alembic
ruff format --check app tests scripts alembic
mypy app
alembic heads
scripts.export_api_inventory
scripts.export_api_inventory --check
```

La selección de regresión de 489 utilizó estos archivos, en una sola invocación
de `pytest -q --tb=short`:

```text
tests/test_general_usage_consent_scope.py
tests/test_consent_versioning.py
tests/test_session_offtask.py
tests/test_focus_contract.py
tests/test_focus_multiblock_context.py
tests/test_old_metrics.py
tests/test_guiding_intentions.py
tests/test_support.py
tests/test_onboarding_preferences.py
tests/test_intervention_state.py
tests/test_legacy_category_migration.py
tests/test_openapi_contract.py
tests/test_openapi_responses.py
```

No se repitieron todas las suites anteriores. Se seleccionaron por las fronteras
modificadas: actualización de preferencias después del bloqueo, selección de
motor, serialización de acciones, elegibilidad de entrega, exportación, exclusión
de evidencia acumulada y revisión aditiva del head. Las repeticiones se acotaron
a tests nuevos/ampliados, fallos de fixtures/expectativas y la cronología final.

## PostgreSQL 16 desechable

Se utilizó el runner existente `scripts/local_backend.py`, invocado desde el
adaptador local ignorado `backend/.tools/run_be2.py`, sin modificar CI ni agregar
infraestructura al producto. Docker Desktop estaba detenido y se inició en
segundo plano. Los primeros intentos sin daemon no ejecutaron pruebas ni migraciones.

Cada ejecución creó `postgres:16-alpine` con tmpfs, puerto aleatorio ligado a
`127.0.0.1`, credenciales efímeras y eliminación al finalizar. Los fixtures
comprueban la versión PostgreSQL 16, la revisión esperada y el nombre de base
terminado en `_test`. Las migraciones históricas solo se aplicaron/revirtieron en
ese contenedor y esquemas temporales. No se conectó a una base persistente.

La unión de las selecciones verificadas contiene estos 70 casos:

```text
tests/integration/test_general_usage_rules.py
tests/integration/test_general_usage.py
tests/integration/test_general_usage_consent_scope.py
tests/integration/test_session_offtask.py
tests/integration/test_daily_intervention_limit_concurrency.py
tests/integration/test_acceptance_pipeline.py
tests/integration/test_guiding_intentions.py
tests/integration/test_intervention_responses.py
tests/integration/test_onboarding_preferences.py
tests/integration/test_support.py
```

Desde raíz, pasar esos archivos como argumentos de:

```text
backend/.venv/Scripts/python.exe backend/.tools/run_be2.py <archivos seleccionados>
```

Las carreras esperan que ambas/tres transacciones hayan intentado `FOR UPDATE`
mediante una barrera observada en SQL, antes de liberar el bloqueo del propietario.
No se basan en pausas arbitrarias. Comprueban:

- Tres categorías recreativas concurrentes, 120 + 90 + 90: un solo aviso.
- Tres categorías de Sueño concurrentes, 100 + 100 + 100: un solo aviso de descanso.
- Dos ventanas suficientes concurrentes: dos métricas, una intervención.
- Replays: misma métrica, mismo aviso, ningún duplicado.
- Generación contra cambio de preferencias, revocación o intención: el estado
  posterior no permite entregar el aviso obsoleto.
- Bloqueo, historia, evidencia y supresión aislados por propietario.
- Contratos BE-8 de sobrecontabilización, contexto mixto y reanudación tardía.
- Cupo global, estados/respuestas existentes y exclusiones BE-6.

## Cobertura y límites

Se verifican acumulación por categorías/ventanas, seis órdenes de llegada,
umbrales exactos/personalizados/ausentes, categorías excluidas, día local distinto
de UTC, medianoche, descanso dentro del día y cruzado, mínimo explícito, extremos,
fronteras no divisibles, DST de 23/25 horas, hora repetida/ausente y medianoche de
Santiago. También cobertura parcial/desconocida, candidato atrasado frente a
historia útil, activación histórica, cambios de configuración/zona, independencia
de silencio y del backend ML, controles de sugerencias y frecuencia compartida.

La entrega prueba flag apagado, revocación, downgrade, reconcesión, cambio de
intención, pausa, silencio, deshabilitación, configuración nueva y evidencia
obsoleta, con conteos paginados correctos e historia preservada. Las cinco
respuestas posibles no reinician supresión; aceptar no registra una ejecución.
PUT/PATCH antiguos conservan campos nuevos y la exportación los incluye.

No se entrenaron ni activaron modelos operativos, ni se usaron datos reales.
No hubo cambios Flutter/Kotlin, builds Android, emuladores, dispositivos físicos,
Railway, CI, merge ni despliegue. Generación y elegibilidad backend no acreditan
notificación recibida en Android ni acción voluntaria realizada.

El SHA final y enlace al único PR se informan en la entrega y en el propio PR,
para evitar una referencia circular dentro del commit.

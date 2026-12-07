# Validación técnica BE-10

Base actualizada antes de comenzar: `5a3390997adecd27669cb7de6274578818e2a238`,
`origin/develop`. Rama `feat/intervention-preferences`. Diagnóstico, política,
migración y tareas para Tania/Facundo: [contrato BE-10](intervention-preferences.md).

## Resultados reales

| Comprobación | Resultado |
| --- | --- |
| Regresión inicial: intención, onboarding/preferencias, BE-9, BE-2, Enfoque, entrega BE-3 y métricas | 276 aprobadas, 69,30 s |
| BE-10, apoyo, BE-8, consentimiento ampliado, foco multibloque, BE-6, RF, privacidad, OpenAPI, migraciones y health | 485 aprobadas, 54,87 s |
| Nuevo techo de cuatro con personalizado almacenado en 20 | Aprobado en la selección de 28 casos; pertenece a un caso adicional respecto de la primera selección |
| BE-9 tras actualizar su fixture y dos casos nuevos de frontera móvil de 24 h | 97 aprobadas, 28,94 s; 95 son regresiones ya incluidas arriba |
| PostgreSQL 16: selección de diez archivos, incluida migración BE-10 | 66 aprobadas inicialmente; dos carreras nuevas corregidas y verificadas después |
| Carreras de frecuencia: preferencia primero y generación primero | 2 aprobadas, 1,80 s |
| Cupo real compartido Enfoque → Tiempo en apps/Sueño → Enfoque | 2 aprobadas, 1,83 s |
| Ruff | Sin errores en app, tests, scripts y alembic |
| Formato | 269 archivos conformes |
| Mypy | Sin errores en 127 archivos |
| Alembic | Head único `20261207_0028`; upgrade/check/downgrade base/reupgrade/check aprobados |
| Inventario API | Regenerado y comprobado; sin cambios de rutas/estados ni diff generado |
| Whitespace | `git diff --check` aprobado |

Los conjuntos representan **764 casos únicos unitarios/HTTP y 70 PostgreSQL** una
vez incluidos los dos casos de frontera móvil. Las repeticiones se solapan y no
deben sumarse como casos nuevos. No se ejecutó la suite completa localmente;
las comprobaciones generales corresponden a GitHub Actions.

## Incidencias de preparación corregidas

La primera ejecución nueva tuvo 11 aprobadas y 16 fallos de fixtures: comparar
timestamps SQLite antes/después de persistir cambiaba su representación UTC, y
el historial sintético reutilizaba una métrica con intervención única. Se comparó
la representación persistida y se creó una métrica propia para el segundo aviso.
Una segunda selección tuvo 26 aprobadas y dos fallos por intentar contabilizar dos
categorías de 300 s en una ventana de 300 s. Se movió la segunda muestra a su
ventana consecutiva; ambos casos pasaron, y el archivo completo quedó aprobado
en la selección posterior de 485. El nuevo caso del techo de producto pasó.

PostgreSQL tuvo inicialmente 66 aprobadas y dos fallos: el nuevo fixture enviaba
600 s en una ventana de 300 s y recibía 422. Corregido a 300 s, la barrera de carrera
dependía del nombre de tarea, que FastAPI cambia dentro de su middleware. Se usó
un ContextVar que conserva la operación en esas tareas internas. Las dos carreras
pasaron en ambas ordenaciones; no hubo cambios de producto para corregirlas.
Los primeros controles Ruff detectaron imports/líneas largas; quedaron corregidos.

## Reproducción unitaria

Desde `backend`, con `.venv/Scripts/python.exe -m`:

```text
pytest -q --tb=short tests/test_guiding_intentions.py tests/test_onboarding_preferences.py tests/test_general_usage_rules.py tests/test_session_offtask.py tests/test_focus_contract.py tests/test_intervention_delivery.py tests/test_old_metrics.py
pytest -q --tb=short tests/test_intervention_frequency.py tests/test_support.py tests/test_general_usage.py tests/test_general_usage_consent_scope.py tests/test_focus_multiblock_context.py tests/test_acceptance_dataset.py tests/test_random_forest.py tests/test_privacy_lifecycle.py tests/test_openapi_contract.py tests/test_openapi_responses.py tests/test_legacy_category_migration.py tests/test_health.py
pytest -q --tb=short tests/test_general_usage_rules.py tests/test_intervention_frequency.py::test_quota_expires_at_rolling_boundary_without_midnight_reset
ruff check app tests scripts alembic
ruff format --check app tests scripts alembic
mypy app
alembic heads
scripts.export_api_inventory
scripts.export_api_inventory --check
```

El primer conjunto contiene ahora el caso nuevo del techo de cuatro. El segundo
contiene ahora los dos casos de frontera móvil añadidos después de su ejecución
original; se comprobaron en la tercera selección. Los recuentos originales de
la tabla reflejan lo ejecutado en cada momento.

## PostgreSQL 16 y migración

Se reutilizó el adaptador local ignorado `backend/.tools/run_be2.py`, que invoca
el runner existente `scripts/local_backend.py` con una selección de archivos.
Docker Desktop estaba disponible; se autorizó el acceso al pipe Docker fuera
del sandbox. Cada ejecución creó `postgres:16-alpine` con tmpfs, puerto aleatorio
ligado a `127.0.0.1`, credenciales efímeras y eliminación en finally. Runner y
fixtures comprueban contenedor, origen local, versión PostgreSQL 16 y base `_test`.
No se accedió a bases persistentes ni a Railway.

Desde raíz, pasar estos archivos a
`backend/.venv/Scripts/python.exe backend/.tools/run_be2.py`:

```text
tests/integration/test_intervention_frequency.py
tests/integration/test_onboarding_preferences.py
tests/integration/test_guiding_intentions.py
tests/integration/test_daily_intervention_limit_concurrency.py
tests/integration/test_general_usage_rules.py
tests/integration/test_intervention_delivery.py
tests/integration/test_session_offtask.py
tests/integration/test_general_usage.py
tests/integration/test_general_usage_consent_scope.py
tests/integration/test_acceptance_pipeline.py
```

Repeticiones acotadas: las dos carreras de
`test_intervention_frequency.py::test_frequency_reduction_serializes_with_generation`
y los dos casos de
`test_general_usage_rules.py::test_be2_and_be9_share_balanced_quota_in_both_directions`.
Las barreras observan solicitudes/adquisición real de `FOR UPDATE`; no simulan
concurrencia con sleeps. La preferencia primero impide el nuevo aviso; generar
primero usa el cupo anterior y el cambio posterior impide nuevas generaciones.

La migración BE-10 parte de `20261206_0027` y prueba 0, 1, 2, 3, 4, 5, 6, 8 y 20.
Snapshot de todas las tablas ORM antes/después: solo cambia el número previsto;
se conservan timestamps, preferencias completas, intenciones discordantes con el
número de Perfil, evidencia, intervenciones y consentimientos. Dos `upgrade head`
no repiten conversión. Downgrade a la revisión previa conserva datos reducidos;
reupgrade demuestra explícitamente la reducción adicional de 4 a 2 descrita en
el contrato, sin afirmar que restaure procedencia. `command.check` coincide con
modelos y se verifica revisión esperada en PostgreSQL.

El adaptador ignorado `backend/.tools/run_be3_schema.py` sustituyó la fase pytest
del mismo runner por upgrade(head), check, downgrade(base), upgrade(head), check.
Ambos checks pasaron sin operaciones nuevas. Todas las pruebas de migración se
ejecutaron únicamente en el contenedor o sus esquemas aleatorios desechables.

## Archivos e impacto

- Política: `app/domain/intervention_frequency.py`; consumidores: modelos,
  esquemas, `guiding_intentions.py`, `metrics.py`, `support.py`; compatibilidad
  de escritura: `api/routes/preferences.py`; default demo: `scripts/demo/seed_demo_account.py`.
- Datos: `alembic/versions/20261207_0028_intervention_frequency.py`; readiness:
  `app/core/config.py`; CI: solo `EXPECTED_DB_REVISION` de Backend CI.
- Pruebas nuevas BE-10 unitarias y PostgreSQL; regresiones de intención/frecuencia,
  cupo real BE-2/BE-9 y sincronización de aserciones del head en archivos de
  migraciones previas. No se reescribieron revisiones históricas.
- Documentación operativa de frecuencias, contrato de transición, integración
  frontend y esta validación. Los reportes de validación antiguos conservan sus
  resultados y cifras históricas.

Los usuarios existentes con 6/4 pasan a 4/2 al aplicar la migración. Los demás
personalizados quedan almacenados y acotados efectivamente a cuatro. No se
reactivan intervenciones ni se cambian consentimientos. BE-2/BE-9 comparten cupo,
BE-3 conserva elegibilidad/posposición y BE-6 mantiene exclusiones, snapshots y
extracción. No hubo entrenamiento ni modificación de artefactos operativos.

NOT03 queda alineado en backend; falta coordinación Flutter y validación real
Android. Sin cambios Flutter/Kotlin, emuladores, dispositivos, Railway, activación
de captura general, merge ni despliegue. SHA final y enlace al único PR se informan
en la entrega y el PR, evitando referencias circulares dentro del propio commit.

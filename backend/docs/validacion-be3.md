# Validación técnica BE-3

Base: `origin/develop`, `bd1bdbbfa5eca5f051526f8d0e0e321132f7c764`.
Se confirmó mediante GitHub que el PR #11 estaba fusionado y mediante Git que
`f440262` (corrección final de migraciones/pruebas) pertenecía a la base actualizada.
Rama `feat/intervention-delivery`. Auditoría, ejemplos, limitaciones e instrucciones
para Facundo y Tania en [contrato de entrega](intervention-delivery.md).

## Resultados reales

| Comprobación | Resultado |
| --- | --- |
| Regresión inicial BE-9, preferencias y estados | 122 aprobadas, 32.56 s |
| BE-8, consentimiento ampliado, BE-2, foco multibloque, métricas, RF, BE-6, apoyo, OpenAPI y privacidad | 463 aprobadas, 64.79 s |
| Contrato BE-3 final y BE-9 tras restringir al bloque actual de foco | 117 aprobadas (22 nuevas BE-3 + 95 BE-9), 35.66 s |
| Reverificación de BE-3, preferencias, estados y OpenAPI tras documentación del esquema | 58 aprobadas, 13.03 s |
| PostgreSQL 16: entrega BE-3, BE-9, BE-8, consentimiento, BE-2, cupo, respuestas, preferencias y BE-6 | 65 aprobadas, 14.05 s |
| PostgreSQL 16 tras ajuste de vigencia del bloque de foco | 11 aprobadas (subconjunto anterior), 3.50 s |
| Ruff | Sin errores sobre app, tests, scripts y alembic |
| Formato | 265 archivos conformes |
| Mypy | Sin errores en 126 archivos |
| Alembic | Un head `20261206_0027`; upgrade/check/downgrade base/reupgrade/check aprobados en contenedor desechable |
| Inventario API | Regenerado, sin cambios de rutas/estados; coincide con OpenAPI |
| Whitespace | `git diff --check` aprobado |

Las selecciones representan **607 casos únicos unitarios/HTTP y 65 PostgreSQL**.
Las repeticiones se solapan; no se suman como casos nuevos. No se ejecutó la suite
completa ni se presentan pruebas Android pendientes como aprobadas.

La primera ejecución de los 21 casos BE-3 originales tuvo 20 aprobados y un fallo:
SQLite devuelve timestamps UTC sin tzinfo y la segunda posposición comparaba ese
valor con una fecha consciente. Se normalizó a UTC la fecha persistida al validar
la transición y al comparar el replay. PostgreSQL conserva su semántica original;
las respuestas concurrentes también se verificaron allí. Los 21 casos pasaron,
y se añadió después el caso de pausa/reanudación del bloque actual (22 en total).
Los primeros controles Ruff detectaron imports/líneas largas, corregidos; la
comprobación final quedó sin errores. No hay fallos pendientes en estas selecciones.

## Reproducción

Desde `backend`, con `.venv/Scripts/python.exe -m`:

```text
pytest -q --tb=short tests/test_general_usage_rules.py tests/test_onboarding_preferences.py tests/test_intervention_state.py
pytest -q --tb=short tests/test_general_usage.py tests/test_general_usage_consent_scope.py tests/test_session_offtask.py tests/test_focus_contract.py tests/test_focus_multiblock_context.py tests/test_old_metrics.py tests/test_random_forest.py tests/test_acceptance_dataset.py tests/test_support.py tests/test_openapi_contract.py tests/test_openapi_responses.py tests/test_privacy_lifecycle.py
pytest -q --tb=short tests/test_intervention_delivery.py tests/test_general_usage_rules.py
pytest -q --tb=short tests/test_intervention_delivery.py tests/test_onboarding_preferences.py tests/test_intervention_state.py tests/test_openapi_contract.py
ruff check app tests scripts alembic
ruff format --check app tests scripts alembic
mypy app
alembic heads
scripts.export_api_inventory
scripts.export_api_inventory --check
```

No se cambió `metrics.py`. Se ejecutó RF directamente relacionado porque se amplió
el esquema de preferencias y se reutiliza su lectura bajo bloqueo. BE-6 incluye
extracción HTTP/unitaria y la integración de aceptación, sin entrenamiento nuevo
ni modificación de targets/features/artefactos/modelos operativos.

Desde raíz se reutilizó el adaptador local ignorado `backend/.tools/run_be2.py`
del runner existente `scripts/local_backend.py`, con estos argumentos:

```text
tests/integration/test_intervention_delivery.py
tests/integration/test_general_usage_rules.py
tests/integration/test_general_usage.py
tests/integration/test_general_usage_consent_scope.py
tests/integration/test_session_offtask.py
tests/integration/test_daily_intervention_limit_concurrency.py
tests/integration/test_intervention_responses.py
tests/integration/test_onboarding_preferences.py
tests/integration/test_acceptance_pipeline.py
```

Reverificación final: únicamente `test_intervention_delivery.py` y
`test_session_offtask.py` de integración. Para Alembic se usó otro adaptador local
ignorado `backend/.tools/run_be3_schema.py` que sustituye la fase pytest del mismo
runner por `command.upgrade(head)`, `command.check`, `command.downgrade(base)`,
`command.upgrade(head)` y `command.check`. Ambas concordancias no detectaron
operaciones nuevas. Los fixtures BE-9 verificaron además preservación de datos
previos, constraints y downgrade/reupgrade de su migración existente.

Docker Desktop ya estaba disponible. La comprobación inicial dentro del sandbox
no tenía permiso sobre el pipe Docker; se ejecutó después con autorización del
entorno. Cada ejecución creó `postgres:16-alpine` con tmpfs, puerto aleatorio
ligado a `127.0.0.1`, credenciales efímeras y eliminación en finally. El runner y
fixtures validan origen local, PostgreSQL 16 y nombre de base terminado en `_test`.
No hubo conexión ni migraciones a bases persistentes.

## Evidencia cubierta

- POST perdido, replay sin nuevo aviso y recuperación lista/detalle con la misma
  ocurrencia. GET no escribe respuestas ni confirma notificación.
- Preferencia Android separada de elegibilidad interna y permiso del sistema;
  canal inválido rechazado. API histórica permanece accesible, delivery null.
- Propietario distinto y falta de sesión; una sesión revocada mientras espera el
  bloqueo no obtiene un snapshot. El instante se calcula después de esperar.
- Restricciones por flag, alcance histórico/ampliado, revocación/reconcesión,
  configuración, intención, preferencias, estilo, pausa, silencio y evidencia vieja.
- Vencimiento a 60 s, fin de frescura y fin de período; igualdad en el instante
  de expiración ya no permite entregar.
- Posponer dos veces: mismo ID, tres ocurrencias, nada antes del plazo,
  replays idempotentes y evidencia que no prolonga su vigencia.
- Enfoque histórico reciente/activo, finalizado u obsoleto y revocación intermedia;
  fase pausada y reanudación no vuelven a habilitar el bloque previo.
- Capacidad soportada y flag operativo separados de consentimiento y dispositivo.
- PostgreSQL: barreras observan intentos reales de `FOR UPDATE` antes de liberar
  el propietario; sin sleeps para simular carreras. Incluye POST replay + dos GET,
  GET contra respuesta/revocación/preferencias/configuración/intención y logout
  mientras un GET espera. Las suites previas cubren categorías concurrentes,
  cuotas globales, UUID de respuestas y exclusiones de BE-6.

## Alcance y límites

Sin tablas, índices o migraciones nuevos; head/readiness sin cambios. Sin acceso
a Railway, cambios CI, flag activado, merge, despliegue, builds Android, emuladores
ni dispositivos. Flutter/Kotlin se auditaron y no se modificaron.

Generación, elegibilidad, recuperación, intento/reserva, publicación Android,
apertura y respuesta voluntaria son etapas diferentes. Este PR acredita backend
y contrato; no prueba entrega Android real en segundo plano. Los clientes antiguos
mantienen API compatible pero requieren adaptar LocalReminders antes de habilitar
intervenciones generales. La garantía de descarte de snapshots/cancelación al
detectar restricciones y el recorrido de notificación a intervención requieren
la integración pendiente. El límite del flag operativo transitorio, la falta de
acuse y la ausencia de deduplicación global se describen expresamente en el contrato.

El SHA final y enlace al único PR se informan en la entrega y el propio PR para
evitar una referencia circular dentro del commit.

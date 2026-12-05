# Validación técnica BE-8

Base: `ce3477aac1fcca15d4f65ba5ab7b5082c77f4392` (`origin/develop`, actualizada
antes de crear `feat/general-usage-context`). Contrato y auditoría:
[general-usage-context.md](general-usage-context.md).

## Resultados locales reales

| Comprobación | Resultado |
| --- | --- |
| Ruff sobre `app tests scripts alembic` | Aprobada |
| `ruff format --check app tests scripts alembic` | 256 archivos conformes |
| `mypy app` | Sin errores en 124 archivos |
| `alembic heads` | Un head: `20261203_0026`; sin revisiones nuevas |
| Regeneración y `scripts.export_api_inventory --check` | Coincide con OpenAPI; mismo inventario de operaciones/estados |
| Suite focalizada ampliada de regresión | 946 aprobadas, sin omitidas |
| Subconjunto final tras ampliar BE-8 | 152 aprobadas, sin omitidas |
| Archivo BE-8 final | 52 aprobadas, sin omitidas; incluido en las 152 anteriores |
| PostgreSQL 16: BE-8 y regresiones seleccionadas | 124 aprobadas, sin omitidas |
| PostgreSQL 16: BE-8 final, con carrera de reanudación añadida | 8 aprobadas, sin omitidas |

Las ejecuciones se solapan; **no sumar** estos recuentos. Las 946 incluían 48
casos BE-8; las 152 finales incluyen los 52 casos definitivos. Las 124 PostgreSQL
incluían 7 casos BE-8; la ejecución final de 8 incorpora la carrera de reanudación.
No se ejecutó toda la suite ni se considera aprobado un resultado omitido.

Comandos ejecutados desde `backend`, con `.venv/Scripts/python.exe -m`:

```text
ruff check app tests scripts alembic
ruff format --check app tests scripts alembic
mypy app
alembic heads
scripts.export_api_inventory
scripts.export_api_inventory --check

pytest -q --tb=short
  tests/test_general_usage.py tests/test_old_metrics.py
  tests/test_metric_overlaps.py tests/test_focus_contract.py
  tests/test_focus_multiblock_context.py tests/test_session_offtask.py
  tests/test_idempotency.py tests/test_consent_versioning.py
  tests/test_guiding_intentions.py tests/test_privacy_contract.py
  tests/test_privacy_lifecycle.py tests/test_acceptance_dataset.py
  tests/test_acceptance_training.py tests/test_detection.py
  tests/test_ml_dataset.py tests/test_training_dataset.py
  tests/test_openapi_contract.py tests/test_openapi_responses.py

pytest -q --tb=short tests/test_general_usage.py tests/test_old_metrics.py
  tests/test_openapi_contract.py tests/test_openapi_responses.py

pytest -q --tb=short tests/test_general_usage.py
```

Las listas multilínea anteriores describen argumentos de cada ejecución; al
copiar al shell deben pasarse como una sola orden o con su continuación nativa.

## PostgreSQL y concurrencia

Se utilizó el runner aislado existente `scripts/local_backend.py`, con selección
focalizada de pytest mediante el adaptador local ignorado
`backend/.tools/run_be2.py`. No se cambia CI ni se agrega un runner al producto.
Para reproducir la misma selección puede invocarse pytest con estos archivos
dentro del entorno desechable y protegido del runner:

```text
tests/integration/test_general_usage.py
tests/integration/test_session_offtask.py
tests/integration/test_focus_contract.py
tests/integration/test_metric_context_boundaries.py
tests/integration/test_metric_overlaps.py
tests/integration/test_old_metrics.py
tests/integration/test_consent_versioning.py
tests/integration/test_guiding_intentions.py
tests/integration/test_daily_intervention_limit_concurrency.py
tests/integration/test_acceptance_pipeline.py
```

La segunda ejecución seleccionó únicamente
`tests/integration/test_general_usage.py` tras añadir la carrera de reanudación.
Cada ejecución creó y eliminó su propio contenedor `postgres:16-alpine`, con
datos en tmpfs, puerto aleatorio ligado a `127.0.0.1` y credenciales efímeras.
Las pruebas comprueban `server_version_num` dentro de PostgreSQL 16 y el head
persistido. Las migraciones existentes solo se aplicaron/revirtieron en ese
entorno desechable por sus fixtures. No se usaron volúmenes persistentes.

Las carreras de BE-8 usan dos transacciones bloqueadas por el propietario y
una barrera observada en `FOR UPDATE`, sin depender de pausas arbitrarias:

- Mismo ID/cuerpo: un 201 y un 200, un solo registro.
- Misma categoría con IDs diferentes: un 201 y un 409.
- Dos categorías cuya suma excedería la ventana: un 201 y un 409.
- Captura general y cuerpo histórico de otra categoría: un 201 y un 409.
- Revocación contra recepción: solo se admite almacenamiento si ordena primero;
  tras revocar, y también tras reconceder, el cuerpo antiguo recibe 403.
- Reanudación tardía contra captura general durante pausa: solo una operación
  incompatible prospera (201/409); no se reclasifica tiempo ya aceptado.
- El bloqueo de un propietario no impide escribir al otro ni suministra su
  intención principal.

## Cobertura funcional y límites

Los tests HTTP ejercitan uso fuera de Enfoque, intención principal temporal y
ajena, consentimiento al inicio/recepción, revocaciones, nueva concesión,
repetición de concesiones, avisos incompatibles, separación del entrenamiento,
cobertura completa/parcial/desconocida, intervalos inválidos/futuros, categorías,
presupuesto temporal, fronteras de foco, reintentos y offsets UTC equivalentes.

Las regresiones comprueban contexto y multibloques BE-1, acumulación y consumo
BE-2, idempotencia y privacidad, preferencias/intención principal y aceptación,
features, procedencia y exclusión BE-6. Se añadió una comprobación específica
para que un snapshot falsificado con contexto general no entre al contrato v1.
Las pruebas de entrenamiento de regresión usan fixtures sintéticos temporales;
no se lanzó un entrenamiento operativo ni se publicaron/activaron artefactos.

La auditoría de Kotlin/Flutter fue estática. No hubo modificaciones de frontend,
builds Android, emuladores ni pruebas en dispositivos físicos. Estos resultados
demuestran recepción/almacenamiento backend y sus garantías transaccionales,
no captura cotidiana Android ni intervenciones integradas en segundo plano.

No se accedió a Railway ni a bases persistentes, no se modificó CI, no se
fusionó ni desplegó. El SHA final y enlace del único PR se registran en la
entrega y descripción del PR, para no introducir una referencia circular en
el propio commit.

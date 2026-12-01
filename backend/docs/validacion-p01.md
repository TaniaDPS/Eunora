# P-01 — Calidad, contratos y migraciones reproducibles

Fecha: **6 de noviembre de 2026**. Estado: **confirmado por el solicitante después
de la fusión del PR #35 en main**. La evidencia técnica queda registrada en ese PR.

Alcance: P-01 del [plan](plan-90-aplicacion-y-ml.md), después de la confirmación
del [contrato anon-v1](release-anonima-v1.md). No se implementan P-02 ni funciones
nuevas de producto, no se activa ML y no se cambia el esquema de base de datos.

## Base y cambios

El PR #33 se fusionó en `main` mediante `a4c5d19`. El PR #34 se fusionó en
`dev/sebastian` mediante `d00f376`; todavía no formaba parte de `main` al iniciar
P-01. La rama de esta entrega parte de `origin/main` e incorpora esa fusión de
P-00 ya aprobada, sin reescribir historia ni modificar `main` remoto directamente.
Por eso el PR contiene también los documentos de P-00; no son nuevas decisiones.

Cambios propios de P-01:

- CI ahora se ejecuta en pushes a `main`, `dev/**` y `codex/**`, en todos los PRs
  independientemente de la base y mediante ejecución manual. Esto cubre también PRs
  apilados como el P-00 anterior. No configura protección de ramas ni fusiona PRs.
- [Generador de inventario](../scripts/export_api_inventory.py) desde OpenAPI,
  reproducible y sin conexión a base de datos; CI exige inventario actualizado.
- [Inventario HTTP](api-inventory.md): 67 operaciones, 64 con autenticación requerida
  y tres públicas. Incluye método, ruta, autenticación, respuestas y Operation ID.
  `/metrics` se identifica como ruta operativa adicional excluida del esquema.
- README corrige sus conteos actuales de 51/48 a 67/64. La trazabilidad histórica
  conserva sus conteos y fechas por entrega, en lugar de reescribirlos.
- El paso Alembic repite `upgrade head` y `check` al estar ya en head. La prueba
  existente de migración de mensajes agrega un snapshot de **todas las tablas**,
  incluida `alembic_version`, antes/después de repetir ese upgrade y comprobar ORM.
- Los umbrales siguen en **65% de líneas y 50% de ramas**; no se reducen controles,
  eliminan casos ni agregan skips para aprobar. No hay una nueva migración.

## Comprobación de contratos

Desde la raíz, con las dependencias instaladas:

```powershell
.\.venv\Scripts\python.exe -m scripts.export_api_inventory
.\.venv\Scripts\python.exe -m scripts.export_api_inventory --check
```

El primer comando escribe `docs/api-inventory.md`. El segundo no escribe: devuelve
0 si coincide y 1 si el archivo falta o está desactualizado. `--output` permite
comprobar una copia temporal sin modificar el inventario del repositorio.
No se inicia lifespan, ni se carga un artefacto ML ni se conecta/migra PostgreSQL.

Las pruebas existentes de OpenAPI/propiedad siguen verificando que los endpoints
reales respeten sus contratos y autenticación. El inventario es una referencia
comprobable, no reemplaza esas pruebas ni valida el frontend.

## Validación local de esta entrega

| Comprobación | Resultado |
| --- | --- |
| Ruff `app tests alembic scripts` | Aprobado |
| Formato Ruff | 166 archivos correctos |
| Mypy `app` | Sin errores, 87 archivos fuente |
| `pip check` | Sin dependencias incompatibles |
| `alembic heads` | Único head `20261102_0014`; inspección de scripts, sin conexión PG |
| Inventario contra OpenAPI | Coincide; 67 operaciones, 64 protegidas, tres públicas |
| CLI con archivo ausente/desactualizado | Retorno 1, sin crear ni modificar el archivo |
| CLI generación y comprobación válida | Retorno 0; `--check` conserva los bytes del archivo |
| Suite local no integrada | **1.695 passed, 270 deselected**, 139,16 s |
| Integración, solo recolección local | 270 seleccionadas, 1.695 excluidas; no equivale a ejecutarlas |
| PostgreSQL real local | No ejecutado: motor Docker no disponible; se ejecuta en CI aislado |

No se inició Docker Desktop ni se modificó `.env`, credenciales o una base de datos
local. La base con datos de uso manual permanece fuera de estas comprobaciones.

## PostgreSQL y migraciones: evidencia exigida en CI

El workflow crea PostgreSQL 16 con base `bienestar_test`, usuario dedicado y
`APP_ENV=test`. El paso previo comprueba explícitamente entorno, host y nombre de
base; las pruebas requieren además sufijo `_test`. El job de integración habilita
`RUN_INTEGRATION=1` únicamente dentro del servicio de pruebas.

El CI debe aprobar, para el commit que se revisa:

1. Instalación `base → head`, revisión actual, consistencia ORM/Alembic, y repetición
   segura de `upgrade head`/`check` en esa misma base de pruebas.
2. Suite no integrada con cobertura de ramas, seguida de los **270 casos PostgreSQL**.
3. Guardas de migraciones, preservación de datos/constraints, concurrencia, propiedad,
   cascadas y el nuevo snapshot de repetición del upgrade en head.
4. Informe combinado JSON/XML y mínimos originales de cobertura.

Los casos de migración ya existentes incluyen:

- [Instalación y categorías heredadas](../tests/integration/test_legacy_category_migration.py):
  base vacía, upgrades desde revisiones heredadas y readiness.
- [Agenda](../tests/integration/test_agenda.py) y
  [replanificación](../tests/integration/test_agenda_planning.py): preservación de
  recursos anteriores, instalación vacía y consistencia con modelos.
- [Mensajes](../tests/integration/test_personal_messages.py): texto no truncado,
  actualización desde `0013`, downgrade/reupgrade y no-op en head con datos reales.

La evidencia exacta de CI se adjunta en el PR: enlace de ejecución, SHA probado,
resultados de ambos jobs, cantidad de pruebas, revisión Alembic y cobertura.
Un workflow publicado, una recolección o `alembic heads` no acreditan ejecución PG.

## Criterio de cierre

P-01 queda lista para aprobación cuando pasan calidad, inventario y el job PostgreSQL
del PR. Si algún check falla, corregir dentro de esta misma tarea y verificarlo antes
de pedir confirmación. Un resultado verde no certifica C01–C16 ni la release móvil.

Después se espera confirmación del solicitante para pasar a P-02. La fusión del PR y
el inicio de la tarea siguiente no son automáticos.

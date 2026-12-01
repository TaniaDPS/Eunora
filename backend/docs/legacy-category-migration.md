# BE-S06 — Migración segura de categorías heredadas

El head vigente es **`20261102_0014`**, posterior a `20261003_0003` y
`20260829_0002`. Este documento conserva la política de categorías de
BE-S06 y explica su relación con la revisión posterior de respuestas. Solo se admite
`categories-provisional-v1` y las diez categorías que ya existen en
`ActivityCategory`: `study`, `work`, `social`, `video`, `entertainment`,
`communication`, `wellbeing`, `rest`, `other` y `unknown`. No se agrega una
taxonomía v2 ni un mapeo semántico de categorías.

## Problema en 0002 y corrección histórica mínima

La versión original de `20260829_0002_corrective_hardening.py` bloqueaba toda
actividad de foco no vacía, incluso `study`, y sustituía las actividades
vacías por `unknown` sin migrar la columna. Tampoco validaba
`intentions.category` ni `usage_metrics.activity_category` antes de asignar
la versión provisional; podía etiquetar datos inválidos como controlados.
Su downgrade creaba `activity` vacía y descartaba la categoría de foco.

Una revisión posterior no puede ayudar a una base que queda bloqueada en
0001 antes de alcanzarla. Por eso se corrige **0002**, sin reescribir 0001:
se agregan validaciones previas, se normalizan los valores inequívocos y se
renombra la actividad normalizada conservándola. La guarda sobre títulos
con texto permanece. El resto del endurecimiento de 0002 se conserva.

Las instalaciones ya marcadas en 0002 no vuelven a ejecutar esa revisión.
La nueva 0003 valida sus columnas actuales y versiones y normaliza únicamente
categorías inequívocas. También completa la ruta de instalaciones nuevas.
El helper `app/db/legacy_categories.py` congela la política histórica de ambas
revisiones; no debe modificarse para seguir taxonomías futuras.

## Política exacta

Se quita whitespace de los extremos (incluye espacios, tabulaciones, saltos
de línea y espacios Unicode); después se convierte a minúsculas. La lista
de whitespace queda congelada en el helper y se usa como segundo argumento
de `btrim`. La conversión de las categorías ASCII y la comparación de
versiones usan la colación `C`, evitando depender de la configuración local.
Solo se acepta una coincidencia exacta con las diez categorías anteriores.
No se traducen palabras ni se agregan aliases.

Un valor nulo o vacío en una categoría requerida se convierte en `unknown`.
En `usage_metrics.declared_category`, `NULL` conserva la ausencia de categoría
declarada, necesaria para contextos sin declaración; una cadena vacía se
normaliza a `unknown`. Las columnas requeridas del esquema 0001 son NOT NULL;
el caso nulo se cubre en las pruebas unitarias de la política.

Un valor no vacío fuera de la lista detiene la migración. No se convierte a
`other` ni a `unknown`. En 0003, las tres versiones deben coincidir exactamente
con `categories-provisional-v1`; NULL, vacías, con espacios, distinta caja o
cualquier otra versión se rechazan. No se recortan ni se reetiquetan versiones.

Los errores solo incluyen tabla, columna y número de filas no migrables.
Nunca incluyen categorías desconocidas o títulos originales. El registro de
Alembic informa revisiones; las guardas no imprimen valores de usuario.

## Base todavía en 20260829_0001

Antes de actualizar filas o alterar columnas, 0002 toma un bloqueo PostgreSQL
`ACCESS EXCLUSIVE` sobre `intentions`, `focus_sessions` y `usage_metrics`.
Bajo el bloqueo verifica títulos, la guarda existente de tipos de
consentimiento y las tres columnas heredadas:

| Tabla | Columna heredada | Destino |
| --- | --- | --- |
| intentions | category | category |
| focus_sessions | activity | category |
| usage_metrics | activity_category | observed_category |

Solo después de que **todas** las guardas pasen se normalizan las categorías.
La actividad de foco se renombra y se ajusta de VARCHAR(120) a VARCHAR(50)
cuando ya contiene valores canónicos. Se asigna la versión provisional a
categorías validadas. El contexto de métricas copia la categoría de intención
ya validada a `declared_category`. No se usa `Intention.title` para inferirla.

Si `title` contiene texto, incluso el nombre de una categoría canónica,
la migración se detiene. Hace falta una decisión separada sobre conservación
fuera de la columna o eliminación explícita de ese texto. BE-S06 no toma esa
decisión ni agrega una opción para borrar automáticamente los títulos.
Los títulos vacíos o compuestos exclusivamente por whitespace permiten
continuar; la columna solo se elimina después de todas las validaciones.

En una ejecución online normal de Alembic sobre PostgreSQL, la transacción
revierte ante un error. Las guardas además preceden a cualquier actualización,
eliminación o renombrado, de modo que un rechazo no altera valores ni esquema
heredados. El bloqueo se conserva hasta finalizar la transacción y evita que
otra escritura introduzca valores nuevos entre la validación y la conversión.

## Base ya marcada en 20260829_0002

0003 bloquea las mismas tablas y valida primero:

- `intentions.category` y su `category_taxonomy_version`.
- `focus_sessions.category` y su `category_taxonomy_version`.
- `usage_metrics.observed_category`, `declared_category` y su versión compartida.

Si todas las categorías y versiones son válidas, normaliza las cuatro columnas
sin cambiar versiones. No agrega columnas o restricciones, borra filas ni
reescribe propietarios, identificadores o relaciones. Las versiones desconocidas
requieren revisión administrativa, no una sustitución automática.

Si la ejecución antigua de 0002 ya eliminó una actividad, un título o su
formato original, 0003 no puede recuperarlos. Un `unknown` existente se conserva:
no es posible saber si originalmente representaba otra actividad sin un respaldo.
La revisión no certifica el significado de datos ya perdidos.

## Inspección administrativa local

Las siguientes consultas son para una conexión administrativa local autorizada.
El resultado puede contener texto sensible: no lo copies en logs, tickets o PRs.
La migración solo presenta cantidades. Revisar los valores no autoriza por sí
solo a cambiarlos o eliminarlos.

Esta consulta muestra actividades no migrables en 0001, con la misma política:

```sql
WITH policy AS (
    SELECT U&'\0009\000a\000b\000c\000d\001c\001d\001e\001f\0020\0085\00a0\1680'
        || U&'\2000\2001\2002\2003\2004\2005\2006\2007\2008\2009\200a'
        || U&'\2028\2029\202f\205f\3000' AS whitespace
), reviewed AS (
    SELECT id, profile_id, activity AS original_value,
        coalesce(nullif(lower(btrim(activity, whitespace) COLLATE "C"), ''), 'unknown')
            AS normalized_value
    FROM focus_sessions CROSS JOIN policy
)
SELECT id, profile_id, original_value
FROM reviewed
WHERE normalized_value COLLATE "C" NOT IN (
    'study', 'work', 'social', 'video', 'entertainment',
    'communication', 'wellbeing', 'rest', 'other', 'unknown'
);
```

Para revisar otra columna, cambia únicamente tabla y columna en el CTE
`reviewed`, según la tabla de columnas heredadas o la lista de columnas actuales
anterior. No incluyas `title` en el cálculo de categoría. Para títulos en 0001,
usa el mismo CTE `policy` y revisa localmente:

```sql
-- Anteponer el CTE policy de la consulta anterior.
SELECT id, profile_id, title
FROM intentions CROSS JOIN policy
WHERE btrim(title, whitespace) COLLATE "C" <> '';
```

Para versiones en 0002, aplica esta consulta a cada una de las tres tablas:

```sql
SELECT id, profile_id, category_taxonomy_version
FROM usage_metrics
WHERE category_taxonomy_version IS NULL
   OR category_taxonomy_version COLLATE "C" <> 'categories-provisional-v1';
```

## Upgrade, readiness y downgrade

Con la API detenida y una conexión PostgreSQL disponible:

```powershell
.venv/Scripts/alembic.exe current
.venv/Scripts/alembic.exe upgrade head
.venv/Scripts/alembic.exe current
```

El resultado esperado es `20261102_0014 (head)`. `Settings.expected_db_revision`
y `.env.example` apuntan a esa revisión; actualiza también cualquier variable
`EXPECTED_DB_REVISION` fijada en un despliegue. `/api/v1/ready` acepta el nuevo
head y devuelve 503 si la base aún está en 0001, 0002 o 0003.

La revisión `20261006_0004_intervention_response_idempotency.py` agrega
`client_response_id` NOT NULL a `intervention_response_events`, asigna UUID
a eventos históricos, retira el valor por defecto y crea la restricción
única `(profile_id, client_response_id)`. No cambia la política de categorías.
Las rutas de validación actuales incluyen base vacía → head, 0002 → head
y 0003 → 0004 con preservación de eventos. El downgrade 0004 → 0003 retira
la restricción y la columna del client ID; no conserva esas claves para un
upgrade posterior. La API actual requiere 0004.

El downgrade 0003 → 0002 solo cambia la revisión: conserva el esquema y los
valores normalizados. El downgrade 0002 → 0001 renombra `focus_sessions.category`
a `activity`, conserva las categorías canónicas de intenciones y métricas y
restaura `title` vacío, sin fabricar texto original. Las columnas y requisitos
NOT NULL de 0001 permiten nuevas inserciones que suministren sus campos
obligatorios; esas filas pueden volver a actualizarse a head.

No se reconstruyen mayúsculas, espacios ni texto eliminado. El downgrade de
0002 sigue eliminando metadatos de BE anteriores (versiones, contexto nuevo,
identificadores de replay e historial de respuestas) según su contrato original;
no equivale a restaurar un respaldo. Para recuperación exacta hace falta un
respaldo anterior. No se debe hacer downgrade con clientes de la API actual
escribiendo en el esquema antiguo.

## Pruebas y estado real de PostgreSQL

`tests/test_legacy_category_migration.py` comprueba las diez categorías,
variantes de caja y whitespace, nulos/vacíos, rechazos sin filtración de texto,
versiones exactas, título no usado para inferencia, guardas antes de escritura
o DDL, SQL PostgreSQL, downgrades y coherencia de taxonomía/head.
Las pruebas de política ejecutan expresiones SQL en pequeñas tablas SQLite
con `btrim` y colación emulados; las de orden usan operaciones simuladas.
**No ejecutan migraciones ni prueban locks o transacciones PostgreSQL.**

`tests/integration/test_legacy_category_migration.py` contiene pruebas que usan
PostgreSQL real y Alembic. Cada caso crea un esquema aleatorio aislado dentro
de una base cuyo nombre debe terminar en `_test`, comprobado antes de conectarse.
No usan la base de aplicación ni alteran los datos de los otros casos de API.
Cubren 0001 → head, 0002 → head, 0003 → 0004 con eventos existentes,
filas/relaciones/propietarios, normalización,
rechazos sin cambios parciales, título preservado, versiones desconocidas,
downgrade con nuevas inserciones, re-upgrade, `alembic current` y readiness.

```powershell
.venv/Scripts/python.exe -m pytest -m "not integration"
.venv/Scripts/python.exe -m pytest -m integration --collect-only -q
$env:RUN_INTEGRATION = "1"
$env:TEST_POSTGRES_DB = "bienestar_test"
.venv/Scripts/python.exe -m pytest -m integration -x --tb=short
# Solo migraciones BE-S06, cuando la conexión esté disponible:
.venv/Scripts/python.exe -m pytest tests/integration/test_legacy_category_migration.py -x --tb=short
```

### Registro histórico de BE-S06 (2026-10-03)

En aquella entrega, el intento del 2026-10-03,
repetido fuera del sandbox, falló en el fixture inicial antes de ejecutar
cualquier cuerpo de integración:

```text
sqlalchemy.exc.OperationalError: (psycopg.errors.ConnectionTimeout) connection timeout expired
- host: 'localhost', port: 5432, hostaddr: '::1': connection timeout expired
- host: 'localhost', port: 5432, hostaddr: '127.0.0.1': connection timeout expired
```

Los 28 casos BE-S06 existentes entonces solo se recopilaron. Los resultados
de calidad e integración de aquel intento se incluyeron en su PR; ese
intento no acreditó migraciones exitosas contra una base real.

### Evidencia posterior hasta 0004

El [PR #10 de BE-F05](https://github.com/sebastiancortes98/bienestar-digital-backend/pull/10),
ya fusionado, registra 147 pruebas de integración PostgreSQL aprobadas en
la suite completa, incluidas instalación vacía → 0004, 0002 → 0004 y
0003 → 0004 con conservación de eventos e identificadores generados.
`tests/integration/test_legacy_category_migration.py::test_upgrade_from_0003_preserves_existing_response_events`
es la prueba concreta de esta última ruta. Se reconoce esa evidencia
previa sin atribuirla a la ejecución fallida de BE-S06 ni a esta revisión.
No se ejecutan Docker, PostgreSQL o migraciones online en esta actualización
documental; consultar el head o recopilar pruebas no los sustituye.

## Riesgos y limitaciones

El bloqueo exclusivo detiene también lecturas de las tablas afectadas; usa una
ventana de mantenimiento. El recorrido de las tablas puede ser costoso con
muchos datos. Se requiere una ejecución online: generar SQL offline se rechaza
porque no permitiría validar valores antes de alterar el esquema. La seguridad
transaccional descrita presupone el entorno Alembic PostgreSQL del repositorio.

La aprobación de una taxonomía definitiva, cualquier equivalencia futura y la
política de conservación de títulos siguen pendientes. No se modifican
`entities.py`, `mvp.py`, la taxonomía del dominio ni tareas de Facundo.

Referencias: [btrim/lower de PostgreSQL](https://www.postgresql.org/docs/current/functions-string.html),
[bloqueos de PostgreSQL](https://www.postgresql.org/docs/current/explicit-locking.html) y
[transacciones de Alembic](https://alembic.sqlalchemy.org/en/latest/api/runtime.html).


BE-S22 agrega `0008` después de `20261025_0007`: dirección personal y FK nullable en métricas, sin backfill ni cambios a categorías o snapshots históricos. Véase [ADR-0005](adr/0005-guiding-intentions.md). Las referencias a `0002`–`0004` describen revisiones históricas.

BE-S23 incorpora `20261029_0009` después de `0008`: solo hábitos, cumplimientos e integridad de propietario. No altera categorías ni snapshots; [contrato y reversión](habits.md).

BE-S24 agrega `20261030_0010` desde `0009`: goals/goal_tasks y goal_id nullable en hábitos, checks, unicidades, FK e índices. Sin backfill ni cambios en categorías, snapshots, hábitos y cumplimientos previos. Downgrade retira datos y vínculos BE-S24, conservando hábitos/cumplimientos. [Contrato y límites](goals.md).

BE-S25 añade `20261102_0011` desde `20261030_0010`: agenda_items, unicidad `(id, profile_id)` de GoalTask, FK compuesta, checks e índice único parcial de tarea activa. No hay backfill ni cambio de datos anteriores. Downgrade elimina agenda y unicidad nueva; preserva objetivos, tareas, hábitos y cumplimientos. [Contrato y reversión](agenda.md).

BE-S26 añade `20261102_0012`, desde `0011`, para recibos de
aplicación idempotente. Preview no persiste filas. Upgrade preserva la agenda y datos
anteriores; downgrade elimina solo recibos y conserva horarios ya aplicados. No añade
bandera de flexibilidad ni cambia migraciones anteriores. [Contrato BE-S26](agenda.md#replanificación-revisable-be-s26).

BE-S27 añade `20261102_0013` desde `0012`: `personal_messages`, índice por perfil y
creación, límite de contenido y FK en cascada. Upgrade conserva tablas anteriores;
downgrade elimina únicamente mensajes personales.

La ampliación BE-S27 añade `20261102_0014` desde `0013`: momentos (máscara 1–7),
active=true y referencias opcionales con FK de propietario a GuidingIntention y Goal.
Reduce content a 120; si hay textos mayores, rechaza el upgrade sin truncar datos.
Las filas previas conservan texto/fechas y reciben intervention, active=true y vínculos
null. Downgrade retira configuración y referencias, preservando mensajes y texto.

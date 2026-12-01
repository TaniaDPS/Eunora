# P-04 — Validación del contrato backend de foco

Fecha: **7 de noviembre de 2026**. Estado: **confirmado por el solicitante tras
fusionar backend #38**, merge `a5910f9`. Base backend: `45ef39c`, merge de
P-03 (#37), confirmado junto al merge frontend #10 (`d5e5c23`).

## Implementación y alcance

El PR incluyó la corrección P2 `ed97ba1`: una intención vinculada sin `ends_at`
es abierta; conserva `starts_at` y aplica el límite superior solo cuando existe.
El [CI final #59](https://github.com/sebastiancortes98/bienestar-digital-backend/actions/runs/42371959276)
aprobó 1.744 pruebas unitarias y 277 PostgreSQL, calidad, OpenAPI y Alembic;
cobertura de líneas 96,96% y ramas 90,06%. La evidencia local original inferior
corresponde a la implementación previa a esa corrección.

El [contrato](focus-contract.md) añade historia/detalle, búsqueda por clave cliente,
eventos de pausa/reanudación/descanso y cierre recuperable sobre las rutas existentes.
Se conserva una sesión sin finalizar por perfil y el aislamiento por Bearer.
Las referencias opcionales a tarea o agenda se validan por propietario y disponibilidad.

La única tabla nueva es `focus_events`; las fases y duraciones se derivan de sus
intervalos. Se reutilizan el lock de propietario, paginación, errores y detector
existentes. La lectura de una página obtiene los eventos en una sola consulta.
No se incorporan dependencias, un framework de eventos ni cambios de frontend.

La precisión de tiempo se conserva hasta sumar los intervalos de trabajo. Pausas
y descansos no cuentan. El cierre con clave devuelve el resultado original al
reintentar; las claves con otro contenido, eventos fuera de orden y transiciones
inválidas dan conflicto. El cuerpo antiguo de cierre conserva su comportamiento.

Las métricas deben caber en un intervalo de trabajo válido. Capturas de pausas,
descansos o que cruzan fronteras conservan abstención; una captura retrasada de un
intervalo válido puede procesarse. La pausa no amplía una intención técnica.
Un evento atrasado no puede cambiar ventanas de métricas ya registradas.

Migración **`20261107_0016`**, desde `0015`, con FK compuestas y unicidades. No
reconstruye eventos ni duración efectiva de sesiones anteriores: quedan null;
una sesión anterior que reciba nuevos eventos conserva total desconocido y abstención.
Readiness, `.env.example`, configuración y CI exigen la nueva revisión.
Un `.env` existente debe actualizarse al migrar el entorno.

## Evidencia local

| Comprobación | Resultado |
| --- | --- |
| `pytest -m 'not integration' -q` | **1.741 aprobadas, 277 deseleccionadas**, 133,59 s. |
| Casos específicos de foco | **23 aprobados**, 6,21 s, también incluidos en la suite completa. |
| Regresión inicial de propiedad y métricas | **172 aprobados**, 30,29 s. |
| Ruff y formato | Aprobados, 173 archivos. |
| Mypy | Aprobado, 88 archivos. |
| OpenAPI | **72 operaciones, 69 protegidas**, inventario generado. |
| Alembic | Head único `20261107_0016`; inspección de scripts, sin migrar una base local. |

Los escenarios de foco comprueban 10 minutos de trabajo + 5 de pausa + 10 de
trabajo = **1.200 segundos efectivos**, pausa durante descanso, replays después
del cierre, claves cruzadas, offsets equivalentes, orden/fechas, referencias propias,
aislamiento, filtros, sesiones anteriores y abstención de métricas.

Las cuatro pruebas PostgreSQL nuevas cubren eventos/cierres concurrentes,
transiciones en competencia, FK real/borrado y upgrade/downgrade/reupgrade con
sesiones históricas. Las comparaciones de migraciones anteriores también exigen
que las tres columnas nuevas de foco queden null y los campos previos se conserven.
Se ejecutarán en CI y sus resultados se registrarán en el PR;
la ejecución SQLite local no las sustituye. Se adapta la comparación de respuestas
de sesiones activas: el intervalo abierto avanza con el reloj, conservando identidad
y estado; la duración de una sesión finalizada permanece estable.

## Pendientes de certificación

P-04 no certifica C05 completo. La integración del temporizador y recuperación
móvil corresponde a P-05, cuya continuación autorizó el solicitante tras confirmar
el merge de #38, con alcance limitado a la conexión de foco. El APK en teléfono,
cortes reales, captura Android y los recorridos integrales mantienen sus tareas
posteriores. No se inicia otra tarea ni se fusiona el PR automáticamente.

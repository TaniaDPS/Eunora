# P-14 — Validación técnica y límites

Bases confirmadas: backend #47, merge `ff31c512c37c75b78ba78f1fdf542bce4779a6bf`,
frontend #20, merge `06bbf954abeb834aeb63590658d7d6dfa6a378ef`. Los checks de los
merges estaban en curso al revisarlos; no se reejecutaron para reconfirmar P-13.
El solicitante confirmó ambos merges antes de avanzar.

Se incorpora la consulta [de apoyo contextual](support-context-contract.md), su
selección por relaciones/disparadores y el cliente Flutter serial con reservas de
repetición persistentes por API/perfil. Inicio, preparación y detalle de intervención
presentan sus fuentes separadas. El preset de foco no se modifica por la regla.

La validación local empieza por los casos afectados: selección propia/ajena, contexto
inactivo, prioridad, edición, preferencias, permiso vigente de métricas para desvío,
ausencia de evidencia, mayor tramo de trabajo sin pausas, fechas independientes,
aislamiento, repetición, reinicio, cambio de perfil durante HTTP y ancho 320 px.
Una prueba PostgreSQL ejecuta el endpoint con eventos y relaciones reales y comprueba
borrado del perfil. No se añaden migraciones ni backfill a `20261110_0020`.

## Evidencia inicial (backend `8f2964a`, frontend `0402538`)

Estos resultados pertenecen a la implementación revisada, no aprueban los nuevos
SHA de la corrección descrita más abajo.

Resultados focales: primera ejecución backend 32 aprobadas y un fallo de comparación
de fecha SQLite corregido normalizando UTC; comprobación posterior de ocho casos
afectados e integración PostgreSQL aprobada (los grupos se solapan). Flutter: 50
pruebas afectadas aprobadas; formato de 280 archivos. Los resultados de calidad y
SHA finales se registran en los PR.

Calidad final backend: Ruff y formato aprobados (204 archivos), mypy sin incidencias
en 104 fuentes, inventario OpenAPI coincidente (85 operaciones, 82 protegidas).
Dos casos finales de catálogo de autenticación/aislamiento aprobados. Flutter añade
una regresión de ausencia aprobada para conservar el motivo de preferencias
deshabilitadas; el análisis completo detectó solo tres avisos de estilo en ese test,
corregidos y comprobados después con análisis de los archivos afectados sin incidencias.

El CI completo se activa una vez por los nuevos PR a `main`: suites backend y
PostgreSQL, migraciones, calidad y cobertura; formato/análisis Flutter, suite,
build Android y emuladores API 24/33/36. Queda pendiente de revisión posterior,
sin polling, dispatch manual ni pruebas adicionales para reconfirmar un SHA aprobado.
Se conserva el proceso normal de APK y no se utilizan dispositivos físicos.

Los límites de repetición son reservas locales, no una cuota global entre clientes
ni evidencia de visualización. Una consulta cancelada puede consumir su reserva.
Las reglas no prueban mejora de rendimiento, cansancio ni causalidad. No se certifica
el 90 % de la release ni se avanza a P-15 antes de confirmar estos merges.

## Corrección coordinada de los hilos P2 (#48 / #21)

Las ramas existentes se conservan. El objetivo de una intervención se resuelve desde
su métrica/foco, mediante `goal_task_id` o mediante `agenda_item_id` y la tarea real
de Agenda. Se mantienen filtros de propietario en foco, Agenda, tarea y objetivo,
y de tarea/objetivo sin archivar. No se sustituyen relaciones con UUID del cliente
ni se modifica el contrato, la prioridad, las preferencias o las reglas.

La preparación Flutter observa el ciclo de vida: oculta mensaje/recomendación al
dejar primer plano e invalida respuestas pendientes. Al reanudar consulta de nuevo
la actividad vigente y solo aplica la respuesta más reciente, conservando preset,
duración personalizada, preferencia local y texto en edición. `dispose` retira el
observador. El selector API/perfil y su serialización permanecen intactos.

Validación local de esta corrección: **13 unitarias y 6 PostgreSQL aprobadas**. Cinco
casos PostgreSQL nuevos crean el recorrido real con sesión iniciada por endpoint,
métrica e intervención: Agenda/tarea directa, archivo de tarea/objetivo, propietario
ajeno y Agenda independiente sin objetivo inventado. El resto mantiene las
regresiones de selección/reglas. Ruff y formato: **204 archivos**; mypy: **104
fuentes**; inventario OpenAPI coincidente (**85 operaciones / 82 protegidas**).

Cinco regresiones Flutter nuevas comprueban reanudación a 320 px con preset normal
y personalizado, edición abierta, respuestas obsoletas antes/después de reanudar,
limpieza al disponer, desactivación remota y reservas reales sin duplicación. Los
resultados nuevos son **500 pruebas Flutter aprobadas y 1 omitida** (integración
opcional con API de desarrollo), `flutter analyze` sin incidencias y formato de
**281 archivos** aprobado. Los SHA y enlaces se registran en los PR; los CI anteriores
se consultaron solo como referencia. Cada push final activa
su CI normal (suite backend/migraciones y build Android API/emuladores 24/33/36),
sin dispatch ni reutilización de APK; se informa pendiente hasta revisión posterior.
No se realizan pruebas físicas, merge, rebase, squash, force-push ni trabajo P-15.

# P-13 — Validación técnica y límites

Base fusionada: backend `8d621924aaab6f9308e0126856dc0693dc050c5c` (#46), frontend
`422b9e362bfe7409f7f44c34b1e27981cf4af1c9` (#19). Se verificaron los merges y los
checks existentes antes de trabajar; los workflows de esos merges seguían en curso
al consultarlos. No se reejecutaron para obtener otra confirmación.

La tarea incorpora el [contrato de analítica](analytics-contract.md), su ruta,
transiciones durables de progreso e integración Flutter. Conserva el resumen semanal
heredado, los límites de datos locales y el consentimiento independiente de bienestar.

Validación focal:

- Backend: 72 casos de agregación, objetivos y PostgreSQL aprobados en la primera
  implementación. Incluyen deduplicación, ventanas ambiguas, fronteras, ausencia/cero,
  cobertura, foco sin dobles intervalos, DST de 23/25 horas, comparación equivalente,
  aislamiento, cascada y migración sin backfill. Los casos afectados se vuelven a
  comprobar cuando cambia su implementación; los resultados finales van en el PR.
- Flutter: 131 regresiones afectadas de analítica y bienestar aprobadas; siete casos
  nuevos de conexión API, periodos, zona, DST, conservación local sin red, errores y
  ancho 320 px aprobados. Se añade la comprobación de días independientes para los
  patrones y se actualizan dos títulos que atribuían causalidad/estabilidad no medida.
- Ruff, formato, mypy, inventario OpenAPI y análisis Dart se ejecutan sobre el cambio
  final. Las comprobaciones completas de ambas plataformas se ejecutan una vez por
  PR final; no se esperan ni se consultan periódicamente sus workflows.

Comprobaciones finales de los casos afectados: **63 passed** en backend (objetivos,
reporte PostgreSQL con hábitos/intervenciones/pausas, duración desconocida y catálogo
de autenticación) y **21 passed** en Flutter (ocho casos nuevos API/calendario/pantalla
y bienestar descriptivo). Un caso adicional verifica la categoría real `social`
de Android con cobertura completa y sin enviar bienestar privado. Los grupos se solapan con ejecuciones previas y no se
suman como pruebas distintas. Ruff y formato: 198 archivos; mypy: 101 fuentes;
OpenAPI: 84 operaciones, 81 protegidas. Dart: 276 archivos con formato aprobado;
`flutter analyze --no-pub`: sin incidencias.

PostgreSQL se usa únicamente en `bienestar_test` del contenedor exclusivo de pruebas;
no se migró una base del usuario. Flutter usa 3.47.8 / Dart 3.13.7. `timezone` fue
añadido para el calendario privado IANA, sin plugins nativos ni cambios a Gradle.
No se hicieron pruebas físicas ni se reutilizaron APK antiguos.

Corrección de revisión coordinada #47/#20: Agenda y tareas comparten la escritura
atómica de estado/evento; se comprueban repeticiones, aislamiento, rollback ante
fallos reales de escritura y concurrencia entre endpoints. El resumen API transporta
tipos explícitos para «Uso observado» y el periodo previo de igual duración, conserva
los nulos y mantiene las etiquetas demo. La primera comprobación afectada aprueba
113 casos backend y 24 Flutter, con el caso de concurrencia añadido por separado.
Las suites completas, migraciones y calidad backend, build Android y emuladores
API 24/33/36 se verifican en CI sobre los SHA finales, sin dispatch manual. Los SHA,
enlaces y resultados exactos se publican en ambos PR después de comprobarlos.

Ambos PR se dirigen a `main`, sin merge automático. Los recorridos de release
siguen pendientes. No se avanza a P-14 antes de la
confirmación del solicitante. P-17/P-18/P-19/P-20 y la evaluación ML conservan sus
dependencias y puertas de salida; esta tarea no certifica un porcentaje de release.

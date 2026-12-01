# P-06 — Objetivos, tareas y hábitos en modo API

Fecha: 7 de noviembre de 2026. Preparada para revisión sobre main `425b67d`.
Utiliza el backend ya fusionado y la revisión `20261107_0016`; no necesita ampliar
el contrato ni instalar dependencias.

El objetivo se completa por elección explícita en su editor. El 100% de tareas
es progreso, y sin tareas es 0%; ambos son independientes de esa elección. El
estado leído de API usa `completed_at` y se comparte con Progreso y Foco. Reabrir
no desmarca tareas. Los modos demo/empty respetan esa misma semántica.

Categoría visual, duración, fecha informativa, título y frase de apoyo continúan
locales por URL/perfil, conforme a P-00. No son nuevos campos del backend.
Las altas parciales conservan UUID: una tarea cuya respuesta se perdió se recupera
por clave cliente antes de cambiar su posición; un hábito se reconcilia consultando
las páginas existentes antes de modificarlo por PATCH. No se crea una cola genérica.

«Ver todos» mantiene hábitos activos e inactivos, con opciones de edición, consulta
de cumplimientos y archivo. Editar reutiliza el formulario existente y conserva
zona, precisión de horario, realizaciones y vínculo cuando no se cambian. El vínculo
con un objetivo no disponible se conserva hasta que la persona lo quite o sustituya.
Archivar conserva los registros remotos; los errores permiten reintentar.
Un replay que devuelve un hábito archivado se presenta como conflicto, sin afirmar
que se guardó como activo. Una tarea remota que desaparece de la lista no se
recrea como un borrador nuevo desde una edición antigua.

La historia presenta las realizaciones registradas de las últimas 366 fechas,
paginadas. El objetivo semanal usa la configuración actual y puede superarse;
no se reconstruye un calendario histórico de horarios. El resumen de Inicio/Mis
hábitos incluye programados y flexibles como el backend, sin inventar horas para
los flexibles. La recuperación del foco refresca checks desde GoalTask.

## Verificación

Suite local final: **338 pruebas aprobadas y una live omitida** (37 s), incluidas
ocho de protocolo, siete de pantalla y una de refresco de tareas en foco.

```sh
dart format --output=none --set-exit-if-changed lib test
flutter analyze
flutter test
flutter build apk --debug --dart-define=EUNORA_DATA_MODE=api
```

Pruebas específicas: `test/core/api_product_p06_test.dart`,
`test/features/analytics/product_p06_flow_test.dart` y regresiones de foco/reintentos.
Comprueban estados explícitos, respuesta perdida con edición posterior, archivo,
paginación, fechas conservadas, errores visibles y textos privados que no viajan.
Los resultados y CI quedan registrados en el PR.

No hay validación nueva de dispositivo físico ni prueba live contra un despliegue.
El APK API se compila en CI; el SDK Android local no estaba disponible en P-05.
La cola offline general, el historial de programaciones y la agenda/analítica
completas siguen en sus tareas. Los tests con HTTP simulado no certifican esos recorridos.

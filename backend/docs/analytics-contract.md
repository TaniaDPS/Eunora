# P-13 — Analítica real e historia retenida

`GET /api/v1/analytics/report` requiere Bearer y deriva el propietario de la sesión.
No recibe identificadores de perfil ni texto personal. `/summaries/weekly` conserva
su ventana móvil UTC y sus campos; los indicadores de detección excluyen solicitudes
voluntarias. No se usa para etiquetar semanas locales.

## Rango y calendario

Parámetros: `time_zone` IANA (UTC por defecto), `period` (`today`, `week`, `month`,
`last_31_days`; predeterminado `week`), y `start_date`/`end_date` opcionales.
Las fechas son inclusivas, de 1 a 31 días, sin fechas futuras; una semana comienza
el lunes de la zona elegida. Flutter usa la zona de las preferencias del servidor.
Los instantes se filtran con límites UTC `[start, end)`. El día actual termina en
`generated_at`; no se atribuye actividad futura. Los días DST tienen su duración
real y las horas incluyen fecha/offset, conservando horas repetidas.

`period`, `daily` y `hourly` exponen los mismos contadores. `comparison` es el
intervalo inmediatamente anterior de **igual duración transcurrida**, expresado en
UTC; no se etiqueta como «semana pasada». No se promete equivalencia de calendario
si el intervalo incluye DST o una semana en curso. El porcentaje de uso requiere
cobertura completa comparable y denominador positivo; en otro caso es null.

## Fuentes y significado

| Fuente | Semántica |
| --- | --- |
| Uso | `usage_seconds` suma solo observaciones atribuibles íntegramente al intervalo. Null significa ausencia de cantidad atribuible; una ventana observada de cero devuelve 0. Se conserva `unknown` como categoría. |
| Cobertura | Unión de ventanas recibidas y unión de ventanas con `coverage_complete=true`; un tramo completo no acredita captura del resto del día. Se informan ventanas parciales, ambiguas y de frontera. |
| Solapamiento | Una ventana idéntica por categoría se cuenta una vez. Categorías distintas de la misma ventana se suman si caben en su duración. Duplicados contradictorios o ventanas distintas solapadas se excluyen del tiempo atribuible, sin borrar los datos fuente. |
| Fronteras | No se reparte uniformemente un agregado entre medianoches u horas: no conocemos su distribución. Puede existir un total de periodo conocido y distribución diaria/horaria incompleta. |
| Foco | Unión y recorte de intervalos `work` de `focus-v1`, reutilizando el contrato de eventos. Pausas/descansos no cuentan. Sesiones antiguas o sin eventos conservan duración desconocida y se informan aparte. |
| Pausas | Completadas/abandonadas por instante de fin. Solo se suman segundos efectivos medidos de ejecuciones íntegramente atribuibles; se informan fronteras y duraciones desconocidas. Aceptar una intervención no completa una pausa. |
| Intervenciones | `interventions_generated` y `intervention_responses` cuentan solo intervenciones automáticas. `interventions_requested` y `requested_intervention_responses` cuentan las voluntarias (`user_requested`). Generaciones por `generated_at`; respuestas por `responded_at` y estrategia de la intervención original, aunque se haya generado antes del rango. |
| Hábitos | Cumplimientos conservados por `completed_on`, la fecha calendario registrada por la persona. No se reinterpreta su zona histórica desde la configuración actual ni se inventa programación pasada. El contador horario es null. |
| Objetivos/tareas | Estado actual separado de finalizaciones/reaperturas registradas en `progress_events`. Una repetición sin cambio no añade eventos. Se registran en la misma transacción y con el mismo instante de cambio. |

La migración `20261110_0020`, desde `0019`, crea `progress_events`, sus FK de
propietario y su índice temporal. No fabrica historia anterior. Archivo conserva
los eventos; borrar el recurso/perfil elimina los correspondientes por cascada.
Los conteos de eventos no equivalen a objetivos únicos: completar, reabrir y completar
produce dos finalizaciones y una reapertura. Los contadores de estado actual y de
objetivos actualmente completados cuyo último fin está en el periodo son separados.
Las tareas comparten la transición de completitud entre los endpoints de tareas y
Agenda: ambos mantienen estado y evento en la misma transacción bajo el bloqueo de
propietario. Un PATCH vacío o repetido no añade eventos; una actividad independiente
de Agenda no crea eventos de tarea.

El servidor acota cada fuente a 20.000 filas. Si el volumen exige más devuelve 422
para acotar la consulta, sin truncar silenciosamente. Las lecturas son del estado
retenido actual: envíos tardíos, correcciones y retención pueden cambiar un reporte
posterior. No se promete una fotografía histórica inmutable ni aislamiento serializable.
El armado del reporte se ejecuta fuera del event loop; no hay consulta por cada hora.

## Origen de las sugerencias

La separación se aplica a `period`, `comparison`, `daily` y `hourly`. Los campos
nuevos son aditivos; los contadores anteriores representan exclusivamente el
detector. No se borran registros ni se filtra el historial de intervenciones.
Las demostraciones locales no llegan al servidor. El resumen móvil separa las
respuestas terminales; los aplazamientos siguen en el reporte de eventos pero
no cuentan como respuestas definitivas. Progreso personal conserva las
aceptaciones reales de ambos orígenes. El resumen semanal de siete días también
excluye las solicitudes de sus contadores de detección, incluyendo falsos positivos.
No se deduce una tasa de aceptación dividiendo eventos de fechas distintas.

## Flutter y bienestar local

Resumen, Tiempos, Progreso y Perfil usan el contrato real en modo API. Tiempos permite
Hoy/Semana/Mes/rango, muestra fuentes por separado, fechas/zona y ausencia de datos.
Perfil distingue días desde la creación del perfil, foco de la semana y pausas
completadas; elimina sus contadores fijos en modo API. Los objetivos semanales no
se calculan contando todo el listado actual ni se inventa una planificación histórica.
En el resumen API, `usage_change_percent` se presenta como «Uso observado», incluye
todas las categorías observadas y conserva el periodo anterior de igual duración
transcurrida. El modelo móvil transporta el tipo de uso y de comparación explícitos;
las etiquetas de tiempo recreativo y semana anterior se reservan a los datos demo.

Bienestar combina localmente la analítica de los últimos 31 días, la historia
numérica propia autorizada y los registros que la persona conserva solo en su
dispositivo. `timezone` 0.11.2 permite convertir estos últimos sin enviarlos.
Un fallo remoto conserva la vista local con aviso explícito. Notas y títulos siguen
locales; tampoco entran a variables ML. El porcentaje sobre escalas ordinales se
sustituye por diferencias descriptivas en puntos. Las asociaciones requieren días
independientes, no múltiples observaciones del mismo día, y no afirman causalidad.
Sin cobertura suficiente no se inventa un contraste de uso ni un patrón de bienestar.

Desplegar la migración y `EXPECTED_DB_REVISION=20261110_0020` antes del cliente.
La validación técnica no certifica el 90 %, un despliegue ni Android físico.

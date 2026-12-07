# BE-8: contrato de captura general

Actualización BE-9: `general_usage_v1` incorpora reglas optativas de intervención.
El comportamiento vigente se describe en [motor general](general-usage-rules.md).
Este documento conserva la auditoría y los contratos de recepción de BE-8.

Base auditada: `origin/develop` en `ce3477a`, actualizada antes de crear
`feat/general-usage-context`. Este cambio prepara recepción y almacenamiento;
no implementa captura cotidiana nativa ni intervenciones fuera de Enfoque.

**Corrección P1:** el aviso histórico describe Enfoque y no autoriza el alcance
general. La recepción de `general_usage_v1` y `unknown_v1` está **apagada por
defecto** (`GENERAL_USAGE_CAPTURE_ENABLED=false`). Habilitarla exige aviso
ampliado y aceptación explícita; véase el [contrato de alcance para Perfil,
onboarding y captura Kotlin/Flutter](general-usage-consent-scope.md).

## Diagnóstico confirmado

- `services/metrics.py` ya admitía métricas sin sesión, con contexto `none`.
  Ya tenía huella SHA-256 normalizada a UTC, unicidad por propietario/ID,
  bloqueo del perfil compartido con consentimientos, y rechazo de solapamientos
  de una misma categoría/taxonomía. Cambiar de contexto no separaba esa serie.
- La intención principal ya se asociaba por propietario y contención de **toda**
  la ventana en `guiding_intentions.started_at/ended_at`. Su asociación por sí
  sola no habilitaba detección. Se reutiliza esa consulta; no se inventan
  intenciones técnicas, categorías declaradas ni sesiones.
- `detection.py` requiere intención técnica o foco válido. BE-2 acumula evidencia
  de trabajo `focus-v1` mediante `session_offtask.py`, con su política de
  categorías, cobertura, consentimiento, consumo y umbral existentes.
- `consents.py` valida consentimiento vigente al recibir y serializa cambios
  mediante el mismo bloqueo del perfil. El contrato histórico acepta ciertos
  envíos anteriores a la concesión actual; BE-2 excluye evidencia anterior a
  una revocación/nueva concesión para sus decisiones. Esa aceptación histórica
  está cubierta por pruebas y **se conserva**.
- `preferences.py` ya contiene zona horaria, frecuencia máxima, silencio,
  pausa y opciones de sugerencias/notificaciones. No proporciona límites de
  ocio ni un horario de sueño. No se cambia en BE-8.
- Los esquemas/modelos y migraciones ya tienen cobertura nullable, referencias
  a intención principal, tiempos, categorías/versiones y exclusiones de features.
  `context_type` es VARCHAR(20), con Enum SQLAlchemy no nativo y sin CHECK que
  enumere sus valores. `GENERAL_USAGE_V1` cabe en la columna existente.
- BE-6 exige contexto admitido, snapshot válido, intervención individual,
  respuesta explícita, consentimiento independiente y registro de procedencia.
  Las decisiones acumuladas de BE-2 tampoco se convierten automáticamente en
  ejemplos individuales de aceptación.
- `UsageCaptureRuntime.kt` exige `focusId` y `workEnd`, permiso real del lector,
  política vigente, pausa local y lease de consentimiento. El controlador Dart
  obtiene consentimiento y límites de trabajo; no configura captura general.
  El uploader conserva IDs/cuerpos en outbox, valida permisos, descarta ventanas
  previas a una nueva concesión, agrupa por contexto/cobertura y no divide
  duraciones agregadas en fronteras que no conoce.
- Se revisaron también eventos de foco, aislamiento, exportación de privacidad,
  extracción BE-6, resumen y analítica. Estos últimos ya leen `UsageMetric`:
  los segundos agregados generales se vuelven disponibles para esas consultas;
  no se añade un historial por aplicación ni otra fuente de contabilización.

## API aditiva

`POST /api/v1/usage-metrics` mantiene los campos anteriores y añade
`capture_context`, opcional y nullable:

| Valor de entrada | Identificadores permitidos | Contexto persistido | Comportamiento |
| --- | --- | --- | --- |
| `general_usage_v1` | Sin intención técnica ni foco | `general_usage_v1` | Captura cotidiana explícita; almacenamiento sin detector |
| `focus_work_v1` | `focus_session_id` obligatorio | `focus_session` | Ventana íntegra dentro de un bloque `focus-v1`; BE-2 conserva sus reglas |
| `unknown_v1` | Sin intención técnica ni foco | `none` | Evidencia con contexto insuficiente; no detección ni entrenamiento |
| omitido o `null` | Contrato anterior | `none`, `intention` o `focus_session` | Semántica histórica; ausencia de foco nunca implica uso cotidiano |

El identificador de intención principal **no es entrada del cliente**. Se devuelve
`guiding_intention_id` solo si una intención de ese propietario cubre toda la
ventana. Una ventana que cruza un cambio queda con esa referencia nula; el
servidor no elige la intención actual para atribuirle el pasado.

`capture_context` selecciona validación en la entrada y forma parte de la huella;
no añade una columna ni se devuelve como campo espejo. La salida y los GET/export
conservan `context_type`, referencias, categoría, cobertura y trazabilidad.
El contexto cotidiano lleva la versión en `general_usage_v1`; en foco la
versión temporal está en la sesión `focus-v1`. Los consumidores deben admitir
el nuevo valor de contexto en lecturas compartidas con clientes nuevos.

Se conservan categoría y `category_taxonomy_version`, segundos **observados**,
aperturas (nullable significa desconocidas), ventanas de hasta 24 horas,
cobertura triestado y `client_metric_id`. Solo se recibe información agregada;
campos extra como paquetes, títulos, contenido o una intención principal
suministrada por el cliente son rechazados.

Las ventanas se interpretan como `[window_start, window_end)`, con zona explícita.
El contrato nuevo requiere fin real, sin ventana futura ni tolerancia de un
segundo para aumentar la duración observada. Se normalizan sus límites a UTC
antes de consultas y almacenamiento. El margen histórico de reloj se conserva
solo para cuerpos anteriores.

## Consentimiento y permisos

Todo envío, incluidos reintentos, sigue exigiendo `usage_metrics_processing`
vigente y con un aviso admitido al recibir. Enfoque sigue admitiendo el aviso
histórico. General y `unknown_v1` requieren `GENERAL_USAGE_CAPTURE_ENABLED=true`
y una concesión explícita de `USAGE_METRICS_GENERAL_NOTICE_VERSION`
(`usage-general-v1`), protegida con `presented_notice_version`; el aviso histórico
no satisface ese alcance. Para cualquiera de los tres valores nuevos se exige además:

1. Concesión de un aviso que autorice el alcance al inicio de captura.
2. Ausencia de revocaciones, acciones restrictivas o avisos incompatibles
   posteriores a ese inicio, incluso después del fin de ventana.
3. Un único período de autorización continuo hasta la recepción. Repetir una
   concesión del mismo aviso no interrumpe el período.

Una nueva concesión no autoriza datos del período anterior ni del intervalo
revocado. Un replay de un registro antes válido también recibe 403 después de
una revocación/nueva concesión. Todas estas lecturas ocurren bajo el bloqueo
del propietario, antes de resolver idempotencia y escribir.

La validación temporal nueva es optativa para cuerpos históricos, de modo que
BE-1/BE-2 mantienen sus contratos. **No permite afirmar que todo registro
histórico almacenado fue capturado con autorización temporal comprobada.**
Tampoco se puede reclasificar un `none` histórico como evidencia cotidiana válida.
Endurecer globalmente esa aceptación necesitaría una revisión incompatible
separada; no se oculta ese cambio dentro de BE-8.

El consentimiento PostgreSQL no prueba permiso Android, continuidad del lector,
visibilidad del servicio ni autorización del sistema operativo. El backend no
concede ni renueva permisos/leases nativos. Kotlin/Flutter deberán comprobarlos
de forma independiente, cortar ventanas al perder autorización y descartar
datos pendientes no autorizados. No se extienden leases en este PR.

El consentimiento de entrenamiento sigue siendo independiente: ni su concesión
activa captura, ni su revocación impide almacenar uso autorizado para el producto.
El estado `is_active` del consentimiento histórico no acredita alcance ampliado.

## Cobertura, particiones e integridad

`coverage_complete=true` expresa continuidad conocida por el capturador;
`false` expresa cobertura parcial; `null` expresa cobertura desconocida. No
representan permiso Android y no implican que toda la ventana sea tiempo en apps.
El tiempo inactivo/excluido no se rellena. Solo se almacenan los segundos y las
aperturas que el cliente observó. Foco versionado con cobertura distinta de
`true` se almacena sin evidencia válida para detectar.

La captura general nunca ejecuta reglas ni Random Forest, aun con cobertura
completa e intención principal. Su resultado tiene `strategy_name=capture`,
`strategy_version=general-usage-v1`, score cero y ninguna intervención:

| `detection_reason` | Interpretación |
| --- | --- |
| `general_usage_incomplete_coverage` | Cobertura parcial |
| `general_usage_unknown_coverage` | Cobertura desconocida |
| `general_usage_missing_guiding_intention` | No hay intención principal que cubra toda la ventana |
| `general_usage_detection_pending` | Almacenado; falta implementar BE-9 |

La prioridad de estos motivos es cobertura y luego intención; los campos
devueltos conservan ambas condiciones aunque solo haya un motivo resumido.
No se generan features elegibles: snapshot nulo y exclusión `invalid_context`.

Las garantías de escritura son:

- Mismo propietario/ID y cuerpo idéntico: 200, mismo registro e intervención.
  Cuerpo diferente con el mismo ID: 409. Las huellas históricas no cambian si
  `capture_context` está ausente o es nulo.
- Se conserva el rechazo de solapamiento por categoría/taxonomía para todos los
  cuerpos. Las fronteras adyacentes son válidas.
- Una ventana general no puede solaparse con datos de otro contexto, aun con
  distinta categoría o taxonomía. Se comprueba en ambos órdenes de llegada,
  incluso cuando el otro cliente usa el cuerpo histórico.
- Categorías generales distintas pueden compartir **exactamente** la misma
  ventana/taxonomía/cobertura. Su suma debe ser menor o igual a la ventana real.
  Solapamientos parciales, cobertura contradictoria y sobrecontabilización dan 409.
- No se admite captura general que cruce trabajo de foco conocido, aunque aún
  no existan métricas de ese foco. Se reutilizan sus eventos; se reserva
  conservadoramente el tramo de sesiones sin evidencia temporal fiable.
- Una reanudación o fin de descanso tardío no puede transformar en trabajo un
  intervalo general ya almacenado. Se reutiliza la comprobación temporal de
  eventos de foco y el mismo bloqueo del perfil. No cambia la regla acumulada.
- Propietarios distintos mantienen series, referencias y bloqueos separados.

Los errores conservan el envelope habitual: 403 para autorización, 404 para
referencias ajenas/inexistentes, 409 para idempotencia/partición/contexto de
trabajo incompatible y 422 para payload o intervalo inválido. No hay migración,
nuevo índice, tabla, tarea programada ni modificación de CI.

## Ejemplos

Estos payloads solo se reciben operativamente con el flag habilitado y aviso
ampliado aceptado explícitamente. Reemplazar las fechas por una ventana pasada
dentro de ese período autorizado. Una intención principal es
opcional para almacenar, y su ausencia queda explícita en la respuesta.

```json
{
  "client_metric_id": "91c3c15c-2c8d-47d1-ab6c-79df5f541288",
  "capture_context": "general_usage_v1",
  "observed_category": "social",
  "category_taxonomy_version": "categories-provisional-v1",
  "window_start": "2026-12-05T12:00:00Z",
  "window_end": "2026-12-05T12:05:00Z",
  "observed_duration_seconds": 120,
  "opening_count": 2,
  "coverage_complete": true
}
```

Variantes válidas del mismo esquema, cada operación con un ID nuevo:

- General parcial: `coverage_complete: false`, conservando segundos observados.
- General desconocida: `coverage_complete: null`; no convertirla a completa.
- Contexto desconocido/transición no delimitable: `capture_context: unknown_v1`,
  sin referencias. Puede tener cobertura completa y aun así contexto desconocido.
- Trabajo: `capture_context: focus_work_v1` y `focus_session_id` de una sesión
  propia `focus-v1` cuyo bloque contenga los cinco minutos completos.

Ejemplos inválidos, expresados como cambios sobre el JSON anterior:

| Cambio | Resultado |
| --- | --- |
| General o `unknown_v1` con configuración predeterminada | 403 `general_usage_capture_disabled` |
| Flag activo, pero solo autorización histórica de Enfoque | 403 `general_usage_consent_required` |
| Añadir `focus_session_id` o `intention_id` al contexto general | 422 |
| `focus_work_v1` sin sesión | 422 |
| `focus_work_v1` con sesión de otro propietario | 404 |
| `focus_work_v1` durante descanso o cruzando dos bloques | 409 |
| Duración 301, límites iguales/invertidos, sin zona o más de 24 h | 422 |
| Inicio previo al primer consentimiento, a una nueva concesión o captura que cruza revocación | 403 |
| Nuevo ID, misma categoría y ventana ya recibida | 409 |
| Misma ventana, otra categoría de 181 s después de los 120 s anteriores | 409 |
| General que cruza trabajo, aunque la categoría sea distinta | 409 |
| Mismo ID, `opening_count` cambiado | 409 |

## Transición y trabajo pendiente de Kotlin/Flutter

Un solo capturador debe poseer el cursor y la partición del tiempo. No ejecutar
una captura general y otra de foco sobre los mismos eventos del dispositivo.

| Estado o frontera | Acción futura del capturador |
| --- | --- |
| Autorizado, sin trabajo | Agregar como `general_usage_v1` |
| Inicio/reanudación de trabajo confirmado | Cerrar general exactamente en la frontera; iniciar `focus_work_v1` |
| Pausa/descanso/fin confirmado | Cerrar trabajo; iniciar general si permisos y lease siguen vigentes |
| Evento de foco pendiente, conflicto o frontera no observable | Detener o conservar agregado como `unknown_v1`; no repartir proporciones inventadas |
| Cambio de intención principal | Cerrar ventana en el instante conocido; si no se puede, referencia principal nula |
| Revocación, expiración de lease, pérdida de permiso o cambio de propietario | Detener, cortar autorización y descartar pendientes incompatibles; no capturar retroactivamente tras reautorizar |

«Autorizado» para general o desconocido exige el alcance ampliado confirmado;
ni un aviso histórico ni habilitar el flag satisfacen esa condición por sí solos.

Enviar primero las transiciones confirmadas y después sus métricas, con límites
adyacentes. Persistir cuerpo e ID antes del POST y conservarlos en reintentos;
no cambiar el contexto de un pendiente para eludir un 409. Si el agregado ya no
puede dividirse usando evidencia nativa, usar contexto desconocido o descartarlo.
El uploader debe extender sus allowlists y agrupación para el nuevo campo y
la suma por categorías, sin perder su cola durable ni sus límites de retención.

El runtime actual seguirá deteniéndose sin foco: requiere un trabajo posterior
de política/servicio Android, gestión de permisos y leases, ciclo de vida y
pruebas en dispositivo. BE-8 no acredita funcionamiento integrado ni entrega
de notificaciones de fondo.

## Preparación de BE-9 y BE-7

Prioridades funcionales: Enfoque, Tiempo en apps y Sueño. Antes de implementar
disparadores de BE-9 faltan decisiones verificables sobre:

- Límites configurables de ocio: categorías incluidas, unidad, período de
  acumulación, zona horaria y tratamiento de cobertura parcial/desconocida.
- Horario nocturno/sueño: zona horaria, cruces de medianoche, DST, días y
  excepciones. Silencio de notificaciones no equivale a horario de sueño.
- Reglas por intención principal y vigencia, sin traducir automáticamente su
  área a una categoría técnica ni fijar umbrales definitivos en BE-8.
- Acumulación entre categorías y ventanas: particiones aceptadas, fronteras de
  intención/autorización y eventual sincronización entre dispositivos. No hay
  identificador de dispositivo; por ahora el contrato es una serie por perfil.
- Consumo y supresión de intervenciones repetidas: alcance, clave idempotente,
  persistencia, reinicios y límites compartidos con el flujo actual.
- Uso preciso de preferencias existentes de frecuencia, pausa, silencio,
  sugerencias y notificaciones, con su precedencia.
- Entrega en segundo plano, permiso de notificaciones, canal, estado del
  servicio, confirmación de entrega y acciones/deep links para pausa consciente,
  retomar actividad o consultar Agenda. Nada de esto se deduce de un POST exitoso.

BE-6 conserva sus versiones, etiquetas, procedencia y criterios de aceptación.
La única corrección en su validador de snapshots mantiene una allowlist explícita
de `intention`/`focus_session`: ampliar el Enum compartido no debe ampliar de
forma accidental el contrato entrenable. Se aplica la misma frontera al detector
histórico. No se modifican artefactos ni se entrena/activa un modelo operativo.
Las regresiones BE-6 utilizan únicamente fixtures sintéticos temporales.

BE-7 deberá revisar por separado una futura versión de features/contexto para
intención principal, acumulados generales y cobertura, su target y procedencia,
calidad temporal, sesgos por permisos/cobertura, retención y retirada de datos.
Las validaciones operativas y de privacidad seguirán siendo obligatorias aunque
se incorpore un modelo. `general_usage_v1` no pertenece a las features v1 de BE-6.

## Evidencia y límites de entrega

Véase [validación BE-8](validacion-be8.md) para comandos, resultados y SHA base.
El inventario API se regeneró y comprobó: no cambian rutas ni estados publicados;
OpenAPI describe el campo aditivo. No hay cambios en Kotlin/Flutter, Railway,
autenticación, Agenda, Bienestar, CI, artefactos de modelos ni migraciones.

Se conserva almacenamiento agregado; no se incorporan IDs de aplicaciones ni
contenido. El bloqueo por perfil proporciona integridad concurrente sin índice
de exclusión nuevo. El coste de comprobar historia de foco y ventanas depende
de los registros del propietario; paginación/retención y una futura identidad de
dispositivo requieren diseño posterior si aumenta el volumen.

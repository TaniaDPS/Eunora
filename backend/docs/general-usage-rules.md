# BE-9: intervenciones según intención principal

Base actualizada: `origin/develop`, `51b86cc405a1bde9771ceb0ab8110538991a4fd1`.
Rama: `feat/guiding-intention-detection`; un PR hacia `develop`, sin merge ni despliegue.

## Auditoría confirmada

Se revisaron métricas, captura, detección, acumulación de sesión, intervenciones,
respuestas, intención principal, consentimiento, apoyo, preferencias, catálogo,
taxonomía, modelos, esquemas, migraciones y extracción BE-6. Se leyeron
[contexto BE-8](general-usage-context.md), [alcance ampliado](general-usage-consent-scope.md)
y [validación BE-8](validacion-be8.md). El [PR #10](https://github.com/TaniaDPS/Eunora/pull/10)
ya está en la base: se revisaron sus cambios de Perfil y recordatorios/notificaciones.

BE-8 almacenaba general con estrategia `capture/general-usage-v1`, sin detector.
BE-2 acumula distracciones de trabajo en `session_offtask.py`; no se modifica ese
algoritmo ni sus categorías/umbral. Las intenciones principales no son categorías
de apps. BE-6 admite evidencia individual conocida y excluye contextos generales.
Perfil usa PATCH, conserva los campos de frecuencia, silencio, pausa, sugerencias,
desviación, estilo y notificaciones. Los recordatorios Android del PR #10 no son
un transporte operativo de las nuevas intervenciones generales.

Este documento sustituye la descripción de «solo almacenamiento» de BE-8 para
`general_usage_v1`. Sus contratos de consentimiento y partición siguen vigentes.

## Motor y transacción

`services/general_usage_rules.py` devuelve el mismo `DetectionResult` utilizado
por las estrategias anteriores, con identidad propia `rules/rules-general-v1`.
No colisiona con `rules-v1.1`, `rules-session-v1` ni `general-usage-v1`.

`POST /api/v1/usage-metrics` conserva este orden bajo el bloqueo PostgreSQL del
perfil: consentimiento actual/temporal BE-8, idempotencia, contexto/particiones,
asociación temporal de intención principal, evaluación, métrica, cupo global e
intervención, commit. No hay un segundo sistema de intervenciones, sesiones
ficticias, contadores en memoria, nuevas tareas ni nuevos endpoints. Un reintento
válido devuelve la misma métrica y la misma intervención; no decide otra vez.

El flujo general nunca llama al evaluador histórico ni a Random Forest, incluso
si `DETECTION_BACKEND=random_forest`. Conserva snapshot nulo y exclusión
`invalid_context`. La disponibilidad de la API y las validaciones de arranque del
backend histórico continúan siendo las existentes; BE-9 no cambia su loader.

## Reglas

| Intención principal | Evidencia y condición | Ayuda |
| --- | --- | --- |
| `social_media` | Segundos observados de `social`, `video`, `entertainment`, sumados en el día local, mayores o iguales al límite elegido | Pausa sin pantalla, `screenBreak` |
| `rest` | Segundos observados dentro del intervalo configurado, mayores o iguales al mínimo elegido | Respiración para relajación, `breathing` |
| `focus_study` | Ninguna regla cotidiana; BE-1/BE-2 conservan detección en actividad/trabajo válido | Se conserva la ayuda de Enfoque |
| `emotional_wellbeing`, `organization_goals`, `other` | Sin disparadores cotidianos | Ampliaciones posteriores con evidencia y criterios explícitos |

La regla recreativa excluye comunicación, estudio, trabajo, bienestar, descanso,
otras y desconocidas. Sueño considera cualquier categoría reconocida de la
taxonomía actual salvo `unknown`: detecta uso observado, no una desviación por
tipo de app. No estima sueño, cansancio, ánimo, energía, hábitos ni objetivos.
No atribuye automáticamente distracción al ocio de una persona con intención de
enfoque. Tampoco genera avisos generales durante trabajo de foco activo, incluso
si la ventana recibida terminó justo antes de empezar ese trabajo.

## Preferencias y migración mínima

Persistir opciones por usuario requiere la revisión aditiva `20261206_0027`, desde
`20261203_0026`. Su diseño se presentó antes de aplicarlo en pruebas. Solo añade
cinco columnas nullable a `intervention_preferences`, sin tablas ni índices nuevos:

| Campo | Contrato |
| --- | --- |
| `recreational_daily_limit_seconds` | Entero estricto entre 1 y 86400, o null; sin límite no hay regla recreativa |
| `rest_start`, `rest_end` | Horas locales sin offset, distintas; ambas configuradas o ambas null |
| `rest_minimum_usage_seconds` | Entero estricto entre 1 y 86400; obligatorio junto con las dos horas, o los tres null |
| `general_rules_valid_from` | Timestamp UTC, solo de lectura, controlado por servidor |

Se reutiliza `time_zone`, IANA, ya existente. No se reutilizan `quiet_start/end`
como horario de descanso. No se elige un horario ni un umbral por el usuario.
Los rangos son validaciones técnicas; 300 segundos es solo un ejemplo explícito.
Un mínimo superior a la duración real del intervalo simplemente no se alcanza.

Dos CHECK protegen límite y configuración conjunta de descanso en PostgreSQL.
PATCH valida el resultado combinado con lo persistido bajo el bloqueo del perfil.
Una configuración parcial o inválida no escribe. Para desactivar descanso deben
enviarse sus tres campos como null. PUT antiguo sigue sustituyendo sus cinco
campos originales y conserva los campos aditivos omitidos.

Cambiar efectivamente límite, horas, mínimo o zona avanza `general_rules_valid_from`.
Repetir los mismos valores, cambiar estilo, notificaciones, silencio, pausa,
habilitación o frecuencia no mueve esa frontera. Se excluye toda ventana anterior
o que cruce la nueva configuración, sin reconstruir preferencias históricas.
Los nuevos campos también se incluyen en la exportación privada del perfil.

Se respetan `suggestions_enabled`, `intention_deviation_enabled`, `support_style`,
`paused_until`, silencio y máximo global. Para estas reglas, el interruptor de
desviación veta el aviso por superar un límite/horario expresamente elegido.
Los estilos brief/reflective/practical mantienen mensajes propios de recreación
o descanso; `disabled` veta la generación. BE-10 alinea las frecuencias a **4, 2 y 1**
intervenciones por 24 horas. El cupo incluye estrategias anteriores y todos los
estados; no se vuelve a descontar al leer una intervención ya generada.

## Evidencia, períodos y fronteras

Se requiere general explícito, flag habilitado, alcance `usage-general-v1`
vigente desde el inicio hasta la decisión, cobertura exactamente true,
taxonomía compatible, intención principal que cubra toda la ventana y siga
siendo la misma activación, configuración válida y segundos positivos.

El piso de acumulación es el máximo entre inicio del período, inicio de la
autorización ampliada continua actual, inicio de la intención actual y frontera
de configuración. Concesiones repetidas del mismo aviso no lo reinician;
revocaciones, reducciones de alcance y avisos incompatibles sí interrumpen la
autorización. Una reconcesión no admite datos de la época anterior.

Se suman filas persistidas elegibles una vez y el candidato aún no insertado.
BE-8 garantiza, bajo el mismo bloqueo, ausencia de solapamientos parciales,
unicidad de categoría por ventana y presupuesto físico de segundos. Categorías
distintas pueden compartir exactamente una ventana. No se presume un marcador
de cierre que no existe: el total es un **límite inferior observado**. Si ya
alcanza el umbral, las categorías aún no recibidas no pueden invalidarlo. Las
seis permutaciones del ejemplo 120 + 90 + 90 generan el aviso al tercer envío.

Un candidato reciente puede sumar ventanas elegibles ya almacenadas anteriores
o posteriores dentro del mismo período: no depende del orden de llegada.
Un lote atrasado puede aportar historia, pero no disparar un aviso. El disparador
debe finalizar dentro de `METRIC_INTERVENTION_MAX_AGE_SECONDS` (valor existente,
900 segundos por defecto), no ser futuro y pertenecer al período actual.
Si un lote antiguo completa el acumulado después de un candidato fresco, se
espera una nueva métrica reciente elegible; no se notifica retroactivamente.

Se excluyen completamente, sin prorratear, ventanas que crucen:

- Medianoche local para recreación.
- Inicio o fin de descanso para Sueño.
- Intención principal, autorización o configuración.

BE-8 rechaza capturas generales temporalmente no autorizadas o incompatibles con
trabajo y particiones; otras ventanas pueden almacenarse sin ser evidencia para
BE-9. Cobertura parcial/desconocida, `none` histórico, `unknown_v1`, otra intención
y categorías no elegibles no aportan segundos. Una ventana de Sueño puede cruzar
medianoche si permanece enteramente en el mismo intervalo nocturno.

Todos los intervalos son `[inicio, fin)` y se comparan como instantes UTC.
Una ventana que termina exactamente en la frontera puede pertenecer al período
que termina, pero solo decide mientras ese período sigue vigente. A la hora
exacta de término no se genera ni entrega un aviso de descanso.

Los días se construyen en la zona IANA: pueden durar 23 o 25 horas. Si medianoche
no existe, como en Santiago, se usa el primer instante real del nuevo día, compartido
por ambos períodos adyacentes. Para descanso, un extremo inexistente por DST
inhabilita ese intervalo; un inicio ambiguo usa la ocurrencia tardía y un término
ambiguo la temprana. Es una elección conservadora y explícita que puede omitir
uso en la franja repetida. Dentro de un intervalo con extremos válidos se suman
segundos reales, sin duplicar la hora repetida ni inventar la hora ausente.

## Supresión y entrega

Política inicial conservadora: como máximo un aviso recreativo por día local y
uno de Sueño por intervalo. Se consulta `Intervention` por propietario, estrategia,
motivo y fecha de generación, independientemente de estado, intención actual o
ID del candidato. Aceptar, rechazar, descartar, posponer o declarar uso intencional
no permite otro equivalente. Los reintentos no reevalúan y los reinicios no
borran el historial. El bloqueo del propietario serializa trabajadores y categorías.

Si cambió la configuración o zona después de un aviso, se añade una guarda de
24 horas desde ese aviso, para impedir que relabelar día/horario reinicie la
supresión. Puede posponer conservadoramente el aviso del período siguiente;
editar preferencias no constituye permiso para repetir. Cambiar de intención
tampoco reinicia la supresión del período. No se crea una tabla de consumo nueva.

`GET /interventions?deliverable_only=true` toma el mismo bloqueo y aplica el filtro
antes de contar/paginar. Además de pendiente o pospuesta vencida y controles
existentes, una intervención general necesita flag, alcance ampliado continuo,
misma intención, misma configuración temporal, evidencia todavía reciente,
período actual y ausencia de trabajo activo. Deshabilitar o revocar impide su
entrega; reconceder consentimiento no reactiva avisos anteriores. Cambiar
configuración invalida los avisos anteriores. `POST /support/context` aplica
también la elegibilidad general al pedir apoyo vinculado con esos avisos.

El GET sin filtro y el GET individual conservan historia; no son transportes de
notificaciones. No se eliminan intervenciones ni se alteran respuestas al
revocar. Posponer conserva el estado, pero no prolonga la validez de su evidencia.
Una lectura elegible representa el estado backend de ese instante, no una
reserva ni una confirmación duradera de entrega Android.

`notifications_enabled` conserva su semántica de preferencia de avisos. No veta
una sugerencia interna ni prueba permiso nativo. El consumidor de notificaciones
debe comprobar además esa elección, permiso Android y estado del canal/servicio.

## Payloads y acciones

Elegir un límite (ejemplo, no valor de producto) mediante PATCH:

```json
{"recreational_daily_limit_seconds": 300, "time_zone": "America/Santiago"}
```

Configurar descanso independientemente de silencio:

```json
{
  "rest_start": "22:00:00",
  "rest_end": "08:00:00",
  "rest_minimum_usage_seconds": 300,
  "time_zone": "America/Santiago"
}
```

La respuesta de preferencias añade esos campos y `general_rules_valid_from`;
los no configurados son null. No enviar ese timestamp en PUT/PATCH.

Tras conceder explícitamente el aviso ampliado y activar la intención apropiada,
enviar una ventana capturada **después** de ambas decisiones y de la configuración:

```json
{
  "client_metric_id": "91c3c15c-2c8d-47d1-ab6c-79df5f541288",
  "capture_context": "general_usage_v1",
  "observed_category": "social",
  "category_taxonomy_version": "categories-provisional-v1",
  "window_start": "2026-12-06T15:00:00Z",
  "window_end": "2026-12-06T15:05:00Z",
  "observed_duration_seconds": 120,
  "opening_count": 2,
  "coverage_complete": true
}
```

Las fechas deben reemplazarse por instantes pasados, recientes y autorizados.
Enviar `video:90` y `entertainment:90` con la misma ventana y IDs diferentes
permite alcanzar 300. No enviar IDs de intención principal: el servidor los resuelve.
HTTP conserva 201/200, 403 de autorización, 409 de idempotencia/partición y 422 de
validación. El flag deshabilitado continúa devolviendo 403.

Fragmento de respuesta al tercer envío, suponiendo elegibilidad y cupo:

```json
{
  "metric": {
    "context_type": "general_usage_v1",
    "strategy_name": "rules",
    "strategy_version": "rules-general-v1",
    "divergence_detected": true,
    "detection_score": 1.0,
    "detection_reason": "recreational_daily_limit_reached"
  },
  "intervention": {
    "strategy_name": "rules",
    "strategy_version": "rules-general-v1",
    "reason_code": "recreational_daily_limit_reached",
    "message": "Has alcanzado el límite que elegiste para aplicaciones recreativas. ¿Quieres desconectarte un momento?",
    "status": "pending",
    "recommended_action": {"kind": "open_exercise", "exercise_id": "screenBreak"}
  },
  "replayed": false
}
```

Es un fragmento: la respuesta real conserva IDs, timestamps y todos los campos
previos. Una métrica que alcance el umbral puede tener `intervention:null` por
preferencias/cupo; detectar no equivale a generar. La supresión posterior devuelve
`general_usage_period_suppressed` sin nuevo aviso. Otros motivos distinguen
cobertura, falta de intención, regla sin configurar, evidencia no elegible y
acumulado inferior al mínimo.

`recommended_action` es un campo aditivo nullable y tipado. Solo admite
`kind:open_exercise` con `exercise_id:screenBreak|breathing`; se deriva de la
estrategia y `reason_code` persistidos, sin columnas ni URLs. Para descanso se
devuelve `rest_usage_minimum_reached` y `breathing`. Las intervenciones anteriores
conservan comportamiento y devuelven null. El cliente debe usar su propia
navegación permitida y tolerar ese campo ausente en versiones anteriores.
Aceptar una intervención no crea ni completa una ejecución de ejercicio.

## ML, integración y pendientes

BE-6 mantiene sus contratos, procedencia, etiquetas y loader. Se añade la exclusión
explícita de `rules-general-v1` como `accumulated_evidence_unavailable`; continúa
la exclusión de contextos generales/snapshots inválidos. No se entrena, publica
ni activa Random Forest, ni se implementa BE-7.

Evaluarlo después requiere otro contrato de evidencia acumulada: intención y
vigencia, intervalo y zona/configuración históricos, total observado y umbral,
cobertura/frescura, consentimiento por época, procedencia de las contribuciones,
supresión, entrega efectivamente confirmada y respuesta voluntaria. Habrá que
definir target, retención, retirada y sesgos por permisos/selección. Probabilidad
de aceptar no es necesidad, sueño, cansancio ni beneficio causal.

Para Tania: incorporar controles explícitos de estos cuatro campos en una entrega
frontend posterior, conservar PATCH y no convertir silencio en descanso. Mantener
aviso ampliado y su aceptación explícita; no habilitar reglas solo por elegir una
intención. Interpretar los mensajes y acciones por contrato, sin completar una
pausa al aceptar. El PR #10 continúa compatible sin modificaciones visuales aquí.

Para Facundo: un capturador/cursor por propietario, permisos y lease reales,
contextos BE-8, ventanas cerradas en fronteras conocidas, categorías/segundos
observados y IDs/cuerpos durables para reintentos. Cortar también en día local,
configuración y extremos de descanso cuando se disponga de evidencia nativa;
el backend excluye las ventanas no divisibles. Consultar solo elegibles para
entrega; nunca notificar desde historia ni de un POST repetido sin deduplicación
local. Revalidar dueño, controles y permiso nativo al entregar o navegar.

BE-3 y frontend deben implementar navegación real/deep links de acciones y el
recorrido voluntario de pausas. BE-10 debe coordinar el runtime de captura general,
autorización/leases, configuración, entrega y validación integrada según su
alcance definitivo. No se implementan push, nuevo polling nativo, recordatorios
programados, Flutter/Kotlin, emuladores ni builds Android.

## PostgreSQL y Railway

La revisión añade cinco columnas sin valores por defecto ni backfill y dos CHECK;
preserva preferencias anteriores. Su aplicación requiere el bloqueo DDL habitual
y validar constraints. La versión esperada de readiness avanza al nuevo head:
una futura publicación deberá coordinar código y migración antes de habilitarla.
No se ejecutaron migraciones contra bases persistentes ni se accedió a Railway.
`GENERAL_USAGE_CAPTURE_ENABLED=false` continúa como configuración predeterminada.
No se modifican CI, despliegue ni artefactos ML. Las pruebas PostgreSQL usan
contenedores 16 con tmpfs, loopback, credenciales efímeras y eliminación al finalizar.

El acumulado consulta solo filas elegibles del propietario en el período, con el
índice existente perfil/fin; la supresión reutiliza perfil/generación. El coste
depende de ventanas y eventos de autorización/foco del propietario. No hay cursores
materializados ni cierre de lote; una optimización futura deberá preservar estas
garantías y no convertir ausencia de datos en tiempo observado.

## Qué acredita esta entrega

| Etapa | Garantía |
| --- | --- |
| Captura recibida | POST exitoso y métrica persistida conforme a BE-8 |
| Intervención generada | Fila creada por reglas tras evidencia, preferencias y cupo |
| Elegible para entrega | Pasa la revisión actual de `deliverable_only` |
| Notificación recibida en Android | No acreditada por BE-9; requiere integración nativa |
| Acción voluntaria realizada | No se deduce de aceptar; se registra con ejecución separada |

Los resultados y comandos están en [validación BE-9](validacion-be9.md). No se
afirma funcionamiento de intervenciones en segundo plano de extremo a extremo.

# BE-3: contrato de entrega segura de intervenciones

Base verificada: `origin/develop` en `bd1bdbbfa5eca5f051526f8d0e0e321132f7c764`.
El [PR #11](https://github.com/TaniaDPS/Eunora/pull/11) consta
fusionado; contiene `f440262`, corrección final de pruebas, y `fbba860`, corrección
de expectativas RF. Rama `feat/intervention-delivery`; un PR hacia `develop`, sin
merge ni despliegue. Resultados reales en [validación BE-3](validacion-be3.md).

## Auditoría del circuito efectivo

Se revisaron las rutas de intervenciones, métricas y preferencias; servicios de
intervenciones/respuestas, metrics, general_usage_rules, usage_capture,
session_offtask, consents y support; modelos, esquemas, autenticación,
transacciones, privacidad/exportación y migraciones hasta `20261206_0027`.
Se contrastaron [BE-8](general-usage-context.md), su
[alcance de consentimiento](general-usage-consent-scope.md),
[reglas BE-9](general-usage-rules.md), [validación BE-9](validacion-be9.md) y
[P-15 frontend](../../frontend/docs/p15-reminders.md) con el código real.

| Componente revisado | Comportamiento confirmado antes de BE-3 |
| --- | --- |
| `POST /usage-metrics` | Persiste métrica/intervención; 201 nuevo, 200 replay. Un replay puede conservar una intervención ya respondida u obsoleta. No publica notificaciones. |
| `UsageMetricUploader` | Valida la métrica retornada y confirma su outbox; ignora `response.intervention`. Sus timers y red dependen del proceso Dart. No envía `capture_context` general; el contrato nativo actual exige foco. |
| `ApiInterventions` | Lista histórica por defecto, lista elegible optativa, detalle histórico, feedback e historial de respuestas. Persiste por API/perfil las respuestas pendientes con UUID estable. Ignora `recommended_action`. |
| `InterventionInbox` | Consulta elegibles al estar visible, cada minuto y al cambiar el contador confirmado del uploader. Reconsulta antes de abrir detalle. Requiere Flutter montado y visible. No es transporte Android. |
| `UsageCaptureController` | Confirma consentimiento por HTTP y configura el runtime con ID de foco y fin de trabajo. El ciclo periódico visible y el callback nativo necesitan Dart vivo. |
| `UsageCaptureRuntime` / `UsageCaptureLease` | Un worker serial y un capturador local. Requiere foco, permiso de uso y servicio iniciado desde foreground; autorización monotónica 120 s, solicita reconfirmación cada 60 s. Al vencer deja de consultar uso; no renueva por el mero callback. No hace HTTP ni captura general autónoma. |
| Manifest / servicio | `UsageCaptureService` specialUse, `stopWithTask=true`; no runtime general ni sincronizador de intervenciones. Hay permiso de uso, POST_NOTIFICATIONS y receptor privado de alarmas/reinicio. |
| `LocalReminders` Dart | Reconcilia con app visible, cada minuto. Descarga **historia** de intervenciones, no `deliverable_only`. No verifica alcance/período/configuración BE-9. La mutación o revocación local cancela antes de hacer HTTP; errores conservan cancelación. |
| `reminderPlan` | Ventana de 24 h, tolerancia de una hora y clave `intervention:<id>:<due_ms>`. Evalúa controles locales y consentimiento actual; programa también pospuestas futuras desde historia. Esto no acredita elegibilidad BE-9 al disparar. |
| `LocalReminders.kt` | AlarmManager inexacto, snapshot privado por API/perfil/generación, canales existentes, permiso/silencio/pausa/cupo, ledger SHA-256 de propietario + clave con retención de 7 días. Reserva antes de `notify`; el campo local `sent` no demuestra publicación. Puede perder un aviso si el proceso cae después de reservar. |
| Cancelación nativa | `clear` invalida autoridad durable primero, cancela alarmas y avisos visibles; rechaza generaciones anteriores. `forget` borra también ledger del propietario eliminado. Revocaciones remotas se conocen al sincronizar; snapshot legado puede vivir 24 h. |
| `MainActivity.kt` / navegación | El aviso incluye propietario y tipo, sin ID de intervención. `takeOpen` solo acepta agenda/habit/goal; una intervención abre Eunora pero no su detalle concreto. Falta adaptar arranque frío y `onNewIntent`. |
| Catálogo/pausas | `PauseKind.screenBreak` y `PauseKind.breathing` existen en modelos/catálogo/rutas de pausas. La API BE-9 usa esos IDs. El detalle actual no consume todavía la acción tipada. |

Los textos de P-15 describen alarmas previamente programadas, no recepción de
intervenciones nuevas con Flutter cerrado. La confirmación del uploader provoca
una consulta del inbox visible, pero no entrega inmediata del candidato del POST.
El lease de captura 120 s y el snapshot de recordatorios 24 h son autoridades
distintas; ninguno se convierte en autorización de entrega BE-3.

## Contratos HTTP reutilizados

No hay endpoints nuevos, push, broker, capturador paralelo, tabla de entrega,
migración ni acuses persistidos. El ID de `Intervention` es común a ambos caminos.

1. **Inmediato:** conservar el `intervention.id` opcional de la respuesta existente
   de métricas como candidato, incluso cuando `replayed=true`. En todas esas
   respuestas `delivery=null`. Ni 201 ni 200 son autorización o confirmación de aviso.
2. **Recuperación:** `GET /api/v1/interventions?deliverable_only=true`. Conserva array,
   paginación y `X-Total-Count` filtrado antes de paginar. Añadir
   `delivery_channel=android` para consultar avisos del sistema. El valor por defecto
   `in_app` conserva sugerencias internas aunque `notifications_enabled=false`.
3. **Revalidación individual:** `GET /api/v1/interventions/{id}?deliverable_only=true&delivery_channel=android`
   justo antes de publicar. Devuelve 404 si no es propio o ya no es elegible,
   sin revelar existencia ajena; no modifica ni elimina historia. 401 indica sesión
   ausente/revocada; canal no permitido devuelve 422.
4. **Historia:** lista y detalle sin `deliverable_only=true` conservan comportamiento
   y datos, con `delivery=null`, incluso si se añade `delivery_channel`. Nunca
   autoriza un aviso. Responder/valorar conserva sus rutas y tampoco devuelve autoridad.

Todos los GET de intervenciones y el GET de preferencias usan `Cache-Control:
no-store`. Los clientes deben evitar caches HTTP para revalidar, incluidos errores.

Fragmento de POST existente, con la métrica completa omitida aquí por brevedad:

```json
{
  "intervention": {
    "id": "86b28409-1e62-4f87-a42b-e51675891af0",
    "status": "pending",
    "reason_code": "recreational_daily_limit_reached",
    "recommended_action": {"kind": "open_exercise", "exercise_id": "screenBreak"},
    "delivery": null
  },
  "replayed": false
}
```

GET individual elegible, fragmento (la respuesta real conserva todos los campos):

```json
{
  "id": "86b28409-1e62-4f87-a42b-e51675891af0",
  "status": "pending",
  "recommended_action": {"kind": "open_exercise", "exercise_id": "screenBreak"},
  "delivery": {
    "contract_version": "intervention-delivery-v1",
    "channel": "android",
    "occurrence_key": "intervention:86b28409-1e62-4f87-a42b-e51675891af0:1796569500000",
    "checked_at": "2026-12-06T15:05:00Z",
    "expires_at": "2026-12-06T15:06:00Z"
  }
}
```

Es un snapshot del estado del servidor, sin firma/token/capacidad de escritura.
No es una reserva exclusiva entre dispositivos. El cliente debe verificar que
ID, propietario, canal y versión correspondan al trabajo pendiente.

## Elegibilidad, frescura y cancelación

`services/intervention_delivery.py` centraliza las lecturas de entrega de lista y
detalle. Reutiliza `intervention_delivery_allowed`, el consentimiento actual y
`general_delivery_filter` de BE-9. No altera generación, umbrales ni frecuencia.
Toma el bloqueo del propietario y después el de la sesión autenticada; revalida
que siga activa después de esperar. Captura `checked_at` **después** de adquirir
los bloqueos. Respuestas ahora toman propietario antes de intervención para
serializarse con lecturas, consentimiento y preferencias y proteger también UUID
de respuesta duplicados entre intervenciones. La transacción termina al cerrar
la dependencia de base; leer no registra una respuesta ni consume cuota.

Se requiere estado pendiente o pospuesta cuyo plazo venció, sugerencias,
desviación, estilo habilitado, ausencia de pausa/silencio y máximo configurado
mayor que cero. `android` exige además `notifications_enabled`. Esa preferencia
**no acredita** POST_NOTIFICATIONS, permiso de uso, canal ni servicio Android.
El cupo 4/2/1 de generación (BE-10) sigue en métricas; no se vuelve a consumir al consultar.

Para general se conservan flag, consentimiento ampliado continuo, activación de
intención principal, configuración, evidencia reciente, período actual y ausencia
de trabajo activo de BE-9. Revocar/reducir y reconceder, cambiar intención y volver
a la anterior o editar configuración no reactiva evidencia de su época previa.
Deshabilitar `GENERAL_USAGE_CAPTURE_ENABLED` impide entregar general mientras
está deshabilitada; no cambia los registros históricos. No existe un historial de
transiciones del flag: apagar y encender rápidamente no equivale a una nueva época
de consentimiento. Para una retirada operativa permanente debe mantenerse apagado
hasta agotar la frescura de evidencia y cancelar colas en los clientes; no se
afirma invalidación irreversible de registros por un cambio de entorno transitorio.

La revisión de avisos históricos confirmó que podían ser elegibles indefinidamente.
Ahora toda entrega exige métrica del propietario con `window_end <= checked_at`
y edad **menor** a `METRIC_INTERVENTION_MAX_AGE_SECONDS` (900 s por defecto).
Para Enfoque exige sesión activa, no finalizada y fase work si es `focus-v1`;
la ventana debe empezar dentro del bloque de trabajo actual, de modo que pausar y
reanudar no resucite el aviso del bloque anterior. Para intención técnica requiere
estado planned y vigencia temporal actual. Contexto none no habilita avisos.
Una restricción de procesamiento posterior a generar invalida también avisos
históricos tras reconceder. Son cambios de entrega justificados por obsolescencia;
GET histórico, respuestas y reglas BE-2 permanecen disponibles y sin cambios de detección.

`expires_at` es el mínimo de `checked_at + 60 s`, fin de frescura de evidencia y,
para general, fin del día local o intervalo de descanso vigente. Posponer no
extiende esa vigencia. El cliente debe publicar inmediatamente después de
revalidar, volver a comprobar dueño, pausa/silencio locales, preferencia y permiso/
canal y descartar si venció; no programar estos snapshots para entrega futura.
Si el contexto cambió después del GET, cancelar y revalidar aunque no hayan
pasado 60 s. Este plazo no es una promesa de estabilidad durante esos segundos.

Usar reloj monotónico: iniciar contador antes del GET y descontar todo el tiempo
transcurrido al plazo `expires_at - checked_at`, conservadoramente incluyendo red.
Si se agotó o el reloj/generación cambió, descartar. Al reiniciar proceso/dispositivo,
invalidar autoridad de entrega y obtener otra; nunca reconstruirla desde el ledger.
No confiar exclusivamente en el reloj civil del teléfono.

Cancelación de cliente requerida antes de revocar, pausar, cambiar alcance,
preferencias, intención, perfil o credencial; también al eliminar el perfil.
Invalidar generación local, candidatos y snapshots; cancelar alarmas y avisos
publicados de intervención del propietario. Ignorar respuestas HTTP tardías de
generaciones anteriores. Conservar tombstones de deduplicación del mismo dueño
durante 7 días, incluso tras logout; al eliminar el perfil usar `forget` y borrar
sus datos. Revocación remota se conoce al sincronizar: no hay revocación instantánea
sin red. Nunca autorizar avisos nuevos desde una copia desconectada.

## Ocurrencias, posposición y ledger

La clave opaca del servidor coincide con P-15:
`intervention:<UUID>:<due_ms>`, con milisegundos UTC exactos. `due` es
`generated_at` inicialmente y `postponed_until` para pospuestas vencidas. El mismo
snapshot consultado/reintentado cambia `checked_at`, pero conserva la clave.
Una nueva posposición voluntaria genera una **ocurrencia nueva del mismo ID**.
No se crea otra intervención para volver a avisar. Los estados finales no entregan.

No programar una pospuesta futura a partir del historial: esperar hasta su plazo,
consultar elegibles y revalidar. Si su evidencia/período ya venció, queda como
historia pospuesta y no se notifica. El historial puede seguir admitiendo una
respuesta voluntaria conforme a las transiciones existentes.

Ambas vías deben pasar por el mismo publicador serial nativo y ledger existente.
Propietario es `${baseUrl}#${profileId}`; mantener su codificación consistente y
la identidad SHA-256 existente de propietario + salto de línea + `occurrence_key`.
Reservar duraderamente antes de publicar. Usar un mutex único compartido entre
worker, receptor y MethodChannel; un `@Synchronized` por instancia no basta para
serializar distintas instancias de LocalReminders. Reutilizar el almacenamiento,
sin vaciar reservas al refrescar/paginar/reintentar. No usar client_metric_id,
replayed, hora de consulta ni mensaje como identidad. Dos dispositivos conservan
ledgers independientes: no hay deduplicación global ni entrega exactamente una vez.

Separar contadores: intervenciones generadas backend; intentos locales; reservas
del ledger; publicaciones Android; aperturas; respuestas voluntarias. El límite
nativo existente de avisos en 24 h puede omitir una ocurrencia incluso elegible;
es una protección local, no otro consumo del cupo de generación. Agenda, hábitos,
objetivos y bloques de foco conservan canales, ledger y comportamientos propios,
sin consumir la cuota backend de intervenciones.

## Disponibilidad operativa de captura general

Se amplía la respuesta autenticada de preferencias (GET/PUT/PATCH), sin cambiar su
forma ni persistir capacidades. Ejemplo con configuración por defecto:

```json
{"general_usage_capture": {"supported": true, "enabled": false}}
```

Es fragmento; se conservan todos los campos existentes de preferencias. Ambos
campos son solo lectura. Si el objeto falta en un backend anterior, el cliente
actualizado considera general no disponible y conserva el flujo histórico.
No copiar el objeto de lectura a PATCH/PUT: sería 422 por campos no permitidos.

| Condición independiente | Fuente y comprobación |
| --- | --- |
| Contrato general soportado | `general_usage_capture.supported == true` en preferencias autenticadas |
| Habilitación operativa | `general_usage_capture.enabled == true`, refleja solo GENERAL_USAGE_CAPTURE_ENABLED |
| Autorización ampliada confirmada | GET `/privacy/consents`, tipo usage_metrics_processing activo/current, notice_version exactamente `usage-general-v1`; concesión explícita con aviso presentado incluido en el cliente |
| Disponibilidad del dispositivo | Runtime general realmente implementado, permiso de uso, cobertura, restricciones de servicio y lease vigente; se comprueba localmente, nunca se deduce de los otros tres |

El cliente actual no cumple la cuarta condición para captura general. Las reglas
además necesitan configuración e intención pertinentes. Notificaciones Android
añade otra autorización independiente. Consultar no concede permisos; reconfirmar
servidor no debe hacer POST de concesión automáticamente. El flag sigue false por
defecto y no se ha activado. No se publican secretos ni configuración adicional.

## Integración requerida para Facundo y Tania

1. En el uploader existente, conservar candidato del POST sin retrasar la
   confirmación de la métrica por un fallo posterior al notificar. Reintentar métricas
   con mismo cuerpo/UUID; una respuesta perdida se recupera por replay o consulta.
2. Recuperar elegibles Android paginados, con propietario y generación fijos.
   La paginación por offset no es una foto estable entre peticiones: las respuestas
   pueden mover filas. Repetir desde offset cero en el siguiente ciclo y deduplicar;
   no inferir cancelación porque un ID falte en una página parcial o por un error.
3. Revalidar cada ID mediante GET elegible individual antes de publicar. Integrar
   al mismo `LocalReminders`; conservar la programación de agenda/hábitos/objetivos/
   foco y su vigencia. Añadir autoridad/vencimiento **por intervención**, independiente
   del snapshot legado de 24 h. Su receptor debe impedir avisos sin revalidación
   reciente. No basta con cambiar solo el GET Dart a deliverable_only.
4. Compartir ledger y publicador para candidatos inmediatos, recuperación y
   pospuestas. Propagar ID, occurrence_key, dueño, generación y vencimiento; mantener
   reservas durables, tratamiento del crash y cancelación descritos arriba.
5. Implementar navegación de intervención en `PendingIntent`, `takeOpen` y
   `onNewIntent`, incluyendo arranque frío: tipo permitido `intervention`, UUID,
   dueño y ocurrencia. Verificar sesión/dueño al abrir y cargar detalle autenticado.
   No usar URLs arbitrarias ni aceptar acciones de un intent externo sin validación.
6. Para la acción dentro del detalle usar allowlist `open_exercise`:
   `screenBreak` para Tiempo en apps; `breathing` para Sueño. Otros/ausentes se
   muestran sin ejecutar acción desconocida. Abrir la pantalla no acepta, inicia
   ni completa una pausa; pedir decisión explícita y usar el contrato separado de
   ejecuciones si la persona inicia y termina un ejercicio.
7. Registrar solo respuestas voluntarias mediante POST existente
   `/interventions/{id}/responses`, con UUID durable por operación. Ejemplo:
   `{"client_response_id":"8781d131-cc27-4ff5-8552-15af2c1f7233","action":"accepted"}`.
   Preservar accepted/rejected/dismissed/postponed/intentional_use, feedback y
   conflictos 409. Posponer exige postponed_until futuro UTC. Un replay de respuesta
   conserva la operación; reutilizar UUID con otro contenido es conflicto.
8. Ante 401 detener y pedir recuperación de sesión; 404 de revalidación cancela
   ese aviso; 403 de captura bloquea general y obliga revisar capacidad/consentimiento;
   409/422 de escritura requieren reconciliar el cuerpo, sin inventar otro UUID para
   saltar conflicto. Red/5xx/429: respetar Retry-After y backoff, conservar el journal,
   pero no publicar con snapshots vencidos. Confirmación de métricas no equivale a aviso.
9. Comprobar POST_NOTIFICATIONS en API 33+, notificaciones habilitadas y canal
   `eunora_intervention`, además de la preferencia y elecciones locales. Reutilizar
   canales; respetar canales bloqueados/ya configurados, No molestar y límites
   Android. No borrar/recrear para subir importancia ni prometer heads-up.
10. Para conocer nuevas intervenciones sin Flutter visible hace falta sincronización
    HTTP/credenciales seguras en ejecución nativa autorizada, o un motor Dart de
    background explícitamente integrado. Hoy el servicio solo agrega localmente;
    las alarmas no hacen HTTP. Reutilizar capturador/outbox/LocalReminders y coordinar
    la extensión general BE-8, con un cursor y fronteras reales por dueño.
11. Renovar autoridad solo tras respuesta autenticada reciente que confirme capacidad,
    consentimiento y contexto. Conservar el lease nativo actual de 120 s; no ampliarlo
    para ocultar falta de red/runtime. Sin renovación verificable, detener captura y
    entrega. No copiar credenciales a SharedPreferences, alarmas, intents o enlaces;
    usar la custodia segura existente y, si se necesita acceso nativo, un adaptador
    protegido por Keystore compatible con su formato, sin otro almacén en texto plano.
12. Android limita inicios de foreground services desde background; WorkManager
    periódico tiene mínimo 15 min y ejecución inexacta. No sirve como polling de
    60 s ni garantiza llegar antes de vencer evidencia de 900 s. Un trabajo tardío
    puede no encontrar avisos elegibles. Sin servicio permitido/red/lease no se
    promete ejecución permanente, recepción inmediata ni cobertura diaria completa.

Las restricciones de servicio y permisos se verificaron contra documentación
oficial de [foreground services](https://developer.android.com/develop/background-work/services/fgs/restrictions-bg-start),
[permiso de notificaciones](https://developer.android.com/develop/ui/compose/notifications/notification-permission)
y [trabajo periódico](https://developer.android.com/develop/background-work/background-tasks/persistent/getting-started/define-work).

Tania: integrar acción tipada y navegación concreta con Facundo, controles explícitos
de límites/descanso e información de disponibilidad, aviso ampliado y preferencias
optativas. Conservar sus pantallas de Perfil/notificaciones, canales y elecciones.
No activar reglas por elegir intención ni marcar aceptación al abrir. Este PR no
modifica Flutter/Kotlin ni afirma que los clientes antiguos entreguen general con
seguridad: la API es compatible, pero el `LocalReminders` antiguo que consulta
historia requiere esta adaptación antes de habilitar general.

## Privacidad y trazabilidad real

La notificación pública no debe copiar `message`, `explanation`, mensajes de apoyo,
objetivos, apps/paquetes, ánimo/energía ni tokens. Conservar VISIBILITY_PRIVATE.
Texto genérico permitido: título «Tienes una sugerencia opcional», o «Puedes revisar
tu sugerencia pospuesta» para esa ocurrencia, con «Abre Eunora para revisar el estado
actual». La diferencia describe disponibilidad, sin revelar intención/descanso/uso.
El detalle completo solo se consulta dentro de Eunora con sesión y dueño válidos.

| Etapa | Evidencia disponible y límites |
| --- | --- |
| Generación | Intervention persistida, generated_at, estrategia/motivo; no prueba entrega |
| Elegibilidad | GET filtrado con checked_at/expires_at; estado momentáneo, no recibo persistido |
| Recuperación por cliente | Respuesta HTTP recibida por el cliente; servidor no sabe si fue procesada, sin acuse |
| Intento/reserva | Ledger nativo anterior a notify; `sent` no demuestra que notify acabó |
| Publicación Android | Solo observación/reporte nativo de éxito; este backend no la almacena ni demuestra percepción humana |
| Apertura | Evento de navegación de cliente; no hay recibo backend nuevo, ni prueba de lectura consciente |
| Respuesta voluntaria | InterventionResponseEvent idempotente; accepted no prueba pausa ejecutada |

No se necesita acuse persistido para recuperar/deduplicar localmente. Por ello no
se añade tabla, endpoint, migración ni coste de retención/exportación/borrado.
Una futura medición requiere propuesta previa separada: evento con UUID cliente
idempotente por propietario, intervención/ocurrencia, tipo reportado, tiempo de
recepción servidor separado del tiempo cliente; unicidad y conflictos bajo bloqueo,
retención mínima explícita, exportación privada y cascada al borrar perfil.
Duplicados devuelven el mismo evento; dos dispositivos requieren identidad de
origen minimizada. `published`/`opened` serían **reportes del cliente**, nunca prueba
de visualización humana; evaluar si basta instrumentación local antes de almacenar.

BE-6 conserva exclusión de evidencia acumulada y exige respuestas concluyentes:
no interpretar generación sin entrega, ausencia de respuesta, descarte o publicación
como rechazo/aceptación. Una futura confirmación ayudaría a medir selección y sesgo
por exposición, sin convertir publicación en respuesta. No cambian targets,
features, bundles, artefactos, modelos operativos ni entrenamiento; BE-7 queda fuera.

## PostgreSQL, operación y validación integrada pendiente

Sin DDL ni nuevas migraciones: head `20261206_0027`. Reutiliza índices por propietario,
evidencia/fin, generación y eventos; consultas paginadas agregan lecturas de elegibilidad
y una lectura por lote de métricas. Serializa por propietario y sesión; la respuesta
HTTP libera los bloqueos, no mantiene una transacción durante publicación Android.
No se reserva entrega distribuida ni se retiene sesión de DB en dispositivos.

Sin acceso/cambios a Railway, CI, bases persistentes, push, merge o despliegue.
La base de pruebas es PostgreSQL 16 tmpfs con loopback, datos sintéticos y eliminación
al finalizar. No se ejecutaron builds Android, emuladores ni dispositivos.

La validación futura integrada debe comprobar recepción con Flutter oculto, lease
sin renovación, reinicio/crash entre reserva y notify, denegación/canales/Doze,
restricciones y cambios de dueño, pospuestas frescas/obsoletas, navegación fría/
caliente y decisiones voluntarias. Hasta esa evidencia no se afirma funcionamiento
efectivo de intervenciones en segundo plano.

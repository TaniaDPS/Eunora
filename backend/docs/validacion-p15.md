# P-15: avisos locales Android y controles efectivos

## Base y alcance

11 de noviembre de 2026. Backend parte de `2ff789153446e94f7c5b56cd3846960c04481174`
(P-14 integrado); frontend de `b9a1e3bdc3b41527a8434935ad77023237d007e4`
(PR visual #22 integrado con P-14). Se conservan los recursos y tipografías de #22.
No incluye P-16/P-17 completos, cuentas, sincronización de textos privados ni ML nuevo.

Este PR backend cambia documentación únicamente. Las preferencias compartidas ya
existen: `notifications_enabled`, `time_zone`, `quiet_start`, `quiet_end`,
`paused_until`, límites y disparadores de intervención. Se conservan sus contratos.
OpenAPI sigue en 85 operaciones/82 protegidas y Alembic en `20261110_0020`.
No se modifica código Python ni se añaden migraciones.

## Contrato de entrega local

- Elección global del perfil por PATCH de preferencias, separada del permiso Android
  `POST_NOTIFICATIONS` en API 33+. Canales de agenda/hábitos, foco/descanso e
  intervenciones, también controlables desde los ajustes reales del sistema.
- Elecciones locales por **servidor + perfil + dispositivo** para agenda, hábitos,
  fin de foco/descanso, intervenciones y pospuestas; anticipación de agenda 0/5/10/15/30/60
  minutos (10 inicialmente). No hay resumen semanal ficticio ni disparador nuevo.
- Se consultan GET agenda/range, preferencias, consentimientos e intervenciones con
  propietario esperado. Se pagina hasta completar cada colección; una colección
  excesiva (más de diez páginas) falla de forma conservadora, sin entregar una muestra parcial.
  Agenda usa las fechas locales que cubren las próximas 24 h en todas las zonas,
  y solo ocurrencias con horario: sin tareas/hábitos flexibles inventados.
- Solo se programan ocurrencias futuras, incompletas y no archivadas. Hábitos usan
  las proyecciones reales de agenda y omiten los cumplidos en esa fecha. No se
  reinterpretan horarios en otra zona ni se elige un pliegue/hueco DST arbitrario.
- Foco/descanso deriva su vencimiento del journal confirmado, duración elegida,
  fase y tiempo efectivo. No programa operaciones pendientes/conflictivas,
  fases pausadas o finalizadas. Pausar, reanudar, siguiente bloque y finalizar
  invalidan/recalculan el aviso sin alterar el temporizador ni sus operaciones.
- Intervenciones requieren procesamiento activo y vigente, generación posterior
  a la concesión actual y preferencias habilitadas. Pendientes recientes y
  pospuestas usan claves diferentes por fecha de generación/posposición; no se
  reanima una cola de la concesión anterior. Su aviso es genérico y no ejecuta
  acciones ni afirma que el estado remoto siga vigente: abre Eunora para revisarlo.
- El horario silencioso compartido se evalúa al planificar **y al entregar**.
  La pausa/límite de sugerencias se aplica a intervenciones, no se transforma
  en un bloqueo de agenda. El límite nativo de intervenciones se contabiliza
  por propietario en una ventana móvil de 24 h, separado de las reservas P-14.
- Antes de escrituras que afectan programación/autorización se cancelan alarmas
  y avisos locales anteriores. Se reconcilia tras éxito; un error deja la
  programación cancelada hasta confirmarla de nuevo. Cerrar sesión cancela antes
  de contactar al servidor, incluso si ese contacto falla. 401, cambio de perfil
  y borrado invalidan respuestas en curso. Ningún reintento concede consentimiento.

## Android, recuperación y límites explícitos

El snapshot nativo contiene propietario, identificadores, tipos y tiempos; nunca
títulos, mensajes personales ni notas. No se envía ese snapshot al backend.
AlarmManager usa alarmas **inexactas**, sin permisos de alarma exacta, servicio
permanente nuevo ni excepciones a batería. Android puede retrasarlas, especialmente
en Doze/ahorro de batería; el temporizador visual sigue calculándose por tiempo real.

Se conserva un máximo de **180 ocurrencias de las próximas 24 horas**. El snapshot
expira a las 24 h de la confirmación. Se renueva al iniciar/volver a primer plano,
al sincronizar manualmente y cada minuto mientras Eunora está visible. Fuera de
ese horizonte hay que abrir/sincronizar de nuevo; no se promete recurrencia infinita
sin comprobar preferencias. Si la comprobación falla, se cancelan pendientes.

BOOT_COMPLETED, actualización de paquete, cambio de hora y zona restauran el
snapshot persistido todavía válido. Se mantienen los instantes de la zona IANA
elegida en servidor; cambiar la zona del teléfono no traslada una actividad
programada explícitamente en otra zona. Se vuelve a comprobar permiso, canal,
silencio, expiración y deduplicación al recibir la alarma. Se descartan avisos
atrasados una hora o más y no se hace backfill. Forzar detención/desinstalar y
las restricciones del fabricante pueden impedir entrega hasta abrir la app.

La reserva persistida se confirma antes de notificar: una interrupción puede
perder un aviso, pero no repetirlo. Cada reemplazo cambia la generación, de modo
que un broadcast ya encolado no puede revivir el snapshot cancelado. La reserva
no se elimina al reabrir/sincronizar ni se mezcla entre servidores/perfiles.

No hay push ni polling de red en el receptor. Las intervenciones nuevas solo se
conocen al sincronizar; con app visible, intervalo nominal de un minuto más red.
Con app cerrada no se promete latencia de nuevas intervenciones. Cambios remotos
hechos desde otro cliente se conocen en la siguiente sincronización, no de forma
instantánea offline. La revocación/cancelación local sí invalida los avisos inmediatamente.

No molestar global queda a cargo de Android: se retira el interruptor simulado
del modo API de Preparar enfoque y sus textos de supuesto silencio en foco/descanso.
El modo demostración conserva su preferencia explícitamente simulada.

## Validación proporcional

Se inspeccionó primero el CI existente. Backend `2ff7891` tiene backend-quality
y backend-tests-postgres aprobados en
[run 43075910100](https://github.com/sebastiancortes98/bienestar-digital-backend/actions/runs/43075910100).
El frontend #22 había aprobado análisis, pruebas, APK y API 24/33/36 sobre
`52a8ae8` en [run 43084168729](https://github.com/FacundoLazo71/eunora-frontend/actions/runs/43084168729).
Es evidencia de base, no aprobación de los nuevos SHA P-15.

Validación local de la preparación inicial del frontend (evidencia histórica):

- **14 pruebas P-15 aprobadas**: fechas/claves, zonas/DST/UTC, silencio, pausa,
  consentimiento antiguo, ausencia de textos privados, límite de snapshot,
  cancelación antes de HTTP, desconexión, respuestas obsoletas, revocación offline,
  borrado, persistencia/aislamiento, vencimientos reales de foco, retirada del
  interruptor API y presentación a 320 px.
- **90 regresiones existentes aprobadas**: cliente/sesiones, ajustes, journal de
  foco, flujo API/onboarding y ambas suites P-14. El primer comando combinado
  detectó un error de montaje en el archivo nuevo; se corrigió y se ejecutó solo
  ese archivo, conservando los 90 resultados aprobados.
- `flutter analyze --no-pub`: **sin incidencias** (5,7 s).
- `dart format --output=none --set-exit-if-changed lib test`: **288 archivos,
  ninguno pendiente de formato**.
- Seis pruebas Android instrumentadas añadidas para alarmas/receptor real sin
  Flutter, reserva durable, cancelación/generaciones, recuperación, silencio,
  permiso/expiración, aislamiento y cuota. Su ejecución es **pendiente del CI**.

Build, lint/pruebas nativas y emuladores se verifican en el workflow normal del PR,
con APK nuevo, evitando repetir compilaciones locales sin necesidad. No se
reutiliza un APK anterior ni se altera Gradle. La suite Flutter completa también
queda en ese único CI final. No hay dispatch ni espera/polling del workflow.

Backend es documentación: no se repiten pruebas Python/migraciones aprobadas
sin cambios en esas fuentes. El CI normal del nuevo PR queda pendiente y se
informa por enlace. P-15 no se certifica como validado hasta revisar sus resultados.

### Corrección de revisión

Frontend `09a87d49179d73fad34a85ccd35f6935d00c6abd`, PR #23: un envío de métricas
ya no libera el bloqueo de otra mutación; cerrar sesión libera su propio bloqueo
al terminar, manteniendo el protocolo de credencial pendiente. Al recrear Flutter
se recuperan autorizaciones del snapshot nativo vigente del mismo servidor/perfil,
sin backfill ni restaurar avisos cancelados o expirados.

Validación selectiva: **74 pruebas Flutter aprobadas**, incluidas **20 P-15**;
análisis sin incidencias, formato de **288 archivos / 0 cambios** y diff sin errores.
Los tres casos que fallaban en revisión ahora aprueban. Se añade una séptima prueba
Android para autorización durable, aislamiento, expiración y cancelación; su ejecución,
APK y matriz API 24/33/36 quedan pendientes del CI del SHA corregido. La evidencia
de CI de commits anteriores no certifica este SHA. Backend sigue siendo documentación.

Pendientes físicos para la ronda alrededor del 80%: reinicio real, Doze/batería,
permiso/canales y restricciones de fabricante, entrega/cancelación con app cerrada,
zona/DST y coexistencia con captura. No se solicita USB/HDB ni depuración inalámbrica.

Referencias: [alarmas Android](https://developer.android.com/develop/background-work/services/alarms),
[permiso de notificaciones](https://developer.android.com/develop/ui/compose/notifications/notification-permission),
[canales](https://developer.android.com/develop/ui/compose/notifications/channels).

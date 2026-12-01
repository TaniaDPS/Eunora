# Captura durante foco y entrega de intervenciones

Base auditada: `main` en `fc3a6050bcb3c71512e47484c0a962faeb242706`.
Rama: `codex/fix-usage-intervention-pipeline`.

## Hallazgos y correcciones

| Tramo | Defecto reproducido | Corrección |
| --- | --- | --- |
| Android 10+ | `seedOwnActivity` ignoraba la actividad propia con `multiResume=true`. | Si Eunora está visible y fuera de multiventana, se siembra su actividad como tiempo excluido. En multiventana o al renovar desde segundo plano se mantiene desconocido hasta recibir eventos suficientes. |
| Cobertura | Un solapamiento o un inicio desconocido contaminaba la ventana que contenía el tramo observado posterior. | Separar ventanas al cambiar entre cobertura desconocida y conocida, sin atribuir categorías al intervalo ambiguo. Las actividades simultáneas de distintos paquetes siguen sin observarse. |
| Agrupación | Cinco minutos con 1 ms inicial excluido producían 299999 ms; al truncar se enviaban 299 s. Una ventana parcial también contaminaba las siguientes completas. | Separar grupos de cobertura parcial/completa y esperar, como máximo, una ventana nativa adicional cuando ninguna categoría alcanza cinco minutos. Se suman milisegundos originales y se trunca una sola vez al congelar el cuerpo. |
| Lease | La confirmación dependía exclusivamente de temporizadores Dart. Sin renovación, el lease de 120 s detenía la lectura. | El servicio existente solicita confirmación a Flutter cada 60 s por el canal actual. Solo una respuesta HTTP vigente y el foco confirmado renuevan los mismos 120 s. Las solicitudes concurrentes equivalentes reutilizan una carga. |
| Entrega | Una intervención ya confirmada se fechaba de nuevo a `now + 1 s` y dependía de una alarma inexacta. | Mantener su fecha real y entregar las intervenciones vencidas durante la sustitución de un plan recién confirmado, reutilizando `deliver`, su ledger y todas sus restricciones. Las ocurrencias futuras conservan sus alarmas. |

Ejemplo probado: 299999 ms en cinco minutos no se redondean a 300 s. Tras otra ventana observada de 60000 ms, se envían **359 s reales**, cobertura completa y el mismo contexto de foco. Un reintento conserva UUID y cuerpo persistidos.

El cierre de captura conserva el prefijo asentado como observado y la cola sin asentar como desconocida. La reproducción de eventos, la partición de duraciones y las fronteras de trabajo siguen vigentes.

## Hipótesis descartadas y límites

- No falta el callback de métricas: `api_client.dart` ya invoca `afterReminderWrite` tras el POST exitoso. `LocalReminders.changed()` ya funciona en segundo plano; no se duplica esa conexión.
- El consentimiento de entrenamiento no autoriza captura. Captura y envío requieren procesamiento activo **y vigente**, permiso Android, perfil/servidor correctos y un bloque de foco válido.
- Un `RESUME` no demuestra exclusividad si falta el `PAUSE` de otra aplicación. No se toma «la última app» para rellenar ese hueco.
- No se amplía el lease, no se autoautoriza desde Kotlin y no se crea un motor Flutter paralelo. Si el sistema suspende o destruye el motor, no hay renovación y se deja de consultar uso; al recuperar autoridad se inicia un segmento nuevo, sin reconstruir el hueco.
- Un servicio en primer plano no elimina las restricciones de batería del fabricante. La puntualidad real bajo esas restricciones requiere comprobación física.
- El backend conserva sus decisiones. Su configuración por defecto exige 300 s fuera de categoría y limita la antigüedad para intervenir a 900 s; no se ha inspeccionado ni modificado la configuración desplegada. Una métrica antigua puede conservarse sin generar una intervención nueva.
- No se modifica ni simula ML en producción. La prueba del recorrido HTTP utiliza una respuesta contractual de intervención; no implementa un detector en Flutter ni prueba una predicción de un modelo.

## Paquetes comprobados

Se añaden solo coincidencias exactas verificadas en fichas oficiales de Google Play:

- [Instagram Lite: `com.instagram.lite`](https://play.google.com/store/apps/details?id=com.instagram.lite): `social`.
- [TikTok Lite: `com.zhiliaoapp.musically.go`](https://play.google.com/store/apps/details?gl=PK&id=com.zhiliaoapp.musically.go): `video`.
- [TikTok Lite: `com.tiktok.lite.go`](https://play.google.com/store/apps/details?id=com.tiktok.lite.go): `video`.
- [TikTok Lite: `com.ss.android.ugc.tiktok.lite`](https://play.google.com/store/apps/details?gl=JP&id=com.ss.android.ugc.tiktok.lite): `video`.

Las variantes no comprobadas, clones y paquetes que solo comparten un prefijo permanecen `unknown`. No se reinterpretan métricas ya persistidas.

Las [alarmas inexactas de Android](https://developer.android.com/develop/background-work/services/alarms) pueden sufrir demoras. La entrega directa evita esa espera para avisos ya vencidos durante una reconciliación autorizada; no solicita alarmas exactas ni cambia canales del usuario.

## Privacidad y controles preservados

- Solo cruzan la API categorías, duraciones, aperturas, intervalos, cobertura y los identificadores existentes. No se envían paquetes, actividades, eventos crudos, notas ni mensajes personales.
- Permisos, canales bloqueados, consentimiento vigente, revocación, cancelación, pausa, silencio y máximo diario siguen controlando la entrega. Una notificación reservada en el ledger no se repite tras reconciliar o recibir un broadcast atrasado.
- `UsageCaptureService` y `UsageCaptureCursor` conservan el sondeo serial y la ventana de asentamiento. No hay reinicio sticky, captura al arrancar el teléfono ni arranque nuevo desde segundo plano.
- Se conserva el aislamiento por perfil/servidor, el diario de envío, el backoff y la retención local existente. Una nueva concesión no revive datos anteriores.

## Validación y alcance de la evidencia

- Resultado final: **69 casos Flutter y 27 casos JVM distintos aprobados**, acumulando únicamente las pruebas afectadas y las regresiones nuevas. El análisis estático termina sin incidencias y `git diff --check` aprueba.
- `dart format` solo en los Dart modificados; `flutter analyze --no-pub`.
- Pruebas focalizadas Flutter de captura, uploader, recordatorios y recorrido POST confirmado → GET de intervenciones → plan nativo, incluso con Flutter en segundo plano.
- Pruebas JVM de agregación, cursor y lease mediante `:app:testDebugUnitTest --tests 'com.example.eunora.usage.*'`; los casos añadidos posteriormente se ejecutan con filtros propios.
- Se añade una regresión Android de entrega inmediata y ledger en `LocalRemindersAndroidTest`, **sin ejecutarla automáticamente**. La publicación real por `NotificationManager` y su apariencia requieren la comprobación física siguiente.
- No se ejecutan APK, emuladores, instrumentación ni dispositivos físicos en esta tarea. No se cambia Railway, backend, ML, dependencias, permisos de alarmas ni workflows. Commit con `[skip ci]`.

## Protocolo físico para la defensa — pendiente, no ejecutado

1. Tras revisar y aprobar el PR, compilar e instalar una APK de ese SHA en modo API. Registrar SHA, Android, modelo y permisos; conservar los datos del usuario.
2. Usar un perfil de prueba propio con consentimiento vigente de procesamiento, acceso a uso y notificaciones concedidos. Comprobar que intervenciones y notificaciones están habilitadas, fuera de horario silencioso/pausa y con cupo diario disponible. No alterar umbrales ni estrategia del servidor.
3. Iniciar un foco confirmado de al menos 15 minutos, asociado a una actividad con categoría declarada distinta de `social`/`video` —por ejemplo, Estudio—. Enfoque libre sin categoría suficiente no garantiza evidencia contextual.
4. Salir de Eunora de forma normal y mantener una aplicación reconocida en primer plano durante unos ocho minutos continuos, sin multiventana ni cambios de reloj. Mantener red disponible y pantalla encendida. La espera contempla agrupación y asentamiento de eventos; no sustituye las condiciones reales del backend.
5. Sin volver a Eunora, comprobar que el aviso de captura permanece y, si el backend devuelve una intervención, aparece su notificación. Registrar tiempos y resultado. No elevar automáticamente la importancia del canal ni desactivar No molestar del usuario.
6. Volver y comprobar POST confirmado, intervalo y duración reales, cobertura completa y `focus_session_id`; verificar la intervención en la consulta API y en la bandeja de Eunora. Un 201 de métrica por sí solo no demuestra generación: revisar el resultado de intervención del servidor.
7. Reconciliar de nuevo y abrir/cerrar la app: comprobar que el mismo identificador de intervención no genera otro aviso. Revisar también denegación de notificaciones, silencio, cupo agotado y revocación con un perfil de prueba.
8. En una ejecución separada, suspender confirmaciones o perder red durante más de 120 s: la captura debe quedar detenida, conservar el hueco desconocido y necesitar autoridad vigente para un segmento posterior. Al terminar/pausar el foco o revocar el acceso Android debe detenerse; nunca corregir el resultado reduciendo umbrales.

Si hay datos parciales, categoría `unknown`, falta de contexto, respuesta negativa del detector o restricción del fabricante, registrar ese motivo sin fabricar tiempo ni prometer una intervención.

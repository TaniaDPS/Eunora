# Entrega de intervenciones (primera integración frontend)

Base de archivos: `824f26d`; estos archivos no cambian en la actualización a
`b8bc024` (BE13). Aplicar únicamente sobre una rama actualizada y limpia.

- La API mantiene la autoridad sobre generación, vigencia, frecuencia y consentimiento.
- Tras un POST de métricas confirmado, el callback ya existente dispara la recuperación.
  También se recupera al volver a la aplicación y durante los ciclos visibles.
- En segundo plano, el servicio de captura ya existente pide sincronizar cada ciclo
  nativo (15 s). El mismo controlador envía los agregados con su cola existente y
  solicita recuperar intervenciones. La consulta periódica de avisos ya no depende
  de una pantalla visible (máximo una consulta periódica por minuto; un POST de
  métricas confirmado sigue provocando una consulta inmediata). Los eventos de
  sincronización no reemplazan una consulta de entrega en curso.
- No requiere un nuevo permiso, servicio, token ni mecanismo de entrega push.
  La notificación usa el canal Android existente; no se alteran preferencias de Android.
- Solo se consultan elegibles Android y se revalida cada UUID por GET individual.
  Se valida ocurrencia, canal y plazo; reloj monotónico de Android desde antes del GET.
- No se crean alarmas futuras de intervenciones ni se publica desde el historial o tras reiniciar.
  Se conserva ledger, canal, privacidad, cancelación y límite local de avisos existentes.
- El aviso abre la sugerencia individual tras comprobar el propietario y la elegibilidad interna.
  No registra una aceptación al abrir. La pausa recomendada se presenta para decisión explícita
  y usa el flujo de ejecución existente; las acciones no reconocidas no se ejecutan.
- No se cambia captura de uso, permisos, consentimientos, backend, ML, migraciones ni Railway.

## Límites

La entrega depende de un proceso Dart activo y sincronización autenticada. No se implementa
un runtime HTTP autónomo cuando Android mata Flutter, ni push, ni permisos adicionales.
Una posposición no revive evidencia vencida. Se conserva la cuota local de notificaciones,
que puede omitir alguna ocurrencia válida. La navegación y los avisos requieren pruebas reales.

## Validación pendiente en Windows

`dart format` en los archivos Dart modificados, `flutter analyze`,
`flutter test test/core/local_reminders_p15_test.dart`, `flutter test` y pruebas Android
`LocalRemindersAndroidTest`. Probar las reglas reales desde el emulador, revocación,
silencio, duplicados, apertura fría/caliente y ejecución voluntaria de la pausa.

### Aviso nativo con sonido (canal v2)

- El shell no monta `InterventionInbox`; el historial y la apertura desde Android permanecen.
- `eunora_intervention_sound_v2` utiliza el mismo recurso `eunora_focus_chime.wav` que Enfoque y prioridad alta por defecto. Se respetan bloqueos y elecciones explícitas del canal anterior cuando Android permite consultarlas. No se solicita otro permiso.
- Perfil → Notificaciones → Probar notificación del teléfono usa exactamente el mismo canal, sin crear sugerencias, sin modificar preferencias ni consumir cuotas. Si no hay sonido o banner, revisar la configuración del canal y el modo de sonido del dispositivo.
- El servicio existente sigue impulsando la consulta en segundo plano. Una renovación de la política de captura o una lectura del historial de enfoque no debe anular la entrega. Los intentos bloqueados no se consideran avisos publicados.
- Diagnóstico de desarrollo: `adb logcat -v time -s EunoraInterventions flutter` (filtrar por `EunoraInterventions`). `test_posted` identifica la prueba; `posted` indica que Android aceptó la llamada de publicación real, no garantiza que el sistema haya mostrado el banner. `already_posted` evita duplicados; `blocked_by_quiet_hours_quota_or_channel` indica un bloqueo local. En Flutter se registran permiso, configuración, cantidad de candidatos y errores sin IDs ni datos de uso.
- El backend sigue autorizando cada ocurrencia individual, con sus condiciones de vigencia, privacidad, consentimiento, frecuencia y pausa. No se añaden permisos, ni se promete entrega cuando Android termina el proceso.

### Mensajes por intención y respuestas desde Android

- Se consulta `guiding-intentions/current` antes de obtener la autorización individual de entrega. Solo se transmiten códigos validados de catálogo (15 presets, cinco áreas y fallback) y motivo de intervención; los textos fijos se resuelven en Android. Las reglas recreativa y de descanso conservan su área real; un fallo de consulta no impide entregar. No se transmite texto libre, nombres de apps ni explicaciones. La versión pública de Android conserva un mensaje genérico; la versión privada muestra el consejo de pausa.
- Tres acciones nativas: Ver sugerencia (sin registrar aceptación), En 10 min (`postponed` con fecha futura) y Ahora no (`dismissed`). Las dos respuestas abren Eunora y ejecutan la operación existente, autenticada, idempotente y con journal; si falla, el detalle permite reconciliarla. El propietario, ocurrencia y nonce de la notificación se validan antes de escribir. Rechazar, uso intencional y valoración siguen en el detalle. Deslizar el aviso no equivale a una respuesta.
- El backend y el dataset ML no cambian: `accepted`/`useful` son señales positivas; `intentional_use`/`incorrect`/`false_positive` negativas; conflicto o ausencia de señal concluyente excluye la muestra. `dismissed`, `rejected`, `postponed` y `not_useful` por sí solos no forman una etiqueta binaria.
- Se conserva la vigencia de evidencia, frecuencia, cuota local y preferencias. Posponer no garantiza un nuevo aviso si la evidencia vence o se alcanza la cuota. No se agregan detectores para áreas sin reglas generales ni se modifica Enfoque, permisos, canales o la alerta interna ya retirada.

### Modo de defensa (P1)

- `EUNORA_DEFENSE_MODE` es un `--dart-define` booleano de compilación, desactivado
  por defecto. No es una preferencia del usuario ni una configuración del servidor.
- Mi intención presenta un único botón según el modo de compilación. En una APK
  normal, «Solicitar sugerencia» conserva la solicitud real. Si no hay métrica
  elegible, intenta sincronizar las métricas existentes cuando el uploader está
  disponible y reintenta con el mismo identificador. Si sigue sin haber métrica,
  informa al usuario; nunca se transforma en una demostración.
- Solo con `--dart-define=EUNORA_DEFENSE_MODE=true`, ese botón se sustituye por
  «Demostración local»; no se ofrece una solicitud voluntaria real desde Mi intención.
  Las intervenciones automáticas siguen funcionando normalmente en ambos modos.
  La demostración usa la intención seleccionada y el perfil
  local activo; no consulta métricas, consentimiento de uso, preferencias de
  entrega del backend ni ejecuta el endpoint de solicitudes. No se abre el detalle
  automáticamente: la notificación nativa debe publicarse y el usuario debe tocarla.
- La demostración conserva el permiso de notificaciones de Android y el bloqueo del
  canal. Si Android no permite publicar, se informa al usuario; no se modifica el
  permiso ni se promete un banner o sonido. La demostración no modifica preferencias
  reales ni consume cuotas automáticas, y no programa avisos futuros.
- En una compilación normal se ignora también la apertura de avisos de demostración
  antiguos. Los datos locales se conservan aislados por propietario; no se migran a
  datos reales, no se envían a PostgreSQL y no alimentan ML.
- Compilar la APK de defensa con `flutter build apk --release
  --dart-define=EUNORA_DEFENSE_MODE=true` junto con los parámetros habituales de API.
  Para una APK normal, omitir el define o establecerlo en `false`.
- Ejecutar las pruebas de ambos modos desde `frontend`:

  ```sh
  flutter test test/features/analytics/defense_intervention_test.dart test/features/profile/profile_api_preferences_test.dart
  flutter test --dart-define=EUNORA_DEFENSE_MODE=true test/features/analytics/defense_intervention_test.dart test/features/profile/profile_api_preferences_test.dart
  ```

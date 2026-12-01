# P-16: operaciones recuperables

Flutter guarda la intención completa antes del primer HTTP y conserva sus pasos
confirmados en orden. Journal, UUID cliente, textos locales y versiones se separan
por servidor/perfil; nunca llevan credenciales. La interfaz distingue pendiente,
enviando, confirmada, autenticación pendiente y conflicto. Cancelar futuros intentos
es explícito y no deshace escrituras aceptadas por el servidor.

| Operación | Garantía de recuperación |
| --- | --- |
| Crear objetivo/tareas, hábito, intención, agenda o aplicar propuesta | UUID existentes; pasos padre/hijos confirmados y respuestas conservados para recuperar IDs y etiquetas locales. |
| Crear mensaje | `client_message_id` opcional, único por perfil; mismo contenido recupera la fila, contenido diferente devuelve 409. Un recibo sin texto impide resucitar un mensaje borrado. |
| Registrar consentimiento | `client_event_id` opcional, único por perfil; repetir devuelve el evento original, incluso tras una revocación posterior, sin volver a conceder permiso. |
| Editar/borrar objetivo, tarea, hábito, agenda, mensaje o preferencias | `If-Match` opcional con `updated_at` observado antes de preparar la operación; 409 si cambió. La cola conserva la versión original aunque un preflight consulte una más reciente. |
| Escritura sin versión verificable (p. ej. desmarcar hábito por fecha o áreas del perfil) | Primer intento permitido; respuesta perdida requiere revisión explícita, sin repetición ciega. Un 404 no significa éxito. |
| Foco, métricas Android, intervenciones, pausas y bienestar | Conservan sus journals y protocolos específicos; no se duplican dentro de esta cola. |

La migración `20261112_0021` añade claves opcionales y recibos; no asigna identidades
ficticias a datos históricos. Los POST antiguos sin clave siguen siendo compatibles
y no ofrecen la nueva garantía de replay. El recibo de mensaje se elimina en cascada
con el perfil y conserva únicamente IDs y huella del cuerpo mientras exista este.

La cola limita a 100 intenciones sin confirmar, 500 pasos por intención y 2 MiB por
perfil; rechaza guardar al excederlos. Conserva hasta 50 confirmaciones/cancelaciones
y no caduca silenciosamente pendientes. Reintenta en primer plano al reabrir y una
vez por minuto, con backoff y `Retry-After`; no promete HTTP con Flutter cerrado.
401 exige recuperar sesión; 403/404/409/422 quedan para revisión. 429, 5xx y errores
de red conservan cuerpo y UUID. Los conflictos no sustituyen el payload original.

Revocar un consentimiento prioriza la revocación y cancela concesiones antiguas
pendientes de ese propósito. Revocar sesión o iniciar borrado del perfil detiene
durablemente los envíos siguientes, incluso si una respuesta se pierde. Un cambio
de perfil no transfiere pendientes ni textos. El recibo integral de borrado, limpieza
de almacenamiento y exportación permanecen en P-17.

Regresiones: `test/core/durable_operations_p16_test.dart` en frontend y
`tests/integration/test_durable_replays.py` en PostgreSQL, incluidos pérdida de
respuesta, reinicio, concurrencia, revocación, separación de perfiles, versiones
obsoletas y upgrade/downgrade. No se solicitan pruebas físicas nuevas ni se certifica
el 90%; APK y emuladores continúan en el CI habitual.

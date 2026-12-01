# Limitaciones, riesgos y decisiones pendientes

## Limitaciones verificadas

- Este repositorio no implementa Flutter ni captura UsageStats real; no se inspecciona aquí el repositorio móvil.
- `rules-v1.1`, sucesora correctiva de `rules-v1`, es provisional y no constituye IA.
- La taxonomía `categories-provisional-v1` es técnica y no está aprobada como definitiva.
- No hay recuperación si se pierde la credencial anónima.
- El consentimiento implementado necesita revisión legal y normativa.
- BE-S06 normaliza únicamente categorías inequívocas y vacías; las categorías no reconocidas, versiones no soportadas y títulos con texto detienen la migración. La decisión sobre conservar o eliminar títulos sigue pendiente. Consulta [legacy-category-migration.md](legacy-category-migration.md).
- No se comprueba aquí la conectividad del PostgreSQL de cada entorno. Los fallos de conexión registrados en las primeras entregas son evidencia histórica; los resultados posteriores con PostgreSQL real se distinguen en la sección de validación de este documento.
- No se pueden recuperar actividades, títulos ni formatos que una ejecución anterior de 0002 ya haya eliminado. El downgrade conserva categorías canónicas, pero no restaura texto libre ni todos los metadatos retirados por 0002.

## Riesgos abiertos

- La migración de categorías usa locks ACCESS EXCLUSIVE y recorre tablas completas; requiere una ventana de mantenimiento. Se rechaza SQL offline porque las guardas necesitan una conexión PostgreSQL real.

- La creación de sesiones anónimas incorpora idempotencia mediante client_session_token, generado por el cliente. Si se pierde la respuesta, el mismo token y la misma versión del aviso permiten recuperar la sesión existente sin duplicar el perfil. La rotación también recibe un token generado previamente por el cliente. Estas garantías requieren almacenamiento seguro de la credencial en Flutter antes de cada solicitud. La pérdida completa de la credencial continúa impidiendo recuperar la identidad anónima.
- P-15 incorporó rate limiting compartido mediante PostgreSQL para la creación de sesiones anónimas y otras operaciones sensibles. Su eficacia frente a tráfico real, ataques distribuidos y límites de infraestructura debe validarse antes de producción.
- El cliente calcula métricas agregadas y el backend no conserva eventos para auditarlas.
- `record_metric_and_detect` bloquea la fila del perfil con `SELECT ... FOR UPDATE` antes de resolver el contexto, contar las intervenciones y confirmar una escritura nueva. Las métricas de un mismo perfil se procesan secuencialmente mediante ese bloqueo en PostgreSQL. La prueba `tests/integration/test_daily_intervention_limit_concurrency.py::test_concurrent_distinct_metrics_cannot_exceed_last_daily_slot` verifica dos métricas distintas y válidas compitiendo por la última plaza del límite de 24 horas, utilizando transacciones independientes y bloqueos reales de PostgreSQL. Ambas métricas se almacenan, pero solo una genera una nueva intervención. La garantía corresponde a las escrituras realizadas mediante este servicio y no se extiende a operaciones externas que omitan su mecanismo de bloqueo.
- La revocación detiene procesamiento futuro, pero la política de retención histórica y respaldos aún debe aprobarse.
- El Anexo 3 no está almacenado como Word independiente en el repositorio. Su contenido funcional sí está relacionado con implementación y pruebas en [traceability.md](traceability.md), con procedencia, prioridades y brechas. Los cambios futuros del catálogo requieren actualizar esa relación.

## Evidencia de validación y alcance temporal

- Las entregas iniciales de BE-S03, BE-S04, BE-S05 y BE-S06 registraron timeouts contra `localhost:5432` y recolección de pruebas sin ejecución de sus cuerpos. Esos registros describen aquellos intentos, no la disponibilidad actual de PostgreSQL.
- La descripción del [PR #10 de BE-F05](https://github.com/sebastiancortes98/bienestar-digital-backend/pull/10), ya fusionado, registra **651 pruebas locales y 147 de integración PostgreSQL aprobadas**. Incluye concurrencia de respuestas/feedback y migraciones hasta `20261006_0004`. Se reconoce como evidencia previa reportada por ese PR, sin atribuir a las primeras entregas resultados que no obtuvieron.
- BE-S14 ejecutó **651 pruebas locales**, excluyó 147 de integración y comprobó la trazabilidad literal del catálogo. El detalle se conserva en [traceability.md](traceability.md).
- Esta actualización documental inspeccionó código y pruebas y validó referencias y ejemplos. Ejecutó las suites locales de sesiones, estados de intervención, métricas antiguas, paginación, resumen, consentimientos, OpenAPI y migración de categorías: **369 passed in 21.57s**, con `EXPECTED_DB_REVISION=20261006_0004` solo en el proceso, sin cambiar `.env`. No usó Docker ni ejecutó PostgreSQL. La existencia de una prueba, su recolección o la ejecución de `alembic heads` no equivalen a validar una base de datos real.

## BE-S22: alcance actual

- `GuidingIntention` incorpora dirección personal, historia y frecuencia. Las frases personalizadas permanecen locales; no se adapta todavía el texto de mensajes o consejos por área.
- Head al entregar BE-S22: `20261029_0008`. BE-S07 tiene implementación técnica revisada; BE-S17/18/19 tienen entrenamiento técnico, inferencia optativa y candidatos consentidos. Random Forest no está aprobado para uso real.
- BE-S20 y BE-S21 siguen pendientes. BE-S22 no cambia características, snapshots, artefactos ni datasets de IA.
- BE-S22 no usa Docker ni PostgreSQL local. Las nuevas pruebas de locks, migraciones y cascadas reales se ejecutan en el CI del PR; los resultados históricos anteriores conservan su alcance.
- El downgrade conserva datos previos a `0008` y retira datos y asociaciones exclusivos de BE-S22; no respalda intenciones personales.
- Una ventana futura tolerada por clock skew conserva la asociación confirmada al ingreso; no se reconstruye si después se activa otra dirección.

## Decisiones pendientes

- Aprobar taxonomía y política de compatibilidad entre versiones.
- Definir contrato Dart y almacenamiento seguro.
- Validar consentimiento, retención, respaldo y eliminación normativa.
- BE-S15 incorporó métricas Prometheus de solicitudes HTTP, duración, solicitudes en curso e información estática de la API. P-16 normalizó las rutas efectivas y P-17 incorporó autenticación para `/metrics`. P-19 define el scraping, la retención, las reglas de alerta y la supervisión del recolector. Quedan pendientes la integración de notificaciones mediante Alertmanager, la operación continua y la validación del monitoreo en producción.
- Mantener el catálogo y su trazabilidad sincronizados; decidir su distribución como archivo independiente con control de versión.


## BE-S23: límites de hábitos

- Head al entregar BE-S23: `20261029_0009`. No hay backfill, generación de datasets ni cambios en detector, score, FEATURE_VERSION, snapshots o preferencias BE-S22.
- Flutter debe implementar pantallas, catálogo de claves y persistencia del texto personalizado. BE-S24 resuelve la relación opcional con Goal; no hay vínculo ficticio con intenciones.
- No hay push, rachas ni versión histórica de configuración; los resúmenes usan configuración actual sin reescribir realizaciones.
- Desmarcar elimina el cumplimiento y su clave idempotente; un nuevo marcado debe usar otro UUID. No hay ledger de solicitudes eliminadas.
- El resumen devuelve todos los hábitos relevantes sin paginación; los listados e historia sí se paginan. El historial por consulta admite hasta 366 fechas y las escrituras tienen cuotas.
- Las nuevas garantías PostgreSQL, locks, cascadas e integridad se validan en el CI del PR. No se usó Docker ni PostgreSQL local.
- BE-S20 y BE-S21 siguen pendientes. Hábitos no forman parte del modelo de IA y Random Forest no está aprobado para uso real.

## BE-S24: límites de objetivos y tareas

- Head al entregar BE-S24: `20261030_0010`. Backend implementado; pantallas, catálogo y texto personalizado siguen siendo de Flutter. Formato técnico no es catálogo semántico cerrado.
- Finalización explícita. Progreso de tareas actuales no archivadas, sin hábitos ni serie histórica.
- Sin desarchivo, traslado de tareas ni renumeración automática. Archivo congela tareas; objetivos completados siguen editables hasta archivo.
- Lock por perfil serializa sus escrituras. Listas paginadas y progreso agregado.
- Downgrade elimina metas, tareas y vínculos BE-S24; conserva hábitos/cumplimientos. Hábitos nuevos con goal_id no nulo conservan su fingerprint: replay puede dar 409 con backend BE-S23 tras rollback. No se reescriben fingerprints.
- Sin mensajes contextuales, foco, calendario, push ni nuevas variables IA. BE-S20/21 y aprobación real de Random Forest siguen pendientes.
- PostgreSQL y migraciones reales se ejecutan en CI; sin Docker ni PostgreSQL local. [Contrato](goals.md).

## BE-S25: límites de agenda

- Head al entregar BE-S25: `20261102_0011`; downgrade descarta agenda y conserva objetivos, tareas, hábitos y cumplimientos. Actualizar EXPECTED_DB_REVISION en el entorno al desplegar.
- Horas de pared y fechas locales con zona IANA; sin cruce de medianoche, conversión de zona o resolución DST. Superposiciones permitidas; no se reordena automáticamente.
- Rango máximo 31 fechas; cada sección devuelve 1–100 elementos por página y total. La proyección calcula recurrencia y totales en memoria desde lotes por propietario; no hay instantánea estable entre páginas o consultas concurrentes.
- Configuración actual de hábitos, sin historial de horarios o recurrencia personal. Backlog repetido por día en el rango; unscheduled sin fecha usa hoy UTC. Flutter debe enviar fecha local explícita.
- Un único lock por perfil serializa escrituras; puede limitar throughput del mismo propietario. Sin desarchivo ni sustitución del origen de planificación.
- BE-S26 añade replanificación con selección explícita, preview y confirmación. Sin Google Calendar, push, mensajes, ánimo, cambios IA ni modificaciones Flutter/Figma. BE-S20/21 y BE-S33 continúan pendientes.
- Pruebas reales de PostgreSQL y migraciones se ejecutan en CI; sin Docker ni PostgreSQL local. [Contrato](agenda.md).

BE-S26 limita cada plan a una fecha/zona y 25 actividades futuras elegibles. Búsqueda
voraz sin garantía de óptimo global, hasta cinco propuestas y token de 15 minutos.
No inventa duración de hábitos: exige finales explícitos cuando puedan afectar la
ventana. La clave HMAC debe ser común entre workers; rotarla invalida previews.
Head al entregar BE-S26: `20261102_0012`; downgrade pierde recibos, conserva movimientos aplicados
y datos anteriores. Una nueva edición manual puede introducir conflictos después de
confirmar; se debe consultar de nuevo. [Detalles y errores](agenda.md#replanificación-revisable-be-s26).

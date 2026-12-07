# Bienestar Digital API

Pipeline offline de aceptación de intervenciones: [contrato y ejecución BE-6](docs/be6-ml-training-pipeline.md).

Guía operativa vigente: [arranque y verificación del monorepo](../README.md). Las secciones de contratos y antecedentes conservan la documentación del componente anterior.

Backend de una aplicación de bienestar digital, autoconsciencia y recuperación del foco. Relaciona intenciones y sesiones de foco con métricas de uso agregadas para ofrecer intervenciones que el usuario puede aceptar, posponer o descartar.

Construido con **FastAPI**, **PostgreSQL**, **SQLAlchemy asíncrono**, **Pydantic** y **Alembic**. La detección actual utiliza `rules-v1.1`: reglas provisionales, no un modelo de IA. Su score expresa intensidad de señal, no una probabilidad. BE-S07 tiene implementación técnica revisada e integración optativa de Random Forest; **Random Forest no está aprobado para uso real**. Se mantienen reglas por defecto y BE-S20/BE-S21 pendientes.

Eunora es el nombre del producto; el cambio técnico global de nombres sigue pendiente. El [índice documental](docs/README.md) y la [cobertura producto–backend](docs/product-backend-coverage.md) distinguen código, pantallas y trabajo pendiente.

## Funcionalidades y alcance

- Sesiones anónimas con credenciales opacas, rotación y revocación; aislamiento de datos por propietario.
- Hábitos privados con tres frecuencias, horarios locales, archivado, cumplimientos y resumen diario/semanal.
- Dirección personal histórica (`GuidingIntention`) y frecuencia efectiva, separadas del contexto técnico.
- Áreas de mejora, planificación de intenciones y sesiones de foco con finalización o abandono.
- Recepción de métricas agregadas con consentimiento vigente, idempotencia y control de ventanas superpuestas.
- Intervenciones con historial de respuestas, feedback y preferencias de pausa, horario y límite diario.
- Historial de consentimientos versionados, resumen semanal, catálogo de ejercicios y eliminación del perfil.

El repositorio contiene **93 operaciones HTTP de OpenAPI**, 88 de ellas con autenticación requerida y una con autenticación opcional.
El [inventario generado](docs/api-inventory.md) enumera métodos, rutas, autenticación
y respuestas documentadas. `/metrics` es una ruta operativa protegida adicional,
excluida de ese esquema. La [matriz de trazabilidad](docs/traceability.md) relaciona
la implementación y sus pruebas con HU-01 a HU-20, RNF-01 a RNF-12 y R-01 a R-05
del Anexo 3; distingue capacidades implementadas, parciales y pendientes.

La app Flutter/Android ya integra sesión anónima, captura agregada, planificación,
foco, bienestar, analítica y privacidad hasta P-17. El registro y acceso por correo y Google están en [accounts](app/api/routes/accounts.py). La
sincronización entre dispositivos y ML aprobado para uso real siguen pendientes.
El staging HTTPS y sus límites operativos se documentan en
[P-18 Railway](docs/p18-railway-staging.md). El backend no recibe nombres de apps,
eventos crudos de uso ni notas locales; los mensajes personales autorizados tienen
su contrato separado y quedan fuera de ML.

## Desarrollo local

Desde la raíz usa el [ejecutor de desarrollo y pruebas](../README.md), que crea su propia base efímera.

### Contratos que debe respetar el cliente

- **Propiedad:** la identidad se obtiene del Bearer. Los cuerpos no aceptan un `profile_id` para sustituir al propietario; un recurso ajeno o inexistente devuelve el mismo `404`.
- **Contexto:** una métrica puede referenciar una intención o una sesión de foco propia. El backend deriva categoría y duración planificada. Sin contexto válido guarda `insufficient_context` y no interviene.
- **Idempotencia de métricas:** conserva `client_metric_id` al reintentar. Una creación devuelve `201`, un replay idéntico `200` y el mismo UUID con contenido diferente `409`. Las ventanas superpuestas de una misma serie también se rechazan.
- **Respuestas:** `POST /api/v1/interventions/{intervention_id}/responses` exige `client_response_id` UUID. Respuesta nueva y replay idéntico devuelven `200` sin duplicar eventos; reutilizar la clave por perfil con contenido diferente devuelve `409`. La posposición admite nuevas respuestas al vencer; el replay idéntico se comprueba antes de validar una transición nueva.
- **Feedback:** `PUT /api/v1/interventions/{intervention_id}/feedback` crea o actualiza una sola fila por intervención, incluso ante solicitudes concurrentes.
- **Paginación:** intenciones, métricas, intervenciones, historial de respuestas e historial de consentimientos utilizan `limit=50`, `offset=0` por defecto y permiten un máximo de 100 registros por página. Todas las colecciones paginadas devuelven `X-Total-Count`, `X-Limit` y `X-Offset`. Para recuperar historiales extensos, el cliente debe recorrer las páginas.
- **Credencial:** perder el token impide recuperar el perfil. Rotarlo mediante `POST /api/v1/sessions/me/rotate` conserva el perfil e invalida el anterior; `DELETE /api/v1/sessions/me` revoca solo esa sesión y conserva los datos.

Los errores siguen el formato común descrito en [Errores de la API](docs/api-errors.md).

## Calidad y pruebas

Ejecuta `verificar.ps1` desde la raíz. Los [resultados](../docs/REFACTOR-STATUS.md) distinguen pruebas ejecutadas y pendientes.

## Consentimiento y eliminación

`privacy_notice` registra el acuse del aviso. `usage_metrics_processing` autoriza
el alcance del aviso aceptado: `consent-v1` conserva Enfoque; captura general y
`unknown_v1` requieren aceptación explícita de `usage-general-v1` y
`GENERAL_USAGE_CAPTURE_ENABLED=true` (predeterminado: **false**). No sustituir
`USAGE_METRICS_NOTICE_VERSION` para activar general. Véase el
[contrato de alcance y coordinación frontend](docs/general-usage-consent-scope.md).
`model_training` sigue siendo independiente y opcional.

Revocar el procesamiento bloquea nuevas solicitudes de métricas, pero conserva el historial. `DELETE /api/v1/profiles/me` elimina el grafo de datos del perfil en la base y emite un recibo; sus sesiones dejan de autenticar. La presentación y aceptación del aviso, la retención y la eliminación de respaldos/datos del dispositivo requieren validación adicional.

Consulta [Versionamiento de consentimientos](docs/consent-versioning.md) y [Límites de identidad anónima y eliminación](docs/adr/0002-anonymous-identity-and-deletion.md).

## Migraciones vigentes

El head es **`20261203_0026`**; readiness exige esa revisión. Para inspeccionar los scripts locales sin conectarte a PostgreSQL:

```powershell
.\.venv\Scripts\python.exe -m alembic heads
.\.venv\Scripts\python.exe -m alembic history
```

- **`0002`**, desde `20260829_0001`: valida categorías antes de modificar datos, normaliza caja/espacios y conserva la actividad de foco al renombrarla a categoría. Títulos con texto o categorías no reconocidas detienen la migración. Solo se admite `categories-provisional-v1`.
- **`0003`**, desde `0002`: revisa categorías y versiones actuales sin reetiquetar versiones desconocidas.
- **`0004`**, desde `0003`: agrega `client_response_id` obligatorio y único por `(profile_id, client_response_id)`; los eventos históricos reciben un UUID durante la migración.
- **`0005`**, desde `0004`: incorpora `client_focus_id`, su unicidad por perfil y una restricción que permite una sola sesión de foco activa por perfil.
- **`0006`**, desde `0005`: incorpora la tabla `rate_limit_buckets` y su índice temporal para implementar límites de solicitudes compartidos mediante PostgreSQL.

- **`0007`**, desde `0006`: snapshots de características para BE-S19, sin fabricar valores históricos.
- **`0008`**, desde `0007`: intenciones personales y asociación nullable en métricas, sin backfill ni cambios en intenciones técnicas o snapshots.

- **`0009`**, desde `0008`: hábitos y realizaciones con unicidad por perfil, fecha y FK compuesta de propietario, sin backfill.

Las guardas de categorías necesitan PostgreSQL real y no admiten generación SQL offline. Las pruebas de migración cubren instalación vacía hasta head y actualización desde `0002` y `0003`; ejecutar `alembic heads` solo inspecciona la cadena. Consulta [Migración de categorías heredadas](docs/legacy-category-migration.md) antes de actualizar bases existentes.

## Intención personal de Eunora (BE-S22)

`POST /api/v1/guiding-intentions`, `GET /api/v1/guiding-intentions/current` y `GET /api/v1/guiding-intentions` requieren Bearer. Activar cierra la anterior; POST devuelve 201, replay idéntico 200 y UUID reutilizado con cambios 409. Un replay histórico no reactiva ni cambia preferencias.

Frecuencia: `frequent=4`, `balanced=2`, `calm=1` como máximos móviles de intervenciones en 24 horas. Se preservan pausa, horario silencioso y zona. `calm` no mide severidad ni probabilidad. El texto personalizado permanece local en Flutter; la API acepta solo área, tipo, frecuencia y clave técnica de frase predefinida. Transición de datos/clientes y downgrade: [BE-10](docs/intervention-preferences.md).

Las métricas exponen `guiding_intention_id`, derivado por propietario y contención completa; cruzar un cambio produce NULL. No sustituye contexto técnico ni altera variables de IA. Véanse [contrato](docs/guiding-intentions.md) y [ADR-0005](docs/adr/0005-guiding-intentions.md).

## Hábitos y cumplimiento (BE-S23)

`/api/v1/habits` incorpora creación idempotente, listado filtrado/paginado, detalle, PATCH parcial y archivo lógico. `/habits/{habit_id}/completions` permite realizar, desmarcar y consultar historia propia; `/habits/daily-summary?date=YYYY-MM-DD` reúne hábitos programados y flexibles con progreso ISO semanal.

Solo se reciben claves técnicas o `custom_local`; Flutter conserva los textos personales y debe implementar las pantallas. Hay frecuencias daily, specific_days y times_per_week, hora local opcional y zona IANA. BE-S24 incorpora objetivos relacionados; sin push, rachas ni cambios en IA o preferencias BE-S22. Contrato y límites en [hábitos](docs/habits.md) y [ADR-0006](docs/adr/0006-habit-storage-and-scheduling.md).

## Estructura del repositorio

```text
app/
  api/          Rutas, autenticación y paginación
  core/         Configuración, seguridad, errores y logs
  db/           Conexión, base ORM y validación de categorías heredadas
  domain/       Enumeraciones y taxonomía provisional
  models/       Modelos y restricciones de persistencia
  schemas/      Contratos de entrada y salida
  services/     Detección, consentimiento, métricas, respuestas y resúmenes
alembic/        Migraciones de base de datos
tests/          Pruebas locales y tests/integration/ para PostgreSQL
docs/           Arquitectura, trazabilidad, decisiones y contratos
```

## Documentación

| Documento | Contenido |
| --- | --- |
| [Arquitectura](docs/architecture.md) | Límite Android–API, capas y flujo de detección. |
| [Sesiones y eliminación](docs/adr/0002-anonymous-identity-and-deletion.md#ciclo-de-vida-de-la-sesión) | Rotación, revocación, transacciones, respuestas perdidas y borrado del perfil. |
| [Respuestas y feedback](docs/architecture.md#respuestas-y-feedback) | Estados, client ID, reintentos, conflictos y concurrencia. |
| [Preferencias](docs/architecture.md#preferencias-de-intervención) | PUT completo, zona horaria, pausas y límite móvil de 24 horas. |
| [Resumen semanal](docs/architecture.md#resumen-semanal) | Periodo UTC y cálculo exacto de cada contador. |
| [Paginación](docs/architecture.md#paginación-de-colecciones) | Límites, orden, cabeceras, páginas vacías y recuperación paginada del historial de consentimientos. |
| [Inventario HTTP generado](docs/api-inventory.md) | 90 operaciones de OpenAPI, con autenticación y respuestas declaradas; comprobado en CI. |
| [Trazabilidad BE-S14](docs/traceability.md) | Matriz histórica y actualizaciones por entrega; los conteos de cada sección conservan su fecha y alcance. |
| [Limitaciones y riesgos](docs/limitations-and-risks.md) | Restricciones técnicas, decisiones pendientes y evidencia de validación histórica y posterior. |
| [Estrategia de detección](docs/adr/0003-detection-strategy.md) | Alcance de las reglas provisionales y sustitución futura. |
| [Actualización de intenciones](docs/intention-update.md) | Validaciones y cambios permitidos. |
| [Métricas antiguas](docs/old-metrics.md) | Antigüedad y generación de intervenciones. |
| [Ventanas superpuestas](docs/metric-overlaps.md) | Serie lógica, idempotencia y conflictos. |
| [Consentimientos](docs/consent-versioning.md) | Versiones vigentes, revocación e historial. |
| [Errores de la API](docs/api-errors.md) | Estados HTTP, formato de error e identificador de solicitud. |

## Protección contra abuso (P-15)

El backend incorpora límites de solicitudes para operaciones
sensibles, utilizando contadores compartidos mediante PostgreSQL.

La configuración, las cuotas iniciales, la estrategia para múltiples
workers y los códigos HTTP 429 y 503 se documentan en
[Control contra abuso y cuotas](docs/rate-limiting.md).

La migración Alembic vigente es `20261203_0026`.

P-09 reutiliza `POST /api/v1/usage-metrics` para los agregados Android. El campo
opcional `coverage_complete` distingue cobertura completa (`true`), parcial
(`false`) y clientes anteriores (`null`). Una observación parcial se conserva,
pero se evalúa sin contexto suficiente: no genera intervención ni snapshot de
entrenamiento válido. `unknown` sigue siendo una categoría observada distinta
de un hueco de captura. El nuevo campo participa en la idempotencia; omitirlo
conserva la huella de los clientes anteriores. La migración no presupone cobertura
para los registros existentes. Al desplegar, migrar y actualizar
`EXPECTED_DB_REVISION` a la revisión vigente `20261203_0026`.

## Objetivos y tareas (BE-S24)

Diez operaciones protegidas en `/api/v1/goals` y `/api/v1/goals/{goal_id}/tasks`: creación idempotente, consulta, PATCH y archivo lógico. Finalización explícita con `is_completed`, progreso agregado de tareas y `goal_id` opcional/nullable en hábitos. Texto personalizado permanece en Flutter. Véanse [contrato](docs/goals.md) y [ADR-0007](docs/adr/0007-goals-tasks-and-local-content.md). Migración lineal `20261030_0010` desde `20261029_0009`, sin backfill. PostgreSQL se valida en CI; sin Docker ni PostgreSQL local en esta entrega. BE-S20 y BE-S21 siguen pendientes.

## Agenda y calendario (BE-S25)

Ocho operaciones protegidas bajo `/api/v1/agenda`: CRUD de actividades/planificaciones, día, rango inclusivo máximo 31 fechas y sin horario. Hábitos proyectados sin duplicación, tareas completadas en su origen y texto personalizado local en Flutter. Head al entregar BE-S25: `20261102_0011` desde `20261030_0010`; sin backfill. Actualizar EXPECTED_DB_REVISION del servicio al migrar, sin publicar `.env`. [Contrato](docs/agenda.md), [ADR-0008](docs/adr/0008-local-agenda-projections-and-privacy.md). PostgreSQL se valida en CI sin Docker/PostgreSQL local.

BE-S26 agrega conflictos reales, recomendaciones, preview sin escritura y aplicación
exacta de propuestas revisadas. La persona identifica los elementos movibles; los
demás quedan fijos. Propuestas obsoletas se rechazan con 409, y los recibos permiten
reintentos sin revertir ediciones posteriores. Head `20261102_0012` añade únicamente
recibos, sin cambiar datos anteriores. [Contrato y límites](docs/agenda.md#replanificación-revisable-be-s26).

BE-S27 añade mensajes personales propios: POST/GET `/api/v1/personal-messages` y
GET/PATCH/DELETE `/api/v1/personal-messages/{message_id}`, con Bearer anónimo y
paginación existente. Entrada mínima `{"content":"Mi mensaje","triggers":["intervention"]}`:
texto Unicode de 1–120 caracteres, no vacío ni solo espacios, sin NUL; conserva espacios
y saltos de línea. `triggers` exige uno o más momentos únicos: `start` (inicio),
`intention_deviation` (desviación de intención), `intervention` (intervención).
`active` es booleano estricto, true por defecto. `intention_id` referencia un
`GuidingIntention` propio, según la correspondencia confirmada de `EunoraMessage`;
no referencia el `Intention` técnico. `goal_id` referencia un `Goal` propio. Ambos
son opcionales y PATCH permite borrarlos con null; no guarda sus títulos ni nombres.
Nuevos vínculos a objetivos archivados dan 409. Flutter mapea `text` a `content` y
sus IDs camelCase a los campos snake_case. PATCH omite campos sin cambiarlos;
content/triggers/active no admiten null. DELETE borra físicamente y devuelve
204 sin cuerpo (recurso ausente/ajeno: mismo 404). Cada POST crea un mensaje nuevo.
Scope `personal-message-write`: 120 escrituras/perfil/hora. No hay programación,
notificaciones ni IA; tabla independiente de intervenciones, propietario interno y
cascada al borrar perfil. Las asociaciones tienen FK compuesta por propietario.
Head `20261102_0014` desde `0013`: añade configuración y referencias, sin cambiar
texto ni timestamps. Los mensajes anteriores reciben `["intervention"]`, active=true
y referencias null; los nuevos POST deben indicar los momentos. Si existe texto
de más de 120 caracteres, la migración se detiene sin truncarlo: debe revisarse
explícitamente antes de actualizar. Downgrade a `0013` conserva mensajes y texto,
pero retira esos campos; revertir además `0013` elimina la tabla. Su contenido se
almacena en servidor por el alcance BE-S27, sin cambiar el tratamiento local de
textos de objetivos, hábitos o agenda. Los momentos se guardan como máscara interna
1–7 y se exponen como lista; no se implementa aparición automática de mensajes.

## Onboarding y preferencias persistentes (P-03)

`PATCH /api/v1/profiles/me/intervention-preferences` actualiza solo los campos enviados.
Añade `suggestions_enabled`, `intention_deviation_enabled`, `support_style`
(`brief`, `reflective`, `practical`, `disabled`) y `notifications_enabled`.
Conserva los controles omitidos y serializa cambios con activaciones y métricas.
El PUT heredado conserva su semántica para los cinco campos originales y no
restablece los campos nuevos omitidos por un cliente antiguo.

Las preferencias de sugerencias y estilo gobiernan nuevas intervenciones;
`GET /interventions?deliverable_only=true` comprueba otra vez consentimiento,
pausa y horario al consultar candidatas. El GET predeterminado conserva historia.
La preferencia de avisos no concede permiso Android ni activa entrega local (P-15).

P-10 añade `GET /interventions/{id}` y `GET /interventions/{id}/feedback` para
recuperar detalle y valoración propios (esta última devuelve `null` si no existe).
El historial de respuestas incluye `client_response_id`, para confirmar una acción
tras perder su respuesta aunque el estado remoto haya avanzado. Las escrituras
idempotentes, estados finales, plazos de posposición y cuotas conservan su contrato;
el feedback no modifica automáticamente el detector. No requiere otra migración:
P-10 conserva el esquema `20261108_0017`; P-11 lo extiende como se indica debajo.
La migración `20261107_0015`, desde `0014`, conserva los ajustes existentes y
añade sugerencias/desviación habilitadas, estilo breve y avisos deshabilitados.
Actualizar también `EXPECTED_DB_REVISION` al migrar un entorno con `.env` anterior.
[Contrato y validación P-03](docs/validacion-p03.md).

## Foco: pausas, descansos e historia (P-04)

Siete operaciones protegidas bajo `/api/v1/focus-sessions`: inicio idempotente,
activo, historia/búsqueda por clave, detalle, lectura/registro de eventos y cierre.
El fin con `client_finish_id` permite recuperar una respuesta perdida. Pausas y
descansos conservan una sola sesión sin finalizar y se excluyen del tiempo efectivo.
Las métricas que cruzan sus límites se guardan con contexto insuficiente.

La migración `20261107_0016` añade eventos y referencias propias a tareas/agenda.
Las sesiones anteriores conservan duración efectiva desconocida; no se reconstruye
trabajo desde la diferencia entre inicio y fin. El contrato anterior de cierre
sigue aceptado; la recuperación completa usa el nuevo protocolo.
[Contrato de foco](docs/focus-contract.md) y [validación P-04](docs/validacion-p04.md).

## Pausas ejecutadas (P-11)

`GET /api/v1/exercises` conserva `breathing-60` (60 s) y `pause-30` (30 s), y añade
los diez IDs Flutter con sus duraciones sugeridas: `breathing` 120, `meditation` 300,
`sensory` 180, `mentalDump` 180, `stretch` 180, `walk` 600, `emotion` 60,
`situation` 180, `screenBreak` 300 y `environment` 300 segundos.

Cuatro operaciones protegidas bajo `/api/v1/exercise-executions`: `PUT /{id}` inicia
con UUID cliente estable, `GET /{id}` recupera, `GET` lista historia paginada y
`PATCH /{id}/finish` guarda `completed` o `abandoned` con `client_finish_id`,
`ended_at` y `effective_seconds`. Repetir el mismo contenido no duplica registros;
cambiarlo con la misma clave devuelve 409. Las referencias a intervención y foco
son opcionales y deben pertenecer al perfil. Aceptar una intervención no crea una
ejecución completada. El resultado opcional solo admite `perceived_helpfulness`
entero 1–5; notas y textos libres se rechazan. Un abandono recuperado sin reloj
confiable conserva `effective_seconds=null`; completar exige duración observada.
El borrado del perfil elimina sus
ejecuciones. La migración `20261110_0018` añade la tabla sin modificar datos anteriores.

## Ánimo y energía (P-12)

Cinco operaciones protegidas bajo `/api/v1/wellbeing-check-ins`: creación idempotente
con UUID cliente, detalle, historia por rango, exportación numérica paginada y borrado.
El propósito independiente `wellbeing_history` exige aviso vigente `wellbeing-v2`.
Los valores son enteros estrictos 1–5; las notas permanecen en el dispositivo.
Retención remota de 90 días, con limpieza diaria en el servicio Compose
`wellbeing-retention`. La migración `20261110_0019` conserva datos anteriores;
actualizar también `EXPECTED_DB_REVISION` en entornos existentes.
[Contrato y ciclo de datos](docs/wellbeing-contract.md), [validación](docs/validacion-p12.md).

## Analítica real (P-13)

`GET /api/v1/analytics/report` consulta 1–31 fechas en zona IANA, con series diarias
y horarias, fuentes separadas y comparación anterior de igual duración. Conserva
`/summaries/weekly` sin cambios. Los agregados ambiguos o que cruzan fronteras se
declaran incompletos; no se inventa su distribución. La migración `20261110_0020`
registra futuras finalizaciones/reaperturas de objetivos y tareas, sin backfill.
[Contrato](docs/analytics-contract.md), [validación](docs/validacion-p13.md).

## Mensajes contextuales y reglas de duración (P-14)

`POST /api/v1/support/context` selecciona un mensaje activo propio según inicio,
desvío/intervención, objetivo e intención vigente. Respeta preferencias y exclusiones
de repetición. Devuelve sugerencias explícitas con fuente, muestra y motivo; sin
evidencia devuelve ausencia de duración. No es una predicción ML y no cambia el
preset elegido. No requiere una nueva migración ni añade historial ficticio.
[Contrato](docs/support-context-contract.md), [validación](docs/validacion-p14.md).

## Operaciones recuperables (P-16)

Mensajes y consentimientos admiten UUID cliente opcionales para repetir una creación
sin duplicarla. Las ediciones y borrados de producto admiten `If-Match` con el
`updated_at` original; una versión distinta devuelve 409. Migración compatible
`20261112_0021`, sin modificar filas históricas. [Garantías y límites](docs/p16-sync.md).

## Configuración de Google

Para Docker Compose local, actualiza `EXPECTED_DB_REVISION=20261203_0026` en tu archivo `backend/.env` local e incorpora `GOOGLE_CLIENT_ID` con el ID OAuth Web de la app. No copies secretos de Railway. Las migraciones 0024 y 0025 agregan la identidad Google y el nombre de perfiles registrados, respectivamente. Ver [contrato de cuentas](docs/auth-email.md).

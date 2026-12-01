**Auditoría funcional de Eunora: frontend Android y backend**

Revisión del 5 de noviembre de 2026. El objetivo es cubrir las acciones que hoy
muestra la aplicación, distinguiendo funcionalidad del servidor, conexión HTTP,
trabajo Android y decisiones de almacenamiento privado. La existencia de una
pantalla o una ruta no certifica un flujo completo en un teléfono.

**Código revisado**

- Backend: `sebastiancortes98/bienestar-digital-backend`, HEAD `e62458e`, rama
  `dev/sebastian`, con cambios locales de CORS. Se actualizaron las referencias;
  `origin/main` está en `b918281` y su árbol no presenta diferencias con HEAD.
- Frontend remoto: `FacundoLazo71/eunora-frontend`, `origin/main` en `683b47f`.
  Se actualizaron las referencias y el clon no está atrasado respecto a main.
- Frontend local: `.tools/eunora-frontend`, rama
  `dev/sebastian-api-integration`, basada en ese main y con los cambios de
  integración. Este modo `api` se revisó por separado de `main`, cuyos
  repositorios de producto seguían siendo demo/en memoria.
- Se inspeccionaron pantallas, callbacks, repositorios, manifiestos Android,
  workflow de CI, modelos, servicios y OpenAPI generado: **67 operaciones HTTP**.
- Esta revisión no cambia lógica de la app ni implementa las funciones faltantes.
  Las pruebas ejecutadas antes en esta conversación respaldan determinados
  flujos locales; no equivalen a una validación integral Android o producción.

El informe describe el estado del código al momento de la revisión. Los enlaces
del frontend apuntan a su rama de integración; esa carpeta no forma parte de los
archivos del repositorio backend.

**Capacidades existentes y brechas por función**

«Existe» significa que hay un contrato y código backend concreto. «Parcial»
significa que solo cubre una parte de lo que presenta la UI. «Cliente» indica
que no hace falta trasladar esa función al servidor para que funcione.

| Función de la app | Backend actual | Qué falta para completar el flujo |
| --- | --- | --- |
| Comenzar sin cuenta | Existe: creación idempotente de sesión y perfil, aviso versionado y Bearer. | Conexión incluida en el clon local; validar en Android el almacenamiento seguro, reinicio y cortes de red. |
| Recuperar, rotar y cerrar sesión anónima | Existe: GET sesión, rotación y revocación. | Conectar los controles de perfil; el cierre de sesión visible todavía cambia un estado demo. No hay recuperación si se pierde toda la credencial. |
| Crear cuenta con correo/contraseña | Falta: no hay modelo de cuenta, credenciales de usuario ni rutas de registro/login. | Autenticación real, recuperación y verificación según la política elegida. Formularios actuales simulan el resultado. |
| Continuar con Google | Falta: no hay intercambio/verificación de identidad OAuth ni vínculo cuenta/perfil. | Integración Android y autenticación servidor; no confundir el diálogo demo con un login real. |
| Respaldar y abrir en otro dispositivo | Parcial: la API conserva registros anónimos, pero no existe recuperación por cuenta ni sincronización completa. | Vincular el perfil existente a una cuenta y definir recuperación de los textos privados locales. Tener una cuenta por sí solo no respaldaría esos textos. |
| Apodo y títulos privados | Cliente por decisión actual de privacidad. | Mantener persistencia local y borrado real. Su ausencia en los esquemas backend no es un defecto. |
| Áreas de mejora del onboarding | Existe: PUT de `improvement-areas`. | Traducir las elecciones y enviarlas; el callback actual descarta las preferencias. |
| Mi intención personal | Existe: activar, obtener actual e historial, frecuencia efectiva. | Conexión local incluida. Respetar frecuencia elegida y mantener el texto privado local. No equivale a crear el contexto técnico de foco/detección. |
| Objetivos y tareas básicos | Existe: crear, consultar, editar estados/orden, completar/reabrir y archivar, con progreso agregado. | Conexión local incluida; reconciliar la definición de objetivo completo y sincronizar los checks del temporizador con tareas reales. |
| Duración, fecha límite, categoría y mensaje de apoyo de un objetivo | No están en el contrato técnico de Goal; el adaptador local los conserva en el cliente. | Decidir cuáles son solo presentación y cuáles deben ser consultables por servidor para recordatorios/reportes. La sincronización entre equipos necesita una solución explícita. |
| Hábitos, frecuencias y cumplimiento | Existe: tres frecuencias, días/horario/zona, activo, relación a objetivo, archivo, historial y resumen diario. | Conexión local incluida. Los recordatorios del sistema y los textos visibles siguen siendo cliente. |
| Agenda diaria y calendario | Existe: CRUD, tareas planificadas, hábitos proyectados, consultas por día/rango y sin horario. | El CRUD local está conectado; el adaptador todavía no presenta todas las proyecciones de hábitos/tareas ni todos los estados del contrato. No hay sincronización de calendario externo. |
| Conflictos y replanificación | Existe: conflictos, Preview y Apply firmado, con límites explícitos. | Conectar la UI a propuestas reales. La prueba live sí usa la API; la pantalla demostrativa conserva cruces/horarios de ejemplo y se evita en modo API. |
| Iniciar y finalizar foco | Existe: alta idempotente, foco activo y finalizar completado/abandonado. | Conectar preparación/temporizador/resultados. Las pantallas actuales ejecutan el contador local. |
| Pausar/reanudar foco, bloques y minutos reales | Parcial: no hay eventos de pausa/reanudación, duración efectiva ni historial consultable de sesiones. | Definir tiempo real de concentración separado de espera/descanso, consulta de historial/detalle y relación con tareas/agenda si debe conservarse en servidor. |
| Uso real de aplicaciones | Existe la recepción/listado de agregados; la captura es cliente Android. | Implementar permisos y captura local, clasificación por categorías, sincronización e integración con contexto y consentimiento. La API no obtiene UsageStats por sí sola. |
| Detección de desviación | Existe: reglas versionadas y opción técnica de Random Forest. | Conectar el flujo completo Android → contexto de foco/intención → métricas → intervención. La intención personal por sí sola no constituye contexto técnico válido. |
| Historial y respuesta a intervenciones | Existe: listado, responder, posponer, descartar, uso intencional, historial de respuestas y feedback. | El adaptador local cubre lectura y aceptación; faltan otras acciones y correspondencia exacta de estados. Aceptar no significa haber realizado una pausa. |
| Mensajes personales | Existe: CRUD, contenido hasta 120 caracteres, momentos, activo y referencias a intención personal/objetivo. | Conexión local incluida. Falta seleccionar y mostrar automáticamente el mensaje en el momento correcto. El contenido sí está autorizado a persistirse en este módulo. |
| Ánimo y energía | Falta en backend: no hay tabla/rutas de check-in o historial. | Hoy vive en memoria Flutter. Para persistencia/analítica remota hacen falta datos numéricos y contrato de propósito/privacidad; también puede elegirse persistencia local y análisis local. La nota libre no debe enviarse automáticamente. |
| Pausas conscientes y su resultado | Parcial: `/exercises` devuelve dos ejercicios fijos; el cliente ofrece diez tipos. | Unificar IDs/duraciones y registrar ejecución, abandono, duración y resultado si deben alimentar historial/analítica. La animación y el texto privado de reflexión pueden permanecer en Android. |
| Analítica, gráficos y patrones | Parcial: métricas crudas paginadas y resumen móvil de siete días UTC. | Histórico y agregados por rango/zona/día/hora/categoría, minutos reales de foco, pausas y cruces con bienestar. Varias relaciones descriptivas ya se calculan en Dart, pero faltan sus fuentes reales. |
| Consejos y duración recomendada | Parcial: detector genera un mensaje fijo; no hay servicio de consejos personalizados ni recomendación de bloques 30/10. | Definir reglas y evidencia que soporten las recomendaciones visibles. No hace falta IA generativa para completar las funciones. |
| Preferencias de intervención | Parcial: pausa temporal, horario silencioso, zona y límite de intervenciones; frecuencia 6/4/1 al activar intención. | Faltan preferencias por tipo de disparador y apoyo preferido si deben gobernar el servidor. Los interruptores de las pantallas actualmente son estados locales no persistidos. |
| Notificaciones y recordatorios | Parcial: hay preferencias que limitan generación; no hay transporte push, registro de dispositivos ni planificador de avisos. | Elegir avisos locales Android o push. Los avisos locales no requieren obligatoriamente un backend nuevo; push sí necesita registro/envío y gestión de entregas. Faltan avisos de hábitos, agenda, foco pospuesto, después de pausa y resumen. |
| Consentimientos y parar el procesamiento | Existe: eventos/versiones/estados y revocación; la API rechaza métricas sin consentimiento activo. | Conectar permisos y consentimiento real como dos conceptos distintos. Detener además el recolector y su cola; no basta cambiar un switch visual. |
| Borrar datos | Existe el borrado total del perfil y relaciones en servidor. | Conectar la acción y borrar realmente credencial/textos locales. El botón de perfil actualmente muestra un mensaje simulado, sin ejecutar ninguno de los dos borrados. |
| Descargar una copia de mis datos | Falta la exportación de usuario. | Exportar datos propios y combinar el contenido local cuando corresponda. El exportador técnico de entrenamiento no es una exportación de perfil. |
| Permisos Android, No molestar y calendario del dispositivo | Cliente; no los puede conceder el backend. | Solicitar/verificar permisos reales y ejecutar APIs nativas. Actualmente los callbacks y el diálogo de permisos son simulados. |

**Brechas backend que propondría implementar**

Las siguientes son propuestas de trabajo, no endpoints que ya existan ni cambios
autorizados al límite de privacidad.

| Prioridad | Capacidad | Entrega que permitiría comprobarla |
| --- | --- | --- |
| Alta | Histórico y tiempo efectivo de foco | Consultar sesiones por rango; conservar duración efectiva y bloques/pausas; poder verificar el resultado de una finalización tras pérdida de respuesta. |
| Alta | Registro e historial de pausas | Catálogo concordante con los diez tipos visibles, registros idempotentes de inicio/fin/abandono y vínculo opcional a intervención/foco. No almacenar reflexiones libres por defecto. |
| Alta si el bienestar se conserva en servidor | Check-ins de ánimo/energía | Fecha/hora, zona, valores 1–5, historial y borrado; definir propósito y límites de retención. Alternativa válida: persistencia y análisis exclusivamente locales. |
| Alta | Consultas y agregados para analítica | Rangos explícitos, zona IANA, series por día/hora/categoría y comparación equivalente entre periodos; ausencia de dato diferenciada de cero. Alimentar Progreso, Bienestar y Perfil con evidencia. |
| Alta para las cuentas que muestra la UI | Identidad, recuperación y vínculo anónimo | Crear/iniciar cuenta, proveedor Google, recuperación y vinculación al perfil sin perder datos; estrategia para metadatos privados entre dispositivos. |
| Media/alta | Preferencias completas con efecto real | Persistencia de controles por disparador, apoyo y recordatorio; límites/coherencia con quiet hours y frecuencia de intención. Un solo estado compartido entre pantallas. |
| Media/alta según arquitectura | Entrega de recordatorios | Si son push: dispositivos, suscripciones, programación/envío, cancelación y prevención de duplicados. Si son locales: integrar Android sin crear un servicio remoto innecesario. |
| Media | Exportación de datos propios | Descarga autenticada de información del perfil, con sus consentimientos, historial y registros; combinar aparte los textos que solo posee el cliente. |
| Media | Recomendaciones de producto | Contrato y reglas para consejos, pausas sugeridas y duración de foco; sin presentar ejemplos o reglas provisionales como IA validada. |

No empezaría agregando de nuevo CRUD de hábitos, objetivos, agenda o mensajes:
esas operaciones ya existen. Primero completaría el circuito de foco/uso y sus
fuentes históricas, porque desbloquea intervenciones y analítica con datos reales.

**Incompatibilidades concretas encontradas**

1. **El onboarding descarta preferencias.** En
   [main.dart](https://github.com/FacundoLazo71/eunora-frontend/blob/dev/sebastian-api-integration/lib/main.dart), `_openAccompaniment`
   recibe `(pageContext, _)` y pasa a la pantalla siguiente. Además,
   `ApiIntentionRepository` envía siempre `suggestion_frequency: balanced`.
   El servidor sí admite `frequent`, `balanced` y `calm`, con límites 6, 4 y 1.
   Primero se debe conectar lo ya implementado; ampliar el backend solo para
   preferencias que no existen en su esquema.
2. **Elegir «Mi intención» no activa captura/detección del teléfono.** El
   [detector](../app/services/detection.py) exige contexto técnico válido y una
   duración planificada. El [servicio de métricas](../app/services/metrics.py)
   resuelve `intention_id` o `focus_session_id`. El adaptador Flutter aún no
   envía métricas ni crea sesiones técnicas de foco. El backend no ejecuta una
   vigilancia autónoma después de seleccionar una intención personal.
3. **La pausa local no está reflejada en el tiempo del servidor.** Los
   [esquemas de foco](../app/schemas/mvp.py) tienen duración planificada,
   timestamps y resultado, pero no duración efectiva o eventos de pausa.
   Restar `ended_at - started_at` incluiría pausas/esperas. Además, repetir una
   finalización ya confirmada devuelve 409 y no hay GET de detalle/historial de
   foco para comprobar ese resultado: hace falta resolver ese protocolo móvil.
4. **Objetivo completo significa cosas distintas.** El frontend calcula
   `isCompleted` desde las tareas; el backend conserva `completed_at` explícito
   del objetivo, además del porcentaje de tareas. El adaptador local no envía
   la finalización del objetivo mediante el PATCH existente. Esto puede dar
   contadores/estados contradictorios sin que falte una ruta CRUD.
5. **Los estados de intervención no coinciden completamente.** El backend
   admite `pending`, `accepted`, `postponed`, `dismissed`, `rejected` e
   `intentional_use`. El dominio Flutter incluye `completed` sin equivalente
   backend. El adaptador agrupa `dismissed` con `rejected` y convierte
   `intentional_use` en `pending`. «Repetir actividad» solo intenta aceptar la
   intervención: no inicia ni registra una pausa. Los estados finales del
   servidor no son libremente editables.
6. **Los contadores semanales y de perfil no tienen la fuente que afirman.**
   [GoalsBackedProgressRepository](https://github.com/FacundoLazo71/eunora-frontend/blob/dev/sebastian-api-integration/lib/features/analytics/data/goals_backed_progress_repository.dart)
   etiqueta el conjunto actual como «esta semana». `_JourneyStats` en
   [profile_overview_widgets.dart](https://github.com/FacundoLazo71/eunora-frontend/blob/dev/sebastian-api-integration/lib/features/profile/widgets/profile_overview_widgets.dart)
   contiene constantes `12`, `6 h 40 m` y `10`. No son estadísticas retornadas
   por FastAPI. Tampoco todo lo denominado patrón requiere un nuevo motor IA:
   [WellbeingAnalysis](https://github.com/FacundoLazo71/eunora-frontend/blob/dev/sebastian-api-integration/lib/features/analytics/domain/wellbeing_data.dart)
   ya calcula relaciones descriptivas en Dart si recibe registros suficientes.
7. **La relación de agenda con objetivos no conserva toda la semántica.** El
   backend planifica tareas concretas mediante `source_kind=goal_task` y
   `goal_task_id`. El adaptador local crea actividades personales y conserva
   `goalId` solo en el dispositivo. No equivale a planificar una tarea remota
   ni actualizar su completitud en origen. El resumen de Inicio tampoco une
   todavía todas las proyecciones de hábitos/tareas.
8. **Permiso del SO y consentimiento de procesamiento están separados.** Los
   [consentimientos](../app/api/routes/privacy.py) ya existen. El flujo principal
   no envía todavía autorización de métricas; recibiría 403 al intentar
   procesarlas sin otorgarla. La prueba Postman la prepara, lo que no acredita
   que la pantalla móvil lo haga. Las pantallas de privacidad/permiso muestran
   estados locales, incluso un permiso de uso inicialmente «concedido» sin
   comprobar Android.
9. **Respaldo completo entra en conflicto con el almacenamiento solo local.**
   El [ADR de privacidad](adr/0001-data-boundary.md) mantiene títulos y textos
   privados en el cliente. La UI promete acceso desde otros dispositivos, pero
   el backend no conserva ese contenido ni hay mecanismo de recuperación.
   No se corrige enviando esos textos a cualquier endpoint: se debe acordar
   sincronización privada/backup o limitar claramente esa promesa.

**Preparación Android: problemas que no se arreglan creando endpoints**

- El [manifiesto principal](https://github.com/FacundoLazo71/eunora-frontend/blob/dev/sebastian-api-integration/android/app/src/main/AndroidManifest.xml)
  no declara `android.permission.INTERNET`; sí lo declara el manifiesto debug.
  Debe incluirse en main para una app distribuida que use red. Así lo requiere
  la [documentación de Flutter para Android](https://docs.flutter.dev/deployment/android#review-the-app-manifest).
- El [workflow](https://github.com/FacundoLazo71/eunora-frontend/blob/dev/sebastian-api-integration/.github/workflows/flutter-ci.yml)
  compila `flutter build apk --debug` sin `EUNORA_DATA_MODE=api` ni URL remota:
  el valor predeterminado sigue siendo demo. Tampoco publica el APK como
  artefacto descargable. Compilar no prueba la integración.
- El identificador y la firma release siguen siendo de plantilla/debug. Son
  pendientes de distribución, distintos de la funcionalidad FastAPI.
- Faltan integración nativa de UsageStats, notificaciones, permisos y No
  molestar; actualmente no hay dependencias ni implementación nativa que hagan
  efectivas esas opciones.
- Falta una cola/reconciliación offline para las escrituras de producto. La
  idempotencia de varios endpoints ayuda, pero no envía operaciones pendientes
  automáticamente ni resuelve por sí sola conflictos entre dispositivos.
- La URL debe ser alcanzable desde el teléfono. `localhost` en Android es el
  propio teléfono; desplegar un backend HTTPS y compilar con su URL es un
  trabajo de configuración/infraestructura, no una función de negocio nueva.

**Orden sugerido para completar la aplicación**

1. Acordar qué datos son locales y cuáles se sincronizan; mantener la
   distinción entre intención personal, contexto técnico y tarea de agenda.
2. Preparar una compilación Android en modo API y probar sesión/credenciales
   en teléfono real, incluidos cortes de red y reinicio.
3. Conectar consentimiento, foco y captura agregada de uso a las rutas
   existentes; implementar historial/tiempo efectivo que falte.
4. Registrar pausas y completar las fuentes necesarias para bienestar y
   analítica. Retirar cifras y explicaciones demostrativas de la experiencia
   real mientras no exista evidencia.
5. Conectar preferencias, feedback, borrado y replanificación existentes;
   ampliar únicamente los controles sin soporte de contrato.
6. Completar recordatorios y exportación; añadir cuentas/recuperación si se
   mantienen las opciones de correo, Google y respaldo entre dispositivos.
7. Validar flujos completos en Android con backend remoto y base persistente.
   Las pruebas locales aprobadas no permiten asignar un porcentaje fiable de
   «100% de la app» ni garantizan su funcionamiento en segundo plano.

**Fuentes principales de la revisión**

- [Rutas registradas](../app/api/router.py),
  [contratos principales](../app/schemas/mvp.py),
  [hábitos](../app/schemas/habits.py), [objetivos](../app/schemas/goals.py),
  [agenda](../app/schemas/agenda.py),
  [planificación](../app/schemas/agenda_planning.py) y
  [mensajes](../app/schemas/personal_messages.py).
- [Resumen semanal](../app/services/summaries.py),
  [ejercicios](../app/api/routes/exercises.py),
  [preferencias](../app/api/routes/preferences.py),
  [perfil y borrado](../app/api/routes/profiles.py),
  [transiciones de intervención](../app/services/intervention_state.py).
- [Dependencias Flutter](https://github.com/FacundoLazo71/eunora-frontend/blob/dev/sebastian-api-integration/lib/app/app_dependencies.dart),
  [adaptadores locales](https://github.com/FacundoLazo71/eunora-frontend/blob/dev/sebastian-api-integration/lib/core/api/api_repositories.dart),
  [ánimo en memoria](https://github.com/FacundoLazo71/eunora-frontend/blob/dev/sebastian-api-integration/lib/features/home/data/mood_energy_store.dart),
  [catálogo de diez pausas](https://github.com/FacundoLazo71/eunora-frontend/blob/dev/sebastian-api-integration/lib/features/pause/pause_models.dart),
  [privacidad](https://github.com/FacundoLazo71/eunora-frontend/blob/dev/sebastian-api-integration/lib/features/profile/pages/privacy_page.dart),
  [cuentas](https://github.com/FacundoLazo71/eunora-frontend/blob/dev/sebastian-api-integration/lib/features/profile/pages/account_page.dart),
  [recordatorios](https://github.com/FacundoLazo71/eunora-frontend/blob/dev/sebastian-api-integration/lib/features/profile/pages/focus_reminders_page.dart).
